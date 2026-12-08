// -*- mode: Bluespec; -*-
/**
 * Commit validation for an optional SERIALIZABLE level of Turso MVCC.
 *
 * Levels. A transaction in SerTxs runs at SERIALIZABLE, the others at
 * REPEATABLE READ (snapshot isolation, turso main 480814af). COMMIT always
 * checks the write set (check_version_conflicts, mod.rs:2510). A SERIALIZABLE
 * transaction also checks each key it read, or looked for and did not find,
 * as Hekaton does (Larson et al., VLDB 2011, section 3.2). With FkCheck, every
 * transaction checks the keys that its FK checks read, at both levels: the FK
 * check follows PRAGMA foreign_keys. A key fails the check when a commit after
 * the snapshot and before the end timestamp wrote it.
 *
 * A transaction with an empty write set does not validate. Its serialization
 * point is its begin timestamp.
 *
 * Commit has three steps, as in turso: Prepare takes the end timestamp
 * (Preparing), Validate runs the checks, Finish commits. Other transactions
 * run between the steps.
 *
 * Speculative reads (Speculative). A transaction that begins after a
 * Preparing writer took its end timestamp sees the writes of that writer and
 * takes a commit dependency on it (Hekaton section 2.7,
 * register_commit_dependency, mod.rs:11380). It commits only after the writer
 * commits, and aborts if the writer aborts. Without Speculative, Begin waits
 * until no writer is Preparing.
 *
 * Memory and GC (Gc). hist holds the committed versions in memory. base is
 * the B-tree, which a reader uses when hist of the key is empty. Validation
 * reads only hist and the write sets of live writers, never base. GC applies
 * Rule 2 (drop a version that a version at or below the low-water mark
 * supersedes, mod.rs:8874) and Rule 3 (move the last version to the B-tree
 * when no transaction is live, mod.rs:8893). EagerGc is a variant that
 * ignores the live transactions.
 *
 * Table stamps (UseStamp). Each table keeps the highest end timestamp of a
 * writer of the table. Validation skips the keys of a table whose stamp is at
 * or below the begin timestamp. StampAtPrepare bumps the stamp when the
 * writer takes its end timestamp. Without it, Finish bumps it.
 *
 * Scans. PlainKeys is ordered. A scan reads every key from lo to hi, present
 * or not, so an insert into the range is a phantom.
 *
 * Rows have only an existence bit, so each write changes the key. Not
 * modeled: cursors that stop inside a range, savepoints, the log.
 */
module MvccSerializable {
  const Txs: Set[str]
  // Keys of the plain table, in key order. Empty means only the FK actions.
  const PlainKeys: List[str]
  // Child rows of p for the FK actions. Empty means no FK actions.
  const Children: Set[str]
  const SerTxs: Set[str]
  const FkCheck: bool
  const MaxOps: int
  // Validation counts a Preparing writer with an end timestamp in the window
  // as committed. False is a variant that sees only committed writers.
  const SeePreparing: bool
  const Speculative: bool
  const Gc: bool
  const EagerGc: bool
  const UseStamp: bool
  const StampAtPrepare: bool

  pure val Parent = "p"
  pure val Plain = PlainKeys.foldl(Set(), (acc, k) => acc.union(Set(k)))
  pure val Rows = Plain.union(Children).union(if (Children == Set()) Set() else Set(Parent))
  pure val Live = Set("active", "preparing", "validated")
  pure val Prepared = Set("preparing", "validated")
  pure val Ended = Set("committed", "aborted", "vaborted", "daborted")
  pure val MaxTs = 1000

  pure def table(r: str): str =
    if (r == Parent) "parent" else if (Children.contains(r)) "child" else "plain"

  pure val Tables = Rows.map(r => table(r))

  type Tx = {
    status: str, begin: int, end: int, writes: str -> bool, reads: Set[str],
    fkReads: Set[str], deps: Set[str], ops: int, child: bool,
  }

  var clock: int
  var txs: str -> Tx
  // Committed versions in memory: (end ts, exists, writer).
  var hist: str -> List[(int, bool, str)]
  var base: str -> bool
  var stamp: str -> int
  // Some validation used the table stamps and got another answer than the
  // full check.
  var stampMiss: bool

  def tx(t: str): Tx = txs.get(t)
  def wrote(t: str, r: str): bool = tx(t).writes.keys().contains(r)
  def isLive(t: str): bool = Live.contains(tx(t).status)
  def isPrepared(t: str): bool = Prepared.contains(tx(t).status)

