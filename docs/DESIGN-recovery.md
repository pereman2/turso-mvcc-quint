# MVCC crash recovery

`MvccRecovery.qnt` models the files that a crash leaves, and the open of those
files. It checks whether the open refuses, and whether a successful open gives
the committed rows now and after more commits and checkpoints. The other specs
check recovery with a pure function that never refuses, so they cannot find
bugs where a database does not open.

All paths in this document are relative to the repository root. Older line references
are for Turso commit `7c607534b`. The sync and truncate changes use
Turso main `172b828a9`. The repeated NORMAL crash profile uses `353713ec4`.

## Scope

- The file syncs use one sync mode for all connections. Under FULL, a commit
  syncs the logical log and a checkpoint pager commit syncs the WAL. Under
  NORMAL, both skip that sync (`core/mvcc/database/mod.rs:1955-1957`,
  `core/storage/pager.rs:4776`). Backfill syncs the WAL before it copies
  pages. The checkpoint syncs the database file if it copied any frames
  (`core/storage/wal.rs:5085-5122`, `core/mvcc/database/checkpoint.rs:3330-3349`).
- A passive backfill can copy zero frames (`PassiveBackfillSkips`). A pinned
  reader can leave the range empty, or the backfill can return Busy. The
  checkpoint can finish without syncing the WAL or the database file
  (`wal.rs:5093`, `checkpoint.rs:3292-3309`).
- `normalPartialBackfill` also lets a passive checkpoint copy a nonempty
  prefix of the unbackfilled WAL. A read mark supplies the copy limit.
- The reader profiles model one user reader on a separate connection.
  Its pager pin sets the backfill limit. Its MVCC snapshot sets the oldest
  timestamp that GC must preserve.
- Since Turso `d52ed55ca`, a checkpoint proceeds from logical-log truncate
  to WAL cleanup after truncate completion. The log truncate changes the
  live image. A crash can keep that image or the prior synced one. If the
  old log survives, replay skips its frames at or below the recovered
  `persistent_tx_ts_max`. The open path still syncs the recovery header
  (`checkpoint.rs:3257-3279`, `mod.rs:9395-9419`, `mod.rs:9848` on
  Turso main `172b828a9`).
- An explicit `FULL` or `RESTART` checkpoint maps to TRUNCATE
  (`core/mvcc/database/checkpoint.rs:896-902`), so it is the `blocking` kind (flag
  off) or the `truncflag` kind (flag on).
- The checkpoints that automatic checkpoints (`mod.rs:3700`),
  `Connection::checkpoint` (`core/connection.rs:2591`) and
  `PRAGMA wal_checkpoint(PASSIVE)` or `(TRUNCATE)` start. The SQL compiler
  accepts an explicit `FULL` or `RESTART` checkpoint with the passive flag off
  (`core/translate/pragma.rs:1009`). Both map to TRUNCATE (see above), so the
  blocking kinds cover them.
  `CheckpointKinds` is a scope choice, not a list of every checkpoint mode.
- One commit in flight at a time. One key changes in each commit.

## Files on disk

| Model variable | File | Notes |
|---|---|---|
| `fs.dbMem`, `fs.metaMem` | `.db` in the page cache | A backfill writes here |
| `fs.dbDisk`, `fs.metaDisk` | `.db` after fsync | `meta` is `persistent_tx_ts_max` |
| `fs.wal` | `.db-wal` | Between WAL truncate and fsync, `fs.wal` still holds the stable frames and the live WAL is empty |
| `fs.walDisk` | `.db-wal` after fsync | The count of durable frames. A crash chooses the live or stable WAL image (`walMemKept`) |
| `fs.walBase`, `fs.nBackfill` | WAL coordination in memory | The ordered position of frame 0 in the current generation and the published count of backfilled frames |
| `hist`, `floor` | none (ghost state) | Under NORMAL only. `hist(t)` is the committed rows after timestamp t. `floor` is the newest timestamp that a WAL sync made durable or an open recovered |
| `lg.file`, `lg.hfile` | `.db-log` as the OS shows it | `hfile` is `None` or `Valid` |
| `lg.disk`, `lg.hdisk` | `.db-log` after fsync | `hdisk` can also be `Invalid` after a torn write |
| `lg.off0`, `lg.maxApp`, `lg.crcReset` | log writer state | Offset 0, `max_appended_commit_ts`, and a running CRC that restarted from a new salt at an offset above 0 |

The header states match `HeaderReadResult` of
`core/mvcc/persistent_storage/logical_log.rs:1832`. A file shorter than the
header, or a header of only zeros (line 1840), is `None`. A header that does
not decode is `Invalid`. If recovery cannot chain the CRC of a frame to the
header, the frame has `ok = false`. Replay stops before the first such frame.

## Actions and code

