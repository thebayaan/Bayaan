import BayaanCoreModels
import BayaanRustBridge
import CryptoKit
import Foundation
import XCTest

private final class RecordingEngineObserver: BayaanCoreModels.EngineObserver, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [BayaanCoreModels.EngineEvent] = []

    func onEngineEvent(_ event: BayaanCoreModels.EngineEvent) {
        lock.lock()
        recorded.append(event)
        lock.unlock()
    }

    var events: [BayaanCoreModels.EngineEvent] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

/// Live end-to-end Swift 6 -> UniFFI -> compiled Rust `libbayaan_ffi` integration tests.
///
/// Proves real cross-language runtime marshaling across all Rust workspace crates:
/// - `bayaan-quran`: 114 surahs / 6,236 verses & multi-language navigation parser
/// - `bayaan-i18n`: localized digit formatting & 20 language configs across `ar`, `fa`, `bn`, `ur`, `fr`
/// - `bayaan-audio`: deterministic single-owner AudioCoordinator, UnifiedAudioState, `setMicActive`, ambient, sleep timer, word audio
/// - `bayaan-content`: Rust download coordinator (`downloads.rs`), SHA-256 verification, retry backoff, orphan sweep, storage breakdown
/// - `bayaan-db`: persistent WAL-mode SQLite `UserDb` (bookmarks, notes, highlights, settings, mushaf session, Adhkar daily progress & streaks)
/// - `bayaan-mushaf`: phased cold launch (`openFast` + `hydrateBackground`), bounded `LowRam2Gb` cache stats & memory-pressure trim, 14 themes, 21 Tajweed rules
/// - `bayaan-hifz`: packed-LE Hifz session & recitation evaluation
final class RustFfiIntegrationTests: XCTestCase {
    func testLiveRustCoreIntrospectionAndFullQuranCatalog() throws {
        XCTAssertEqual(UniFfiBayaanEngine.rustCoreVersion(), "0.1.0")
        XCTAssertFalse(UniFfiBayaanEngine.bundledSqliteVersion().isEmpty)

        let engine = try UniFfiBayaanEngine.inMemory()
        let surahs = engine.surahs()
        XCTAssertEqual(surahs.count, 114)
        XCTAssertEqual(surahs.reduce(0) { $0 + Int($1.versesCount) }, 6236)
        XCTAssertEqual(surahs.first?.name, "Al-Fatihah")
        XCTAssertEqual(surahs.last?.name, "An-Nas")
        XCTAssertEqual(engine.supportedRewayat().count, 8)
        XCTAssertEqual(engine.supportedLanguages().count, 20)
        XCTAssertEqual(try engine.pageForVerse(script: .madani1421, verseKey: VerseKey(surah: 2, ayah: 255)), 42)
        XCTAssertEqual(try engine.pageForJuz(juz: 30, script: .madani1421), 582)
    }

    func testLiveRustPhasedColdLaunchOpenFastHydrateAndObserver() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_openfast_\(UUID().uuidString)", isDirectory: true)
        let dataRoot = tempDir.appendingPathComponent("bayaan_data", isDirectory: true)
        let localesEn = dataRoot.appendingPathComponent("locales/en", isDirectory: true)
        try FileManager.default.createDirectory(at: localesEn, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try #"{"hello":"Hydrated From Disk"}"#.write(
            to: localesEn.appendingPathComponent("common.json"),
            atomically: true,
            encoding: .utf8
        )

        let userDbPath = tempDir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine.openFast(
            dataRoot.path,
            userDbPath: userDbPath,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        XCTAssertFalse(engine.isHydrated(), "openFast must defer heavy asset loading until hydrateBackground")

        let observer = RecordingEngineObserver()
        try engine.setObserver(observer)

        let token = UniFfiBayaanEngine.makeCancellationToken()
        let report = try engine.hydrateBackground(cancel: token)
        XCTAssertTrue(engine.isHydrated())
        XCTAssertTrue(report.localesLoaded)
        XCTAssertEqual(engine.translate("common:hello"), "Hydrated From Disk")
        XCTAssertTrue(observer.events.contains { event in
            if case .assetsHydrated = event { return true }
            return false
        })

        // Memory pressure report returns typed eviction metrics
        let memReport = engine.onMemoryPressureReport()
        XCTAssertEqual(memReport.evictedPages, 0)

        try engine.clearObserver()
    }

