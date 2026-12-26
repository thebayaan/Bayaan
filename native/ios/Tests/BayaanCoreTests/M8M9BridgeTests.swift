import BayaanCoreModels
import BayaanRustBridge
import BayaanUI
import Foundation
import SwiftUI
import XCTest

final class M8M9BridgeTests: XCTestCase {
    private func fridayContext() -> LocalTimeContext {
        LocalTimeContext(
            nowUnixMs: 1_797_426_000_000,
            localYmd: "2026-12-11",
            localHour: 14,
            localWeekday: 6,
            tzOffsetMinutes: 0
        )
    }

    private func bedtimeContext() -> LocalTimeContext {
        LocalTimeContext(
            nowUnixMs: 1_797_116_400_000,
            localYmd: "2026-12-07",
            localHour: 22,
            localWeekday: 2,
            tzOffsetMinutes: 0
        )
    }

    // MARK: - IR-AND-002: Android `bayaan_data/`, `bundledAssetsDir`, 6 Protected Caches & Orphan Sweep

    func testIRAnd002StorageExclusionsAndProtectedCachesLiveRust() throws {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()

        let protected = engine.storageProtectedCacheExclusions()
        XCTAssertEqual(
            protected,
            ["com.apple.nsurlsessiond", "io.sentry", "sentry", "bayaan-car", "code_cache", "androidx.work"]
        )

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_swift_ir_and_002_\(UUID().uuidString)", isDirectory: true)
        let docs = root.appendingPathComponent("files", isDirectory: true)
        let caches = root.appendingPathComponent("cache", isDirectory: true)
        let bayaanData = docs.appendingPathComponent("bayaan_data", isDirectory: true)
        let customAssets = docs.appendingPathComponent("apk_assets", isDirectory: true)
        try FileManager.default.createDirectory(at: bayaanData, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: customAssets, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: caches.appendingPathComponent("downloads"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try Data(repeating: 1, count: 4096).write(to: bayaanData.appendingPathComponent("search.db"))
        try Data(repeating: 2, count: 2048).write(to: customAssets.appendingPathComponent("mushaf.db"))
        try Data("user".utf8).write(to: docs.appendingPathComponent("note.txt"))
        try Data("stale".utf8).write(to: docs.appendingPathComponent("001.mp3.part"))
        try Data("cache-part".utf8).write(to: caches.appendingPathComponent("downloads/tr.part"))
        try Data(repeating: 3, count: 256).write(to: caches.appendingPathComponent("thumb.jpg"))

        for name in protected {
            let dir = caches.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(repeating: 9, count: 128).write(to: dir.appendingPathComponent("keep.dat"))
        }

        // Legacy 2-arg StoragePathsModel init MUST still compile and skip bayaan_data!
        let legacyBreakdown = try engine.storageUsageBreakdown(
            paths: StoragePathsModel(documentsDir: docs.path, cachesDir: caches.path)
        )
        XCTAssertEqual(legacyBreakdown.otherBytes, UInt64(4 + 5 + 2048))
        XCTAssertEqual(legacyBreakdown.cachesBytes, UInt64(256 + 10))

        // Additive bundledAssetsDir skips customAssets too!
        let explicitBreakdown = try engine.storageUsageBreakdown(
            paths: StoragePathsModel(
                documentsDir: docs.path,
                cachesDir: caches.path,
                sqliteDir: nil,
                bundledAssetsDir: customAssets.path
            )
        )
        XCTAssertEqual(explicitBreakdown.otherBytes, UInt64(4 + 5))
        XCTAssertEqual(explicitBreakdown.cachesBytes, UInt64(256 + 10))

        let sweep = try engine.downloadPlanOrphanSweepWithBundledAssets(
            docsDir: docs.path,
            cachesDir: caches.path,
            bundledAssetsDir: customAssets.path
        )
        XCTAssertTrue(sweep.pathsToDelete.contains(where: { $0.hasSuffix("001.mp3.part") }))
        XCTAssertTrue(sweep.pathsToDelete.contains(where: { $0.hasSuffix("tr.part") }))
        XCTAssertFalse(sweep.pathsToDelete.contains(where: { $0.contains("bayaan_data") }))
        XCTAssertFalse(sweep.pathsToDelete.contains(where: { $0.contains("apk_assets") }))

        let clearReport = engine.clearCacheDirectoryResilient(
            cachesDir: caches.path,
            bundledAssetsDir: customAssets.path
        )
        XCTAssertTrue(clearReport.errors.isEmpty)
        XCTAssertEqual(clearReport.reclaimedBytes, UInt64(256 + 10))
        for name in protected {
            XCTAssertTrue(FileManager.default.fileExists(atPath: caches.appendingPathComponent("\(name)/keep.dat").path))
        }

        XCTAssertEqual(engine.storageCategories().count, 5)
        let clearKeys = engine.storageClearPlayerCacheKeys()
        XCTAssertEqual(clearKeys.count, 5)
        XCTAssertTrue(clearKeys.contains("bayaan.mainPlayerSession.v1"))
        let formatted = engine.formatStorageBytes(bytes: 1_572_864, language: .en)
        XCTAssertEqual(formatted.value, "1.5")
        XCTAssertEqual(formatted.unit, .mb)
    }

    // MARK: - M8: i18n, 117 Translations + 20 Tafaseer, 14 Themes, 6 Credits/26 Items, 5 Changelogs, 21 WhatsNew

    func testM8I18nCatalogsThemesCreditsChangelogWhatsNewAndSettingsLiveRust() throws {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()

        // i18n parity & locale switch.
        let parity = try engine.auditBundledEnArParity()
        XCTAssertEqual(parity.count, 8)
        XCTAssertEqual(parity.reduce(0) { $0 + $1.baseKeyCount }, 1741)
        XCTAssertEqual(parity.reduce(0) { $0 + $1.enKeyCount }, 1786)
        XCTAssertEqual(parity.reduce(0) { $0 + $1.arKeyCount }, 1966)
        XCTAssertTrue(parity.allSatisfy(\.isClean))

        XCTAssertEqual(engine.shippedIosLanguages(), [.en, .ar])
        engine.setLanguage(.ar)
        XCTAssertTrue(engine.isCurrentLanguageRTL())
        let latinDigits = engine.translateWithLocalized(
            key: "settings:credits.items.contributors",
            params: [TranslationParam(key: "appName", value: "Bayaan 4.0")],
            localizeDigits: false
        )
        XCTAssertTrue(latinDigits.contains("4.0"))
        engine.setLanguage(.en)
        XCTAssertFalse(engine.isCurrentLanguageRTL())

        let resolvedPref = engine.resolveLanguagePreference(
            storedPreference: "system",
            deviceLocaleTags: ["ar-EG", "en-US"],
            shippedOnly: true
        )
        XCTAssertEqual(resolvedPref.resolvedLanguage, .ar)
        XCTAssertTrue(resolvedPref.isRTL)

        // 117 remote + 2 bundled translations, 20 tafaseer + bundled Ibn Kathir compact.
        let translations = try engine.listTranslationCatalog(language: .en)
        XCTAssertEqual(translations.count, 119)
        XCTAssertFalse(engine.isTranslationDeletable(editionId: "saheeh"))
        XCTAssertTrue(engine.isTranslationDeletable(editionId: "en.pickthall"))
        XCTAssertEqual(engine.translationLanguageCodesForPicker(codes: nil).count, 48)

        let tafaseer = try engine.listTafseerCatalog(language: .en)
        XCTAssertEqual(tafaseer.count, 20)
        let ibnKathir = engine.bundledIbnKathirMeta()
        XCTAssertEqual(ibnKathir.identifier, "169")
        XCTAssertEqual(ibnKathir.compactGroupCount, 1895)
        XCTAssertEqual(ibnKathir.compactBytes, 11_134_698)
        XCTAssertTrue(engine.defaultTranslationsTabIsTafseer(language: .ar))
        XCTAssertEqual(engine.tafseerStaticLanguages().count, 6)

        // 14 Reading Themes.
        XCTAssertEqual(engine.readingThemeDefinitions().count, 14)
        XCTAssertEqual(engine.pairedReadingThemeId(id: "default"), "dark-default")
        XCTAssertEqual(engine.switchReadingThemeMode(currentId: "sand", targetMode: .dark).mode, .dark)
        XCTAssertTrue(engine.needsDarkChipSubtleBorder(backgroundArgb: 0xFF0A0A0A))

        // 6 External Links, 6 Credits sections / 26 items, 5 Changelog releases, 21 WhatsNew pages.
        XCTAssertEqual(engine.settingsExternalLinks().count, 6)
        let rateUrls = engine.settingsResolveExternalLinkUrls(kind: .rateApp, platform: .ios)
        XCTAssertTrue(rateUrls.marksAsRatedBeforeOpen)
        XCTAssertTrue(rateUrls.primaryUrl.contains("6648769980"))

        let credits = engine.settingsCreditsSections()
        XCTAssertEqual(credits.count, 6)
        XCTAssertEqual(credits.reduce(0) { $0 + $1.items.count }, 26)

        let releases = try engine.settingsChangelogReleases()
        XCTAssertEqual(releases.count, 5)
        XCTAssertEqual(try engine.settingsLatestChangelogRelease().version, "2.3")
        XCTAssertEqual(engine.settingsChangelogDisplaySections().count, 3)

        XCTAssertEqual(engine.settingsWhatsNewAllPages().count, 21)
        XCTAssertEqual(engine.settingsWhatsNewFilterPages(lastSeenVersion: nil).count, 14)
        XCTAssertEqual(engine.settingsWhatsNewFilterPages(lastSeenVersion: "2.2").count, 7)
        let launch = try engine.settingsEvaluateWhatsNewForCurrentUser(currentVersion: "2.3")
        if case let .showModal(pages) = launch {
            XCTAssertEqual(pages.count, 14)
        } else {
            XCTFail("Expected .showModal(14 pages) on fresh install")
        }

        // Privacy / Analytics & Split-View metadata.
        let pre = engine.settingsEvaluateAnalyticsPolicy(
            buildAnalyticsEnabled: true,
            hasHydrated: false,
            userAnalyticsEnabled: true,
            posthogAttached: true
        )
        XCTAssertFalse(pre.isConsentGranted)
        XCTAssertFalse(pre.isSentryEnabled)
        XCTAssertEqual(
            engine.settingsSentryReleaseTag(appId: "com.bayaan.app", semanticVersion: "2.3.0", buildNumber: "700"),
            "com.bayaan.app@2.3.0+700"
        )
        let about = engine.settingsAboutMetadata()
        XCTAssertEqual(about.featureKeys.count, 7)
        XCTAssertEqual(about.comingSoonKeys.count, 5)
        XCTAssertEqual(about.subpageRoutes.count, 10)
        XCTAssertTrue(engine.settingsIsSplitViewActive(isTablet: true, widthPt: 1024))
    }

    // MARK: - M9 & IR-AND-003: Shell, Deep Links, Widgets, Tasbeeh & CarPlay / Android Auto

    func testM9ShellDeepLinksWidgetsAndCarSnapshotLiveRust() throws {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        let fri = fridayContext()

        // 5 Primary Tabs (HIFZ_TAB_ENABLED == false, zero Khatmah) & 32 Registered Sheets.
        let tabs = engine.shellPrimaryTabs()
        XCTAssertEqual(tabs.map(\.id), [.home, .surahs, .search, .collection, .settings])
        XCTAssertFalse(engine.shellHifzTabEnabled())
        XCTAssertTrue(engine.shellIsForbiddenRoute("bayaan://hifz"))
        XCTAssertTrue(engine.shellIsForbiddenRoute("/(tabs)/khatmah"))
        XCTAssertEqual(engine.shellRegisteredSheets().count, 32)
        if case let .retired(replacement) = engine.shellClassifySheetId("word-detail") {
            XCTAssertEqual(replacement, "verse-actions")
        } else {
            XCTFail("Expected retired classification for word-detail")
        }

        // Canonical Deep-Link Router (cold vs warm + Universal Link + Widget Command).
        let cold = try engine.parseDeepLinkWithContext("bayaan://mushaf?page=42", isInitial: true)
        XCTAssertEqual(cold.pattern, .mushafQuery)
        let warm = try engine.parseDeepLinkWithContext("bayaan://mushaf?page=42", isInitial: false)
        XCTAssertEqual(warm.pattern, .mushafPage)
        let verse = try engine.parseDeepLink("https://app.thebayaan.com/quran/2/255?rewayah=warsh")
        XCTAssertEqual(verse.pattern, .quranVerse)
        XCTAssertEqual(verse.source, .universalLink)
        let cmd = try engine.parseWidgetCommand("bayaan://widget/playTrack?surah=18&ayah=10")
        XCTAssertEqual(cmd, .playTrack(surahId: 18, reciterId: nil, rewayatId: nil, ayah: 10))

        // Widget Snapshot (14 iOS / 12 Android Glance / 5 Config / 2 Controls / 2 Live Activities).
        let widget = try engine.buildWidgetSnapshot(time: bedtimeContext())
        XCTAssertEqual(widget.coveredIosWidgets.count, 14)
        XCTAssertEqual(widget.coveredAndroidGlanceWidgets.count, 12)
        XCTAssertEqual(widget.configurableWidgets.count, 5)
        XCTAssertNotNil(widget.bundle)
        XCTAssertFalse(widget.snapshotJson.isEmpty)
        XCTAssertFalse(widget.contentJson.isEmpty)
        XCTAssertFalse(widget.catalogJson.isEmpty)
        let widgetCoverage = try engine.widgetValidateSnapshotCoverage(time: bedtimeContext())
        XCTAssertTrue(widgetCoverage.isComplete)
        XCTAssertTrue(widgetCoverage.errors.isEmpty)

        // Pending Tasbeeh Drain.
        let drained = try engine.drainPendingWidgetTasbeeh(
            pendingJson: #"[{"dhikrId":"91","count":4,"day":"2026-12-11","reset":false}]"#,
            time: fri
        )
        XCTAssertEqual(drained, 4)

        // CarPlay & Android Auto Snapshot (`IR-AND-003`).
        let loadedReciters = try engine.loadRecitersJson(
            #"[{"id":"rec-alafasy","name":"Mishary Alafasy","slug":"mishary-alafasy","image_url":"https://cdn.thebayaan.com/reciters/alafasy.jpg","rewayat":[{"id":"rw-alafasy","name":"Hafs A'n Assem","style":"Murattal","server":"https://cdn.thebayaan.com/audio/alafasy/","surah_total":114,"surah_list":[1,18,36,67]}]}]"#
        )
        XCTAssertEqual(loadedReciters, 1)
        let car = try engine.carBuildSnapshot(time: fri)
        XCTAssertEqual(car.tabs, [.home, .library, .reciters, .surahs])
        XCTAssertEqual(car.surahArtworkBase, "https://cdn.thebayaan.com/assets/car/surah/")
        XCTAssertEqual(car.surahsCount, 114)
        XCTAssertEqual(car.surahs.count, 114)
        XCTAssertEqual(car.juz30Groups.count, 30)
        XCTAssertLessThanOrEqual(car.reciters.count, 250)
        XCTAssertLessThanOrEqual(car.searchRecents.count, 6)
        XCTAssertNotNil(car.voiceSearch)
        XCTAssertTrue(car.voiceSearch?.listAliases.keys.contains("loved") == true)
        XCTAssertFalse(car.snapshotJson.isEmpty)

        let carCoverage = try engine.carValidateSnapshotCoverage(time: fri)
        XCTAssertTrue(carCoverage.isValid)
        XCTAssertEqual(carCoverage.juz30Count, 30)
        XCTAssertEqual(
            engine.carBuildSurahArtworkUrl(baseOverride: nil, surahId: 18),
            "https://cdn.thebayaan.com/assets/car/surah/18.png"
        )
        XCTAssertEqual(
            engine.carBuildSurahArtworkUrlForStyle(baseOverride: nil, surahId: 18, isLight: true),
            "https://cdn.thebayaan.com/assets/car/surah/18-light.png"
        )
        XCTAssertEqual(
            engine.carBuildSurahArtworkUrlForStyle(baseOverride: nil, surahId: 18, isLight: false),
            "https://cdn.thebayaan.com/assets/car/surah/18.png"
        )
        let voiceMatches = try engine.carVoiceSearch(
            query: "Al-Kahf",
            artistHint: nil,
            wantsPlaylist: false,
            shuffle: false,
            maxResults: 5,
            time: fri
        )
        XCTAssertFalse(voiceMatches.isEmpty)

        // PreviewBayaanEngine parity smoke check.
        #if DEBUG
        let preview = PreviewBayaanEngine()
        XCTAssertEqual(preview.storageProtectedCacheExclusions().count, 6)
        XCTAssertEqual(preview.shellPrimaryTabs().count, 5)
        XCTAssertFalse(preview.shellHifzTabEnabled())
        XCTAssertEqual(
            preview.storageCategories().map(\.colorHex),
            ["#007AFF", "#34C759", "#FF9500", "#8E8E93", "#E5E5EA"]
        )
        XCTAssertEqual(
            preview.carBuildSurahArtworkUrl(baseOverride: nil, surahId: 18),
            "https://cdn.thebayaan.com/assets/car/surah/18.png"
        )
        XCTAssertEqual(
            preview.carBuildSurahArtworkUrlForStyle(baseOverride: nil, surahId: 18, isLight: true),
            "https://cdn.thebayaan.com/assets/car/surah/18-light.png"
        )
        #endif
    }

    func testRound2RemediationAllM8AndM9FixesLiveRust() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_swift_round2_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()

        // M8-B1: Multi-page Tafseer chapter import retains ALL pages + cross-page groups.
        let p1 = #"{"tafsirs":[{"verse_key":"2:1","text":"<p>Page 1 ayah 1</p>"},{"verse_key":"2:2","text":"<p>Group leader</p>"}],"pagination":{"next_page":2}}"#
        let p2 = #"{"tafsirs":[{"verse_key":"2:3","text":""},{"verse_key":"2:4","text":"<p>Page 2 ayah 4</p>"}],"pagination":{"next_page":null}}"#
        XCTAssertEqual(try engine.tafseerChapterNextPage(pageJson: p1), 2)
        XCTAssertNil(try engine.tafseerChapterNextPage(pageJson: p2))
        let importedCount = try engine.importTafseerChapterPagesJson(
            editionId: "169",
            surah: 2,
            pagesJson: [p1, p2]
        )
        XCTAssertEqual(importedCount, 4)
        let v3 = try engine.fetchVerseTafaseer(surah: 2, ayah: 3, editionIds: ["169"])
        XCTAssertEqual(v3.count, 1)
        XCTAssertEqual(v3[0].fromAyah, 2)
        XCTAssertEqual(v3[0].toAyah, 3)
        XCTAssertTrue(v3[0].plainText.contains("Group leader"))
        let v4 = try engine.fetchVerseTafaseer(surah: 2, ayah: 4, editionIds: ["169"])
        XCTAssertEqual(v4.count, 1)
        XCTAssertTrue(v4[0].plainText.contains("Page 2 ayah 4"))

        // @ai-start
        // An edition counts as installed only when all 114 surahs are saved.
        for surah in UInt16(1)...114 where surah != 2 {
            _ = try engine.importTafseerChapterJson(editionId: "169", surah: surah, json: #"{"tafsirs":[]}"#)
        }
        // @ai-end

        // M8-M2: Deleting bundled Ibn Kathir ("169") transitions catalog state to .available.
        let beforeDel = try engine.listTafseerCatalog(language: .en).first(where: { $0.identifier == "169" })
        XCTAssertEqual(beforeDel?.installState, .bundled)
        XCTAssertTrue(try engine.deleteDownloadedTafseer(editionId: "169"))
        let afterDel = try engine.listTafseerCatalog(language: .en).first(where: { $0.identifier == "169" })
        XCTAssertEqual(afterDel?.installState, .available)

        // M8-08 & M8-M5: Clear Quran single-line title + localized EN/AR language picker sorting.
        let clearQuran = try engine.listTranslationCatalog(language: .en).first(where: { $0.identifier == "clear-quran" })
        XCTAssertEqual(clearQuran?.name, "The Clear Quran")
        XCTAssertEqual(clearQuran?.englishName, "The Clear Quran")

        let enOrder = engine.translationLanguageCodesForPicker(codes: nil, language: .en)
        XCTAssertEqual(enOrder.count, 48)
        XCTAssertEqual(enOrder.first, "en")
        XCTAssertEqual(enOrder[1], "sq") // Albanian right after English
        XCTAssertEqual(engine.translationLanguageDisplayName(code: "sq", language: .en), "Albanian")
        XCTAssertEqual(engine.translationLanguageDisplayName(code: "sq", language: .ar), "الألبانية")
        let arSubset = engine.translationLanguageCodesForPicker(
            codes: ["ja", "fr", "ar", "sq", "es", "en"],
            language: .ar
        )
        XCTAssertEqual(arSubset, ["en", "es", "sq", "ar", "fr", "ja"])

        // M8-M1: Storage summary excludes QCF fonts from downloadsBytes & accounts recitation + tilawa-models.
        let docs = dir.appendingPathComponent("docs")
        let caches = dir.appendingPathComponent("caches")
        try FileManager.default.createDirectory(at: docs.appendingPathComponent("qcf-fonts"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: docs.appendingPathComponent("recitation"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: docs.appendingPathComponent("tilawa-models"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 4_000).write(to: docs.appendingPathComponent("001_mishary_hafs.mp3"))
        try Data(repeating: 2, count: 9_000).write(to: docs.appendingPathComponent("qcf-fonts/p1-v4.ttf"))
        try Data(repeating: 3, count: 2_000).write(to: docs.appendingPathComponent("recitation/m1.onnx"))
        try Data(repeating: 4, count: 1_000).write(to: docs.appendingPathComponent("tilawa-models/m0.onnx"))
        let storageSummary = engine.storageUsageSummaryForDevice(
            paths: StoragePathsModel(documentsDir: docs.path, cachesDir: caches.path, sqliteDir: nil, bundledAssetsDir: nil),
            deviceTotalBytes: 100_000,
            deviceFreeBytes: 50_000
        )
        XCTAssertEqual(storageSummary.disk.surahAudioBytes, 4_000)
        XCTAssertEqual(storageSummary.disk.qcfFontsBytes, 9_000)
        XCTAssertEqual(storageSummary.disk.tilawaModelsBytes, 3_000)
        XCTAssertEqual(storageSummary.usage.downloadsBytes, 4_000)
        XCTAssertEqual(storageSummary.tilawaModelsSubdir, "recitation")

        // M8-B3 & M9-M5: Persisted Mushaf settings & per-language readingAidsByLanguage.{en,ar}.
        let patched = try engine.updateAppSettings(
            AppSettingsPatchModel(
                appearanceMode: "dark",
                pageDesign: "fullscreen",
                arabicTextWeight: "bold",
                showThemes: true,
                showWbw: true,
                viewMode: "list",
                scrollDirection: "vertical",
                lastScreenWasMushaf: true
            )
        )
        XCTAssertEqual(patched.appearanceMode, "dark")
        XCTAssertEqual(patched.pageDesign, "fullscreen")
        XCTAssertEqual(patched.arabicTextWeight, "bold")
        XCTAssertTrue(patched.showThemes)
        XCTAssertTrue(patched.showWbw)
        XCTAssertEqual(patched.viewMode, "list")
        XCTAssertEqual(patched.scrollDirection, "vertical")
        XCTAssertTrue(patched.lastScreenWasMushaf)

        let enDefaults = try engine.getReadingAidsForLanguage(.en)
        XCTAssertTrue(enDefaults.showTranslation)
        XCTAssertFalse(enDefaults.showTransliteration)
        XCTAssertTrue(enDefaults.wbwShowTranslation)
        XCTAssertFalse(enDefaults.wbwShowTransliteration)
        let arDefaults = try engine.getReadingAidsForLanguage(.ar)
        XCTAssertFalse(arDefaults.showTranslation)
        XCTAssertFalse(arDefaults.wbwShowTranslation)
        _ = try engine.updateReadingAidsForLanguage(.ar, patch: ReadingAidsPatchModel(showTranslation: true))
        XCTAssertTrue(try engine.getReadingAidsForLanguage(.ar).showTranslation)
        XCTAssertTrue(try engine.getReadingAidsForLanguage(.en).wbwShowTranslation)

        // M8-m2 & M8-M4: Canonical Reading Theme names & Surah 114 preview content.
        for def in engine.readingThemeDefinitions() {
            XCTAssertEqual(engine.readingThemeEnglishLabel(id: def.id), def.name)
        }
        let themePreview = engine.readingThemePreviewContent(rewayah: .hafs)
        XCTAssertEqual(themePreview.surahNumber, 114)
        XCTAssertEqual(themePreview.verses.count, 6)
        XCTAssertFalse(themePreview.basmala.isEmpty)

        // M8-B2: Telemetry config & headless background mount gating.
        let telemetry = engine.settingsTelemetryConfig()
        XCTAssertEqual(telemetry.posthogHost, "https://us.i.posthog.com")
        XCTAssertEqual(telemetry.posthogFlushAt, 20)
        XCTAssertEqual(telemetry.errorBoundaryMaxSessionRetries, 2)
        let bgMount = engine.settingsAnalyticsLifecycleOnMount(initialState: .background)
        XCTAssertTrue(bgMount.nowBackgrounded)
        XCTAssertNil(bgMount.emittedEvent)

        // M9-M2 & M9-m3: Widget snapshot channel gating, persisted theme, opening text, artwork, and IPC parsers.
        try engine.saveMushafSessionState(
            MushafSessionStateModel(
                script: .madani1421,
                rewayah: .hafs,
                page: 293,
                viewMode: "mushaf",
                lastVerseKey: VerseKey(surah: 18, ayah: 1),
                updatedAtMs: 1_797_426_000_000
            )
        )
        let fri = LocalTimeContext(
            nowUnixMs: 1_797_426_000_000,
            localYmd: "2026-12-11",
            localHour: 14,
            localWeekday: 6,
            tzOffsetMinutes: 0
        )
        let widgetSnap = try engine.buildWidgetSnapshotWithOptions(
            time: fri,
            options: WidgetSnapshotOptionsModel(
                cachedSurahArtworkIds: [1, 18, 36],
                cachedReciterArtworkIds: ["rec-mishary"],
                configuredPlaySurahControlId: 18,
                adhkarFeatureEnabled: true,
                bedtimeFeatureEnabled: false,
                lastReadOpeningTextOverride: "ٱلْحَمْدُ لِلَّهِ ٱلَّذِىٓ أَنزَلَ"
            )
        )
        XCTAssertEqual(widgetSnap.bundle?.snapshot.theme, .dark)
        XCTAssertEqual(widgetSnap.bundle?.snapshot.lastRead?.openingText, "ٱلْحَمْدُ لِلَّهِ ٱلَّذِىٓ أَنزَلَ")
        XCTAssertEqual(widgetSnap.bundle?.controls.playSurahControl.surahId, 18)

        let reqs = engine.widgetParseArtworkRequests(
            rawJson: #"{"surahIds":[18,36],"reciterIds":["mishary"]}"#
        )
        XCTAssertEqual(reqs.surahIds, [18, 36])
        XCTAssertEqual(reqs.reciterIds, ["mishary"])
        XCTAssertEqual(engine.widgetDefaultArtworkSurahIds(), [1, 18, 36, 56, 67])
        XCTAssertEqual(engine.widgetSurahArtworkFilename(surahId: 18), "surah-18.jpg")
        XCTAssertEqual(engine.widgetReciterArtworkFilename(reciterId: "rec/mishary"), "reciter-rec_mishary.jpg")
        let pendingEvents = engine.widgetParsePendingEvents(
            rawJson: #"[{"name":"adhkar_session_completed","props":{"period":"morning"},"completedAtMs":1797426000000}]"#
        )
        XCTAssertEqual(pendingEvents.count, 1)
        XCTAssertEqual(pendingEvents[0].name, "adhkar_session_completed")
        XCTAssertEqual(pendingEvents[0].completedAtMs, 1_797_426_000_000)
    }

    @MainActor
    func testRound3SwiftM8AndM9RemediationInvariantsLiveRust() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_swift_round3_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let userDbPath = dir.appendingPathComponent("user.db").path

        // 1. M8-R2-B1: Fresh Dark-mode launch stays .navy across refreshFromEngine(),
        //    daytime .parchment in .system re-opens as the saved dark theme on Dark iOS,
        //    Dark -> Auto on Light iOS returns to .parchment, and BayaanThemeModifier passes nil for .system.
        do {
            let darkEngine = try UniFfiBayaanEngine(userDbPath: userDbPath)
            let darkStore = AppSettingsStore(
                engine: darkEngine,
                deviceLocaleTags: ["en-US"],
                initialSystemIsDark: true
            )
            XCTAssertEqual(darkStore.appearanceMode, .system)
            XCTAssertEqual(darkStore.readingTheme, .navy)
            // Simulate UserDataChanged([.settings]) + AssetsHydrated refreshes post-boot:
            darkStore.refreshFromEngine(deviceLocaleTags: ["en-US"])
            XCTAssertEqual(darkStore.appearanceMode, .system)
            XCTAssertEqual(darkStore.readingTheme, .navy)

            // Switch to Light OS under .system and pick daytime Parchment:
            _ = darkStore.syncReadingThemeForSystemAppearance(systemIsDark: false)
            XCTAssertEqual(darkStore.readingTheme, .cream)
            darkStore.readingTheme = .parchment
            XCTAssertEqual(darkStore.appearanceMode, .system)
            XCTAssertEqual(darkStore.readingTheme, .parchment)
        }

        // @ai-start
        // Cold-launch reopen on Dark iOS: light and dark themes are separate choices, so the daytime
        // .parchment leaves the saved dark theme (.navy) alone.
        do {
            let reopenDarkEngine = try UniFfiBayaanEngine(userDbPath: userDbPath)
            let reopenedDark = AppSettingsStore(
                engine: reopenDarkEngine,
                deviceLocaleTags: ["en-US"],
                initialSystemIsDark: true
            )
            XCTAssertEqual(reopenedDark.appearanceMode, .system)
            XCTAssertEqual(reopenedDark.readingTheme, .navy)
            reopenedDark.refreshFromEngine(deviceLocaleTags: ["en-US"])
            XCTAssertEqual(reopenedDark.readingTheme, .navy)

            // Dark -> Auto on Light iOS returns to the saved light theme:
            _ = reopenedDark.setAppearanceMode(.dark, systemIsDark: false)
            reopenedDark.readingTheme = .navy
            XCTAssertEqual(reopenedDark.appearanceMode, .dark)
            let resolvedOnLight = reopenedDark.setAppearanceMode(.system, systemIsDark: false)
            XCTAssertEqual(reopenedDark.appearanceMode, .system)
            XCTAssertEqual(resolvedOnLight, .parchment)
            XCTAssertEqual(reopenedDark.readingTheme, .parchment)
        }
        // @ai-end

        // Cold-launch "system" Arabic locale stays "system" across refreshFromEngine().
        do {
            let arEngine = try UniFfiBayaanEngine.inMemory()
            let arStore = AppSettingsStore(
                engine: arEngine,
                deviceLocaleTags: ["ar-EG", "en-US"],
                initialSystemIsDark: false
            )
            XCTAssertEqual(arStore.languagePreference, "system")
            XCTAssertEqual(arStore.language, .ar)
            XCTAssertEqual(arStore.layoutDirection, .rightToLeft)
            arStore.refreshFromEngine(deviceLocaleTags: ["ar-EG", "en-US"])
            XCTAssertEqual(arStore.languagePreference, "system")
            XCTAssertEqual(arStore.language, .ar)
        }

        XCTAssertNil(BayaanThemeModifier.preferredColorScheme(for: .system))
        XCTAssertEqual(BayaanThemeModifier.preferredColorScheme(for: .light), .light)
        XCTAssertEqual(BayaanThemeModifier.preferredColorScheme(for: .dark), .dark)

        // 2. M8-R2-B2: SettingsView NavigationStack resolution aligns with isTabletShell.
        XCTAssertFalse(
            SettingsView.resolvesEmbeddedNavigationStack(
                override: false,
                windowSize: CGSize(width: 402, height: 874)
            )
        )
        XCTAssertTrue(
            SettingsView.resolvesEmbeddedNavigationStack(
                override: true,
                windowSize: CGSize(width: 1032, height: 1376)
            )
        )
        for sampleSize in [CGSize(width: 375, height: 812), CGSize(width: 600, height: 1024), CGSize(width: 1032, height: 1376)] {
            XCTAssertEqual(
                SettingsView.resolvesEmbeddedNavigationStack(override: nil, windowSize: sampleSize),
                !BayaanTabletSidebarMetrics.isTabletShell(windowSize: sampleSize)
            )
        }

        // 3. M8-R2-M1: MushafReaderStore viewMode ("list" <-> "mushaf") round-trips through Rust UserDb.
        do {
            let mushafEngine = try UniFfiBayaanEngine.inMemory()
            _ = try mushafEngine.updateAppSettings(
                AppSettingsPatchModel(
                    pageDesign: "fullscreen",
                    arabicTextWeight: "bold",
                    showThemes: true,
                    showWbw: true,
                    viewMode: "list"
                )
            )
            let player = BayaanAudioPlayer(engine: mushafEngine)
            let store1 = MushafReaderStore(engine: mushafEngine, player: player)
            XCTAssertEqual(store1.readingMode, .verseByVerse)
            XCTAssertEqual(store1.pageDesign, .fullscreen)
            XCTAssertEqual(store1.arabicTextWeight, .bold)
            XCTAssertTrue(store1.showThemes)
            XCTAssertTrue(store1.wbwInlineEnabled)

            store1.readingMode = .classicPage
            let store2 = MushafReaderStore(engine: mushafEngine, player: player)
            XCTAssertEqual(store2.readingMode, .classicPage)
            XCTAssertEqual(try mushafEngine.getAppSettings().viewMode, "mushaf")
        }

        // 4. M8-M6 & M8-B2: AppErrorScreen.safeText + BayaanAnalyticsPolicyCoordinator fail-closed & flush.
        XCTAssertEqual(
            AppErrorScreen.safeText({ "Setup failed: disk full" }, key: "common:status.error", fallback: "Fallback"),
            "Setup failed: disk full"
        )
        XCTAssertEqual(
            AppErrorScreen.safeText({ "common:status.error" }, key: "common:status.error", fallback: "Fallback"),
            "Fallback"
        )
        XCTAssertEqual(
            AppErrorScreen.safeText({ "common:status.error" }, key: nil, fallback: "Fallback"),
            "Fallback"
        )

        do {
            let telemetryEngine = try UniFfiBayaanEngine.inMemory()
            let telemetryStore = AppSettingsStore(engine: telemetryEngine, initialSystemIsDark: false)
            telemetryStore.analyticsConsent = false

            final class RequestCounter: @unchecked Sendable {
                var postHogRequests = 0
                var sentryRequests = 0
            }
            let counter = RequestCounter()
            let okResp = HTTPURLResponse(
                url: URL(string: "https://example.invalid")!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            let coordinator = BayaanAnalyticsPolicyCoordinator(
                settingsStore: telemetryStore,
                buildAnalyticsEnabled: true,
                initialLifecycleState: .background,
                postHogApiKey: "phc_test_key",
                sentryDsn: "https://publickey@o1.ingest.sentry.io/12345",
                postHogTransport: { _ in
                    counter.postHogRequests += 1
                    return (Data(), okResp)
                },
                sentryTransport: { _ in
                    counter.sentryRequests += 1
                    return (Data(), okResp)
                }
            )
            // Opted-out user MUST fail closed for both PostHog and Sentry.
            XCTAssertTrue(coordinator.wasBackgrounded)
            XCTAssertFalse(coordinator.policyStatus.isConsentGranted)
            XCTAssertFalse(coordinator.policyStatus.isSentryEnabled)
            coordinator.captureEvent("should_drop")
            let sentWhileOptedOut = await coordinator.captureErrorBoundaryFailure("drop_me")
            XCTAssertFalse(sentWhileOptedOut)
            XCTAssertEqual(counter.postHogRequests, 0)
            XCTAssertEqual(counter.sentryRequests, 0)

            // Opting in enables PostHog & Sentry transport cleanly.
            telemetryStore.analyticsConsent = true
            coordinator.syncConsentToSDK()
            XCTAssertTrue(coordinator.policyStatus.isConsentGranted)
            XCTAssertTrue(coordinator.policyStatus.isSentryEnabled)
            coordinator.captureEvent("app_opened_test")
            let phFlushed = await coordinator.postHogClient.flush()
            let sentrySent = await coordinator.captureErrorBoundaryFailure("test_boundary_error")
            XCTAssertTrue(phFlushed)
            XCTAssertTrue(sentrySent)
            XCTAssertEqual(counter.postHogRequests, 1)
            XCTAssertEqual(counter.sentryRequests, 1)
        }

        // 5. M9-M1, M9-M4, M9-M5: LaunchLinkTracker, SearchFocusCoordinator, DeepLink anchor & KeyCommands.
        BayaanLaunchLinkTracker.resetForTesting()
        XCTAssertFalse(BayaanLaunchLinkTracker.hasColdLaunchLink)
        BayaanLaunchLinkTracker.markColdLaunchLinkDetected()
        XCTAssertTrue(BayaanLaunchLinkTracker.hasColdLaunchLink)
        XCTAssertTrue(BayaanLaunchLinkTracker.consumeColdLaunchLink())
        XCTAssertFalse(BayaanLaunchLinkTracker.consumeColdLaunchLink())
        BayaanLaunchLinkTracker.resetForTesting()

        BayaanSearchFocusCoordinator.requestSearchFocus()
        XCTAssertTrue(BayaanSearchFocusCoordinator.hasPendingSearchFocusRequest)
        XCTAssertTrue(BayaanSearchFocusCoordinator.consumePendingSearchFocus())
        XCTAssertFalse(BayaanSearchFocusCoordinator.hasPendingSearchFocusRequest)

        let dlEngine = try UniFfiBayaanEngine.inMemory()
        let anchored = BayaanDeepLinkRouter.parseDetailed("bayaan://mushaf?anchor=2:255", engine: dlEngine, isInitial: false)
        XCTAssertEqual(anchored.anchor, "2:255")
        let target = MushafDeepLinkTarget(page: nil, verseKey: nil, anchor: anchored.anchor, focusWord: nil, rewayahHint: nil)
        XCTAssertEqual(target.anchor, "2:255")

        // Key-command precedence: Layer 4 .player covering .escape restores .appBase .escape over .reader;
        // Layer 5/6 word study overrides arrows in-place.
        var fired: [String] = []
        let resolved = BayaanKeyCommandRegistry.resolveEffectiveBindings(from: [
            BayaanKeyLayerEntry(
                kind: .appBase,
                isBase: true,
                bindings: [
                    BayaanKeyBinding(key: .escape, title: "Close", menu: .playback) { fired.append("base-esc") },
                    BayaanKeyBinding(key: .space, title: "Play", menu: .playback) { fired.append("base-space") },
                ],
                covers: [],
                insertionOrder: 1
            ),
            BayaanKeyLayerEntry(
                kind: .reader,
                isBase: false,
                bindings: [
                    BayaanKeyBinding(key: .escape, title: "ReaderEsc", menu: .reader) { fired.append("reader-esc") },
                ],
                covers: [],
                insertionOrder: 2
            ),
            BayaanKeyLayerEntry(
                kind: .player,
                isBase: false,
                bindings: [
                    BayaanKeyBinding(key: .left, title: "SeekBack", menu: .playback) { fired.append("player-left") },
                ],
                covers: [.space, .shiftSpace, .optionSpace, .cmdF, .escape],
                insertionOrder: 3
            ),
            BayaanKeyLayerEntry(
                kind: .verseActionsSuppression,
                isBase: false,
                bindings: [],
                covers: [.space, .shiftSpace],
                insertionOrder: 4
            ),
            BayaanKeyLayerEntry(
                kind: .wordStudy,
                isBase: false,
                bindings: [
                    BayaanKeyBinding(key: .left, title: "NextWord", menu: .reader, enabled: true) { fired.append("word-next") },
                ],
                covers: [],
                insertionOrder: 5
            ),
        ])
        resolved[.escape]?.action()
        resolved[.left]?.action()
        XCTAssertEqual(fired, ["base-esc", "word-next"])

        // [M9-2V-R2-05] Fresh install must NOT fabricate a saved reading session (Surahs shows Surah of the Day).
        let freshReadingEngine = try UniFfiBayaanEngine.inMemory()
        let freshStore = AppSettingsStore(engine: freshReadingEngine)
        XCTAssertFalse(freshStore.hasSavedReadingSession)
        freshStore.mushafScript = .madani1421
        XCTAssertFalse(freshStore.hasSavedReadingSession, "Changing script before reading must not create Continue Reading state")
        freshStore.lastReadPage = 42
        XCTAssertTrue(freshStore.hasSavedReadingSession)
        let reopenedStore = AppSettingsStore(engine: freshReadingEngine)
        XCTAssertTrue(reopenedStore.hasSavedReadingSession)
        XCTAssertEqual(reopenedStore.lastReadPage, 42)
    }
}
