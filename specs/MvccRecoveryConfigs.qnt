// Configurations of MvccRecovery.qnt. Each module sets the constants of one
// configuration. The comment above a module gives the result to expect and
// the invariants to check. The Makefile reads these comments.

// Expect no error: the code today with the fix of PR #9770 off. The first
// process runs with the passive flag off. The user can open with the flag
// on or off, read-write or read-only. A checkpoint can fail at each modeled
// step from the pager commit to the WAL truncate. OpenSucceeds and NoLeak
// fail in the code today: see issue7480, issue9749, leadA, leadB, idea2 and
// idea2Passive.
// Invariants: TypeOK RecoveryCorrect ForegroundWalTruncateSafe
module main {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = false,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: as main, but the first process runs with the passive flag on.
// Invariants: TypeOK RecoveryCorrect ForegroundWalTruncateSafe
module mainPassive {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: PR #9770 and FixStampBelowBoundary are on. Read-only
// opens are left out (leadA; see leadAFixed for Turso main 4874c76f5). The
// torn header refusal is stated (leadB).
// Invariants: TypeOK RecoveryCorrect OpenSucceeds NoLeak
module fixed {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = false,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: as fixed, but the first process runs with the passive flag on.
// Invariants: TypeOK RecoveryCorrect OpenSucceeds NoLeak
module fixedPassive {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: two crashes, so a crash can stop recovery itself and a
// second crash can follow a successful open. The passive flag is on at the
// start, PR #9770 and FixStampBelowBoundary are on, MaxTs is 2.
// Invariants: TypeOK RecoveryCorrect OpenSucceeds
module twoCrashes {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect OpenSucceeds to fail: issue #7480. A blocking checkpoint truncates
// the logical log, then a crash comes before the WAL truncate. The open
// refuses with "WAL has committed frames but logical log header is missing".
// Invariants: OpenSucceeds
module issue7480 {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = false,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: issue7480 with the fix of PR #9770.
// Invariants: TypeOK RecoveryCorrect OpenSucceeds
module issue7480Fixed {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = false,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect OpenSucceeds to fail: issue #9749. A passive checkpoint leaves
// WAL frames and an empty log. An open with the flag off refuses.
// Invariants: OpenSucceeds
module issue9749 {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = true,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: issue9749 with the fix of PR #9770.
// Invariants: TypeOK RecoveryCorrect OpenSucceeds
module issue9749Fixed {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = true,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect OpenSucceeds to fail: lead A. A passive database that closes
// cleanly keeps its WAL frames, because close does not checkpoint in MVCC.
// A read-only open refuses with "Cannot reconcile interrupted MVCC
// checkpoint in read-only mode". The fix of PR #9770 is on.
// Invariants: OpenSucceeds
module leadA {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(true),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = true,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect OpenSucceedsWithWal to fail: lead B. A passive checkpoint truncates
// the log while the WAL keeps its frames. The next commit writes the log
// header with its frame, and a crash tears the header before the fsync.
// Every open refuses with "WAL has committed frames but logical log header
// is invalid", but the WAL holds every committed row. This needs a header
// write that tears into bytes that do not decode (not verified).
// Invariants: OpenSucceedsWithWal
module leadB {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: lead B with the refusals that RECOVERY_SEMANTICS.md
// states as intended (case 3 and case 5). The lead B refusal is case 3.
// Invariants: TypeOK RecoveryCorrect OpenSucceeds
module leadBStated {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: lead B when a torn header reads as zeros or a short
// file, with the flag on. The open sees NoLog and completes the checkpoint.
// Invariants: TypeOK RecoveryCorrect OpenSucceedsWithWal
module leadBZeros {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = false,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect RecoveryCorrect to fail: idea 1. Replay gives every version one
// timestamp. A row inserted in one frame and deleted in the next comes
// back: the delete finds no version that began before it, so it adds a
// tombstone and leaves the insert current.
// Invariants: RecoveryCorrect
module idea1 {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = false,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = true,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NoLeak to fail: idea 2. A blocking checkpoint fails after its
// publish, so its GC does not run. The next checkpoint collects nothing
// for those rows and does not stamp them, so GC keeps them while the key
// gets no new write.
// Invariants: NoLeak
module idea2 {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 0,
    MaxFails = 1,
    InitFlag = false,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NoLeak to fail: idea 2 with the passive flag on. A passive
// checkpoint fails after its publish, and the next one keeps the rows it
// wrote. probe_checkpoint_fails_after_publish.rs of the precondition audit
// shows this in Rust.
// Invariants: NoLeak
module idea2Passive {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 0,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: idea2 with FixBlockingStoreEmpty.
// Invariants: TypeOK RecoveryCorrect NoLeak
module idea2Fixed {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 0,
    MaxFails = 1,
    InitFlag = false,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = true,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: idea2Passive with FixStampBelowBoundary.
// Invariants: TypeOK RecoveryCorrect NoLeak
module idea2PassiveFixed {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 0,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect RecoveryCorrect to fail: a hypothesis for an async I/O backend
// such as io_uring, not shown in Rust. The checkpoint resets the writer
// and submits the log truncate under the log lock. A commit appends at
// offset 0, fsyncs and is acknowledged. The backend then runs the truncate
// after the append and erases it, and a crash loses the commit.
// Invariants: RecoveryCorrect
module logTruncSplit {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = true,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect RecoveryCorrect to fail: the log truncate call of a blocking
// checkpoint fails (Unix returns the ftruncate error). The writer already
// restarted its running CRC from a new salt but keeps its offset. The next
// commit is acknowledged, but replay cannot chain its frame to the header,
// so a crash loses it. A LogicalLog unit test shows the lost frame in Rust.
// Invariants: RecoveryCorrect
module logTruncError {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = false,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = true,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverCrashBetweenLogAndWalTruncate to fail: a blocking checkpoint
// commits rows to the WAL and truncates the log, then a crash comes before
// the WAL truncate.
// Invariants: NeverCrashBetweenLogAndWalTruncate
module reachTruncWindow {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = false,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverWalFramesNoLog to fail: a crash leaves WAL frames and no log
// header.
// Invariants: NeverWalFramesNoLog
module reachWalFramesNoLog {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = true,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverInvalidHeaderWithWal to fail: leadB and leadBStated reach
// files with WAL frames and a header that does not decode.
// Invariants: NeverInvalidHeaderWithWal
module reachInvalidHeaderWithWal {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverCleanCloseWithWal to fail: a clean close leaves WAL frames.
// Invariants: NeverCleanCloseWithWal
module reachCleanCloseWithWal {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(true),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = true,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverFailAfterPublishBlocking to fail: a blocking checkpoint with
// rows fails after its publish.
// Invariants: NeverFailAfterPublishBlocking
module reachFailAfterPublish {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 0,
    MaxFails = 1,
    InitFlag = false,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverFailAfterPublishFlagOn to fail: a passive checkpoint with
// rows fails after its publish.
// Invariants: NeverFailAfterPublishFlagOn
module reachFailAfterPublishFlagOn {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 0,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverFailBeforePublish to fail: mainPassive reaches a checkpoint
// that committed rows to the WAL and stops before its publish, with the
// boundary unchanged.
// Invariants: NeverFailBeforePublish
module reachFailBeforePublish {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverCommitInPublishWindow to fail: in mainPassive a commit is
// acknowledged while a checkpoint with rows waits to publish.
// Invariants: NeverCommitInPublishWindow
module reachCommitInPublishWindow {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverStampFixUsed to fail: in fixed, a checkpoint fails after its
// publish and a later checkpoint stamps those rows with the fix.
// Invariants: NeverStampFixUsed
module repairFixed {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = false,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverOpenNoLogFlagOffOk to fail: in fixed, an open with the flag
// off starts on WAL frames with no log header and finishes recovery with the
// WAL removed and the committed rows.
// Invariants: NeverOpenNoLogFlagOffOk
module repairFixedOpen {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = false,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverStampFixUsed to fail: in fixedPassive, a checkpoint fails
// after its publish and a later checkpoint stamps those rows with the fix.
// Invariants: NeverStampFixUsed
module repairFixedPassive {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverOpenNoLogFlagOffOk to fail: in fixedPassive, an open with the
// flag off finishes recovery after a passive checkpoint, with the WAL
// removed and the committed rows.
// Invariants: NeverOpenNoLogFlagOffOk
module repairFixedPassiveOpen {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverOpenNoLogFlagOffOk to fail: issue7480Fixed finishes recovery
// of the #7480 files with the flag off.
// Invariants: NeverOpenNoLogFlagOffOk
module repairIssue7480 {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = false,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverOpenNoLogFlagOffOk to fail: issue9749Fixed finishes recovery
// of the #9749 files with the flag off.
// Invariants: NeverOpenNoLogFlagOffOk
module repairIssue9749 {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = true,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverOpenAfterTornFirstAppendOk to fail: in leadBZeros a crash
// tears the header of a first append while the WAL has frames. The header
// reads as no header, and the open finishes recovery with the WAL removed
// and the committed rows.
// Invariants: NeverOpenAfterTornFirstAppendOk
module repairLeadBZeros {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = false,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverStampFixUsed to fail: in idea2Fixed the fix stamps the rows
// of the failed checkpoint.
// Invariants: NeverStampFixUsed
module repairIdea2 {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 0,
    MaxFails = 1,
    InitFlag = false,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = true,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverStampFixUsed to fail: in idea2PassiveFixed the fix stamps the
// rows of the failed checkpoint.
// Invariants: NeverStampFixUsed
module repairIdea2Passive {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 0,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverReplayMany to fail: main replays two frames at one open.
// Invariants: NeverReplayMany
module reachReplayMany {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = false,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverCkOfReplayedRows to fail: main checkpoints replayed rows
// after an open.
// Invariants: NeverCkOfReplayedRows
module reachCkOfReplayedRows {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = false,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverLogRetained to fail: mainPassive keeps log frames in a
// checkpoint, because a commit is above the snapshot.
// Invariants: NeverLogRetained
module reachLogRetained {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverTruncFlagDone to fail: mainPassive finishes a TRUNCATE
// checkpoint with rows and the flag on.
// Invariants: NeverTruncFlagDone
module reachTruncFlag {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverCrashInRecovery to fail: twoCrashes crashes after the
// recovery header write and before the WAL truncate.
// Invariants: NeverCrashInRecovery
module reachCrashInRecovery {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverReopenAfterBackfill to fail: a crash before recovery copies the
// WAL into the DB file. The next open finishes with the committed rows.
// Invariants: NeverReopenAfterBackfill
module reachReopenAfterBackfill {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverReopenAfterSyncDb to fail: a crash after the copy and before the
// DB fsync. The next open finishes with the committed rows.
// Invariants: NeverReopenAfterSyncDb
module reachReopenAfterSyncDb {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverReopenAfterSyncDbDropped to fail: a crash before the DB fsync
// that drops the copied pages. The next open finishes with the committed rows.
// Invariants: NeverReopenAfterSyncDbDropped
module reachReopenAfterSyncDbDropped {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverReopenAfterHeader to fail: a crash after the DB fsync and before
// the header write. The next open finishes with the committed rows.
// Invariants: NeverReopenAfterHeader
module reachReopenAfterHeader {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverReopenAfterFsyncLog to fail: a crash after the header write and
// before the log fsync. The next open finishes with the committed rows.
// Invariants: NeverReopenAfterFsyncLog
module reachReopenAfterFsyncLog {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverReopenAfterTruncWal to fail: a crash after the log fsync and
// before the WAL truncate. The next open finishes with the committed rows.
// Invariants: NeverReopenAfterTruncWal
module reachReopenAfterTruncWal {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverReopenAfterSyncWalKept to fail: a crash after the WAL truncate
// and before its fsync that keeps the WAL frames. The next open finishes with
// the committed rows.
// Invariants: NeverReopenAfterSyncWalKept
module reachReopenAfterSyncWalKept {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverReopenAfterSyncWalGone to fail: a crash after the WAL truncate
// and before its fsync that keeps the truncate. The next open finishes with
// the committed rows.
// Invariants: NeverReopenAfterSyncWalGone
module reachReopenAfterSyncWalGone {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverReopenAfterReplay to fail: a crash after the WAL fsync and
// before log replay ends. The next open finishes with the committed rows.
// Invariants: NeverReopenAfterReplay
module reachReopenAfterReplay {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverCrashAtFsyncLogTorn to fail: recovery writes a fresh header for a
// missing log, and a crash tears it before the log fsync. With garbage
// bytes the WAL still has frames, so every later open refuses (case 3).
// Invariants: NeverCrashAtFsyncLogTorn
module reachCrashAtFsyncLogTorn {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverReopenAfterFsyncLogTorn to fail: as reachCrashAtFsyncLogTorn,
// but the torn header reads as zeros. The next open finishes the checkpoint.
// Invariants: NeverReopenAfterFsyncLogTorn
module reachReopenAfterFsyncLogTorn {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = false,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}


// Expect NeverAppendErased to fail: an async truncate erases a newer append.
// Invariants: NeverAppendErased
module reachAppendErased {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = true,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: as main, with SyncMode NORMAL. A commit does not fsync
// the log, and a crash can drop acknowledged commits. The promise is
// NormalPrefix: one commit point, no older than the last promise.
// Invariants: TypeOK RunCorrect NormalPrefix
module normal {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = false,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: as mainPassive, with SyncMode NORMAL. A backfill always
// copies the frames (and fsyncs the WAL).
// Invariants: TypeOK RunCorrect NormalPrefix NormalPrefixAtClock
module normalPassive {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverRowsMatchOtherPoint to fail: as normalPassive. A NORMAL open
// gives rows that also match another commit point, for example an empty
// table after a delete. NormalPrefixAtClock pins the point to the
// recovered timestamp.
// Invariants: NeverRowsMatchOtherPoint
module reachRowsMatchOtherPoint {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: as normalPassive, and a passive backfill can copy no
// frame. The skipped pass does not raise the durability floor.
// Invariants: TypeOK RunCorrect NormalPrefix
module normalBackfillSkip {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error with two NORMAL crashes and full backfill.
// Invariants: TypeOK RunCorrect NormalPrefix NormalPrefixAtClock NormalRecoveryStable OpenSucceeds
module normalTwoCrashes {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NormalPrefix to fail: as normalTwoCrashes, and a passive backfill can
// copy no frame. An open recovers commit 1 from a durable log. A zero-frame
// pass writes it to the WAL without fsync and truncates the log. A power
// loss that keeps the log truncate and drops the WAL frame loses commit 1,
// which was durable (FINDINGS row 32).
// Invariants: NormalPrefix
module normalTwoCrashesSkip {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: as normalTwoCrashesSkip, with FixCkCommitSyncsWal.
// Invariants: TypeOK RunCorrect NormalPrefix NormalPrefixAtClock NormalRecoveryStable OpenSucceeds
module normalTwoCrashesSkipFixed {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = true,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error for passive backfill capped at an intermediate WAL frame.
// Invariants: TypeOK RunCorrect DbFileReadsCorrect NormalPrefix NormalPrefixAtClock OpenSucceeds
module normalPartialBackfill {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 3,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ) as Recovery from "./MvccRecovery"

