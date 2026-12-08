// -*- mode: Bluespec; -*-
// Configurations of MvccSerializable.qnt. See the Makefile for how the comment
// above each module is read.

// Expect no error: every transaction SERIALIZABLE, three transactions,
// scans and updates on two keys, validation with the table stamps.
// Invariants: TypeOK Serializable ReadOnlyNeverAborts StampAgrees
module main {
  import MvccSerializable(
    Txs = Set("a", "b", "c"),
    PlainKeys = ["x", "y"],
    Children = Set(),
    SerTxs = Set("a", "b", "c"),
    FkCheck = false,
    MaxOps = 2,
    SeePreparing = true,
    Speculative = false,
    Gc = false,
    EagerGc = false,
    UseStamp = true,
    StampAtPrepare = true
  ).* from "./MvccSerializable"
}

// Expect no error: speculative reads of Preparing writers and commit
// dependencies, three transactions of one statement each.
// Invariants: TypeOK Serializable DepsCommitFirst StampAgrees
module speculative {
  import MvccSerializable(
    Txs = Set("a", "b", "c"),
    PlainKeys = ["x", "y"],
    Children = Set(),
    SerTxs = Set("a", "b", "c"),
    FkCheck = false,
    MaxOps = 1,
    SeePreparing = true,
    Speculative = true,
    Gc = false,
    EagerGc = false,
    UseStamp = true,
    StampAtPrepare = true
  ).* from "./MvccSerializable"
}

// Expect no error: GC Rules 2 and 3 run between all steps, with
// speculative reads. Validation finds every commit it needs in memory.
// Invariants: TypeOK Serializable RetainsCommitsAfterBegin
module gc {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainKeys = ["x", "y"],
    Children = Set(),
    SerTxs = Set("a", "b"),
    FkCheck = false,
    MaxOps = 2,
    SeePreparing = true,
    Speculative = true,
    Gc = true,
    EagerGc = false,
    UseStamp = true,
    StampAtPrepare = true
  ).* from "./MvccSerializable"
}

// Expect RetainsCommitsAfterBegin to fail: a GC that ignores live
// transactions drops a commit that a live transaction must check.
// Invariants: RetainsCommitsAfterBegin
module eagerGc {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainKeys = ["x", "y"],
    Children = Set(),
    SerTxs = Set("a", "b"),
    FkCheck = false,
    MaxOps = 1,
    SeePreparing = true,
    Speculative = false,
    Gc = true,
    EagerGc = true,
    UseStamp = true,
    StampAtPrepare = true
  ).* from "./MvccSerializable"
}

// Expect StampAgrees to fail: a stamp bumped at Finish misses a writer
// that is Preparing with an end timestamp in the window.
// Invariants: StampAgrees
module stampAtFinish {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainKeys = ["x", "y"],
    Children = Set(),
    SerTxs = Set("a", "b"),
    FkCheck = false,
    MaxOps = 1,
    SeePreparing = true,
    Speculative = false,
    Gc = false,
    EagerGc = false,
    UseStamp = true,
    StampAtPrepare = false
  ).* from "./MvccSerializable"
}

// Expect Serializable to fail: REPEATABLE READ (turso main). a reads x and
// writes y, b reads y and writes x, both commit.
// Invariants: Serializable
module writeSkew {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainKeys = ["x", "y"],
    Children = Set(),
    SerTxs = Set(),
    FkCheck = false,
    MaxOps = 1,
    SeePreparing = true,
    Speculative = false,
    Gc = false,
    EagerGc = false,
    UseStamp = true,
    StampAtPrepare = true
  ).* from "./MvccSerializable"
}

// Expect Serializable to fail: a SERIALIZABLE transaction next to a
// REPEATABLE READ one. The level promises a serial order only when every
// writer runs at SERIALIZABLE, as in PostgreSQL.
// Invariants: Serializable
module mixedLevels {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainKeys = ["x", "y"],
    Children = Set(),
    SerTxs = Set("a"),
    FkCheck = false,
    MaxOps = 1,
    SeePreparing = true,
    Speculative = false,
    Gc = false,
    EagerGc = false,
    UseStamp = true,
    StampAtPrepare = true
  ).* from "./MvccSerializable"
}