| Action | Code | Notes |
|---|---|---|
| `CommitWrite` | `logical_log.rs:717` (header with the first frame), `logical_log.rs:687` (`max_appended_commit_ts`) | Submits the append. An update writes a delete and an upsert, as `mod.rs:2470` describes |
| `CommitAppendDone` | append completion (`mod.rs:3498`) | |
| `CommitFsync` | `mod.rs:3542` | The frame is durable here. Under NORMAL the step copies nothing to `lg.disk` (`mod.rs:3539-3546`) |
| `CommitPublish` | `mod.rs:3629` | The commit is acknowledged, and its versions enter the store |
| `CkBegin` | collect states, `checkpoint_state_machine.rs:2488-2604` | The blocking kind waits for every transaction. The flag-on kinds do not take the lock before the snapshot |
| `CkCommit` | `checkpoint_state_machine.rs:3241-3295`, `pager.rs:4776` | Pager commit of one WAL frame. An empty write set skips the pager commit and the publish (line 2643). The frame is durable (`walDisk`) under FULL, or under NORMAL with `FixCkCommitSyncsWal`, which also raises `floor` |
| `CkPublish` | `apply_checkpoint_publish_window`, line 2188 | `durable_txid_max` advances. A separate step for a crash, an error or an abandoned checkpoint after the pager commit. Other connections can commit while the pager commit I/O completes. The passive retry on a busy publish flag (line 3299) cannot fire today: one flag-on checkpoint runs at a time (line 2488), and only it sets the flag (`mod.rs:7957`) |
| `CkBackfill`, `CkBackfillPartial` | `wal.rs:5035-5122` | Any nonempty copy syncs the WAL file first. Under NORMAL that raises `floor` to the newest WAL metadata timestamp. The DB file gets only the eligible frames |
| `CkBackfillNone` | `checkpoint.rs:3292-3309`, `wal.rs:5093` | With `PassiveBackfillSkips`, leaves the files and `floor` as they were and goes to `CkTruncLog`. Tags `BackfillSkipped` (WAL has frames) and `BackfillSkippedUnsynced` (some are not durable) |
| `CkSyncDb` | `checkpoint.rs:3330-3348` on `81efb0b7e` | Syncs the DB file and publishes the copied frame in one step |
| `CkTruncLog` | `checkpoint.rs:3257-3279`, `logical_log.rs:1063-1100`, lock at `core/mvcc/persistent_storage/mod.rs:230` | Under the log lock: the decision, the truncate submit and the writer reset. The blocking kind clears the whole log (`clears_whole_logical_log`, line 1942). If one frame is above the snapshot, the flag-on kinds keep the log. The truncate only changes the live image |
| `CkTruncDone` | `core/io/io_uring.rs:848` | Only with `AsyncLogTruncate`. The truncate completes later, and it can run after a newer append |
| `CkTruncWal`, `CkSyncWal` | `checkpoint.rs:3412-3436`, `wal.rs:5417-5454` on `04d100214b` | Submit the WAL truncate, then sync it. The passive kind skips both |
| `CkGc` | `checkpoint.rs:2167-2217`, `3437-3449` on `81efb0b7e` | Stamps the write set with the WAL position, then applies GC to every chain. The backfill floor limits which stamped versions GC can drop. The GC batches are one step |
| `CkFail` | `cleanup_after_external_io_error` (`checkpoint_state_machine.rs:1039-1075`) | See below |
| `Crash` | none | Keeps fsynced data. A crash can drop an unsynced write, keep it, or tear it. During recovery, an unsynced WAL truncate can survive or leave the old WAL in place |
| `OpenStart` | `maybe_complete_interrupted_checkpoint_nonblock` (`mod.rs:9179`) | The startup decision. It keeps the open flag, whether the WAL had frames, and the header state in `op`. With no WAL frames, replay follows at once |
| `OpenBackfill`, `OpenSyncDb` | `mod.rs:9278`, `mod.rs:9295` | |
| `OpenHeader`, `OpenFsyncLog` | `mod.rs:9341`, `mod.rs:9372` | A crash can tear a new header. A valid header is written again with the same bytes (`mod.rs:9228`, `logical_log.rs:988`), so the model does not tear it |
| `OpenTruncWal`, `OpenSyncWal` | `mod.rs:9450-9464`, `wal.rs:5423-5452` on `353713ec4` | Truncate then sync the WAL after the DB and log syncs |
| `OpenFinish` | `mod.rs:9746-9778` on `353713ec4` | Replay after WAL fsync. A crash during replay has the same files as a crash just before it |

`CkFail` stops a checkpoint at one of the steps from `CkCommit` to
`CkTruncWal`. It stands for an error, `Busy`, or a checkpoint that a caller
drops (`mod.rs:1705`). The checkpoint stops without GC. A committed WAL frame
stays, and after the publish `durable_txid_max` keeps its new value. The
model gives most failures no other effect. These effects are modeled:

- A failure between the pager commit and the publish keeps the WAL frame
  with the old boundary.
- With `LogTruncateErrors`, the log truncate call fails. Unix returns the
  `ftruncate` error from the submit call (`core/io/unix.rs:510`). By then
  `truncate_to_zero` gave the in-memory header a new salt and restarted the
  running CRC, but it keeps the offset (`logical_log.rs:1061-1075`).
- An async truncate that fails after the submit leaves the writer reset and
  the file unchanged.

Power loss can interrupt WAL truncate before its fsync. I/O errors at that
boundary and inside the backfill remain open.

The three checkpoint kinds:

- `blocking`: the passive flag is off. The checkpoint is TRUNCATE and holds
  the blocking lock from the start.
- `passive`: the flag is on. The checkpoint keeps the WAL.
- `truncflag`: the flag is on, and the user runs
  `PRAGMA wal_checkpoint(TRUNCATE)`. Writers do not wait for it.

## Open

The open follows the code in this order.

1. If the WAL has frames and the open is read-only, refuse with "Cannot
   reconcile interrupted MVCC checkpoint in read-only mode" (`mod.rs:9222`).
2. If the WAL has frames, the header is `None` and the passive flag is off,
   refuse with "WAL has committed frames but logical log header is missing"
   on older Turso revisions (`mod.rs:9237`). Current Turso main accepts this
   state with either flag (`085e28f69`, `Fix9770`).
3. If the WAL has frames and the header is `Invalid`, refuse (`mod.rs:9247`).
4. If the WAL has frames, backfill them, fsync the DB file, write a fresh log
   header, fsync the log, truncate the WAL and fsync it. Each is its own step.
   A crash can come between any two.
5. If the header is `Invalid` now, refuse with "Logical log header corrupt and
   no WAL recovery available" (`mod.rs:9633`).
6. Replay the frames with `commit_ts > persistent_tx_ts_max`
   (`mod.rs:9936`), up to the first frame that does not chain. Each version
   keeps the timestamp of its frame. Set the clock to the largest frame
   timestamp (`mod.rs:9857`).

The open does not restore `max_appended_commit_ts`. The model sets `maxApp` to
0 after an open.

## Invariants

- `RecoveryCorrect`: every open that the configuration allows and that
  succeeds gives the committed rows. While the system runs, reads give the
  committed rows.
- `OpenSucceeds`: if the files hold every committed row, every allowed open
  succeeds. The only allowed refusals are the ones that
  `RECOVERY_SEMANTICS.md` states as intended: case 3 and case 5, the invalid
  header.
- `OpenSucceedsWithWal` and `OpenSucceedsStrict`: the same with no stated
  refusals. The first one checks only files with WAL frames.
- `RunCorrect`: while the system runs, reads give the committed rows. It is
  the run half of `RecoveryCorrect`, for NORMAL.
- `DbFileReadsCorrect`: the current version chains and the durable DB file
  together give the committed rows, even if the DB file stops before the WAL.
- `NormalPrefix`: every successful NORMAL open gives the rows of a commit
  point `t` with `floor <= t <= clock`. Both read-only and read-write opens
  enter the check. The WAL sync in `CkBackfill` raises `floor` to the highest
  timestamp it covers. In the hypothetical pager sync control, `CkCommit`
  raises it too. The upper bound includes a commit in flight. When recovery
  finishes, `GoRun` resets `truth`, `hist` and `floor` to the recovered state.
- `NormalPrefixAtClock`: `NormalPrefix` with `t` fixed to the recovered
  timestamp. The rows of a delete equal the rows of an earlier point with
  no row, so `NormalPrefix` alone can match the wrong point.