  action Init = Recovery::Init
  action Next = Recovery::NextWithPartialBackfill
  val TypeOK = Recovery::TypeOK
  val RunCorrect = Recovery::RunCorrect
  val DbFileReadsCorrect = Recovery::DbFileReadsCorrect
  val NormalPrefix = Recovery::NormalPrefix
  val NormalPrefixAtClock = Recovery::NormalPrefixAtClock
  val OpenSucceeds = Recovery::OpenSucceeds
}

// Expect no error under FULL when a pager-only pin makes TRUNCATE fail.
// Invariants: TypeOK RecoveryCorrect DbFileReadsCorrect OpenSucceeds ReaderPinCorrect ReaderLifecycleCorrect BusyBackfillCorrect ForegroundWalTruncateSafe
module fullFailedTruncate {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 3,
    MaxCrashes = 1,
    MaxFails = 2,
    InitFlag = false,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ) as Recovery from "./MvccRecovery"

  action Init = Recovery::Init
  action Next = Recovery::NextWithPagerPin
  val TypeOK = Recovery::TypeOK
  val RecoveryCorrect = Recovery::RecoveryCorrect
  val DbFileReadsCorrect = Recovery::DbFileReadsCorrect
  val OpenSucceeds = Recovery::OpenSucceeds
  val ReaderPinCorrect = Recovery::ReaderPinCorrect
  val ReaderLifecycleCorrect = Recovery::ReaderLifecycleCorrect
  val BusyBackfillCorrect = Recovery::BusyBackfillCorrect
  val ForegroundWalTruncateSafe = Recovery::ForegroundWalTruncateSafe
}

// Expect no error under NORMAL when a pager-only pin makes TRUNCATE fail.
// Invariants: TypeOK RunCorrect NormalPrefixAtClock NormalRecoveryStable DbFileReadsCorrect OpenSucceeds ReaderPinCorrect ReaderLifecycleCorrect BusyBackfillCorrect ForegroundWalTruncateSafe
module normalFailedTruncate {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 3,
    MaxCrashes = 1,
    MaxFails = 2,
    InitFlag = false,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ) as Recovery from "./MvccRecovery"

