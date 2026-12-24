import BayaanCoreModels
import BayaanRustBridge
import CryptoKit
import Foundation
import SQLite3
import XCTest

final class M10MigrationTests: XCTestCase {
    private static let mergedFromId = "37761060-bd83-4b46-8fec-e71627eb0531"
    private static let mergedToId = "b5312425-cc6b-4e53-b862-5b389c5dea94"

    private final class MigrationObserver: EngineObserver, @unchecked Sendable {
        private let lock = NSLock()
        private var progress: [(stage: String, completed: UInt32, total: UInt32)] = []
        private var domainEvents: [[UserDataDomain]] = []
        private let cancelTargetStage: UInt32?
        private let cancelToken: (any EngineCancellationToken)?

        init(cancelAtStage: UInt32? = nil, cancelToken: (any EngineCancellationToken)? = nil) {
            self.cancelTargetStage = cancelAtStage
            self.cancelToken = cancelToken
        }

        func onEngineEvent(_ event: EngineEvent) {
            switch event {
            case let .migrationProgress(stage, completedStages, totalStages):
                lock.withLock {
                    progress.append((stage, completedStages, totalStages))
                }
                if let target = cancelTargetStage, completedStages == target {
                    cancelToken?.cancel()
                }
            case let .userDataChanged(domains):
                lock.withLock {
                    domainEvents.append(domains)
                }
            default:
                break
            }
        }

        var progressEvents: [(stage: String, completed: UInt32, total: UInt32)] {
            lock.withLock { progress }
        }

        var userDataEvents: [[UserDataDomain]] {
            lock.withLock { domainEvents }
        }
    }

    // MARK: - Minimal Authentic Fixture Builders (SQLite3 + MD5 Overflow + MMKVCore 2.4.0 Meta v4)

