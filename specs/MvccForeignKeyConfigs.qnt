// -*- mode: Bluespec; -*-
// Configurations of MvccForeignKey.qnt. See the Makefile for how the comment
// above each module is read.

// Expect no error: the fix, three transactions and two child rows.
// Invariants: TypeOK NoOrphan ChildWritersSerialize
module main {
  import MvccForeignKey(
    Txs = Set("a", "b", "c"),
    Children = Set("c1", "c2"),
    FixLockParent = true
  ).* from "./MvccForeignKey"
}

// Expect NoOrphan to fail: turso main. One transaction deletes p, a
// concurrent one inserts a child row of p. Both FK checks pass in their
// snapshots, the write sets do not overlap, and both commit (issue #5955).
// Invariants: NoOrphan
module orphanChild {
  import MvccForeignKey(
    Txs = Set("a", "b"),
    Children = Set("c1"),
    FixLockParent = false
  ).* from "./MvccForeignKey"
}

// Expect ChildWritersSerialize to fail: turso main lets two concurrent
// transactions each insert a child row of p and both commit. With the fix
// they conflict on p (see main): the cost of the fix.
// Invariants: ChildWritersSerialize
module childWritersOverlap {
  import MvccForeignKey(
    Txs = Set("a", "b"),
    Children = Set("c1", "c2"),
    FixLockParent = false
  ).* from "./MvccForeignKey"
}