- `NormalRecoveryStable`: at the first WAL-backed NORMAL open, save the
  timestamp and rows projected from the files. Check that result before
  replay and across a crash that interrupts recovery. The next successful
  open must return the same timestamp and rows, even if the WAL is gone.
- `NoLeak`: after a full-backfill checkpoint succeeds, no chain is left whose every version
  has its last event at or below the snapshot. This check uses profiles with
  no open reader. After a blocking checkpoint with no
  failed pass before it, the store is empty (`DESIGN-rows.md`, "Mode B").

## Historical results before removing the checkpoint log sync

These runs use the model before Turso's `d52ed55ca` change. The current
profiles and replay commands are below.

Bounds: one key, `MaxTs = 3`, two checkpoints, one crash, one checkpoint
failure. `twoCrashes` has two crashes and `MaxTs = 2`. The state counts come
from `make check` and `make variants` with `SPECS=MvccRecovery`.

| Module | Result | States | Meaning |
|---|---|---|---|
| `main` | no error | 206,754 | The code today with PR #9770 off. Checks `RecoveryCorrect` |
| `mainPassive` | no error | 357,952 | The same with the passive flag on at the start |
| `fixed` | no error | 208,721 | PR #9770 and `FixStampBelowBoundary`. Every invariant except read-only opens |
| `fixedPassive` | no error | 366,941 | The same with the passive flag on at the start |
| `twoCrashes` | no error | 61,191 | A crash can stop recovery, and a second crash can follow an open |
| `issue7480` | `OpenSucceeds` fails | 608 | A crash between the log truncate and the WAL truncate of a blocking checkpoint. Known |
| `issue7480Fixed` | no error | 4,004 | PR #9770 fixes it |
| `issue9749` | `OpenSucceeds` fails | 1,270 | An open with the flag off after a passive checkpoint. Known |
| `issue9749Fixed` | no error | 10,356 | PR #9770 fixes it |
| `leadA` | `OpenSucceeds` fails | 1,270 | A passive database that closed cleanly keeps WAL frames. A read-only open refuses. A Rust test failed on that engine revision |
| `leadB` | `OpenSucceedsWithWal` fails | 1,478 | A torn first header write after a passive checkpoint. Every open refuses, but the WAL holds every committed row. Case 3 states this refusal as intended. Needs a header write that tears into bytes that do not decode (not verified). Not reproduced as a crash |
| `leadBStated` | no error | 65,920 | Lead B with the stated refusals allowed |
| `leadBZeros` | no error | 59,155 | If a torn header reads as zeros, the open completes the checkpoint |
| `idea1` | `RecoveryCorrect` fails | 425 | One timestamp for every replayed version brings back a deleted row |
| `idea2` | `NoLeak` fails | 900 | A blocking checkpoint that fails after its publish leaves its versions unstamped. A Rust test failed on that engine revision |
| `idea2Passive` | `NoLeak` fails | 5,182 | The same in passive mode. The precondition audit shows it in Rust |
| `idea2Fixed` | no error | 1,423 | `FixBlockingStoreEmpty` |
| `idea2PassiveFixed` | no error | 42,233 | `FixStampBelowBoundary` |
| `logTruncSplit` | `RecoveryCorrect` fails | 2,793 | Hypothesis for an async backend: the truncate runs after a newer append and erases an acknowledged commit. Not shown in Rust |
| `logTruncError` | `RecoveryCorrect` fails | 2,358 | A log truncate error makes the next acknowledged commit unreadable after a crash. A `LogicalLog` unit test shows the unreadable frame |
| `normal` | no error | 630,679 | As `main` with SyncMode NORMAL. Checks `RunCorrect`, `NormalPrefix` |
| `normalPassive` | no error | 1,268,890 | As `mainPassive` with NORMAL |
| `normalBackfillSkip` | `NormalPrefix` fails | 9,314 | Gap 19: a passive backfill that copies no frame, under NORMAL. A row that a FULL commit made durable is lost after a power loss (second Rust test). The checkpoint truncates the log durably and its WAL frame is not fsynced, so a power loss loses commits that the checkpoint acknowledged. Losing a recent NORMAL commit alone matches SQLite NORMAL, but Turso's own comment says NORMAL still fsyncs on checkpoint (`mod.rs:3540`), and the checkpoint returned OK. A Rust test shows it (`harness/repro/README.md`, `passive-checkpoint-normal-power-loss.patch`, `FINDINGS.md` row 29) |
| `normalBackfillSkipFixed` | no error | 1,971,692 | `FixCkCommitSyncsWal` |
| `fullBackfillSkip` | no error | 617,950 | Control: the same skip under FULL |

The variables `hist` and `floor` stay constant under FULL, and `walDisk`
always equals the WAL length. The counts for failing configs and witnesses
changed, because the new variables change the search order. Passing configs
keep their counts. The run of 2026-11-18 on the Mac checked all 54 configs and
took 342 s.

| Witness module | Check that fails | States |
|---|---|---|
| `reachAppendErased` | `NeverAppendErased` | 511 |
| `reachCkOfReplayedRows` | `NeverCkOfReplayedRows` | 327 |
| `reachCleanCloseWithWal` | `NeverCleanCloseWithWal` | 1,346 |
| `reachCommitInPublishWindow` | `NeverCommitInPublishWindow` | 1,085 |
| `reachCrashInRecovery` | `NeverCrashInRecovery` | 2,558 |
| `reachFailAfterPublish` | `NeverFailAfterPublishBlocking` | 124 |
| `reachFailAfterPublishFlagOn` | `NeverFailAfterPublishFlagOn` | 242 |
| `reachFailBeforePublish` | `NeverFailBeforePublish` | 374 |
| `reachFsyncCoversUnacked` | `NeverFsyncCoversUnacked` | 692 |
| `reachInvalidHeaderWithWal` | `NeverInvalidHeaderWithWal` | 1,299 |
| `reachLogRetained` | `NeverLogRetained` | 279 |
| `reachReplayMany` | `NeverReplayMany` | 412 |
| `reachTruncFlag` | `NeverTruncFlagDone` | 6,652 |
| `reachTruncWindow` | `NeverCrashBetweenLogAndWalTruncate` | 832 |
| `reachWalFramesNoLog` | `NeverWalFramesNoLog` | 1,861 |
| `reachNormalLoss` | `NeverLostUnsynced` | 52 |
| `reachPublishDurableNormal` | `NeverPublishDurableNormal` | 1,038 |
| `reachBackfillSkipped` | `NeverBackfillSkipped` | 663 |
| `reachBackfillSkippedUnsynced` | `NeverBackfillSkippedUnsynced` | 776 |
| `reachBackfillSkippedFixed` | `NeverBackfillSkipped` | 731 |
| `reachBackfillSkippedFull` | `NeverBackfillSkipped` | 744 |
| `repairFixed` | `NeverStampFixUsed` | 11,161 |
| `repairFixedOpen` | `NeverOpenNoLogFlagOffOk` | 14,076 |
| `repairFixedPassive` | `NeverStampFixUsed` | 17,913 |
| `repairFixedPassiveOpen` | `NeverOpenNoLogFlagOffOk` | 26,086 |
| `repairIdea2` | `NeverStampFixUsed` | 895 |
| `repairIdea2Passive` | `NeverStampFixUsed` | 5,230 |
| `repairIssue7480` | `NeverOpenNoLogFlagOffOk` | 1,203 |
| `repairIssue9749` | `NeverOpenNoLogFlagOffOk` | 4,651 |
| `repairLeadBZeros` | `NeverOpenAfterTornFirstAppendOk` | 7,756 |