  // The version of r that t reads: (ts, exists, writer), with writer "" for
  // the B-tree. A Preparing writer below the snapshot is read speculatively.
  def source(t: str, r: str): (int, bool, str) =
    val fromHist = hist.get(r).foldl((-1, base.get(r), ""), (acc, e) =>
      if (e._1 <= tx(t).begin and e._1 > acc._1) e else acc)
    Txs.fold(fromHist, (acc, u) =>
      if (Speculative and u != t and isPrepared(u) and wrote(u, r)
          and tx(u).end < tx(t).begin and tx(u).end > acc._1)
        (tx(u).end, tx(u).writes.get(r), u)
      else acc)

  def visible(t: str, r: str): bool =
    if (wrote(t, r)) tx(t).writes.get(r) else source(t, r)._2

  // The writers that t depends on when it reads rs.
  def specDeps(t: str, rs: Set[str]): Set[str] =
    rs.filter(r => not(wrote(t, r))).map(r => source(t, r)._3)
      .filter(u => Txs.contains(u)).filter(u => isPrepared(u))

  // The latest committed existence of r.
  def existsNow(r: str): bool =
    hist.get(r).foldl((-1, base.get(r)), (acc, e) =>
      if (e._1 > acc._1) (e._1, e._2) else acc)._2

  // is_write_write_conflict at the statement.
  def stmtConflict(t: str, r: str): bool = or {
    hist.get(r).select(e => e._1 > tx(t).begin).length() > 0,
    Txs.exists(u => u != t and isLive(u) and wrote(u, r)),
  }

  // A commit after the snapshot of t and before its end wrote r, or a writer
  // of r is Preparing with an end timestamp in that window. Validation reads
  // memory only: hist and the write sets of live writers.
  def changedInWindow(t: str, r: str): bool = or {
    hist.get(r).select(e => e._3 != t and e._1 > tx(t).begin and e._1 < tx(t).end).length() > 0,
    SeePreparing and Txs.exists(u => and {
      u != t, isPrepared(u), wrote(u, r),
      tx(u).end > tx(t).begin, tx(u).end < tx(t).end,
    }),
  }

  def writeConflict(t: str): bool = tx(t).writes.keys().exists(r => changedInWindow(t, r))

  def checkedReads(t: str): Set[str] =
    (if (SerTxs.contains(t)) tx(t).reads else Set())
      .union(if (FkCheck) tx(t).fkReads else Set())

  def readConflictFull(t: str): bool = checkedReads(t).exists(r => changedInWindow(t, r))

  def readConflictStamp(t: str): bool =
    checkedReads(t).exists(r => stamp.get(table(r)) > tx(t).begin and changedInWindow(t, r))

  def readOnly(t: str): bool = tx(t).writes.keys() == Set()

  action setTx(t: str, x: Tx): bool = all {
    txs' = txs.set(t, x),
    clock' = clock, hist' = hist, base' = base, stamp' = stamp, stampMiss' = stampMiss,
  }

  action abortWith(t: str, s: str): bool = setTx(t, { ...tx(t), status: s })

  action Begin(t: str): bool = all {
    tx(t).status == "idle",
    Speculative or Txs.forall(u => not(isPrepared(u))),
    txs' = txs.set(t, { ...tx(t), status: "active", begin: clock + 1 }),
    clock' = clock + 1,
    hist' = hist, base' = base, stamp' = stamp, stampMiss' = stampMiss,
  }

  def addReads(s: Set[str], t: str, rs: Set[str]): Set[str] =
    s.union(rs.filter(r => not(wrote(t, r))))

  // One statement: reads rs, then writes ws, or aborts on a conflict.
  action stmt(t: str, rs: Set[str], fk: bool, ws: str -> bool, child: bool): bool = all {
    tx(t).status == "active",
    tx(t).ops < MaxOps,
    if (ws.keys().exists(r => stmtConflict(t, r))) abortWith(t, "aborted")
    else setTx(t, { ...tx(t),
      reads: addReads(tx(t).reads, t, rs),
      fkReads: if (fk) addReads(tx(t).fkReads, t, rs) else tx(t).fkReads,
      deps: tx(t).deps.union(specDeps(t, rs)),
      writes: tx(t).writes.keys().union(ws.keys()).mapBy(r =>
        if (ws.keys().contains(r)) ws.get(r) else tx(t).writes.get(r)),
      ops: tx(t).ops + 1,
      child: tx(t).child or child,
    }),
  }

  def keyRange(lo: int, hi: int): Set[str] =
    PlainKeys.indices().filter(i => lo <= i and i <= hi).map(i => PlainKeys[i])

