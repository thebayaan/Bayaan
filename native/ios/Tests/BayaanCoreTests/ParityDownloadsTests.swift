// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import SQLite3
import XCTest

@MainActor
final class ParityDownloadsTests: XCTestCase {
    private var root = FileManager.default.temporaryDirectory
    private var docs: URL { root.appendingPathComponent("Documents", isDirectory: true) }
    private var caches: URL { root.appendingPathComponent("Caches", isDirectory: true) }

    private func makeDirectories() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_downloads_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        let created = root
        addTeardownBlock { try? FileManager.default.removeItem(at: created) }
    }

    private func makeExecutor(
        background: Bool = false,
        maxConcurrentTransfers: Int = 3
    ) throws -> BayaanDownloadExecutor {
        BayaanDownloadExecutor(
            engine: try UniFfiBayaanEngine.inMemory(),
            documentsDirectory: docs,
            cachesDirectory: caches,
            useBackgroundSession: background,
            maxConcurrentTransfers: maxConcurrentTransfers,
            backgroundSessionIdentifier: "com.bayaan.tests.parity.\(UUID().uuidString)"
        )
    }

    private func makeSpec(
        _ taskId: String,
        kind: DownloadAssetKind = .qcfFont,
        url: String = "https://example.invalid/file",
        expectedBytes: UInt64? = nil
    ) -> DownloadSpecModel {
        let name = taskId.replacingOccurrences(of: ":", with: "_")
        let finalPath = docs.appendingPathComponent(name).path
        return DownloadSpecModel(
            taskId: taskId,
            kind: kind,
            url: url,
            partPath: finalPath + ".part",
            finalPath: finalPath,
            relativePath: name,
            expectedBytes: expectedBytes,
            expectedSha256: nil,
            allowCellular: true,
            metadataJson: "{}"
        )
    }

    private func waitForState(
        _ state: DownloadTaskState,
        of taskId: String,
        in executor: BayaanDownloadExecutor
    ) async throws {
        for _ in 0 ..< 250 where executor.tasks[taskId]?.state != state {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(executor.tasks[taskId]?.state, state)
    }

    // MARK: - Retry

    func testResumeStartsADownloadAgainThatFailedWithAServerError() async throws {
        try makeDirectories()
        let executor = try makeExecutor()
        defer { executor.invalidate() }
        let source = root.appendingPathComponent("source.bin")
        try Data("payload".utf8).write(to: source)
        let spec = makeSpec("retry-http", url: source.absoluteString)

        try executor.execute(spec: spec)
        executor.simulateSessionTransportErrorForTesting(
            taskId: spec.taskId,
            error: NSError(domain: NSURLErrorDomain, code: NSURLErrorBadServerResponse),
            httpStatus: 404
        )
        XCTAssertEqual(executor.tasks[spec.taskId]?.state, .failed)

        executor.resume(taskId: spec.taskId)
        XCTAssertEqual(executor.tasks[spec.taskId]?.state, .downloading)
        try await waitForState(.completed, of: spec.taskId, in: executor)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: spec.finalPath)), Data("payload".utf8))
    }

    func testResumeStartsADownloadAgainThatFailedVerification() async throws {
        try makeDirectories()
        let executor = try makeExecutor()
        defer { executor.invalidate() }
        let source = root.appendingPathComponent("source.bin")
        try Data("cut".utf8).write(to: source)
        let spec = makeSpec("retry-verify", url: source.absoluteString, expectedBytes: 7)

        try executor.execute(spec: spec)
        try await waitForState(.failed, of: spec.taskId, in: executor)

        try Data("payload".utf8).write(to: source)
        executor.resume(taskId: spec.taskId)
        try await waitForState(.completed, of: spec.taskId, in: executor)
        XCTAssertTrue(FileManager.default.fileExists(atPath: spec.finalPath))
    }

    func testFailedDownloadIsNotStartedAgainOffline() async throws {
        try makeDirectories()
        let executor = try makeExecutor()
        defer { executor.invalidate() }
        let source = root.appendingPathComponent("source.bin")
        try Data("cut".utf8).write(to: source)
        let spec = makeSpec("retry-offline", url: source.absoluteString, expectedBytes: 7)

        try executor.execute(spec: spec)
        try await waitForState(.failed, of: spec.taskId, in: executor)

        executor.isConnected = { false }
        executor.resume(taskId: spec.taskId)
        XCTAssertEqual(executor.tasks[spec.taskId]?.state, .failed)
        XCTAssertEqual(executor.activeTransferCount + executor.pendingTransferCount, 0)
    }

    func testConnectionLostAfterASuccessfulResponseIsRetried() throws {
        try makeDirectories()
        let executor = try makeExecutor()
        defer { executor.invalidate() }
        let spec = makeSpec("dropped")
        try executor.execute(spec: spec)
        executor.simulateSessionTransportErrorForTesting(
            taskId: spec.taskId,
            error: NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost),
            httpStatus: 200
        )
        XCTAssertEqual(executor.tasks[spec.taskId]?.state, .pending)
        XCTAssertNotNil(executor.tasks[spec.taskId]?.retryAfterMs)

        XCTAssertNil(BayaanDownloadExecutor.failureStatus(nil))
        XCTAssertNil(BayaanDownloadExecutor.failureStatus(206))
        XCTAssertEqual(BayaanDownloadExecutor.failureStatus(503), 503)
    }

    // MARK: - Resumed transfers

    func testExpectedSizeOfAResumedTransferIsTheWholeFile() throws {
        let url = try XCTUnwrap(URL(string: "https://example.invalid/001.mp3"))
        let resumed = HTTPURLResponse(
            url: url,
            statusCode: 206,
            httpVersion: nil,
            headerFields: ["Content-Length": "600", "Content-Range": "bytes 400-999/1000"]
        )
        XCTAssertEqual(BayaanDownloadExecutor.expectedFileBytes(of: resumed), 1000)
        let unknownTotal = HTTPURLResponse(
            url: url,
            statusCode: 206,
            httpVersion: nil,
            headerFields: ["Content-Length": "600"]
        )
        XCTAssertNil(BayaanDownloadExecutor.expectedFileBytes(of: unknownTotal))
        let whole = URLResponse(url: url, mimeType: nil, expectedContentLength: 1000, textEncodingName: nil)
        XCTAssertEqual(BayaanDownloadExecutor.expectedFileBytes(of: whole), 1000)
        XCTAssertNil(BayaanDownloadExecutor.expectedFileBytes(of: nil))

        XCTAssertNil(BayaanDownloadExecutor.totalBytes(fromContentRange: "bytes 400-999/*"))
        XCTAssertNil(BayaanDownloadExecutor.totalBytes(fromContentRange: "bytes 400-999"))
    }

    // MARK: - Orphan sweep

    func testOrphanSweepKeepsTempFilesOfLiveBackgroundTransfers() async throws {
        try makeDirectories()
        let sessionDir = caches.appendingPathComponent("com.apple.nsurlsessiond/Downloads/app", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionDir, withIntermediateDirectories: true)
        let temp = sessionDir.appendingPathComponent("CFNetworkDownload_live.tmp")
        let stalePart = docs.appendingPathComponent("old.mp3.part")
        try Data("live".utf8).write(to: temp)
        try Data("stale".utf8).write(to: stalePart)

        let live = try makeExecutor(background: true)
        defer { live.invalidate() }
        let spec = makeSpec("surah:r:001", kind: .surahAudio)
        try live.execute(spec: spec)
        XCTAssertEqual(live.activeSessionIsBackground(forTaskId: spec.taskId), true)
        try live.runOrphanSweep()
        XCTAssertFalse(FileManager.default.fileExists(atPath: stalePart.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: temp.path))
        try await live.runOrphanSweepAsync()
        // An unsigned test host may lose the background session meanwhile; the transfer is then no
        // longer in the background and its temp file may go.
        if live.activeSessionIsBackground(forTaskId: spec.taskId) == true {
            XCTAssertTrue(FileManager.default.fileExists(atPath: temp.path))
        }
        try Data("live".utf8).write(to: temp)

        let idle = try makeExecutor()
        defer { idle.invalidate() }
        try await idle.runOrphanSweepAsync()
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))

        let planned = [temp.path, stalePart.path]
        XCTAssertEqual(
            BayaanDownloadExecutor.sweepablePaths(planned, hasLiveBackgroundTransfers: true),
            [stalePart.path]
        )
        XCTAssertEqual(
            BayaanDownloadExecutor.sweepablePaths(planned, hasLiveBackgroundTransfers: false),
            planned
        )
    }

    // MARK: - Transfers of an earlier app process

    func testTaskDescriptionRestoresTheSpecUnderTheCurrentDocumentsPath() throws {
        try makeDirectories()
        let spec = makeSpec("surah:r:001", kind: .surahAudio)
        let description = try XCTUnwrap(
            BayaanDownloadExecutor.taskDescription(for: spec, documentsPath: docs.path)
        )
        XCTAssertEqual(
            BayaanDownloadExecutor.spec(fromTaskDescription: description, documentsPath: docs.path),
            spec
        )
        let moved = BayaanDownloadExecutor.spec(fromTaskDescription: description, documentsPath: "/new/Documents")
        XCTAssertEqual(moved?.finalPath, "/new/Documents/surah_r_001")
        XCTAssertEqual(moved?.partPath, "/new/Documents/surah_r_001.part")

        XCTAssertNil(BayaanDownloadExecutor.taskDescription(for: spec, documentsPath: "/elsewhere"))
        XCTAssertNil(BayaanDownloadExecutor.spec(fromTaskDescription: nil, documentsPath: docs.path))
        XCTAssertNil(BayaanDownloadExecutor.spec(fromTaskDescription: "other", documentsPath: docs.path))
    }

    func testFileFinishedWhileTheAppWasClosedIsStored() async throws {
        try makeDirectories()
        let executor = try makeExecutor(background: true)
        defer { executor.invalidate() }
        let plan = try executor.engine.downloadPlanSurahWithServer(
            serverUrl: "https://example.invalid/afs",
            reciterId: "rec1",
            rewayatId: "rw1",
            surah: 1,
            docsDir: "/old/Documents"
        )
        let spec = try XCTUnwrap(plan.specs.first)
        let staged = root.appendingPathComponent("staged")
        try Data("mp3".utf8).write(to: staged)

        executor.simulateRelaunchedFinishForTesting(
            sessionTaskId: 9_001,
            taskDescription: BayaanDownloadExecutor.taskDescription(for: spec, documentsPath: "/old/Documents"),
            stagedTempURL: staged
        )
        try await waitForState(.completed, of: spec.taskId, in: executor)
        let stored = docs.appendingPathComponent(spec.relativePath)
        XCTAssertEqual(try Data(contentsOf: stored), Data("mp3".utf8))
    }

    func testPageFontFailsAtOnceWithoutANetworkWhileASurahWaits() throws {
        try makeDirectories()
        let executor = try makeExecutor()
        defer { executor.invalidate() }
        try executor.execute(spec: makeSpec("font"))
        try executor.execute(spec: makeSpec("surah:r:001", kind: .surahAudio))
        executor.simulateWaitingForConnectivityForTesting(taskId: "font")
        executor.simulateWaitingForConnectivityForTesting(taskId: "surah:r:001")
        XCTAssertEqual(executor.tasks["font"]?.state, .failed)
        XCTAssertNotNil(executor.activeSessionIsBackground(forTaskId: "surah:r:001"))
        XCTAssertEqual(executor.activeTransferCount, 1)

        try executor.execute(spec: makeSpec("font"))
        XCTAssertNotNil(executor.activeSessionIsBackground(forTaskId: "font"))
    }

    // MARK: - Cancelled by the system

    func testDownloadTheSystemCancelsIsRetriedAndThenFails() async throws {
        try makeDirectories()
        let executor = try makeExecutor()
        defer { executor.invalidate() }
        // An address that never answers, so only the cancellations below end a transfer.
        let spec = makeSpec("surah:r:001", kind: .surahAudio, url: "https://192.0.2.1/file")
        try executor.execute(spec: spec)

        // Cancelled on the task itself, so the executor still has it mapped.
        try XCTUnwrap(executor.activeURLTasks[spec.taskId]).task.cancel()
        try await waitForState(.pending, of: spec.taskId, in: executor)
        XCTAssertNotNil(executor.tasks[spec.taskId]?.retryAfterMs)
        try await waitForState(.downloading, of: spec.taskId, in: executor)
        XCTAssertEqual(executor.tasks[spec.taskId]?.attempt, 2)

        // Counts the third and fourth start without waiting out their delays.
        _ = try executor.engine.downloadMarkStarted(taskId: spec.taskId)
        _ = try executor.engine.downloadMarkStarted(taskId: spec.taskId)
        try XCTUnwrap(executor.activeURLTasks[spec.taskId]).task.cancel()
        try await waitForState(.failed, of: spec.taskId, in: executor)
        XCTAssertEqual(executor.tasks[spec.taskId]?.errorCode, "NSURLErrorDomain:\(NSURLErrorCancelled)")
        XCTAssertEqual(executor.activeTransferCount + executor.pendingTransferCount, 0)
    }

    func testCancelledTransferOfAnEarlierProcessIsNotStartedAgain() async throws {
        try makeDirectories()
        let executor = try makeExecutor()
        defer { executor.invalidate() }
        let proxy = DownloadSessionDelegateProxy()
        proxy.bind(owner: executor)
        let background = URLSession(
            configuration: .background(withIdentifier: "com.bayaan.tests.parity.\(UUID().uuidString)")
        )
        let other = URLSession(configuration: .ephemeral)
        defer {
            background.invalidateAndCancel()
            other.invalidateAndCancel()
        }
        // What the delegate hears about a background task this process never started.
        func complete(_ spec: DownloadSpecModel, errorCode: Int) throws {
            let task = other.downloadTask(with: try XCTUnwrap(URL(string: spec.url)))
            task.taskDescription = BayaanDownloadExecutor.taskDescription(for: spec, documentsPath: docs.path)
            let error = NSError(domain: NSURLErrorDomain, code: errorCode)
            proxy.urlSession(background, task: task, didCompleteWithError: error)
        }
        let cancelled = makeSpec("surah:r:001", kind: .surahAudio)
        let dropped = makeSpec("surah:r:002", kind: .surahAudio)
        try complete(cancelled, errorCode: NSURLErrorCancelled)
        try complete(dropped, errorCode: NSURLErrorNetworkConnectionLost)

        // The callbacks are handled in order: once the second shows, the first is done with.
        try await waitForState(.pending, of: dropped.taskId, in: executor)
        XCTAssertNil(executor.tasks[cancelled.taskId])
    }

    // MARK: - Queue

    func testPageFontAndModelStartWhileSurahsWait() throws {
        try makeDirectories()
        let executor = try makeExecutor(maxConcurrentTransfers: 1)
        defer { executor.invalidate() }
        for surah in 1 ... 3 {
            try executor.execute(spec: makeSpec("surah:r:00\(surah)", kind: .surahAudio))
        }
        XCTAssertEqual(executor.activeTransferCount, 1)
        try executor.execute(spec: makeSpec("font"))
        try executor.execute(spec: makeSpec("model", kind: .tilawaModel))
        XCTAssertNotNil(executor.activeSessionIsBackground(forTaskId: "font"))
        XCTAssertNotNil(executor.activeSessionIsBackground(forTaskId: "model"))
        XCTAssertEqual(executor.activeTransferCount, 3)
        XCTAssertEqual(executor.pendingTransferCount, 2)
    }

    func testSingleSurahGoesAheadOfAWaitingBatch() throws {
        try makeDirectories()
        let executor = try makeExecutor(maxConcurrentTransfers: 1)
        defer { executor.invalidate() }
        func download(_ surah: UInt16, isBatch: Bool) throws -> String {
            let plan = try executor.downloadSurah(
                serverUrl: "https://example.invalid/afs",
                reciterId: "rec1",
                rewayatId: "rw1",
                surah: surah,
                isBatch: isBatch
            )
            return try XCTUnwrap(plan.specs.first).taskId
        }
        let first = try download(1, isBatch: true)
        let second = try download(2, isBatch: true)
        let third = try download(3, isBatch: true)
        let single = try download(50, isBatch: false)
        let promoted = try download(3, isBatch: false)
        XCTAssertEqual(promoted, third)

        for (finished, next) in [(first, single), (single, third), (third, second)] {
            executor.cancel(taskId: finished)
            XCTAssertNotNil(executor.activeSessionIsBackground(forTaskId: next))
            XCTAssertEqual(executor.activeTransferCount, 1)
        }
    }

    // MARK: - Finding a downloaded file

    private static let catalogue = """
    [
      {
        "id": "b5312425-cc6b-4e53-b862-5b389c5dea94",
        "name": "Yasser Salamah",
        "slug": "yasser-salamah",
        "rewayat": [
          {"id": "rw-first", "name": "Warsh", "style": "Murattal",
           "server": "https://example.invalid/first", "surah_list": [1, 2, 18]},
          {"id": "rw-second", "name": "Hafs", "style": "Murattal",
           "server": "https://example.invalid/second", "surah_list": [1, 2, 18]}
        ]
      }
    ]
    """
    private static let reciterId = "b5312425-cc6b-4e53-b862-5b389c5dea94"
    private static let mergedReciterId = "37761060-bd83-4b46-8fec-e71627eb0531"

    private func makeCatalogueExecutor() throws -> BayaanDownloadExecutor {
        try makeDirectories()
        let executor = try makeExecutor()
        _ = try executor.engine.loadRecitersJson(Self.catalogue)
        return executor
    }

    private func saveDownload(
        _ fileName: String,
        rewayatId: String,
        surah: UInt16,
        with executor: BayaanDownloadExecutor
    ) throws {
        try Data("mp3".utf8).write(to: docs.appendingPathComponent(fileName))
        try executor.engine.upsertDownloadedSurah(
            DownloadedSurahModel(
                reciterId: Self.reciterId,
                rewayatId: rewayatId,
                surahNumber: surah,
                localPath: fileName,
                fileSizeBytes: 3,
                downloadedAtMs: 1
            )
        )
    }

    private func localName(_ executor: BayaanDownloadExecutor, _ rewayatId: String?, _ surah: UInt16) -> String? {
        executor.localSurahAudioURLIfDownloaded(
            reciterId: Self.reciterId,
            rewayatId: rewayatId,
            surah: surah
        )?.lastPathComponent
    }

    func testDownloadWithoutARewayahCountsOnlyForTheFirstOne() throws {
        let executor = try makeCatalogueExecutor()
        defer { executor.invalidate() }
        let name = "018_\(Self.reciterId).mp3"
        try saveDownload(name, rewayatId: "", surah: 18, with: executor)

        XCTAssertEqual(localName(executor, "rw-first", 18), name)
        XCTAssertEqual(localName(executor, nil, 18), name)
        XCTAssertNil(localName(executor, "rw-second", 18))
        XCTAssertNil(localName(executor, "rw-first", 2))
        XCTAssertEqual(executor.downloadedSurahIds(reciterId: Self.reciterId, rewayatId: "rw-first"), [18])
        XCTAssertEqual(executor.downloadedSurahIds(reciterId: Self.reciterId, rewayatId: "rw-second"), [])

        try FileManager.default.removeItem(at: docs.appendingPathComponent(name))
        XCTAssertNil(localName(executor, "rw-first", 18))
    }

    func testDownloadIsFoundByItsRecordWhenTheFileHasAMergedReciterId() throws {
        let executor = try makeCatalogueExecutor()
        defer { executor.invalidate() }
        let name = "001_\(Self.mergedReciterId)_rw-second.mp3"
        try saveDownload(name, rewayatId: "rw-second", surah: 1, with: executor)

        XCTAssertEqual(localName(executor, "rw-second", 1), name)
        XCTAssertNil(localName(executor, "rw-first", 1))
        XCTAssertEqual(
            executor.localSurahAudioURLIfDownloaded(
                reciterId: Self.mergedReciterId,
                rewayatId: "rw-second",
                surah: 1
            )?.lastPathComponent,
            name
        )
    }

    func testRecordWithoutAPathIsNotADownload() throws {
        let executor = try makeCatalogueExecutor()
        defer { executor.invalidate() }
        try executor.engine.upsertDownloadedSurah(
            DownloadedSurahModel(
                reciterId: Self.reciterId,
                rewayatId: "rw-first",
                surahNumber: 1,
                localPath: "",
                fileSizeBytes: 0,
                downloadedAtMs: 1
            )
        )
        XCTAssertNil(localName(executor, "rw-first", 1))
    }

    func testRewayahThatLeftTheCatalogueIsNotReplaced() throws {
        let executor = try makeCatalogueExecutor()
        defer { executor.invalidate() }
        try saveDownload("002_\(Self.reciterId)_rw-first.mp3", rewayatId: "rw-first", surah: 2, with: executor)
        XCTAssertNil(localName(executor, "rw-gone", 2))
        XCTAssertThrowsError(
            try executor.downloadSurah(reciterId: Self.reciterId, rewayatId: "rw-gone", surah: 2)
        ) { error in
            XCTAssertEqual(error as? BayaanDownloadExecutor.ExecutorError, .rewayahNotFound("rw-gone"))
        }
        XCTAssertTrue(executor.tasks.isEmpty)

        let ownFile = "002_\(Self.reciterId)_rw-gone.mp3"
        try Data("mp3".utf8).write(to: docs.appendingPathComponent(ownFile))
        XCTAssertEqual(localName(executor, "rw-gone", 2), ownFile)

        let plan = try executor.downloadSurah(reciterId: Self.mergedReciterId, rewayatId: "rw-second", surah: 2)
        XCTAssertEqual(plan.specs.first?.taskId, "surah:\(Self.reciterId):rw-second:002")
    }

    func testFinishedDownloadIsFoundAfterAnEarlierLookup() async throws {
        let executor = try makeCatalogueExecutor()
        defer { executor.invalidate() }
        XCTAssertNil(localName(executor, "rw-first", 1))
        XCTAssertNotNil(executor.downloadRecordsBySurah)

        let source = root.appendingPathComponent("source.mp3")
        try Data("mp3".utf8).write(to: source)
        let spec = makeSpec("surah:\(Self.reciterId):rw-first:001", kind: .surahAudio, url: source.absoluteString)
        try executor.execute(spec: spec)
        try await waitForState(.completed, of: spec.taskId, in: executor)
        XCTAssertNil(executor.downloadRecordsBySurah)
        XCTAssertEqual(localName(executor, "rw-first", 1), URL(fileURLWithPath: spec.finalPath).lastPathComponent)
    }

    func testDownloadWhoseRecordCannotBeWrittenFailsAndCanStartAgain() async throws {
        try makeDirectories()
        let databasePath = root.appendingPathComponent("user.db").path
        let executor = BayaanDownloadExecutor(
            engine: try UniFfiBayaanEngine.openFast(root.path, userDbPath: databasePath),
            documentsDirectory: docs,
            cachesDirectory: caches,
            useBackgroundSession: false
        )
        defer { executor.invalidate() }
        let source = root.appendingPathComponent("source.mp3")
        try Data("mp3".utf8).write(to: source)
        let plan = try executor.engine.downloadPlanSurahWithServer(
            serverUrl: "https://example.invalid/afs",
            reciterId: "rec1",
            rewayatId: "rw1",
            surah: 1,
            docsDir: docs.path
        )
        let planned = try XCTUnwrap(plan.specs.first)
        let spec = DownloadSpecModel(
            taskId: planned.taskId,
            kind: planned.kind,
            url: source.absoluteString,
            partPath: planned.partPath,
            finalPath: planned.finalPath,
            relativePath: planned.relativePath,
            expectedBytes: nil,
            expectedSha256: nil,
            allowCellular: planned.allowCellular,
            metadataJson: planned.metadataJson
        )

        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(databasePath, &database), SQLITE_OK)
        defer { sqlite3_close(database) }
        let refuse = """
        CREATE TRIGGER refuse_records BEFORE INSERT ON downloaded_surahs
        BEGIN SELECT RAISE(ABORT, 'disk full'); END;
        """
        XCTAssertEqual(sqlite3_exec(database, refuse, nil, nil, nil), SQLITE_OK)

        try executor.execute(spec: spec)
        try await waitForState(.failed, of: spec.taskId, in: executor)
        XCTAssertFalse(FileManager.default.fileExists(atPath: spec.finalPath), "No file that nothing lists")

        XCTAssertEqual(sqlite3_exec(database, "DROP TRIGGER refuse_records;", nil, nil, nil), SQLITE_OK)
        executor.resume(taskId: spec.taskId)
        try await waitForState(.completed, of: spec.taskId, in: executor)
        XCTAssertEqual(try executor.engine.listDownloadedSurahs().map(\.surahNumber), [1])
        XCTAssertTrue(FileManager.default.fileExists(atPath: spec.finalPath))
    }

    // MARK: - Starting a surah

    private func startSurah(
        _ surah: UInt16,
        isBatch: Bool = false,
        with executor: BayaanDownloadExecutor
    ) throws -> String {
        let plan = try executor.downloadSurah(
            serverUrl: "https://example.invalid/afs",
            reciterId: "rec1",
            rewayatId: "rw1",
            surah: surah,
            isBatch: isBatch
        )
        return try XCTUnwrap(plan.specs.first).taskId
    }

    func testSurahDownloadStartedOfflineIsRefused() throws {
        let executor = try makeCatalogueExecutor()
        defer { executor.invalidate() }
        executor.isConnected = { false }
        XCTAssertThrowsError(try startSurah(1, with: executor)) { error in
            XCTAssertEqual(error as? BayaanDownloadExecutor.ExecutorError, .offline)
        }
        XCTAssertThrowsError(
            try executor.downloadSurah(reciterId: Self.reciterId, rewayatId: nil, surah: 1)
        ) { error in
            XCTAssertEqual(error as? BayaanDownloadExecutor.ExecutorError, .offline)
        }
        XCTAssertTrue(executor.tasks.isEmpty)
    }

    func testSurahStartIsReportedOnceWhileItRuns() throws {
        try makeDirectories()
        let executor = try makeExecutor()
        defer { executor.invalidate() }
        var started: [String] = []
        executor.onSurahDownloadStarted = { started.append($0.taskId) }
        let first = try startSurah(1, with: executor)
        let second = try startSurah(2, isBatch: true, with: executor)
        XCTAssertEqual(try startSurah(1, with: executor), first)
        try executor.execute(spec: makeSpec("font"))
        XCTAssertEqual(started, [first, second])

        executor.cancel(taskId: first)
        _ = try startSurah(1, with: executor)
        XCTAssertEqual(started, [first, second, first])
    }

    // MARK: - Downloads Screens

    func testDownloadWithoutARewayahPlaysAsTheFirstOne() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.catalogue)
        let reciter = try XCTUnwrap(try engine.reciter(id: Self.reciterId))
        XCTAssertEqual(DownloadRowPlayback.rewayahId(of: makeDownload(rewayatId: ""), reciter: reciter), "rw-first")
        XCTAssertEqual(DownloadRowPlayback.rewayahId(of: makeDownload(rewayatId: "x"), reciter: reciter), "x")
        XCTAssertNil(DownloadRowPlayback.rewayahId(of: makeDownload(rewayatId: ""), reciter: nil))
    }

    func testReciterWhoLeftTheCatalogueIsNeverNamedById() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.catalogue)
        try makeDirectories()
        let store = UserCollectionStore(
            engine: engine,
            uploadsDirectory: caches.appendingPathComponent("uploads", isDirectory: true),
            documentsDirectory: docs
        )
        func item(_ reciterId: String) -> DownloadQueueItemModel {
            DownloadQueueItemModel(
                reciterId: reciterId,
                rewayatId: "rw-first",
                surahNumber: 1,
                relativePath: "001.mp3",
                resolvedLocalPath: "/tmp/001.mp3",
                fileSizeBytes: 1
            )
        }
        let queue = [item("gone-reciter"), item(Self.reciterId)]

        XCTAssertEqual(store.listedDownloads(queue).map(\.reciterId), [Self.reciterId])
        let tracks = store.downloadTracks(queue, language: .en)
        XCTAssertEqual(tracks.map(\.id), queue.map { "dl-\($0.id)" })
        XCTAssertEqual(tracks.first?.artist, "Reciter")
        XCTAssertEqual(tracks.first?.subtitle, "Reciter")
        XCTAssertEqual(tracks.first?.reciterId, "gone-reciter")
        XCTAssertNotEqual(tracks.last?.artist, "Reciter")
        XCTAssertNotEqual(tracks.last?.artist, Self.reciterId)

        // Loved surahs, playlists and Recently Played.
        func name(_ id: String) -> String {
            UserCollectionStore.absentReciterName(id: id, engine: engine, language: .en)
        }
        XCTAssertEqual(name("gone-reciter"), "Reciter")
        XCTAssertEqual(name(""), "")
    }

    func testDownloadRowTexts() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        engine.setLanguage(.en)
        XCTAssertEqual(
            DownloadRowText.groupSubtitle(count: 5, engine: engine, language: .en),
            "Downloaded • 5 surahs"
        )
        XCTAssertEqual(
            DownloadRowText.optionsSubtitle(surahNumber: 18, engine: engine, language: .en),
            "The Cave"
        )

        engine.setLanguage(.ar)
        XCTAssertTrue(
            DownloadRowText.groupSubtitle(count: 5, engine: engine, language: .ar).hasPrefix("منزّلة • ")
        )
        XCTAssertNil(DownloadRowText.optionsSubtitle(surahNumber: 18, engine: engine, language: .ar))
    }

    private func makeDownload(rewayatId: String) -> DownloadedSurahModel {
        DownloadedSurahModel(
            reciterId: "rec1",
            rewayatId: rewayatId,
            surahNumber: 2,
            localPath: "002_rec1.mp3",
            fileSizeBytes: 1,
            downloadedAtMs: 1
        )
    }

    private func makeTrack(
        id: String = "t",
        source: AudioSourceKind = .main,
        surah: UInt16 = 2,
        rewayahId: String?
    ) -> AudioTrack {
        AudioTrack(
            id: id,
            source: source,
            title: "",
            subtitle: "",
            artist: "",
            url: "",
            surah: surah,
            reciterId: "rec1",
            rewayahId: rewayahId
        )
    }

    private func makeStatus(
        _ taskId: String,
        kind: DownloadAssetKind = .surahAudio,
        state: DownloadTaskState = .downloading,
        finalPath: String = ""
    ) -> DownloadStatusModel {
        DownloadStatusModel(
            taskId: taskId,
            kind: kind,
            state: state,
            bytesDone: 404,
            bytesTotal: 1000,
            attempt: 1,
            retryAfterMs: nil,
            errorCode: nil,
            errorMessage: nil,
            finalPath: finalPath,
            updatedAtMs: 1
        )
    }

    func testOnlyThePlayingRewayahIsTheCurrentDownload() {
        func isCurrent(_ rewayatId: String, _ track: AudioTrack?) -> Bool {
            DownloadRowPlayback.isCurrent(makeDownload(rewayatId: rewayatId), track: track, firstRewayatId: "hafs")
        }
        XCTAssertTrue(isCurrent("warsh", makeTrack(rewayahId: "warsh")))
        XCTAssertFalse(isCurrent("hafs", makeTrack(rewayahId: "warsh")))
        XCTAssertTrue(isCurrent("", makeTrack(rewayahId: "hafs")))
        XCTAssertFalse(isCurrent("", makeTrack(rewayahId: "warsh")))
        XCTAssertTrue(isCurrent("", makeTrack(rewayahId: nil)))
        XCTAssertFalse(isCurrent("warsh", makeTrack(rewayahId: nil)))
        XCTAssertFalse(isCurrent("warsh", makeTrack(source: .mushaf, rewayahId: "warsh")))
        XCTAssertFalse(isCurrent("warsh", makeTrack(surah: 3, rewayahId: "warsh")))
        XCTAssertFalse(isCurrent("warsh", makeTrack(id: "upload-1", rewayahId: "warsh")))
        XCTAssertFalse(isCurrent("warsh", nil))
    }

    func testRemoveConfirmationWaitsForTheOptionsSheetToClose() throws {
        let coordinator = BayaanSheetCoordinator(engine: try UniFfiBayaanEngine.inMemory())
        let prompt = DownloadRemovalPrompt()
        let target = DownloadRemovalTarget.surah(downloadId: "rec1::2")
        let menu = OptionsMenuModel(entries: [], onSelect: { _ in })

        prompt.presentOptions(menu, on: coordinator)
        XCTAssertEqual(coordinator.activeSheetId, .downloadOptions)
        coordinator.dismissActive()
        prompt.request(target)
        XCTAssertNil(prompt.target)
        coordinator.handleSheetDidDismiss()
        XCTAssertEqual(prompt.target, target)

        prompt.close(.all)
        XCTAssertEqual(prompt.target, target)
        prompt.close(target)
        XCTAssertNil(prompt.target)

        prompt.request(target)
        prompt.presentOptions(menu, on: coordinator)
        XCTAssertNil(prompt.target)
        coordinator.dismissActive()
        coordinator.handleSheetDidDismiss()
        XCTAssertNil(prompt.target)
    }

    func testRemoveConfirmationOpensAtOnceWithoutASheet() {
        let prompt = DownloadRemovalPrompt()
        prompt.request(.reciter(id: "rec1"))
        XCTAssertEqual(prompt.target, .reciter(id: "rec1"))
    }

    func testRunningDownloadsListsUnfinishedSurahsWithTheirIds() {
        let items = DownloadTransferItem.items(from: [
            makeStatus("surah:rec1:rw1:018", state: .paused, finalPath: "/d/018_rec1_rw1.mp3"),
            makeStatus("surah:rec1:002"),
            makeStatus("surah:rec1:rw1:003", state: .completed),
            makeStatus("surah:rec1:rw1:004", state: .cancelled),
            makeStatus("font", kind: .qcfFont),
        ])
        XCTAssertEqual(items.map(\.taskId), ["surah:rec1:002", "surah:rec1:rw1:018"])
        XCTAssertEqual(items.map(\.surahNumber), [2, 18])
        XCTAssertEqual(items.map(\.reciterId), ["rec1", "rec1"])
        XCTAssertEqual(items.map(\.percent), [40, 40])
        XCTAssertNil(DownloadTransferItem.reciterId(fromTaskId: "font"))
    }

    func testRunningDownloadShowsTheSurahNameAndAPausedState() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let task = makeStatus("surah:rec1:rw1:018", state: .paused, finalPath: "/d/018_rec1_rw1.mp3")
        let item = DownloadTransferItem(task: task)
        let surah = try engine.surah(number: 18)
        XCTAssertEqual(DownloadTransferRow.names(for: item, engine: engine, language: .en).title, surah.name)
        XCTAssertEqual(DownloadTransferRow.names(for: item, engine: engine, language: .ar).title, surah.nameArabic)
        XCTAssertEqual(DownloadTransferRow.stateLabel(.paused, engine: engine, language: .en), "Paused")
    }
}
