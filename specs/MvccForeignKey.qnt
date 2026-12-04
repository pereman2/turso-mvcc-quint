// -*- mode: Bluespec; -*-
/**
 * Foreign keys under Turso MVCC snapshot isolation.
 *
 * One parent row p and some child rows that reference it. A transaction can
 * delete p, or insert a child row. Each FK check reads its own snapshot. A
 * write takes a write-write conflict when another active transaction wrote
 * the same row, or when the row has a commit newer than the begin of the
 * writer (is_write_write_conflict, mod.rs:11107, and check_version_conflicts
 * at COMMIT, mod.rs:2510, turso main e5f2e916). A conflict aborts the writer.
 *
 * The FK checks:
 *   delete of p   no child row is visible (emit_fk_delete_parent_existence_check_single,
 *                 fkeys.rs:1287)
 *   child insert  p is visible (emit_fk_child_insert_checks, insert.rs:4367)
 *
 * Both checks only read. So a delete of p and a concurrent child insert have
 * write sets that do not overlap, and both commit (issue #5955).
 *
 * FixLockParent is the fix of turso branch claude/mvcc-fk-lock-parent: the
 * child insert also writes p with the same value (LockRow), so p is in its
 * write set.
 *
 * State.
 *   clock    Commit timestamp of the last commit.
 *   status   Each transaction: idle, active, committed or aborted.
 *   begin    The snapshot timestamp of each transaction.
 *   writes   The write set of each transaction: row to its new existence.
 *   hist     Each row: its committed existence, as (commit ts, exists), in
 *            commit order.
 *   childTx  The transactions that inserted a child row.
 *   endTs    The commit timestamp of each committed transaction.
 *
 * Not modeled: a change of the parent key (it acts as a delete for the FK),
 * a UNIQUE parent key (the lock is on the index entry, not the row), deferred
 * FKs, FK actions, updates of child rows, the checkpoint.
 */
module MvccForeignKey {
  const Txs: Set[str]
  const Children: Set[str]
  const FixLockParent: bool

  pure val Parent = "p"
  pure val Rows = Children.union(Set(Parent))

  var clock: int
  var status: str -> str
  var begin: str -> int
  var writes: str -> (str -> bool)
  var hist: str -> List[(int, bool)]
  var childTx: Set[str]
  var endTs: str -> int

  // Committed existence of row r as of timestamp ts.
  def existsAt(r: str, ts: int): bool =
    hist.get(r).foldl(false, (acc, e) => if (e._1 <= ts) e._2 else acc)

  def lastCommit(r: str): int = hist.get(r).foldl(0, (acc, e) => e._1)

  def wrote(t: str, r: str): bool = writes.get(t).keys().contains(r)

  // Existence of row r in the snapshot of t, with its own writes.
  def visible(t: str, r: str): bool =
    if (wrote(t, r)) writes.get(t).get(r) else existsAt(r, begin.get(t))

  def conflicts(t: str, r: str): bool = or {
    lastCommit(r) > begin.get(t),
    Txs.exists(u => u != t and status.get(u) == "active" and wrote(u, r)),
  }

  action abort(t: str): bool = all {
    status' = status.set(t, "aborted"),
    writes' = writes.set(t, Map()),
    clock' = clock, begin' = begin, hist' = hist, childTx' = childTx, endTs' = endTs,
  }

  // A statement that writes the rows of ws, or aborts on a conflict.
  action write(t: str, ws: str -> bool, child: bool): bool =
    if (ws.keys().exists(r => conflicts(t, r))) abort(t)
    else all {
      writes' = writes.set(t, writes.get(t).keys().union(ws.keys()).mapBy(r =>
        if (ws.keys().contains(r)) ws.get(r) else writes.get(t).get(r))),
      childTx' = if (child) childTx.union(Set(t)) else childTx,
      clock' = clock, status' = status, begin' = begin, hist' = hist, endTs' = endTs,
    }

  action Begin(t: str): bool = all {
    status.get(t) == "idle",
    status' = status.set(t, "active"),
    begin' = begin.set(t, clock),
    clock' = clock, writes' = writes, hist' = hist, childTx' = childTx, endTs' = endTs,
  }

  action DeleteParent(t: str): bool = all {
    status.get(t) == "active",
    visible(t, Parent),
    Children.forall(c => not(visible(t, c))),
    write(t, Map(Parent -> false), false),
  }

  action InsertChild(t: str, c: str): bool = all {
    status.get(t) == "active",
    not(visible(t, c)),
    visible(t, Parent),
    // LockRow does nothing when t already wrote p.
    write(t, if (FixLockParent and not(wrote(t, Parent))) Map(c -> true, Parent -> true)
             else Map(c -> true), true),
  }

  action Commit(t: str): bool = all {
    status.get(t) == "active",
    if (writes.get(t).keys().exists(r => lastCommit(r) > begin.get(t))) abort(t)
    else all {
      clock' = clock + 1,
      status' = status.set(t, "committed"),
      endTs' = endTs.set(t, clock + 1),
      hist' = Rows.mapBy(r =>
        if (wrote(t, r)) hist.get(r).append((clock + 1, writes.get(t).get(r))) else hist.get(r)),
      writes' = writes, begin' = begin, childTx' = childTx,
    },
  }

  action Rollback(t: str): bool = all {
    status.get(t) == "active",
    abort(t),
  }

  action Init: bool = all {
    clock' = 0,
    status' = Txs.mapBy(t => "idle"),
    begin' = Txs.mapBy(t => 0),
    writes' = Txs.mapBy(t => Map()),
    hist' = Rows.mapBy(r => [(0, r == Parent)]),
    childTx' = Set(),
    endTs' = Txs.mapBy(t => 0),
  }

  action Done: bool = all {
    Txs.forall(t => status.get(t) == "committed" or status.get(t) == "aborted"),
    clock' = clock, status' = status, begin' = begin, writes' = writes, hist' = hist,
    childTx' = childTx, endTs' = endTs,
  }

  action Next: bool = any {
    nondet t = oneOf(Txs)
    any {
      Begin(t),
      DeleteParent(t),
      nondet c = oneOf(Children)
      InsertChild(t, c),
      Commit(t),
      Rollback(t),
    },
    Done,
  }

  // The committed database has no child row without its parent row.
  val NoOrphan: bool =
    Children.forall(c => existsAt(c, clock) implies existsAt(Parent, clock))

  // Two transactions that each inserted a child row and that overlap in time
  // do not both commit. This is the cost of the fix: it holds only with
  // FixLockParent.
  val ChildWritersSerialize: bool =
    childTx.forall(t => childTx.forall(u => or {
      t == u,
      status.get(t) != "committed",
      status.get(u) != "committed",
      endTs.get(t) <= begin.get(u),
      endTs.get(u) <= begin.get(t),
    }))

  val TypeOK: bool = and {
    clock >= 0,
    Txs.forall(t => Set("idle", "active", "committed", "aborted").contains(status.get(t))),
  }
}
