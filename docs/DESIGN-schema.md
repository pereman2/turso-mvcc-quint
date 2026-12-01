# Schema changes and table ids under the passive checkpoint

This section describes how the passive checkpoint creates and destroys the
B-trees of tables and indexes. It also describes how readers find the right
B-tree at the same time, and how recovery rebuilds the tables after a crash.
The Quint model `MvccPassiveSchema.qnt` states the same design formally.
Quint checks it with the TLC model checker (`quint verify --backend tlc`).

## Names and placeholders

A `CREATE TABLE` or `CREATE INDEX` in MVCC mode does not create a B-tree. The
object gets a negative table id, and its `sqlite_schema` row stores the same
negative number as its root page. This is a placeholder. A later checkpoint
creates the real B-tree and gives the object a positive root page. A `DROP`
does not free pages either. A later checkpoint destroys the B-tree, and the
pager puts its pages on the free list. A later create can reuse such a page.

Four places hold schema state.

| State | Contents | Code |
|-------|----------|------|
| Version store rows of `sqlite_schema` | One row per object with its root page, a begin and an end timestamp | `MvStore::rows` |
| Root bindings | One `RootEntry {root_page, begin, end, materialized_at}` per table id | `MvStore::table_id_to_rootpage` |
| Shared schema | Parsed objects with their root pages, and `dropped_root_pages` | `Database::schema` |
| B-tree | Pages, and the `sqlite_schema` rows that a checkpoint wrote | WAL and database file |

Two counters tell a reader that its compiled statement is stale.

- The schema cookie in the database header. Every DDL commit changes it
  (`publish_committed_tx`).
- `schema_generation`. Every checkpoint publish that changes root pages bumps
  it (`publish_checkpointed_schema_roots`).

## Table ids and recovery

`get_next_table_id` (mod.rs:5394) hands out negative table ids, starting
right below the root pages that exist. When a checkpoint gives a table the
page `P`, `bump_next_table_id_below` (mod.rs:4771) moves the next id below
`-P`. It cannot move ids that are already in use.

A logical log record of a row carries a table id. If the table has a root page `P`
at commit time, `canonical_log_id` (mod.rs:2458) writes `-P`. If it has no
root page yet, it writes the temporary id. The record of a `CREATE` carries the
`sqlite_schema` row, whose rootpage is the temporary id.

Recovery has two steps. Bootstrap reads the B-tree `sqlite_schema` rows and
gives each table with root page `P` the table id `-P` (mod.rs:5383). Then
recovery replays the log records above `persistent_tx_ts_max`. Take a `CREATE` record
with a negative rootpage. That number can already be the id of a table with a
page. Then recovery panics (mod.rs:10224). A row record goes to the table whose id it carries.

## Indexes

An index is a schema object with its own B-tree. `CREATE INDEX` makes one.
A `UNIQUE` or non-rowid `PRIMARY KEY` in `CREATE TABLE` also makes one. The
index gets its own temporary id from `get_next_table_id`. It also gets its
own `sqlite_schema` row with `type = 'index'`. The checkpoint creates its B-tree with
`SpecialWrite::BTreeCreateIndex` and destroys it with `BTreeDestroyIndex`
(`collect_table_row_versions`, checkpoint_state_machine.rs:1386). An insert
into a table writes the index rows in the same transaction. The same log
record carries them, each with the id of its own object
(`canonical_log_id`).

