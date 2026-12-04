module recoveryFullTests {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 1,
    MaxCheckpoints = 1,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = false,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = false,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"

  action checkpointRow =
    Init
      .then(CommitWrite("a", false))
      .then(CommitAppendDone)
      .then(CommitFsync)
      .then(CommitPublish)
      .then(CkBegin("blocking"))
      .then(CkCommit)
      .then(CkPublish)
      .then(CkBackfill)
      .then(CkSyncDb)
      .then(CkTruncLog)
      .then(CkTruncWal)
      .then(CkSyncWal)
      .then(CkGc)
      .expect(lg.file.length() == 0 and lg.disk.length() == 1 and fs.metaDisk == 1)

  run discardedTruncateTest =
    checkpointRow
      .then(Crash("disk", false, false))
      .expect(lg.hdisk == "Valid" and lg.disk.length() == 1 and fs.wal.length() == 0)
      .then(OpenStart(false))
      .expect(reads.get("a") == 1 and replayTop == 0 and store.get("a") == Set())

  run persistedTruncateTest =
    checkpointRow
      .then(Crash("mem", false, false))
      .expect(lg.hdisk == "None" and lg.disk.length() == 0)
      .then(OpenStart(false))
      .expect(reads.get("a") == 1 and replayTop == 0)
}