// Expect NoFalseAbort to fail: the cost of Hekaton validation. a reads x,
// b writes x and commits, a writes y. a fails validation, but a then b is
// serial.
// Invariants: NoFalseAbort
module falseAbort {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainKeys = ["x", "y"],
    Children = Set(),
    SerTxs = Set("a", "b"),
    FkCheck = false,
    MaxOps = 1,
    SeePreparing = true,
    Speculative = false,
    Gc = false,
    EagerGc = false,
    UseStamp = true,
    StampAtPrepare = true
  ).* from "./MvccSerializable"
}

// Expect Serializable to fail: validation that sees only committed
// writers. a and b each read the key the other writes, both take an end
// timestamp, and each validates before the other commits.
// Invariants: Serializable
module ignorePreparing {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainKeys = ["x", "y"],
    Children = Set(),
    SerTxs = Set("a", "b"),
    FkCheck = false,
    MaxOps = 1,
    SeePreparing = false,
    Speculative = false,
    Gc = false,
    EagerGc = false,
    UseStamp = false,
    StampAtPrepare = true
  ).* from "./MvccSerializable"
}

// Expect NoOrphan to fail: turso main with foreign keys (issue #5955).
// Invariants: NoOrphan
module fkSi {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainKeys = [],
    Children = Set("c1"),
    SerTxs = Set(),
    FkCheck = false,
    MaxOps = 1,
    SeePreparing = true,
    Speculative = false,
    Gc = false,
    EagerGc = false,
    UseStamp = true,
    StampAtPrepare = true
  ).* from "./MvccSerializable"
}

// Expect no error: REPEATABLE READ with the FK check at COMMIT, which
// follows foreign_keys. Speculative reads and GC on.
// Invariants: TypeOK NoOrphan ReadOnlyNeverAborts StampAgrees RetainsCommitsAfterBegin
module fkCheck {
  import MvccSerializable(
    Txs = Set("a", "b", "c"),
    PlainKeys = [],
    Children = Set("c1", "c2"),
    SerTxs = Set(),
    FkCheck = true,
    MaxOps = 2,
    SeePreparing = true,
    Speculative = true,
    Gc = true,
    EagerGc = false,
    UseStamp = true,
    StampAtPrepare = true
  ).* from "./MvccSerializable"
}

// Expect ChildWritersSerialize to fail: with the FK check at COMMIT two
// concurrent child writers of p both commit. The exclusive parent lock does
// not allow this.
// Invariants: ChildWritersSerialize
module fkCheckChildWritersOverlap {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainKeys = [],
    Children = Set("c1", "c2"),
    SerTxs = Set(),
    FkCheck = true,
    MaxOps = 1,
    SeePreparing = true,
    Speculative = false,
    Gc = false,
    EagerGc = false,
    UseStamp = true,
    StampAtPrepare = true
  ).* from "./MvccSerializable"
}

// Expect Serializable to fail: the FK check keeps foreign keys, but write
// skew stays at REPEATABLE READ.
// Invariants: Serializable
module fkCheckNotSerializable {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainKeys = ["x", "y"],
    Children = Set(),
    SerTxs = Set(),
    FkCheck = true,
    MaxOps = 1,
    SeePreparing = true,
    Speculative = false,
    Gc = false,
    EagerGc = false,
    UseStamp = true,
    StampAtPrepare = true
  ).* from "./MvccSerializable"
}

// Expect no error: SERIALIZABLE with the FK actions.
// Invariants: TypeOK NoOrphan Serializable
module fkSer {
  import MvccSerializable(
    Txs = Set("a", "b", "c"),
    PlainKeys = [],
    Children = Set("c1", "c2"),
    SerTxs = Set("a", "b", "c"),
    FkCheck = true,
    MaxOps = 2,
    SeePreparing = true,
    Speculative = false,
    Gc = false,
    EagerGc = false,
    UseStamp = true,
    StampAtPrepare = true
  ).* from "./MvccSerializable"
}