Each passing configuration has a witness module that must fail a `Never*`
check. A witness requires the full dangerous state, not only an action:

- The `reach*` modules require rows in the pager commit, WAL frames with the
  right header state, or the open flag that the configuration names.
- The `repair*` modules show that the failure state is reached and that the
  repair then runs. For a stamp fix, a checkpoint fails after its publish,
  and a later checkpoint stamps a chain outside its write set. For PR #9770,
  an open starts on WAL frames with no log header, with the flag off, and
  `OpenFinish` ends with the WAL removed and reads equal to the committed
  rows. `repairLeadBZeros` also requires that the last crash tore the header
  of a first append while the WAL had frames.

## Historical Rust results

The tests below came from the initial recovery model. `FINDINGS.md` records
their engine revisions and any reruns.

- `leadA`: a read-only open after a clean close fails with "Cannot reconcile
  interrupted MVCC checkpoint in read-only mode".
- `idea2`: after a failed blocking checkpoint, the next successful one leaves
  one version chain in the store.
- `logTruncError`: a `LogicalLog` unit test makes the truncate call fail, then
  appends a frame. A reader sees 1 frame, not 2. The test drives the log
  directly, not a full commit and crash through SQL.
- `normalBackfillSkip`: the tests in
  `harness/repro/passive-checkpoint-normal-power-loss.patch` found both
  NORMAL and FULL commit loss on Turso main `740300d9d`. Row 29 in
  `FINDINGS.md` records that the FULL test passed on `67717af53` after
  removal of the log sync. The same test discards the unsynced truncate
  along with the unsynced WAL writes.
- `leadB`: not reproduced as a crash. The test writes a damaged log image and
  shows that the open refuses it, which `RECOVERY_SEMANTICS.md` case 3 states
  as intended.
- `logTruncSplit`: a hypothesis for an async backend such as io_uring. The
  Unix truncate completes in the submit call (`core/io/unix.rs:500`), so it
  cannot reorder. Not shown in Rust.

## Checks after removing the checkpoint log sync

`normalBackfillSkip` checks the same prefix rule as `normalPassive`. A
successful zero-frame pass leaves the previous durability floor in place.
The old `reachFsyncCoversUnacked` and `reachPublishDurableNormal` witnesses
belong to the removed checkpoint action.

The read-only open profiles expose the refusal of WAL-backed files, as in
`leadA`. The read-write control enables the passive flag and allows the
stated invalid-header refusals. The strict read-write profile checks those
refusals as counterexamples. The two `NoLeak` profiles use full backfill
and no live snapshots. A skipped backfill in Turso retains unbackfilled
versions using its WAL backfill boundary (`checkpoint.rs:3392-3402`,
`mod.rs:8642-8681`).

| Check | TLC result | Distinct states |
|---|---|---:|
| `normal` | Pass | 198,762 |
| `normalPassive` | Pass | 338,859 |
| `normalBackfillSkip` | Pass | 606,202 |
| `normalBackfillSkipFixed` | Pass | 474,270 |
| `fullBackfillSkip` | Pass | 321,032 |
| `normalReadOnlyOpen` | `OpenSucceeds` fails as expected | 291 |
| `normalReadOnlyOpenWithWal` | `OpenSucceedsWithWal` fails as expected | 276 |
| `normalReadWriteOpenStrict` | `OpenSucceedsStrict` fails as expected | 44 |
| `normalReadWriteOpen` | Pass | 530,119 |
| `normalNoLeak` | `NoLeak` fails as expected | 3,396 |
| `normalNoLeakFixed` | Pass | 20,207 |

All 59 recovery profiles returned their expected results on macOS. The
table uses the targeted run. The count at the first counterexample can vary
with the search order. All four deterministic Quint replays passed. The FULL-commit pinned-reader
test from row 29 and both power-loss controls passed on Turso main
`172b828a9` using the existing test patch. The controls cover FULL with
a pinned reader and NORMAL with backfill.

```sh
cd specs
make recovery
quint test RecoveryTests.qnt --main recoveryFullTests --max-samples 1
quint test RecoveryTests.qnt --main recoveryNormalTests --max-samples 1
```

## Repeated NORMAL power loss

`normalTwoCrashes` allows two power losses, two checkpoint passes and one row
key. Commit timestamps are bounded at 2. The profile checks `NormalPrefix`
and `NormalRecoveryStable` for read-write opens with either passive flag.
`OpenSucceeds` checks availability when the files still match the last
acknowledged rows. `RunCorrect` checks reads after recovery.

The profile uses full backfill. A skipped backfill after a successful open
can leave an unsynced WAL and an unsynced truncate of a previously durable
log. "Repeated NORMAL power loss with a skipped backfill" below checks that
case.

The replay starts with commit 1 in the WAL and both commits in the log.
Recovery syncs the DB at commit 1. Before WAL fsync, a second power loss can
leave either one WAL frame or none. After WAL fsync it leaves none. All three
reopens skip log commit 1 and recover row 2. A fourth replay opens at commit
1, loses a new NORMAL commit, and opens again at the same durability floor.

TLC checked 216,064 states in `normalTwoCrashes` without a violation. The
two FULL and six NORMAL deterministic replays passed on macOS.

```sh
cd specs
make variants SPECS=MvccRecovery ONLY=normalTwoCrashes
quint test RecoveryTests.qnt --main recoveryNormalTests --max-samples 1
```

## Partial passive backfill under NORMAL

On Turso main `81efb0b7e`, a pinned read mark can cap the copy range below the
WAL end (`wal.rs:1209-1232`, `5035-5081`). A nonempty copy syncs the whole
WAL file (`wal.rs:5093-5104`, `5119-5122`). The checkpoint publishes only
the copied frame after it syncs the DB file (`checkpoint.rs:3330-3348`).
GC uses that frame as an upper bound on the versions it can drop
(`checkpoint.rs:2152-2164`, `3392-3402`, `mod.rs:8706-8746`).