module recoveryNormalTests {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 3,
    MaxCrashes = 2,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false, true),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = true,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"

  action commit(del: bool): bool =
    CommitWrite("a", del)
      .then(CommitAppendDone)
      .then(CommitFsync)
      .then(CommitPublish)

  action commitRow = commit(false)

  action commitCheckpoint =
    CkBegin("passive").then(CkCommit).then(CkPublish)

  action finishCheckpoint =
    CkTruncLog.then(CkTruncWal).then(CkGc)

  action reconcileWal =
    OpenBackfill.then(OpenSyncDb).then(OpenHeader).then(OpenFsyncLog).then(OpenTruncWal)

  action finishOpen = reconcileWal.then(OpenSyncWal).then(OpenFinish)

  run skippedBackfillTest =
    Init
      .then(commitRow)
      .then(commitCheckpoint)
      .expect(floor == 0 and fs.walDisk == 0)
      .then(CkBackfill)
      .expect(floor == 1 and fs.walDisk == 1 and fs.metaDisk == 0)
      .then(CkSyncDb)
      .then(finishCheckpoint)
      .then(commitRow)
      .then(commitCheckpoint)
      .then(CkBackfillNone)
      .then(finishCheckpoint)
      .expect(floor == 1 and reads.get("a") == 2)
      .then(Crash("disk", false, false))
      .expect(floor == 1 and NormalPrefix and fs.wal.length() == 1
        and openOutcome(true, true).why == "readonly"
        and openOutcome(true, false).ok)
      .then(OpenStart(true))
      .then(finishOpen)
      .expect(reads.get("a") == 1 and fs.wal.length() == 0)

  run retainedLogTest =
    Init
      .then(commitRow)
      .then(commitCheckpoint)
      .then(commitRow)
      .then(CkBackfill)
      .expect(floor == 1 and reads.get("a") == 2)
      .then(CkSyncDb)
      .then(finishCheckpoint)
      .expect(lg.file.length() == 2 and lg.disk.length() == 0 and floor == 1)
      .then(Crash("disk", false, false))
      .expect(NormalPrefix and rebuildReads(openOutcome(true, false), Keys).get("a") == 1)

  action openBeforeWalSync =
    Init
      .then(commitRow)
      .then(commitCheckpoint)
      .then(commitRow)
      .then(Crash("mem", false, true))
      .expect(fs.metaDisk == 0 and fs.wal.length() == 1 and lg.disk.length() == 2)
      .then(OpenStart(false))
      .then(reconcileWal)
      .expect(fs.metaDisk == 1 and fs.dbDisk.get("a") == 1 and lg.disk.length() == 2
        and op.expected == { ts: 2, rows: Map("a" -> 2) })

  action reopenRetainedLog =
    (if (fs.wal.length() > 0) OpenStart(false).then(finishOpen) else OpenStart(false))
      .expect(mode == "run" and fs.wal.length() == 0 and durable == 1
        and replayTop == 2 and floor == 2 and reads.get("a") == 2
        and store.get("a") == Set(
          { b: 0, e: 2, v: 0, mat: 0, res: true },
          { b: 2, e: Inf, v: 2, mat: 0, res: false }))

  action partialBackfill =
    Init
      .then(commitRow)
      .then(commitCheckpoint)
      .then(CkFail)
      .then(commit(true))
      .then(commitCheckpoint)
      .expect(fs.wal.length() == 2 and fs.walDisk == 0 and durable == 2 and floor == 0)
      .then(CkBackfillPartial(1))
      .expect(fs.dbMem.get("a") == 1 and fs.metaMem == 1
        and fs.metaDisk == 0 and fs.nBackfill == 0 and fs.walDisk == 2 and floor == 2)

  action finishPartialBackfill =
    partialBackfill
      .then(CkSyncDb)
      .then(finishCheckpoint)
      .expect(fs.dbDisk.get("a") == 1 and fs.metaDisk == 1 and fs.nBackfill == 1
        and store.get("a") == Set({ b: 1, e: 2, v: 1, mat: walEnd, res: false })
        and DbFileReadsCorrect and reads.get("a") == 0)

  action reopenPartialBackfill =
    OpenStart(true)
      .then(finishOpen)
      .expect(clock == 2 and durable == 2 and floor == 2 and replayTop == 0
        and fs.metaDisk == 2 and fs.wal.length() == 0 and fs.nBackfill == 0
        and reads.get("a") == 0 and store.get("a") == Set())

  run partialBackfillBeforeDbSyncTest =
    partialBackfill
      .then(Crash("mem", false, false))
      .expect(fs.metaDisk == 0 and lg.disk.length() == 2 and NormalPrefix)
      .then(reopenPartialBackfill)

  run partialBackfillDropsUnsyncedLogTest =
    finishPartialBackfill
      .then(Crash("disk", false, false))
      .expect(fs.metaDisk == 1 and fs.wal.length() == 2 and lg.disk.length() == 0 and NormalPrefix)
      .then(reopenPartialBackfill)

  run fullBackfillReclaimsPartialBackfillDeleteTest =
    finishPartialBackfill
      .then(CkBegin("passive"))
      .then(CkCommit)
      .then(CkBackfill)
      .then(CkSyncDb)
      .then(finishCheckpoint)
      .expect(fs.nBackfill == 2 and fs.metaDisk == 2 and fs.dbDisk.get("a") == 0
        and store.get("a") == Set() and DbFileReadsCorrect)

  run powerLossDropsWalTruncateTest =
    openBeforeWalSync
      .then(Crash("disk", false, false))
      .expect(fs.wal.length() == 1 and op.expected.ts == 2 and NormalRecoveryStable)
      .then(reopenRetainedLog)

  run powerLossKeepsWalTruncateTest =
    openBeforeWalSync
      .then(Crash("disk", false, true))
      .expect(fs.wal.length() == 0 and op.expected.ts == 2 and NormalRecoveryStable)
      .then(reopenRetainedLog)

  run powerLossAfterWalSyncTest =
    openBeforeWalSync
      .then(OpenSyncWal)
      .then(Crash("disk", false, false))
      .expect(fs.wal.length() == 0 and op.expected.ts == 2 and NormalRecoveryStable)
      .then(reopenRetainedLog)

  // FINDINGS row 32. Commit 1 is durable in the log after a reopen. A
  // zero-frame pass leaves its WAL frame unsynced and truncates the log. A
  // power loss that keeps the truncate and drops the WAL frame loses it.
  run powerLossKeepsLogTruncateLosesDurableCommitTest =
    Init
      .then(commitRow)
      .then(Crash("mem", false, false))
      .then(OpenStart(true))
      .expect(floor == 1 and reads.get("a") == 1 and lg.disk.length() == 1)
      .then(commitCheckpoint)
      .then(CkBackfillNone)
      .then(CkTruncLog)
      .expect(fs.wal.length() == 1 and fs.walDisk == 0 and lg.file == List()
        and lg.disk.length() == 1)
      .then(Crash("mem", false, false))
      .expect(fs.wal.length() == 0 and lg.disk == List()
        and rebuildReads(openOutcome(true, false), Keys).get("a") == 0
        and floor == 1 and not(NormalPrefix))

  run powerLossAfterReopenTest =
    Init
      .then(commitRow)
      .then(Crash("mem", false, false))
      .expect(floor == 0 and fs.wal.length() == 0)
      .then(OpenStart(true))
      .expect(floor == 1 and reads.get("a") == 1)
      .then(commitRow)
      .expect(floor == 1 and reads.get("a") == 2)
      .then(Crash("disk", false, false))
      .expect(NormalPrefix)
      .then(OpenStart(true))
      .expect(floor == 1 and reads.get("a") == 1)
}

