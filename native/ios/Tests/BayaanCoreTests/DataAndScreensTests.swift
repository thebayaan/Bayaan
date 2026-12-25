import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import CryptoKit
import Foundation
import XCTest

final class DataAndScreensTests: XCTestCase {
    @MainActor
    func testAppSettingsStorePersistsInRustUserDbWithZeroUserDefaults() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_settings_store_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let userDbPath = tempDir.appendingPathComponent("user.db").path

        do {
            let writerEngine = try UniFfiBayaanEngine(userDbPath: userDbPath)
            let store = AppSettingsStore(engine: writerEngine)

            // Default 5-tab shell parity (`hifzTabEnabled: false` matching origin/develop)
            XCTAssertFalse(store.showHifzTab)
            XCTAssertEqual(store.allReadingThemes.count, 14)
            XCTAssertEqual(store.supportedLanguageConfigs.count, 20)

            store.readingTheme = .oled
            store.accentColor = .indigo
            store.language = .ar
            store.mushafScript = .indoPak
            store.rewayah = .warsh
            store.tajweedEnabled = true
            store.playbackSpeed = 1.5
            store.lastReadPage = 42

            XCTAssertEqual(store.layoutDirection, .rightToLeft)
            XCTAssertEqual(store.formatNumber(255), "٢٥٥")
            XCTAssertNotNil(store.themeDefinition(for: .oled))
        }

