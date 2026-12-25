import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import SQLite3
import XCTest

final class PlayerOfflineAndDownloadTests: XCTestCase {
    private func createBundledTimestampsDb(at path: String) throws {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
        CREATE TABLE timestamp_meta (
            rewayat_id TEXT PRIMARY KEY,
            slug TEXT NOT NULL,
            source TEXT NOT NULL,
            audio_source TEXT NOT NULL,
            version INTEGER NOT NULL,
            total_ayahs INTEGER NOT NULL,
            has_word_segments INTEGER NOT NULL,
            audio_url_pattern TEXT,
            url_padding TEXT NOT NULL
        );
        CREATE TABLE ayah_timestamps (
            rewayat_id TEXT NOT NULL,
            surah_number INTEGER NOT NULL,
            ayah_number INTEGER NOT NULL,
            timestamp_from INTEGER NOT NULL,
            timestamp_to INTEGER NOT NULL,
            duration_ms INTEGER NOT NULL,
            PRIMARY KEY (rewayat_id, surah_number, ayah_number)
        );
        INSERT INTO timestamp_meta VALUES ('bundled-1', 'bundled-hafs', 'bundled', 'mp3quran', 2, 11, 0, NULL, '3');
        INSERT INTO ayah_timestamps VALUES
            ('bundled-1', 113, 1, 1000, 4000, 3000),
            ('bundled-1', 113, 2, 4000, 7000, 3000),
            ('bundled-1', 113, 3, 7000, 10000, 3000),
            ('bundled-1', 113, 4, 10000, 13000, 3000),
            ('bundled-1', 113, 5, 13000, 16000, 3000),
            ('bundled-1', 114, 1, 1000, 4000, 3000),
            ('bundled-1', 114, 2, 4000, 7000, 3000),
            ('bundled-1', 114, 3, 7000, 10000, 3000),
            ('bundled-1', 114, 4, 10000, 13000, 3000),
            ('bundled-1', 114, 5, 13000, 16000, 3000),
            ('bundled-1', 114, 6, 16000, 19000, 3000);
        """
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "sqlite3_exec failed"
            sqlite3_free(errMsg)
            XCTFail(msg)
        }
    }

    @MainActor
    func testM4LiveRustOfflineCrossSurahMushafPlaybackZeroCdn() throws {
        let dir = try makeTempDir(prefix: "offline_mushaf")
        defer { try? FileManager.default.removeItem(at: dir) }

        let userDbPath = dir.appendingPathComponent("user.db").path
        let bundledTsPath = dir.appendingPathComponent("timestamps.db").path
        try createBundledTimestampsDb(at: bundledTsPath)

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = userDbPath
        cfg.timestampsDbPath = bundledTsPath
        let engine = try UniFfiBayaanEngine(config: cfg)

        // Seed Surah 112 ONLY into local `timestamps_v5.db` (Surahs 113 & 114 live in bundled `timestamps.db`)
        let cached = try engine.timestampsCacheSurahJson(
            rewayatId: "bundled-1",
            surah: 112,
            json: makeSurahTimingsJson(surah: 112, ayahs: 4),
            source: "r2"
        )
        XCTAssertEqual(cached, 4)
        XCTAssertTrue(engine.timestampsIsSurahCachedLocally(rewayatId: "bundled-1", surah: 112))
        XCTAssertTrue(engine.timestampsIsSurahCachedLocally(rewayatId: "bundled-1", surah: 113))
        XCTAssertTrue(engine.timestampsIsSurahCachedLocally(rewayatId: "bundled-1", surah: 114))
        XCTAssertFalse(engine.timestampsIsSurahCachedLocally(rewayatId: "bundled-1", surah: 111))

        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend, audioSessionCoordinator: coord)

        func hasFetchTimestamps(_ transition: UnifiedAudioTransition) -> Bool {
            transition.effects.contains { effect in
                if case .mushafPlayer(.fetchTimestamps) = effect { return true }
                return false
            }
        }

        // 1. Start Mushaf on 112:4 from `timestamps_v5.db` -> ZERO CDN FetchTimestamps!
        let tStart = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "bundled-1",
            reciterName: "Bundled Hafs",
            serverUrl: "https://cdn.thebayaan.com/audio/bundled-1",
            surah: 112,
            startAyah: 4,
            reciterRewayahName: "Hafs A'n Assem",
            mushafRewayah: .hafs
        ))
        XCTAssertFalse(hasFetchTimestamps(tStart))
        XCTAssertEqual(player.mushafState.currentSurah, 112)
        XCTAssertEqual(player.mushafState.currentAyah, 4)
        XCTAssertTrue(player.mushafState.hasTimestamps)

        // 2. mushafNextVerse crosses 112:4 -> 113:1 offline via bundled timestamps.db (ZERO CDN!)
        let tNext = try player.mushafNextVerse()
        XCTAssertFalse(hasFetchTimestamps(tNext))
        XCTAssertEqual(player.mushafState.currentSurah, 113)
        XCTAssertEqual(player.mushafState.currentAyah, 1)

        // @ai-start
        // 3. Previous on the first verse stays there (`seekToPreviousAyah` in `MushafAudioService.ts`).
        let tPrev = try player.mushafPreviousVerse()
        XCTAssertFalse(hasFetchTimestamps(tPrev))
        XCTAssertEqual(player.mushafState.currentSurah, 113)
        XCTAssertEqual(player.mushafState.currentAyah, 1)
        // @ai-end

        // 4. Natural surah end crosses 113 -> 114 completely offline!
        player.audioBackendDidFinishCurrentItem()
        XCTAssertEqual(player.mushafState.currentSurah, 114)
        XCTAssertTrue(player.mushafState.hasTimestamps)

        // 5. Uncached Surah 111 requests FetchTimestamps; feeding CDN JSON caches it into `timestamps_v5.db`
        let tUncached = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "bundled-1",
            reciterName: "Bundled Hafs",
            serverUrl: "https://cdn.thebayaan.com/audio/bundled-1",
            surah: 111,
            startAyah: 1
        ))
        XCTAssertTrue(hasFetchTimestamps(tUncached))
        player.applyCdnTimestampsJson(
            rewayahId: "bundled-1",
            surah: 111,
            json: makeSurahTimingsJson(surah: 111, ayahs: 5)
        )
        XCTAssertTrue(player.mushafState.hasTimestamps)
        XCTAssertTrue(engine.timestampsIsSurahCachedLocally(rewayatId: "bundled-1", surah: 111))
    }

    @MainActor
    func testM4Gate2OfflineMushafMp3ResolutionAndPausedCrossSurahCue() throws {
        let dir = try makeTempDir(prefix: "offline_mushaf_mp3")
        let docs = try makeTempDir(prefix: "offline_mushaf_docs")
        defer {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.removeItem(at: docs)
        }

        let offline112 = docs.appendingPathComponent("112_rec-offline_bundled-1.mp3")
        let offline113 = docs.appendingPathComponent("113_rec-offline_bundled-1.mp3")
        try Data("mp3-112".utf8).write(to: offline112)
        try Data("mp3-113".utf8).write(to: offline113)

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        _ = try engine.timestampsCacheSurahJson(rewayatId: "bundled-1", surah: 112, json: makeSurahTimingsJson(surah: 112, ayahs: 4), source: "r2")
        _ = try engine.timestampsCacheSurahJson(rewayatId: "bundled-1", surah: 113, json: makeSurahTimingsJson(surah: 113, ayahs: 5), source: "r2")

        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            audioSessionCoordinator: coord,
            documentsDirectory: docs
        )

        // 1. Mushaf start resolves offline MP3 via `reciterId` + `localPath` (BLOCKER-2)
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "bundled-1",
            reciterName: "Offline Reciter",
            serverUrl: "https://cdn.thebayaan.com/audio/bundled-1",
            surah: 112,
            startAyah: 4,
            reciterRewayahName: "Hafs",
            mushafRewayah: .hafs,
            reciterId: "rec-offline"
        ))
        let loadedTrack112: BayaanCoreModels.AudioTrack? = backend.recordedEffects.compactMap { fx in
            if case let .loadAndPlay(.mushaf, track, _, _) = fx { return track }
            return nil
        }.last
        let track112 = try XCTUnwrap(loadedTrack112)
        XCTAssertEqual(track112.reciterId, "rec-offline")
        XCTAssertEqual(
            track112.localPath.map { URL(fileURLWithPath: $0).standardizedFileURL },
            offline112.standardizedFileURL
        )
        XCTAssertEqual(
            BayaanAudioURLResolver.resolvePlayableURL(for: track112, documentsDirectory: docs)?.standardizedFileURL,
            offline112.standardizedFileURL
        )

        // 2. Paused cross-surah cue (112:4 -> 113:1) MUST emit `.loadPaused`, NEVER `.loadAndPlay` (MAJOR-3)
        _ = try player.mushafPause()
        backend.recordedEffects.removeAll()
        _ = try player.mushafNextVerse()
        XCTAssertEqual(player.mushafState.currentSurah, 113)
        XCTAssertTrue(player.mushafState.paused)
        let emittedLoadAndPlay = backend.recordedEffects.contains { fx in
            if case .loadAndPlay = fx { return true }
            return false
        }
        let loadedPaused113: BayaanCoreModels.AudioTrack? = backend.recordedEffects.compactMap { fx in
            if case let .loadPaused(.mushaf, track, _, _) = fx { return track }
            return nil
        }.last
        XCTAssertFalse(emittedLoadAndPlay, "MAJOR-3: paused cross-surah cue must never emit .loadAndPlay")
        XCTAssertEqual(
            loadedPaused113?.localPath.map { URL(fileURLWithPath: $0).standardizedFileURL },
            offline113.standardizedFileURL
        )
    }

    @MainActor
    func testD4_15DefaultReciterMissingSurahFallbackAndD4_23ArabicLocalizationAndD2_13StaleRewayahClear() throws {
        let dir = try makeTempDir(prefix: "d4_15_23_d2_13")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)
        let partialJson = #"[{"id":"rec-partial","name":"Partial Reciter","name_arabic":"القارئ الجزئي","slug":"partial-reciter","image_url":"https://cdn.thebayaan.com/reciters/partial.jpg","rewayat":[{"id":"rw-partial","name":"Hafs A'n Assem","style":"Murattal","server":"https://cdn.thebayaan.com/audio/partial/","surah_total":2,"surah_list":[1,112]}]}]"#
        _ = try engine.loadRecitersJson(partialJson)
        _ = try engine.updateAppSettings(
            AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: "rec-partial")
        )

        let player = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )

        // D4-15: Default reciter does NOT recite Surah 36 -> must return false (picker fallback), never 404!
        let surah36 = try engine.surah(number: 36)
        XCTAssertFalse(player.playSurahWithDefaultReciter(surah36))
        XCTAssertNil(player.currentTrackSummary)

        // D4-23 & D2-22: When Arabic is active and surah IS covered, use Arabic Surah & Reciter names + artworkUrl!
        engine.setLanguage(.ar)
        let surah112 = try engine.surah(number: 112)
        XCTAssertTrue(player.playSurahWithDefaultReciter(surah112))
        XCTAssertEqual(player.currentTrackSummary?.surah, 112)
        XCTAssertEqual(player.currentTrackSummary?.title, surah112.nameArabic)
        XCTAssertEqual(player.currentTrackSummary?.artist, "القارئ الجزئي")
        XCTAssertEqual(player.currentTrackSummary?.artworkUrl, "https://cdn.thebayaan.com/reciters/partial.jpg")
        engine.setLanguage(.en)

        // D2-13: Passing nil `reciterRewayahName` must CLEAR stale non-Hafs rewayah name from prior track!
        player.loadLiveTimestamps(rewayahId: "rw-warsh", surah: 1, reciterRewayahName: "Warsh")
        XCTAssertEqual(player.activeReciterRewayahNameForTimings, "Warsh")
        player.loadLiveTimestamps(rewayahId: "rw-unremembered-hafs", surah: 1, reciterRewayahName: nil)
        XCTAssertNil(player.activeReciterRewayahNameForTimings)
    }

    @MainActor
    func testD2_15D2_16D2_17BoundedDownloadConcurrencyAndMultiRewayatMatching() throws {
        // D2-15: Multi-rewayat surah task matching must distinguish rewayatId and reciterId prefixes.
        let taskRec1Rw10 = DownloadStatusModel(
            taskId: "surah:1:10:001",
            kind: .surahAudio,
            state: .downloading,
            bytesDone: 50,
            bytesTotal: 100,
            attempt: 1,
            retryAfterMs: nil,
            errorCode: nil,
            errorMessage: nil,
            finalPath: "/docs/001_1_10.mp3",
            updatedAtMs: 0
        )
        let taskRec1Rw11 = DownloadStatusModel(
            taskId: "surah:1:11:001",
            kind: .surahAudio,
            state: .downloading,
            bytesDone: 20,
            bytesTotal: 100,
            attempt: 1,
            retryAfterMs: nil,
            errorCode: nil,
            errorMessage: nil,
            finalPath: "/docs/001_1_11.mp3",
            updatedAtMs: 0
        )
        let taskRec10Rw1 = DownloadStatusModel(
            taskId: "surah:10:1:001",
            kind: .surahAudio,
            state: .downloading,
            bytesDone: 20,
            bytesTotal: 100,
            attempt: 1,
            retryAfterMs: nil,
            errorCode: nil,
            errorMessage: nil,
            finalPath: "/docs/001_10_1.mp3",
            updatedAtMs: 0
        )
        XCTAssertTrue(BayaanDownloadExecutor.matchesSurahTask(taskRec1Rw10, reciterId: "1", rewayatId: "10", surah: 1))
        XCTAssertFalse(BayaanDownloadExecutor.matchesSurahTask(taskRec1Rw11, reciterId: "1", rewayatId: "10", surah: 1))
        XCTAssertFalse(BayaanDownloadExecutor.matchesSurahTask(taskRec10Rw1, reciterId: "1", rewayatId: "10", surah: 1))
        XCTAssertFalse(BayaanDownloadExecutor.matchesSurahTask(taskRec10Rw1, reciterId: "1", rewayatId: nil, surah: 1))

        // D2-16 & D2-17: Enqueuing 8 transfers caps active URLSessionDownloadTasks at maxConcurrentTransfers = 3.
        let docs = try makeTempDir(prefix: "d2_16_docs")
        let caches = try makeTempDir(prefix: "d2_16_caches")
        defer {
            try? FileManager.default.removeItem(at: docs)
            try? FileManager.default.removeItem(at: caches)
        }
        let engine = PreviewBayaanEngine()
        let executor = BayaanDownloadExecutor(
            engine: engine,
            documentsDirectory: docs,
            cachesDirectory: caches,
            useBackgroundSession: false,
            maxConcurrentTransfers: 3
        )
        defer { executor.invalidate() }

        var specs: [DownloadSpecModel] = []
        for idx in 1...8 {
            let padded = String(format: "%03d", idx)
            let finalPath = docs.appendingPathComponent("\(padded)_rec1_rw1.mp3").path
            specs.append(
                DownloadSpecModel(
                    taskId: "surah:rec1:rw1:\(padded)",
                    kind: .surahAudio,
                    url: "https://example.invalid/\(padded).mp3",
                    partPath: "\(finalPath).part",
                    finalPath: finalPath,
                    relativePath: "\(padded)_rec1_rw1.mp3",
                    expectedBytes: nil,
                    expectedSha256: nil,
                    allowCellular: true,
                    metadataJson: "{}"
                )
            )
        }
        let plan = DownloadPlanModel(
            planId: "plan:bulk-concurrency",
            kind: .surahAudio,
            specs: specs,
            totalExpectedBytes: nil,
            legacyCleanupPatterns: []
        )
        try executor.execute(plan: plan)

        XCTAssertEqual(executor.activeTransferCount, 3, "D2-16: Concurrency queue must cap active downloads at 3")
        XCTAssertEqual(executor.pendingTransferCount, 5, "D2-16: Remaining 5 downloads must wait in bounded queue")

        // Cancelling one active task immediately promotes one pending task while preserving the cap.
        executor.cancel(taskId: "surah:rec1:rw1:001")
        XCTAssertEqual(executor.activeTransferCount, 3)
        XCTAssertEqual(executor.pendingTransferCount, 4)

        // Pausing an active task also frees its slot cleanly and promotes another pending transfer.
        executor.pause(taskId: "surah:rec1:rw1:002")
        XCTAssertEqual(executor.activeTransferCount, 3)
        XCTAssertEqual(executor.pendingTransferCount, 3)
    }

    @MainActor
    func testRC02RC06DownloadExecutorQcfForegroundRoutingAndBackgroundXpcFallback() async throws {
        // Verify daemon/XPC failure classification catches Simulator/unsigned background rejections
        // while keeping normal network errors on standard retry paths.
        XCTAssertTrue(BayaanDownloadExecutor.isBackgroundSessionTransportFailure(domain: NSCocoaErrorDomain, code: 4097))
        XCTAssertTrue(BayaanDownloadExecutor.isBackgroundSessionTransportFailure(domain: NSURLErrorDomain, code: NSURLErrorUnknown))
        XCTAssertTrue(BayaanDownloadExecutor.isBackgroundSessionTransportFailure(domain: NSURLErrorDomain, code: NSURLErrorBackgroundSessionWasDisconnected))
        XCTAssertTrue(BayaanDownloadExecutor.isBackgroundSessionTransportFailure(domain: NSURLErrorDomain, code: NSURLErrorBackgroundSessionInUseByAnotherProcess))
        XCTAssertTrue(BayaanDownloadExecutor.isBackgroundSessionTransportFailure(domain: NSURLErrorDomain, code: NSURLErrorBackgroundSessionRequiresSharedContainer))
        XCTAssertFalse(BayaanDownloadExecutor.isBackgroundSessionTransportFailure(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet))
        XCTAssertFalse(BayaanDownloadExecutor.isBackgroundSessionTransportFailure(domain: NSURLErrorDomain, code: NSURLErrorTimedOut))

        let tempDir = try makeTempDir(prefix: "rc02_rc06_downloads")
        let docsDir = tempDir.appendingPathComponent("Documents", isDirectory: true)
        let cachesDir = tempDir.appendingPathComponent("Caches", isDirectory: true)
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // (a) QCF 1440 page fonts route directly to the foreground URLSession even when
        //     `useBackgroundSession: true`, avoiding nsurlsessiond latency/rejection.
        let engine1 = try UniFfiBayaanEngine.inMemory()
        let qcfExecutor = BayaanDownloadExecutor(
            engine: engine1,
            documentsDirectory: docsDir,
            cachesDirectory: cachesDir,
            useBackgroundSession: true,
            backgroundSessionIdentifier: "com.bayaan.tests.rc06.qcf.\(UUID().uuidString)"
        )
        defer { qcfExecutor.invalidate() }
        XCTAssertTrue(qcfExecutor.usesBackgroundSession)
        XCTAssertFalse(qcfExecutor.backgroundSessionUnavailable)
        XCTAssertFalse(
            qcfExecutor.shouldUseBackgroundSession(for: .qcfFont),
            "RC-06: QCF page fonts must always route through foregroundSession"
        )
        XCTAssertTrue(qcfExecutor.shouldUseBackgroundSession(for: .surahAudio))

        let fontPayload = Data("qcf-v4-page-001-bytes".utf8)
        let sourceFontURL = tempDir.appendingPathComponent("p1-source.ttf")
        try fontPayload.write(to: sourceFontURL)
        let finalFontPath = docsDir.appendingPathComponent("qcf-fonts/p1-v4.ttf").path
        let qcfSpec = DownloadSpecModel(
            taskId: "qcf:p1",
            kind: .qcfFont,
            url: sourceFontURL.absoluteString,
            partPath: finalFontPath + ".part",
            finalPath: finalFontPath,
            relativePath: "qcf-fonts/p1-v4.ttf",
            expectedBytes: UInt64(fontPayload.count),
            expectedSha256: AssetBootstrapManager.sha256Hex(of: fontPayload),
            allowCellular: true,
            metadataJson: "{}"
        )
        let qcfCommitted = expectation(description: "QCF font commits via foregroundSession")
        qcfExecutor.onFileCommitted = { spec, committedURL in
            if spec.taskId == qcfSpec.taskId && committedURL.path == finalFontPath {
                qcfCommitted.fulfill()
            }
        }
        try qcfExecutor.execute(spec: qcfSpec)
        XCTAssertEqual(
            qcfExecutor.activeSessionIsBackground(forTaskId: qcfSpec.taskId),
            false,
            "RC-06: QCF font download task must execute on foreground lane"
        )
        await fulfillment(of: [qcfCommitted], timeout: 5.0)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: finalFontPath)), fontPayload)

        // (b) Background XPC error (NSCocoaErrorDomain Code=4097) automatically marks background
        //     session unavailable and immediately re-routes the Surah transfer to foregroundSession.
        let engine2 = try UniFfiBayaanEngine.inMemory()
        let bgExecutor = BayaanDownloadExecutor(
            engine: engine2,
            documentsDirectory: docsDir,
            cachesDirectory: cachesDir,
            useBackgroundSession: true,
            backgroundSessionIdentifier: "com.bayaan.tests.rc02.bg.\(UUID().uuidString)"
        )
        defer { bgExecutor.invalidate() }

        let remoteSurahFinalPath = docsDir.appendingPathComponent("001_rec1_rw1.mp3").path
        let remoteSurahSpec = DownloadSpecModel(
            taskId: "surah:rec1:rw1:001",
            kind: .surahAudio,
            url: "https://example.invalid/001.mp3",
            partPath: remoteSurahFinalPath + ".part",
            finalPath: remoteSurahFinalPath,
            relativePath: "001_rec1_rw1.mp3",
            expectedBytes: nil,
            expectedSha256: nil,
            allowCellular: true,
            metadataJson: "{}"
        )
        try bgExecutor.execute(spec: remoteSurahSpec)
        XCTAssertEqual(bgExecutor.activeSessionIsBackground(forTaskId: remoteSurahSpec.taskId), true)

        let xpcError = NSError(
            domain: NSCocoaErrorDomain,
            code: 4097,
            userInfo: [NSLocalizedDescriptionKey: "connection to service named com.apple.nsurlsessiond was invalidated"]
        )
        bgExecutor.simulateSessionTransportErrorForTesting(taskId: remoteSurahSpec.taskId, error: xpcError)

        XCTAssertTrue(
            bgExecutor.backgroundSessionUnavailable,
            "RC-02: Background XPC 4097 must mark backgroundSessionUnavailable = true"
        )
        XCTAssertEqual(
            bgExecutor.activeSessionIsBackground(forTaskId: remoteSurahSpec.taskId),
            false,
            "RC-02: Failed background transfer must immediately fail over to foregroundSession"
        )
        XCTAssertEqual(bgExecutor.tasks[remoteSurahSpec.taskId]?.state, .downloading)
        XCTAssertEqual(bgExecutor.tasks[remoteSurahSpec.taskId]?.attempt, 1)
        XCTAssertFalse(bgExecutor.shouldUseBackgroundSession(for: .surahAudio))
        bgExecutor.cancel(taskId: remoteSurahSpec.taskId)

        // Subsequent Surah download succeeds cleanly on the foreground fallback session.
        let surahPayload = Data("fake-mp3-surah-002-payload".utf8)
        let sourceSurahURL = tempDir.appendingPathComponent("002-source.mp3")
        try surahPayload.write(to: sourceSurahURL)
        let finalSurahPath = docsDir.appendingPathComponent("002_rec1_rw1.mp3").path
        let localSurahSpec = DownloadSpecModel(
            taskId: "surah:rec1:rw1:002",
            kind: .surahAudio,
            url: sourceSurahURL.absoluteString,
            partPath: finalSurahPath + ".part",
            finalPath: finalSurahPath,
            relativePath: "002_rec1_rw1.mp3",
            expectedBytes: UInt64(surahPayload.count),
            expectedSha256: AssetBootstrapManager.sha256Hex(of: surahPayload),
            allowCellular: true,
            metadataJson: "{}"
        )
        let surahCommitted = expectation(description: "Surah audio commits via foreground fallback session")
        bgExecutor.onFileCommitted = { spec, committedURL in
            if spec.taskId == localSurahSpec.taskId && committedURL.path == finalSurahPath {
                surahCommitted.fulfill()
            }
        }
        try bgExecutor.execute(spec: localSurahSpec)
        XCTAssertEqual(bgExecutor.activeSessionIsBackground(forTaskId: localSurahSpec.taskId), false)
        await fulfillment(of: [surahCommitted], timeout: 5.0)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: finalSurahPath)), surahPayload)

        // (c) Verify BayaanAudioPlayer.postNotice surfaces download-failure error notice cleanly.
        let noticePlayer = BayaanAudioPlayer(
            engine: engine2,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        let dlFailureNotice = AudioNoticeModel(
            kind: .mushafUntrackedSurah,
            preset: .error,
            title: "Download failed",
            message: "Couldn't download this surah. Check your internet connection and try again.",
            surah: 1,
            dedupeKey: "download-failed|surah:rec1:rw1:001"
        )
        noticePlayer.postNotice(dlFailureNotice)
        XCTAssertEqual(noticePlayer.activeNotice, dlFailureNotice)
        XCTAssertEqual(noticePlayer.playbackFailureCounter, 0)
    }
}