    private func executeSqlite(at url: URL, sql: String) throws {
        var db: OpaquePointer?
        let rc = sqlite3_open(url.path, &db)
        guard rc == SQLITE_OK, let handle = db else {
            throw NSError(domain: "M10MigrationTests", code: Int(rc), userInfo: [
                NSLocalizedDescriptionKey: "sqlite3_open failed for \(url.path)"
            ])
        }
        defer { sqlite3_close(handle) }
        var errMsg: UnsafeMutablePointer<CChar>?
        let execRc = sqlite3_exec(handle, sql, nil, nil, &errMsg)
        if execRc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "unknown sqlite error"
            sqlite3_free(errMsg)
            throw NSError(domain: "M10MigrationTests", code: Int(execRc), userInfo: [
                NSLocalizedDescriptionKey: "sqlite3_exec failed: \(msg)"
            ])
        }
    }

    private func md5Hex(_ string: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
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

    private enum MmkvTestValue {
        case string(String)
        case bool(Bool)
        case double(Double)
    }

    /// Writes an authentic MMKVCore 2.4.0 Meta v4 `<storeId>` + `<storeId>.crc` binary pair
    /// (`data[0..4] == 0`, authoritative `m_actualSize` at `.crc[28..32]`, leading varint32 at offset 4).
    private func writeMmkvV4Store(
        dir: URL,
        storeId: String,
        entries: [(String, MmkvTestValue)]
    ) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var payload: [UInt8] = []
        appendVarint32(0, to: &payload) // leading protobuf varint32 at offset 4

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

        // Meta v4: data[0..4] == 0, followed by payload
        var dataBytes: [UInt8] = [0, 0, 0, 0]
        dataBytes.append(contentsOf: payload)

        // 112-byte MMKVMetaInfo (m_crcDigest, m_version=4, m_sequence=1, m_vector=0, m_actualSize at [28..32])
        var crcBytes = [UInt8](repeating: 0, count: 112)
        func writeU32LE(_ val: UInt32, at offset: Int) {
            var le = val.littleEndian
            withUnsafeBytes(of: &le) { ptr in
                for i in 0..<4 {
                    crcBytes[offset + i] = ptr[i]
                }
            }
        }
        writeU32LE(crc32Ieee(payload), at: 0)
        writeU32LE(4, at: 4)
        writeU32LE(1, at: 8)
        writeU32LE(UInt32(payload.count), at: 28)

        try Data(dataBytes).write(to: dir.appendingPathComponent(storeId))
        try Data(crcBytes).write(to: dir.appendingPathComponent("\(storeId).crc"))
    }

    private func buildFullIosSandbox(root: URL) throws -> IosMigrationPathsModel {
        let docsDir = root.appendingPathComponent("Documents", isDirectory: true)
        let sqliteDir = docsDir.appendingPathComponent("SQLite", isDirectory: true)
        let asyncDir = root.appendingPathComponent("Library/Application Support/com.bayaan.app/RCTAsyncLocalStorage_V1", isDirectory: true)
        let appGroupDir = root.appendingPathComponent("AppGroup", isDirectory: true)
        let legacyMmkvDir = docsDir.appendingPathComponent("mmkv", isDirectory: true)

        try FileManager.default.createDirectory(at: sqliteDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: asyncDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: appGroupDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: legacyMmkvDir, withIntermediateDirectories: true)

        // 1. Legacy SQLite DBs (verse-annotations, playlists, adhkar, uploads, timestamps_v5, tafaseer, translations)
        try executeSqlite(
            at: sqliteDir.appendingPathComponent("verse-annotations.db"),
            sql: """
            CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL);
            CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, verse_keys TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE highlights (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL);
            INSERT INTO bookmarks VALUES ('bm-ios-1', '2:255', 2, 255, 1730000000000);
            INSERT INTO notes VALUES ('note-ios-1', '2:255', 2, 255, 'Swift live FFI note', '2:255,2:256', 1730000001000, 1730000002000);
            INSERT INTO highlights VALUES ('hl-ios-1', '1:1', 1, 1, 'yellow', 1730000003000);
            """
        )

        try executeSqlite(
            at: sqliteDir.appendingPathComponent("playlists.db"),
            sql: """
            CREATE TABLE user_playlists (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, color TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE playlist_items (id TEXT PRIMARY KEY, playlist_id TEXT NOT NULL, surah_id TEXT NOT NULL, reciter_id TEXT NOT NULL, rewayat_id TEXT, order_index INTEGER NOT NULL, added_at INTEGER NOT NULL);
            INSERT INTO user_playlists VALUES ('pl-ios-1', 'Evening', NULL, '#2E7D32', 1730000010000, 1730000010000);
            INSERT INTO playlist_items VALUES ('pi-ios-1', 'pl-ios-1', '67', '\(Self.mergedFromId)', 'hafs', 0, 1730000011000);
            """
        )

        try executeSqlite(
            at: sqliteDir.appendingPathComponent("adhkar.db"),
            sql: """
            CREATE TABLE dhikr_favorites (dhikr_id TEXT PRIMARY KEY, created_at INTEGER);
            CREATE TABLE dhikr_counts (dhikr_id TEXT PRIMARY KEY, count INTEGER NOT NULL, last_updated INTEGER);
            INSERT INTO dhikr_favorites VALUES ('morning-1', 1730000020000);
            INSERT INTO dhikr_counts VALUES ('morning:morning-1', 33, 1730000020000);
            """
        )

        // 2. iOS RCTAsyncLocalStorage_V1 with inline values + >1024 UTF-16 MD5 overflow file for `mushaf-settings`
        var recentPages: [[String: Any]] = []
        for page in 1...30 {
            recentPages.append([
                "page": page,
                "surahName": "Swift M10 Overflow Padding Entry \(page) — Ensuring UTF-16 > 1024",
                "timestamp": 1_730_000_000_000 + page * 1000
            ])
        }
        let mushafSettingsObj: [String: Any] = [
            "state": [
                "rewayah": "warsh",
                "showTajweed": true,
                "lightThemeId": "sand",
                "darkThemeId": "dark-amber",
                "viewMode": "reading",
                "recentPages": recentPages
            ],
            "version": 22
        ]
        let mushafSettingsData = try JSONSerialization.data(withJSONObject: mushafSettingsObj)
        let mushafSettingsJson = String(decoding: mushafSettingsData, as: UTF8.self)
        XCTAssertGreaterThan(mushafSettingsJson.utf16.count, 1024)

        let overflowFilename = md5Hex("mushaf-settings")
        try mushafSettingsData.write(to: asyncDir.appendingPathComponent(overflowFilename))

        let favRecitersJson = """
        {"state":{"favoriteReciterIds":["\(Self.mergedFromId)","rec-alafasy"],"favoriteReciters":{"\(Self.mergedFromId)":{"id":"\(Self.mergedFromId)","favoritedAt":1730001000000},"rec-alafasy":{"id":"rec-alafasy","favoritedAt":1730001001000}}},"version":0}
        """
        let recentlyPlayedJson = """
        {"state":{"recentTracks":[{"reciter":{"id":"\(Self.mergedFromId)"},"surah":{"id":18},"rewayatId":"hafs","progress":0.5,"duration":200.0,"timestamp":1730002000000}]},"version":0}
        """
        let downloadsJson = """
        {"state":{"downloads":[{"reciterId":"\(Self.mergedFromId)","surahId":1,"rewayatId":"hafs","filePath":"file:///var/mobile/Documents/001_\(Self.mergedFromId)_hafs.mp3","fileSize":0,"downloadDate":1730003000000,"status":"completed"}]},"version":0}
        """
        let adhkarSettingsJson = """
        {"state":{"showTranslation":true,"showTransliteration":false},"version":0}
        """
        let ambientStoreJson = """
        {"state":{"isEnabled":true,"currentSound":"rain","volume":0.5},"version":0}
        """

        let manifestDict: [String: Any] = [
            "mushaf-settings": NSNull(), // MD5 external overflow!
            "player-favorite-reciters-storage": favRecitersJson,
            "player-recently-played-storage": recentlyPlayedJson,
            "downloads-store": downloadsJson,
            "adhkar-settings": adhkarSettingsJson,
            "ambient-store": ambientStoreJson,
            "analytics-consent-store": "{\"state\":{\"analyticsEnabled\":true},\"version\":0}",
            "@bayaan_last_seen_version": "2.3.0"
        ]
        let manifestData = try JSONSerialization.data(withJSONObject: manifestDict)
        try manifestData.write(to: asyncDir.appendingPathComponent("manifest.json"))

        // 3. Authentic MMKVCore 2.4.0 Meta v4 stores (App Group primary + Documents/mmkv fallback)
        try writeMmkvV4Store(
            dir: appGroupDir,
            storeId: "i18n",
            entries: [("language_preference", .string("ar"))]
        )
        try writeMmkvV4Store(
            dir: appGroupDir,
            storeId: "mushaf-session",
            entries: [
                ("lastScreenWasMushaf", .bool(true)),
                ("lastReadPage", .double(293.0)),
                ("lastReadSurahId", .double(18.0))
            ]
        )
        try writeMmkvV4Store(
            dir: legacyMmkvDir,
            storeId: "tablet-sidebar",
            entries: [("collapsed", .bool(true))]
        )
        try writeMmkvV4Store(
            dir: appGroupDir,
            storeId: "mushaf-layouts",
            entries: [("cache_key", .string("disposable"))]
        )

        // 4. On-disk media (downloaded MP3 + QCF v4 font)
        try Data(repeating: 0xAA, count: 2048)
            .write(to: docsDir.appendingPathComponent("001_\(Self.mergedFromId)_hafs.mp3"))
        let qcfDir = docsDir.appendingPathComponent("qcf-fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: qcfDir, withIntermediateDirectories: true)
        try Data("qcf-v4".utf8).write(to: qcfDir.appendingPathComponent("p1-v4.ttf"))

        // 5. App Group UserDefaults JSON
        let appGroupDefaults = """
        {
          "widgets.pendingTasbeeh": [{"dhikrId": "subhanallah", "count": 33, "day": "2026-11-15", "reset": false}],
          "widgets.adhkarSession": {"period": "morning", "index": 2},
          "widgets.pendingEvents": [{"name": "widget_tap", "ts": 1730005000000}],
          "bayaanShareKey": [{"path": "/tmp/shared.mp3", "mimeType": "audio/mpeg", "fileName": "shared.mp3"}]
        }
        """

        return IosMigrationPathsModel(
            documentsDir: docsDir.path,
            sqliteDir: sqliteDir.path,
            asyncStorageDir: asyncDir.path,
            appGroupDir: appGroupDir.path,
            legacyDocumentsMmkvDir: legacyMmkvDir.path,
            appGroupDefaultsJson: appGroupDefaults,
            currentAppleLanguages: ["en-US"]
        )
    }

    // MARK: - Live FFI Tests

    func testIosFullMigrationViaLiveRustBridgeWithObserverProgressAndVerification() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_swift_m10_full_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let paths = try buildFullIosSandbox(root: root)
        let userDbUrl = root.appendingPathComponent("user_v4.db")
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine(userDbPath: userDbUrl.path)

        let observer = MigrationObserver()
        try engine.setObserver(observer)
        defer { try? engine.clearObserver() }

        XCTAssertTrue(engine.hasIosRnV2LegacyData(paths: paths))
        XCTAssertFalse(try engine.isRnV2MigrationCompleted())

        let report = try engine.migrateIosRnV2(paths: paths)
        XCTAssertEqual(report.bookmarksImported, 1)
        XCTAssertEqual(report.notesImported, 1)
        XCTAssertEqual(report.highlightsImported, 1)
        XCTAssertEqual(report.playlistsImported, 1)
        XCTAssertEqual(report.playlistItemsImported, 1)
        XCTAssertEqual(report.favoriteAdhkarImported, 1)
        XCTAssertEqual(report.favoriteRecitersImported, 2)
        XCTAssertEqual(report.listeningHistoryImported, 1)
        XCTAssertEqual(report.downloadsImported, 1)
        XCTAssertEqual(report.downloadSizesRecomputed, 1)
        XCTAssertEqual(report.widgetPendingTasbeehDrained, 1)
        // @ai-start
        // Queued analytics events stay in the live queue: the widget sync sends each of them once.
        XCTAssertEqual(report.widgetPendingEventsDrained, 0)
        // @ai-end
        XCTAssertEqual(report.shareHandoffsImported, 1)
        XCTAssertGreaterThan(report.reciterMergesApplied, 0)
        XCTAssertGreaterThan(report.totalImportedCount, 10)

        // Monotonic progress updates (0...10) + UserDataChanged emitted cleanly
        let progress = observer.progressEvents
        XCTAssertEqual(progress.count, 11)
        XCTAssertEqual(progress.first?.completed, 0)
        XCTAssertEqual(progress.last?.completed, 10)
        XCTAssertEqual(progress.last?.total, 10)
        XCTAssertFalse(observer.userDataEvents.isEmpty)

        XCTAssertTrue(try engine.isRnV2MigrationCompleted())
        let journal = try engine.listMigrationJournal()
        XCTAssertEqual(journal.count, 10)
        XCTAssertTrue(journal.allSatisfy { $0.status == "completed" })

        let verification = try engine.verifyIosRnV2Migration(paths: paths)
        XCTAssertTrue(verification.passed, "Mismatches: \(verification.mismatches)")
        XCTAssertTrue(verification.migrationCompleted)
        XCTAssertEqual(verification.journalStagesCompleted, 10)
        XCTAssertEqual(verification.journalStagesTotal, 10)
        XCTAssertEqual(verification.mediaContinuity.downloadedMp3FilesFound, 1)
        XCTAssertEqual(verification.mediaContinuity.downloadedMp3TotalBytes, 2048)
        XCTAssertEqual(verification.mediaContinuity.qcfV4FontsPreserved, 1)

        // Canonical Bayaan 4.0 state immediately hydrated from migrated MMKV v4 + MD5 overflow AsyncStorage
        let settings = try engine.getAppSettings()
        XCTAssertEqual(settings.language, .ar)
        XCTAssertEqual(engine.currentLanguage(), .ar)
        XCTAssertEqual(settings.rewayah, .warsh)
        XCTAssertEqual(settings.mushafScript, .madani1405)
        XCTAssertTrue(settings.tajweedEnabled)
        XCTAssertEqual(settings.readingThemeId, "sand")
        XCTAssertEqual(settings.darkReadingThemeId, "dark-amber")
        XCTAssertEqual(settings.viewMode, "list")
        XCTAssertTrue(settings.lastScreenWasMushaf)
        XCTAssertEqual(try engine.getPreference(key: "lastReadSurahId"), "18")

        let session = try engine.getMushafSessionState()
        XCTAssertEqual(session?.page, 293)
        XCTAssertEqual(session?.rewayah, .warsh)

        // Listening history fraction progress bug fixed & reciter merged
        let history = try engine.listListeningHistory(limit: 10)
        XCTAssertEqual(history.count, 1)
        XCTAssertEqual(history[0].reciterId, Self.mergedToId)
        XCTAssertEqual(history[0].durationMs, 200_000)
        XCTAssertEqual(history[0].positionMs, 100_000)

        // Fallback MMKV store read & disposable cache skipped
        XCTAssertEqual(try engine.getPreference(key: "tablet-sidebar.collapsed"), "true")
        XCTAssertNil(try engine.getPreference(key: "mmkv.mushaf-layouts.cache_key"))

        // Idempotency & post-upgrade edit protection
        _ = try engine.updateAppSettings(AppSettingsPatchModel(language: .en))
        let rerun = try engine.migrateIosRnV2(paths: paths)
        XCTAssertEqual(rerun.bookmarksImported, 0)
        XCTAssertEqual(rerun.downloadsImported, 0)
        XCTAssertEqual(try engine.getAppSettings().language, .en)
    }

    func testIosMidStageCancellationAndCrashResumeViaLiveRustBridge() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_swift_m10_resume_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let paths = try buildFullIosSandbox(root: root)
        let userDbUrl = root.appendingPathComponent("resumed_v4.db")

        // Pass 1: Cancel mid-flight at stage 3 via EngineObserver + cooperative EngineCancellationToken
        do {
            let engine1: any BayaanEngineProtocol = try UniFfiBayaanEngine(userDbPath: userDbUrl.path)
            let token = engine1.createCancellationToken()
            let cancellingObserver = MigrationObserver(cancelAtStage: 3, cancelToken: token)
            try engine1.setObserver(cancellingObserver)
            defer { try? engine1.clearObserver() }

            XCTAssertThrowsError(try engine1.migrateIosRnV2(paths: paths, cancel: token)) { err in
                XCTAssertEqual(err as? BayaanCoreModels.BayaanError, .cancelled)
            }
            XCTAssertFalse(try engine1.isRnV2MigrationCompleted())
            XCTAssertEqual(try engine1.listMigrationJournal().count, 3)
            let partialVerify = try engine1.verifyIosRnV2Migration(paths: paths)
            XCTAssertFalse(partialVerify.passed)
        }

        // Pass 2: Simulate cold relaunch on the same WAL UserDb and resume seamlessly to 10/10
        let engine2: any BayaanEngineProtocol = try UniFfiBayaanEngine(userDbPath: userDbUrl.path)
        let resumedReport = try engine2.migrateIosRnV2(paths: paths)
        XCTAssertEqual(resumedReport.bookmarksImported, 0) // already committed before cancel!
        XCTAssertEqual(resumedReport.playlistsImported, 0)
        XCTAssertEqual(resumedReport.downloadsImported, 1) // remaining stage imported cleanly!

        XCTAssertTrue(try engine2.isRnV2MigrationCompleted())
        XCTAssertEqual(try engine2.listMigrationJournal().count, 10)
        let verification = try engine2.verifyIosRnV2Migration(paths: paths)
        XCTAssertTrue(verification.passed, "Mismatches after resume: \(verification.mismatches)")
    }

    func testFreshInstallProbeWidgetKeyClassificationAndPreviewParity() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_swift_m10_fresh_\(UUID().uuidString)", isDirectory: true)
        let docsDir = root.appendingPathComponent("Documents", isDirectory: true)
        let sqliteDir = docsDir.appendingPathComponent("SQLite", isDirectory: true)
        let appGroupDir = root.appendingPathComponent("AppGroup", isDirectory: true)
        try FileManager.default.createDirectory(at: sqliteDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: appGroupDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // Only bundled/retired DBs and disposable caches exist -> MUST NOT trigger migration!
        for ignored in ["quran-search-v1.db", "timestamps_v3.db", "timestamps_v4.db", "dk_words.v2.db"] {
            try Data("ignored".utf8).write(to: sqliteDir.appendingPathComponent(ignored))
        }
        try writeMmkvV4Store(dir: appGroupDir, storeId: "mushaf-layouts", entries: [("k", .string("v"))])
        try writeMmkvV4Store(dir: appGroupDir, storeId: "mushaf-line-fits", entries: [("k", .string("v"))])

        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        let freshPaths = IosMigrationPathsModel(
            documentsDir: docsDir.path,
            sqliteDir: sqliteDir.path,
            asyncStorageDir: root.appendingPathComponent("NoAsync").path,
            appGroupDir: appGroupDir.path
        )
        XCTAssertFalse(engine.hasIosRnV2LegacyData(paths: freshPaths))

        let classified = engine.classifyWidgetPrefsKeys("""
        {"pendingTasbeeh":[],"adhkarSession":{},"pendingEvents":[],"config.42":{"id":1},"config.99":{"id":2}}
        """)
        XCTAssertEqual(classified.preservedConfigKeys, ["config.42", "config.99"])
        XCTAssertTrue(classified.drainableKeys.contains("pendingTasbeeh"))
        XCTAssertTrue(classified.drainableKeys.contains("adhkarSession"))
        // @ai-start
        // Queued analytics events stay in the live queue: the widget sync sends each of them once.
        XCTAssertFalse(classified.drainableKeys.contains("pendingEvents"))
        // @ai-end

        // PreviewBayaanEngine parity check
        #if DEBUG
        let preview = PreviewBayaanEngine()
        XCTAssertFalse(try preview.isRnV2MigrationCompleted())
        XCTAssertFalse(preview.hasIosRnV2LegacyData(paths: freshPaths))
        XCTAssertTrue(try preview.verifyIosRnV2Migration(paths: freshPaths).passed)
        #endif
    }
}
