// -*- mode: Bluespec; -*-
/**
 * Commit validation for an optional SERIALIZABLE mode of Turso MVCC.
 *
 * The model compares three validation rules at COMMIT:
 *
 *   "si"   Turso main: snapshot isolation. COMMIT checks only the write set
 *          (check_version_conflicts, mod.rs:2510, turso main 480814af).
 *   "ser"  Hekaton optimistic serializable (Larson et al., VLDB 2011,
 *          section 3.2): COMMIT also checks that each row the transaction
 *          read, or looked for and did not find, has no commit between its
 *          begin and its end timestamp. A row that the transaction did not
 *          find is a phantom check: a scan range of one key.
 *   "fk"   The same check, but only for the reads of foreign key checks.
 *          The other reads stay at snapshot isolation.
 *
 * A transaction with an empty write set does not validate in any mode. Its
 * serialization point is its begin timestamp.
 *
 * Commit has three steps, as in turso: Prepare takes the end timestamp
 * (Preparing in turso), Validate runs the checks, Finish makes the writes
 * committed. Between the steps other transactions run. Validation treats a
 * transaction that is Preparing with a lower end timestamp as committed
 * (abort, not a commit dependency). Hekaton takes a commit dependency in some
 * of these cases. The abort is stricter, so it can only add aborts.
 *
 * Rows have only an existence bit. Reads see the snapshot at begin and the
 * own writes. A write conflicts at the statement when a live transaction
 * wrote the row or a commit after begin wrote it (is_write_write_conflict).
 *
 * The foreign key actions are those of MvccForeignKey.qnt: a delete of the
 * parent row p reads every child row, an insert of a child row reads p.
 *
 * Not modeled: speculative reads of Preparing writers (Begin waits until no
 * transaction is Preparing), commit dependencies, GC and the checkpoint
 * (the check needs the versions that committed after begin, see the design
 * document), cursors and key ranges wider than one key, the log.
 *
 * State.
 *   clock    The last timestamp. Begin and Prepare each take a new one.
 *   status   idle, active, preparing, validated, committed, aborted
 *            (statement conflict or rollback) or vaborted (validation).
 *   begin    Snapshot timestamp of each transaction.
 *   endTs    End timestamp of each transaction, set at Prepare.
 *   writes   Write set: row to its new existence.
 *   reads    Rows read from the snapshot (not from the own writes).
 *   fkReads  The subset of reads made by foreign key checks.
 *   hist     Each row: its committed existence as (end ts, exists, writer).
 *   ops      Number of statements of each transaction.
 *   childTx  Transactions that inserted a child row.
 */
module MvccSerializable {
  const Txs: Set[str]
  // Rows for plain reads and writes. Empty means only the FK actions run.
  const PlainRows: Set[str]
  // Child rows of p for the FK actions. Empty means no FK actions.
  const Children: Set[str]
  const Mode: str
  const MaxOps: int
  // Validation counts a Preparing writer with a lower end timestamp as
  // committed. False is a variant that sees only committed writers.
  const SeePreparing: bool

  pure val Parent = "p"
  pure val Rows = PlainRows.union(Children).union(if (Children == Set()) Set() else Set(Parent))
  pure val Live = Set("active", "preparing", "validated")

  var clock: int
  var status: str -> str
  var begin: str -> int
  var endTs: str -> int
  var writes: str -> (str -> bool)
  var reads: str -> Set[str]
  var fkReads: str -> Set[str]
  var hist: str -> List[(int, bool, str)]
  var ops: str -> int
  var childTx: Set[str]

  // Committed existence of row r as of timestamp ts: the entry with the
  // highest end timestamp at or below ts. Finish can append out of order.
  def existsAt(r: str, ts: int): bool =
    hist.get(r).foldl((-1, false), (acc, e) =>
      if (e._1 <= ts and e._1 > acc._1) (e._1, e._2) else acc)._2

  def committedAfter(r: str, ts: int): bool = hist.get(r).select(e => e._1 > ts).length() > 0

  def wrote(t: str, r: str): bool = writes.get(t).keys().contains(r)

  def visible(t: str, r: str): bool =
    if (wrote(t, r)) writes.get(t).get(r) else existsAt(r, begin.get(t))

  // is_write_write_conflict at the statement.
  def stmtConflict(t: str, r: str): bool = or {
    committedAfter(r, begin.get(t)),
    Txs.exists(u => u != t and Live.contains(status.get(u)) and wrote(u, r)),
  }