        // Reopen fresh Rust engine & AppSettingsStore on same WAL UserDb
        let readerEngine = try UniFfiBayaanEngine(userDbPath: userDbPath)
        // @ai-start
        let restored = AppSettingsStore(engine: readerEngine, languageDefaults: nil)
        // @ai-end
        XCTAssertEqual(restored.readingTheme, .oled)
        XCTAssertEqual(restored.accentColor, .indigo)
        XCTAssertEqual(restored.language, .ar)
        XCTAssertEqual(restored.mushafScript, .indoPak)
        XCTAssertEqual(restored.rewayah, .warsh)
        XCTAssertTrue(restored.tajweedEnabled)
        XCTAssertEqual(restored.playbackSpeed, 1.5, accuracy: 0.001)
        XCTAssertEqual(restored.lastReadPage, 42)
        XCTAssertFalse(restored.showHifzTab)
    }

    @MainActor
    func testUserCollectionStorePersistsPlaylistsBookmarksSearchAndAdhkarInRustUserDb() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_collection_store_\(UUID().uuidString)", isDirectory: true)
        let uploadsDir = tempDir.appendingPathComponent("user-recitations", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let userDbPath = tempDir.appendingPathComponent("user.db").path
        let morningCtx = LocalTimeContext(
            nowUnixMs: 1_796_886_000_000,
            localYmd: "2026-12-10",
            localHour: 7,
            localWeekday: 5,
            tzOffsetMinutes: 0
        )

        do {
            let engine = try UniFfiBayaanEngine(userDbPath: userDbPath)
            let store = UserCollectionStore(engine: engine, uploadsDirectory: uploadsDir)

            // Flat bookmark (no folders per origin/develop)
            let kursi = VerseKey(surah: 2, ayah: 255)
            store.toggleBookmark(verseKey: kursi, pageNumber: 42, label: "Ayat al-Kursi")
            XCTAssertEqual(store.bookmarks.count, 1)

            // Playlist CRUD + Track addition
            let playlist = store.createPlaylist(name: "Night Recitations", accentHex: 0x0D9488)
            store.addTrack(
                PlaylistTrackItem(
                    surahId: 67,
                    surahName: "Al-Mulk",
                    reciterId: "alafasy",
                    reciterName: "Mishary Alafasy",
                    rewayahId: "hafs",
                    audioUrl: "https://server8.mp3quran.net/afs/067.mp3"
                ),
                toPlaylist: playlist.id
            )
            XCTAssertEqual(store.playlists.first?.items.count, 1)

            // Favorite reciters & recent searches
            store.toggleFavoriteReciter("alafasy")
            XCTAssertTrue(store.favoriteReciterIds.contains("alafasy"))
            store.addRecentSearch("Al-Kahf")
            XCTAssertEqual(store.recentSearches.first, "Al-Kahf")

            // Adhkar daily progress backed by Rust UserDb (replacing AdhkarDailyProgressStore)
            let entry1 = store.incrementAdhkarProgress(dhikrKey: "morning-adhkar:subhanallah", targetCount: 3, at: morningCtx)
            XCTAssertEqual(entry1?.count, 1)
            let entry2 = store.incrementAdhkarProgress(dhikrKey: "morning-adhkar:subhanallah", targetCount: 3, at: morningCtx)
            XCTAssertEqual(entry2?.count, 2)
            XCTAssertEqual(store.completedCount(for: "morning-adhkar:subhanallah"), 2)
        }

        // Reopen fresh engine & UserCollectionStore to prove WAL persistence
        let readerEngine = try UniFfiBayaanEngine(userDbPath: userDbPath)
        let restored = UserCollectionStore(engine: readerEngine, uploadsDirectory: uploadsDir)
        restored.loadAdhkarDailySummary(at: morningCtx)
        XCTAssertEqual(restored.bookmarks.count, 1)
        XCTAssertEqual(restored.playlists.count, 1)
        XCTAssertEqual(restored.playlists.first?.name, "Night Recitations")
        XCTAssertEqual(restored.playlists.first?.items.count, 1)
        XCTAssertTrue(restored.favoriteReciterIds.contains("alafasy"))
        XCTAssertEqual(restored.recentSearches.first, "Al-Kahf")
        XCTAssertEqual(restored.completedCount(for: "morning-adhkar:subhanallah"), 2)
    }

    @MainActor
    func testDownloadExecutorOrphanSweepStorageBreakdownAndLocalFileFetch() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_executor_\(UUID().uuidString)", isDirectory: true)
        let docsDir = tempDir.appendingPathComponent("Documents", isDirectory: true)
        let cachesDir = tempDir.appendingPathComponent("Caches", isDirectory: true)
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let engine = try UniFfiBayaanEngine.inMemory()
        let executor = BayaanDownloadExecutor(
            engine: engine,
            documentsDirectory: docsDir,
            cachesDirectory: cachesDir,
            useBackgroundSession: false
        )
        defer { executor.invalidate() }

        // Orphan sweep deletes stale .part while preserving protected system caches
        let orphanFile = docsDir.appendingPathComponent("old_surah.mp3.part")
        try Data("stale".utf8).write(to: orphanFile)
        let sentryDir = cachesDir.appendingPathComponent("io.sentry", isDirectory: true)
        try FileManager.default.createDirectory(at: sentryDir, withIntermediateDirectories: true)
        let sentryFile = sentryDir.appendingPathComponent("envelope.json")
        try Data("{}".utf8).write(to: sentryFile)
        let clearableCacheFile = cachesDir.appendingPathComponent("artwork-cache.bin")
        try Data("cached-bytes".utf8).write(to: clearableCacheFile)

        let sweepPlan = try executor.runOrphanSweep()
        XCTAssertTrue(sweepPlan.pathsToDelete.contains(where: { $0.hasSuffix("old_surah.mp3.part") }))
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sentryFile.path))

        // Storage breakdown queries Rust directly (excluding protected `io.sentry/` per M8/IR-AND-002)
        let breakdown = try executor.storageBreakdown()
        XCTAssertEqual(breakdown.cachesBytes, UInt64("cached-bytes".utf8.count))
        XCTAssertGreaterThanOrEqual(breakdown.totalBytes, UInt64("cached-bytes".utf8.count))

        // Local file download round-trip with Rust SHA-256 verification
        let sourcePayload = Data("qcf-v4-font-payload-bytes".utf8)
        let sourceFile = tempDir.appendingPathComponent("source-p001.ttf")
        try sourcePayload.write(to: sourceFile)
        let expectedSha = SHA256.hash(data: sourcePayload).map { String(format: "%02x", $0) }.joined()

        let finalPath = docsDir.appendingPathComponent("qcf-fonts/p1-v4.ttf").path
        let spec = DownloadSpecModel(
            taskId: "local-qcf-1",
            kind: .qcfFont,
            url: sourceFile.absoluteString,
            partPath: finalPath + ".part",
            finalPath: finalPath,
            relativePath: "qcf-fonts/p1-v4.ttf",
            expectedBytes: UInt64(sourcePayload.count),
            expectedSha256: expectedSha,
            allowCellular: true,
            metadataJson: "{}"
        )

        let committed = expectation(description: "Rust verifies SHA-256 and commits file")
        executor.onFileCommitted = { committedSpec, committedURL in
            if committedSpec.taskId == spec.taskId && committedURL.path == finalPath {
                committed.fulfill()
            }
        }
        try executor.execute(spec: spec)
        await fulfillment(of: [committed], timeout: 5.0)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: finalPath)), sourcePayload)
        XCTAssertFalse(FileManager.default.fileExists(atPath: spec.partPath))
    }

    @MainActor
    func testAudioSessionCoordinatorArbitratesUnifiedTransitionsAndMicCapture() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        XCTAssertEqual(coordinator.currentMode, .inactive)

        let track = AudioTrack(
            id: "main-1",
            source: .main,
            title: "Al-Fatihah",
            subtitle: "Alafasy",
            artist: "Alafasy",
            url: "https://server8.mp3quran.net/afs/001.mp3",
            durationMs: 45_000,
            surah: 1,
            ayah: 1
        )
        let playTransition = try engine.audioUnifiedLoadQueue(
            source: .main,
            tracks: [track],
            startIndex: 0,
            autoPlay: true
        )
        coordinator.applyEffects(from: playTransition)
        XCTAssertEqual(coordinator.currentMode, .playback)

        let micOn = try coordinator.setMicActive(true, engine: engine)
        XCTAssertTrue(micOn.micActive)
        XCTAssertEqual(coordinator.currentMode, .micCapture)

        let micOff = try coordinator.setMicActive(false, engine: engine)
        XCTAssertFalse(micOff.micActive)
        XCTAssertNotEqual(coordinator.currentMode, .micCapture)
    }

    func testCanonicalThemesLocalTimeContextAndShareCardPresenterSeam() throws {
        // Canonical 14 Reading Themes & 18 Accents
        XCTAssertEqual(BayaanReadingTheme.allCases.count, 14)
        XCTAssertEqual(BayaanReadingTheme.lightThemes.count, 7)
        XCTAssertEqual(BayaanReadingTheme.darkThemes.count, 7)
        XCTAssertEqual(BayaanAccentColor.allCases.count, 18)
        for (light, dark) in zip(BayaanReadingTheme.lightThemes, BayaanReadingTheme.darkThemes) {
            XCTAssertEqual(light.pairedCounterpart, dark)
            XCTAssertEqual(dark.pairedCounterpart, light)
        }

        // LocalTimeContext deterministic generation
        let utc = TimeZone(secondsFromGMT: 0)!
        let date = Date(timeIntervalSince1970: 1_796_889_600) // 2026-12-10 08:00:00 UTC
        let ctx = LocalTimeContext.now(date: date, timeZone: utc)
        XCTAssertEqual(ctx.localYmd, "2026-12-10")
        XCTAssertEqual(ctx.localHour, 8)
        XCTAssertEqual(ctx.tzOffsetMinutes, 0)

        // ShareCardPresenter seam (M2 -> M7 decoupling)
        let presenter = SystemTextShareCardPresenter()
        let req = ShareCardPresentationRequest(
            surahNumber: 2,
            surahName: "Al-Baqarah",
            ayahStart: 255,
            ayahEnd: 255,
            arabicText: "ٱللَّهُ لَا إِلَٰهَ إِلَّا هُوَ",
            translationText: "Allah - there is no deity except Him."
        )
        let formatted = presenter.formattedShareText(for: req)
        XCTAssertTrue(formatted.contains("Al-Baqarah (2:255)"))
        XCTAssertTrue(formatted.contains(req.arabicText))
    }

    @MainActor
    func testAssetBootstrapSha256VerificationAndHotReload() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("bayaan_boot_\(UUID().uuidString)", isDirectory: true)
        let src = root.appendingPathComponent("src", isDirectory: true)
        let dst = root.appendingPathComponent("dst", isDirectory: true)
        defer { try? fm.removeItem(at: root) }

        try fm.createDirectory(at: src.appendingPathComponent("locales/en", isDirectory: true), withIntermediateDirectories: true)
        let localeData = Data("{\"nav.surahs\":\"Surahs\"}".utf8)
        let localeFile = src.appendingPathComponent("locales/en/common.json")
        try localeData.write(to: localeFile)

        let manifest = AssetManifest(
            bundleVersion: 1,
            profile: "phone",
            files: [
                AssetManifestEntry(
                    path: "locales/en/common.json",
                    sha256: AssetBootstrapManager.sha256Hex(of: localeData),
                    size: UInt64(localeData.count)
                )
            ]
        )
        try JSONEncoder().encode(manifest).write(to: src.appendingPathComponent("asset-manifest.json"))

        var reloadedPath: String?
        let manager = AssetBootstrapManager()
        XCTAssertEqual(manager.destinationDirectory, AssetBootstrapManager.defaultDestinationDirectory())
        let result = await manager.bootstrap(sourceDir: src, destinationDir: dst) { path in
            reloadedPath = path
        }
        XCTAssertTrue(result.isReady)
        XCTAssertEqual(reloadedPath, dst.path)
        XCTAssertTrue(fm.fileExists(atPath: dst.appendingPathComponent("locales/en/common.json").path))
    }

    @MainActor
    func testDownloadExecutorDeallocatesWithoutCallingInvalidate() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        weak var weakExecutor: BayaanDownloadExecutor?
        do {
            let executor = BayaanDownloadExecutor(engine: engine, useBackgroundSession: false)
            weakExecutor = executor
            XCTAssertNotNil(weakExecutor)
        }
        XCTAssertNil(weakExecutor, "BayaanDownloadExecutor must not retain itself through URLSession delegate.")
    }

    @MainActor
    func testAudioPlayerUsesRustTimestampParserAndCanonicalDefaultReciter() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let settings = AppSettingsStore(engine: engine)
        XCTAssertEqual(settings.defaultReciterId, BayaanAudioPlayer.defaultReciterId)

        let surah1 = try engine.surah(number: 1)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingAudioBackend(),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        player.playSurah(surah1)

        let cdnJson = """
        {"ayahs":[
            {"ayah_number":1,"timestamp_from":0,"timestamp_to":4200},
            {"ayah_number":2,"timestamp_from":4200,"timestamp_to":8900},
            {"ayah_number":3,"timestamp_from":8900,"timestamp_to":12400},
            {"ayah_number":4,"timestamp_from":12400,"timestamp_to":16000},
            {"ayah_number":5,"timestamp_from":16000,"timestamp_to":21000},
            {"ayah_number":6,"timestamp_from":21000,"timestamp_to":25000},
            {"ayah_number":7,"timestamp_from":25000,"timestamp_to":38000}
        ]}
        """
        // The reciter's rewayah is unknown here, so verses are tracked only when all 7 have an entry.
        player.applyCdnTimestampsJson(
            rewayahId: BayaanAudioPlayer.defaultRewayahId,
            surah: 1,
            json: cdnJson,
            seekToAyah: 2
        )
        XCTAssertEqual(player.currentSurahTimestamps.count, 7)
        XCTAssertEqual(player.currentSurahTimestamps[1].timestampFromMs, 4200)
        XCTAssertEqual(player.currentSurahTimestamps[1].timestampToMs, 8900)
        XCTAssertEqual(player.currentAyahTimestamp?.ayahNumber, 2)
    }

    @MainActor
    func testRecitersViewOffMainShelfLoadPreservesFollowAlongBeforeAndAfterHydration() async throws {
        let fm = FileManager.default
        let testFileURL = URL(fileURLWithPath: #filePath)
        let iosRoot = testFileURL
            .deletingLastPathComponent() // BayaanCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // ios
        let stagedData = iosRoot.appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let recitersJson = stagedData.appendingPathComponent("data/reciters-fallback.json")
        let timestampsDb = stagedData.appendingPathComponent("databases/timestamps.db")
        try XCTSkipUnless(
            fm.fileExists(atPath: recitersJson.path) && fm.fileExists(atPath: timestampsDb.path),
            "Staged bayaan_data with reciters-fallback.json and timestamps.db required"
        )

        let tempDir = fm.temporaryDirectory
            .appendingPathComponent("bayaan_reciters_race_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let userDbPath = tempDir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine.openFast(
            stagedData.path,
            userDbPath: userDbPath,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        XCTAssertFalse(engine.isHydrated())

        // Simulate Frame-1 BrowseAllRecitersView off-main load racing ahead of hydrateBackground().
        let allPre = try await Task.detached(priority: .userInitiated) {
            try engine.searchReciters(query: nil, rewayahFilter: nil, styleFilter: nil, favoritesOnly: false)
        }.value
        XCTAssertGreaterThan(allPre.count, 100)
        let preFollowAlong = allPre.filter(\.hasFollowAlongTimestamps)
        XCTAssertGreaterThan(
            preFollowAlong.count,
            0,
            "Cold-launch catalog load before hydrateBackground must preserve Follow-Along timestamps."
        )

        // BrowseAllRecitersView Rust browseReciters filter must also preserve Follow-Along reciters.
        let browsePre = try await Task.detached(priority: .userInitiated) {
            try engine.browseReciters(
                filter: BrowseRecitersFilterModel(sortBy: .alphabetical),
                arabic: false,
                cancel: nil
            ).filter(\.hasFollowAlongTimestamps)
        }.value
        XCTAssertEqual(browsePre.count, preFollowAlong.count)

        // Now complete background hydration and re-verify Follow-Along reciters remain intact.
        let token = UniFfiBayaanEngine.makeCancellationToken()
        let report = try await Task.detached(priority: .userInitiated) {
            try engine.hydrateBackground(cancel: token)
        }.value
        XCTAssertTrue(report.timestampsLoaded)
        XCTAssertTrue(engine.isHydrated())

        let postHydration = try await Task.detached(priority: .userInitiated) {
            try engine.searchReciters(query: nil, rewayahFilter: nil, styleFilter: nil, favoritesOnly: false)
        }.value
        let postFollowAlong = postHydration.filter(\.hasFollowAlongTimestamps)
        XCTAssertEqual(postFollowAlong.count, preFollowAlong.count)
    }

    // MARK: - Wave 4 Live-FFI Parity Tests (M5 / M6 / M7)

    @MainActor
    private func openHydratedRealAssetEngine() async throws -> (engine: UniFfiBayaanEngine, stagedData: URL, tempDir: URL) {
        let fm = FileManager.default
        let iosRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // BayaanCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // ios
        let stagedData = iosRoot.appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let recitersJson = stagedData.appendingPathComponent("data/reciters-fallback.json")
        let adhkarJson = stagedData.appendingPathComponent("data/adhkar.json")
        try XCTSkipUnless(
            fm.fileExists(atPath: recitersJson.path) && fm.fileExists(atPath: adhkarJson.path),
            "Staged bayaan_data with reciters-fallback.json and adhkar.json required"
        )

        let tempDir = fm.temporaryDirectory
            .appendingPathComponent("bayaan_w4_ffi_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let userDbPath = tempDir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine.openFast(
            stagedData.path,
            userDbPath: userDbPath,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        let token = UniFfiBayaanEngine.makeCancellationToken()
        _ = try await Task.detached(priority: .userInitiated) {
            try engine.hydrateBackground(cancel: token)
        }.value
        BayaanAssetResolver.shared.registerAllAssets(additionalRoot: stagedData)
        return (engine, stagedData, tempDir)
    }

    @MainActor
    func testM5LiveFfiSearchGoldenSamplesThreeWaySurahSort224RecitersAnd12SystemPlaylists() async throws {
        let (engine, _, tempDir) = try await openHydratedRealAssetEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. 3-way Surah sort (Asc, Desc, Revelation) + 30 Juz quick-jump + 28 breakpoints.
        let all30Juz = engine.allJuzSections()
        XCTAssertEqual(all30Juz.count, 30)
        XCTAssertEqual(all30Juz.first?.startPage, 1)
        XCTAssertEqual(all30Juz.last?.startPage, 582)
        XCTAssertEqual(engine.juzDisplayName(juz: 30, arabic: false), "Juz 'Amma")
        XCTAssertEqual(engine.juzDisplayName(juz: 30, arabic: true), "جزء عمّ")

        let ascBuilt = engine.buildSurahListItems(mode: .asc, surahIdsOverride: nil, isListView: true, numColumns: 1, juzHeaders: true)
        XCTAssertEqual(ascBuilt.stickyIndices.count, 28)
        XCTAssertEqual(ascBuilt.items.count, 142) // 114 surahs + 28 juz headers
        let ascSurahs: [UInt16] = ascBuilt.items.flatMap { row -> [UInt16] in
            if case let .surahRow(ids, _, _, _) = row { return ids }
            return []
        }
        XCTAssertEqual(ascSurahs.count, 114)
        XCTAssertEqual(ascSurahs.first, 1)
        XCTAssertEqual(ascSurahs.last, 114)

        let descBuilt = engine.buildSurahListItems(mode: .desc, surahIdsOverride: nil, isListView: true, numColumns: 1, juzHeaders: true)
        XCTAssertEqual(descBuilt.stickyIndices.count, 28)
        let descSurahs: [UInt16] = descBuilt.items.flatMap { row -> [UInt16] in
            if case let .surahRow(ids, _, _, _) = row { return ids }
            return []
        }
        XCTAssertEqual(descSurahs.first, 114)
        XCTAssertEqual(descSurahs.last, 1)

        let revBuilt = engine.buildSurahListItems(mode: .revelation, surahIdsOverride: nil, isListView: true, numColumns: 1, juzHeaders: true)
        XCTAssertTrue(revBuilt.stickyIndices.isEmpty, "Revelation sort must have zero Juz headers")
        let revSurahs: [UInt16] = revBuilt.items.flatMap { row -> [UInt16] in
            if case let .surahRow(ids, _, _, _) = row { return ids }
            return []
        }
        XCTAssertEqual(revSurahs.count, 114)
        XCTAssertEqual(revSurahs.first, 96, "Al-'Alaq (96) is first in revelation order")

        // 2. Search golden samples (Surahs, Reciters, Arabic Quran text, Root search, Cancellation).
        let fatihaHits = try engine.searchSurahs(query: "fatiha", limit: 5, cancel: nil)
        XCTAssertEqual(fatihaHits.first?.surahId, 1)

        let kahfUniversal = try engine.searchUniversal(query: "kahf", cancel: nil)
        XCTAssertFalse(kahfUniversal.isQuranQuery)
        XCTAssertTrue(kahfUniversal.catalogHits.contains {
            if case let .surah(id, _) = $0 { return id == 18 }
            return false
        })

        let misharyUniversal = try engine.searchUniversal(query: "mishary", cancel: nil)
        XCTAssertTrue(misharyUniversal.catalogHits.contains {
            if case .reciter = $0 { return true }
            return false
        })

        // Arabic Quran text golden sample ("الله لا إله إلا هو الحي القيوم" -> Ayat al-Kursi 2:255)
        let kursiOutcome = try engine.searchQuranOutcome(query: "الله لا إله إلا هو الحي القيوم", cancel: nil)
        if case let .text(res, _) = kursiOutcome {
            XCTAssertTrue(
                res.hits.contains(where: { $0.verseKey == VerseKey(surah: 2, ayah: 255) }),
                "Golden Ayat al-Kursi query must return verse 2:255"
            )
        } else {
            XCTFail("Expected .text outcome for Ayat al-Kursi query, got \(kursiOutcome)")
        }
        let arabicUniversal = try engine.searchUniversal(query: "الحمد لله رب العالمين", cancel: nil)
        XCTAssertTrue(arabicUniversal.isQuranQuery)
        if case let .text(res, _) = arabicUniversal.quranOutcome {
            XCTAssertTrue(
                res.hits.contains(where: { $0.verseKey == VerseKey(surah: 1, ayah: 2) }),
                "Golden Fatiha 1:2 query must return verse 1:2"
            )
        } else {
            XCTFail("Expected .text outcome for Fatiha 1:2 query, got \(arabicUniversal.quranOutcome)")
        }

        // Cooperative cancellation check
        let cancelToken = engine.createCancellationToken()
        cancelToken.cancel()
        XCTAssertThrowsError(try engine.searchUniversal(query: "alafasy", cancel: cancelToken)) { err in
            XCTAssertEqual(err as? BayaanError, .cancelled)
        }

        // 3. Full 224+ reciters catalog & Hafs-first profile rewayat sorting.
        _ = try? engine.applyReciterMerges()
        let allReciters = try engine.listRecitersSortedByName(arabic: false)
        XCTAssertGreaterThanOrEqual(
            allReciters.count,
            224,
            "Full catalog must expose all 224+ canonical reciters"
        )
        let rankedAlafasy = try engine.rankReciters(query: "alafasy", limit: 5, cancel: nil)
        XCTAssertFalse(rankedAlafasy.isEmpty)
        if let firstReciterId = rankedAlafasy.first?.reciterId {
            let sortedStreams = try engine.sortReciterRewayatForProfile(reciterId: firstReciterId)
            XCTAssertFalse(sortedStreams.isEmpty)
        }

        // 4. All 12 curated System Playlists with playable reciter resolution.
        let playlists = engine.listSystemPlaylistsLocalized()
        XCTAssertEqual(playlists.count, 12, "Bayaan must ship exactly 12 curated System Playlists")
        for meta in playlists {
            let detail = try XCTUnwrap(engine.getSystemPlaylist(id: meta.id), "System playlist \(meta.id) must resolve")
            XCTAssertFalse(detail.surahIds.isEmpty, "System playlist \(meta.id) must contain surahs")
            let resolvedReciter = try engine.resolveReciterForSystemPlaylist(playlistId: meta.id)
            XCTAssertNotNil(resolvedReciter, "System playlist \(meta.id) must resolve a valid reciter")
        }
    }

    @MainActor
    func testM6LiveFfiTwelveHomeShelvesAnd29x134x412AdhkarWith425BundledMp3s() async throws {
        let (engine, stagedData, tempDir) = try await openHydratedRealAssetEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. All 12 `branding.js` Home shelves in exact Rust order (zero Khatmah/Reminders/Onboarding).
        let fridayMorning = LocalTimeContext(
            nowUnixMs: 1_775_809_800_000,
            localYmd: "2026-04-10",
            localHour: 8,
            localWeekday: 6,
            tzOffsetMinutes: 0
        )
        let feed = try engine.buildRichHomeFeed(
            time: fridayMorning,
            options: HomeFeedOptionsModel(sessionSeed: 123, recitersViewOpenCount: 1)
        )
        let expectedShelfIds = [
            "continue-listening",
            "new-to-quran",
            "favorites",
            "featured",
            "adhkar",
            "follow-along",
            "playlists",
            "exclusives",
            "tajweed",
            "memorization",
            "rewayat",
            "collection",
        ]
        XCTAssertEqual(feed.shelves.map(\.id), expectedShelfIds, "Home feed must emit all 12 branding.js shelves in exact order")
        XCTAssertFalse(feed.shelves.contains(where: { $0.id.contains("khatmah") || $0.id.contains("reminder") || $0.id.contains("onboarding") }))
        XCTAssertFalse(feed.heroCards.browseAllHero.titleEn.isEmpty)
        XCTAssertFalse(feed.heroCards.randomRecitationHero.labelEn.isEmpty)
        let featuredShelf = try XCTUnwrap(feed.shelves.first(where: { $0.id == "featured" }))
        XCTAssertFalse(featuredShelf.reciters.isEmpty)
        let adhkarShelf = try XCTUnwrap(feed.shelves.first(where: { $0.id == "adhkar" }))
        XCTAssertEqual(adhkarShelf.adhkarCategories.count, 13)

        let ipadLayout = engine.computeIpadShelfLayout(paneWidth: 1024)
        XCTAssertGreaterThanOrEqual(ipadLayout.numColumns, 4)
        XCTAssertGreaterThan(ipadLayout.cardWidth, 100)

        // 2. 29 Super-Categories (13 Main + 16 Other) & 58 paired dark/light illustration PNGs.
        let mainCats = try engine.adhkarBentoInterleaved(section: .main)
        let otherCats = try engine.adhkarBentoInterleaved(section: .other)
        XCTAssertEqual(mainCats.count, 13)
        XCTAssertEqual(otherCats.count, 16)
        XCTAssertEqual(mainCats.count + otherCats.count, 29)

        let illustrations = engine.adhkarAllIllustrations()
        XCTAssertEqual(illustrations.count, 29)
        let adhkarImgDir = stagedData.appendingPathComponent("adhkar-images", isDirectory: true)
        let pngFiles = try FileManager.default.contentsOfDirectory(atPath: adhkarImgDir.path).filter { $0.hasSuffix(".png") }
        XCTAssertEqual(pngFiles.count, 58, "All 29 super-categories must have paired dark+light PNG illustrations (58 files)")

        // 3. 29 super-categories, 134 sub-categories & 412 unique Adhkar items.
        let allSuperCategories = mainCats + otherCats
        XCTAssertEqual(engine.adhkarCategories().count, 29, "Engine must expose all 29 Adhkar super-categories")
        var uniqueSubCategoryIds = Set<String>()
        var uniqueDhikrIds = Set<String>()
        for sc in allSuperCategories {
            for cid in sc.categoryIds {
                uniqueSubCategoryIds.insert(cid)
            }
            for item in engine.dhikrItems(categoryId: sc.id) {
                uniqueDhikrIds.insert(item.id)
            }
        }
        XCTAssertEqual(uniqueSubCategoryIds.count, 134, "Hisnul Muslim catalog must span all 134 sub-categories")
        XCTAssertEqual(uniqueDhikrIds.count, 412, "Hisnul Muslim catalog must contain exactly 412 unique dhikr items")

        // 4. All 425 bundled MP3 files (406 regular + 19 evening = 13 overrides + 6 variant rows).
        let adhkarAudioDir = stagedData.appendingPathComponent("audio/adhkar", isDirectory: true)
        let mp3Files = try FileManager.default.contentsOfDirectory(atPath: adhkarAudioDir.path).filter { $0.hasSuffix(".mp3") }
        XCTAssertEqual(mp3Files.count, 425, "Staged bundle must ship all 425 Hisnul Muslim Adhkar MP3s")

        let audit = try engine.auditAdhkarBundledAudio()
        XCTAssertEqual(audit.totalBundledMp3s, 425)
        XCTAssertEqual(audit.regularMp3s, 406)
        XCTAssertEqual(audit.eveningMp3s, 19)
        XCTAssertEqual(audit.activeEveningOverrides, 13)
        XCTAssertEqual(audit.eveningVariantRowMp3s, 6)
        XCTAssertEqual(audit.referencedUniqueMp3s, 425)
        XCTAssertTrue(audit.dhikrWithMissingAudioFile.isEmpty)
        XCTAssertTrue(audit.unbundledReferencedFiles.isEmpty)
        XCTAssertTrue(audit.unreferencedBundledFiles.isEmpty)

        // Play-All queue & reducer parity
        let morningQueue = try engine.adhkarBuildPlayAllQueueForSuperCategory("morning-adhkar")
        XCTAssertGreaterThan(morningQueue.playableCount, 0)
        let eveningQueue = try engine.adhkarBuildPlayAllQueueForSuperCategory("evening-adhkar")
        XCTAssertGreaterThan(eveningQueue.playableCount, 0)
    }

    @MainActor
    func testM7LiveFfiFlatBookmarksFiveHighlightsMultiVerseNotesPlaylistReorderUploadsAndShareCard1080Png() async throws {
        let (engine, _, tempDir) = try await openHydratedRealAssetEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let uploadsDir = tempDir.appendingPathComponent("user-recitations", isDirectory: true)
        let store = UserCollectionStore(engine: engine, uploadsDirectory: uploadsDir)

        // 1. Flat bookmarks (zero folders).
        let inserted = try engine.addFlatBookmark(FlatBookmarkModel(
            id: "bm_kursi",
            verseKey: "2:255",
            surahNumber: 2,
            ayahNumber: 255,
            pageNumber: 42,
            label: "Ayat al-Kursi",
            rewayahId: .hafs,
            createdAtMs: 1_000,
            updatedAtMs: 1_000
        ))
        XCTAssertTrue(inserted)
        XCTAssertTrue(try engine.isFlatBookmarked(anchor: "2:255"))
        XCTAssertEqual(try engine.listFlatBookmarks().count, 1)

        // 2. All 5 canonical highlight colors (yellow, green, blue, orange, purple).
        let allFiveColors: [(UInt16, HighlightColorKind)] = [
            (1, .yellow),
            (2, .green),
            (3, .blue),
            (4, .orange),
            (5, .purple),
        ]
        for (idx, (ayah, color)) in allFiveColors.enumerated() {
            let saved = try engine.upsertAnnotatedHighlight(AnnotatedHighlightModel(
                id: "hl_1_\(ayah)",
                verseKey: "1:\(ayah)",
                surahNumber: 1,
                ayahNumber: ayah,
                color: color,
                pageNumber: 1,
                rewayahId: .hafs,
                createdAtMs: Int64(2_000 + idx),
                updatedAtMs: Int64(2_000 + idx)
            ))
            XCTAssertEqual(saved.color, color)
        }
        let highlights = try engine.listAnnotatedHighlights()
        XCTAssertEqual(highlights.count, 5)
        XCTAssertEqual(Set(highlights.map(\.color)), Set(allFiveColors.map(\.1)))

        // 3. Multi-verse notes spanning 2:255..2:256.
        try engine.addMultiVerseNote(MultiVerseNoteModel(
            id: "note_kursi_pair",
            verseKey: "2:255",
            surahNumber: 2,
            ayahNumber: 255,
            content: "Tawhid and no compulsion in religion",
            verseKeys: ["2:255", "2:256"],
            tags: ["tawhid"],
            rewayahId: .hafs,
            createdAtMs: 3_000,
            updatedAtMs: 3_000
        ))
        XCTAssertEqual(try engine.multiVerseNotesCountForVerse(anchor: "2:255"), 1)
        XCTAssertEqual(try engine.multiVerseNotesCountForVerse(anchor: "2:256"), 1)
        XCTAssertTrue(try engine.updateNoteContent(id: "note_kursi_pair", content: "Updated reflection", updatedAtMs: 3_500))
        XCTAssertEqual(try engine.getMultiVerseNote(id: "note_kursi_pair")?.content, "Updated reflection")

        // 4. Playlist creation, track dedup, and live track reorder.
        let colorHex = engine.pickNextPlaylistColor(existingColors: [])
        try engine.createPlaylist(UserPlaylistRecord(
            id: "pl_w4",
            name: "Night Study",
            color: colorHex,
            createdAtMs: 4_000,
            updatedAtMs: 4_000
        ))
        let t1 = PlaylistTrackRecord(
            id: "trk_1", playlistId: "pl_w4", surahNumber: 67, reciterId: "mishary-rashid-alafasy",
            rewayatId: "hafs", userRecitationId: nil, orderIndex: 0, addedAtMs: 4_100
        )
        let t2 = PlaylistTrackRecord(
            id: "trk_2", playlistId: "pl_w4", surahNumber: 36, reciterId: "mishary-rashid-alafasy",
            rewayatId: "hafs", userRecitationId: nil, orderIndex: 1, addedAtMs: 4_200
        )
        XCTAssertTrue(try engine.addPlaylistTrackDedup(t1, nowMs: 4_100))
        XCTAssertFalse(try engine.addPlaylistTrackDedup(t1, nowMs: 4_150), "Duplicate playlist track must be deduplicated")
        XCTAssertTrue(try engine.addPlaylistTrackDedup(t2, nowMs: 4_200))
        try engine.reorderPlaylistItems(playlistId: "pl_w4", orderedItemIds: ["trk_2", "trk_1"], updatedAtMs: 4_300)
        let reordered = try engine.listPlaylistTracks(playlistId: "pl_w4")
        XCTAssertEqual(reordered.map(\.id), ["trk_2", "trk_1"])

        // 5. Upload-isolated loved surahs & Uploads CRUD/Organize.
        let sampleAudio = tempDir.appendingPathComponent("test_upload.mp3")
        try Data("ID3-sample-audio-bytes".utf8).write(to: sampleAudio)
        let imported = try store.importAudioFile(from: sampleAudio, title: "Surah Al-Mulk Custom")
        XCTAssertEqual(store.uploads.count, 1)
        let organized = try engine.organizeUserUpload(
            uploadId: imported.id,
            update: UserUploadOrganizeUpdateModel(
                uploadType: .set(.surah),
                title: .set("Al-Mulk Studio"),
                reciterId: .set("mishary-rashid-alafasy"),
                surahNumber: .set(67)
            ),
            nowMs: 5_000
        )
        XCTAssertEqual(organized?.title, "Al-Mulk Studio")
        XCTAssertEqual(organized?.surahNumber, 67)

        XCTAssertTrue(try engine.toggleLovedRecitation(
            surahNumber: 67, reciterId: "mishary-rashid-alafasy", rewayatId: "hafs", userRecitationId: nil, nowMs: 5_100
        ))
        XCTAssertFalse(try engine.isLovedRecitation(
            surahNumber: 67, reciterId: "mishary-rashid-alafasy", rewayatId: "hafs", userRecitationId: imported.id
        ), "Catalog loved recitation must stay strictly isolated from user upload loved state")

        // 6. 2-Theme Dynamic-Height 1080px Share Card Studio PNG render (`#f4f3ec` light / `#050b10` dark).
        let verseKey = VerseKey(surah: 2, ayah: 255)
        let arabicText = (try? engine.verseShareText(rewayah: .hafs, verseKey: verseKey))
            ?? (try? engine.verseArabicText(rewayah: .hafs, verseKey: verseKey))
            ?? "ٱللَّهُ لَا إِلَٰهَ إِلَّا هُوَ ٱلْحَىُّ ٱلْقَيُّومُ"
        let studioInput = StudioShareCardInput(
            verses: [
                StudioVerseEntryModel(
                    surahNumber: 2,
                    verseKey: "2:255",
                    text: arabicText,
                    basmallahText: nil
                )
            ],
            rewayah: .hafs,
            translation: "Allah — there is no deity except Him, the Ever-Living, the Sustainer of all existence.",
            verseRefText: "Al-Baqarah 2:255"
        )
        let renderer = StudioShareCardRenderer(engine: engine)
        let lightResult = try XCTUnwrap(renderer.renderPlanAndCGImage(
            input: studioInput,
            options: StudioShareCardRenderOptions(
                canvasWidth: 1080,
                isDarkMode: false,
                showBasmallah: true,
                showWatermark: true
            )
        ))
        XCTAssertEqual(lightResult.image.width, 1080)
        XCTAssertGreaterThan(lightResult.image.height, 400)
        XCTAssertEqual(lightResult.plan.colors.backgroundHex.lowercased(), "#f4f3ec")
        let lightPng = try XCTUnwrap(ShareCardRenderer.encodePNG(lightResult.image))
        XCTAssertEqual([UInt8](lightPng.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

        let darkResult = try XCTUnwrap(renderer.renderPlanAndCGImage(
            input: studioInput,
            options: StudioShareCardRenderOptions(
                canvasWidth: 1080,
                isDarkMode: true,
                showBasmallah: false,
                showWatermark: true
            )
        ))
        XCTAssertEqual(darkResult.image.width, 1080)
        XCTAssertEqual(darkResult.plan.colors.backgroundHex.lowercased(), "#050b10")
        let darkPng = try XCTUnwrap(ShareCardRenderer.encodePNG(darkResult.image))
        XCTAssertNotEqual(lightPng, darkPng, "Light and Dark Share Card PNGs must render distinct palettes")
    }

    // MARK: - R3 Regression Tests (M5 / M6 / M7)

    private func bundledBayaanDataDir(filePath: StaticString = #filePath) throws -> URL {
        let testFile = URL(fileURLWithPath: "\(filePath)")
        let iosDir = testFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let dataDir = iosDir
            .appendingPathComponent("BayaanApp", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("bayaan_data", isDirectory: true)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: dataDir.appendingPathComponent("data/adhkar.json").path),
            "Expected bundled bayaan_data at \(dataDir.path)"
        )
        return dataDir
    }

    private func openHydratedTestEngine(prefix: String) throws -> (UniFfiBayaanEngine, URL) {
        let dataDir = try bundledBayaanDataDir()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)
        return (engine, tempDir)
    }

    @MainActor
    func testR3ReciterDetailDeepLinkUploadsPrefRewayahSlugAndStartPosition() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_r3_reciter_dl")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Find a real multi-rewayah reciter having both Hafs and Warsh streams.
        let allReciters = try engine.browseReciters(
            filter: BrowseRecitersFilterModel(),
            arabic: false,
            cancel: nil
        )
        let multiRewayah = try XCTUnwrap(
            allReciters.first(where: { rec in
                rec.rewayat.contains(where: { $0.mushafRewayah == .hafs })
                    && rec.rewayat.contains(where: { $0.mushafRewayah == .warsh })
            }),
            "Catalog must contain at least one reciter with both Hafs and Warsh streams"
        )
        let sorted = try engine.sortReciterRewayatForProfile(reciterId: multiRewayah.id)
        XCTAssertGreaterThanOrEqual(sorted.count, 2)

        // @ai-start
        // 1. `"uploads"`, saved by earlier versions, is no preference: the first rewayah opens, as in RN.
        let uploadsTab = ReciterDetailView.resolveInitialTabIndex(
            sortedRewayat: sorted,
            initialRewayatId: nil,
            deepLinkSurahId: nil,
            savedPreference: "uploads",
            engine: engine
        )
        XCTAssertEqual(uploadsTab, 1, "A profile must not reopen on My Uploads")
        // @ai-end

        // 2. With `?t=45` recitation deep link (`deepLinkSurahId = 1`), saved `"uploads"` MUST be overridden!
        let deepLinkOverrideTab = ReciterDetailView.resolveInitialTabIndex(
            sortedRewayat: sorted,
            initialRewayatId: nil,
            deepLinkSurahId: 1,
            savedPreference: "uploads",
            engine: engine
        )
        XCTAssertGreaterThanOrEqual(
            deepLinkOverrideTab,
            1,
            "Recitation deep link with saved 'uploads' preference must select a valid rewayah stream tab (never tab 0)"
        )

        // 3. `?rewayah=warsh` (canonical slug, NOT UUID!) matches the Warsh stream even when saved pref is `"uploads"`.
        let warshSlugTab = ReciterDetailView.resolveInitialTabIndex(
            sortedRewayat: sorted,
            initialRewayatId: "warsh",
            deepLinkSurahId: 1,
            savedPreference: "uploads",
            engine: engine
        )
        XCTAssertGreaterThanOrEqual(warshSlugTab, 1)
        XCTAssertEqual(
            sorted[warshSlugTab - 1].mushafRewayah,
            .warsh,
            "?rewayah=warsh slug must resolve to the reciter's Warsh stream"
        )

        // 4. Exact UUID `?rewayah=<uuid>` also resolves to the exact stream.
        let warshStream = try XCTUnwrap(sorted.first(where: { $0.mushafRewayah == .warsh }))
        let warshUuidTab = ReciterDetailView.resolveInitialTabIndex(
            sortedRewayat: sorted,
            initialRewayatId: warshStream.id,
            deepLinkSurahId: 1,
            savedPreference: "uploads",
            engine: engine
        )
        XCTAssertEqual(sorted[warshUuidTab - 1].id, warshStream.id)

        // 5. Verify BayaanDeepLinkRouter parses `?t=45&rewayah=warsh` via Rust & BayaanAudioPlayer forwards startPositionMs.
        let parsed = BayaanDeepLinkRouter.parse(
            URL(string: "bayaan://reciter/yaser-salamah/1?t=45&rewayah=warsh")!,
            engine: engine
        )
        XCTAssertEqual(
            parsed,
            .reciter(slug: "yaser-salamah", surah: 1, rewayah: "warsh", timestampSec: 45)
        )

        let backend = RecordingAudioBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)
        let track = AudioTrack(
            id: "\(multiRewayah.id)-\(warshStream.id)-1",
            source: .main,
            title: "Al-Fatihah",
            subtitle: multiRewayah.name,
            artist: multiRewayah.name,
            url: "https://server8.mp3quran.net/afs/001.mp3",
            surah: 1,
            reciterId: multiRewayah.id,
            rewayahId: warshStream.id
        )
        player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true, startPositionMs: 45_000)
        let loadedStartPos: UInt64? = backend.effects.compactMap { effect in
            if case let .loadAndPlay(_, _, startPos, _) = effect { return startPos }
            return nil
        }.last
        XCTAssertEqual(loadedStartPos, 45_000, "Reciter deep link ?t=45 must load with startPositionMs == 45_000")
    }

    @MainActor
    func testR3AdhkarPlaybackCoordinatorPausedSkipAndLoadingInterruption() async throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_r3_adhkar_coord")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let backend = RecordingAudioBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)
        let coordinator = AdhkarPlaybackCoordinator()
        coordinator.bindGlobalPlayer(player, engine: engine)

        // 1. Start Play-All on morning-adhkar -> session enters `.loading`.
        coordinator.pressPlayAll(listId: "morning-adhkar", engine: engine, player: player)
        XCTAssertEqual(coordinator.session?.status, .loading)
        XCTAssertEqual(player.activeChannel, .adhkar)

        // 2. Competing Main audio starts while Adhkar is still `.loading` -> MUST pause Adhkar (never trap in `.loading`).
        let quranTrack = AudioTrack(
            id: "main-1",
            source: .main,
            title: "Al-Fatihah",
            subtitle: "Mishary",
            artist: "Mishary",
            url: "https://server8.mp3quran.net/afs/001.mp3",
            surah: 1
        )
        player.loadQueue(source: .main, tracks: [quranTrack], startIndex: 0, autoPlay: true)
        XCTAssertEqual(player.activeChannel, .main)
        XCTAssertEqual(
            coordinator.session?.status,
            .paused,
            "Competing audio focus during .loading must pause Adhkar session"
        )

        // 3. External pause/interruption arriving during `.loading` -> MUST transition `.loading -> .paused`.
        coordinator.stop(engine: engine, player: player)
        coordinator.pressPlayAll(listId: "morning-adhkar", engine: engine, player: player)
        XCTAssertEqual(coordinator.session?.status, .loading)
        player.dispatch(.pause)
        XCTAssertEqual(
            coordinator.session?.status,
            .paused,
            "External pause arriving during .loading must transition Adhkar session to .paused"
        )

        // 4. Paused Lock-Screen Next skip MUST advance track AND schedule `.play` so UI never deadlocks in `.loading`.
        let initialDhikrId = try XCTUnwrap(coordinator.currentItem?.dhikrId)
        backend.effects.removeAll()
        player.dispatch(.skipNext)
        // Wait for the token-guarded @MainActor resume task to run after LoadPaused.
        try await Task.sleep(nanoseconds: 80_000_000)

        let skippedDhikrId = try XCTUnwrap(coordinator.currentItem?.dhikrId)
        XCTAssertNotEqual(skippedDhikrId, initialDhikrId, "Lock-Screen Next must advance to the next dhikr")
        let didResumeAfterPausedSkip = backend.effects.contains(where: { effect in
            if case .resume(source: .adhkar) = effect { return true }
            if case .loadAndPlay(source: .adhkar, _, _, _) = effect { return true }
            return false
        })
        XCTAssertTrue(
            didResumeAfterPausedSkip,
            "Paused Lock-Screen Next skip must dispatch .play on .adhkar instead of deadlocking in .loading"
        )
        XCTAssertNotEqual(
            player.currentPlaybackStatus,
            .paused,
            "Player must no longer remain stuck in .paused after Lock-Screen Next resume"
        )
    }

    @MainActor
    func testR3VerseStudyStoreSupportsMultipleIndependentNotesPerVerse() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_r3_multi_notes")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let verse = VerseKey(surah: 2, ayah: 255)
        let store = VerseStudyStore(
            initialVerseKey: verse,
            rewayah: .hafs,
            engine: engine
        )

        // Create two independent notes on the same verse.
        store.noteDraft = "First independent tafseer reflection"
        let first = try XCTUnwrap(store.saveNote(createNew: true))
        XCTAssertEqual(store.verseNotes.count, 1)

        store.noteDraft = "Second independent memorization note"
        let second = try XCTUnwrap(store.saveNote(createNew: true))
        XCTAssertNotEqual(first.id, second.id, "Each 'Add Note' save must mint a distinct note ID")
        XCTAssertEqual(store.verseNotes.count, 2)

        let persisted = try engine.multiVerseNotesForVerse(anchor: "2:255")
        XCTAssertEqual(persisted.count, 2, "UserDb must store both independent notes for 2:255")
        XCTAssertTrue(persisted.contains(where: { $0.id == first.id && $0.content == "First independent tafseer reflection" }))
        XCTAssertTrue(persisted.contains(where: { $0.id == second.id && $0.content == "Second independent memorization note" }))

        // Editing the first note updates ONLY the first note without overwriting the second.
        store.activeNoteId = first.id
        store.noteDraft = "Updated first reflection"
        _ = store.saveNote(createNew: false)
        let afterEdit = try engine.multiVerseNotesForVerse(anchor: "2:255")
        XCTAssertEqual(afterEdit.count, 2)
        XCTAssertTrue(afterEdit.contains(where: { $0.id == first.id && $0.content == "Updated first reflection" }))
        XCTAssertTrue(afterEdit.contains(where: { $0.id == second.id && $0.content == "Second independent memorization note" }))

        // Deleting the first note leaves the second note intact.
        store.deleteNote(id: first.id)
        XCTAssertEqual(store.verseNotes.count, 1)
        XCTAssertEqual(store.verseNotes.first?.id, second.id)
    }

    @MainActor
    func testR3ShareAsTextInputNeverDoublesCitationForHafsOrWarsh() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_r3_share_text")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let hafsInput = StudioShareCardInput(
            verses: [StudioVerseEntryModel(surahNumber: 2, verseKey: "2:3", text: "ٱلَّذِينَ يُؤْمِنُونَ بِٱلْغَيْبِ", basmallahText: nil)],
            rewayah: .hafs,
            verseRefText: "Al-Baqarah 2:3",
            linkRefText: "Al-Baqarah 2:3"
        )
        let hafsText = engine.shareFormatAsTextMessage(
            verseTexts: hafsInput.verses.map(\.text),
            translation: hafsInput.translation,
            verseRef: hafsInput.verseRefText,
            rewayahSlug: hafsInput.rewayah.rawValue,
            rewayahShortLabel: hafsInput.rewayahShortLabel
        )
        XCTAssertTrue(hafsText.hasSuffix("-- Quran Al-Baqarah 2:3"), "Expected single Hafs citation, got: \(hafsText)")
        XCTAssertFalse(hafsText.contains("Quran Quran"))

        let warshInput = StudioShareCardInput(
            verses: [StudioVerseEntryModel(surahNumber: 2, verseKey: "2:3", text: "ٱلَّذِينَ يُومِنُونَ بِٱلْغَيْبِ", basmallahText: nil)],
            rewayah: .warsh,
            verseRefText: "Al-Baqarah 2:3",
            linkRefText: "Al-Baqarah 2:3"
        )
        let warshText = engine.shareFormatAsTextMessage(
            verseTexts: warshInput.verses.map(\.text),
            translation: warshInput.translation,
            verseRef: warshInput.verseRefText,
            rewayahSlug: warshInput.rewayah.rawValue,
            rewayahShortLabel: warshInput.rewayahShortLabel
        )
        XCTAssertTrue(warshText.hasSuffix("-- Quran Al-Baqarah 2:3 · Warsh"), "Expected single Warsh citation, got: \(warshText)")
        XCTAssertFalse(warshText.contains("Quran Quran"))
        XCTAssertFalse(warshText.contains("· Warsh · Warsh"))

        // Legacy ShareCardContent bridge also passes raw verseRefText and never doubles citations.
        let legacyInput = StudioShareCardInput(
            from: ShareCardContent(
                surahNumber: 2,
                surahName: "Al-Baqarah",
                ayahStart: 3,
                ayahEnd: 3,
                arabicText: "ٱلَّذِينَ يُومِنُونَ بِٱلْغَيْبِ",
                translations: []
            ),
            rewayah: .warsh
        )
        XCTAssertEqual(legacyInput.verseRefText, "Al-Baqarah 2:3")
        let legacyText = engine.shareFormatAsTextMessage(
            verseTexts: legacyInput.verses.map(\.text),
            translation: legacyInput.translation,
            verseRef: legacyInput.verseRefText,
            rewayahSlug: legacyInput.rewayah.rawValue,
            rewayahShortLabel: legacyInput.rewayahShortLabel
        )
        XCTAssertTrue(legacyText.hasSuffix("-- Quran Al-Baqarah 2:3 · Warsh"))
    }

    @MainActor
    func testR3CustomReciterDisplayNamesResolvedInPlaylistsAndLoved() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_r3_custom_reciter")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = UserCollectionStore(engine: engine)
        let customId = "custom-1765000000-r3imam"
        let customName = "Sheikh Local Imam"
        try engine.upsertCustomReciter(CustomReciterRecord(
            id: customId,
            name: customName,
            createdAtMs: 1_000
        ))

        let uploadId = "upload-r3-custom-1"
        try engine.upsertUserUpload(UserUploadRecord(
            id: uploadId,
            localPath: "user-recitations/local_kahf.mp3",
            originalFilename: "local_kahf.mp3",
            title: "Friday Al-Kahf Recording",
            reciterId: nil,
            customReciterId: customId,
            surahNumber: 18,
            uploadType: .surah,
            createdAtMs: 1_100,
            updatedAtMs: 1_100
        ))

        // Love the custom-reciter upload and add it to a playlist.
        XCTAssertTrue(try engine.toggleLovedRecitation(
            surahNumber: 18,
            reciterId: customId,
            rewayatId: "",
            userRecitationId: uploadId,
            nowMs: 1_200
        ))
        try engine.createPlaylist(UserPlaylistRecord(
            id: "pl-custom-r3",
            name: "Local Recordings",
            color: "#6366F1",
            createdAtMs: 1_300,
            updatedAtMs: 1_300
        ))
        _ = try engine.addPlaylistTrackDedup(
            PlaylistTrackRecord(
                id: "pt-custom-r3",
                playlistId: "pl-custom-r3",
                surahNumber: 18,
                reciterId: customId,
                rewayatId: "",
                userRecitationId: uploadId,
                orderIndex: 0,
                addedAtMs: 1_400
            ),
            nowMs: 1_400
        )

        store.refreshFromEngine()

        let loved = try XCTUnwrap(store.lovedTracks.first(where: { $0.userRecitationId == uploadId }))
        XCTAssertEqual(loved.reciterName, customName, "Loved upload must display human custom reciter name, never raw 'custom-...' ID")
        XCTAssertFalse(loved.reciterName.hasPrefix("custom-"))
        XCTAssertEqual(loved.surahName, "Friday Al-Kahf Recording")

        let playlist = try XCTUnwrap(store.playlists.first(where: { $0.id == "pl-custom-r3" }))
        let track = try XCTUnwrap(playlist.items.first)
        XCTAssertEqual(track.reciterName, customName, "Playlist upload must display human custom reciter name, never raw 'custom-...' ID")
        XCTAssertFalse(track.reciterName.hasPrefix("custom-"))
        XCTAssertEqual(track.surahName, "Friday Al-Kahf Recording")
    }

    @MainActor
    func testR4ShareStudioResolvesAllFourMushafScriptsAcrossReaderStoreAndVerseActionsSheet() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_r4_share_scripts")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let player = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingAudioBackend(),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        let verse = VerseKey(surah: 2, ayah: 2)

        // 1. Canonical renderer -> settingsScript preserves all 4 scripts without collapsing .indoPak.
        XCTAssertEqual(MushafRenderer.dkV1.settingsScript, .madani1405)
        XCTAssertEqual(MushafRenderer.dkV2.settingsScript, .madani1421)
        XCTAssertEqual(MushafRenderer.dkIndopak.settingsScript, .indoPak)
        XCTAssertEqual(MushafRenderer.qcfV2.settingsScript, .qcfV2)

        // 2. Fresh untouched DB defaults to Madani 1405 (`dk_v1` -> `DigitalKhattQuranicV1.otf`)
        //    both in VerseActionsSheetView (mushafScript == nil) and AppSettingsStore.
        let freshSheet = VerseActionsSheetView(
            verseKey: verse,
            engine: engine,
            player: player,
            rewayah: .hafs,
            mushafScript: nil
        )
        XCTAssertEqual(freshSheet.effectiveMushafScript, .madani1405)
        XCTAssertEqual(freshSheet.resolvedShareCardFontFilename, "DigitalKhattQuranicV1.otf")

        let appSettings = AppSettingsStore(engine: engine)
        XCTAssertEqual(appSettings.mushafScript, .madani1405)

        // 3. Round-trip all 4 renderers through MushafReaderStore -> UserDb -> VerseActionsSheetView.
        let readerStore = MushafReaderStore(
            engine: engine,
            player: player,
            initialPage: 2,
            initialScript: appSettings.mushafScript,
            initialRewayah: .hafs
        )

        let hafsCases: [(MushafRenderer, MushafScript, String)] = [
            (.dkV1, .madani1405, "DigitalKhattQuranicV1.otf"),
            (.dkV2, .madani1421, "DigitalKhattFont.otf"),
            (.qcfV2, .qcfV2, "DigitalKhattFont.otf"),
            (.dkIndopak, .indoPak, "DigitalKhattIndoPak.otf"),
        ]

        for (renderer, expectedScript, expectedFont) in hafsCases {
            XCTAssertTrue(readerStore.setRenderer(renderer))
            XCTAssertEqual(readerStore.renderer, renderer)
            XCTAssertEqual(readerStore.activeSettingsScript, expectedScript)
            XCTAssertEqual(try engine.getAppSettings().mushafScript, expectedScript)

            let explicitSheet = VerseActionsSheetView(
                verseKey: verse,
                engine: engine,
                player: player,
                rewayah: .hafs,
                mushafScript: readerStore.renderer.settingsScript
            )
            XCTAssertEqual(explicitSheet.effectiveMushafScript, expectedScript)
            XCTAssertEqual(explicitSheet.resolvedShareCardFontFilename, expectedFont)

            let persistedFallbackSheet = VerseActionsSheetView(
                verseKey: verse,
                engine: engine,
                player: player,
                rewayah: .hafs,
                mushafScript: nil
            )
            XCTAssertEqual(persistedFallbackSheet.effectiveMushafScript, expectedScript)
            XCTAssertEqual(persistedFallbackSheet.resolvedShareCardFontFilename, expectedFont)
        }

        // IndoPak set via `setScriptOption(.indoPak)` must also preserve `.indoPak` in UserDb
        // while keeping 604p layout lookup `readerStore.script == .madani1421`.
        readerStore.setScriptOption(.madani1405)
        readerStore.setScriptOption(.indoPak)
        XCTAssertEqual(readerStore.renderer, .dkIndopak)
        XCTAssertEqual(readerStore.script, .madani1421)
        XCTAssertEqual(readerStore.activeSettingsScript, .indoPak)
        XCTAssertEqual(try engine.getAppSettings().mushafScript, .indoPak)

        // 4. Non-Hafs (Warsh) + IndoPak must resolve to DK V2 (`DigitalKhattFont.otf`)
        //    and switching MushafReaderStore to Warsh auto-gates `dkIndopak -> dkV2`.
        let warshIndoPakSheet = VerseActionsSheetView(
            verseKey: verse,
            engine: engine,
            player: player,
            rewayah: .warsh,
            mushafScript: .indoPak
        )
        XCTAssertEqual(warshIndoPakSheet.effectiveMushafScript, .indoPak)
        XCTAssertEqual(warshIndoPakSheet.resolvedShareCardFontFilename, "DigitalKhattFont.otf")

        readerStore.setRewayah(.warsh)
        XCTAssertEqual(readerStore.renderer, .dkV2)
        XCTAssertEqual(readerStore.activeSettingsScript, .madani1421)
        XCTAssertEqual(try engine.getAppSettings().mushafScript, .madani1421)
        let warshAfterGateSheet = VerseActionsSheetView(
            verseKey: verse,
            engine: engine,
            player: player,
            rewayah: readerStore.rewayah,
            mushafScript: readerStore.renderer.settingsScript
        )
        XCTAssertEqual(warshAfterGateSheet.resolvedShareCardFontFilename, "DigitalKhattFont.otf")
    }

    @MainActor
    func testR4VerseStudyStoreNonHafsRewayahAndSplitVerseHighlightPersistenceAndRemoval() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_r4_warsh_highlights")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let anchorVerse = VerseKey(surah: 2, ayah: 2)
        let splitAnchors = ["2:2:1", "2:2:3"]

        let warshStore = VerseStudyStore(
            initialVerseKey: anchorVerse,
            rewayah: .warsh,
            unitKeys: splitAnchors,
            hafsKeys: [anchorVerse],
            engine: engine
        )

        // Persist a highlight across split-verse `"S:A:W"` anchors under `.warsh`.
        warshStore.setHighlightColor("blue", pageNumber: 2)
        let active = try XCTUnwrap(warshStore.activeHighlight)
        XCTAssertFalse(active.colorHex.isEmpty)

        let persisted = try engine.annotatedHighlightsForSurah(2)
        for anchor in splitAnchors {
            let record = try XCTUnwrap(
                persisted.first(where: { $0.verseKey == anchor }),
                "Expected persisted annotated highlight for split anchor \(anchor)"
            )
            XCTAssertEqual(record.rewayahId, .warsh)
            XCTAssertEqual(record.color, .blue)
            XCTAssertEqual(record.pageNumber, 2)
            XCTAssertEqual(record.surahNumber, 2)
            XCTAssertEqual(record.ayahNumber, 2)
        }

        // Rehydrating a fresh VerseStudyStore for the same non-Hafs split anchors restores it.
        let reloadedStore = VerseStudyStore(
            initialVerseKey: anchorVerse,
            rewayah: .warsh,
            unitKeys: splitAnchors,
            hafsKeys: [anchorVerse],
            engine: engine
        )
        reloadedStore.loadForVerse()
        XCTAssertNotNil(reloadedStore.activeHighlight)
        XCTAssertEqual(reloadedStore.activeHighlight?.colorHex, active.colorHex)

        // Removing the highlight clears both split `"S:A:W"` anchors cleanly from UserDb.
        reloadedStore.clearHighlight()
        XCTAssertNil(reloadedStore.activeHighlight)
        let afterClear = try engine.annotatedHighlightsForSurah(2)
        for anchor in splitAnchors {
            XCTAssertFalse(
                afterClear.contains(where: { $0.verseKey == anchor }),
                "Expected split anchor \(anchor) to be deleted after clearHighlight()"
            )
        }
    }

    // MARK: - M8 & M9 Live-FFI Parity Suites (Wave 4A)

    @MainActor
    func testM8SettingsI18nStorageCatalogsThemesCreditsChangelogAndWhatsNewLiveFFI() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_m8_live_ffi")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. i18n Parity: 1,786 EN / 1,966 AR keys + RTL + digit localization & Latin letter-spacing.
        let parityReports = try engine.auditBundledEnArParity()
        XCTAssertEqual(parityReports.count, 8, "Expected all 8 canonical i18n namespaces")
        XCTAssertEqual(parityReports.reduce(0) { $0 + $1.enKeyCount }, 1786)
        XCTAssertEqual(parityReports.reduce(0) { $0 + $1.arKeyCount }, 1966)
        XCTAssertTrue(parityReports.allSatisfy(\.isClean), "EN/AR i18n parity audit must have 0 errors")
        XCTAssertEqual(engine.shippedIosLanguages(), [.en, .ar])

        let settingsStore = AppSettingsStore(engine: engine)
        settingsStore.applyLanguagePreference("ar")
        XCTAssertEqual(settingsStore.language, .ar)
        XCTAssertTrue(engine.isCurrentLanguageRTL())
        XCTAssertEqual(engine.latinLetterSpacing(language: .ar, value: 1.2), 0)
        let localizedDigits = engine.localizeDigits(language: .ar, text: "2026")
        XCTAssertEqual(localizedDigits, "٢٠٢٦")
        let preservedLatin = engine.translateWithLocalized(
            key: "settings:credits.items.contributors",
            params: [TranslationParam(key: "appName", value: "Bayaan 4.0")],
            localizeDigits: false
        )
        XCTAssertTrue(preservedLatin.contains("4.0"))

        settingsStore.applyLanguagePreference("en")
        XCTAssertEqual(settingsStore.language, .en)
        XCTAssertFalse(engine.isCurrentLanguageRTL())
        XCTAssertEqual(engine.latinLetterSpacing(language: .en, value: 1.2), 1.2, accuracy: 0.001)

        let sysPref = engine.resolveLanguagePreference(
            storedPreference: "system",
            deviceLocaleTags: ["ar-SA", "en-US"],
            shippedOnly: true
        )
        XCTAssertEqual(sysPref.resolvedLanguage, .ar)
        XCTAssertTrue(sysPref.isRTL)

        // 2. 5-segment Storage Breakdown + IR-AND-002 `bayaan_data` exclusion + 6 protected caches.
        let categories = engine.storageCategories()
        XCTAssertEqual(categories.count, 5)
        XCTAssertEqual(
            Set(categories.map(\.id)),
            [.otherApps, .downloads, .uploads, .cache, .free]
        )
        let protectedCaches = engine.storageProtectedCacheExclusions()
        XCTAssertEqual(
            protectedCaches,
            ["com.apple.nsurlsessiond", "io.sentry", "sentry", "bayaan-car", "code_cache", "androidx.work"]
        )
        let clearKeys = engine.storageClearPlayerCacheKeys()
        XCTAssertEqual(clearKeys.count, 5)
        XCTAssertTrue(clearKeys.contains("bayaan.mainPlayerSession.v1"))

        let storageRoot = tempDir.appendingPathComponent("storage_ir_and_002", isDirectory: true)
        let docsDir = storageRoot.appendingPathComponent("Documents", isDirectory: true)
        let cachesDir = storageRoot.appendingPathComponent("Caches", isDirectory: true)
        let bayaanDataDir = docsDir.appendingPathComponent("bayaan_data", isDirectory: true)
        let customAssetsDir = docsDir.appendingPathComponent("custom_bundled_assets", isDirectory: true)
        try FileManager.default.createDirectory(at: bayaanDataDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: customAssetsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)

        try Data(repeating: 7, count: 8192).write(to: bayaanDataDir.appendingPathComponent("mushaf.db"))
        try Data(repeating: 6, count: 4096).write(to: customAssetsDir.appendingPathComponent("fonts.otf"))
        try Data(repeating: 1, count: 32).write(to: docsDir.appendingPathComponent("user_doc.txt"))
        try Data(repeating: 2, count: 16).write(to: docsDir.appendingPathComponent("orphan_001.mp3.part"))
        try Data(repeating: 3, count: 512).write(to: cachesDir.appendingPathComponent("ephemeral.tmp"))
        for protectedEntry in protectedCaches {
            let pDir = cachesDir.appendingPathComponent(protectedEntry, isDirectory: true)
            try FileManager.default.createDirectory(at: pDir, withIntermediateDirectories: true)
            try Data(repeating: 9, count: 256).write(to: pDir.appendingPathComponent("keep.bin"))
        }

        let breakdown = try engine.storageUsageBreakdown(
            paths: StoragePathsModel(
                documentsDir: docsDir.path,
                cachesDir: cachesDir.path,
                sqliteDir: nil,
                bundledAssetsDir: customAssetsDir.path
            )
        )
        XCTAssertEqual(breakdown.otherBytes, UInt64(32 + 16), "bayaan_data and bundledAssetsDir must be excluded from storage usage")
        XCTAssertEqual(breakdown.cachesBytes, UInt64(512), "Protected cache folders must not inflate clearable cache bytes")

        let sweepPlan = try engine.downloadPlanOrphanSweepWithBundledAssets(
            docsDir: docsDir.path,
            cachesDir: cachesDir.path,
            bundledAssetsDir: customAssetsDir.path
        )
        XCTAssertTrue(sweepPlan.pathsToDelete.contains(where: { $0.hasSuffix("orphan_001.mp3.part") }))
        XCTAssertFalse(sweepPlan.pathsToDelete.contains(where: { $0.contains("bayaan_data") }))
        XCTAssertFalse(sweepPlan.pathsToDelete.contains(where: { $0.contains("custom_bundled_assets") }))

        let clearReport = engine.clearCacheDirectoryResilient(
            cachesDir: cachesDir.path,
            bundledAssetsDir: customAssetsDir.path
        )
        XCTAssertTrue(clearReport.errors.isEmpty)
        XCTAssertEqual(clearReport.reclaimedBytes, UInt64(512))
        for protectedEntry in protectedCaches {
            let keepPath = cachesDir.appendingPathComponent("\(protectedEntry)/keep.bin").path
            XCTAssertTrue(FileManager.default.fileExists(atPath: keepPath), "Protected cache \(protectedEntry) must survive clearCache")
        }

        // 3. 117 Remote + 2 Bundled Translations (119 total, 48 languages) & 20 Tafaseer (6 languages, Ibn Kathir 169).
        let translations = try engine.listTranslationCatalog(language: .en)
        XCTAssertEqual(translations.count, 119)
        XCTAssertEqual(translations.filter { $0.installState == .bundled }.count, 2)
        XCTAssertEqual(translations.filter { $0.installState != .bundled }.count, 117)
        XCTAssertEqual(engine.translationLanguageCodesForPicker(codes: nil).count, 48)
        XCTAssertFalse(engine.isTranslationDeletable(editionId: "saheeh"))
        XCTAssertTrue(engine.isTranslationDeletable(editionId: "en.pickthall"))
        XCTAssertEqual(
            engine.resolveTranslationFallbackAfterDelete(activeId: "en.pickthall", deletedId: "en.pickthall"),
            "saheeh"
        )

        let tafaseer = try engine.listTafseerCatalog(language: .en)
        XCTAssertEqual(tafaseer.count, 20)
        XCTAssertEqual(engine.tafseerStaticLanguages().count, 6)
        XCTAssertTrue(engine.defaultTranslationsTabIsTafseer(language: .ar))
        XCTAssertFalse(engine.defaultTranslationsTabIsTafseer(language: .en))
        let ibnKathir = engine.bundledIbnKathirMeta()
        XCTAssertEqual(ibnKathir.identifier, "169")
        XCTAssertEqual(ibnKathir.compactGroupCount, 1895)
        XCTAssertEqual(ibnKathir.compactBytes, 11_134_698)

        // 4. 26 Credits across 6 Sections (preserving Latin digits in CC BY / Tanzil version strings).
        let creditSections = engine.settingsCreditsSections()
        XCTAssertEqual(creditSections.count, 6)
        let allCreditItems = creditSections.flatMap(\.items)
        XCTAssertEqual(allCreditItems.count, 26)
        XCTAssertTrue(allCreditItems.contains(where: { $0.preserveLatinDigits }))

        // 5. 5 Changelog Releases (`v2.3..v1.3`) + 3 display sections (omitting `technical`).
        let releases = try engine.settingsChangelogReleases()
        XCTAssertEqual(releases.count, 5)
        XCTAssertEqual(try engine.settingsLatestChangelogRelease().version, "2.3")
        XCTAssertEqual(engine.settingsChangelogDisplaySections().count, 3)

        // 6. 21 WhatsNew Pages (14 first-launch + 7 update-only) + UserDb persistence.
        XCTAssertEqual(engine.settingsWhatsNewAllPages().count, 21)
        XCTAssertEqual(engine.settingsWhatsNewFilterPages(lastSeenVersion: nil).count, 14)
        XCTAssertEqual(engine.settingsWhatsNewFilterPages(lastSeenVersion: "2.2").count, 7)
        let initialDecision = try engine.settingsEvaluateWhatsNewForCurrentUser(currentVersion: "2.3")
        if case let .showModal(pages) = initialDecision {
            XCTAssertEqual(pages.count, 14)
        } else {
            XCTFail("Expected fresh install to show 14 first-launch WhatsNew pages")
        }
        try engine.whatsNewMarkSeen(version: "2.3")
        let afterSeenDecision = try engine.settingsEvaluateWhatsNewForCurrentUser(currentVersion: "2.3")
        XCTAssertEqual(afterSeenDecision, .doNotShow)

        // 7. 14 Reading Themes (7 Light + 7 Dark) + positional Light<->Dark pairing + dark border helper.
        let readingThemes = engine.readingThemeDefinitions()
        XCTAssertEqual(readingThemes.count, 14)
        XCTAssertEqual(readingThemes.filter { $0.mode == .light }.count, 7)
        XCTAssertEqual(readingThemes.filter { $0.mode == .dark }.count, 7)
        XCTAssertEqual(engine.pairedReadingThemeId(id: "default"), "dark-default")
        XCTAssertEqual(engine.pairedReadingThemeId(id: "dark-default"), "default")
        let switchedToDark = engine.switchReadingThemeMode(currentId: "sand", targetMode: .dark)
        XCTAssertEqual(switchedToDark.mode, .dark)
        XCTAssertTrue(engine.needsDarkChipSubtleBorder(backgroundArgb: 0xFF0A0A0A))

        // 8. Fail-closed Privacy/Analytics policy & iPad Split-View routing state machine.
        let preHydrationPolicy = engine.settingsEvaluateAnalyticsPolicy(
            buildAnalyticsEnabled: true,
            hasHydrated: false,
            userAnalyticsEnabled: true,
            posthogAttached: true
        )
        XCTAssertFalse(preHydrationPolicy.isConsentGranted)
        XCTAssertFalse(preHydrationPolicy.canCapturePosthog)
        XCTAssertTrue(engine.settingsIsSplitViewActive(isTablet: true, widthPt: 1024))
        XCTAssertFalse(engine.settingsIsSplitViewActive(isTablet: false, widthPt: 402))
        XCTAssertEqual(engine.settingsSelectedRoute(current: "index"), "mushaf-settings")
        XCTAssertEqual(
            engine.settingsPlanSplitNav(target: "storage", current: "index"),
            .push(routeName: "storage")
        )
    }

    @MainActor
    func testM9DeepLinks15PatternsWidgetsSnapshotTasbeehAndCarPlayLiveFFI() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_m9_live_ffi")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let nowContext = LocalTimeContext(
            nowUnixMs: 1_797_426_000_000,
            localYmd: "2026-12-11",
            localHour: 14,
            localWeekday: 6,
            tzOffsetMinutes: 0
        )

        // 1. 5-Tab Shell Contract & 32 Registered Sheets (zero Hifz tab, zero Khatmah).
        let primaryTabs = engine.shellPrimaryTabs()
        XCTAssertEqual(primaryTabs.map(\.id), [.home, .surahs, .search, .collection, .settings])
        XCTAssertFalse(engine.shellHifzTabEnabled())
        XCTAssertTrue(engine.shellIsForbiddenRoute("bayaan://hifz"))
        XCTAssertTrue(engine.shellIsForbiddenRoute("/(tabs)/khatmah"))
        XCTAssertEqual(engine.shellRegisteredSheets().count, 32)

        // 2. All 15+ Canonical Deep-Link, Universal-Link, ShareExtension & Widget Command Patterns via Rust.
        let deepLinkCases: [(String, Bool, DeepLinkPatternKindModel)] = [
            ("bayaan://player", true, .player),
            ("bayaan://adhkar-playing", true, .adhkarPlaying),
            ("bayaan://adhkar", true, .adhkarRoot),
            ("bayaan://adhkar/morning-adhkar", true, .adhkarCategory),
            ("bayaan://adhkar/morning-adhkar?dhikr=76", true, .adhkarCategoryFocused),
            ("bayaan://adhkar/morning-adhkar/76", true, .adhkarReader),
            ("bayaan://mushaf/42", true, .mushafPage),
            ("bayaan://mushaf?page=42", true, .mushafQuery),
            ("bayaan://mushaf?page=42", false, .mushafPage), // Warm +native-intent rewrite!
            ("bayaan://quran/18", true, .quranSurah),
            ("https://app.thebayaan.com/quran/2/255?rewayah=warsh", true, .quranVerse),
            ("bayaan://reciter/mishary-rashid-alafasy/18?t=45&rewayah=hafs", true, .reciterRecitation),
            ("https://app.thebayaan.com/reciter/mishary-rashid-alafasy", true, .reciterProfile),
            ("bayaan://collection/downloads", true, .collectionDownloads),
            ("bayaan://collection/playlists", true, .collectionPlaylists),
            ("bayaan://dataUrl=bayaanShareKey#file", true, .shareExtensionHandoff),
            ("bayaan://recitation-spike", true, .devRecitationSpike),
            ("bayaan://widget/playTrack?surah=18&ayah=10", true, .widgetAction),
        ]
        for (rawUrl, isInitial, expectedPattern) in deepLinkCases {
            let parsed = try engine.parseDeepLinkWithContext(rawUrl, isInitial: isInitial)
            XCTAssertEqual(
                parsed.pattern,
                expectedPattern,
                "Deep link '\(rawUrl)' (isInitial=\(isInitial)) expected \(expectedPattern) got \(parsed.pattern)"
            )
            let routerResult = BayaanDeepLinkRouter.parseDetailed(rawUrl, engine: engine, isInitial: isInitial)
            if case .unknown = routerResult.destination {
                XCTFail("BayaanDeepLinkRouter must route '\(rawUrl)' cleanly")
            }
        }

        // 3. 14-Widget Snapshot + Coverage + `drainPendingWidgetTasbeeh` + Atomic `BayaanWidgetSyncBridge`.
        let widgetSnapshot = try engine.buildWidgetSnapshot(time: nowContext)
        XCTAssertEqual(widgetSnapshot.coveredIosWidgets.count, 14)
        XCTAssertEqual(widgetSnapshot.coveredAndroidGlanceWidgets.count, 12)
        XCTAssertEqual(widgetSnapshot.configurableWidgets.count, 5)
        XCTAssertFalse(widgetSnapshot.snapshotJson.isEmpty)
        XCTAssertFalse(widgetSnapshot.contentJson.isEmpty)
        XCTAssertFalse(widgetSnapshot.catalogJson.isEmpty)
        let widgetCoverage = try engine.widgetValidateSnapshotCoverage(time: nowContext)
        XCTAssertTrue(widgetCoverage.isComplete, "Widget coverage errors: \(widgetCoverage.errors)")
        XCTAssertTrue(widgetCoverage.errors.isEmpty)

        let drainedTaps = try engine.drainPendingWidgetTasbeeh(
            pendingJson: #"[{"dhikrId":"91","count":5,"day":"2026-12-11","reset":false}]"#,
            time: nowContext
        )
        XCTAssertEqual(drainedTaps, 5)

        let appGroupDir = tempDir.appendingPathComponent("mock_app_group", isDirectory: true)
        let suiteName = "com.bayaan.m9.test.\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)
        defer { testDefaults?.removePersistentDomain(forName: suiteName) }

        let widgetBridge = BayaanWidgetSyncBridge(
            engine: engine,
            appGroupSuiteName: suiteName,
            overrideContainerURL: appGroupDir
        )
        let synced = widgetBridge.syncSnapshots(changedKinds: nil, reloadAll: false, time: nowContext)
        XCTAssertNotNil(synced)
        let widgetsSubdir = appGroupDir.appendingPathComponent("widgets", isDirectory: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: widgetsSubdir.appendingPathComponent("snapshot.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: widgetsSubdir.appendingPathComponent("content.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: widgetsSubdir.appendingPathComponent("catalog.json").path))

        // 4. 4-Tab CarPlay Snapshot + `surahArtworkBase` + 30 Juz Groups + `<= 250` Reciters + 6 Search Recents.
        // @ai-start
        // The car shows one card per reciter, so 8 recents need 8 reciters to reach the cap of 6.
        let allCatalogReciters = try engine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        )
        let sampleReciters = Array(
            allCatalogReciters.filter { $0.rewayat.first?.surahList.isEmpty == false }.prefix(8)
        )
        XCTAssertEqual(sampleReciters.count, 8, "Expected 8 reciters with surahs for CarPlay recents cap test")
        for (idx, reciter) in sampleReciters.enumerated() {
            let rewayah = try XCTUnwrap(reciter.rewayat.first)
            let surahNum = try XCTUnwrap(rewayah.surahList.first)
            try engine.recordListeningHistory(
                ListeningHistoryRecord(
                    id: "\(reciter.id)-\(rewayah.id)-\(surahNum)",
                    reciterId: reciter.id,
                    rewayatId: rewayah.id,
                    surahNumber: surahNum,
                    positionMs: 12_000,
                    durationMs: 120_000,
                    playCount: 1,
                    updatedAtMs: Int64(1_797_400_000_000 + idx * 1_000)
                ),
                incrementPlays: true
            )
        }
        // @ai-end
        let carSnapshot = try engine.carBuildSnapshot(time: nowContext)
        XCTAssertEqual(carSnapshot.tabs, [.home, .library, .reciters, .surahs])
        XCTAssertEqual(carSnapshot.surahArtworkBase, "https://cdn.thebayaan.com/assets/car/surah/")
        XCTAssertEqual(carSnapshot.surahsCount, 114)
        XCTAssertEqual(carSnapshot.surahs.count, 114)
        XCTAssertEqual(carSnapshot.juz30Groups.count, 30)
        XCTAssertGreaterThan(carSnapshot.reciters.count, 0)
        XCTAssertLessThanOrEqual(carSnapshot.reciters.count, 250)
        XCTAssertEqual(carSnapshot.searchRecents.count, 6, "CarPlay search recents must be capped at 6")
        XCTAssertEqual(
            engine.carBuildSurahArtworkUrl(baseOverride: nil, surahId: 18),
            "https://cdn.thebayaan.com/assets/car/surah/18.png"
        )
        XCTAssertEqual(
            engine.carBuildSurahArtworkUrlForStyle(baseOverride: nil, surahId: 18, isLight: true),
            "https://cdn.thebayaan.com/assets/car/surah/18-light.png"
        )
        XCTAssertEqual(engine.carNextPlaybackRate(1.0), 1.25, accuracy: 0.001)
        let carCoverage = try engine.carValidateSnapshotCoverage(time: nowContext)
        XCTAssertTrue(carCoverage.isValid, "CarPlay snapshot coverage must pass cleanly")
        XCTAssertEqual(carCoverage.juz30Count, 30)
        let voiceMatches = try engine.carVoiceSearch(
            query: "Al-Kahf",
            artistHint: nil,
            wantsPlaylist: false,
            shuffle: false,
            maxResults: 5,
            time: nowContext
        )
        XCTAssertFalse(voiceMatches.isEmpty, "CarPlay voice search for 'Al-Kahf' must return at least 1 match")
    }
}

@MainActor
private final class RecordingAudioBackend: AudioExecutionBackend {
    var effects: [AudioEffect] = []
    func execute(effect: AudioEffect) { effects.append(effect) }
    func configureRemoteCommands(handler: @escaping @MainActor (PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}