With an insert at frame 1 and a delete at frame 2, a copy through frame 1
leaves the row in the DB file. The synced WAL still holds the delete. GC
keeps the in-memory delete so a read over the DB file can hide the row.
A later full backfill lets GC drop the delete. After a crash, startup
backfills the surviving WAL and skips old log records through metadata
timestamp 2 (`mod.rs:9378-9398`, `9793-9795`, `9913`).

The profile models the copy limit as a safe frame number. GC can run after
the pin leaves, with no snapshot open. Each checkpoint pager commit is one
model WAL frame, including its metadata. The positive profile checks
`DbFileReadsCorrect` and the recovery invariants for read-write opens.
The replays check power loss before the DB sync with a surviving log,
power loss after the DB sync with the log lost, and GC after a later full
backfill. The replays assert the recovered timestamp and exact chain.

TLC checked 112,436 states in `normalPartialBackfill` without a violation.
The two FULL and nine NORMAL replays passed on macOS. Replacing the GC
cap with the WAL end caused the partial-backfill delete replay to fail.

```sh
cd specs
make variants SPECS=MvccRecovery ONLY=normalPartialBackfill
quint test RecoveryTests.qnt --main recoveryNormalTests --max-samples 1
```

## Reader snapshots across checkpoint and recovery

A reader pins its pager view before the transaction enters the MVCC
transaction table. The pin fixes the physical read position. Registration
fixes the logical snapshot. A writer can publish between those steps, so
the two positions need separate state. In blocking mode, a reader takes
the checkpoint gate before pinning and holds it for the transaction.
These paths are on Turso main `81efb0b7e` (`core/vdbe/execute.rs:4410-4444`,
`mod.rs:6750-6830,6856-6903`, `checkpoint.rs:2428-2444`).

`ReaderPin` holds the DB file directly or pins the current WAL frame.
Slot 0, the DB-file read lock, prevents any new backfill. A WAL slot caps
the copy at its mark. The copy, WAL sync and DB sync keep the boundaries
described above (`wal.rs:1044-1064,1138-1145,1209-1232,5035-5122`,
`checkpoint.rs:3282-3348`). `ReaderBegin` records the last published
commit and its expected row. A snapshot reads the version chain at that
timestamp and falls back to its pinned physical view.

A registered reader sets the oldest snapshot for GC. Rule 2 can drop an
ended version only if its end is at or below that snapshot. Its checkpoint
and materialization checks still apply. Rule 3 waits until no snapshot is
registered before dropping the last current version. A pager-only WAL
pin counts toward the physical GC floor. An unregistered slot-0 pin keeps
the backfill floor from advancing (`wal.rs:914-927`,
`mod.rs:8053-8066,8689-8746,10617-10631`,
`checkpoint.rs:2151-2209,3392-3449`).

`ReaderEnd` releases the snapshot and pin in one step. A crash clears
both. Turso releases the startup connection's own pin before it
reconciles the WAL. A user reader stays idle during recovery and can
start a new snapshot after the read-write open finishes
(`core/database.rs:1410-1450,1787-1810`,
`mod.rs:5280-5298,9288-9302`).

In the partial-copy replays, a reader at frame 1 still sees row 1 after
commit 2 deletes it. The DB file holds row 1 and the WAL holds the
delete. Under NORMAL, the checkpoint clears the live logical log and
recovery reads the delete from the synced WAL. Under FULL, commit 3
inserts a row before logical-log truncate. The log stays because its
latest append exceeds the checkpoint's bound. Recovery skips log
commits 1 and 2 and replays commit 3. A fresh reader sees row 3
(`checkpoint.rs:1834-1849`, `logical_log.rs:1080-1096`).

The profiles put registration and checkpoint GC between commits. They
model each read and the GC sweep as single steps. With one reader, a
WAL pin also caps backfill, so the checks exercise those bounds together.
The replays use Quint actions and compare literal values, timestamps and
version chains.

TLC checked 100,020 states in `fullWithReader` and 207,388 in
`normalWithReader` without a violation. Each profile bounds commit
timestamps at 2 and allows two checkpoints, one failure and one crash.
All nine new replays and 11 earlier replays passed on macOS. The checks
exercise Rule 2 at a fixed physical floor and the blocking gate in both
directions. Removing the Rule 3 snapshot guard makes
`registeredSnapshotKeepsLastCurrentVersionTest` fail.

```sh
cd specs
make variants SPECS=MvccRecovery ONLY="fullWithReader normalWithReader"
quint test RecoveryTests.qnt --main recoveryFullReaderTests --max-samples 1
quint test RecoveryTests.qnt --main recoveryNormalReaderTests --max-samples 1
```

## Copy before a failed TRUNCATE

This slice covers flag-off MVCC under FULL and NORMAL with one row and
a pager-only pin on a separate connection. An ordinary flag-off reader
takes the checkpoint gate before pinning its pager. A direct pager pin
skips the gate. The checkpoint can take the gate, commit pages to the
WAL, and publish the MVCC durable timestamp with that pin still held
(Turso main `936484848`, `core/mvcc/database/mod.rs:6555-6575` and
`checkpoint.rs:2433-2455,2108-2111,3210-3253`).

A DB-file pin at slot 0 makes WAL lock acquisition return `Busy`
before the copy. A WAL pin caps the copy at its mark. For a nonempty
copy, the checkpoint syncs the whole WAL file before it writes DB
pages. The result returns `Busy` if the copy stops below the WAL end.
A pin at the tail also returns `Busy` when the checkpoint tries to
restart the WAL (`core/storage/wal.rs:1158-1170,1206-1245,5024-5124,5213-5249`).

`PagerPin` shares the copy limit with the existing reader actions
and holds no MVCC snapshot. `CkBackfill` moves a blocking pass with
this pin to `backfillbusy`. A copy advances the NORMAL durability
floor and changes the DB page cache. `CkFail` releases the checkpoint
gate. It skips DB sync, backfill publication, both truncates and
version GC (`checkpoint.rs:3288-3354`, `wal.rs:4344-4347`). Power loss
can keep or discard the dirty DB pages. Recovery uses the durable WAL
in both cases.

In the replay, slot 0 first blocks the copy of the insert of value 1.
The next pin holds the end of that WAL batch. After an update to value
2, the second pass syncs both batches, copies through the pin, then
returns `Busy`. The DB page cache holds 1 and its durable image still
has no row. Under FULL the old logical log survives and recovery skips
its two records. Under NORMAL the durable WAL supplies both batches
when power loss drops the unsynced log. A fresh connection reads 2
after either open. A separate run releases the pin and retries
TRUNCATE. The retry empties the WAL and leaves value 2 in the DB file.

