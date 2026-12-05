# Foreign keys under snapshot isolation

Spec: `specs/MvccForeignKey.qnt`, configurations in `specs/MvccForeignKeyConfigs.qnt`. Code lines are at turso main `e5f2e916`.

## The write skew

Under MVCC, `BEGIN CONCURRENT` gives snapshot isolation (SI). A write conflicts only with a write of the same row: `is_write_write_conflict` (mod.rs:11107) at the statement, and `check_version_conflicts` (mod.rs:2510) at COMMIT. A foreign key check only reads:

- The delete of a parent row checks that no child row references it (`emit_fk_delete_parent_existence_check_single`, fkeys.rs:1287).
- The insert of a child row checks that the parent row exists (`emit_fk_child_insert_checks`, insert.rs:4367).

So a parent delete and a concurrent child insert have write sets that do not overlap. Each check passes in its own snapshot, and both transactions commit. The committed database then has a child row whose parent row is gone. This is write skew, which SI allows in general, but here it breaks a constraint that the database promises. It is issue [#5955](https://github.com/tursodatabase/turso/issues/5955).

```
P: BEGIN CONCURRENT          C: BEGIN CONCURRENT
P: DELETE parent 2           (no child of 2 in P's snapshot)
                             C: INSERT child (1, 2)   (parent 2 in C's snapshot)
P: COMMIT  ok                write set {parent 2}
                             C: COMMIT  ok            write set {child 1}
=> child 1 references parent 2, which is gone
```

## The fix

The child insert check also writes the parent row with the same bytes (opcode `LockRow`, turso branch `claude/mvcc-fk-lock-parent`). The parent row is then in the write set of the child transaction, and the existing conflict check aborts the second transaction. For a UNIQUE parent key the lock is on the index entry of the key.

The lock is exclusive, because MVCC has no shared row lock. Two concurrent transactions that insert child rows of the same parent now conflict.

## Decision

The person chose not to change the engine. [PR #13230](https://github.com/tursodatabase/turso/pull/13230) documents the limit and a workaround: each transaction that writes a child row first writes the parent row with `UPDATE parent SET id = id WHERE id = ?`. That is `FixLockParent` done by the application. After a write-write conflict the application must stop and retry, because the next statement would run alone in autocommit.

## Configurations

| Module | Fix | Txs, children | Expect | Result |
|--------|-----|---------------|--------|--------|
| `orphanChild` | off | 2, 1 | `NoOrphan` fails | fails (101 states) |
| `childWritersOverlap` | off | 2, 2 | `ChildWritersSerialize` fails | fails (168 states) |
| `main` | on | 3, 2 | no error for `TypeOK`, `NoOrphan`, `ChildWritersSerialize` | no error (3,241 states) |

`ChildWritersSerialize` states the cost of the fix: with it, two child writers that overlap in time never both commit. Without the fix they can.

## Not modeled

- A change of the parent key. For the FK it acts as a delete, and the Rust test covers it.
- A UNIQUE parent key, deferred FKs, FK actions (CASCADE, SET NULL), updates of child rows. The Rust tests and a scratch probe cover these on the engine.
- The checkpoint. With a checkpointed parent the conflict comes at COMMIT, not at the statement. The Rust test covers it.
