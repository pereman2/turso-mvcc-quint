# An optional serializable mode, and foreign keys under snapshot isolation

Spec: `specs/MvccSerializable.qnt`, configurations in `specs/MvccSerializableConfigs.qnt`. Code lines are at turso main `480814af`. This is a design study. Nothing here is in turso.

## The question

`BEGIN CONCURRENT` gives snapshot isolation (SI). COMMIT checks only the write set: the loop in `CommitState::Commit` (mod.rs:3645) calls `check_version_conflicts` (mod.rs:2510) for each written row. Reads leave no trace, so write skew commits. A foreign key (FK) check is a read, so a parent delete and a child insert can leave an orphan ([DESIGN-foreign-keys.md](DESIGN-foreign-keys.md), issue #5955). PostgreSQL and MySQL keep FKs intact at their SI-like levels. The code names the missing parts, a read set and a scan set, in the TODO at mod.rs:3522 and mod.rs:3600.

## The proposal

Hekaton optimistic validation (Larson et al., VLDB 2011, section 3.2) with key ranges:

1. Each cursor records the key ranges it walked: from the seek key (or the edge) to the key where it stopped, including a seek that found nothing. This is the read set and the scan set in one table.
2. At COMMIT, after the write-set check, the transaction walks each range in the in-memory maps (`rows`, `index_rows`). It aborts if a version there began or ended in (begin_ts, end_ts), or was made or ended by a transaction that is Preparing with a lower end timestamp.
3. A transaction with an empty write set does not validate. If every writer validates, end timestamp order is a serial order, and a snapshot at begin is a prefix of it.

The check needs no B-tree I/O. Each write after the snapshot adds a version or a tombstone to the SkipMap. GC Rule 2 drops a version only when its end is at or below the low-water mark (mod.rs:8874), and `compute_lwm` (mod.rs:8227) is at or below the begin of every active transaction. Rule 3 drops a last current version only when no transaction is active (mod.rs:8893). So while a transaction is active, every version that began or ended after its begin stays in memory. The model does not check this. It needs a spec on `gc_version_chain` and a test with a checkpoint during the transaction.

The FK slice uses the same check at SI, only for the cursors that FK checks open (fkeys.rs:174). Each side asks its FK question again at end_ts: "does the parent key exist" and "is there a child of the key". A non-key update of the parent then does not abort a child writer, as with PostgreSQL's `FOR KEY SHARE`.

## Configurations

The spec has two levels per transaction (`SerTxs`), the FK check at COMMIT at both levels (`FkCheck`, it follows `foreign_keys`), speculative reads with commit dependencies (`Speculative`), GC Rules 2 and 3 with a B-tree fallback (`Gc`), table stamps (`UseStamp`, `StampAtPrepare`) and ordered scans with phantoms. TLC on 4 workers. For a configuration that must fail, the count is the states TLC explored before the violation, and it changes a little between runs.

| Module | Rules | Txs | Expect | Result |
|--------|-------|-----|--------|--------|
| `main` | all SERIALIZABLE, scans on 2 keys, stamps | 3, 2 statements | no error for `TypeOK`, `Serializable`, `ReadOnlyNeverAborts`, `StampAgrees` | no error (21,814,885 states, 551 s) |
| `speculative` | speculative reads and commit dependencies | 3, 1 statement | no error for `TypeOK`, `Serializable`, `DepsCommitFirst`, `StampAgrees` | no error (1,813,009 states) |
| `gc` | GC between all steps, speculative reads | 2, 2 statements | no error for `TypeOK`, `Serializable`, `RetainsCommitsAfterBegin` | no error (230,678 states) |
| `eagerGc` | GC that ignores live transactions | 2 | `RetainsCommitsAfterBegin` fails | fails |
| `stampAtFinish` | stamp bumped at Finish, not when the end timestamp is taken | 2 | `StampAgrees` fails | fails |
| `writeSkew` | REPEATABLE READ (turso main) | 2 | `Serializable` fails | fails |
| `mixedLevels` | one SERIALIZABLE, one REPEATABLE READ | 2 | `Serializable` fails | fails |
| `falseAbort` | SERIALIZABLE | 2 | `NoFalseAbort` fails | fails |
| `ignorePreparing` | validation that sees only committed writers | 2 | `Serializable` fails | fails |
| `fkSi` | REPEATABLE READ, no FK check | 2 | `NoOrphan` fails | fails |
| `fkCheck` | REPEATABLE READ with the FK check, speculative reads, GC | 3, 2 statements | no error for `TypeOK`, `NoOrphan`, `ReadOnlyNeverAborts`, `StampAgrees`, `RetainsCommitsAfterBegin` | no error (1,509,674 states) |
| `fkCheckChildWritersOverlap` | REPEATABLE READ with the FK check | 2 | `ChildWritersSerialize` fails | fails: two child writers of p both commit |
| `fkCheckNotSerializable` | REPEATABLE READ with the FK check | 2 | `Serializable` fails | fails |
| `fkSer` | SERIALIZABLE with the FK actions | 3, 2 statements | no error for `TypeOK`, `NoOrphan`, `Serializable` | no error (122,788 states) |

`Serializable` builds the direct serialization graph (Adya) of the committed transactions from the timestamps: ww when both wrote a row, wr when the reader began after the writer ended, rw when the writer ended after the reader began. It checks that the graph has no cycle. `NoFalseAbort` says that each validation abort closes a cycle with the committed transactions. It fails because Hekaton aborts on one rw edge: a reads x, b writes x and commits, a writes y and fails, but a then b is serial. PostgreSQL SSI commits a here, because it needs two adjacent rw edges.

`ignorePreparing` shows why validation must treat a Preparing writer with an end timestamp in the window as committed. `stampAtFinish` shows that the table stamp must be bumped when the writer takes its end timestamp, inside the clock lock: a stamp bumped at Finish misses a writer that is still Preparing, and validation skips a conflict. `eagerGc` shows that the check depends on GC keeping every version committed after the oldest live begin, which `gc_removed_only_dead_versions` states in turso. `mixedLevels` is the documented limit: the level promises a serial order only when every writer runs at SERIALIZABLE, as in PostgreSQL.

## Comparison

| Option | Gives | Cost | False aborts |
|--------|-------|------|--------------|
| Read ranges (Hekaton) | serializable for validating transactions, read-only free | one range per seek, a walk of in-memory versions at COMMIT | any change to a read range during the transaction |
| PostgreSQL SSI | serializable, safe snapshots | read locks that outlive commit, a lookup on every write, also at SI | needs two adjacent rw edges |
| Precision locking | serializable with exact predicates | predicates are compiled to bytecode, only key ranges exist at COMMIT | few, not feasible in general |
| FK check at COMMIT | FK integrity at SI | one probe per FK check | delete or key change of a needed parent, new child of a deleted parent |
| Exclusive parent lock | FK integrity at SI | a parent row copy per child write in the log | two child writers of one parent conflict |
| Shared key lock | FK integrity at SI | a key map per transaction that outlives commit | as the FK check at COMMIT |

Published costs: Hekaton's optimistic scheme loses 10% to 19% throughput at serializable against read committed (Larson et al., Table 3). PostgreSQL SSI costs under 7% against SI, with a serialization failure rate of 0.03% on RUBiS against 0.004% for SI (Ports and Grittner, VLDB 2012, sections 1 and 8). Turso cost is not measured.

## Plan

Pere's rules (2026-12-08): a setting that looks like PostgreSQL, read tracking off by default at zero cost, the best performance when on, and tests and a spec that cover everything.

### The old read_set

turso PR #7268 removed `read_set: SkipSet<RowID>`. `MvStore::read` inserted each visible row into it, for every transaction, and nothing read it. Removing it made a 1,000-row batch read 41% faster (`perf/query-batch`). Its faults, and the rule each gives:

| Fault | Rule |
|-------|------|
| Work for each row: a skiplist insert, an allocation, a dedup | Work for each seek only. The cursor ends a range from its own position when it seeks again, closes or reaches the end |
| A shared concurrent set written from the read path | A `Vec` in the cursor, moved to the transaction once at close |
| Always on | Only at SERIALIZABLE, and not for READ ONLY transactions or autocommit statements with no write. Off is a `None` in the cursor, tested once per seek |
| Point reads only, no check used it | Key ranges, which cover phantoms, and the COMMIT check, in the same PR |

### The setting

- SQLite frontend: `PRAGMA default_transaction_isolation = 'serializable'` (connection), `PRAGMA transaction_isolation = 'serializable'` (next or current transaction, before its first read), values `'repeatable read'` (default, SI) and `'serializable'`.
- PostgreSQL frontend: accept `BEGIN ISOLATION LEVEL SERIALIZABLE` and `SET TRANSACTION ISOLATION LEVEL SERIALIZABLE`, which fail with 0A000 today (postgres/parser/translator.rs:9635), add `SET default_transaction_isolation`. The abort is SQLSTATE 40001. READ COMMITTED and READ UNCOMMITTED still fail with 0A000.

### Fast when on

- Each table and index keeps the end_ts of its last commit. Validation skips the ranges of a table with no commit after begin_ts: one atomic load per table in the common case.
- Only tables with a newer commit walk their ranges, in memory only.
- Adjacent ranges merge in the cursor. A cap per table widens its ranges to the whole table.
- A commit with an empty write set drops its ranges and does not validate.

### Spec and tests

- Quint: speculative reads and commit dependencies, GC Rules 2 and 3 and a checkpoint during the transaction, ordered keys and ranges with phantoms, the per-table stamp (same result as the full walk), mixed levels, READ ONLY and autocommit reads.
- Rust specs: `gc_version_chain` keeps every version that began or ended after the low-water mark. The check runs after Preparing and before the log record, only at SERIALIZABLE.
- Integration tests: write skew, phantoms, the 32 FK schedules of the lock branch, two child inserts that both commit, read-only never aborts, checkpoint and GC during the transaction, a lower Preparing writer, an abandoned commit, `ROLLBACK TO`, a prepared statement at both levels. PostgreSQL conformance for the statements and 40001.
- `tests/integration/mvcc/cost_scaling.rs`: zero ranges at REPEATABLE READ, ranges grow with seeks and not rows at SERIALIZABLE, constant validation work when no table changed.
- Concurrent simulator with a serializability checker, shuttle tests.
- Performance: `perf/query-batch` and callgrind instructions per row equal to main at REPEATABLE READ, and measured at SERIALIZABLE with a point-lookup, a join and the memory benchmark.

### Pull requests (sizes are guesses)

1. This spec extended (here, no PR): 400 to 600 lines.
2. The setting in both frontends and docs; SERIALIZABLE fails until 4: 400 to 600.
3. Range recording behind the level, with the zero-cost checks: 500 to 800.
4. Per-table stamps, the COMMIT check, the error, tests, docs: 900 to 1,300.
5. Simulator checker, shuttle tests, benchmark numbers: 400 to 700.

Decided (Pere, 2026-12-08): the FK check at COMMIT follows `foreign_keys`, at every level. It records one range per FK check, not per row read, and its cost is measured before it lands.

## Not modeled

- Cursors that stop inside a range, savepoints, the log, the checkpoint copy to the B-tree beyond Rule 3.
- Rows have only an existence bit, so each write changes the key. The FK existence check and a non-key update of a parent are tested in turso, not here.