TLC found no violation in 43,429 states under FULL and 84,575 states
under NORMAL. Both profiles bound the model at two commits, three
checkpoints, two failures and one crash. The eight directed runs
check two crash images, a live retry, and a pin at the WAL tail. The
20 existing recovery runs pass. Limiting the WAL sync to the copied
prefix makes the NORMAL recovery replay fail at its WAL durability
assertion.

```sh
cd specs
make variants SPECS=MvccRecovery ONLY="fullFailedTruncate normalFailedTruncate"
quint test RecoveryTests.qnt --main recoveryFullFailedTruncateTests --max-samples 1
quint test RecoveryTests.qnt --main recoveryNormalFailedTruncateTests --max-samples 1
```

### Engine replay of retained DB pages and a WAL tail pin

The slice 6 replay covers the two flag-off Busy paths under FULL and
NORMAL on Turso main `49c6966e7`. The first pass returns Busy under a
DB-file pin and leaves the insert in the WAL. A new direct pager pin
takes the mark for that insert. In the partial-copy case, an update
extends the WAL beyond the pin and the next pass stops at the mark.
In the tail case, there is no update. The copy reaches the tail, then
`restart_log` returns Busy because it cannot lock the pinned mark
exclusively (`core/storage/wal.rs:1158-1170,1206-1245,5213-5249,5397-5400`).

The replay checks the copied frame bound and restart entry in the WAL
trace. In both cases the DB file has dirty pages, published backfill is
zero, the WAL is synced and neither log has been truncated. A DB-only
copy contains row 1 and the insert checkpoint timestamp. The synced DB
image still holds the schema checkpoint timestamp and has no row.

The partial-copy crash keeps the dirty DB pages and only the synced WAL
and logical log. The WAL must replace row 1 with row 2 and advance the
checkpoint timestamp to the update. The tail crash keeps only synced
bytes for all three files. The WAL must recover row 1 and the insert
timestamp. In FULL, the retained logical log reaches its end during
open without adding any MVCC row versions. In NORMAL, the unsynced log
records are absent in the crash image. Both reopens empty the WAL.

The Quint replays now crash after `CkFail` for the kept DB image and
follow the tail Busy through reopen. They check the DB image, WAL,
recovered row, checkpoint timestamp and zero logical-log replay. The
state exploration still permits a crash before failure cleanup.
See [the engine replay commands](../harness/repro/README.md#truncate-busy-recoverypatch).

## Power loss after foreground WAL truncate

On Turso main `04d100214b`, a TRUNCATE checkpoint syncs the DB file after
a nonempty backfill and waits for logical-log truncate before WAL cleanup.
`WalFile::truncate_log` submits the WAL truncate and then its fsync in
separate steps (`checkpoint.rs:3375-3436`, `wal.rs:5417-5454`).
`CkTruncWal` and `CkSyncWal` model those steps. At the boundary, power
loss can keep the truncate or restore the previous synced WAL frames.
The logical log still has its own crash choice.

`ForegroundWalTruncateSafe` requires the synced DB image to contain the
WAL's rows and metadata before the truncate can survive a crash. It
also requires the old WAL image to be durable. The `main` and
`mainPassive` profiles check it with one key, up to three commits,
two checkpoints, one failure and one crash. The flag-off profiles
`fullFailedTruncate` and `normalFailedTruncate` also check it after
earlier Busy exits, with up to two commits, three checkpoints, two
failures and one crash. TLC visited 144,154, 254,825, 51,024 and 86,294
distinct states, respectively, and found no violation.

The two reachability profiles each find a successful NORMAL reopen
after a crash at this boundary, with one commit and one pass. The six
directed runs cover both WAL images under FULL and NORMAL. The retained
WAL supplies a valid recovery input even with an empty logical log.
With the WAL gone, the DB alone supplies row 1 at timestamp 1, and
replay skips any retained log record at that timestamp. The model
folds startup cleanup of a WAL with zero committed frames into the
open (`mod.rs:9181-9191,9239-9248` on the same revision).

Turso's `test_checkpoint_truncates_wal_last` passed on `04d100214b`.
It checks foreground file order. The six replays inject power loss in
Quint.

```sh
cd specs
make check variants SPECS=MvccRecovery ONLY="main mainPassive fullFailedTruncate normalFailedTruncate reachReopenAfterCkSyncWalKept reachReopenAfterCkSyncWalGone"
quint test RecoveryTests.qnt --main recoveryFullFailedTruncateTests --max-samples 1
quint test RecoveryTests.qnt --main recoveryNormalFailedTruncateTests --max-samples 1
```

## Crashes at each recovery step

A read-write open with WAL frames runs these steps in order on Turso main
`4874c76f5` (`core/mvcc/database/mod.rs`): backfill the WAL into the DB file
(`DriveCheckpoint`, 9308-9328), sync the DB file (`AwaitDbFileSync`,
9329-9364), write the log header (`RetryHeader`, 9370-9384), sync the log
(9391-9409), check the header CRC (9410-9433), then truncate and sync the
WAL (`DriveFinalTruncate`, 9435-9450). Log replay follows. The model has one
action for each step: `OpenBackfill`, `OpenSyncDb`, `OpenHeader`,
`OpenFsyncLog`, `OpenTruncWal`, `OpenSyncWal` and `OpenFinish`.

`reachCrashInRecovery` (2,411 states in this run) only shows that some
crash after the header write is reachable. A crash now records the step
it interrupts in `op.crash`. The next open that ends with the committed
rows adds a `ReopenAfter*` event.
Each witness below uses the `twoCrashes` bounds with full sync, passive
checkpoints and PR #9770 on. It must fail its `Never*` check.

| Witness module | Crash point | States |
|---|---|---:|
| `reachReopenAfterBackfill` | Before the WAL copy | 10,721 |
| `reachReopenAfterSyncDb` | After the copy, before the DB fsync | 12,438 |
| `reachReopenAfterSyncDbDropped` | The same, and the crash drops the copied pages | 14,794 |
| `reachReopenAfterHeader` | After the DB fsync, before the header write | 16,377 |
| `reachReopenAfterFsyncLog` | After the header write, before the log fsync | 18,897 |
| `reachReopenAfterTruncWal` | After the log fsync, before the WAL truncate | 23,923 |
| `reachReopenAfterSyncWalKept` | After the WAL truncate, before its fsync; the WAL frames survive | 26,981 |
| `reachReopenAfterSyncWalGone` | The same; the truncate survives | 9,291 |
| `reachReopenAfterReplay` | After the WAL fsync, before replay ends | 9,039 |
| `reachCrashAtFsyncLogTorn` | The crash tears the fresh header written for a missing log | 9,733 |
| `reachReopenAfterFsyncLogTorn` | The same, and the torn header reads as zeros | 38,178 |

With `TornHeaderGarbage` on, a torn fresh header leaves an invalid header
next to WAL frames. Every later open refuses with case 3, which
`RECOVERY_SEMANTICS.md` states as intended. This is the recovery-time form
of `leadB`. If the torn bytes read as zeros, the next open finishes the
checkpoint (`reachReopenAfterFsyncLogTorn`).

The extra `op.crash` values change the state counts of the passing
two-crash profiles: `twoCrashes` checked 76,230 states and
`normalTwoCrashes` 340,449 states, both without a violation. The
one-crash profiles cannot crash during recovery, so their counts do not
change.

```sh
cd specs
make variants SPECS=MvccRecovery ONLY="twoCrashes normalTwoCrashes reachCrashInRecovery \
  reachReopenAfterBackfill reachReopenAfterSyncDb reachReopenAfterSyncDbDropped \
  reachReopenAfterHeader reachReopenAfterFsyncLog reachReopenAfterTruncWal \
  reachReopenAfterSyncWalKept reachReopenAfterSyncWalGone reachReopenAfterReplay \
  reachCrashAtFsyncLogTorn reachReopenAfterFsyncLogTorn"
```

## Rule 3 with two keys on either side of the backfill floor

Passive Rule 3 drops the last current version of a chain only when no
snapshot is open and its materialization frame is at or below the GC floor.
The floor is the lower of the backfill floor and the lowest reader mark
(Turso main `4874c76f5`, `core/mvcc/database/mod.rs:8626-8689`, Rule 3 at
8667-8681, floor at 8341). The earlier replays used one key, so they could
not show one GC pass that drops one current version and keeps another.

`recoveryTwoKeyRule3` replays this with keys `a` and `b`, under FULL and
NORMAL. Both pins are pager pins with no registered snapshot, so the lwm is
`Inf` and only the floor limits Rule 3.

1. Commit `a = 1`. A slot-0 pin blocks the copy of pass 1, which commits
   frame 1 and copies nothing. GC stamps `a` at position 2. The floor is 1,
   so Rule 3 keeps `a`.
2. Commit `b = 2` and pin the WAL at mark 2. Pass 2 commits frame 2 with
   only `b` in its write set. The pin caps the copy at frame 1, so the DB
   file gets `a` and not `b`. GC stamps `b` at position 3. The floor is 2.
   Rule 3 drops `a` and keeps `b`. A read through the DB file still sees
   both rows (`DbFileReadsCorrect`).
3. `walEndFloorLosesB`: a GC floor at the WAL end would also drop `b`, and
   the DB file has no `b`.
4. `fullBackfillDropsB`: pass 3 has no new rows. It copies frame 2, and GC
   then drops `b`.
5. `powerLossAfterSplit`: a power loss after pass 2 keeps the synced WAL.
   Recovery backfills both frames and reads `a = 1` and `b = 2`.

The three FULL and three NORMAL replays pass. Replacing the GC floor with
the WAL end in `CkGc` makes all six fail.

```sh
cd specs
quint test RecoveryTests.qnt --main recoveryFullTwoKeyRule3Tests --max-samples 1
quint test RecoveryTests.qnt --main recoveryNormalTwoKeyRule3Tests --max-samples 1
```

## Read-only opens that read the WAL in place

On Turso main `4874c76f5`, a read-only open with committed WAL frames no
longer refuses. Unless the log header is invalid, it returns before the
header cases and reads the WAL frames in place, as WAL mode does
(`core/mvcc/database/mod.rs:9252-9260`). The pager then sees the rows and
the `persistent_tx_ts_max` that a finished checkpoint would leave in the DB
file, so log replay uses the same boundary. An invalid header still fails
closed (case 3). On `ae2cb7388` the same open refused with "Cannot
reconcile interrupted MVCC checkpoint in read-only mode" (`leadA`,
`FINDINGS.md` row 13).

