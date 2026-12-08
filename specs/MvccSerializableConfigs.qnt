// -*- mode: Bluespec; -*-
// Configurations of MvccSerializable.qnt. See the Makefile for how the comment
// above each module is read.

// Expect no error: Hekaton validation of every read, three transactions,
// plain reads and writes on two rows.
// Invariants: TypeOK Serializable ReadOnlyNeverAborts
module main {
  import MvccSerializable(
    Txs = Set("a", "b", "c"),
    PlainRows = Set("x", "y"),
    Children = Set(),
    Mode = "ser",
    MaxOps = 2,
    SeePreparing = true
  ).* from "./MvccSerializable"
}

// Expect Serializable to fail: turso main. Write skew: a reads x and writes
// y, b reads y and writes x, both commit.
// Invariants: Serializable
module writeSkew {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainRows = Set("x", "y"),
    Children = Set(),
    Mode = "si",
    MaxOps = 1,
    SeePreparing = true
  ).* from "./MvccSerializable"
}

// Expect NoFalseAbort to fail: the cost of Hekaton validation. a reads x,
// b writes x and commits, a writes y. a fails validation, but the order
// a, b is serial.
// Invariants: NoFalseAbort
module falseAbort {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainRows = Set("x", "y"),
    Children = Set(),
    Mode = "ser",
    MaxOps = 1,
    SeePreparing = true
  ).* from "./MvccSerializable"
}

// Expect NoOrphan to fail: turso main with foreign keys (issue #5955).
// Invariants: NoOrphan
module fkSi {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainRows = Set(),
    Children = Set("c1"),
    Mode = "si",
    MaxOps = 1,
    SeePreparing = true
  ).* from "./MvccSerializable"
}

// Expect no error: only the reads of FK checks are validated. No orphan, and
// read-only transactions never abort.
// Invariants: TypeOK NoOrphan ReadOnlyNeverAborts
module fkOnly {
  import MvccSerializable(
    Txs = Set("a", "b", "c"),
    PlainRows = Set(),
    Children = Set("c1", "c2"),
    Mode = "fk",
    MaxOps = 2,
    SeePreparing = true
  ).* from "./MvccSerializable"
}

// Expect ChildWritersSerialize to fail: with FK-only validation two
// concurrent child writers of p both commit. The exclusive parent lock does
// not allow this.
// Invariants: ChildWritersSerialize
module fkOnlyChildWritersOverlap {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainRows = Set(),
    Children = Set("c1", "c2"),
    Mode = "fk",
    MaxOps = 1,
    SeePreparing = true
  ).* from "./MvccSerializable"
}

// Expect Serializable to fail: FK-only validation keeps foreign keys, but
// plain write skew stays possible. It is not a serializable mode.
// Invariants: Serializable
module fkOnlyNotSerializable {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainRows = Set("x", "y"),
    Children = Set(),
    Mode = "fk",
    MaxOps = 1,
    SeePreparing = true
  ).* from "./MvccSerializable"
}

// Expect no error: serializable mode with the FK actions.
// Invariants: TypeOK NoOrphan Serializable
module fkSer {
  import MvccSerializable(
    Txs = Set("a", "b", "c"),
    PlainRows = Set(),
    Children = Set("c1", "c2"),
    Mode = "ser",
    MaxOps = 2,
    SeePreparing = true
  ).* from "./MvccSerializable"
}

// Expect Serializable to fail: validation that sees only committed writers.
// a and b each read the row the other writes, both take an end timestamp,
// and each validates before the other commits.
// Invariants: Serializable
module ignorePreparing {
  import MvccSerializable(
    Txs = Set("a", "b"),
    PlainRows = Set("x", "y"),
    Children = Set(),
    Mode = "ser",
    MaxOps = 1,
    SeePreparing = false
  ).* from "./MvccSerializable"
}