module recoveryFullReaderTests {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 3,
    MaxCheckpoints = 3,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(false, true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive", "blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "full",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"

  action commit(del: bool): bool =
    CommitWrite("a", del).then(CommitAppendDone).then(CommitFsync).then(CommitPublish)

  action writeCheckpoint = CkBegin("passive").then(CkCommit).then(CkPublish)

  action finishCheckpoint = CkTruncLog.then(CkTruncWal).then(CkGc)

  action emptyCheckpoint = CkBegin("passive").then(CkCommit).then(CkBackfill)

  run walPinRetainsLogForReopenTest =
    Init
      .then(commit(false))
      .then(writeCheckpoint)
      .then(CkFail)
      .then(ReaderPin)
      .then(ReaderBegin)
      .expect(not(reader.dbFile) and reader.mark == 2
        and reader.snapshot == { ts: 1, rows: Map("a" -> 1) })
      .then(commit(true))
      .then(writeCheckpoint)
      .expect(clock == 2 and reads.get("a") == 0 and readerReads.get("a") == 1)
      .then(CkBackfill)
      .expect(fs.metaMem == 1 and fs.dbMem.get("a") == 1 and fs.metaDisk == 0
        and fs.nBackfill == 0 and ck.copiedThrough == 1 and fs.walDisk == 2)
      .then(CkSyncDb)
      .then(commit(false))
      .then(finishCheckpoint)
      .expect(fs.metaDisk == 1 and fs.dbDisk.get("a") == 1 and fs.nBackfill == 1
        and lg.file.foldl(List(), (times, r) => times.append(r.ts)) == List(1, 2, 3)
        and readerReads.get("a") == 1 and readerLwm == 1 and readerGcFloor == 2
        and reads.get("a") == 3 and store.get("a") == Set(
          { b: 1, e: 2, v: 1, mat: 3, res: false },
          { b: 3, e: Inf, v: 3, mat: 0, res: false }))
      .then(Crash("disk", false, false))
      .expect(reader == readerIdle and not(seen.contains("CleanClose"))
        and fs.metaDisk == 1 and fs.wal.length() == 2 and lg.disk == lg.file
        and lg.disk.length() == 3 and store.get("a") == Set())
      .then(OpenStart(true))
      .expect(reader == readerIdle and mode == "open")
      .then(OpenBackfill.then(OpenSyncDb).then(OpenHeader).then(OpenFsyncLog)
        .then(OpenTruncWal).then(OpenSyncWal).then(OpenFinish))
      .expect(reader == readerIdle and clock == 3 and durable == 2 and replayTop == 3
        and fs.dbDisk.get("a") == 0 and fs.wal.length() == 0 and reads.get("a") == 3
        and store.get("a") == Set({ b: 3, e: Inf, v: 3, mat: 0, res: false }))
      .then(ReaderPin)
      .then(ReaderBegin)
      .expect(reader.dbFile and reader.mark == 1 and readerBtree.get("a") == 0
        and reader.snapshot == { ts: 3, rows: Map("a" -> 3) } and readerReads.get("a") == 3)

  run dbFilePinPrecedesNewSnapshotTest =
    Init
      .then(commit(false))
      .then(writeCheckpoint)
      .then(CkBackfill.then(CkSyncDb).then(finishCheckpoint))
      .expect(fs.nBackfill == 1 and store.get("a") == Set())
      .then(ReaderPin)
      .expect(reader.phase == "pinned" and reader.dbFile and reader.mark == 2
        and reader.snapshot.ts == -1 and readerLwm == Inf and readerBtree.get("a") == 1)
      .then(commit(false))
      .then(writeCheckpoint)
      .then(CkBackfill)
      .expect(ck.pc == "trunclog" and walEnd == 3 and fs.nBackfill == 1
        and fs.metaMem == 1 and fs.metaDisk == 1 and fs.dbDisk.get("a") == 1)
      .then(finishCheckpoint)
      .expect(readerGcFloor == 2 and store.get("a") == Set(
        { b: 0, e: 2, v: 0, mat: 3, res: true },
        { b: 2, e: Inf, v: 2, mat: 3, res: false }))
      .then(ReaderBegin)
      .expect(reader.snapshot == { ts: 2, rows: Map("a" -> 2) } and reader.mark == 2
        and readerBtree.get("a") == 1 and readerReads.get("a") == 2)
      .then(ReaderEnd)
      .then(emptyCheckpoint.then(CkSyncDb).then(finishCheckpoint))
      .expect(reader == readerIdle and fs.nBackfill == 2 and fs.dbDisk.get("a") == 2
        and store.get("a") == Set())

  run registeredSnapshotKeepsLastCurrentVersionTest =
    Init
      .then(commit(false))
      .then(writeCheckpoint)
      .then(ReaderPin)
      .then(ReaderBegin)
      .then(CkBackfill.then(CkSyncDb).then(finishCheckpoint))
      .expect(not(reader.dbFile) and reader.mark == 2 and readerLwm == 1
        and readerGcFloor == 2 and fs.nBackfill == 1 and readerReads.get("a") == 1
        and store.get("a") == Set({ b: 1, e: Inf, v: 1, mat: 2, res: false }))
      .then(ReaderEnd)
      .then(ReaderPin)
      .then(emptyCheckpoint.then(finishCheckpoint))
      .expect(reader.phase == "pinned" and reader.dbFile and readerLwm == Inf
        and readerGcFloor == 2 and store.get("a") == Set())
      .then(ReaderBegin)
      .expect(reader.snapshot.ts == 1 and readerReads.get("a") == 1)

  run supersededVersionNeedsSnapshotAndBackfillTest =
    val chain = Set({ b: 1, e: 2, v: 1, mat: 3, res: false })
    Init.expect(gcChain(chain, 2, true, 3, 1) == chain
      and gcChain(chain, 2, true, 2, 2) == chain
      and gcChain(chain, 2, true, 3, 2) == Set())

  action pinInBlockingMode =
    Init
      .then(Crash("disk", false, false))
      .then(OpenStart(false))
      .then(ReaderPin)

  run blockingCheckpointWaitsForPinTest =
    pinInBlockingMode.then(CkBegin("blocking").fail())

  run blockingCheckpointWaitsForSnapshotTest =
    pinInBlockingMode.then(ReaderBegin).then(CkBegin("blocking").fail())

  action beginBlockingCheckpointAfterReader =
    pinInBlockingMode
      .then(ReaderBegin)
      .then(ReaderEnd)
      .then(CkBegin("blocking"))

  run readerWaitsForBlockingCheckpointTest =
    beginBlockingCheckpointAfterReader.then(ReaderPin.fail())

  run readerPinsAfterBlockingCheckpointTest =
    beginBlockingCheckpointAfterReader
      .then(CkCommit)
      .then(CkBackfill.then(CkTruncLog).then(CkTruncWal).then(CkSyncWal).then(CkGc))
      .then(ReaderPin)
      .expect(not(flag) and cnt.ck == 1 and ck.pc == "idle" and reader.phase == "pinned")
}

module recoveryNormalReaderTests {
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"

