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

| Module | Rule | Txs, rows | Expect | Result |
|--------|------|-----------|--------|--------|
| `main` | read ranges | 3, x and y, 2 statements each | no error for `TypeOK`, `Serializable`, `ReadOnlyNeverAborts` | no error (18,309,538 states, 375 s on 4 workers) |
| `writeSkew` | SI | 2, x and y | `Serializable` fails | fails |
| `falseAbort` | read ranges | 2, x and y | `NoFalseAbort` fails | fails |
| `ignorePreparing` | read ranges, Preparing writers not seen | 2, x and y | `Serializable` fails | fails |
| `fkSi` | SI | 2, p and c1 | `NoOrphan` fails | fails |
| `fkOnly` | FK reads only | 3, p, c1 and c2 | no error for `TypeOK`, `NoOrphan`, `ReadOnlyNeverAborts` | no error (122,788 states) |
| `fkOnlyChildWritersOverlap` | FK reads only | 2, p, c1 and c2 | `ChildWritersSerialize` fails | fails: two child writers of p both commit |
| `fkOnlyNotSerializable` | FK reads only | 2, x and y | `Serializable` fails | fails |
| `fkSer` | read ranges | 3, p, c1 and c2 | no error for `TypeOK`, `NoOrphan`, `Serializable` | no error (122,788 states) |

`Serializable` builds the direct serialization graph (Adya) of the committed transactions from the timestamps: ww when both wrote a row, wr when the reader began after the writer ended, rw when the writer ended after the reader began. It checks that the graph has no cycle. `NoFalseAbort` says that each validation abort closes a cycle with the committed transactions. It fails because Hekaton aborts on one rw edge: a reads x, b writes x and commits, a writes y and fails, but a then b is serial. PostgreSQL SSI commits a here, because it needs two adjacent rw edges.

`ignorePreparing` shows why validation must treat a Preparing writer with a lower end timestamp as committed: two transactions that each read the row the other writes take their end timestamps, validate before either commits, and both commit.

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

## Recommendation

1. FK check at COMMIT under MVCC, at SI. It keeps FKs intact as PostgreSQL and MySQL do, two child writers of one parent both commit, and it builds the range check. About 600 to 900 lines with tests (guess).
2. Opt-in serializable: ranges on every cursor, read-only skip, a cap that widens ranges to the whole table, syntax and docs. About 1,000 to 1,600 lines (guess).
3. A serializability checker for the concurrent simulator, and a measure of the cost.

SSI only if a workload shows that Hekaton aborts hurt.

## Not modeled

- Speculative reads of a Preparing writer: Begin waits until no transaction is Preparing. Commit dependencies.
- GC and the checkpoint. The check depends on the GC rule above.
- Ranges wider than one key, cursors, the log. Rows have only an existence bit, so each write changes the key.
- Mixed modes. With an SI writer, read-only transactions are not serializable.