  action Init = Recovery::Init
  action Next = Recovery::NextWithPagerPin
  val TypeOK = Recovery::TypeOK
  val RunCorrect = Recovery::RunCorrect
  val NormalPrefix = Recovery::NormalPrefix
  val NormalPrefixAtClock = Recovery::NormalPrefixAtClock
  val NormalRecoveryStable = Recovery::NormalRecoveryStable
  val DbFileReadsCorrect = Recovery::DbFileReadsCorrect
  val OpenSucceeds = Recovery::OpenSucceeds
  val ReaderPinCorrect = Recovery::ReaderPinCorrect
  val ReaderLifecycleCorrect = Recovery::ReaderLifecycleCorrect
  val BusyBackfillCorrect = Recovery::BusyBackfillCorrect
  val ForegroundWalTruncateSafe = Recovery::ForegroundWalTruncateSafe
}

// Expect no error under FULL with a user reader and passive checkpoint.
// Invariants: TypeOK RecoveryCorrect DbFileReadsCorrect OpenSucceeds ReaderSnapshotCorrect ReaderPinCorrect ReaderLifecycleCorrect
module fullWithReader {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ) as Recovery from "./MvccRecovery"

  action Init = Recovery::Init
  action Next = Recovery::NextWithReader
  val TypeOK = Recovery::TypeOK
  val RecoveryCorrect = Recovery::RecoveryCorrect
  val DbFileReadsCorrect = Recovery::DbFileReadsCorrect
  val OpenSucceeds = Recovery::OpenSucceeds
  val ReaderSnapshotCorrect = Recovery::ReaderSnapshotCorrect
  val ReaderPinCorrect = Recovery::ReaderPinCorrect
  val ReaderLifecycleCorrect = Recovery::ReaderLifecycleCorrect
}

// Expect no error under NORMAL with a user reader and passive checkpoint.
// Invariants: TypeOK RunCorrect DbFileReadsCorrect NormalPrefix NormalPrefixAtClock NormalRecoveryStable OpenSucceeds ReaderSnapshotCorrect ReaderPinCorrect ReaderLifecycleCorrect
module normalWithReader {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ) as Recovery from "./MvccRecovery"