  // SELECT over the keys lo..hi.
  action Scan(t: str, lo: int, hi: int): bool = stmt(t, keyRange(lo, hi), false, Map(), false)

  // UPDATE ... WHERE: reads r, then inserts w if it is absent or deletes it
  // if it is present.
  action ReadWrite(t: str, r: str, w: str): bool =
    stmt(t, Set(r), false, Map(w -> not(visible(t, w))), false)

  action DeleteParent(t: str): bool = all {
    visible(t, Parent),
    Children.forall(c => not(visible(t, c))),
    stmt(t, Children.union(Set(Parent)), true, Map(Parent -> false), false),
  }

  action InsertChild(t: str, c: str): bool = all {
    not(visible(t, c)),
    visible(t, Parent),
    stmt(t, Set(Parent), true, Map(c -> true), true),
  }

  def bump(s: str -> int, t: str, ts: int): str -> int =
    s.keys().mapBy(tb =>
      if (tx(t).writes.keys().exists(r => table(r) == tb) and ts > s.get(tb)) ts
      else s.get(tb))

  action Prepare(t: str): bool = all {
    tx(t).status == "active",
    txs' = txs.set(t, { ...tx(t), status: "preparing", end: clock + 1 }),
    clock' = clock + 1,
    stamp' = if (StampAtPrepare) bump(stamp, t, clock + 1) else stamp,
    hist' = hist, base' = base, stampMiss' = stampMiss,
  }

  action Validate(t: str): bool = all {
    tx(t).status == "preparing",
    val full = readConflictFull(t)
    val used = if (UseStamp) readConflictStamp(t) else full
    val bad = not(readOnly(t)) and (writeConflict(t) or used)
    all {
      txs' = txs.set(t, { ...tx(t), status: if (bad) "vaborted" else "validated" }),
      stampMiss' = (stampMiss or (not(readOnly(t)) and used != full)),
      clock' = clock, hist' = hist, base' = base, stamp' = stamp,
    },
  }

