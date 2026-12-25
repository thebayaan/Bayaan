import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import CryptoKit
import Foundation
import XCTest

final class DataStorageTests: XCTestCase {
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
}