`ReadOnlyReadsWal` models the new behavior. It drops the `readonly`
refusal and the flag-off `NoLog` refusal for read-only opens. The rows of
the open are the same as for a read-write open of the same files. Every
earlier profile keeps it off, so `leadA`, `normalReadOnlyOpen` and
`normalReadOnlyOpenWithWal` still describe the older engine.

| Module | Result | States |
|---|---|---:|
| `leadAFixed` | No error on `TypeOK RecoveryCorrect OpenSucceeds` | 3,774 |
| `reachReadOnlyWalOpenReplays` | `NeverReadOnlyWalOpenReplays` fails as expected: a read-only open of WAL frames also replays a log record above them | 1,049 |
| `fullReadOnlyReadsWal` | No error on `TypeOK RecoveryCorrect OpenSucceeds` | 294,778 |
| `normalReadOnlyReadsWal` | No error on `TypeOK RunCorrect NormalPrefix OpenSucceeds` | 559,716 |
| `reachReadOnlyWalOpenNormal` | `NeverReadOnlyWalOpen` fails as expected | 292 |

The two profiles use the `normalReadOnlyOpen` bounds with PR #9770 on:
one key, `MaxTs = 3`, two checkpoints of any kind, one crash at any step,
one failure, and skipped passive backfills. So under NORMAL a read-only
open after a power loss also gives a commit point at or above the
durability floor.

The Rust tests in `harness/repro/read-only-open-reads-wal.patch` pass 3 of
3 runs on `4874c76f5`: the lead A test with the passive flag on and off, and
a test where the read-only open must replay an insert and a delete from the
log above the WAL frames. The WAL size does not change.

```sh
cd specs
make variants SPECS=MvccRecovery ONLY="leadA leadAFixed reachReadOnlyWalOpenReplays \
  normalReadOnlyOpen normalReadOnlyOpenWithWal fullReadOnlyReadsWal \
  normalReadOnlyReadsWal reachReadOnlyWalOpenNormal"
```

## Two keys

The one-key profiles compare the recovered value of one row with the
committed history. A later write of the same key hides an earlier commit
that recovery lost, and a delete gives the same value 0 as the empty
table. Two keys expose both cases. Each profile below copies a one-key
profile and sets `Keys = Set("a", "b")`.

