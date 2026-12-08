// Configurations of MvccGroupCommit.qnt. Each module sets the constants of
// one configuration. The comment above a module gives the result to expect
// and the invariants to check. The Makefile reads these comments.

// Expect no error: the code today. Three commits, a and c with FULL, b with
// NORMAL. Each COMMIT statement can drop at any step. A retry takes a new
// ticket. CommittedDurable and RecoveryNoRolledBack fail in the code today:
// see dropCommitsUnsynced and dropResurrects.
// Invariants: TypeOK AckDurable AckLogged CommittedLogged OneFramePerTx
module main {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// The module for make traces. As main, but a transaction acts only where the
// engine gives control back, so the trace replay can follow it. It is not
// model checked.
// Invariants: TypeOK AckDurable AckLogged CommittedLogged OneFramePerTx
module mbt {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = true,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect CommittedDurable to fail: a COMMIT that drops after its record is
// written makes the transaction Committed before any fsync covers it
// (cleanup_dropped_commit, mod.rs:7296). The same holds for a waiter that
// abandoned after its write was issued (finish_abandoned_group_waiter,
// mod.rs:1933). No COMMIT returns success there, so AckDurable holds.
// Invariants: CommittedDurable
module dropCommitsUnsynced {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect RecoveryNoRolledBack to fail: a transaction rolls back while its
// frame is in the file, and a crash replays it. Four paths. A COMMIT drops
// while the write of its own record is issued (one transaction, the shortest
// path). A leader drops after it issued the write of an abandoned waiter. A
// waiter drops between the owner check of the leader and log_tx. A waiter
// drops, reads log_appended as false, and the leader marks its record
// written before abandon_if_issued.
// Invariants: RecoveryNoRolledBack
module dropResurrects {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: no COMMIT drops. A positive control for CommittedDurable:
// without drops, a Committed FULL transaction is on disk. RecoveryNoRolledBack
// holds by construction here, because nothing rolls back.
// Invariants: TypeOK AckDurable AckLogged CommittedLogged OneFramePerTx CommittedDurable RecoveryNoRolledBack
module noDrop {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = false,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect AckDurable to fail: without needs_full_sync, a NORMAL leader skips
// the fsync and marks the record of a FULL waiter durable.
// Invariants: AckDurable
module noFullSyncWritten {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = false,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: without dense_prefix_cap. Not shown needed at these
// bounds: TLC finds no error with this guard off and the other
// two hole guards on.
// Invariants: TypeOK AckDurable AckLogged CommittedLogged OneFramePerTx
module noDensePrefix {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = false,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: without the hole in written_through. Not shown needed at
// these bounds: TLC finds no error with this guard off and the other
// two hole guards on.
// Invariants: TypeOK AckDurable AckLogged CommittedLogged OneFramePerTx
module noRetryHole {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = false,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: without the retry check in take_work. Not shown needed at
// these bounds: TLC finds no error with this guard off and the other
// two hole guards on.
// Invariants: TypeOK AckDurable AckLogged CommittedLogged OneFramePerTx
module noRetryBlocksLead {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = false,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect AckDurable to fail: without the three hole guards (the retry check
// in take_work, the hole in written_through and dense_prefix_cap). A later
// ticket marks the retry ticket durable, and its waiter returns success with
// no frame in the log.
// Invariants: AckDurable
module noHoleGuards {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = false,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = false,
    GuardRetryHole = false,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverBatchTwo to fail: a leader writes a batch of two records.
// Invariants: NeverBatchTwo
module reachBatchTwo {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverRetry to fail: a waiter builds its record again after a retry.
// Invariants: NeverRetry
module reachRetry {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverAbandon to fail: a waiter abandons after its write was issued.
// Invariants: NeverAbandon
module reachAbandon {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverAbandonCommit to fail: the leader commits an abandoned waiter.
// Invariants: NeverAbandonCommit
module reachAbandonCommit {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverSyncPrefix to fail: a waiter fsyncs a written prefix that a dropped leader left.
// Invariants: NeverSyncPrefix
module reachSyncPrefix {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverDropCommit to fail: a dropped COMMIT with a written record becomes Committed.
// Invariants: NeverDropCommit
module reachDropCommit {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverNormalLeaderSyncs to fail: a NORMAL leader fsyncs because its batch has a FULL record.
// Invariants: NeverNormalLeaderSyncs
module reachNormalLeaderSyncs {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverWriteRolledBack to fail: a leader writes the frame of an owner that rolled back after the owner check.
// Invariants: NeverWriteRolledBack
module reachWriteRolledBack {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverRollbackWritten to fail: a dropped COMMIT rolls back while its frame is in the file.
// Invariants: NeverRollbackWritten
module reachRollbackWritten {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverAbandonRollback to fail: a dropping leader rolls back an abandoned waiter.
// Invariants: NeverAbandonRollback
module reachAbandonRollback {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverSkipDropped to fail: a leader skips the record of a transaction that left txs.
// Invariants: NeverSkipDropped
module reachSkipDropped {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverAllAcked to fail: every commit returns success.
// Invariants: NeverAllAcked
module reachAllAcked {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: the non-group path with one reader. Two direct commits, a
// with FULL, b with NORMAL. Each COMMIT statement can drop, which also stands
// for an fsync error. A reader that finished sees only rows that a process
// crash keeps. ReadsSurvivePowerLoss and RecoveryKeepsReadAborts fail here:
// see directDropReadUnsynced and directDropResurrects.
// Invariants: TypeOK AckDurable AckLogged CommittedLogged OneFramePerTx ReadsSurviveCrash
module direct {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a"),
    MaxTicket = 2,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set("a", "b"),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: as direct without drops. A reader waits for the notify of
// its dependency, which comes after the fsync of a FULL commit, so a finished
// reader saw only durable rows of FULL commits. RecoveryKeepsReadAborts is
// vacuous here: with CanDrop false no transaction rolls back, so sawGone
// stays empty. The test of the wait is directNoDepWait.
// Invariants: TypeOK AckDurable AckLogged CommittedLogged OneFramePerTx ReadsSurviveCrash ReadsSurvivePowerLoss RecoveryKeepsReadAborts
module directNoDrop {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a"),
    MaxTicket = 2,
    CanDrop = false,
    ReplaySegments = false,
    DirectTxs = Set("a", "b"),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect ReadsSurvivePowerLoss to fail: a direct FULL commit with no wait of
// the reader for its dependencies (GuardDepWait false). The reader sees the
// Preparing row once the commit started and finishes before the fsync. A
// power loss loses the row. CommittedDurable holds here: see
// directNoDepWaitDurable. So the failure comes from the reader.
// Invariants: ReadsSurvivePowerLoss
module directNoDepWait {
  import MvccGroupCommit(
    Txs = Set("a"),
    FullTxs = Set("a"),
    MaxTicket = 2,
    CanDrop = false,
    ReplaySegments = false,
    DirectTxs = Set("a"),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = false,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: as directNoDepWait. CommittedDurable alone holds, so only
// the reader wait stands between the Preparing row and a power loss.
// Invariants: CommittedDurable
module directNoDepWaitDurable {
  import MvccGroupCommit(
    Txs = Set("a"),
    FullTxs = Set("a"),
    MaxTicket = 2,
    CanDrop = false,
    ReplaySegments = false,
    DirectTxs = Set("a"),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = false,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect ReadsSurvivePowerLoss to fail: a direct FULL commit drops after its
// record is written. cleanup_dropped_commit makes it Committed and notifies
// its dependents (mod.rs:7340) before any fsync. A reader finishes and sees
// the row, and a power loss loses it. An fsync error at mod.rs:3546 takes the
// same path.
// Invariants: ReadsSurvivePowerLoss
module directDropReadUnsynced {
  import MvccGroupCommit(
    Txs = Set("a"),
    FullTxs = Set("a"),
    MaxTicket = 2,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set("a"),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect RecoveryKeepsReadAborts to fail: a direct commit drops after its
// frame is written but before log_appended is set. The rollback leaves the
// frame in the file (logical_log.rs:981). A reader sees the transaction as
// rolled back, and recovery replays it.
// Invariants: RecoveryKeepsReadAborts
module directDropResurrects {
  import MvccGroupCommit(
    Txs = Set("a"),
    FullTxs = Set(),
    MaxTicket = 2,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set("a"),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: as directDropReadUnsynced with the proposed fix. The
// cleanup fsyncs a FULL record before the transaction becomes Committed.
// Invariants: ReadsSurvivePowerLoss
module directFixSyncOnDrop {
  import MvccGroupCommit(
    Txs = Set("a"),
    FullTxs = Set("a"),
    MaxTicket = 2,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set("a"),
    Readers = Set("r"),
    FixSyncOnDrop = true,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: a group commit a and a direct commit b, both FULL, with
// drops. A later fsync on either path covers a dropped record of the other.
// Invariants: TypeOK AckDurable AckLogged CommittedLogged OneFramePerTx ReadsSurviveCrash
module mixed {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a", "b"),
    MaxTicket = 2,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set("b"),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverDirectDropCommit to fail: a direct commit drops after its
// record is written and becomes Committed.
// Invariants: NeverDirectDropCommit
module reachDirectDropCommit {
  import MvccGroupCommit(
    Txs = Set("a"),
    FullTxs = Set("a"),
    MaxTicket = 2,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set("a"),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverSpeculativeDone to fail: a reader finishes after it depended on
// a Preparing transaction.
// Invariants: NeverSpeculativeDone
module reachSpeculativeDone {
  import MvccGroupCommit(
    Txs = Set("a"),
    FullTxs = Set("a"),
    MaxTicket = 2,
    CanDrop = false,
    ReplaySegments = false,
    DirectTxs = Set("a"),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverCoveredLater to fail: the fsync of one path covers the dropped
// FULL record of the other path.
// Invariants: NeverCoveredLater
module reachCoveredLater {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a", "b"),
    MaxTicket = 2,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set("b"),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// The module for make traces of the direct path. As direct, but a transaction
// acts only where the engine gives control back. It is not model checked.
// Invariants: TypeOK AckDurable AckLogged CommittedLogged OneFramePerTx ReadsSurviveCrash
module mbtDirect {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a"),
    MaxTicket = 2,
    CanDrop = true,
    ReplaySegments = true,
    DirectTxs = Set("a", "b"),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect DependentsNotified to fail: a reader reads waiter b while b is
// Preparing and takes a commit dependency on it. b's COMMIT drops after
// leader a issued b's record, so abandon_if_issued leaves b to the leader.
// The leader makes b Committed in finish_abandoned_group_waiter and removes
// it without notify_committed_dependents. The engine panics in remove_tx
// (debug assert), or the reader waits for ever.
// Invariants: DependentsNotified
module abandonStrandsDependent {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a", "b"),
    MaxTicket = 3,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: as abandonStrandsDependent, with the fix. Two group
// transactions and a reader, so the abandon, retry and dependency paths run
// together. RecoveryKeepsReadAborts is left out: it fails in the code
// today through the dropResurrects paths (FINDINGS row 20).
// Invariants: TypeOK AckDurable AckLogged CommittedLogged OneFramePerTx DependentsNotified
module abandonNotifies {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a", "b"),
    MaxTicket = 3,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = true,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverAbandonDependent to fail: the fix is not vacuous. A reader
// depends on a waiter that the leader finishes as abandoned.
// Invariants: NeverAbandonDependent
module reachAbandonDependent {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a", "b"),
    MaxTicket = 3,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = true,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect ReturnedRowsNotRolledBack to fail: a group commit becomes Preparing
// and its COMMIT drops before its record is in the log, so it rolls back. A
// reader that began in between gave that transaction's row to the client.
// The reader aborts later, but the client already has the row.
// Invariants: ReturnedRowsNotRolledBack
module returnsRolledBackRows {
  import MvccGroupCommit(
    Txs = Set("a"),
    FullTxs = Set("a"),
    MaxTicket = 2,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: as returnsRolledBackRows, with two group transactions and
// the fix. The reader holds its rows until each dependency is notified, and
// aborts with no rows if one rolls back.
// Invariants: TypeOK AckDurable AckLogged CommittedLogged OneFramePerTx DependentsNotified ReturnedRowsNotRolledBack
module holdRows {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a", "b"),
    MaxTicket = 3,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = true,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = true
  ).* from "./MvccGroupCommit"
}

// Expect no error: the non-group path with one reader and the fix. Drops
// also stand for an fsync error.
// Invariants: ReturnedRowsNotRolledBack
module holdRowsDirect {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a"),
    MaxTicket = 2,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set("a", "b"),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = false,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = true
  ).* from "./MvccGroupCommit"
}

// The proposed design for partial execution (FixDriveForward): a dropped
// COMMIT rolls back only while no leader has claimed its record. After the
// claim it becomes an orphan that runs the normal steps to the end, driven
// by whoever runs next, and never returns success. The modules below check
// it against the invariants that the code today breaks.

// Expect no error: as main, with the design. The invariants that fail in the
// code today (CommittedDurable, RecoveryNoRolledBack) hold, and an orphan
// that has not finished can always be driven.
// Invariants: TypeOK AckDurable AckLogged CommittedDurable CommittedLogged RecoveryNoRolledBack OneFramePerTx NoStuckOrphan NoWaiterStuck
module driveForward {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = true,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: as driveForward, with the retry guards off. With the
// design no drop requests a retry or leaves a written prefix unsynced, so
// the retry set, the dense prefix cap and SyncGroupPrefix are not needed.
// Invariants: TypeOK AckDurable AckLogged CommittedDurable CommittedLogged RecoveryNoRolledBack OneFramePerTx NoStuckOrphan NeverRetry NeverSyncPrefix NeverAbandon
module driveForwardNoRetry {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = false,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = false,
    GuardRetryHole = false,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = true,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: the design with two group commits and a reader. Readers
// agree with recovery and every dependency is notified, without the
// FixAbandonNotifies patch.
// Invariants: TypeOK AckDurable AckLogged CommittedDurable CommittedLogged RecoveryNoRolledBack OneFramePerTx NoStuckOrphan DependentsNotified ReadersAgreeWithRecovery
module driveForwardReaders {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a", "b"),
    MaxTicket = 3,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = true,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect ReturnedRowsNotRolledBack to fail: with the claim as the point of
// no return, a COMMIT that drops while it waits in the queue still rolls
// back, and a reader can have given its rows to the client.
// Invariants: ReturnedRowsNotRolledBack
module driveForwardReturnsRolledBack {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a", "b"),
    MaxTicket = 3,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = true,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: the point of no return is the start of the commit, so a
// dropped COMMIT never rolls back, and a reader never gives rows of a rolled
// back transaction (no other abort is modeled).
// Invariants: TypeOK AckDurable AckLogged CommittedDurable CommittedLogged RecoveryNoRolledBack OneFramePerTx NoStuckOrphan DependentsNotified ReadersAgreeWithRecovery ReturnedRowsNotRolledBack
module driveFromPrepare {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a", "b"),
    MaxTicket = 3,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = true,
    DriveFromPrepare = true,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect no error: the design on the non-group path with a reader. a is
// FULL, b is NORMAL.
// Invariants: TypeOK AckDurable AckLogged CommittedDurable CommittedLogged RecoveryNoRolledBack OneFramePerTx NoStuckOrphan DependentsNotified ReadersAgreeWithRecovery
module driveForwardDirect {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a"),
    MaxTicket = 2,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set("a", "b"),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = true,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverOrphanDone to fail: a dropped COMMIT is driven to its end.
// Invariants: NeverOrphanDone
module reachOrphanDone {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a", "b"),
    MaxTicket = 3,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = true,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NeverDropRollback to fail: a COMMIT that drops before the claim
// rolls back.
// Invariants: NeverDropRollback
module reachDropRollback {
  import MvccGroupCommit(
    Txs = Set("a", "b"),
    FullTxs = Set("a", "b"),
    MaxTicket = 3,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set("r"),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = true,
    DriveFromPrepare = false,
    DriveOnlyByOwner = false,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}

// Expect NoWaiterStuck to fail: as driveForward, but only the connection of
// a dropped COMMIT drives its orphan, and it never sends another request. A
// leader that dropped holds the commit lock, and the other commits wait for
// ever.
// Invariants: NoWaiterStuck
module driveOnlyByOwner {
  import MvccGroupCommit(
    Txs = Set("a", "b", "c"),
    FullTxs = Set("a", "c"),
    MaxTicket = 4,
    CanDrop = true,
    ReplaySegments = false,
    DirectTxs = Set(),
    Readers = Set(),
    FixSyncOnDrop = false,
    GuardDensePrefix = true,
    GuardFullSyncWritten = true,
    GuardRetryBlocksLead = true,
    GuardRetryHole = true,
    GuardDepWait = true,
    FixAbandonNotifies = false,
    FixDriveForward = true,
    DriveFromPrepare = false,
    DriveOnlyByOwner = true,
    FixHoldRows = false
  ).* from "./MvccGroupCommit"
}