    func testLiveRustFourteenReadingThemesTwentyOneTajweedAndLocalizationConfigs() throws {
        let engine = try UniFfiBayaanEngine.inMemory()

        // 1. Canonical 14 Reading Themes from Rust (7 light + 7 dark)
        let themes = engine.readingThemeDefinitions()
        XCTAssertEqual(themes.count, 14)
        let lightThemes = themes.filter { !$0.isDark }
        let darkThemes = themes.filter { $0.isDark }
        XCTAssertEqual(lightThemes.count, 7)
        XCTAssertEqual(darkThemes.count, 7)

        for canonical in BayaanReadingTheme.allCases {
            let def = canonical.definition(in: themes)
            XCTAssertNotNil(def, "Rust readingThemeDefinitions must provide \(canonical.rawValue)")
            XCTAssertEqual(def?.isDark, canonical.isDark)
        }
        XCTAssertEqual(BayaanReadingTheme.cream.definition(in: themes)?.backgroundHex.uppercased(), "#F4F3EC")
        XCTAssertEqual(BayaanReadingTheme.navy.definition(in: themes)?.backgroundHex.uppercased(), "#050B10")

        // 2. Canonical Tajweed Rule Definitions from Rust (21 rules)
        let tajweedRules = engine.tajweedRuleDefinitions()
        XCTAssertEqual(tajweedRules.count, 21)
        XCTAssertEqual(Set(tajweedRules.map(\.ruleId)).count, 21)
        XCTAssertTrue(tajweedRules.allSatisfy { !$0.key.isEmpty && !$0.colorHex.isEmpty })

        // 3. 20 Language Configs & RTL / Letter-Spacing Invariants from Rust
        let configs = engine.languageConfigs()
        XCTAssertEqual(configs.count, 20)
        let rtlCodes = Set(configs.filter(\.isRTL).map(\.code))
        XCTAssertEqual(rtlCodes, Set([.ar, .ur, .fa]))
        XCTAssertFalse(engine.languageConfig(for: .ar).allowsLetterSpacing)
        XCTAssertFalse(engine.languageConfig(for: .bn).allowsLetterSpacing)
        XCTAssertFalse(engine.languageConfig(for: .ta).allowsLetterSpacing)
        XCTAssertTrue(engine.languageConfig(for: .en).allowsLetterSpacing)

        let enRec = try engine.recommendedContent(for: .en)
        XCTAssertEqual(enRec.translationId, "clear-quran")
        XCTAssertTrue(enRec.needsTranslation)
        let arRec = try engine.recommendedContent(for: .ar)
        XCTAssertFalse(arRec.needsTranslation)
    }

    func testLiveRustDownloadCoordinatorSha256RetryAndOrphanSweep() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_downloads_\(UUID().uuidString)", isDirectory: true)
        let docsDir = tempDir.appendingPathComponent("Documents", isDirectory: true)
        let cachesDir = tempDir.appendingPathComponent("Caches", isDirectory: true)
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let engine = try UniFfiBayaanEngine.inMemory()

        // 1. QCF V4 font plan targets Documents/qcf-fonts/p42-v4.ttf
        let fontPlan = try engine.downloadPlanQcfFont(page: 42, documentsDir: docsDir.path)
        let fontSpec = try XCTUnwrap(fontPlan.specs.first)
        XCTAssertEqual(fontSpec.kind, .qcfFont)
        XCTAssertTrue(fontSpec.finalPath.hasSuffix("qcf-fonts/p42-v4.ttf"), fontSpec.finalPath)
        XCTAssertTrue(fontSpec.partPath.hasSuffix(".part"), fontSpec.partPath)

        // 2. Tilawa v1 bundle plan
        let tilawaBundle = engine.downloadPlanTilawaV1Bundle(docsDir: docsDir.path, includeSecondLook: true)
        XCTAssertGreaterThanOrEqual(tilawaBundle.specs.count, 2)

        // 3. Surah download plan with explicit server URL
        let surahPlan = try engine.downloadPlanSurahWithServer(
            serverUrl: "https://server8.mp3quran.net/afs",
            reciterId: "alafasy",
            rewayatId: "hafs",
            surah: 1,
            docsDir: docsDir.path
        )
        let surahSpec = try XCTUnwrap(surahPlan.specs.first)
        XCTAssertTrue(surahSpec.url.contains("001.mp3"))

        // 4. Enqueue -> Start -> Progress -> Pure-Rust SHA-256 verification (valid & corrupt .part)
        let payload = Data("bayaan-verified-download-bytes".utf8)
        let shaHex = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        let verifiedFinal = docsDir.appendingPathComponent("qcf-fonts/p42-v4.ttf").path
        let verifiedPart = verifiedFinal + ".part"
        let validSpec = DownloadSpecModel(
            taskId: "test-valid-sha",
            kind: .qcfFont,
            url: fontSpec.url,
            partPath: verifiedPart,
            finalPath: verifiedFinal,
            relativePath: "qcf-fonts/p42-v4.ttf",
            expectedBytes: UInt64(payload.count),
            expectedSha256: shaHex,
            allowCellular: true,
            metadataJson: "{}"
        )

        let queued = try engine.downloadEnqueue(spec: validSpec)
        XCTAssertEqual(queued.state, .pending)
        let started = try engine.downloadMarkStarted(taskId: validSpec.taskId)
        XCTAssertEqual(started.state, .downloading)
        let progressed = try engine.downloadOnProgress(
            taskId: validSpec.taskId,
            bytesDone: UInt64(payload.count),
            bytesTotal: UInt64(payload.count)
        )
        XCTAssertEqual(progressed?.bytesDone, UInt64(payload.count))