  action commit(del: bool): bool =
    CommitWrite("a", del).then(CommitAppendDone).then(CommitFsync).then(CommitPublish)

  action writeCheckpoint = CkBegin("passive").then(CkCommit).then(CkPublish)

  run walPinPartialCopyClearsLiveLogTest =
    Init
      .then(commit(false))
      .then(writeCheckpoint)
      .then(CkFail)
      .then(ReaderPin)
      .then(ReaderBegin)
      .expect(not(reader.dbFile) and reader.mark == 2
        and reader.snapshot == { ts: 1, rows: Map("a" -> 1) })
      .then(commit(true))
      .then(writeCheckpoint)
      .expect(fs.walDisk == 0 and clock == 2 and durable == 2 and floor == 0)
      .then(CkBackfill)
      .expect(fs.metaMem == 1 and fs.dbMem.get("a") == 1 and fs.metaDisk == 0
        and fs.nBackfill == 0 and ck.copiedThrough == 1 and fs.walDisk == 2 and floor == 2)
      .then(CkSyncDb.then(CkTruncLog).then(CkTruncWal).then(CkGc))
      .expect(fs.metaDisk == 1 and fs.dbDisk.get("a") == 1 and fs.nBackfill == 1
        and lg.hfile == "None" and lg.file == List() and lg.maxApp == 0
        and lg.disk == List() and reads.get("a") == 0 and readerReads.get("a") == 1
        and store.get("a") == Set({ b: 1, e: 2, v: 1, mat: 3, res: false }))
      .then(Crash("disk", false, false))
      .expect(reader == readerIdle and not(seen.contains("CleanClose"))
        and NormalPrefix and fs.wal.length() == 2 and fs.metaDisk == 1)
      .then(OpenStart(true))
      .expect(reader == readerIdle and op.expected == { ts: 2, rows: Map("a" -> 0) })
      .then(OpenBackfill.then(OpenSyncDb).then(OpenHeader).then(OpenFsyncLog)
        .then(OpenTruncWal).then(OpenSyncWal).then(OpenFinish))
      .expect(reader == readerIdle and clock == 2 and durable == 2 and floor == 2 and replayTop == 0
        and fs.metaDisk == 2 and fs.dbDisk.get("a") == 0 and fs.wal.length() == 0
        and reads.get("a") == 0 and store.get("a") == Set())
      .then(ReaderPin)
      .then(ReaderBegin)
      .expect(reader.dbFile and reader.mark == 1 and readerReads.get("a") == 0
        and reader.snapshot == { ts: 2, rows: Map("a" -> 0) })
}

module recoveryFailedTruncate {
  const Mode: str
  import MvccRecovery(
    Keys = Set("a"),
    MaxTs = 2,
    MaxCheckpoints = 3,
    MaxCrashes = 1,
    MaxFails = 2,
    InitFlag = false,
    OpenFlags = Set(false),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("blocking"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = Mode,
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"

  action commit = CommitWrite("a", false).then(CommitAppendDone).then(CommitFsync).then(CommitPublish)

  action writeCheckpoint = CkBegin("blocking").then(CkCommit).then(CkPublish)

  action finishOpen(expected: int): bool = OpenStart(false).then(OpenBackfill).then(OpenSyncDb).then(OpenHeader)
    .then(OpenFsyncLog).then(OpenTruncWal).then(OpenSyncWal).then(OpenFinish)
    .expect(reader == readerIdle and clock == expected and durable == expected and replayTop == 0
      and fs.metaDisk == expected and fs.dbDisk.get("a") == expected and fs.wal.length() == 0
      and reads.get("a") == expected)

  action beforeForegroundWalSync =
    Init
      .then(commit)
      .then(writeCheckpoint)
      .then(CkBackfill).then(CkSyncDb).then(CkTruncLog).then(CkTruncWal)
      .expect(ck.pc == "syncwal" and fs.walDisk == 1 and fs.metaDisk == 1
        and fs.dbDisk.get("a") == 1 and lg.file.length() == 0 and ForegroundWalTruncateSafe)

  action foregroundWalKept =
    beforeForegroundWalSync
      .then(Crash("mem", false, false))
      .expect(fs.wal.length() == 1 and lg.hdisk == "None" and fs.metaDisk == 1
        and not(NeverWalFramesNoLog))
      .then(finishOpen(1))
      .expect(not(NeverReopenAfterCkSyncWalKept))

  action foregroundWalGone =
    beforeForegroundWalSync
      .then(Crash("disk", false, true))
      .expect(fs.wal.length() == 0 and fs.metaDisk == 1
        and lg.disk.length() == (if (normal) 0 else 1))
      .then(OpenStart(false))
      .expect(mode == "run" and clock == 1 and reads.get("a") == 1
        and replayTop == 0 and store.get("a") == Set() and not(NeverReopenAfterCkSyncWalGone))

  action foregroundBothTruncatesKept =
    beforeForegroundWalSync
      .then(Crash("mem", false, true))
      .expect(fs.wal.length() == 0 and lg.hdisk == "None" and NeverWalFramesNoLog)
      .then(OpenStart(false))
      .expect(mode == "run" and clock == 1 and reads.get("a") == 1)

  action slotZeroBusy =
    Init
      .then(PagerPin)
      .expect(reader.dbFile)
      .then(commit)
      .then(writeCheckpoint)
      .then(CkBackfill)
      .expect(ck.pc == "backfillbusy" and ck.copiedThrough == 0
        and fs.metaMem == 0 and fs.metaDisk == 0 and fs.nBackfill == 0
        and fs.walDisk == (if (normal) 0 else 1))
      .then(CkFail)
      .then(ReaderEnd)

  action partialCopy =
    slotZeroBusy
      .then(PagerPin)
      .expect(not(reader.dbFile) and reader.mark == 2)
      .then(commit)
      .then(writeCheckpoint)
      .then(CkBackfill)
      .expect(ck.pc == "backfillbusy" and ck.copiedThrough == 1
        and fs.dbMem.get("a") == 1 and fs.metaMem == 1
        and fs.dbDisk.get("a") == 0 and fs.metaDisk == 0 and fs.nBackfill == 0
        and fs.wal.length() == 2 and fs.walDisk == 2 and durable == 2
        and floor == (if (normal) 2 else 0))

  action partialBusy =
    partialCopy
      .then(CkFail)
      .expect(ck == ckIdle and cnt.fail == 2 and lg.file.length() == 2
        and lg.disk.length() == (if (normal) 0 else 2)
        and fs.metaMem == 1 and fs.metaDisk == 0 and fs.nBackfill == 0
        and store.get("a") == Set(
          { b: 1, e: 2, v: 1, mat: 0, res: false },
          { b: 2, e: Inf, v: 2, mat: 0, res: false })
        and reads.get("a") == 2)

  action reopenWithCopyLost =
    partialBusy
      .then(Crash("disk", false, false))
      .expect(fs.metaDisk == 0 and fs.wal.length() == 2)
      .then(finishOpen(2))

  action reopenWithCopyKept =
    partialBusy
      .then(Crash("disk", true, false))
      .expect(fs.metaDisk == 1 and fs.dbDisk.get("a") == 1 and fs.wal.length() == 2)
      .then(finishOpen(2))

  action retry =
    partialBusy
      .then(ReaderEnd)
      .then(CkBegin("blocking"))
      .expect(not(ck.nonempty))
      .then(CkCommit.then(CkBackfill).then(CkSyncDb).then(CkTruncLog)
        .then(CkTruncWal).then(CkSyncWal).then(CkGc))
      .expect(ck == ckIdle and fs.metaDisk == 2 and fs.dbDisk.get("a") == 2
        and fs.wal.length() == 0 and fs.nBackfill == 0 and lg.file.length() == 0
        and reads.get("a") == 2)

  action tailPin =
    slotZeroBusy
      .then(PagerPin)
      .then(CkBegin("blocking").then(CkCommit))
      .expect(not(ck.nonempty))
      .then(CkBackfill)
      .expect(ck.pc == "backfillbusy" and ck.copiedThrough == fs.wal.length()
        and fs.wal.length() == 1 and fs.walDisk == 1
        and fs.dbMem.get("a") == 1 and fs.metaMem == 1
        and fs.dbDisk.get("a") == 0 and fs.metaDisk == 0)
      .then(CkFail)
      .expect(ck == ckIdle and fs.metaDisk == 0 and fs.nBackfill == 0 and lg.file.length() == 1)
      .then(Crash("disk", false, false))
      .expect(fs.metaDisk == 0 and fs.wal.length() == 1
        and lg.disk.length() == (if (normal) 0 else 1))
      .then(finishOpen(1))
}

module recoveryFullFailedTruncateTests {
  import recoveryFailedTruncate(Mode = "full").* from "./RecoveryTests"

  run reopenWithCopyLostTest = reopenWithCopyLost
  run reopenWithCopyKeptTest = reopenWithCopyKept
  run retryTest = retry
  run tailPinTest = tailPin
  run foregroundWalKeptTest = foregroundWalKept
  run foregroundWalGoneTest = foregroundWalGone
  run foregroundBothTruncatesKeptTest = foregroundBothTruncatesKept
}

module recoveryNormalFailedTruncateTests {
  import recoveryFailedTruncate(Mode = "normal").* from "./RecoveryTests"

  run reopenWithCopyLostTest = reopenWithCopyLost
  run reopenWithCopyKeptTest = reopenWithCopyKept
  run retryTest = retry
  run tailPinTest = tailPin
  run foregroundWalKeptTest = foregroundWalKept
  run foregroundWalGoneTest = foregroundWalGone
  run foregroundBothTruncatesKeptTest = foregroundBothTruncatesKept
}

// GC Rule 3 with two keys whose current versions sit on either side of the
// backfill floor. A slot-0 pin keeps the frame of key a out of the DB file in
// the first pass. A WAL pin then caps the second copy at that frame, so the
// frame of key b stays above the floor. Both pins are pager-only and leave
// no snapshot, so Rule 3 is limited only by the floor.
module recoveryTwoKeyRule3 {
  const Mode: str
  import MvccRecovery(
    Keys = Set("a", "b"),
    MaxTs = 2,
    MaxCheckpoints = 3,
    MaxCrashes = 1,
    MaxFails = 0,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = Mode,
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"

  action commit(k: str): bool =
    CommitWrite(k, false).then(CommitAppendDone).then(CommitFsync).then(CommitPublish)

  action writeCheckpoint = CkBegin("passive").then(CkCommit).then(CkPublish)

  action finishCheckpoint = CkTruncLog.then(CkTruncWal).then(CkGc)

  pure val chainA = Set({ b: 1, e: Inf, v: 1, mat: 2, res: false })
  pure val chainB = Set({ b: 2, e: Inf, v: 2, mat: 3, res: false })

  // Pass 1 commits frame 1 (key a) and copies nothing. GC stamps a at
  // position 2, above the floor 1, so Rule 3 keeps it.
  action aAboveFloor =
    Init
      .then(commit("a"))
      .then(ReaderPin)
      .expect(reader.dbFile and reader.mark == 1)
      .then(writeCheckpoint)
      .then(CkBackfill)
      .expect(ck.pc == "trunclog" and fs.nBackfill == 0 and fs.dbMem.get("a") == 0)
      .then(finishCheckpoint)
      .expect(backfillFloor == 1 and readerLwm == Inf and readerGcFloor == 1
        and store.get("a") == chainA and store.get("b") == Set())
      .then(ReaderEnd)

  // Pass 2 commits frame 2 (key b). The WAL pin at mark 2 caps the copy at
  // frame 1. GC stamps b at position 3. With the floor at 2, Rule 3 drops
  // the current version of a and keeps the current version of b.
  action splitFloor =
    aAboveFloor
      .then(commit("b"))
      .then(ReaderPin)
      .expect(not(reader.dbFile) and reader.mark == 2)
      .then(writeCheckpoint)
      .expect(ck.wset == Map("a" -> NotWritten, "b" -> 2) and fs.wal.length() == 2)
      .then(CkBackfill)
      .expect(ck.copiedThrough == 1 and fs.dbMem == Map("a" -> 1, "b" -> 0))
      .then(CkSyncDb)
      .then(finishCheckpoint)
      .expect(fs.nBackfill == 1 and backfillFloor == 2 and walEnd == 3
        and readerLwm == Inf and readerGcFloor == 2
        and fs.dbDisk == Map("a" -> 1, "b" -> 0) and fs.metaDisk == 1
        and store.get("a") == Set() and store.get("b") == chainB
        and reads == Map("a" -> 1, "b" -> 2) and DbFileReadsCorrect)

  action reopen =
    OpenStart(true)
      .then(OpenBackfill.then(OpenSyncDb).then(OpenHeader).then(OpenFsyncLog)
        .then(OpenTruncWal).then(OpenSyncWal).then(OpenFinish))
      .expect(mode == "run" and clock == 2 and durable == 2 and fs.metaDisk == 2
        and fs.dbDisk == Map("a" -> 1, "b" -> 2) and fs.wal.length() == 0
        and reads == Map("a" -> 1, "b" -> 2))

  // A GC floor at the WAL end would drop b too. The DB file has no b, so a
  // read through the DB file would lose the row.
  action walEndFloorLosesB =
    splitFloor
      .expect(gcChain(store.get("b"), durable, true, walEnd, Inf) == Set()
        and readAt(Set(), fs.dbDisk.get("b"), clock) == 0 and truth.get("b") == 2)

  // Pass 3 has no new rows. It copies frame 2 and then drops b.
  action fullBackfillDropsB =
    splitFloor
      .then(ReaderEnd)
      .then(CkBegin("passive"))
      .expect(not(ck.nonempty))
      .then(CkCommit.then(CkBackfill).then(CkSyncDb).then(finishCheckpoint))
      .expect(fs.nBackfill == 2 and backfillFloor == 3 and fs.metaDisk == 2
        and fs.dbDisk == Map("a" -> 1, "b" -> 2)
        and store == Map("a" -> Set(), "b" -> Set()) and DbFileReadsCorrect)

  // Power loss after pass 2. The synced WAL holds both frames, and recovery
  // backfills b from frame 2.
  action powerLossAfterSplit =
    splitFloor
      .then(Crash("disk", false, false))
      .expect(reader == readerIdle and fs.wal.length() == 2 and fs.metaDisk == 1
        and fs.dbDisk == Map("a" -> 1, "b" -> 0))
      .then(reopen)
}

module recoveryFullTwoKeyRule3Tests {
  import recoveryTwoKeyRule3(Mode = "full").* from "./RecoveryTests"

  run walEndFloorLosesBTest = walEndFloorLosesB
  run fullBackfillDropsBTest = fullBackfillDropsB
  run powerLossAfterSplitTest = powerLossAfterSplit
}

module recoveryNormalTwoKeyRule3Tests {
  import recoveryTwoKeyRule3(Mode = "normal").* from "./RecoveryTests"

  run walEndFloorLosesBTest = walEndFloorLosesB
  run fullBackfillDropsBTest = fullBackfillDropsB
  run powerLossAfterSplitTest = powerLossAfterSplit
}

// FINDINGS row 31: the two-key counterexample of normalWithReaderTwoKeys.
// A slot-0 reader makes the passive backfill copy no frame under NORMAL, so
// the WAL frame of commit 1 is never synced. The checkpoint truncates the
// log, and commit 2 restarts it. A power loss that keeps the log writes and
// drops the unsynced WAL frame recovers commit 2 without commit 1.
module recoveryNormalTwoKeyPrefixTests {
  import MvccRecovery(
    Keys = Set("a", "b"),
    MaxTs = 2,
    MaxCheckpoints = 2,
    MaxCrashes = 1,
    MaxFails = 1,
    InitFlag = true,
    OpenFlags = Set(true),
    OpenReadOnly = Set(false),
    CheckpointKinds = Set("passive"),
    CrashOnlyWhenIdle = false,
    TornHeaderGarbage = true,
    Fix9770 = true,
    FixBlockingStoreEmpty = false,
    RecoveryOneTs = false,
    FixStampBelowBoundary = false,
    AsyncLogTruncate = false,
    LogTruncateErrors = false,
    SyncMode = "normal",
    PassiveBackfillSkips = false,
    FixCkCommitSyncsWal = false,
    FixCkSyncsWalBeforeLogTrunc = false,
    ReadOnlyReadsWal = false
  ).* from "./MvccRecovery"

  action commit(k: str): bool =
    CommitWrite(k, false).then(CommitAppendDone).then(CommitFsync).then(CommitPublish)

  action zeroFrameCheckpoint =
    Init
      .then(commit("b"))
      .then(ReaderPin)
      .expect(reader.dbFile and reader.mark == 1)
      .then(CkBegin("passive").then(CkCommit).then(CkPublish))
      .then(CkBackfill)
      .expect(ck.pc == "trunclog" and fs.wal.length() == 1 and fs.walDisk == 0
        and fs.nBackfill == 0 and floor == 0)
      .then(CkTruncLog)
      .expect(lg.file == List() and lg.hfile == "None")
      .then(commit("a"))
      .expect(truth == Map("a" -> 2, "b" -> 1) and lg.file.length() == 1
        and lg.disk == List() and fs.walDisk == 0)

  run logKeptWalDroppedIsNotAPrefixTest =
    zeroFrameCheckpoint
      .then(Crash("mem", false, false))
      .expect(fs.wal.length() == 0 and lg.disk.length() == 1
        and rebuildReads(openOutcome(true, false), Keys) == Map("a" -> 2, "b" -> 0)
        and hist.keys().forall(t => hist.get(t) != Map("a" -> 2, "b" -> 0))
        and not(NormalPrefix))

  run strictPowerLossIsAPrefixTest =
    zeroFrameCheckpoint
      .then(Crash("disk", false, false))
      .expect(rebuildReads(openOutcome(true, false), Keys) == Map("a" -> 0, "b" -> 0)
        and NormalPrefix)
}