  // u wrote r and is before t in end timestamp order, and after the
  // snapshot of t: committed, or Preparing with a lower end timestamp.
  def overwrittenBefore(t: str, r: str, u: str): bool = and {
    u != t,
    wrote(u, r),
    or {
      status.get(u) == "committed" and endTs.get(u) > begin.get(t),
      SeePreparing and Set("preparing", "validated").contains(status.get(u))
        and endTs.get(u) < endTs.get(t),
    },
  }

  // check_version_conflicts at COMMIT, first committer wins.
  def writeConflict(t: str): bool =
    writes.get(t).keys().exists(r => Txs.exists(u => overwrittenBefore(t, r, u)))

  def checkedReads(t: str): Set[str] =
    if (Mode == "ser") reads.get(t) else if (Mode == "fk") fkReads.get(t) else Set()

  def readConflict(t: str): bool =
    checkedReads(t).exists(r => Txs.exists(u => overwrittenBefore(t, r, u)))

  def readOnly(t: str): bool = writes.get(t).keys() == Set()

  action unchangedExcept(sv: str -> str, rd: str -> Set[str], fr: str -> Set[str],
                         wr: str -> (str -> bool), op: str -> int, ct: Set[str]): bool = all {
    status' = sv, reads' = rd, fkReads' = fr, writes' = wr, ops' = op, childTx' = ct,
    clock' = clock, begin' = begin, endTs' = endTs, hist' = hist,
  }

  action abortStmt(t: str): bool =
    unchangedExcept(status.set(t, "aborted"), reads, fkReads, writes, ops, childTx)

  action Begin(t: str): bool = all {
    status.get(t) == "idle",
    // Not modeled: speculative reads of a Preparing writer.
    Txs.forall(u => not(Set("preparing", "validated").contains(status.get(u)))),
    status' = status.set(t, "active"),
    clock' = clock + 1,
    begin' = begin.set(t, clock + 1),
    endTs' = endTs, writes' = writes, reads' = reads, fkReads' = fkReads, hist' = hist,
    ops' = ops, childTx' = childTx,
  }

  def addRead(m: str -> Set[str], t: str, rs: Set[str]): str -> Set[str] =
    m.set(t, m.get(t).union(rs.filter(r => not(wrote(t, r)))))

  // One statement: reads rs, then writes ws, or aborts on a conflict.
  action stmt(t: str, rs: Set[str], fk: bool, ws: str -> bool, child: bool): bool = all {
    status.get(t) == "active",
    ops.get(t) < MaxOps,
    if (ws.keys().exists(r => stmtConflict(t, r))) abortStmt(t)
    else unchangedExcept(
      status,
      addRead(reads, t, rs),
      if (fk) addRead(fkReads, t, rs) else fkReads,
      writes.set(t, writes.get(t).keys().union(ws.keys()).mapBy(r =>
        if (ws.keys().contains(r)) ws.get(r) else writes.get(t).get(r))),
      ops.set(t, ops.get(t) + 1),
      if (child) childTx.union(Set(t)) else childTx,
    ),
  }

  action Read(t: str, r: str): bool = stmt(t, Set(r), false, Map(), false)

  // UPDATE ... WHERE: reads r, then inserts w if it is absent or deletes it
  // if it is present.
  action ReadWrite(t: str, r: str, w: str): bool =
    stmt(t, Set(r), false, Map(w -> not(visible(t, w))), false)

  action DeleteParent(t: str): bool = all {
    visible(t, Parent),
    Children.forall(c => not(visible(t, c))),
    stmt(t, Children, true, Map(Parent -> false), false),
  }

  action InsertChild(t: str, c: str): bool = all {
    not(visible(t, c)),
    visible(t, Parent),
    stmt(t, Set(Parent), true, Map(c -> true), true),
  }

  action Prepare(t: str): bool = all {
    status.get(t) == "active",
    status' = status.set(t, "preparing"),
    clock' = clock + 1,
    endTs' = endTs.set(t, clock + 1),
    begin' = begin, writes' = writes, reads' = reads, fkReads' = fkReads, hist' = hist,
    ops' = ops, childTx' = childTx,
  }

  action Validate(t: str): bool = all {
    status.get(t) == "preparing",
    val bad = not(readOnly(t)) and (writeConflict(t) or readConflict(t))
    unchangedExcept(status.set(t, if (bad) "vaborted" else "validated"),
                    reads, fkReads, writes, ops, childTx),
  }