        // Write valid payload to partPath and verify Rust returns .commitAtomicRename
        try FileManager.default.createDirectory(
            at: URL(fileURLWithPath: verifiedPart).deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try payload.write(to: URL(fileURLWithPath: verifiedPart))
        let commitAction = try engine.downloadOnCompleted(
            taskId: validSpec.taskId,
            headerExpectedBytes: UInt64(payload.count)
        )
        switch commitAction {
        case let .commitAtomicRename(partPath, finalPath, verifiedBytes, actualSha):
            XCTAssertEqual(partPath, verifiedPart)
            XCTAssertEqual(finalPath, verifiedFinal)
            XCTAssertEqual(verifiedBytes, UInt64(payload.count))
            XCTAssertEqual(actualSha.lowercased(), shaHex)
        default:
            XCTFail("Expected commitAtomicRename for valid SHA-256 payload, got \(commitAction)")
        }

        // Write corrupt payload to another spec and verify Rust rejects with .deleteCorruptAndFail
        let corruptPart = docsDir.appendingPathComponent("qcf-fonts/p43-v4.ttf.part").path
        let corruptFinal = docsDir.appendingPathComponent("qcf-fonts/p43-v4.ttf").path
        let corruptSpec = DownloadSpecModel(
            taskId: "test-corrupt-sha",
            kind: .qcfFont,
            url: fontSpec.url,
            partPath: corruptPart,
            finalPath: corruptFinal,
            relativePath: "qcf-fonts/p43-v4.ttf",
            expectedBytes: UInt64(payload.count),
            expectedSha256: shaHex,
            allowCellular: true,
            metadataJson: "{}"
        )
        _ = try engine.downloadEnqueue(spec: corruptSpec)
        _ = try engine.downloadMarkStarted(taskId: corruptSpec.taskId)
        try Data("TAMPERED-CORRUPT-BYTES-XXXXXXX".utf8).write(to: URL(fileURLWithPath: corruptPart))
        let corruptAction = try engine.downloadOnCompleted(taskId: corruptSpec.taskId, headerExpectedBytes: nil)
        if case .deleteCorruptAndFail = corruptAction {
            // expected
        } else {
            XCTFail("Expected deleteCorruptAndFail on SHA-256 mismatch, got \(corruptAction)")
        }

        // 5. Exponential retry backoff & cancellation
        let retrySpec = DownloadSpecModel(
            taskId: "test-retry-task",
            kind: .surahAudio,
            url: surahSpec.url,
            partPath: docsDir.appendingPathComponent("001.mp3.part").path,
            finalPath: docsDir.appendingPathComponent("001.mp3").path,
            relativePath: "001.mp3",
            expectedBytes: nil,
            expectedSha256: nil,
            allowCellular: true,
            metadataJson: "{}"
        )
        _ = try engine.downloadEnqueue(spec: retrySpec)
        _ = try engine.downloadMarkStarted(taskId: retrySpec.taskId)
        let retryDecision = try engine.downloadOnFailed(
            taskId: retrySpec.taskId,
            errorCode: "timeout",
            errorMessage: "Timed out",
            httpStatus: 503
        )
        if case let .retry(delayMs, nextAttempt) = retryDecision {
            XCTAssertGreaterThan(delayMs, 0)
            XCTAssertEqual(nextAttempt, 2)
        } else {
            XCTFail("Expected transient 503 failure to return retry decision, got \(retryDecision)")
        }
        let cancelled = try engine.downloadCancel(taskId: retrySpec.taskId)
        XCTAssertEqual(cancelled.state, .cancelled)

        // 6. Orphan sweep protects com.apple.nsurlsessiond / io.sentry / sentry / bayaan-car / code_cache / androidx.work
        let protectedNames = engine.storageProtectedCacheExclusions()
        XCTAssertTrue(protectedNames.contains("com.apple.nsurlsessiond"))
        XCTAssertTrue(protectedNames.contains("io.sentry"))
        XCTAssertTrue(protectedNames.contains("sentry"))
        XCTAssertTrue(protectedNames.contains("bayaan-car"))
        XCTAssertTrue(protectedNames.contains("code_cache"))
        XCTAssertTrue(protectedNames.contains("androidx.work"))

        let stalePart = docsDir.appendingPathComponent("stale-orphan.mp3.part")
        try Data("orphan".utf8).write(to: stalePart)
        let protectedDir = cachesDir.appendingPathComponent("com.apple.nsurlsessiond", isDirectory: true)
        try FileManager.default.createDirectory(at: protectedDir, withIntermediateDirectories: true)
        let protectedFile = protectedDir.appendingPathComponent("keep.tmp")
        try Data("keep".utf8).write(to: protectedFile)

        let sweepPlan = try engine.downloadPlanOrphanSweep(docsDir: docsDir.path, cachesDir: cachesDir.path)
        XCTAssertTrue(sweepPlan.pathsToDelete.contains(where: { $0.hasSuffix("stale-orphan.mp3.part") }))
        XCTAssertFalse(sweepPlan.pathsToDelete.contains(where: { $0.contains("com.apple.nsurlsessiond") }))

        // 7. Storage usage breakdown
        let breakdown = try engine.storageUsageBreakdown(
            paths: StoragePathsModel(documentsDir: docsDir.path, cachesDir: cachesDir.path)
        )
        XCTAssertGreaterThan(breakdown.totalBytes, 0)
    }

    func testLiveRustAdhkarDailyProgressStreaksAndTimeWindow() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_adhkar_db_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let userDbPath = tempDir.appendingPathComponent("user.db").path
        let morningCtx = LocalTimeContext(
            nowUnixMs: 1_796_889_600_000,
            localYmd: "2026-12-10",
            localHour: 8,
            localWeekday: 5,
            tzOffsetMinutes: 0
        )
        let eveningCtx = LocalTimeContext(
            nowUnixMs: 1_796_925_600_000,
            localYmd: "2026-12-10",
            localHour: 18,
            localWeekday: 5,
            tzOffsetMinutes: 0
        )
        let nextDayCtx = LocalTimeContext(
            nowUnixMs: 1_796_979_600_000,
            localYmd: "2026-12-11",
            localHour: 9,
            localWeekday: 6,
            tzOffsetMinutes: 0
        )

