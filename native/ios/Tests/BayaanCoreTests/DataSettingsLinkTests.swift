import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class DataSettingsLinkTests: XCTestCase {
    // MARK: - M8 & M9 Live-FFI Parity Suites (Wave 4A)

    @MainActor
    func testM8SettingsI18nStorageCatalogsThemesCreditsChangelogAndWhatsNewLiveFFI() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_m8_live_ffi")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. i18n Parity: 1,786 EN / 1,966 AR keys + RTL + digit localization & Latin letter-spacing.
        let parityReports = try engine.auditBundledEnArParity()
        XCTAssertEqual(parityReports.count, 8, "Expected all 8 canonical i18n namespaces")
        XCTAssertEqual(parityReports.reduce(0) { $0 + $1.enKeyCount }, 1956)
        XCTAssertEqual(parityReports.reduce(0) { $0 + $1.arKeyCount }, 2164)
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
            "clear-quran"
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