  action Finish(t: str): bool = all {
    status.get(t) == "validated",
    status' = status.set(t, "committed"),
    hist' = Rows.mapBy(r =>
      if (wrote(t, r)) hist.get(r).append((endTs.get(t), writes.get(t).get(r), t))
      else hist.get(r)),
    clock' = clock, begin' = begin, endTs' = endTs, writes' = writes, reads' = reads,
    fkReads' = fkReads, ops' = ops, childTx' = childTx,
  }

  action Rollback(t: str): bool = all {
    status.get(t) == "active",
    abortStmt(t),
  }

  action Init: bool = all {
    clock' = 0,
    status' = Txs.mapBy(t => "idle"),
    begin' = Txs.mapBy(t => 0),
    endTs' = Txs.mapBy(t => 0),
    writes' = Txs.mapBy(t => Map()),
    reads' = Txs.mapBy(t => Set()),
    fkReads' = Txs.mapBy(t => Set()),
    hist' = Rows.mapBy(r => [(0, not(Children.contains(r)), "init")]),
    ops' = Txs.mapBy(t => 0),
    childTx' = Set(),
  }

  action Done: bool = all {
    Txs.forall(t => Set("committed", "aborted", "vaborted").contains(status.get(t))),
    clock' = clock, status' = status, begin' = begin, endTs' = endTs, writes' = writes,
    reads' = reads, fkReads' = fkReads, hist' = hist, ops' = ops, childTx' = childTx,
  }

  action Next: bool = any {
    nondet t = oneOf(Txs)
    any {
      Begin(t),
      Prepare(t),
      Validate(t),
      Finish(t),
      Rollback(t),
      nondet r = oneOf(Rows)
      nondet w = oneOf(Rows)
      all {
        PlainRows != Set(),
        PlainRows.contains(r),
        PlainRows.contains(w),
        any { Read(t, r), ReadWrite(t, r, w) },
      },
      all { Children != Set(), DeleteParent(t) },
      nondet c = oneOf(Rows)
      all { Children.contains(c), InsertChild(t, c) },
    },
    Done,
  }

  // The direct serialization graph (Adya) of the transactions in s. Reads
  // come from the snapshot at begin, so the edges follow from timestamps:
  //   ww  a and b wrote the same row, a ended first
  //   wr  b read a row that a wrote, a ended before b began
  //   rw  a read a row that b wrote, b ended after a began
  def edges(s: Set[str]): Set[(str, str)] =
    tuples(s, s).filter(e => val a = e._1 val b = e._2 and {
      a != b,
      or {
        writes.get(a).keys().intersect(writes.get(b).keys()) != Set()
          and endTs.get(a) < endTs.get(b),
        reads.get(b).intersect(writes.get(a).keys()) != Set() and endTs.get(a) < begin.get(b),
        reads.get(a).intersect(writes.get(b).keys()) != Set() and endTs.get(b) > begin.get(a),
      },
    })

  def hasCycle(s: Set[str]): bool =
    val e = edges(s)
    val closure = s.fold(e, (acc, _x) =>
      acc.union(tuples(acc, e).filter(p => p._1._2 == p._2._1).map(p => (p._1._1, p._2._2))))
    closure.exists(p => p._1 == p._2)

  def committed: Set[str] = Txs.filter(t => status.get(t) == "committed")

  // The committed transactions have an equivalent serial order.
  val Serializable: bool = not(hasCycle(committed))

  // The committed database has no child row without its parent row.
  val NoOrphan: bool =
    Children.forall(c => existsAt(c, clock) implies existsAt(Parent, clock))

  // A transaction with an empty write set never fails validation.
  val ReadOnlyNeverAborts: bool =
    Txs.forall(t => status.get(t) == "vaborted" implies not(readOnly(t)))

  // Each validation abort was needed: with the aborted transaction added,
  // the committed transactions have a cycle. It fails when the rule aborts
  // a transaction that had a serial order (a false abort).
  val NoFalseAbort: bool =
    Txs.forall(t => status.get(t) == "vaborted" implies hasCycle(committed.union(Set(t))))

  // Two child writers that overlap in time do not both commit. The exclusive
  // parent lock (MvccForeignKey.qnt, FixLockParent) has this cost.
  val ChildWritersSerialize: bool =
    childTx.forall(t => childTx.forall(u => or {
      t == u,
      status.get(t) != "committed",
      status.get(u) != "committed",
      endTs.get(t) < begin.get(u),
      endTs.get(u) < begin.get(t),
    }))

  val TypeOK: bool = and {
    clock >= 0,
    Txs.forall(t => Set("idle", "active", "preparing", "validated", "committed", "aborted",
                        "vaborted").contains(status.get(t))),
  }
}