Recovery does not know whether an id belongs to a table or to an index.
Bootstrap gives the object with page `P` the id `-P`, whatever its kind. A
row record goes to the object whose id it carries. So when a temporary id
`-N` of one object equals `-P` of another object, the row lands in the
wrong B-tree. If the other object is an index, a table row lands in an
index B-tree (#7960).

## ALTER TABLE

`ALTER TABLE ... ADD COLUMN` updates the table's `sqlite_schema` row with a
new SQL text (`translate_update_for_schema_change`, core/translate/update.rs:147,
called from core/translate/alter.rs:1532). In MVCC an update ends the old
row version and inserts a new version with the same rowid and a new version
id. The new version copies the `rootpage` column from the old version that
the `ALTER` transaction reads. Before a checkpoint publishes the table's
page, that is the temporary id. The `ALTER` also bumps the cookie.

The checkpoint walks the versions of a `sqlite_schema` row oldest first
(`maybe_get_checkpointable_versions`, checkpoint_state_machine.rs:1079). Take
an ended version and the version after it. If both have the same B-tree
identity (the same kind and `rootpage`), the list keeps only the newer one
(`is_schema_metadata_only_rewrite`, line 617). Otherwise the ended version
counts as a `DROP` and the newer version as a `CREATE`.

The publish patches the payload of one version only: the version with the
version id that the checkpoint collected (`existing.id == vid` in
`publish_checkpointed_schema_roots`, line 2046). If that version has an end,
the publish adds the root to `dropped_root_pages`
(`ended_created_roots`).

## The header cookie

The checkpoint stages the page 1 header in `CommitPagerTxn`, with the schema
cookie of that moment (checkpoint_state_machine.rs:3262). The publish window
writes the staged header over `global_header` (line 2199).

## A DDL commit

1. The statement runs. The connection makes a copy of the shared schema and
   changes the copy. `DROP TABLE` of a table with a positive root adds the
   root to `dropped_root_pages` in the copy (`op_drop_table`,
   core/vdbe/execute.rs:13749). `CREATE` inserts a live binding with no root
   page (`insert_table_id_to_rootpage`).
2. The commit takes its timestamp and enters `Preparing`. Other readers can
   now see its row changes.
3. `publish_committed_tx` publishes the header with the new cookie.
4. `publish_schema_if_newer` installs the connection's copy as the shared
   schema, because its version is newer (`Database::update_schema_if_newer`).

## The checkpoint, schema part

The steps below add to the steps in `DESIGN.md`.

1. Snapshot. The checkpoint builds a schema at `snapshot_ts`
   (`BuildLocalSchemaView`) and keys each index by the binding that owns its
   root page at `snapshot_ts` (checkpoint_state_machine.rs:2577).
2. Collect. A `sqlite_schema` row that changed in `(old boundary, snapshot_ts]`
   gives a special write (`collect_table_rows`, checkpoint_state_machine.rs
   ~1380-1475).
   - A create with a negative root gives `BTreeCreate`. A drop that committed
     after `snapshot_ts` is clamped to "live", so the B-tree is still created
     (`maybe_get_checkpointable_versions`, line 1104).
   - A drop of a negative root gives `RootMapOp::Remove`. No B-tree exists.
   - A drop of a positive root gives `BTreeDestroy`, for the binding that
     owned the page at the drop timestamp (`resolve_dropped_binding`). When no
     binding owned it, the checkpoint skips the drop.
3. Write. `BTreeCreate` calls `btree_create` and stages `RootMapOp::Alloc`
   (`ckpt_rootmap_alloc`, `staged_roots`). `BTreeDestroy` calls
   `btree_destroy`, records the page in `freed_root_pages`, and stages
   `RootMapOp::Retire` with the drop timestamp. Rows of a table that this pass
   destroys are not written.
4. Commit. One pager transaction writes the pages and the `sqlite_schema` rows
   as WAL frame `F`.
5. Publish, under the clock lock (`apply_passive_publish_window_ordered`).
   - Apply every `Retire` and `Remove`, then every `Alloc`. An `Alloc` is
     `record_rootpage_alloc` with `begin = snapshot_ts`, followed by
     `publish_rootpage_visible`, which sets `materialized_at = F`.
     `record_rootpage_alloc` also ends any other live binding of the same page.
   - `publish_checkpointed_schema_roots` patches the payload of each created
     `sqlite_schema` row to the positive root. It keeps the row's begin and end
     (#7956). It rewrites negative roots to positive in the shared schema. It
     removes from `dropped_root_pages` only the pages that this pass freed
     (#7957). It adds the root of a created object whose row already has an
     end (#7956). It bumps `schema_generation`.
6. Finish. `gc_rootpage_entries(lwm)` drops ended bindings with `end <= lwm`.

## How a reader opens a table

1. The `Transaction` opcode compares the connection's schema with the shared
   schema and reads `schema_generation` (`mvcc_begin_schema_generation`).
2. The pager pins a WAL read mark.
3. `begin_tx` runs under the clock lock. If `schema_generation` moved, it
   returns `SchemaUpdated`. If a DDL commit is `Preparing` and has not
   published its cookie, it returns `Busy`
   (`exclusive_tx_has_unpublished_schema_cookie`). Then it takes `begin_ts`
   and the header.
4. The `Transaction` opcode compares the header cookie with the cookie of the
   compiled schema. A mismatch gives `SchemaUpdated`.
5. `MvccLazyCursor::new` maps the compiled root page to a table id at
   `begin_ts` (`try_get_table_id_from_root_page_at`). A negative root is the
   table id. A positive root maps to the binding with that page that is live
   or ends after `begin_ts`, the one with the lowest end. No binding gives
   `SchemaUpdated` (cursor.rs:620).
6. The B-tree side of the cursor opens the B-tree only when
   `is_btree_readable_at` holds: the binding covers `begin_ts`
   (`begin <= begin_ts < end`) and `materialized_at <= read_mark`
   (`is_btree_allocated`, cursor.rs:833).

## What the model checks

The model has two tables, the pages 2 and 3, one reader, DDL commits, row
inserts, one checkpoint at a time and GC. Each table has at most one row,
which its own commit inserts after `CREATE`. A WAL frame holds the full image
of every page and the B-tree `sqlite_schema` rows. A create gets any free
page, so the model covers every allocation order. The checkpoint processes
tables in any order, so a destroy and a create that reuses the page can
happen in one pass. Table ids, root pages, the rootpage column, the header
cookie and the ids in log records are numbers, as in the code.

Three constants add parts that the main configuration leaves out to keep
it small. Their off value removes the part from the model.

- `Indexes` and `IdxTable`: the objects in `Indexes` are indexes of the table
  `IdxTable`. `CREATE INDEX` runs only while the table has no row, so every
  index row comes from a table insert. `DROP TABLE` runs only after its
  indexes are dropped. Off: `Indexes = Set()`.
- `Alters`: `ALTER TABLE ADD COLUMN`, at most once per table. The table's
  `sqlite_schema` row then has two versions, each with its own `rootpage`
  column (`cat.get(o).r1` and `cat.get(o).r2`). Off: `false`.
- `GuardFrozenMark`: every statement of a transaction reads pages at the WAL
  mark that its begin pinned. When it is off, each new statement reads pages
  at the newest frame, but `is_btree_readable_at` still uses the begin mark.

It checks these properties in every reachable state.

- `ReadsCorrect`: a reader reads only its own table's pages, and gets the
  row of its table at `begin_ts`. A read of a table that does not exist at
  `begin_ts` must fail.
- `OpenCorrect`: no reader panics (an unmapped page in
  `MvccLazyCursor::new`, or a negative page in the pager). No open fails for
  a table that the reader's snapshot sees.
- `NoSharedOwner`: no page has two live bindings, and no two tables share a
  temporary id.
- `RecoveryCorrect`: if the process crashes now, recovery does not panic.
  It rebuilds every table that the log has as committed, and the row of each
  one. Each table in the B-tree catalog points at its own page, and every
  allocated page belongs to a table in the catalog. A replayed `ALTER`
  record keeps the table on its page.
- `PagesAccounted`: every allocated page is a root of the shared schema or is
  in `dropped_root_pages`, so `integrity_check` does not report it.
- `CookieNotBehind`: the header cookie is never behind the cookie of the
  shared schema.
- `KindsMatch`: a row record that recovery replays, and a root page that a
  reader opens, resolve to an object of the same kind and the same table. No
  table row lands in an index B-tree, and no index row lands in a table
  B-tree.
- `NoLiveDestroy`: no checkpoint destroys the B-tree of an object that is
  not dropped at the checkpoint's snapshot.
- `SchemaRowCurrent`: the current `sqlite_schema` row of a live table points
  at the table's live B-tree. A negative `rootpage` is right only while the
  table has no page.

A committed write that is lost after a crash breaks `RecoveryCorrect`.

## Configurations

The counts below describe earlier configurations. The checkpoint-stop results
near the end of this file describe the current configurations.

The configurations are modules in `MvccPassiveSchemaConfigs.qnt`. The
module `main` is the design: every special case
of the code is on, and every `Fix*` constant applies one fix. It has
`MaxTs = 4` and two checkpoint passes. It keeps `Indexes = Set()` and
`Alters = false`, and it also checks `KindsMatch`, `NoLiveDestroy` and
`SchemaRowCurrent`.

TLC visits both orders of the two tables. With `MaxTs = 4`, TLC finds
15,985,399 distinct states and no error. That run takes about 17 minutes on
2 workers.

The code today is the design with every `Fix*` constant set to `false`
(the module `codeToday`). TLC finds a `RecoveryCorrect` error after 640
distinct states. The variants `issue*` switch off one fix each. All
variants use `MaxTs = 4`, except `indexes`.

| Fix | What it does | Issue | Variant | Invariant that fails without it |
|-----|--------------|-------|---------|-------------------------------|
| `FixDisjointIds` | Temporary ids come from a range that no page number reaches. | #11501 | `issue11501` | `RecoveryCorrect` (recovery panics) |
| `FixPersistIds` | The B-tree keeps each table's temporary id, and bootstrap maps that id to the table too. | #11502 | `issue11502` | `RecoveryCorrect` (a row is lost) |
| `FixHeaderCookieMax` | The publish never lowers the header cookie (the patch in the issue). | #11499 | `issue11499` | `CookieNotBehind` |
| `FixInnerTxChecks` | An inner transaction (`nextval`) checks the generation and the cookie like a normal begin. | #11500 | `issue11500` | `ReadsCorrect` |
| `FixDdlRebases` | A DDL commit changes only its own table in the shared schema. It does not install its full copy of the schema. | #8004 | `issue8004` | `PagesAccounted` |
| `FixDisjointIds` | The same fix as for #11501: no temporary id can name the page of an index. | #7960 | `issue7960` | `KindsMatch` (a row lands in a B-tree of another kind) |
| `FixAlterPatch` | The publish patches every version of the `sqlite_schema` row that still carries the temporary id, and only a `DROP` puts the root in `dropped_root_pages`. | #8077 | `issue8077`, `issue8077Row` | `NoLiveDestroy`, `SchemaRowCurrent` |
| `FixAlterRecovery` | Recovery maps a replayed `sqlite_schema` update whose `rootpage` is a temporary id to the table that bootstrap knows by that id. It needs `FixPersistIds`. | #11751 | `noAlterRecovery` | `RecoveryCorrect` (recovery panics) |
| `FixPermanentLogId` | A row record keeps the permanent id, and core writes that id into the object map. It needs `FixPersistIds`. | Gap 12 | `permanentIdOnly` | `StableIdsDistinct`, when `FixDisjointIds` is off |

The id fixes and `FixAlterRecovery` are design statements, not patches.
Each one closes its issue in the model. Other fixes can close them too, for example a log record
that names the table by its `sqlite_schema` row.

Two main-check configurations switch on the parts that the main
configuration leaves out, with all fixes on. TLC must find no error.

- `indexes`: table `t1` and index `i1`, `MaxTs = 5`. TLC explores
  7,878,718 distinct states and finds no error.
- `alter`: two tables with `Alters`, `MaxTs = 4`. This size was not
  checked. With `MaxTs = 3`, TLC finds 5,084,599 distinct states and no
  error.

With `Indexes = Set()`, `Alters = false` and `GuardFrozenMark = true`, the
model is the model from before these parts were added. `noAllocRetiresStale`
gives 15,985,399 distinct states and no error.

## The rules

Each row is one special case of the code today. "Needed" means this: when
the case is off, TLC finds the error in the last column. "Not shown needed"
means that TLC finds no error with the case off at these bounds. It does not
mean that the case is safe to delete. The variant files are modules in
`MvccPassiveSchemaConfigs.qnt`.

| Rule | Code | Without it | Variant |
|------|------|------------|---------|
| S1. The B-tree side opens a B-tree only at `materialized_at <= read_mark`. | `is_btree_readable_at` | Needed. `ReadsCorrect` fails: a reader pinned frame 0, began after the snapshot, and opens the page of a new table after the publish. At its mark the page is free. | `noMatCheck` |
| S2. The binding must cover `begin_ts` from below (`begin <= begin_ts`). | `RootEntry::covers` | Not shown needed. A reader pins its mark before it takes `begin_ts`, so `materialized_at <= read_mark` already gives `begin <= begin_ts`. | `noCoversBegin` |
| S3. The binding must cover `begin_ts` from above (`begin_ts < end`). | `RootEntry::covers` | Not shown needed. Only a reader with a stale schema can open a dropped table after its drop, and the cookie check stops it. | `noCoversEnd` |
| S4. `BTreeDestroy` retires the binding and keeps it. | `ckpt_rootmap_retire` | Needed. `ReadsCorrect` fails: a reader opened the table before the destroy. GC dropped the row from the version store. The destroy removes the binding, so the cursor does not open the B-tree, and the read finds no row. | `noRetire` |
| S5. `gc_rootpage_entries` drops a retired binding only at `end <= lwm`. | `gc_rootpage_entries` | Needed. `ReadsCorrect` fails in the same way as S4. | `noBindingGcLwm` |
| S6. `record_rootpage_alloc` ends a stale live owner of the reused page. | `record_rootpage_alloc` | Not shown needed. Every destroy stages `Retire` or `Remove` for the old owner in the same publish window, and the window applies them before `Alloc`. | `noAllocRetiresStale` |
| S7. An unmapped root page gives `SchemaUpdated`, not a panic. | `MvccLazyCursor::new` | Not shown needed. With S8 and S9 the cursor never meets an unmapped page. | `noOpenFallback` |
| S8. `begin_tx` returns `Busy` while a DDL commit has not published its cookie. | `exclusive_tx_has_unpublished_schema_cookie` | Needed (#9955). `ReadsCorrect` fails: a reader begins after a `DROP` took its timestamp but before the cookie changed, and reads the dropped table. | `noBusy` |
| S9. The cookie of the header must equal the cookie of the compiled schema. | `Transaction` opcode | Needed. `ReadsCorrect` fails. This is the SQLite rule, not a passive special case. | `noCookieCheck` |
| S10. If `schema_generation` moved, `begin_tx` returns `SchemaUpdated`. | `begin_tx_with_schema_generation_and_checkpoint_read_guard` | Not shown needed for reads. A statement with a negative root maps to its table id, and the cursor takes the page from the binding (S16). | `noGenerationGate` |
| S11. The publish patches the `sqlite_schema` payload and keeps its end. | `publish_checkpointed_schema_roots` | Needed (#7956). `RecoveryCorrect` fails: a `DROP` commits after the snapshot. The publish puts back the collected row without the end. The next pass does not destroy the table, and a crash brings it back. | `noPatchKeepsEnd` |
| S12. The publish adds the root of a created object that is already dropped to `dropped_root_pages`. | `ended_created_roots` | Needed (#7956). `PagesAccounted` fails. | `noEndedCreated` |
| S13. The publish clears only the roots that this pass freed. | `freed_root_pages` | Needed (#7957). `PagesAccounted` fails: a `DROP` that commits after the snapshot adds its root, and the publish clears it while the page is still allocated. | `noFreedOnly` |
| S14. GC keeps the rows of a new B-tree until every reader mark reaches its creation frame. | `rootpage_gc_protected`, `GuardRootGcProtected` (off in main) | Not shown needed. The stamp gives each written version the same `materialized_at` as the binding, and GC already checks it against the same floor (`StampsAtOrAfterBinding`). PR #11794 deletes the guard and asserts this invariant on each chain in GC. Gap 21: with row updates and GC in steps, the guard on gives the same states as the guard off (`gcSampleUpdatesRootGuard`). | `reachRootGuardFires` |
| S15. A binding with `materialized_at = STAGED` is never readable. | `is_btree_readable_at` | Not modeled. `Alloc` and `publish_rootpage_visible` run in one clock-locked window, and the model applies them in one step. The check matters only for a reader without a WAL mark, whose mark is `STAGED` (`read_tx_mark`). The model has no such reader. | none |
| S16. If the B-tree becomes readable, a cursor with a negative root takes the page from the binding. | `is_btree_allocated` (cursor.rs:833, commit 367362427) | Needed (#8537). `OpenCorrect` fails: a cursor opened before the publish seeks the negative root. | `issue8537` |
| S17. The `TruncateWal` assert looks only at this pass's staged roots, not at the whole schema. | `CheckpointState::TruncateWal` (line 3481) | Needed. With the code's DDL commit, the shared schema can keep a negative root after the publish gave it a page. A scan of the whole schema then fires. | `reachOwnedNegative` |
| S18. Indexes are keyed by the binding that owns their root at `snapshot_ts`. | `BuildLocalSchemaView` | Not switched off. The model gives an index the same binding, create and destroy steps as a table, and keys its rows by its own object. | none |
| S19. `resolve_dropped_binding` picks the binding that covers the drop timestamp. | `resolve_dropped_binding` | Modeled, not switched off. Not verified. | none |
| S20. An ended `sqlite_schema` version followed by a version with the same `rootpage` is not a `DROP`. | `is_schema_metadata_only_rewrite` (line 617) | Modeled with `Alters`, not switched off. It compares raw `rootpage` values, so a temporary id and the page of the same table count as two B-trees (#8077). | none |
| S21. Every statement of a transaction reads pages at the WAL mark of its begin. | `Transaction::read_mark`, the pager read lock | Needed. `ReadsCorrect` fails: a reader begins, an insert commits, a checkpoint writes the row, and the reader's next statement reads the row from the new frame. This is the symptom of #8087. With catalog reads, the same switch gives the symptoms of #8093 and #8094. | `noFrozenMark`, `issue8093`, `issue8094` |
| S22. GC drops a `sqlite_schema` version only when its stamp is at or below the floor. | `gc_version_chain` (`materialized_for_readers`) | Needed. `CatalogReadsCorrect` fails: a `DROP` commits, a reader begins with a mark below the frame that destroys the table, and GC drops the chain at the end of that pass. The reader's B-tree still has the table. | `noCatalogGcFloorOnly`, `noCatalogGcFloor` |
| S23. Rule 2 needs `e <= lwm`, and Rule 3 needs no open transaction. | `gc_version_chain` | Not shown needed. The model scans in one atomic step, so it cannot show the race that the code comment names (mod.rs:8623-8628). | `noCatalogGcLwm` |

Reachability checks fail as they must. Another table reuses a freed page
(`reachReuse`). A reader reads the old owner of a reused page through an old
read mark (`reachOldOwner`). Recovery replays a row record above a
checkpoint boundary (`reachReplaysRow`). A reader gets `Busy`, and it gets
`SchemaUpdated` from the cookie check and from the generation check.

## Open issues

Each counterexample below is the trace that TLC prints for the variant.

In this section, "reproduced" means that a variant fails the named invariant
for an issue that people had already reported. The model did not discover
these issues. `FINDINGS.md` lists what the model found and what it only
reproduced.

- #11501, reproduced (`issue11501`, `RecoveryCorrect`). `CREATE t1` gets id -2
  and commits. `CREATE t2` gets id -3 and prepares. A checkpoint with the
  snapshot before `t2` gives `t1` page 3. `t2` commits after the snapshot, so
  its record stays in the log. On a crash, bootstrap gives `t1` the id -3, and
  the replay of `t2` with rootpage -3 panics.
- #11502, reproduced (`issue11502`, `RecoveryCorrect`). `CREATE t1` commits with
  id -100. A checkpoint takes its snapshot. `INSERT INTO t1` commits. `t1` has
  no root page yet, so the record carries -100. The checkpoint gives `t1`
  page 2 and commits. On a crash, bootstrap knows `t1` only as -2, and the row
  record with -100 finds no table. The row is lost. With `FixDisjointIds` off
  as well, the id can name another table, as in the issue.
- #11499, reproduced (`issue11499`, `CookieNotBehind`). A checkpoint stages the
  header with cookie 0 at its pager commit. A `CREATE` commits with cookie 1.
  The publish writes cookie 0. The lost `INSERT` in the issue is a second bug
  in the retry loop of `Statement`, which the model leaves out.
- #11500, reproduced (`issue11500`, `ReadsCorrect`). A statement compiles against
  `t1`. `DROP t1` commits. The statement's inner transaction begins at a new
  snapshot without a schema check and reads `t1`, which its snapshot does not
  have. With a reused page, the same path reads another table, as in the
  issue. The model shows the read side only, not the write of `nextval`.
- #8004, reproduced (`issue8004`, `PagesAccounted`). `CREATE t1` commits.
  `DROP t1` runs and copies the schema, where `t1` has no page, so it records
  no dropped root. A checkpoint creates the B-tree of `t1` on page 2, because
  the drop came after its snapshot, and the publish adds 2 to
  `dropped_root_pages`. The drop commits and installs its copy. Page 2 is
  allocated, but nothing names it. The same overwrite also turns published
  roots back into negative ones (`reachOwnedNegative`).
- #8537, reproduced only with its fix switched off (`issue8537`,
  `OpenCorrect`). The variant switches S16 off. The code that this file maps has
  S16 (commit 367362427), so the issue looks fixed here.
- #7960, reproduced (`issue7960`, `KindsMatch`). `Indexes = {i1}` on table
  `t1`, with `FixDisjointIds` and `FixPersistIds` off. `CREATE TABLE t1`
  commits with id -2. `CREATE INDEX i1` takes id -3 and prepares. A
  checkpoint takes its snapshot before `i1` and gives `t1` page 3. `i1`
  commits. `INSERT INTO t1` logs the table row with -2 and the index row
  with -3. On a crash, bootstrap gives `t1` the id -3, so the index row lands
  in the table B-tree. TLC finds this mirror image first. The issue has the
  other direction, where the index gets the page and a table row lands in
  the index. `KindsMatch` fails in both directions. `FixDisjointIds` alone closes it: with
  `FixPersistIds` still off, a probe run finds no `KindsMatch` error in
  2,232,934 distinct states. The row is then lost as in #11502, and
  `FixPersistIds` closes that. `indexes` has both fixes and no error.
- #8077, reproduced (`issue8077` with `NoLiveDestroy`, and `issue8077Row`
  with `SchemaRowCurrent`). The variant has `Alters` on and `FixAlterPatch` off.
  `CREATE t1` commits at 1 with id -100. `ALTER t1` reads version 1, writes
  version 2 with rootpage -100, and prepares at 2. A checkpoint takes the
  snapshot 1. The `ALTER` commits. The checkpoint creates the B-tree of
  `t1` on page 2 from version 1, and the publish patches only version 1.
  The next checkpoint sees version 1 (page 2) end at 2, followed by version
  2 (-100). The roots differ, so it destroys page 2 and creates a new empty
  B-tree. The row of `t1` is gone. A run of the Rust test from the issue at
  24c03ed9a still fails with the same symptom.
- The Rust tests of #8087, #8091, #8092, #8093 and #8094 pass at 24c03ed9a
  (five runs each). #8093 and #8094 are still open on GitHub. The fixing commits are not
  identified. In the model, the read mark that a transaction pins at its
  begin protects the reader of #8087. `noFrozenMark` switches
  that off, and TLC reproduces the trace of #8087. A reader begins at 2. An
  `INSERT` commits at 3. A checkpoint writes the row. The reader's next
  statement reads the row from the new frame. #8091 (a replacement table on
  the reused page) and #8092 (a destroyed page) are the same kind of read
  through a newer frame. TLC reports only the first trace, so these two
  are not verified one by one. `reachOldOwner` shows that a reader with a frozen mark
  reads the old owner of a reused page. #8093 and #8094 read `sqlite_schema`
  rows. The section "Catalog reads and catalog GC" below models them:
  `issue8093` and `issue8094` show their symptoms with `GuardFrozenMark`
  off. The fixing commits are still not identified, so the model does not
  show the cause.

## Findings

Some of these results reproduce issues that people had reported. Others come
from the model alone. Each result is a lead for a code change, and each change
needs its own test in the Rust code first. A lead that has no Rust test stays a
lead. `FINDINGS.md` gives the verdict for each one.

1. The open issues #11501, #11502, #11499, #11500 and #8004 each give a
   counterexample in the model of the code today, and each fix above closes
   its issue in the model. People had reported all five before the model
   existed, so the model reproduced them. It did not discover them.
2. #11502 is not fixed by keeping ids and pages apart. A row record that a
   commit logs between the checkpoint snapshot and the publish still carries
   the temporary id, and after the checkpoint no table has that id at
   recovery. Recovery must know the temporary id of a checkpointed table, or
   the log record must name the table in a way that survives the checkpoint.
3. Six special cases are not shown needed at these bounds: S2, S3, S6, S7,
   S10 and S14. "Not shown needed" means that TLC finds no error with the case
   off. It does not mean that the case is safe to delete. Each one has a reason
   in the table above. The model leaves out
   writes through stale roots, index rows and readers without a WAL mark.
   Some of these cases can still be needed there. S10 is the most likely.
4. S7 (`try_get_table_id_from_root_page_at` returning `None`) is never
   reached in the model. Its comment describes a reader that begins between a
   drop's commit timestamp and its cookie publish. S8 (#9955) closed that
   window later.
5. #8077 has two causes. The publish patches one version of the
   `sqlite_schema` row by its version id, so the `ALTER` version keeps the
   temporary id. Also, `is_schema_metadata_only_rewrite` compares raw
   `rootpage` values. So the next checkpoint reads a page and then a
   temporary id of the same table as a `DROP` plus a `CREATE`. The first
   pass also puts the live root into `dropped_root_pages`, because version 1
   has an end. `FixAlterPatch` closes all three in the model.
6. An `ALTER` that commits after a checkpoint snapshot and before its
   publish logs the `sqlite_schema` row with the temporary id. No patch in
   memory can change that record. After a crash, recovery replays it above
   the boundary. In the code today, no table has that id, so the table gets
   a new empty id and loses its page. With `FixPersistIds`, the id names the
   checkpointed table, and recovery panics as in #11501. Recovery must treat
   such a record as an update of that table (`FixAlterRecovery`). Issue #11751
   reports this. Its Rust test fails 3 of 3 runs. The fix is not verified in
   Rust.
7. #8087, #8091, #8092, #8093 and #8094 pass at 24c03ed9a. In the model the
   frozen read mark of the transaction (S21) protects the reader of #8087.
   The model does not check #8091 and #8092 one by one. With
   `GuardFrozenMark` off, `issue8093` and `issue8094` show the symptoms of
   #8093 and #8094 (section "Catalog reads and catalog GC").

## Catalog reads and catalog GC

The feature constant `CatalogReads` adds catalog scans and catalog GC. Off,
the model has the same states as before. The configuration `catalog` is the
design with catalog reads. `make variants` runs it, not `make check`.

A reader with an open transaction can run a new statement that scans
`sqlite_schema` (`ReaderReadCatalog`). The scan goes through the dual cursor.
For each row it returns the version that is visible at `begin_ts`, and the
B-tree row from page 1 unless the chain hides it. A version hides the B-tree
row when it is visible, or when it ended before `begin_ts`
(`is_btree_invalidating_version`, mod.rs:11065-11121). A version that begins
after `begin_ts` does not hide it. In passive mode the chain always decides,
because `btree_covers_chain_for_snapshot` returns false (mod.rs:6076-6078).
Page 1 is always readable: table id -1 has a live binding with
`materialized_at = ORIGIN`. The B-tree side reads page 1 at the WAL mark of
the statement. With `GuardFrozenMark` this is the mark of the begin.

The variable `scat[o]` holds the chain of the `sqlite_schema` row of `o`.
`gone` says that GC dropped it. `mat` is the `materialized_at` stamp of its
newest state. `tomb` says that a `DROP` or `ALTER` ran after GC dropped the
chain. The code then inserts a tombstone (a version with no begin) for the
B-tree row (mod.rs:5759-5809). So the old state comes from the B-tree.

- `DdlExec` writes a version with a TxID, and the stamp goes back to none
  (`set_end`, mod.rs:10989-11002). `DdlPrepare` resets it again for the
  commit.
- `CheckpointFinish` stamps each row whose newest committed event is in the
  window of the pass, with the frame of the pass (`StampCatalog`). A row
  with an open DDL is not stamped. Then it runs the GC rules on every row,
  as `GcTableRows` and the passive `Finalize` sweep do. Their floor counts
  the readers that pinned a pager mark and the new `backfill_floor`
  (`gc_floor_reader_mark`, checkpoint_state_machine.rs:2237-2250).
- `GcCatalog(o)` is one pass of `gc_incremental`. Its floor counts the
  registered readers, `backfill_floor`, and the read mark of an open DDL
  transaction (`compute_min_reader_mark`).
- Both use the same rules (`CatGcOk`). The stamp must be at or below the
  floor (`GuardCatalogGcFloor`). A dropped row also needs `d <= lwm`
  (Rule 2). A live row needs no open reader and no open DDL transaction
  (Rule 3), because an open transaction holds `lwm` below `MAX`
  (mod.rs:7995-8007). An open DDL never holds Rule 2 back: it began after
  every committed drop.
- An open DDL transaction holds the WAL mark of its begin, and the passive
  backfill stops at it (`ddl.mark`). So `backfill_floor` stays below a frame
  that the DDL cannot see. The row spec has the same rule as
  `WritersPinMarks`. The trace replay showed the need: without the rule, the
  spec dropped a catalog chain that the engine kept, because the engine
  floor stayed at frame 0. Only the catalog configurations have this rule,
  so the other configurations keep their state counts. They allow a higher
  `backfillFloor` than the engine.

Two invariants check the scan.

- `CatalogReadsCorrect`: a scan returns one row for each object that exists
  at `begin_ts`, and no other row (#8093).
- `CatalogNoTwoGenerations`: a scan never returns a dropped object together
  with an object created at or after the drop (#8094).

TLC ran each configuration with 4 workers. The counts are distinct states.
The variants that must fail and the reachability checks use `MaxTs = 3` or
4, a bound that reaches their state. `catalog` uses 4. A check that fails stops at
the first violation that a TLC worker finds, so its count changes a little
from run to run.

| Configuration | Expect | Result |
|---|---|---|
| `catalog` | No error | No error, 35,436,959 distinct states (`MaxTs = 4`) |
| `issue8093` | `CatalogReadsCorrect` fails | Fails, 32,638 distinct states |
| `issue8094` | `CatalogNoTwoGenerations` fails | Fails, 298,668 distinct states |
| `noCatalogGcFloor` | `CatalogReadsCorrect` fails | Fails, 60,041 distinct states |
| `noCatalogGcFloorOnly` | `CatalogReadsCorrect` fails | Fails, 18,661,949 distinct states (`MaxTs = 4`) |
| `noCatalogGcLwm` | No error | No error, 32,201,711 distinct states (`MaxTs = 4`) |
| `reachCatalogNewer` | `NeverCatalogNewer` fails | Fails, 29,682 distinct states |
| `reachCatalogGenerations` | `NeverCatalogGenerations` fails | Fails, 345,088 distinct states |
| `reachCatalogFromBtree` | `NeverCatalogFromBtree` fails | Fails, 69,232 distinct states |
| `reachCatalogGcDropped` | `NeverCatalogGcDropped` fails | Fails, 55,749 distinct states |
| `reachCatalogTomb` | `NeverCatalogTomb` fails | Fails, 20,363 distinct states |

`issue8093` and `issue8094` switch `GuardFrozenMark` off. A new statement
then reads page 1 at the newest frame. In `issue8093` a table that was
created after the reader's begin is in that frame, and its version begins
after `begin_ts`, so it does not hide the B-tree row. In `issue8094` the
frame has the new table and not the dropped one. The scan returns the old
table from the version store and the new one from the B-tree. The code at
the pinned rev keeps the mark of the begin for every statement (mod.rs:6757,
core/vdbe/execute.rs:4335-4337). The reach traces of both shapes conform on
the engine at 0c9fe0dd9, with readers that begin with `BEGIN CONCURRENT` as
in the issues. The engine was not run with one table name used twice. Both
issues are still open on GitHub.

`noCatalogGcFloorOnly` switches off only the floor check. At `MaxTs = 4`,
`CatalogReadsCorrect` fails. A `DROP` commits. The commit does not bump
`schema_generation`. Only the publish of the checkpoint that destroys the
table does, and the reader compiles before that publish. The reader begins
after the `DROP`, with a mark below the frame that destroys the table. GC at the end of that pass drops the chain, and the
reader's B-tree still has the table. At `MaxTs = 3` TLC found no error
(4,685,845 distinct states), because the trace needs four timestamps. A
round of review found this. `noCatalogGcFloor` also switches off the
generation gate (S10), which gives a shorter trace at `MaxTs = 3`.

`noCatalogGcLwm` finds no error only because the model scans
`sqlite_schema` in one atomic step. The code needs `lwm == MAX` for Rule 3
because a dual-cursor scan can lose a row when the chain empties during the
scan (mod.rs:8623-8628). So this result is not evidence that the guard can
go.

## Mode T publish, the checkpoint owner and GC in steps

Three constants add paths that the main configuration leaves out. Main keeps
`Mode = "passive"` and `GcSamplesFirst = false`. It sets
`CheckpointOwnerReaders = true` with `FixRefuseCheckpointOwner = true`, so the
owner pick never passes its guard. Main stays at 21,177,855 distinct states.
The Rust lines below are at the pinned rev `0c9fe0dd94c1`. `csm.rs` is
`core/mvcc/database/checkpoint_state_machine.rs`.

### Mode T publish

`Mode` is `"passive"` or `"truncateFlagOn"` (`PRAGMA wal_checkpoint(TRUNCATE)`
with the passive flag on). In passive mode the publish is one step, because
`apply_passive_publish_window_ordered` runs the whole window in the clock
callback, and `begin_tx` takes the same clock (csm.rs:2208-2228,
mod.rs:6760). In mode T the code calls `apply_checkpoint_publish_window`
with no clock lock (csm.rs:3321-3324), so a `begin_tx` can run between its
parts. The model splits it into four steps
(`MvccPassiveSchema.qnt:1077-1146`):

| Action | Code | What it does |
|---|---|---|
| `CheckpointPublishRoots` | csm.rs:2169-2190 | Retire, remove and alloc the root map operations, and make the new bindings readable |
| `CheckpointPublishHeader` | csm.rs:2194-2199 | Replace the header cookie |
| `CheckpointPublishSchema` | csm.rs:2021-2136 | Patch the `sqlite_schema` payload and the shared schema |
| `CheckpointPublishGen` | csm.rs:2137-2147 | Bump `schema_generation` |

The code returns before the generation bump when the schema has nothing to
publish (csm.rs:2065-2070), so the model goes to `published` directly then.
The `checkpoint_publish_in_progress` bit does not hold back a begin: only
`try_begin_passive_publish_window` reads it (mod.rs:7957-7968). The
`PublishPending` value covers `committed`, `roots` and `header`, and
`PagesAccounted` and `SchemaRowCurrent` use it, because the root map and the
shared schema differ between those steps by design.

The TRUNCATE backfill needs every read lock free. `checkpoint_wal` passes
Busy up in this mode (csm.rs:3386-3405). So `CheckpointBackfill` needs no
pinned reader and no DDL mark, and `CheckpointFail("published")` is enabled
on Busy even with `CheckpointFailures` off. WAL restart and the final
blocking GC sweep (csm.rs:3532-3535) are not modeled.

Results (4 workers, `MaxTs = 4`):

| Configuration | Expect | Result |
|---|---|---|
| `truncateFlagOn` | No error | No error, 28,866,833 distinct states |
| `reachBeginMidPublish` | `NeverBeginsMidPublish` fails | Fails, 9,569 distinct states |
| `truncateNoRefreshRoot` | `OpenCorrect` fails | Fails, 31,630 distinct states |
| `truncateTwoReaders` (2 readers, 1 pass, 1 page) | No error | No error, 22,911,262 distinct states (1,023 s) |
| `truncateCatalog` (`CatalogReads = true`, `MaxTs = 3`, 2 passes) | No error | No error, 5,506,435 distinct states (117 s) |
| `reachCatalogAfterTruncate` (`CatalogReads = true`, `MaxTs = 3`, 2 passes) | `NeverCatalogAfterTruncate` fails | Fails, 160,009 distinct states (8 s) |

A reader that compiled before the schema step meets a negative root of a
table that this pass created. `GuardRefreshRoot` maps it through the binding,
and the materialized check hides the page from a mark below the frame. A
reader with the positive root of a destroyed table is stopped by the cookie
check. So the missing clock wrapper costs only a spurious `SchemaUpdated` at
these bounds. Without `GuardRefreshRoot`, `OpenCorrect` fails
(`truncateNoRefreshRoot`). The model merges R1 to R4 and S1 with S2. A
split between R1 and R2 is not verified. The model keeps `Alters` off in mode
T.

`truncateCatalog` turns `CatalogReads` on in mode T at `MaxTs = 3` (2 tables,
2 pages, 1 reader, 2 passes) and checks `CatalogReadsCorrect`,
`CatalogNoTwoGenerations` and the other schema invariants. `RdState.afterTruncate`
stays false outside mode T with `CatalogReads`, so existing configurations keep
their state counts. `reachCatalogAfterTruncate` shows that a new ordinary reader prepares and
begins after a successful TRUNCATE checkpoint finishes (`backfillFloor > 0`,
`ck.pc == "idle"`, `not(inner)`). The reader then scans `sqlite_schema` and
reads the checkpointed table row from the B-tree after `CheckpointFinish`
drops its version chain.

#### Readers between the publish steps

`reachBeginMidPublish` showed only a begin between two publish steps. With
`TrackMidPublish = true`, `ReaderPrepare`, `ReaderOpen`, `ReaderRead` and
`ReaderBegin` record in `seen` each step that runs after the roots, header or
schema step and before the next one. The constant is off in every other
configuration, so their state counts stay the same. Each witness below must
fail (4 workers, the bounds of `reachBeginMidPublish`: 2 tables, 2 pages, 1
reader, 1 pass, `MaxTs = 4`). A run stops at the first violation, so its state
count changes from run to run; `reachBeginMidPublish` stopped at 7,877 states
this time.

| Witness | What it shows | Result |
|---|---|---|
| `reachPrepareMidRoots`, `reachPrepareMidHeader`, `reachPrepareMidSchema` | A statement compiles after that step | Fail as expected, 1,626, 3,879 and 9,033 states |
| `reachOpenMidRoots`, `reachOpenMidHeader`, `reachOpenMidSchema` | A cursor opens after that step | Fail as expected, 11,407, 21,521 and 55,275 states |
| `reachReadMidRoots`, `reachReadMidHeader`, `reachReadMidSchema` | A read runs after that step | Fail as expected, 28,481, 48,073 and 112,416 states |
| `reachReadMidRefresh` | A reader that compiled a temporary id reads mid-publish through the binding that the roots step made readable (`GuardRefreshRoot`) | Fails as expected, 22,920 states |
| `reachSchemaUpdatedGenCurrent` | `begin_tx` refuses a statement compiled against the current shared schema: it prepared between the schema step and the generation step | Fails as expected, 64,631 states |

So every reader step is reachable between every two publish steps at the
bounds of `truncateFlagOn` (which has `MaxCheckpoints = 2`, so it holds these
paths too), and there `ReadsCorrect` and `OpenCorrect` hold.
`truncateTwoReaders` adds a second reader with one page (with two pages TLC passed 10 GB of queue in 45 minutes and was stopped): one reader runs between the steps
while the other holds a snapshot and makes the TRUNCATE backfill fail with
Busy.

The engine agrees. `harness/repro/mode-t-mid-publish-readers.patch` adds
probe points at the three places inside `apply_checkpoint_publish_window`
(checkpoint.rs:2077-2127 at turso main 4874c76f5: roots at 2092-2113, header
at 2116-2122, schema at 1940-2069, generation at 2070) and runs a reader on
another connection there. A new statement, a statement prepared before the
pass and a statement prepared there and run after the pass all read the right
rows at each point, for a table that this pass gives its root page and for a
table that already had one. The only cost is one reprepare, as
`reachSchemaUpdatedGenCurrent` predicts. At the generation point the engine
reprepares for a reason that the model does not have: the connection compiles
against its own copy of the schema, and `mvcc_begin_schema_generation` sees
that `Database::schema` changed with the same version (connection.rs:1883).
The model compiles against `Database::schema` directly.

### The checkpoint owner

An explicit checkpoint (`Connection::checkpoint`) can run on the connection of
a reader between two statements of its transaction
(`begin_explicit_checkpoint` refuses only an active statement,
connection.rs:2590). A `nextval` inner commit starts the auto-checkpoint on
the reader's connection while the outer snapshot stays in `txs`
(execute.rs:14384-14420, mod.rs:3698-3721). The pager commit then ends the
connection's WAL read lock, which is the owner's pin (pager.rs:3474-3475).
The MVCC snapshot of the owner stays in `txs`, so `compute_lwm` and the
reader mark still count it.

The model keeps these two apart. `RdState.unpinned` says that the pager
commit ended the pin, and `Pinned` excludes such a reader. `Registered` does
not change. `CkState.owner` is picked in `CheckpointStart`, and
`InnerCommitCheckpoint` starts a passive pass with `auto = true`. The owner
runs nothing while its pass runs. `FinishCatalog` uses the marks of `Pinned`
and `Registered`, as `gc_floor_reader_mark` does (csm.rs:2237-2250).

`CheckpointOwnerReaders` turns the owner path on. `FixRefuseCheckpointOwner`
refuses a pass on the connection of a pinned or registered reader. The main
configuration has both on, so it has no owner path.

| Configuration | Expect | Result |
|---|---|---|
| `ownerCatalog` | `CatalogReadsCorrect` fails | Fails, 502,406 distinct states |
| `reachAutoCheckpointOwner` | `NeverAutoCheckpointOnReader` fails | Fails, 4,463 distinct states |
| `ownerRows` | No error | No error, 2,621,152 distinct states (`MaxCheckpoints = 1`) |

`ownerCatalog` is the shape of #8093. A DDL creates `t1`, `r1` pins mark 0
and begins, a DDL creates `t2`, a checkpoint on `r1` writes frame 1 and ends
the pin, the backfill copies frame 1 into the database file, and `r1` scans
`sqlite_schema` at mark 0. The scan returns `t2`. Table reads cannot show
this bug in this spec. A frame is a full image, so a reader at mark 0 never
passes `materialized_at <= mark`. The row spec has per-key frames and shows
the read (`rustFixOwner`). The mark that the owner uses for its next
statement is not modeled. A Rust reproduction is not verified.

### GC in steps

`GcSamplesFirst` splits a `gc_incremental` call (mod.rs:8279-8404 at turso
main `4874c76`) into `GcSample`, any number of `GcApply` and
`GcApplyCatalog`, `GcIndexPhase` and `GcEnd`. `GcSample` takes the lwm and
the floor before any chain lock. `gc_chain_now` computes a sampled `MAX`
again (mod.rs:8239-8258). `GuardGcRechecksIdleLwm` models this: with it off,
a sampled idle lwm stays. The chain budget needs no state, because a call
that visits fewer chains is the same as a budget that stops early.

### Row updates and the row GC rules (gap 21)

The first version of this spec had a row that is inserted once and never
changes, so Rules 1 and 2 of `gc_version_chain` found nothing in a row
chain. The feature constant `RowUpdates` adds `UpdateRow`: an `UPDATE`
ends the current version of a row and adds a new one, once per row. Off,
the spec is as before, and the old configurations keep their state spaces.

- `Gc` and `GcApply` run Rules 2 and 3 on a row chain (`GcRowChain`,
  mod.rs:8626-8689). Rule 2 drops a version that ended at `e <= lwm` once
  its `materialized_at` is set and at or below the floor. Rule 3 then drops
  the one version left when it is current, stamped for every reader, and
  no transaction is open.
- Rule 1 drops a version with no begin and no end. A rollback removes the
  versions of its transaction and clears the end it set
  (`rollback_version_chain`, mod.rs:7283), so such a version is a B-tree row
  that the store loaded and a rolled-back delete ended. The spec loads no
  B-tree row into the store, so Rule 1 never applies.
- The stamp follows the terminal event of a version: its end, else its
  begin (`stamp_chain_materialized`, mod.rs:8695).
- A reader skips the B-tree row when a version ended before its begin, as
  `BtreeRowValid` in the row spec.
- With `RowUpdates`, `CheckpointFinish` runs the row GC of the pass.
  `TruncateWal` samples the lwm (checkpoint.rs:3413), `GcTableRows` stamps
  and collects the chains of the write set without `rootpage_gc_protected`
  (checkpoint.rs:2175-2245), and `Finalize` collects every chain with it
  (checkpoint.rs:3470, mod.rs:8524). No yield point lies between
  `TruncateWal` and `Finalize`, and `GcTableRows` yields only after 1024
  rows, so this GC belongs to the one step.
- `GuardRootGcProtected` adds `rootpage_gc_protected` (mod.rs:10562) to
  `Gc`, `GcApply` and the `Finalize` sweep. Turso main still has the guard.
  The main configuration keeps it off, as S14 says.
- `GuardRowGcLwm` and `GuardRowGcFloor` turn off the two terms of Rule 2.

The gap 21 configurations have one table, 1 reader, 5 timestamps and 2
passes. TLC runs with 4 workers.

| Configuration | Expect | Result |
|---|---|---|
| `rowUpdates` | No error | No error, 673,853 distinct states, 43 s |
| `rowUpdatesLarge` (2 readers, 6 timestamps) | No error | No error, 29,323,233 distinct states, 1,353 s |
| `gcSampleUpdates` | No error | No error, 8,374,750 distinct states, 442 s |
| `gcSampleUpdatesRootGuard` | No error | No error, 8,374,750 distinct states, 468 s |
| `gcSampleUpdatesNoRecheck` | No error | No error, 8,393,094 distinct states, 452 s |
| `gcSampleUpdatesNoRowLwm` | No error | No error, 8,433,114 distinct states, 400 s |
| `rowUpdatesNoRowLwmLarge` (2 readers, 6 timestamps, one-step GC) | No error | No error, 29,721,985 distinct states, 1,352 s |
| `gcSampleUpdatesNoRowFloor` | `ReadsCorrect` fails | Fails, 30,663 distinct states |
| `reachRowGcRule2` | `NeverRowGcEnded` fails | Fails, 349,228 distinct states |
| `reachCkGcEnded` | `NeverCkGcEnded` fails | Fails, 16,229 distinct states |
| `reachRowGcPastLwm` | `NeverRowGcPastLwm` fails | Fails, 176,117 distinct states |
| `reachGcWithPinnedRootGuard` | `NeverGcWithPinned` fails | Fails, 684,733 distinct states |

What these show, within these bounds:

- Rule 2 needs its floor term: `gcSampleUpdatesNoRowFloor` drops the old
  version before the reader's mark reaches the frame with the update, and
  the reader reads the new value.
- `rootpage_gc_protected` never changes a decision, with updates and GC in
  steps too: `gcSampleUpdatesRootGuard` has the same 8,374,750 states as
  `gcSampleUpdates`, and `GcNeverRunsUnderNewerBinding` (now over Rules 2
  and 3) holds in both. The engine itself runs the checkpoint row GC
  (`GcTableRows`) without the guard.
- The `e <= lwm` term of Rule 2 is not shown needed at these bounds.
  `reachRowGcPastLwm` shows that, with the term off, GC drops a version that
  ended after the begin of an open reader. The reader still reads right: its
  WAL mark is frozen at its begin, so the B-tree at its mark has the old
  value, and the floor term keeps the version until that mark reaches the
  stamp. A frame in this spec is a full image. The row spec has per-key
  frames and a dual cursor, and the term matters there. This does not show
  that the term is safe to remove.
- The recheck of a sampled `MAX` is not shown needed here, now with updates
  too. A sample of `MAX` comes with a floor from before the sample. A
  version that a later reader needs is stamped by a later pass, at a frame
  above that floor, so the sampled call keeps it. The row spec fails without
  the recheck (`rustFixOwner`). This does not show that the recheck is
  unneeded.

With two checkpoint passes and two tables, `gcSample` ran over 40 minutes on
4 workers and was stopped. So the configurations of the next table use one
pass, and the gap 21 configurations use one table. The main configuration
keeps `GcSamplesFirst = false` and `RowUpdates = false`.

| Configuration | Expect | Result |
|---|---|---|
| `gcSample` | No error | No error, 25,762,650 distinct states (`MaxCheckpoints = 1`) |
| `gcSampleNoRecheck` | No error | No error, 25,782,306 distinct states (`MaxCheckpoints = 1`) |
| `gcSampleCatalog` | No error | No error, 33,540,732 distinct states (`MaxCheckpoints = 1`) |
| `gcSampleNoCatalogFloor` | `CatalogReadsCorrect` fails | Fails, 234,424 distinct states |
| `reachGcWithPinned` | `NeverGcWithPinned` fails | Fails, 757,073 distinct states |
| `reachGcAfterBegin` | `NeverGcAfterBegin` fails | Fails, 1,303,879 distinct states |

These six ran before gap 21 and were not run again. Their row has no update
and no row GC at the end of a pass, so the new rules do not change them.

Replay (`docs/HARNESS.md`): the schema driver runs `UpdateRow`, checks
each reader's `SELECT` against the oracle in traces with an update, and
compares the version count of each row chain with the spec after every
step of such a trace. The `reachCkGcEnded` trace conforms. A
`reachGcWithPinnedRootGuard` trace is refused at its `GcApply`: the engine
`backfill_floor` is frame 0 and the spec one is 1. A DDL was open during the
backfill, and its connection's WAL read lock stopped the engine backfill.
Without `CatalogReads` the spec gives a DDL no WAL mark. So the guard holds
in the engine only because the floors differ.

## Sync object map

The feature constant `SyncObjectMap` adds the object map of a row commit and
the stable table id. Off, the new variable `omap` stays `""` and every old
module has its old state space. `SYNC.md` says what sync expects.

Sync reads two things. Push decodes each row record of a commit frame and
finds the table name through the object map of the same frame. A record whose
id is not in the map is skipped, so a wrong entry sends the row to another
table. Pull builds a client map from `abs(rootpage)`. Two promises follow.

- `ObjectMapCorrect`: the object map of the commit of a row names the table
  that the row was written to. A commit that fails because the map has no
  name breaks it too.
- `StableIdsDistinct`: no two live tables have the same `abs(rootpage)`, so
  the client map has one name for each stable id.

`WriteRow` builds the map of its commit with the lookup of the code. The
order is as follows.

1. `canonical_log_id` gives the record id: `-root` if the binding has a page,
   else the temporary id (`core/mvcc/database/mod.rs:2458-2470`).
2. `rootpage_for_table_id` reads the id as a rootpage first. If a schema has
   a table with `rootpage == x` or `-x`, it keeps `x`. Else it takes the page
   of the binding of id `x` (`mod.rs:2919-2932`). The binding map is keyed by
   the temporary id. So for `x = -page` this finds nothing when temporary ids
   and pages are disjoint, and before a restart. With `FixDisjointIds` off, a
   temporary id can equal `-page` (the code comment at `mod.rs:2920-2930`
   warns about it). After a restart, bootstrap keys bindings by
   `-(root_page)`.
3. `table_name_for_rootpage_in_schema` tries `rootpage == r`, then
   `rootpage == -r`, on the connection schema and then the shared schema
   (`mod.rs:662-689`). It reads the index `table_names_by_root_page`
   (`core/schema.rs:3135`).
4. `table_name_for_rootpage_in_mvcc_schema` scans the `sqlite_schema`
   versions with no end (`mod.rs:692-718`). After catalog GC drops the chain
   of a row, the scan does not find it.
5. No name: the commit fails with `Corrupt` (`mod.rs:2999`). The spec marks
   this with `"-"`.

The model has one schema for the connection and the shared schema, `pub`.
For the paths of the two reproducers, the engine matches that. A connection
that adopts the shared schema resolves negative roots in its copy
(`Connection::maybe_update_schema`, `core/connection.rs:2198-2231`, and
`resolve_schema_negative_roots`, `mod.rs:9429`). By code reading, that changes
`root_page` of each table, but not the index `table_names_by_root_page` that
step 3 reads. Only the publish moves the index
(`checkpoint_state_machine.rs:2106-2109`). Step 4 reads the `sqlite_schema`
versions, which catalog GC drops. So the sync configurations turn
`CatalogReads` on.

`WriteRow` adds three outcomes to `seen`. `MapInPass`: the row commits with
its temporary id while a pass that creates its B-tree is open.
`MapFromCatalog`: no schema knows the record id, and step 4 gives the name.
`MapFromBinding`: the binding branch of step 2 gives the name. The binding
branch needs a table `y` with `tid[y] == x` and a page. A record carries
`tid[o]` only while `o` has no page, and with `FixDisjointIds` a record id
`-page` is never a temporary id. So with `FixDisjointIds` the branch cannot
fire, and `sync` and `syncPermanentId` check `NeverMapsFromBinding`. With
`FixDisjointIds` off, it is not checked.

### Results

All sync modules have `CatalogReads = true` and `Readers = Set()`. No reader
step reads or changes a table id, a binding page or the map. The counts of
the modules with no error come from `docs/logs/gap12/r3-sync-tlc.log`.
A failing module stops at its first counterexample, and that count varies
with the TLC workers, so the table gives only the result.

| Module | Change from `main` | Result |
|---|---|---|
| `sync` | none | No error (256,855 states) |
| `syncPermanentId` | `FixPermanentLogId` | No error (253,467 states) |
| `issue11501Sync` | `FixDisjointIds` off | `ObjectMapCorrect` fails |
| `issue11501StableId` | `FixDisjointIds` off | `StableIdsDistinct` fails |
| `permanentIdOnly` | `FixDisjointIds` off, `FixPermanentLogId` | `StableIdsDistinct` fails |
| `issue8004Sync` | `FixDdlRebases` off, one checkpoint pass | `ObjectMapCorrect` fails |
| `reachMapsPageId` | none | `NeverMapsPageId` fails |
| `reachMapsInPass` | none | `NeverMapsInPass` fails |
| `reachStableIdChanges` | none | `NeverStableIdChanges` fails |
| `reachMapsFromCatalog` | `FixDdlRebases` off | `NeverMapsFromCatalog` fails |

`issue11501Sync` shows that #11501 also breaks the push (`FINDINGS.md` row
26). `issue8004Sync` shows that #8004 breaks it in a second way
(`FINDINGS.md` row 27). A DDL commit that copied the schema before a publish
installs its old copy, so the shared schema keeps the temporary root of a
table that has a page. Catalog GC at the end of the pass then drops the
`sqlite_schema` versions of that table. The next row of the table writes
`-page`, no lookup finds a name, and the commit fails with `Corrupt`. Every
connection fails, also a new one, until the next publish patches the shared
schema again. `FixDdlRebases` closes this path in the model.
`reachMapsFromCatalog` shows that step 4 gives a name with the DDL commit of
the code (`FixDdlRebases` off). Whether step 4 fires with `FixDdlRebases` on is
not checked.

`permanentIdOnly` shows that a permanent id alone does not keep the client
map apart: the `rootpage` column holds `-id` before the first checkpoint, and
the id range must also be disjoint from page numbers. `syncPermanentId` has
`FixDdlRebases` on. With a permanent id, core writes the id of the table that
wrote the row, so the map needs no lookup, and the `issue8004Sync` path goes
away too. No module checks a permanent id with `FixDdlRebases` off.
`reachStableIdChanges` answers the second open
question of `SYNC.md`: the stable id changes at the first checkpoint.

The trace replay runs `reachMapsPageId`, `reachStableIdChanges`,
`reachMapsInPass` and `issue8004Sync` on the engine (HARNESS "Sync traces").
After each step of these traces, it also reads the live
`sqlite_schema.rootpage` and checks the form of `RootCol` and
`StableIdsDistinct`.

Left out:

- the connection schema as a separate copy
- a restart: bootstrap keys bindings by `-(root_page)`, and the store has no
  `sqlite_schema` versions, so the map after a restart is not modeled
- more than one row of a table: each table gets one row commit, so
  `ObjectMapCorrect` covers the first row of each table
- a row commit while another connection has an open DDL. `WriteRow` needs
  `ddl.pc == "none"`. Whether the engine refuses or allows such a commit
  is not tested. A `BEGIN CONCURRENT` write that commits during an
  open DDL could match the uncommitted `CREATE` through step 4. Not modeled.
- rows and schema rows in one commit, ALTER, indexes, the server and the
  pull protocol
- a publish between `canonical_log_id` and the map build. That needs a commit
  on another thread, or a write set over 1024 entries (`mod.rs:2700-2703`).

## Rowid allocator cache

Gap 13. `MvStore::table_id_to_last_rowid` (`core/mvcc/database/mod.rs:4506`)
maps a table id to a `RowidAllocator`. An allocator that is not initialized
reads the largest rowid that the snapshot of its transaction sees
(`op_new_rowid`, `core/vdbe/execute.rs:12669-12744`). Then it gives
`max_rowid + 1` (`get_next_rowid`, `mod.rs:10615`). The cache of a key goes
away in three places: the publish window (`remove_table_id_to_rootpage`,
`mod.rs:4814-4817`), `gc_rootpage_entries` (`mod.rs:4892-4907`, called from
`checkpoint.rs:3391`) and VACUUM (out of scope).

The safety argument has two parts. A cache is dropped only for a table id that
no live table has. The key of a live table never changes, because a
checkpoint that gives a table a page keeps its id (`record_rootpage_alloc`,
`mod.rs:4831`). A cache keyed by root page (`get_real_table_id`,
`mod.rs:10487`) would break the second part.

The constant `RowidCache` is `"off"` (no new behavior, old modules keep their
state spaces), `"on"` (the code, key = `tid[o]`) or `"keyByRoot"` (a mutation,
key = the page of the binding). New variables: `rcache` (key to `max_rowid`),
`rows` (committed rows as table id and rowid) and `wr` (the uncommitted row of
writers `w1` and `w2`). `RowAlloc` takes the cache value, or the committed max
when the key has no cache, and adds one. `RowCommit` and `RowAbort` end the
row. The cache drops its key in `ApplyCheckpointPublish` (the `remove` ops) and
in `CheckpointFinish` (each binding that GC drops). A DROP waits for the
writers of its table. `WriteRow` is off when the cache is on. `NoRowidReuse`
says that no writer holds a rowid that a committed row or another writer has.

| Module | Result |
|---|---|
| `rowidCache` | No error, 10,773 states (TLC) |
| `rowidKeyByRoot` | `NoRowidReuse` fails, 586 states (TLC) |
| `reachRowidAcrossPublish` | Reached, 656 states (TLC) |
| `reachRowidCacheGc` | Reached, 9,267 states (TLC) |
| `reachRowidPendingPair` | Reached, 63 states (TLC) |
| `reachStableIdChanges` with `RowidCache = "off"` | Reached, 747 states (TLC), as before |

The logs are `docs/logs/gap13/tlc.log` and `docs/logs/gap13/replay.log`.

The `keyByRoot` counterexample: `w1` allocates rowid 1 and does not commit, a
checkpoint publishes page 2, and `w2` finds no cache under key 2, reads the
committed max 0 and gets rowid 1. The engine replay of `reachRowidAcrossPublish`
and `reachRowidPendingPair` (`rowid_cache_traces_conform`) gives the same rowids
as the spec for `"on"` on turso 0c9fe0dd9. `sync_traces_conform` still passes.
It cannot show the GC drop through rowids, because a
dropped table takes no more writes. Left out: deletes and rowid reuse, VACUUM,
restart and recovery bumps, rollback restores, the random rowid fallback at
`i64::MAX`, indexes. `RowidAcrossPublish` is a weak tag: it marks an allocation
after the publish of a table that already has a row, not the order of the row
and the publish.

## Not modeled

- `index_id_to_index` keyed by a binding other than the index's own (S18).
- An index created on a table that has rows. `CREATE INDEX` then fills the
  index.
- `DROP TABLE` that drops its indexes in the same commit.
- Row deletes, more than one update per row, and an update of a row that
  GC dropped from the store (gap 21 adds one update per row).
  `MvccPassiveCheckpoint.qnt` covers the row protocol.
- The WAL read lock of a DDL transaction without `CatalogReads`. The spec
  backfill then passes a frame that the engine backfill stops at.
- More than one `ALTER` per table, `ALTER` of an index row (rename), and
  the new column in the row data.
- Catalog reads together with `ALTER`. The catalog configurations keep
  `Alters` off, so the `ALTER` parts of `tomb` and `CatShadows` are not
  checked.
- Catalog GC per version. `GcCatalog` drops the whole chain of a
  `sqlite_schema` row. Rule 2 can drop the old version of an altered row and
  keep the new one. The model leaves out only those states.
- A `DROP` and a `CREATE` of one name in one transaction (#8094). The model
  needs two DDL commits, so the new table always has a later timestamp.
- A catalog scan that runs while GC changes the chain. The model scans
  `sqlite_schema` in one atomic step (see `noCatalogGcLwm`).
- The write set of the checkpoint for `sqlite_schema` rows. `StampCatalog`
  stamps every row whose newest event is in the window. The code stamps the
  rows that it wrote and the rows in `unwritten_table_rows`. The model does
  not have that rule. The `reachCatalogGcDropped` trace has a `CREATE` and a
  `DROP` in one window, and the engine chain matches the spec there.
- Writes through a stale root page. The model checks the read side of #11500.
- The retry loop of `Statement` (the second bug of #11499).
- Readers that see the publish window half applied in mode P. The model
  applies the window in one step there, as the code does under the clock lock.
  Mode T splits it (see "Mode T publish, the checkpoint owner and GC in
  steps").
- Readers without a WAL mark, and the `STAGED` mark.
- Logical log truncation, aborts, VACUUM, and schema rows without a B-tree
  (views, triggers, sequences).
- Multi-page B-trees. A page is either free or the whole B-tree of one table.
- Two tables and an index in one configuration. `indexes` has one table
  and one index, so two tables with an index are not verified.

## A pager commit that never publishes

`CheckpointCommit` and `CheckpointPublish` stay separate
(`MvccPassiveSchema.qnt:956` and `MvccPassiveSchema.qnt:1050`).
The code finishes the pager commit at
`core/mvcc/database/checkpoint_state_machine.rs:3333`.
It can yield before publish at line 3341 of that file.

`CheckpointFail` can stop collection or any later modeled phase
(`MvccPassiveSchema.qnt:1283`). It keeps committed images and clears staged root operations.
This matches `cleanup_after_external_io_error` at
`core/mvcc/database/checkpoint_state_machine.rs:1079`.
The code clears those operations at line 1087 of that file.
A separate `CheckpointTruncateLog` action represents the phase before
`CheckpointFinish` (`MvccPassiveSchema.qnt:1210` and `MvccPassiveSchema.qnt:1255`).
It models a failure point, not logical log contents.
The corresponding code phases start at
`core/mvcc/database/checkpoint_state_machine.rs:3377` and line 3544 of that file.

`NoLeakedPages` checks every committed frame (`MvccPassiveSchema.qnt:1722`).
Each allocated page must appear in that frame's catalog or be free.
It does not use the in-memory root bindings as a substitute for the catalog.
A new table's first pager commit can be intact when its publish fails.
The next pass allocates another root because the temporary root never changed.
The next frame then has two allocated pages and only one catalog root.
`failedCommit` reproduces this part of Rust probe 5.
The model uses one root page per object. It does not model page contents.

`FixPublishFailedCommit` saves the committed operations separately before
cleanup discards the staged operations (`MvccPassiveSchema.qnt:1283`).
`CheckpointStart` refuses another pass while this publish is pending
(`MvccPassiveSchema.qnt:762`). `CheckpointResumePublish` restores the pending publish
(`MvccPassiveSchema.qnt:1300`). Publish completes before any new pass allocates roots.
This is a proposed model fix. Its Rust implementation is not verified.
`PagesAccounted` allows this pending publish, as it allows a normal committed
pass that is waiting to publish (`MvccPassiveSchema.qnt:1726`).
`NoLeakedPages` has no such exception.

`NeverFailsBeforePublish` requires an allocated root in a nonempty committed
frame and a failure at `committed` (`MvccPassiveSchema.qnt:1751`).
`NeverRepairsRoots` requires that failure and a later resumed publish
(`MvccPassiveSchema.qnt:1752`). A no-op checkpoint cannot satisfy either witness.

## Publish from cleanup in the Rust fix

This section uses the read-only Rust fix at `633aeb51a`, in a local worktree
that is not published.
`FixStampAtPagerCommit` stamps written row chains in `CheckpointCommit`
(`MvccPassiveSchema.qnt:956`). The Rust call is at
`core/mvcc/database/checkpoint_state_machine.rs:3301`.
The stamp helper starts at
`core/mvcc/database/checkpoint_state_machine.rs:3568`.

`FixCleanupPublishes` calls `ApplyCheckpointPublish` from the failure action
(`MvccPassiveSchema.qnt:1283` and `MvccPassiveSchema.qnt:1147`).
It publishes committed root operations before it clears the staged operations.
This models the cleanup window at
`core/mvcc/database/checkpoint_state_machine.rs:1040`.
The model applies the window atomically. Failures inside it are not verified.
The earlier `FixPublishFailedCommit` remains a separate proposed repair.

`rustFix` checks all main invariants and `NoLeakedPages` with both Rust constants.
It uses one object, two pages, one reader, three timestamps, and two passes.
`reachCleanupPublish` uses those bounds and requires an allocation in a
committed frame, a failure at `committed`, and the actual cleanup publish
(`MvccPassiveSchema.qnt:1749`).
The schema model has the checkpoint owner path since `CheckpointOwnerReaders`.
The main configuration turns it off with `FixRefuseCheckpointOwner`. See "Mode
T publish, the checkpoint owner and GC in steps".

## Checkpoint-stop results

The leak and repair configurations use one object, two pages, no reader, two clock
timestamps, and two passes. The fixed configuration checks all main
invariants and `NoLeakedPages`. Each witness uses the same bounds as its
corresponding bug or fixed configuration.
The results below count distinct TLC states with eight workers.
A counterexample count covers only the search before TLC finds the error.

| Configuration | Result | Invariant | Distinct states |
|---|---|---|---:|
| `failedCommit` | Fail (expected) | `NoLeakedPages` | 772 |
| `failedCommitFixed` | Pass | All listed invariants | 4,206 |
| `reachFailedCommit` | Fail (expected) | `NeverFailsBeforePublish` | 230 |
| `reachRepairedRoots` | Fail (expected) | `NeverRepairsRoots` | 552 |
| `rustFix` | Pass | All listed invariants | 125,104 |
| `reachCleanupPublish` | Fail (expected) | `NeverCleanupPublishes` | 454 |