| Module | Result | States |
|---|---|---:|
| `fullWithReaderTwoKeys` | No error | 297,015 |
| `normalPartialBackfillTwoKeys` | No error | 326,478 |
| `normalWithReaderTwoKeys` | `NormalPrefix` fails (`FINDINGS.md` row 31) | 10,513 |
| `normalWithReaderTwoKeysFixed` | No error with `FixCkCommitSyncsWal` | 448,171 |
| `reachSplitFloorGc` | `NeverSplitFloorGc` fails as expected: one GC pass drops the last current version of one key and keeps the other above the GC floor | 441,951 |

The `normalWithReaderTwoKeys` counterexample: under NORMAL, commit 1 writes
`b` to the log only. A reader pins slot 0. The passive checkpoint writes
`b` to the WAL without fsync, its backfill copies no frame, and it truncates
the log. Commit 2 writes `a` to a new log. The power loss keeps the log
writes and drops the WAL frame. Recovery replays `a = 2` and has no `b`.
No commit point had `a = 2` and `b = 0`, so the result is not a prefix of
the commit order. The model chooses the survival of each file
independently. POSIX gives no write-back order between files without an
fsync, so this image is legal. The Rust test in
`harness/repro/normal-power-loss-file-order.patch` recovers `[2]` after
commits 1 and 2 on Turso main `4874c76f5`. The deterministic replay is
`recoveryNormalTwoKeyPrefixTests`.

```sh
cd specs
make variants SPECS=MvccRecovery ONLY="fullWithReaderTwoKeys normalPartialBackfillTwoKeys \
  normalWithReaderTwoKeys normalWithReaderTwoKeysFixed reachSplitFloorGc"
quint test RecoveryTests.qnt --main recoveryNormalTwoKeyPrefixTests --max-samples 1
```

## Repeated NORMAL power loss with a skipped backfill

`normalTwoCrashesSkip` is `normalTwoCrashes` with `PassiveBackfillSkips`.
`NormalPrefix` fails in 4,055 states (`FINDINGS.md` row 32). A process
crash keeps commit 1 in the log, and the reopen makes it the durability
floor. A passive pass then writes it to the WAL without fsync, copies no
frame, and truncates the log. A power loss that keeps the truncate and
drops the WAL frame recovers the empty table. This answers the persistence
order question that "Repeated NORMAL power loss" left open: an unsynced log
truncate that reaches disk before the unsynced WAL frame loses a durable
commit. With `FixCkCommitSyncsWal`, `normalTwoCrashesSkipFixed` finds no
error in 498,905 states.

The Rust test makes the commit durable with a FULL commit instead of a
reopen, as in row 29. With the strict image the row survives, which is why
the row 29 test passes since `d52ed55ca`. With the image that keeps the log
truncate it is lost. The replay is
`powerLossKeepsLogTruncateLosesDurableCommitTest` in `recoveryNormalTests`.

```sh
cd specs
make variants SPECS=MvccRecovery ONLY="normalTwoCrashesSkip normalTwoCrashesSkipFixed"
quint test RecoveryTests.qnt --main recoveryNormalTests --max-samples 1
```

## The fix in turso: fsync the WAL before the log truncate

`FixCkCommitSyncsWal` fsyncs the WAL in the pager commit of every NORMAL
checkpoint. The Rust fix in [PR #13154](https://github.com/tursodatabase/turso/pull/13154)
is narrower. A new checkpoint state, `SyncWal`, runs right before
`TruncateLogicalLog` and fsyncs the WAL only if it is dirty. When the WAL
checkpoint copied frames, its own fsync already cleared the dirty flag, so
no extra fsync runs. `FixCkSyncsWalBeforeLogTrunc` models it with the action
`CkSyncWalBeforeTruncLog`: in `trunclog`, if `walDisk` is behind the WAL,
make the WAL durable and raise the NORMAL floor to its last meta row.
`CkTruncLog` waits for that step. A crash between the two keeps the whole
log.

| Module | Result | States |
|---|---|---:|
| `normalWithReaderTwoKeysSyncBeforeTrunc` | No error | 543,685 |
| `normalTwoCrashesSkipSyncBeforeTrunc` | No error | 698,974 |
| `normalBackfillSkipSyncBeforeTrunc` | No error | 670,355 |
| `reachWalSyncedBeforeTruncLog` | `NeverWalSyncedBeforeTruncLog` fails as expected | 912 |

`normalWithReaderTwoKeys` (11,346 states) and `normalTwoCrashesSkip`
(2,959 states) still fail `NormalPrefix` in the same run (2 workers,
2026-12-04).

```sh
cd specs
make variants SPECS=MvccRecovery ONLY="normalWithReaderTwoKeys normalWithReaderTwoKeysSyncBeforeTrunc \
  normalTwoCrashesSkip normalTwoCrashesSkipSyncBeforeTrunc normalBackfillSkip \
  normalBackfillSkipSyncBeforeTrunc reachWalSyncedBeforeTruncLog"
```

## The commit point of a NORMAL open

`NormalPrefix` accepts an open if its rows equal the rows of any commit
point from the durability floor to the clock. A delete makes the rows equal
those of an earlier point, so the check can accept the wrong point.
`reachRowsMatchOtherPoint` reaches such an open (294 states).
`NormalPrefixAtClock` also requires that the point is the recovered
timestamp. It holds in every passing NORMAL profile it was added to:

| Module | States |
|---|---:|
| `normalPassive` | 370,595 |
| `normalTwoCrashes` | 340,449 |
| `normalPartialBackfill` | 112,436 |
| `normalWithReader` | 207,388 |
| `normalWithReaderTwoKeysFixed` | 448,171 |
| `normalTwoCrashesSkipFixed` | 498,905 |

The `normalPassive` count was already 370,595 before this change. The
338,859 in "Checks after removing the checkpoint log sync" is from an
earlier model.

```sh
cd specs
make variants SPECS=MvccRecovery ONLY="reachRowsMatchOtherPoint normalPassive normalTwoCrashes \
  normalPartialBackfill normalWithReader normalWithReaderTwoKeysFixed normalTwoCrashesSkipFixed"
```

## What the model leaves out

- Multiple readers, reader upgrades, preparing dependencies, writer pins,
  and the interval between unregistering a reader and releasing its pin.
- A checkpoint on the reader's own connection, flag-on TRUNCATE with a
  reader or pager pin, per-page I/O failures during backfill, and
  restart-on-write of a fully backfilled WAL.
- Schema changes, root pages, indexes and aborts.
- SyncMode OFF. No fsync runs, so a power loss gives no promise.
- Mixed sync modes per connection (`needs_full_sync`, `mod.rs:1957`).
- A crash that keeps a middle part of the unsynced log or WAL. The model
  keeps none or all of it.
- The commit-path GC (`gc_incremental`).
- The header CRC retry at open and I/O errors at open.
- More than one commit in flight.
