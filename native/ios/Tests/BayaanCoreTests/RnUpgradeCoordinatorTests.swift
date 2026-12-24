import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import CryptoKit
import Foundation
import SQLite3
import XCTest

@MainActor
final class RnUpgradeCoordinatorTests: XCTestCase {
    private static let mergedFromId = "37761060-bd83-4b46-8fec-e71627eb0531"
    private static let mergedToId = "b5312425-cc6b-4e53-b862-5b389c5dea94"

    private func sha256Hex(file url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func md5Hex(_ string: String) -> String {
        Insecure.MD5.hash(data: Data(string.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func executeSqlite(at url: URL, sql: String) throws {
        var db: OpaquePointer?
        let rc = sqlite3_open(url.path, &db)
        guard rc == SQLITE_OK, let handle = db else {
            throw NSError(domain: "RnUpgradeCoordinatorTests", code: Int(rc))
        }
        defer { sqlite3_close(handle) }
        var errMsg: UnsafeMutablePointer<CChar>?
        let execRc = sqlite3_exec(handle, sql, nil, nil, &errMsg)
        if execRc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "sqlite error"
            sqlite3_free(errMsg)
            throw NSError(domain: "RnUpgradeCoordinatorTests", code: Int(execRc), userInfo: [
                NSLocalizedDescriptionKey: msg,
            ])
        }
    }

    private func appendVarint32(_ value: UInt32, to buffer: inout [UInt8]) {
        var v = value
        while v >= 0x80 {
            buffer.append(UInt8((v & 0x7F) | 0x80))
            v >>= 7
        }
        buffer.append(UInt8(v))
    }

    private func crc32Ieee(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for b in bytes {
            crc ^= UInt32(b)
            for _ in 0..<8 {
                let mask = UInt32(bitPattern: -Int32(crc & 1))
                crc = (crc >> 1) ^ (0xEDB8_8320 & mask)
            }
        }
        return ~crc
    }

    private enum MmkvValue {
        case string(String)
        case bool(Bool)
        case double(Double)
    }

    private func writeMmkvV4Store(dir: URL, storeId: String, entries: [(String, MmkvValue)]) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var payload: [UInt8] = []
        appendVarint32(0, to: &payload)
        for (key, value) in entries {
            let keyBytes = Array(key.utf8)
            appendVarint32(UInt32(keyBytes.count), to: &payload)
            payload.append(contentsOf: keyBytes)
            var rawVal: [UInt8] = []
            switch value {
            case let .string(str):
                let utf8 = Array(str.utf8)
                appendVarint32(UInt32(utf8.count), to: &rawVal)
                rawVal.append(contentsOf: utf8)
            case let .bool(flag):
                rawVal.append(flag ? 1 : 0)
            case let .double(num):
                var bits = num.bitPattern.littleEndian
                withUnsafeBytes(of: &bits) { rawVal.append(contentsOf: $0) }
            }
            appendVarint32(UInt32(rawVal.count), to: &payload)
            payload.append(contentsOf: rawVal)
        }
        var dataBytes: [UInt8] = [0, 0, 0, 0]
        dataBytes.append(contentsOf: payload)
        var crcBytes = [UInt8](repeating: 0, count: 112)
        func writeU32LE(_ val: UInt32, at offset: Int) {
            var le = val.littleEndian
            withUnsafeBytes(of: &le) { ptr in
                for i in 0..<4 { crcBytes[offset + i] = ptr[i] }
            }
        }
        writeU32LE(crc32Ieee(payload), at: 0)
        writeU32LE(4, at: 4)
        writeU32LE(1, at: 8)
        writeU32LE(UInt32(payload.count), at: 28)
        try Data(dataBytes).write(to: dir.appendingPathComponent(storeId))
        try Data(crcBytes).write(to: dir.appendingPathComponent("\(storeId).crc"))
    }

    func testFreshInstallFastPathAndUpgradeHydrationParity() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_upgrade_coord_\(UUID().uuidString)", isDirectory: true)
        let docsDir = root.appendingPathComponent("Documents", isDirectory: true)
        let appSupportDir = root.appendingPathComponent("Library/Application Support", isDirectory: true)
        let cachesDir = root.appendingPathComponent("Library/Caches", isDirectory: true)
        let appGroupDir = root.appendingPathComponent("AppGroup", isDirectory: true)
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: appSupportDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: appGroupDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "group.com.bayaan.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let containerPaths = RnUpgradeContainerPaths(
            documentsDir: docsDir,
            applicationSupportDir: appSupportDir,
            cachesDir: cachesDir,
            appGroupDir: appGroupDir,
            bundleIdentifier: "com.bayaan.app"
        )

        // 1. Fresh install fast-path returns `.notNeeded` immediately.
        let freshEngine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        let freshCoord = RnUpgradeCoordinator(
            containerPaths: containerPaths,
            appGroupDefaults: defaults,
            appleLanguagesProvider: { ["en-US"] }
        )
        XCTAssertEqual(try freshCoord.evaluateRequirement(engine: freshEngine), .notNeeded)
        XCTAssertEqual(freshCoord.state, .notNeeded)

        // 2. Seed authentic RN v2.3.0 files + all 9 App Group UserDefaults keys.
        let sqliteDir = docsDir.appendingPathComponent("SQLite", isDirectory: true)
        let asyncDir = appSupportDir.appendingPathComponent("com.bayaan.app/RCTAsyncLocalStorage_V1", isDirectory: true)
        let legacyMmkvDir = docsDir.appendingPathComponent("mmkv", isDirectory: true)
        let qcfDir = docsDir.appendingPathComponent("qcf-fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: sqliteDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: asyncDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: legacyMmkvDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: qcfDir, withIntermediateDirectories: true)

        let annotationsDb = sqliteDir.appendingPathComponent("verse-annotations.db")
        try executeSqlite(
            at: annotationsDb,
            sql: """
            CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL, rewayah_id TEXT);
            CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, verse_keys TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, rewayah_id TEXT);
            CREATE TABLE highlights (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL, rewayah_id TEXT);
            INSERT INTO bookmarks VALUES ('bm-1', '2:255', 2, 255, 1730000000000, 'hafs');
            INSERT INTO notes VALUES ('note-1', '2:255', 2, 255, 'Coordinator test note', NULL, 1730000001000, 1730000002000, 'hafs');
            INSERT INTO highlights VALUES ('hl-1', '1:1', 1, 1, 'yellow', 1730000003000, 'hafs');
            """
        )

        let tafaseerDb = sqliteDir.appendingPathComponent("tafaseer.db")
        try executeSqlite(
            at: tafaseerDb,
            sql: """
            CREATE TABLE tafseer_metadata (identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL, language TEXT NOT NULL, direction TEXT, downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL);
            CREATE TABLE tafaseer (identifier TEXT NOT NULL, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, text TEXT NOT NULL, group_verse_key TEXT, from_ayah INTEGER, to_ayah INTEGER);
            INSERT INTO tafseer_metadata VALUES ('16', 'التفسير الميسر', 'Tafsir Al-Muyassar', 'Arabic', 'rtl', 1730006000000, 1);
            INSERT INTO tafaseer VALUES ('16', '1:1', 1, 1, '<p>تفسير البسملة الميسر</p>', '1:1', 1, 1);
            """
        )

        let translationsDb = sqliteDir.appendingPathComponent("translations.db")
        try executeSqlite(
            at: translationsDb,
            sql: """
            CREATE TABLE translation_metadata (identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL, language TEXT NOT NULL, direction TEXT, downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL);
            CREATE TABLE translations (identifier TEXT NOT NULL, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, text TEXT NOT NULL);
            INSERT INTO translation_metadata VALUES ('en.itani', 'Clear Quran (Itani)', 'Clear Quran (Itani)', 'en', 'ltr', 1730007000000, 1);
            INSERT INTO translations VALUES ('en.itani', '1:1', 1, 1, 'In the name of God, the Gracious, the Merciful.');
            """
        )

        let timestampsDb = sqliteDir.appendingPathComponent("timestamps_v5.db")
        try executeSqlite(
            at: timestampsDb,
            sql: """
            CREATE TABLE cached_surahs (rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, source TEXT NOT NULL, fetched_at INTEGER NOT NULL, data_version INTEGER NOT NULL DEFAULT 5, PRIMARY KEY (rewayat_id, surah_number));
            CREATE TABLE ayah_timestamps (rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, timestamp_from INTEGER NOT NULL, timestamp_to INTEGER NOT NULL, duration_ms INTEGER NOT NULL);
            INSERT INTO cached_surahs VALUES ('rw-coord-test', 1, 'r2', 1730005000000, 5);
            INSERT INTO ayah_timestamps VALUES ('rw-coord-test', 1, 0, 0, 3500, 3500);
            INSERT INTO ayah_timestamps VALUES ('rw-coord-test', 1, 1, 3500, 8200, 4700);
            INSERT INTO ayah_timestamps VALUES ('rw-coord-test', 2, 1, 0, 2000, 2000);
            """
        )

        var recentPages: [[String: Any]] = []
        for p in 1...25 {
            recentPages.append([
                "page": p,
                "surahName": "Overflow padding entry \(p) for UTF-16 > 1024",
                "timestamp": 1_730_000_000_000 + p * 1000,
            ])
        }
        let mushafSettingsObj: [String: Any] = [
            "state": [
                "rewayah": "hafs",
                "mushafRenderer": "dk_indopak",
                "arabicFontSize": 34,
                "translationFontSize": 22,
                "transliterationFontSize": 18,
                "showTajweed": true,
                "lightThemeId": "sand",
                "darkThemeId": "dark-amber",
                "recentPages": recentPages,
            ],
            "version": 22,
        ]
        let mushafSettingsData = try JSONSerialization.data(withJSONObject: mushafSettingsObj)
        let overflowFile = asyncDir.appendingPathComponent(md5Hex("mushaf-settings"))
        try mushafSettingsData.write(to: overflowFile)

        let manifestDict: [String: Any] = [
            "mushaf-settings": NSNull(),
            "theme-storage": "{\"state\":{\"themeMode\":\"light\",\"primaryColor\":\"Green\"},\"version\":0}",
            "adhkar-settings": "{\"state\":{\"readingAidsByLanguage\":{\"en\":{\"showTranslation\":true,\"showTransliteration\":false}},\"arabicFontSize\":30,\"translationFontSize\":22,\"transliterationFontSize\":18},\"version\":1}",
            "ambient-store": "{\"state\":{\"isEnabled\":true,\"currentSound\":\"ocean\",\"volume\":0.65},\"version\":0}",
            "player-store": "{\"state\":{\"settings\":{\"sleepTimerInterval\":null},\"playback\":{\"state\":\"paused\",\"position\":0,\"duration\":0,\"rate\":1.5,\"buffering\":false}},\"version\":0}",
            "settings-storage": "{\"state\":{\"askEveryTime\":false,\"defaultReciterSelection\":\"useDefault\",\"browseViewMode\":\"list\",\"browseSortOption\":\"revelation\",\"reciterProfileViewMode\":\"card\",\"reciterProfileSortOption\":\"desc\",\"reciterPreferences\":{\"\(Self.mergedFromId)\":\"hafs-id\"},\"recitersViewOpenCount\":9},\"version\":0}",
            "adhkar-session-v1": "{\"listId\":\"morning-adhkar\",\"listTitle\":\"Morning Adhkar\",\"mode\":\"all\",\"loop\":false,\"dhikrId\":\"1\",\"positionSec\":6.5,\"durationSec\":20.0,\"lastActiveAt\":1730004500000}",
            "analytics-consent-store": "{\"state\":{\"analyticsEnabled\":true},\"version\":0}",
            "@Bayaan:hasRated": "true",
            "@bayaan_last_seen_version": "2.3.0",
        ]
        let manifestFile = asyncDir.appendingPathComponent("manifest.json")
        try JSONSerialization.data(withJSONObject: manifestDict).write(to: manifestFile)

        try writeMmkvV4Store(
            dir: appGroupDir,
            storeId: "i18n",
            entries: [("language_preference", .string("ar"))]
        )
        try writeMmkvV4Store(
            dir: appGroupDir,
            storeId: "mushaf-session",
            entries: [
                ("lastScreenWasMushaf", .bool(false)),
                ("lastReadPage", .double(42.0)),
                ("lastReadSurahId", .double(18.0)),
            ]
        )
        try writeMmkvV4Store(
            dir: legacyMmkvDir,
            storeId: "tablet-sidebar",
            entries: [("collapsed", .bool(true))]
        )
        let mp3File = docsDir.appendingPathComponent("001_\(Self.mergedFromId)_hafs.mp3")
        try Data(repeating: 0x55, count: 1024).write(to: mp3File)
        let qcfFile = qcfDir.appendingPathComponent("p1-v4.ttf")
        try Data("qcf-font".utf8).write(to: qcfFile)

        // All 9 App Group UserDefaults keys
        defaults.set("[{\"dhikrId\":\"1\",\"count\":5,\"day\":\"2026-12-12\",\"reset\":false}]", forKey: "widgets.pendingTasbeeh")
        defaults.set("{\"period\":\"morning\",\"day\":\"2026-12-12\",\"index\":1,\"remaining\":2,\"completed\":false}", forKey: "widgets.adhkarSession")
        defaults.set("[{\"name\":\"widget_tap\",\"props\":{},\"completedAtMs\":1730005000000}]", forKey: "widgets.pendingEvents")
        defaults.set("{\"surahIds\":[1],\"reciterIds\":[]}", forKey: "widgets.artworkRequests")
        defaults.set(1_730_005_000_000.0, forKey: "widgets.commandsHandledThrough")
        defaults.set("{\"isPlaying\":false,\"at\":1730005000000}", forKey: "widgets.adhkarPlaybackOverride")
        defaults.set("{\"isPlaying\":false,\"at\":1730005000000}", forKey: "widgets.playbackOverride")
        defaults.set("[]", forKey: "widgets.commandQueue")
        let shareData = Data("[{\"path\":\"/tmp/shared.mp3\",\"mimeType\":\"audio/mpeg\",\"fileName\":\"shared.mp3\"}]".utf8)
        defaults.set(shareData, forKey: "bayaanShareKey")

        // Record pre-upgrade SHA-256 of every legacy file on disk
        let legacyFiles = [
            annotationsDb,
            tafaseerDb,
            translationsDb,
            timestampsDb,
            manifestFile,
            overflowFile,
            appGroupDir.appendingPathComponent("i18n"),
            appGroupDir.appendingPathComponent("i18n.crc"),
            appGroupDir.appendingPathComponent("mushaf-session"),
            appGroupDir.appendingPathComponent("mushaf-session.crc"),
            legacyMmkvDir.appendingPathComponent("tablet-sidebar"),
            legacyMmkvDir.appendingPathComponent("tablet-sidebar.crc"),
            mp3File,
            qcfFile,
        ]
        var preHashes: [URL: String] = [:]
        for file in legacyFiles {
            preHashes[file] = try sha256Hex(file: file)
        }

        // 3. Run upgrade coordinator BEFORE hydrating UI stores.
        let userDbUrl = root.appendingPathComponent("user_v4.db")
        let upgradeEngine = try UniFfiBayaanEngine(userDbPath: userDbUrl.path)
        let coord = RnUpgradeCoordinator(
            containerPaths: containerPaths,
            appGroupDefaults: defaults,
            appleLanguagesProvider: { ["en-US"] }
        )

        let req = try coord.evaluateRequirement(engine: upgradeEngine)
        guard case let .required(paths) = req else {
            return XCTFail("Expected .required for legacy RN sandbox")
        }
        // MAJOR-1 / Gate 1 R1-M2: state MUST already be `.migrating` synchronously BEFORE any `await`!
        XCTAssertTrue(
            coord.state.isMigrating,
            "evaluateRequirement(.required) must synchronously enter .migrating so frame 0 never flashes AppErrorScreen"
        )
        XCTAssertEqual(coord.state, .migrating(stage: "prepare", completedStages: 0, totalStages: 10))
        XCTAssertNotNil(paths.appGroupDefaultsJson)

        let result = await coord.runMigration(engine: upgradeEngine, paths: paths)
        guard case let .success(outcome) = result else {
            return XCTFail("Expected migration success, got \(result)")
        }
        XCTAssertTrue(outcome.verification.passed, "Mismatches: \(outcome.verification.mismatches)")
        XCTAssertEqual(outcome.report.bookmarksImported, 1)
        XCTAssertEqual(outcome.report.notesImported, 1)
        XCTAssertEqual(outcome.report.highlightsImported, 1)
        XCTAssertEqual(outcome.report.widgetPendingTasbeehDrained, 1)
        // @ai-start
        // Queued analytics events stay in the live queue: the widget sync sends each of them once.
        XCTAssertEqual(outcome.report.widgetPendingEventsDrained, 0)
        // @ai-end
        XCTAssertEqual(outcome.report.shareHandoffsImported, 1)

        // 4. Now hydrate UI stores AFTER migration -> verify migrated settings & collections hydrate accurately!
        // @ai-start
        let languageSuiteName = "bayaan.test.language.\(UUID().uuidString)"
        let languageDefaults = try XCTUnwrap(UserDefaults(suiteName: languageSuiteName))
        defer { languageDefaults.removePersistentDomain(forName: languageSuiteName) }
        let settingsStore = AppSettingsStore(
            engine: upgradeEngine,
            deviceLocaleTags: ["en-US"],
            initialSystemIsDark: false,
            languageDefaults: languageDefaults
        )
        XCTAssertEqual(settingsStore.language, .ar, "Migrated MMKV i18n language 'ar' must survive AppSettingsStore init")
        // iOS owns the language, so the migrated choice moves to the per-app iOS setting.
        XCTAssertEqual(settingsStore.languagePreference, "system")
        XCTAssertEqual(languageDefaults.stringArray(forKey: "AppleLanguages"), ["ar"])
        // @ai-end
        XCTAssertEqual(settingsStore.readingTheme, .sand)
        XCTAssertEqual(settingsStore.darkReadingTheme, .darkAmber)
        XCTAssertEqual(settingsStore.mushafScript, .indoPak)
        XCTAssertEqual(settingsStore.accentColor, .green)
        XCTAssertEqual(settingsStore.askEveryTime, false)
        XCTAssertEqual(settingsStore.defaultReciterSelection, .useDefault)
        XCTAssertEqual(settingsStore.playbackSpeed, 1.5, accuracy: 0.001)
        XCTAssertEqual(settingsStore.arabicFontScale, 1.32, accuracy: 0.005)
        XCTAssertEqual(settingsStore.translationFontScale, Float(22.0 / 18.0), accuracy: 0.005)
        XCTAssertEqual(settingsStore.lastReadPage, 42)
        XCTAssertTrue(settingsStore.hasRatedApp)
        XCTAssertTrue(BayaanTabletSidebarMetrics.loadCollapsed(engine: upgradeEngine))

        // MAJOR-2 / R1-M3: Verify live AdhkarLayoutSettingsStore, AdhkarPlaybackSessionModel, AmbientSoundsMixer,
        // and BayaanUI preference projections!
        let adhkarSettingsStore = AdhkarLayoutSettingsStore()
        adhkarSettingsStore.hydrate(engine: upgradeEngine, language: .en)
        XCTAssertEqual(adhkarSettingsStore.arabicFontSize, 30)
        XCTAssertEqual(adhkarSettingsStore.translationFontSize, 22)
        XCTAssertEqual(adhkarSettingsStore.transliterationFontSize, 18)
        XCTAssertTrue(adhkarSettingsStore.showTranslation)
        XCTAssertFalse(adhkarSettingsStore.showTransliteration)

        let sessionRaw = try XCTUnwrap(try upgradeEngine.getPreference(key: "adhkar-session-v1"))
        let decodedSession = try JSONDecoder().decode(
            AdhkarPlaybackSessionModel.self,
            from: Data(sessionRaw.utf8)
        )
        XCTAssertEqual(decodedSession.listId, "morning-adhkar")
        XCTAssertEqual(decodedSession.status, .paused)
        XCTAssertEqual(decodedSession.items.first?.dhikrId, "1")
        XCTAssertEqual(decodedSession.positionSec, 6.5, accuracy: 0.001)

        let ambientMixer = AmbientSoundsMixer(enableAudioHardware: false)
        ambientMixer.bindEngine(upgradeEngine)
        // @ai-start
        ambientMixer.syncWithPrimaryPlayback(isPrimaryPlaying: true)
        XCTAssertFalse(ambientMixer.isMasterEnabled)
        XCTAssertFalse(ambientMixer.isAudible, "ambient-store must NEVER auto-start audio on launch")
        XCTAssertNil(ambientMixer.selectedTrack)
        // RN keeps the last sound even after "None", so only the volume carries over.
        XCTAssertNil(ambientMixer.preferredTrack)
        XCTAssertEqual(ambientMixer.masterVolume, 0.65, accuracy: 0.001)
        ambientMixer.setMasterEnabled(true)
        XCTAssertEqual(ambientMixer.activeTracks, [.rain])
        XCTAssertEqual(ambientMixer.effectiveGain(for: .rain), 0.65, accuracy: 0.001)
        // @ai-end

        XCTAssertEqual(try upgradeEngine.getPreference(key: "lastReadSurahId"), "18")
        XCTAssertEqual(try upgradeEngine.getPreference(key: "browseViewMode"), "list")
        XCTAssertEqual(try upgradeEngine.getPreference(key: "browseSortOption"), "revelation")
        XCTAssertEqual(try upgradeEngine.getPreference(key: "reciterProfileViewMode"), "card")
        XCTAssertEqual(try upgradeEngine.getPreference(key: "reciterProfileSortOption"), "desc")
        XCTAssertEqual(
            try upgradeEngine.getPreference(key: "reciterPreferences:\(Self.mergedToId)"),
            "hafs-id"
        )
        XCTAssertEqual(try upgradeEngine.getPreference(key: "home.reciters_view_open_count"), "9")

        // BLOCKER-2: Live offline migrated Tafseer, Translation, and Timestamps are readable via live engine APIs!
        let liveTaf = try upgradeEngine.getVerseTafaseer(surah: 1, ayah: 1, editionIds: ["16"])
        XCTAssertEqual(liveTaf.count, 1)
        XCTAssertTrue(liveTaf[0].plainText.contains("البسملة"))

        let liveTr = try upgradeEngine.getVerseTranslations(surah: 1, ayah: 1, editionIds: ["en.itani"])
        XCTAssertEqual(liveTr.count, 1)
        XCTAssertTrue(liveTr[0].text.contains("Gracious"))

        XCTAssertTrue(upgradeEngine.timestampsIsSurahCachedLocally(rewayatId: "rw-coord-test", surah: 1))
        XCTAssertFalse(upgradeEngine.timestampsIsSurahCachedLocally(rewayatId: "rw-coord-test", surah: 2))
        let liveTs = try upgradeEngine.timestampsForSurah(rewayatId: "rw-coord-test", surah: 1)
        XCTAssertEqual(liveTs.count, 1)
        XCTAssertEqual(liveTs[0].timestampFromMs, 3500)

        let collectionStore = UserCollectionStore(engine: upgradeEngine, documentsDirectory: docsDir)
        XCTAssertEqual(collectionStore.flatBookmarks.count, 1)
        XCTAssertEqual(collectionStore.notes.count, 1)
        XCTAssertEqual(collectionStore.highlights.count, 1)

        // 5. Drained transient IPC keys cleared; preserved widget keys intact!
        XCTAssertNil(defaults.object(forKey: "widgets.pendingTasbeeh"))
        // @ai-start
        // BayaanWidgetSyncBridge sends the queued events to analytics after the upgrade.
        XCTAssertNotNil(defaults.string(forKey: "widgets.pendingEvents"))
        XCTAssertNil(defaults.object(forKey: RnUpgradeCoordinator.migratingTasbeehKey))
        // @ai-end
        XCTAssertNil(defaults.object(forKey: "bayaanShareKey"))
        XCTAssertNotNil(defaults.string(forKey: "widgets.adhkarSession"))
        XCTAssertNotNil(defaults.string(forKey: "widgets.artworkRequests"))
        XCTAssertEqual(defaults.double(forKey: "widgets.commandsHandledThrough"), 1_730_005_000_000.0)

        // 6. Every legacy file's SHA-256 is 100% UNMODIFIED!
        for file in legacyFiles {
            XCTAssertEqual(try sha256Hex(file: file), preHashes[file], "Legacy file mutated: \(file.lastPathComponent)")
        }

        // 7. Second cold launch is a sub-millisecond `.notNeeded` fast-path no-op!
        let engine2: any BayaanEngineProtocol = try UniFfiBayaanEngine(userDbPath: userDbUrl.path)
        let coord2 = RnUpgradeCoordinator(
            containerPaths: containerPaths,
            appGroupDefaults: defaults,
            appleLanguagesProvider: { ["en-US"] }
        )
        XCTAssertEqual(try coord2.evaluateRequirement(engine: engine2), .notNeeded)
        XCTAssertEqual(coord2.state, .notNeeded)
    }

    func testAllFourMushafRenderersAndClearedTafseerNullHydrateAccuratelyIntoAppSettingsStore() async throws {
        let cases: [(String, MushafScript)] = [
            ("dk_v1", .madani1405),
            ("dk_v2", .madani1421),
            ("dk_indopak", .indoPak),
            ("qcf_v2", .qcfV2),
        ]

        for (slug, expectedScript) in cases {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("bayaan_renderer_\(slug)_\(UUID().uuidString)", isDirectory: true)
            let docsDir = root.appendingPathComponent("Documents", isDirectory: true)
            let sqliteDir = docsDir.appendingPathComponent("SQLite", isDirectory: true)
            let appSupportDir = root.appendingPathComponent("Library/Application Support", isDirectory: true)
            let asyncDir = appSupportDir.appendingPathComponent("com.bayaan.app/RCTAsyncLocalStorage_V1", isDirectory: true)
            let cachesDir = root.appendingPathComponent("Library/Caches", isDirectory: true)
            let appGroupDir = root.appendingPathComponent("AppGroup", isDirectory: true)
            try FileManager.default.createDirectory(at: sqliteDir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: asyncDir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: appGroupDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }

            let manifest: [String: Any] = [
                "mushaf-settings": "{\"state\":{\"rewayah\":\"hafs\",\"mushafRenderer\":\"\(slug)\"},\"version\":22}",
                "tafseer-store": "{\"state\":{\"selectedTafseerId\":null},\"version\":3}",
            ]
            try JSONSerialization.data(withJSONObject: manifest)
                .write(to: asyncDir.appendingPathComponent("manifest.json"))

            let userDbUrl = root.appendingPathComponent("user_v4.db")
            let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine(userDbPath: userDbUrl.path)
            let coord = RnUpgradeCoordinator(
                containerPaths: RnUpgradeContainerPaths(
                    documentsDir: docsDir,
                    applicationSupportDir: appSupportDir,
                    cachesDir: cachesDir,
                    appGroupDir: appGroupDir,
                    bundleIdentifier: "com.bayaan.app"
                ),
                appGroupDefaults: nil,
                appleLanguagesProvider: { ["en-US"] }
            )

            let req = try coord.evaluateRequirement(engine: engine)
            guard case let .required(paths) = req else {
                return XCTFail("Expected .required for renderer \(slug)")
            }
            XCTAssertTrue(coord.state.isMigrating)
            let outcome = await coord.runMigration(engine: engine, paths: paths)
            guard case .success = outcome else {
                return XCTFail("Expected migration success for \(slug), got \(outcome)")
            }

            let store = AppSettingsStore(engine: engine, deviceLocaleTags: ["en-US"], initialSystemIsDark: false)
            XCTAssertEqual(
                store.mushafScript,
                expectedScript,
                "Renderer \(slug) must hydrate to \(expectedScript)"
            )
            XCTAssertEqual(
                store.activeTafseerIds,
                [],
                "v3 tafseer-store with selectedTafseerId: null must keep activeTafseerIds empty (not [169] or literal null)"
            )
        }
    }
}