  action Finish(t: str): bool = all {
    tx(t).status == "validated",
    tx(t).deps.forall(u => tx(u).status == "committed"),
    txs' = txs.set(t, { ...tx(t), status: "committed" }),
    hist' = Rows.mapBy(r =>
      if (wrote(t, r)) hist.get(r).append((tx(t).end, tx(t).writes.get(r), t))
      else hist.get(r)),
    stamp' = if (StampAtPrepare) stamp else bump(stamp, t, tx(t).end),
    clock' = clock, base' = base, stampMiss' = stampMiss,
  }

  // A writer that t read speculatively aborted (abort_now).
  action DepAbort(t: str): bool = all {
    isLive(t),
    tx(t).deps.exists(u => Set("aborted", "vaborted", "daborted").contains(tx(u).status)),
    abortWith(t, "daborted"),
  }

  action Rollback(t: str): bool = all {
    tx(t).status == "active",
    abortWith(t, "aborted"),
  }

  // The low-water mark: the lowest begin of a live transaction
  // (compute_lwm, mod.rs:8227).
  def lwm: int =
    if (EagerGc) clock
    else Txs.fold(MaxTs, (acc, t) => if (isLive(t) and tx(t).begin < acc) tx(t).begin else acc)

  action GcRow(r: str): bool = all {
    Gc,
    val m = lwm
    // Rule 2: drop a version that a version at or below lwm supersedes.
    val kept = hist.get(r).select(e =>
      not(hist.get(r).select(e2 => e2._1 > e._1 and e2._1 <= m).length() > 0))
    // Rule 3: with no live transaction the B-tree takes the last version.
    val rule3 = m == MaxTs or EagerGc
    val last = kept.foldl((-1, base.get(r)), (acc, e) => if (e._1 > acc._1) (e._1, e._2) else acc)
    val newHist = if (rule3) [] else kept
    all {
      newHist != hist.get(r),
      hist' = hist.set(r, newHist),
      base' = if (rule3) base.set(r, last._2) else base,
      clock' = clock, txs' = txs, stamp' = stamp, stampMiss' = stampMiss,
    },
  }

  action Init: bool = all {
    clock' = 0,
    txs' = Txs.mapBy(t => {
      status: "idle", begin: 0, end: 0, writes: Map(), reads: Set(), fkReads: Set(),
      deps: Set(), ops: 0, child: false,
    }),
    hist' = Rows.mapBy(r => [(0, not(Children.contains(r)), "init")]),
    base' = Rows.mapBy(r => not(Children.contains(r))),
    stamp' = Tables.mapBy(tb => 0),
    stampMiss' = false,
  }

  action Done: bool = all {
    Txs.forall(t => Ended.contains(tx(t).status)),
    clock' = clock, txs' = txs, hist' = hist, base' = base, stamp' = stamp,
    stampMiss' = stampMiss,
  }

  action Next: bool = any {
    nondet t = oneOf(Txs)
    any {
      Begin(t),
      Prepare(t),
      Validate(t),
      Finish(t),
      DepAbort(t),
      Rollback(t),
      all {
        Plain != Set(),
        nondet lo = oneOf(PlainKeys.indices())
        nondet hi = oneOf(PlainKeys.indices())
        all { lo <= hi, Scan(t, lo, hi) },
      },
      all {
        Plain != Set(),
        nondet r = oneOf(Rows)
        nondet w = oneOf(Rows)
        all { Plain.contains(r), Plain.contains(w), ReadWrite(t, r, w) },
      },
      all { Children != Set(), DeleteParent(t) },
      nondet c = oneOf(Rows)
      all { Children.contains(c), InsertChild(t, c) },
    },
    all { Gc, nondet r = oneOf(Rows) GcRow(r) },
    Done,
  }

  // The direct serialization graph (Adya) of the transactions in s. Reads
  // come from the snapshot at begin, so the edges follow from timestamps:
  //   ww  a and b wrote the same row, a ended first
  //   wr  b read a row that a wrote, a ended before b began
  //   rw  a read a row that b wrote, b ended after a began
  def edges(s: Set[str]): Set[(str, str)] =
    tuples(s, s).filter(e => val a = tx(e._1) val b = tx(e._2) and {
      e._1 != e._2,
      or {
        a.writes.keys().intersect(b.writes.keys()) != Set() and a.end < b.end,
        b.reads.intersect(a.writes.keys()) != Set() and a.end < b.begin,
        a.reads.intersect(b.writes.keys()) != Set() and b.end > a.begin,
      },
    })

  def hasCycle(s: Set[str]): bool =
    val e = edges(s)
    val closure = s.fold(e, (acc, _x) =>
      acc.union(tuples(acc, e).filter(p => p._1._2 == p._2._1).map(p => (p._1._1, p._2._2))))
    closure.exists(p => p._1 == p._2)

  def committed: Set[str] = Txs.filter(t => tx(t).status == "committed")

  // The committed transactions have an equivalent serial order.
  val Serializable: bool = not(hasCycle(committed))

  // The committed database has no child row without its parent row.
  val NoOrphan: bool = Children.forall(c => existsNow(c) implies existsNow(Parent))

  // A transaction with an empty write set never fails validation.
  val ReadOnlyNeverAborts: bool =
    Txs.forall(t => tx(t).status == "vaborted" implies not(readOnly(t)))

  // Each validation abort was needed: with the aborted transaction added,
  // the committed transactions have a cycle.
  val NoFalseAbort: bool =
    Txs.forall(t => tx(t).status == "vaborted" implies hasCycle(committed.union(Set(t))))

  // Two child writers that overlap in time do not both commit. The exclusive
  // parent lock (MvccForeignKey.qnt, FixLockParent) has this cost.
  val ChildWritersSerialize: bool =
    Txs.forall(t => Txs.forall(u => or {
      t == u, not(tx(t).child), not(tx(u).child),
      tx(t).status != "committed", tx(u).status != "committed",
      tx(t).end < tx(u).begin, tx(u).end < tx(t).begin,
    }))

  // GC keeps in memory every commit that a live transaction must check: each
  // version committed after its begin.
  val RetainsCommitsAfterBegin: bool =
    Txs.forall(t => isLive(t) implies committed.forall(u =>
      tx(u).end > tx(t).begin implies tx(u).writes.keys().forall(r =>
        hist.get(r).select(e => e._1 == tx(u).end and e._3 == u).length() > 0)))

  // Validation with the table stamps gives the answer of the full check.
  val StampAgrees: bool = not(stampMiss)

  // A transaction commits only after every writer it read speculatively.
  val DepsCommitFirst: bool =
    Txs.forall(t => tx(t).status == "committed" implies
      tx(t).deps.forall(u => tx(u).status == "committed" and tx(u).end < tx(t).begin))

  val TypeOK: bool = and {
    clock >= 0,
    clock < MaxTs,
    Txs.forall(t => Set("idle", "active", "preparing", "validated", "committed", "aborted",
                        "vaborted", "daborted").contains(tx(t).status)),
  }
}