        do {
            let writer = try UniFfiBayaanEngine(userDbPath: userDbPath)
            XCTAssertEqual(try writer.getAdhkarTimeWindow(time: morningCtx), .morning)
            XCTAssertEqual(try writer.getAdhkarTimeWindow(time: eveningCtx), .evening)

            let e1 = try writer.incrementAdhkarProgress(
                dhikrKey: "morning-adhkar:d1",
                time: morningCtx,
                targetCount: 2,
                wrapAtTarget: false
            )
            XCTAssertEqual(e1.count, 1)
            XCTAssertFalse(e1.completed)

            let e2 = try writer.incrementAdhkarProgress(
                dhikrKey: "morning-adhkar:d1",
                time: morningCtx,
                targetCount: 2,
                wrapAtTarget: false
            )
            XCTAssertEqual(e2.count, 2)
            XCTAssertTrue(e2.completed)

            let summary = try writer.getAdhkarDailySummary(time: morningCtx)
            XCTAssertEqual(summary.todayTotalTaps, 2)
            XCTAssertEqual(summary.todayCompletedItems, 1)
            XCTAssertGreaterThanOrEqual(summary.currentStreakDays, 1)
        }

        // Reopen UserDb on disk and verify daily progress & multi-day streak survive restart
        let reader = try UniFfiBayaanEngine(userDbPath: userDbPath)
        let persisted = try reader.getAdhkarDailySummary(time: morningCtx)
        XCTAssertEqual(persisted.todayTotalTaps, 2)
        XCTAssertEqual(persisted.entries.first?.dhikrKey, "morning-adhkar:d1")

        // Next day starts fresh for daily counts and builds a 2-day streak on increment
        let nextDayBefore = try reader.getAdhkarDailySummary(time: nextDayCtx)
        XCTAssertEqual(nextDayBefore.todayTotalTaps, 0)
        _ = try reader.incrementAdhkarProgress(
            dhikrKey: "morning-adhkar:d1",
            time: nextDayCtx,
            targetCount: 1,
            wrapAtTarget: false
        )
        let nextDayAfter = try reader.getAdhkarDailySummary(time: nextDayCtx)
        XCTAssertEqual(nextDayAfter.currentStreakDays, 2)