  action Init = Recovery::Init
  action Next = Recovery::NextWithReader
  val TypeOK = Recovery::TypeOK
  val RunCorrect = Recovery::RunCorrect
  val DbFileReadsCorrect = Recovery::DbFileReadsCorrect
  val NormalPrefix = Recovery::NormalPrefix
  val NormalPrefixAtClock = Recovery::NormalPrefixAtClock
  val NormalRecoveryStable = Recovery::NormalRecoveryStable
  val OpenSucceeds = Recovery::OpenSucceeds
  val ReaderSnapshotCorrect = Recovery::ReaderSnapshotCorrect
  val ReaderPinCorrect = Recovery::ReaderPinCorrect
  val ReaderLifecycleCorrect = Recovery::ReaderLifecycleCorrect
}

// Expect no error: as normalBackfillSkip, and the checkpoint pager commit
// fsyncs the WAL also under NORMAL (FixCkCommitSyncsWal).
// Invariants: TypeOK RunCorrect NormalPrefix
module normalBackfillSkipFixed {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = true,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: control for normalBackfillSkip. As mainPassive with a
// passive backfill that can copy no frame, under SyncMode FULL.
// Invariants: TypeOK RecoveryCorrect
module fullBackfillSkip {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect OpenSucceeds to fail: A read-only open cannot reconcile committed WAL frames.
// Invariants: OpenSucceeds
module normalReadOnlyOpen {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: lead A on Turso main 4874c76f5. A read-only open reads the
// committed WAL frames in place (ReadOnlyReadsWal).
// Invariants: TypeOK RecoveryCorrect OpenSucceeds
module leadAFixed {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(true),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = true,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = true
  ).* from "./MvccRecovery"
}

// Expect NeverReadOnlyWalOpenReplays to fail: as leadAFixed, and the read-only
// open also replays a log record above the WAL boundary.
// Invariants: NeverReadOnlyWalOpenReplays
module reachReadOnlyWalOpenReplays {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(true),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = true,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = true
  ).* from "./MvccRecovery"
}

// Expect no error: as normalReadOnlyOpen on Turso main 4874c76f5, with PR #9770
// and ReadOnlyReadsWal. Crashes can stop any step, and read-only opens
// read the WAL in place.
// Invariants: TypeOK RunCorrect NormalPrefix OpenSucceeds
module normalReadOnlyReadsWal {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = true
  ).* from "./MvccRecovery"
}

// Expect no error: as normalReadOnlyReadsWal under FULL.
// Invariants: TypeOK RecoveryCorrect OpenSucceeds
module fullReadOnlyReadsWal {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = true
  ).* from "./MvccRecovery"
}

// Expect NeverReadOnlyWalOpen to fail: normalReadOnlyReadsWal reaches a
// read-only open of files with WAL frames.
// Invariants: NeverReadOnlyWalOpen
module reachReadOnlyWalOpenNormal {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = true
  ).* from "./MvccRecovery"
}

// Expect OpenSucceedsWithWal to fail: With a valid or absent header, read-only still refuses WAL-backed files.
// Invariants: OpenSucceedsWithWal
module normalReadOnlyOpenWithWal {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = false,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect OpenSucceedsStrict to fail: An invalid header can block a read-write open.
// Invariants: OpenSucceedsStrict
module normalReadWriteOpenStrict {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: With the passive flag on, read-write reconciles an absent header.
// Invariants: OpenSucceeds
module normalReadWriteOpen {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NoLeak to fail: idea2Passive under NORMAL with full backfill.
// Invariants: NoLeak
module normalNoLeak {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 0,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: normalNoLeak with FixStampBelowBoundary.
// Invariants: TypeOK RunCorrect NoLeak
module normalNoLeakFixed {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 0,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = true,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverLostUnsynced to fail: under NORMAL a crash that keeps only
// fsynced data drops an acknowledged commit or an unsynced WAL frame.
// Invariants: NeverLostUnsynced
module reachNormalLoss {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = false,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverBackfillSkipped to fail: a passive backfill copies no frame
// while WAL frames exist (normalBackfillSkip).
// Invariants: NeverBackfillSkipped
module reachBackfillSkipped {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverBackfillSkippedUnsynced to fail: the same, and a WAL frame is
// not durable.
// Invariants: NeverBackfillSkippedUnsynced
module reachBackfillSkippedUnsynced {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverBackfillSkipped to fail: the skip is reachable with
// FixCkCommitSyncsWal on, so normalBackfillSkipFixed passes for a reason.
// Invariants: NeverBackfillSkipped
module reachBackfillSkippedFixed {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = true,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverBackfillSkipped to fail: the skip is reachable under FULL, so
// fullBackfillSkip passes for a reason.
// Invariants: NeverBackfillSkipped
module reachBackfillSkippedFull {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NormalPrefix to fail: normalWithReader with two keys. Under NORMAL
// a commit of key b is only in the log. The checkpoint writes it to the WAL
// without fsync, a slot-0 reader makes the backfill copy no frame, and the
// checkpoint truncates the log. A commit of key a restarts the log. A power
// loss that keeps the log writes and drops the WAL frame recovers a without
// b, which is not a prefix of the commit order (FINDINGS row 31).
// Invariants: NormalPrefix
module normalWithReaderTwoKeys {
  import MvccRecovery(
    Keys = Set("a", "b"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ) as Recovery from "./MvccRecovery"

  action Init = Recovery::Init
  action Next = Recovery::NextWithReader
  val TypeOK = Recovery::TypeOK
  val RunCorrect = Recovery::RunCorrect
  val DbFileReadsCorrect = Recovery::DbFileReadsCorrect
  val NormalPrefix = Recovery::NormalPrefix
  val NormalPrefixAtClock = Recovery::NormalPrefixAtClock
  val NormalRecoveryStable = Recovery::NormalRecoveryStable
  val OpenSucceeds = Recovery::OpenSucceeds
  val ReaderSnapshotCorrect = Recovery::ReaderSnapshotCorrect
  val ReaderPinCorrect = Recovery::ReaderPinCorrect
  val ReaderLifecycleCorrect = Recovery::ReaderLifecycleCorrect
}

// Expect no error: as normalWithReaderTwoKeys, with FixCkCommitSyncsWal.
// Invariants: TypeOK RunCorrect DbFileReadsCorrect NormalPrefix NormalPrefixAtClock NormalRecoveryStable OpenSucceeds ReaderSnapshotCorrect ReaderPinCorrect ReaderLifecycleCorrect
module normalWithReaderTwoKeysFixed {
  import MvccRecovery(
    Keys = Set("a", "b"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = true,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ) as Recovery from "./MvccRecovery"

  action Init = Recovery::Init
  action Next = Recovery::NextWithReader
  val TypeOK = Recovery::TypeOK
  val RunCorrect = Recovery::RunCorrect
  val DbFileReadsCorrect = Recovery::DbFileReadsCorrect
  val NormalPrefix = Recovery::NormalPrefix
  val NormalPrefixAtClock = Recovery::NormalPrefixAtClock
  val NormalRecoveryStable = Recovery::NormalRecoveryStable
  val OpenSucceeds = Recovery::OpenSucceeds
  val ReaderSnapshotCorrect = Recovery::ReaderSnapshotCorrect
  val ReaderPinCorrect = Recovery::ReaderPinCorrect
  val ReaderLifecycleCorrect = Recovery::ReaderLifecycleCorrect
}

// Expect no error under FULL with a user reader and passive checkpoint.
// Two keys, so one GC pass can treat their chains differently.
// Invariants: TypeOK RecoveryCorrect DbFileReadsCorrect OpenSucceeds ReaderSnapshotCorrect ReaderPinCorrect ReaderLifecycleCorrect
module fullWithReaderTwoKeys {
  import MvccRecovery(
    Keys = Set("a", "b"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ) as Recovery from "./MvccRecovery"

  action Init = Recovery::Init
  action Next = Recovery::NextWithReader
  val TypeOK = Recovery::TypeOK
  val RecoveryCorrect = Recovery::RecoveryCorrect
  val DbFileReadsCorrect = Recovery::DbFileReadsCorrect
  val OpenSucceeds = Recovery::OpenSucceeds
  val ReaderSnapshotCorrect = Recovery::ReaderSnapshotCorrect
  val ReaderPinCorrect = Recovery::ReaderPinCorrect
  val ReaderLifecycleCorrect = Recovery::ReaderLifecycleCorrect
}

// Expect no error for passive backfill capped at an intermediate WAL frame.
// Two keys, so one GC pass can treat their chains differently.
// Invariants: TypeOK RunCorrect DbFileReadsCorrect NormalPrefix OpenSucceeds
module normalPartialBackfillTwoKeys {
  import MvccRecovery(
    Keys = Set("a", "b"),
    MaxTs = 2,
    MaxCheckpoints = 3,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ) as Recovery from "./MvccRecovery"