        // Reset date clears all counts for that day
        let cleared = try reader.resetAllAdhkarForDate("2026-12-11")
        XCTAssertGreaterThanOrEqual(cleared, 1)
        XCTAssertEqual(try reader.getAdhkarDailySummary(time: nextDayCtx).todayTotalTaps, 0)
    }

    func testLiveRustUnifiedAudioTransitionsAndMicMutualExclusion() throws {
        let engine = try UniFfiBayaanEngine.inMemory()

        let surahTrack = AudioTrack(
            id: "main-1",
            source: .main,
            title: "Al-Fatihah",
            subtitle: "Mishary Alafasy",
            artist: "Mishary Alafasy",
            url: "https://cdn.thebayaan.com/audio/001.mp3",
            durationMs: 45_000,
            surah: 1,
            ayah: 1
        )
        let loaded = try engine.audioUnifiedLoadQueue(
            source: .main,
            tracks: [surahTrack],
            startIndex: 0,
            autoPlay: true
        )
        XCTAssertEqual(loaded.activeChannel, .main)
        XCTAssertEqual(loaded.sessionMode, .playback)
        XCTAssertFalse(loaded.micActive)

        // Ambient overlay plays concurrently without stealing Main lock-screen channel
        let ambient = try engine.audioSetAmbient(soundId: .rain, volume: 0.6, enabled: true)
        XCTAssertEqual(ambient.activeChannel, .main)
        XCTAssertTrue(ambient.ambientMixer.tracks.contains { $0.soundId == .rain && $0.enabled })

        // Sleep timer sets minutes mode cleanly
        let timerSet = try engine.audioSetSleepTimer(mode: .minutes(15))
        XCTAssertEqual(timerSet.sleepTimer?.mode, .minutes(15))

        // Word-by-word pronunciation plays without clobbering Main queue metadata
        let wordPlay = try engine.audioPlayWord(verseKey: VerseKey(surah: 2, ayah: 255), position: 1, urlOverride: nil)
        XCTAssertEqual(wordPlay.wordState?.verseKey, VerseKey(surah: 2, ayah: 255))
        XCTAssertEqual(wordPlay.wordState?.position, 1)
        _ = try engine.audioStopWord()

        // Exclusive mic capture (`setMicActive(true)`) switches OS session to `.micCapture`
        // and pauses active playback channels + ambient overlay
        let micOn = try engine.setMicActive(true)
        XCTAssertTrue(micOn.micActive)
        XCTAssertEqual(micOn.sessionMode, .micCapture)
        XCTAssertTrue(micOn.effects.contains { effect in
            if case .configureAudioSession(let mode) = effect { return mode == .micCapture }
            return false
        })

        // Exiting mic capture (`setMicActive(false)`) releases `.micCapture`
        let micOff = try engine.setMicActive(false)
        XCTAssertFalse(micOff.micActive)
        XCTAssertNotEqual(micOff.sessionMode, .micCapture)

        let stoppedAmbient = try engine.audioStopAllAmbient()
        XCTAssertTrue(stoppedAmbient.ambientMixer.tracks.allSatisfy { !$0.enabled })
    }

    func testLiveRustUserDbSettingsAndMushafSessionPersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_settings_db_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let userDbPath = tempDir.appendingPathComponent("user.db").path

        do {
            let writer = try UniFfiBayaanEngine(userDbPath: userDbPath)
            let updated = try writer.updateAppSettings(
                AppSettingsPatchModel(
                    language: .ar,
                    readingThemeId: BayaanReadingTheme.parchment.rawValue,
                    darkReadingThemeId: BayaanReadingTheme.oled.rawValue,
                    mushafScript: .indoPak,
                    rewayah: .warsh,
                    tajweedEnabled: true,
                    playbackSpeed: 1.25
                )
            )
            XCTAssertEqual(updated.language, .ar)
            XCTAssertEqual(updated.mushafScript, .indoPak)
            XCTAssertEqual(updated.rewayah, .warsh)
            XCTAssertTrue(updated.tajweedEnabled)
            XCTAssertEqual(updated.playbackSpeed, 1.25, accuracy: 0.001)

            try writer.saveMushafSessionState(
                MushafSessionStateModel(
                    script: .indoPak,
                    rewayah: .warsh,
                    page: 42,
                    viewMode: "mushaf",
                    lastVerseKey: VerseKey(surah: 2, ayah: 255),
                    updatedAtMs: 1_796_889_600_000
                )
            )
            try writer.setPreference(key: "ui.accentColor", value: "indigo", updatedAtMs: 1_796_889_600_000)
        }

        // Fresh engine re-opened on same WAL UserDb reads exact persisted state
        let reader = try UniFfiBayaanEngine(userDbPath: userDbPath)
        let settings = try reader.getAppSettings()
        XCTAssertEqual(settings.language, .ar)
        XCTAssertEqual(settings.readingThemeId, BayaanReadingTheme.parchment.rawValue)
        XCTAssertEqual(settings.darkReadingThemeId, BayaanReadingTheme.oled.rawValue)
        XCTAssertEqual(settings.mushafScript, .indoPak)
        XCTAssertEqual(settings.rewayah, .warsh)
        XCTAssertTrue(settings.tajweedEnabled)
        XCTAssertEqual(settings.playbackSpeed, 1.25, accuracy: 0.001)

        let session = try reader.getMushafSessionState()
        XCTAssertEqual(session?.page, 42)
        XCTAssertEqual(session?.script, .indoPak)
        XCTAssertEqual(session?.rewayah, .warsh)
        XCTAssertEqual(session?.lastVerseKey, VerseKey(surah: 2, ayah: 255))
        XCTAssertEqual(try reader.getPreference(key: "ui.accentColor"), "indigo")
    }

    func testLiveRustLocalizationNumberFormattingAcrossScripts() throws {
        let engine = try UniFfiBayaanEngine.inMemory()

        engine.setLanguage(.ar)
        XCTAssertEqual(engine.currentLanguage(), .ar)
        XCTAssertEqual(engine.formatNumber(255), "٢٥٥")

        engine.setLanguage(.fa)
        XCTAssertEqual(engine.formatNumber(255), "۲۵۵")

        engine.setLanguage(.bn)
        XCTAssertEqual(engine.formatNumber(255), "২৫৫")

        // Urdu uses Latin digits per Rust bayaan-i18n registry
        engine.setLanguage(.ur)
        XCTAssertEqual(engine.formatNumber(255), "255")

        // French uses standard NBSP (\u{00A0}) grouping separator
        engine.setLanguage(.fr)
        XCTAssertEqual(engine.formatNumber(1234), "1\u{00A0}234")
    }

    func testLiveRustMultiLanguageNavigationCommandParser() throws {
        let engine = try UniFfiBayaanEngine.inMemory()

        XCTAssertEqual(
            engine.parseNavigationCommand(input: "2:255", script: .madani1421),
            .verse(VerseKey(surah: 2, ayah: 255))
        )
        // Turkish Juz command ("cüz 30")
        XCTAssertEqual(
            engine.parseNavigationCommand(input: "cüz 30", script: .madani1421),
            .juz(30)
        )
        // Bengali Para/Juz command ("পারা ৩০")
        XCTAssertEqual(
            engine.parseNavigationCommand(input: "পারা ৩০", script: .madani1421),
            .juz(30)
        )
        // Arabic page command
        XCTAssertEqual(
            engine.parseNavigationCommand(input: "صفحة 604", script: .madani1421),
            .page(604)
        )
    }

    func testLiveRustAudioCoordinatorTakeoverAndAdhkarControls() throws {
        let engine = try UniFfiBayaanEngine.inMemory()

        // 1. Load & start Main queue
        let mainTrack = AudioTrack(
            id: "main-1",
            source: .main,
            title: "Al-Fatihah",
            subtitle: "Mishary Alafasy",
            artist: "Mishary Alafasy",
            url: "https://cdn.thebayaan.com/audio/001.mp3",
            durationMs: 45_000,
            surah: 1,
            ayah: 1
        )
        let mainLoaded = engine.audioLoadQueue(source: .main, tracks: [mainTrack], startIndex: 0, autoPlay: true)
        XCTAssertEqual(mainLoaded.state.activeSource, .main)
        let mainReady = try engine.audioOnTrackReady(source: .main, durationMs: 45_000)
        XCTAssertEqual(mainReady.state.status, .playing)

        // 2. Paused Mushaf cue MUST NOT steal lock-screen ownership from Main (RN #503 guard)
        let mushafTrack = AudioTrack(
            id: "mushaf-2-255",
            source: .mushaf,
            title: "Al-Baqarah 2:255",
            subtitle: "Mushaf Follow-Along",
            artist: "Mishary Alafasy",
            url: "https://cdn.thebayaan.com/audio/002.mp3",
            durationMs: 60_000,
            surah: 2,
            ayah: 255
        )
        let cued = engine.audioLoadQueue(source: .mushaf, tracks: [mushafTrack], startIndex: 0, autoPlay: false)
        XCTAssertEqual(cued.state.activeSource, .main)

        // 3. Active Mushaf takeover cleanly claims lock screen and pauses Main
        let takeover = engine.audioLoadQueue(source: .mushaf, tracks: [mushafTrack], startIndex: 0, autoPlay: true)
        XCTAssertEqual(takeover.state.activeSource, .mushaf)
        XCTAssertTrue(takeover.effects.contains { effect in
            if case .pause(let source) = effect { return source == .main }
            return false
        })

        // 4. Structured Adhkar session supports Next / Previous remote controls (RN #468)
        let d1 = AudioTrack(
            id: "dhikr-1",
            source: .adhkar,
            title: "Morning Dhikr 1",
            subtitle: "Morning Adhkar",
            artist: "Hisnul Muslim",
            url: "https://cdn.thebayaan.com/adhkar/1.mp3",
            durationMs: 12_000
        )
        let d2 = AudioTrack(
            id: "dhikr-2",
            source: .adhkar,
            title: "Morning Dhikr 2",
            subtitle: "Morning Adhkar",
            artist: "Hisnul Muslim",
            url: "https://cdn.thebayaan.com/adhkar/2.mp3",
            durationMs: 14_000
        )
        let adhkar = try engine.audioStartAdhkarSession(
            categoryId: "morning",
            categoryTitle: "Morning Adhkar",
            items: [(d1, 1), (d2, 3)],
            startIndex: 0,
            autoPlay: true
        )
        XCTAssertEqual(adhkar.state.activeSource, .adhkar)
        XCTAssertTrue(adhkar.capabilities.canNext)
        XCTAssertFalse(adhkar.capabilities.canPrevious)

        let skipped = engine.audioDispatch(command: .skipNext)
        XCTAssertEqual(skipped.state.queueIndex, 1)
        XCTAssertTrue(skipped.capabilities.canPrevious)
        XCTAssertFalse(skipped.capabilities.canNext)
    }

    func testLiveRustWalUserDbDurabilityAndMushafCacheStats() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_swift_ffi_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let userDbPath = tempDir.appendingPathComponent("user.db").path
        let kursi = VerseKey(surah: 2, ayah: 255)

        do {
            let writer = try UniFfiBayaanEngine(
                userDbPath: userDbPath,
                initialLanguage: .en,
                memoryTier: .lowRam2Gb
            )

            // Verify LowRam2Gb Mushaf LRU cache ceiling == 6 pages (RN #482 invariant)
            let stats = writer.cacheStats()
            XCTAssertEqual(stats.capacity, 6)
            XCTAssertEqual(stats.livePages, 0)
            XCTAssertEqual(writer.onMemoryPressure(), 0)

            // Persist bookmark, note, and highlight to real WAL SQLite UserDb
            writer.addBookmark(
                Bookmark(
                    id: "bm-kursi",
                    verseKey: kursi,
                    pageNumber: 42,
                    label: "Ayat al-Kursi",
                    createdAtMs: 1_700_000_000_000
                )
            )
            writer.upsertNote(
                VerseNote(
                    id: "note-kursi",
                    verseKey: kursi,
                    body: "Persisted via Swift 6 -> Rust WAL SQLite",
                    tags: ["swift", "rust"],
                    updatedAtMs: 1_700_000_000_500
                )
            )
            writer.upsertHighlight(
                VerseHighlight(
                    id: "hl-kursi",
                    verseKey: kursi,
                    colorHex: "#FFE082",
                    updatedAtMs: 1_700_000_001_000
                )
            )
        }

        // Re-open fresh Rust BayaanEngine on the exact same user.db file to prove WAL durability
        let reader = try UniFfiBayaanEngine(userDbPath: userDbPath)
        let bookmarks = reader.listBookmarks()
        XCTAssertEqual(bookmarks.count, 1)
        XCTAssertEqual(bookmarks.first?.verseKey, kursi)
        XCTAssertEqual(bookmarks.first?.label, "Ayat al-Kursi")

        let note = reader.getNote(for: kursi)
        XCTAssertEqual(note?.body, "Persisted via Swift 6 -> Rust WAL SQLite")

        let highlights = reader.highlights(forSurah: 2)
        XCTAssertEqual(highlights.count, 1)
        XCTAssertEqual(highlights.first?.colorHex, "#FFE082")

        XCTAssertTrue(reader.removeBookmark(verseKey: kursi))
        XCTAssertTrue(reader.listBookmarks().isEmpty)
    }

    func testLiveRustContentReloadAdhkarRecitersTranslationsAndTafseer() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_swift_content_\(UUID().uuidString)", isDirectory: true)
        let dataRoot = tempDir.appendingPathComponent("bayaan_data", isDirectory: true)
        let dataDir = dataRoot.appendingPathComponent("data", isDirectory: true)
        let localesEn = dataRoot.appendingPathComponent("locales/en", isDirectory: true)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: localesEn, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try #"{"greeting":"Swift Live Rust"}"#.write(
            to: localesEn.appendingPathComponent("common.json"),
            atomically: true,
            encoding: .utf8
        )
        try #"""
        {
          "meta": {"total_categories": 1, "total_duas": 1},
          "categories": [{"id": "27", "title": "Morning and Evening", "broad_tags": ["daily"], "dhikr_count": 1}],
          "super_category_dhikr_ids": {"morning-adhkar": ["d1"], "evening-adhkar": ["d1"]},
          "super_category_audio_overrides": {"evening-adhkar": {"d1": "evening_d1.mp3"}},
          "adhkar": [{
            "id": "d1",
            "category_id": "27",
            "category_name": "Morning & Evening",
            "arabic": "سُبْحَانَ اللَّهِ",
            "translation": "Glory be to Allah",
            "transliteration": "SubhanAllah",
            "instruction": "Once",
            "repeat_count": 1,
            "audio_file": "morning_d1.mp3",
            "order_index": 1
          }]
        }
        """#.write(to: dataDir.appendingPathComponent("adhkar.json"), atomically: true, encoding: .utf8)

        try #"""
        [{
          "id": "alafasy",
          "name": "Mishary Rashid Alafasy",
          "rewayat": [{
            "id": "alafasy-hafs",
            "name": "Hafs A'n Assem",
            "style": "Murattal",
            "server": "https://server8.mp3quran.net/afs",
            "surah_total": 114,
            "surah_list": [1, 2, 114]
          }]
        }]
        """#.write(to: dataDir.appendingPathComponent("reciters-fallback.json"), atomically: true, encoding: .utf8)

        let engine = try UniFfiBayaanEngine.inMemory()
        let report = try engine.reloadAssetsDir(dataRoot.path)
        XCTAssertTrue(report.localesLoaded)
        XCTAssertTrue(report.adhkarLoaded)
        XCTAssertTrue(report.recitersLoaded)
        XCTAssertEqual(engine.translate("common:greeting"), "Swift Live Rust")

        // Adhkar 29 super-categories + audio override + Tasbih
        let supers = try engine.listAdhkarSuperCategories()
        XCTAssertEqual(supers.count, 29)
        let audioRef = try engine.resolveAdhkarAudio(superId: "evening-adhkar", dhikrId: "d1")
        XCTAssertEqual(audioRef?.audioFile, "evening_d1.mp3")
        let tasbih = try engine.incrementTasbih(
            dhikrId: "d1",
            superCategoryId: "morning-adhkar",
            dateYmd: "2026-12-06",
            nowMs: 1_000
        )
        XCTAssertTrue(tasbih.completed)
        XCTAssertEqual(try engine.getTasbihStats(todayYmd: "2026-12-06").todayTotalTaps, 1)

        // Reciters + URL builders + System Playlists
        XCTAssertEqual(
            try engine.buildSurahAudioUrl(reciterId: "alafasy", rewayahId: "alafasy-hafs", surah: 1),
            "https://server8.mp3quran.net/afs/001.mp3"
        )
        XCTAssertEqual(
            try engine.buildWbwWordAudioUrl(surah: 2, ayah: 255, position: 1),
            "https://audio.qurancdn.com/wbw/002_255_001.mp3"
        )
        XCTAssertEqual(
            try engine.buildTimestampsCdnUrl(rewayahId: "11", surah: 1),
            "https://cdn.thebayaan.com/timestamps/11/001.json?v=2"
        )
        XCTAssertEqual(engine.listSystemPlaylists().count, 12)

        // Multi-Translation + Multi-Tafseer + Recommended Content
        XCTAssertEqual(
            try engine.importTranslationJson(
                editionId: "saheeh",
                json: #"{"1:1":{"t":"In the name of Allah","f":{}}}"#
            ),
            1
        )
        XCTAssertEqual(engine.translationForVerse(verseKey: VerseKey(surah: 1, ayah: 1)), "In the name of Allah")
        XCTAssertEqual(
            try engine.importTafseerChapterJson(
                editionId: "169",
                surah: 1,
                json: #"{"tafsirs":[{"verse_key":"1:1","text":"<p>Tafseer commentary</p>"}]}"#
            ),
            1
        )
        XCTAssertEqual(engine.tafseerForVerse(verseKey: VerseKey(surah: 1, ayah: 1)), "Tafseer commentary")
        let recAr = try engine.recommendedContent(for: .ar)
        XCTAssertFalse(recAr.needsTranslation)
    }

    func testLiveRustHifzEnginePackedLeAndShareCardPlanner() throws {
        let refJson = #"""
        {
          "version": "ref-v3",
          "inventory": {"id": "tilawa-atomic-v3", "size": 38, "compact_tokens": "|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~"},
          "ayahs": [
            {"s": 1, "a": 1, "w": ["بِسْمِ","ٱللَّهِ","ٱلرَّحْمَـٰنِ","ٱلرَّحِيمِ"], "p": "بiسمi|لAهi|رaحمAنi|رaحIم", "o": [0, 6, 11, 19]}
          ]
        }
        """#
        let refData = Data(refJson.utf8)
        let hifz = try UniFfiHifzEngine(refBytes: refData)
        XCTAssertGreaterThan(hifz.referenceResidentBytes(), 0)

        let snap = try hifz.startSession(surah: 1, startAyah: 1, endAyah: 1, mode: .hideAll)
        XCTAssertEqual(snap.count, 4)

        // Packed little-endian Int16 PCM path (zero per-sample boxing)
        let silentPcmLe = Data(count: 8_000 * MemoryLayout<Int16>.size)
        let silentLe = try hifz.feedPcmChunkLe(silentPcmLe)
        XCTAssertEqual(silentLe.windowCount, 0)
        XCTAssertFalse(silentLe.isSpeech)

        // Mode toggle + hide-text + peekNextAyah
        let blurred = try hifz.setMode(.blurWords)
        XCTAssertEqual(blurred.count, 4)
        let hidden = try hifz.setHideText(true)
        XCTAssertEqual(hidden.count, 4)

        _ = try hifz.startSession(surah: 1, startAyah: 1, endAyah: 1, mode: .hideAll)
        try hifz.feedRecognizedText("بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ")
        let finalDiff = try hifz.finishSessionLe()
        XCTAssertEqual(finalDiff.summary.totalWords, 4)
        XCTAssertEqual(finalDiff.summary.correct, 4)
        XCTAssertEqual(finalDiff.summary.wrong, 0)

        // Share Card layout planner
        let themes = UniFfiShareCardPlanner.readingThemes()
        XCTAssertEqual(themes.count, 14)
        let wrapped = UniFfiShareCardPlanner.wrapWords(advanceWidths: [200, 200, 200], spaceWidth: 20, maxWidth: 450)
        XCTAssertEqual(wrapped.count, 2)
        let plan = UniFfiShareCardPlanner.planCard(
            FfiShareCardRequest(
                aspect: .square1x1,
                theme: .classic(mode: .dark),
                surahNumber: 1,
                surahName: "Al-Fatihah",
                ayahStart: 1,
                ayahEnd: 1,
                verse: FfiShareTextMeasure(wordWidths: [120, 110, 140, 130], spaceWidth: 24),
                translations: [],
                basmallahWidth: 0,
                surahNameWidth: 200,
                showWatermark: true,
                watermarkTextWidth: 160
            )
        )
        XCTAssertEqual(plan.width, 1080)
        XCTAssertEqual(plan.height, 1080)
        XCTAssertFalse(plan.overflow)
    }

    func testLiveRustUserDbV2AndMushafWave1SpreadAndRealAssets() throws {
        let engine = try UniFfiBayaanEngine.inMemory()

        let hl = try engine.setVerseHighlightColor(
            id: "hl-v2",
            verseKey: VerseKey(surah: 2, ayah: 255),
            color: .blue,
            pageNumber: 42,
            nowMs: 200
        )
        XCTAssertEqual(hl.colorHex, "#B0D4FF")

        // Mushaf Wave 1 spread pairing (stateless, works without DB)
        let spread = try engine.getPageSpread(script: .madani1421, page: 416)
        XCTAssertEqual(spread.rightPage, 415)
        XCTAssertEqual(spread.leftPage, 416)

        // Exercise real Mushaf shaping, slim Tajweed spans & Decorations when local assets-linked exists
        let worktreeRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // BayaanCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // ios
            .deletingLastPathComponent() // worktree root
        let localAssets = worktreeRoot.appendingPathComponent("assets-linked")
        let mainRepoAssets = worktreeRoot
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("bayaan-native/assets-linked")
        let repoAssets = FileManager.default.fileExists(atPath: localAssets.appendingPathComponent("mushaf").path)
            ? localAssets
            : mainRepoAssets
        if FileManager.default.fileExists(atPath: repoAssets.appendingPathComponent("mushaf").path) {
            let liveEngine = try UniFfiBayaanEngine.openAssetsDir(repoAssets.path)
            let shaped = try liveEngine.shapeMushafPage(
                script: .madani1421,
                page: 3,
                widthPx: 390,
                fontSizePx: 22,
                darkMode: true,
                tajweedEnabled: true
            )
            XCTAssertTrue(shaped.isShaped)
            XCTAssertEqual(shaped.lines.count, 15)
            XCTAssertTrue(shaped.lines.contains { !$0.tajweedSpans.isEmpty })

            // Verify slim Tajweed spans resolve via Rust tajweedRuleDefinitions()
            let rulesById = Dictionary(uniqueKeysWithValues: liveEngine.tajweedRuleDefinitions().map { ($0.ruleId, $0) })
            let firstSpan = shaped.lines.flatMap(\.tajweedSpans).first
            if let firstSpan {
                XCTAssertNotNil(rulesById[firstSpan.ruleId])
            }

            let dec = try liveEngine.getPageDecorations(script: .madani1421, page: 416)
            XCTAssertEqual(dec.sajdahMarkers.count, 1)
        }
    }
}