  action Init = Recovery::Init
  action Next = Recovery::NextWithPartialBackfill
  val TypeOK = Recovery::TypeOK
  val RunCorrect = Recovery::RunCorrect
  val DbFileReadsCorrect = Recovery::DbFileReadsCorrect
  val NormalPrefix = Recovery::NormalPrefix
  val NormalPrefixAtClock = Recovery::NormalPrefixAtClock
  val OpenSucceeds = Recovery::OpenSucceeds
}

// Expect NeverSplitFloorGc to fail: with two keys, one GC pass drops the
// last current version of one key and keeps the other above the GC floor.
// Invariants: NeverSplitFloorGc
module reachSplitFloorGc {
  import MvccRecovery(
    Keys = Set("a", "b"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ) as Recovery from "./MvccRecovery"

  action Init = Recovery::Init
  action Next = Recovery::NextWithReader
  val TypeOK = Recovery::TypeOK
  val RunCorrect = Recovery::RunCorrect
  val DbFileReadsCorrect = Recovery::DbFileReadsCorrect
  val NormalPrefix = Recovery::NormalPrefix
  val NormalPrefixAtClock = Recovery::NormalPrefixAtClock
  val NormalRecoveryStable = Recovery::NormalRecoveryStable
  val OpenSucceeds = Recovery::OpenSucceeds
  val ReaderSnapshotCorrect = Recovery::ReaderSnapshotCorrect
  val ReaderPinCorrect = Recovery::ReaderPinCorrect
  val NeverSplitFloorGc = Recovery::NeverSplitFloorGc
  val ReaderLifecycleCorrect = Recovery::ReaderLifecycleCorrect
}

// Expect NeverReopenAfterCkSyncWalKept to fail: the old WAL survives after a foreground
// TRUNCATE under NORMAL, and open recovers the committed row.
// Invariants: NeverReopenAfterCkSyncWalKept
module reachReopenAfterCkSyncWalKept {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 1,
    MaxCheckpoints = 1,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = false,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect NeverReopenAfterCkSyncWalGone to fail: the WAL stays empty after a foreground
// TRUNCATE under NORMAL, and open recovers the committed row.
// Invariants: NeverReopenAfterCkSyncWalGone
module reachReopenAfterCkSyncWalGone {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 1,
    MaxCheckpoints = 1,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = false,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: as normalTwoCrashesSkip, with FixCkSyncsWalBeforeLogTrunc, the
// form of the fix in turso: fsync a dirty WAL right before the log truncate.
// Invariants: TypeOK RunCorrect NormalPrefix NormalPrefixAtClock NormalRecoveryStable OpenSucceeds
module normalTwoCrashesSkipSyncBeforeTrunc {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 2,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = true,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: as normalBackfillSkip, with FixCkSyncsWalBeforeLogTrunc, the
// form of the fix in turso: fsync a dirty WAL right before the log truncate.
// Invariants: TypeOK RunCorrect NormalPrefix
module normalBackfillSkipSyncBeforeTrunc {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = true,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}

// Expect no error: as normalWithReaderTwoKeys, with FixCkSyncsWalBeforeLogTrunc, the
// form of the fix in turso: fsync a dirty WAL right before the log truncate.
// Invariants: TypeOK RunCorrect DbFileReadsCorrect NormalPrefix NormalPrefixAtClock NormalRecoveryStable OpenSucceeds ReaderSnapshotCorrect ReaderPinCorrect ReaderLifecycleCorrect
module normalWithReaderTwoKeysSyncBeforeTrunc {
  import MvccRecovery(
    Keys = Set("a", "b"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = true,
    ReadOnlyReadsWal = false
  ) as Recovery from "./MvccRecovery"

  action Init = Recovery::Init
  action Next = Recovery::NextWithReader
  val TypeOK = Recovery::TypeOK
  val RunCorrect = Recovery::RunCorrect
  val DbFileReadsCorrect = Recovery::DbFileReadsCorrect
  val NormalPrefix = Recovery::NormalPrefix
  val NormalPrefixAtClock = Recovery::NormalPrefixAtClock
  val NormalRecoveryStable = Recovery::NormalRecoveryStable
  val OpenSucceeds = Recovery::OpenSucceeds
  val ReaderSnapshotCorrect = Recovery::ReaderSnapshotCorrect
  val ReaderPinCorrect = Recovery::ReaderPinCorrect
  val ReaderLifecycleCorrect = Recovery::ReaderLifecycleCorrect
}

// Expect NeverWalSyncedBeforeTruncLog to fail: with FixCkSyncsWalBeforeLogTrunc
// the fsync before the log truncate runs, so normalBackfillSkipSyncBeforeTrunc
// passes for a reason.
// Invariants: NeverWalSyncedBeforeTruncLog
module reachWalSyncedBeforeTruncLog {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking", "passive", "truncflag"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = true,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"
}
