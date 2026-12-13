import Foundation

/// Extended M8 (Settings, i18n, Storage Manager + Android `IR-AND-002`, 117 Translations +
/// 20 Tafaseer Catalogs, 14 Reading Themes, 6 Credits / 26 Items, 5 Changelog Releases,
/// 21 WhatsNew Pages, 6 External Links, Privacy/Analytics & Split-View) and M9 (5-Tab Shell,
/// 32 Sheets, 15-Pattern Deep-Link / Universal-Link / Widget Command Router, 14 iOS / 12 Android
/// Glance Widget Snapshot, Pending Tasbeeh Drain, and CarPlay / Android Auto Snapshot + Voice
/// Search — `IR-AND-003`) bridge implemented directly on `UniFfiBayaanEngine`.
///
/// Zero silent protocol fallback defaults: every concrete `BayaanEngineProtocol` implementation
/// satisfies every requirement explicitly.
public protocol BayaanM8M9Bridge: AnyObject, Sendable {
    // MARK: - M8: Localization (i18n) Helpers & Parity Audit

    func isCurrentLanguageRTL() -> Bool
    func isLanguageRTL(_ language: LanguageCode) -> Bool
    func shippedIosLanguages() -> [LanguageCode]
    func translateLocalized(_ key: String, localizeDigits: Bool) -> String
    func translateWithLocalized(
        key: String,
        params: [TranslationParam],
        localizeDigits: Bool
    ) -> String
    func resolveLanguagePreference(
        storedPreference: String?,
        deviceLocaleTags: [String],
        shippedOnly: Bool
    ) -> ResolvedLanguagePreferenceModel
    func languageChangeRequiresRestart(
        currentLanguage: LanguageCode,
        sessionIsRTL: Bool,
        nextPreference: String,
        deviceLocaleTags: [String],
        shippedOnly: Bool
    ) -> Bool
    func latinLetterSpacing(language: LanguageCode, value: Float) -> Float
    func localizeDigits(language: LanguageCode, text: String) -> String
    func formatDecimal(language: LanguageCode, value: Double, decimals: UInt32) -> String
    func formatDurationLocalized(language: LanguageCode, seconds: UInt64) -> String
    func auditBundledEnArParity() throws -> [LocaleParityReportModel]

    // MARK: - M8: Storage Manager & Android `IR-AND-002`

    func downloadPlanOrphanSweepWithBundledAssets(
        docsDir: String,
        cachesDir: String?,
        bundledAssetsDir: String?
    ) throws -> OrphanSweepPlanModel
    func planClearCacheDirectoryWithExclusions(
        cachesDir: String,
        bundledAssetsDir: String?
    ) -> [String]
    @discardableResult
    func clearCacheDirectoryResilient(
        cachesDir: String,
        bundledAssetsDir: String?
    ) -> ClearCacheReportModel
    func storageCategories() -> [StorageCategorySpecModel]
    func storageClearPlayerCacheKeys() -> [String]
    func formatStorageBytes(bytes: UInt64, language: LanguageCode?) -> FormattedStorageBytesModel
    func storageUsageSummaryForDevice(
        paths: StoragePathsModel,
        deviceTotalBytes: UInt64,
        deviceFreeBytes: UInt64
    ) -> StorageUsageSummaryModel

    // MARK: - M8: Translations (117+2), Tafaseer (20+Ibn Kathir) & Reading Themes (14)

    func listTranslationCatalog(language: LanguageCode?) throws -> [TranslationCatalogEntryModel]
    func fetchVerseTranslations(
        surah: UInt16,
        ayah: UInt16,
        editionIds: [String]
    ) throws -> [VerseTranslationEntryModel]
    @discardableResult
    func deleteDownloadedTranslation(editionId: String) throws -> Bool
    func searchTranslations(
        query: String,
        editionIds: [String],
        limit: UInt32,
        cancel: (any EngineCancellationToken)?
    ) throws -> [TranslationSearchHitModel]
    func isTranslationDeletable(editionId: String) -> Bool
    func resolveTranslationFallbackAfterDelete(activeId: String, deletedId: String) -> String
    func translationLanguageCodesForPicker(codes: [String]?) -> [String]
    func translationLanguageCodesForPicker(codes: [String]?, language: LanguageCode) -> [String]
    func translationLanguageDisplayName(code: String, language: LanguageCode?) -> String

    func listTafseerCatalog(language: LanguageCode?) throws -> [TafseerCatalogEntryModel]
    func fetchVerseTafaseer(
        surah: UInt16,
        ayah: UInt16,
        editionIds: [String]
    ) throws -> [VerseTafseerEntryModel]
    @discardableResult
    func deleteDownloadedTafseer(editionId: String) throws -> Bool
    func bundledIbnKathirMeta() -> BundledIbnKathirMetaModel
    func resolveTafseerFallbackAfterDelete(
        activeId: String?,
        deletedId: String,
        remainingDownloadedIds: [String]
    ) -> String?
    func defaultTranslationsTabIsTafseer(language: LanguageCode) -> Bool
    func tafseerStaticLanguages() -> [String]
    func directionForContentLanguage(_ language: String) -> TextDirection

    func pairedReadingThemeId(id: String) -> String?
    func switchReadingThemeMode(
        currentId: String,
        targetMode: ReadingThemeMode
    ) -> ReadingThemeDefinition
    func needsDarkChipSubtleBorder(backgroundArgb: UInt32) -> Bool
    func readingThemeEnglishLabel(id: String) -> String?
    func readingThemePreviewContent(rewayah: RewayahId) -> ReadingThemePreviewContentModel

    // MARK: - M8: External Links (6), Credits (6/26), Changelog (5), WhatsNew (21), Privacy & Split-View

    func settingsExternalLinks() -> [ExternalLinkSpecModel]
    func settingsResolveExternalLinkUrls(
        kind: ExternalLinkKindModel,
        platform: TargetPlatformKind
    ) -> ResolvedExternalLinkUrlsModel
    func settingsCanOpenAppStoreForReview(
        platform: TargetPlatformKind,
        appStoreId: String?
    ) -> Bool
    func settingsCreditsSections() -> [CreditSectionSpecModel]
    func settingsChangelogReleases() throws -> [ChangelogReleaseModel]
    func settingsLatestChangelogRelease() throws -> ChangelogReleaseModel
    func settingsMissedChangelogReleases(
        lastSeenVersion: String?,
        currentVersion: String
    ) throws -> [ChangelogReleaseModel]
    func settingsChangelogDisplaySections() -> [ChangelogSectionDisplaySpecModel]
    func settingsWhatsNewAllPages() -> [WhatsNewPageSpecModel]
    func settingsWhatsNewFilterPages(lastSeenVersion: String?) -> [WhatsNewPageSpecModel]
    func settingsEvaluateWhatsNewLaunch(
        lastSeenVersion: String?,
        currentVersion: String
    ) -> WhatsNewLaunchDecisionModel
    func settingsEvaluateWhatsNewForCurrentUser(
        currentVersion: String
    ) throws -> WhatsNewLaunchDecisionModel
    func settingsEvaluateAnalyticsPolicy(
        buildAnalyticsEnabled: Bool,
        hasHydrated: Bool,
        userAnalyticsEnabled: Bool,
        posthogAttached: Bool
    ) -> AnalyticsPolicyStatusModel
    func settingsSentryReleaseTag(
        appId: String,
        semanticVersion: String,
        buildNumber: String
    ) -> String
    func settingsTelemetryConfig() -> TelemetryConfigModel
    func settingsAnalyticsLifecycleOnMount(
        initialState: AppLifecycleStateKind
    ) -> AnalyticsLifecycleStepModel
    func settingsAnalyticsLifecycleTransition(
        wasBackgrounded: Bool,
        nextState: AppLifecycleStateKind
    ) -> AnalyticsLifecycleStepModel
    func settingsAboutMetadata() -> AboutSettingsMetadataModel
    func settingsPlanSplitNav(target: String, current: String) -> SettingsSplitNavActionModel
    func settingsSelectedRoute(current: String) -> String
    func settingsIsSplitViewActive(isTablet: Bool, widthPt: UInt32) -> Bool

    // MARK: - M9: Shell Contract (5 Tabs, 32 Sheets) & Canonical Deep-Link Router

    func shellPrimaryTabs() -> [PrimaryTabSpecModel]
    func shellHifzTabEnabled() -> Bool
    func shellIsForbiddenRoute(_ path: String) -> Bool
    func shellRegisteredSheets() -> [RegisteredSheetSpecModel]
    func shellClassifySheetId(_ wireId: String) -> SheetClassificationModel
    func parseDeepLink(_ rawUrl: String) throws -> ParsedDeepLinkModel
    func parseDeepLinkWithContext(_ rawUrl: String, isInitial: Bool) throws -> ParsedDeepLinkModel
    func rewriteWarmNativeIntent(path: String, isInitial: Bool) -> String
    func buildDeepLinkUrl(_ route: DeepLinkRouteModel) -> String
    func buildUniversalLinkUrl(_ route: DeepLinkRouteModel) -> String?
    func parseWidgetCommand(_ raw: String) throws -> WidgetCommandModel
    func planWidgetCommandDrain(
        commandsJson: String,
        nowMs: Int64,
        maxAgeMs: Int64?
    ) -> WidgetCommandDrainPlanModel

    // MARK: - M9: Widgets, ControlWidgets, Live Activities & Pending Tasbeeh (`IR-AND-003`)

    func buildWidgetSnapshot(time: LocalTimeContext) throws -> WidgetSnapshotModel
    func buildWidgetSnapshotWithOptions(
        time: LocalTimeContext,
        options: WidgetSnapshotOptionsModel
    ) throws -> WidgetSnapshotModel
    func widgetParseArtworkRequests(rawJson: String) -> WidgetArtworkRequestsModel
    func widgetDefaultArtworkSurahIds() -> [UInt16]
    func widgetSurahArtworkFilename(surahId: UInt16) -> String
    func widgetReciterArtworkFilename(reciterId: String) -> String
    func widgetParsePendingEvents(rawJson: String) -> [WidgetPendingEventModel]
    @discardableResult
    func drainPendingWidgetTasbeeh(pendingJson: String, time: LocalTimeContext) throws -> UInt32
    @discardableResult
    func drainPendingWidgetTasbeehDetailed(
        pendingJson: String,
        time: LocalTimeContext
    ) throws -> TasbeehReconciliationReportModel
    func widgetValidateSnapshotCoverage(time: LocalTimeContext) throws -> WidgetCoverageReportModel
    func widgetExpandReloadCascades(kinds: [WidgetKindModel]) -> WidgetReloadCascadePlanModel
    func widgetAdhkarSessionReduce(
        current: WidgetAdhkarSessionStateModel?,
        action: WidgetAdhkarSessionActionKind,
        period: WidgetAdhkarPeriodKindModel,
        sessionDay: String,
        itemTargets: [UInt32],
        nowMs: Int64
    ) -> WidgetAdhkarSessionStepModel
    func widgetTasbeehDisplayCount(
        snapshotEntry: WidgetTasbeehEntryModel?,
        pendingJson: String,
        dhikrId: String,
        todayYmd: String
    ) throws -> UInt32
    func widgetAppendPendingTasbeeh(
        existingJson: String,
        dhikrId: String,
        todayYmd: String,
        reset: Bool
    ) throws -> String

    // MARK: - M9: CarPlay & Android Auto (`IR-AND-003`)

    func carBuildSnapshot(time: LocalTimeContext) throws -> CarSnapshotModel
    func carVoiceSearch(
        query: String?,
        artistHint: String?,
        wantsPlaylist: Bool,
        shuffle: Bool,
        maxResults: UInt32,
        time: LocalTimeContext
    ) throws -> [CarVoiceMatchModel]
    func carResolveTabBar(siriEnabled: Bool, maxTabCount: UInt32) -> CarPlayTabBarPlanModel
    func carNextPlaybackRate(_ current: Double) -> Double
    func carBuildSurahArtworkUrl(baseOverride: String?, surahId: UInt16) -> String?
    func carBuildSurahArtworkUrlForStyle(
        baseOverride: String?,
        surahId: UInt16,
        isLight: Bool
    ) -> String?
    func carDownloadKey(reciterId: String, rewayatId: String, surahId: UInt16) -> String
    func carValidateSnapshotCoverage(time: LocalTimeContext) throws -> CarCoverageReportModel
}

// MARK: - DEBUG Preview-Only Conformance (`#Preview` Blocks Only)

#if DEBUG
extension PreviewBayaanEngine: BayaanM8M9Bridge {
    public func isCurrentLanguageRTL() -> Bool { currentLanguage().isRTL }
    public func isLanguageRTL(_ language: LanguageCode) -> Bool { language.isRTL }
    public func shippedIosLanguages() -> [LanguageCode] { [.en, .ar] }

    public func translateLocalized(_ key: String, localizeDigits _: Bool) -> String {
        translate(key)
    }

    public func translateWithLocalized(
        key: String,
        params: [TranslationParam],
        localizeDigits _: Bool
    ) -> String {
        translateWith(key: key, params: params)
    }

    public func resolveLanguagePreference(
        storedPreference: String?,
        deviceLocaleTags: [String],
        shippedOnly _: Bool
    ) -> ResolvedLanguagePreferenceModel {
        let isAr = storedPreference == "ar" || deviceLocaleTags.first?.hasPrefix("ar") == true
        let resolved: LanguageCode = isAr ? .ar : .en
        return ResolvedLanguagePreferenceModel(
            preferenceKind: storedPreference == nil || storedPreference == "system" ? .system : .explicit,
            explicitLanguage: storedPreference == "ar" ? .ar : (storedPreference == "en" ? .en : nil),
            resolvedLanguage: resolved,
            isRTL: resolved.isRTL,
            defaultShowEnglishReadingAids: resolved != .ar,
            defaultShowTransliteration: resolved != .ar
        )
    }

    public func languageChangeRequiresRestart(
        currentLanguage: LanguageCode,
        sessionIsRTL: Bool,
        nextPreference: String,
        deviceLocaleTags: [String],
        shippedOnly: Bool
    ) -> Bool {
        let next = resolveLanguagePreference(
            storedPreference: nextPreference,
            deviceLocaleTags: deviceLocaleTags,
            shippedOnly: shippedOnly
        ).resolvedLanguage
        return next != currentLanguage || next.isRTL != sessionIsRTL
    }

    public func latinLetterSpacing(language: LanguageCode, value: Float) -> Float {
        language.isRTL ? 0 : value
    }

    public func localizeDigits(language _: LanguageCode, text: String) -> String { text }

    public func formatDecimal(language _: LanguageCode, value: Double, decimals: UInt32) -> String {
        String(format: "%.\(decimals)f", value)
    }

    public func formatDurationLocalized(language _: LanguageCode, seconds: UInt64) -> String {
        "\(seconds / 60):\(String(format: "%02llu", seconds % 60))"
    }

    public func auditBundledEnArParity() throws -> [LocaleParityReportModel] { [] }

    public func downloadPlanOrphanSweepWithBundledAssets(
        docsDir _: String,
        cachesDir _: String?,
        bundledAssetsDir _: String?
    ) throws -> OrphanSweepPlanModel {
        OrphanSweepPlanModel(pathsToDelete: [], protectedCacheEntries: storageProtectedCacheExclusions())
    }

    public func planClearCacheDirectoryWithExclusions(
        cachesDir _: String,
        bundledAssetsDir _: String?
    ) -> [String] { [] }

    public func clearCacheDirectoryResilient(
        cachesDir _: String,
        bundledAssetsDir _: String?
    ) -> ClearCacheReportModel {
        ClearCacheReportModel()
    }

    public func storageCategories() -> [StorageCategorySpecModel] {
        [
            StorageCategorySpecModel(id: .downloads, key: "downloads", labelI18nKey: "settings:storage.downloads", colorHex: "#007AFF", isAppControlled: true),
            StorageCategorySpecModel(id: .uploads, key: "uploads", labelI18nKey: "common:terms.uploads", colorHex: "#34C759", isAppControlled: true),
            StorageCategorySpecModel(id: .cache, key: "cache", labelI18nKey: "settings:storage.cache", colorHex: "#FF9500", isAppControlled: true),
            StorageCategorySpecModel(id: .otherApps, key: "otherApps", labelI18nKey: "settings:storage.otherApps", colorHex: "#8E8E93", isAppControlled: false),
            StorageCategorySpecModel(id: .free, key: "free", labelI18nKey: "settings:storage.free", colorHex: "#E5E5EA", isAppControlled: false),
        ]
    }

    public func storageClearPlayerCacheKeys() -> [String] { [] }

    public func formatStorageBytes(bytes: UInt64, language _: LanguageCode?) -> FormattedStorageBytesModel {
        FormattedStorageBytesModel(value: "\(bytes)", unit: .bytes, unitI18nKey: "content:units.bytes")
    }

    public func storageUsageSummaryForDevice(
        paths _: StoragePathsModel,
        deviceTotalBytes: UInt64,
        deviceFreeBytes: UInt64
    ) -> StorageUsageSummaryModel {
        let disk = StorageBreakdownModel()
        let otherApps = deviceTotalBytes >= deviceFreeBytes ? deviceTotalBytes - deviceFreeBytes : 0
        let usage = StorageUsageBreakdownInputModel(
            downloadsBytes: 0,
            uploadsBytes: 0,
            cacheBytes: 0,
            deviceTotalBytes: deviceTotalBytes,
            deviceFreeBytes: deviceFreeBytes,
            otherAppsBytes: otherApps
        )
        let segments = computeStorageBarSegments(usage)
        return StorageUsageSummaryModel(
            disk: disk,
            usage: usage,
            segments: segments,
            tilawaModelsSubdir: "recitation",
            legacyTilawaModelsSubdir: "tilawa-models"
        )
    }

    public func listTranslationCatalog(language _: LanguageCode?) throws -> [TranslationCatalogEntryModel] {
        [
            TranslationCatalogEntryModel(
                identifier: "saheeh",
                language: "en",
                name: "Saheeh International",
                englishName: "Saheeh International",
                direction: .ltr,
                installState: .bundled,
                isRecommended: true,
                verseCount: 6236
            ),
        ]
    }

    public func fetchVerseTranslations(
        surah: UInt16,
        ayah: UInt16,
        editionIds: [String]
    ) throws -> [VerseTranslationEntryModel] {
        let vk = VerseKey(surah: surah, ayah: ayah)
        return editionIds.map { ed in
            VerseTranslationEntryModel(
                editionId: ed,
                editionName: ed,
                language: "en",
                direction: .ltr,
                verseKey: vk,
                text: translationForVerse(verseKey: vk),
                rawText: translationForVerse(verseKey: vk)
            )
        }
    }

    public func deleteDownloadedTranslation(editionId _: String) throws -> Bool { false }

    public func searchTranslations(
        query _: String,
        editionIds _: [String],
        limit _: UInt32,
        cancel _: (any EngineCancellationToken)?
    ) throws -> [TranslationSearchHitModel] { [] }

    public func isTranslationDeletable(editionId: String) -> Bool {
        editionId != "saheeh" && editionId != "clear-quran"
    }

    public func resolveTranslationFallbackAfterDelete(activeId: String, deletedId: String) -> String {
        activeId == deletedId ? "saheeh" : activeId
    }

    public func translationLanguageCodesForPicker(codes: [String]?) -> [String] {
        codes ?? ["en", "ar"]
    }

    public func translationLanguageCodesForPicker(codes: [String]?, language _: LanguageCode) -> [String] {
        codes ?? ["en", "ar"]
    }

    public func translationLanguageDisplayName(code: String, language _: LanguageCode?) -> String {
        let lower = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let first = lower.first else { return "" }
        return String(first).uppercased() + lower.dropFirst()
    }

    public func listTafseerCatalog(language _: LanguageCode?) throws -> [TafseerCatalogEntryModel] {
        [
            TafseerCatalogEntryModel(
                identifier: "169",
                language: "English",
                name: "Ibn Kathir (Abridged)",
                englishName: "Ibn Kathir (Abridged)",
                authorName: "Hafiz Ibn Kathir",
                direction: .ltr,
                installState: .bundled,
                isRecommended: true,
                verseCount: 6236
            ),
        ]
    }

    public func fetchVerseTafaseer(
        surah: UInt16,
        ayah: UInt16,
        editionIds: [String]
    ) throws -> [VerseTafseerEntryModel] {
        let text = tafseerForVerse(verseKey: VerseKey(surah: surah, ayah: ayah))
        return editionIds.map { ed in
            VerseTafseerEntryModel(
                editionId: ed,
                editionName: ed,
                authorName: nil,
                language: "English",
                direction: .ltr,
                surahNumber: surah,
                fromAyah: ayah,
                toAyah: ayah,
                groupVerseKey: "\(surah):\(ayah)",
                rawHtml: text,
                plainText: text,
                sections: [.paragraph(spans: [TafseerInlineSpanModel(kind: .text, text: text)])]
            )
        }
    }

    public func deleteDownloadedTafseer(editionId _: String) throws -> Bool { false }

    public func bundledIbnKathirMeta() -> BundledIbnKathirMetaModel {
        BundledIbnKathirMetaModel(
            identifier: "169",
            name: "Ibn Kathir (Abridged)",
            authorName: "Hafiz Ibn Kathir",
            language: "English",
            compactAssetPath: "data/ibn-kathir-tafseer-compact.json",
            compactGroupCount: 1895,
            compactBytes: 11_134_698,
            compactSha256: ""
        )
    }

    public func resolveTafseerFallbackAfterDelete(
        activeId: String?,
        deletedId: String,
        remainingDownloadedIds: [String]
    ) -> String? {
        activeId == deletedId ? (remainingDownloadedIds.first ?? "169") : activeId
    }

    public func defaultTranslationsTabIsTafseer(language: LanguageCode) -> Bool {
        language == .ar
    }

    public func tafseerStaticLanguages() -> [String] {
        ["Arabic", "English", "Bengali", "Urdu", "Kurdish", "Russian"]
    }

    public func directionForContentLanguage(_ language: String) -> TextDirection {
        let lower = language.lowercased()
        return (lower == "ar" || lower == "arabic" || lower == "ur" || lower == "urdu") ? .rtl : .ltr
    }

    public func pairedReadingThemeId(id: String) -> String? {
        id.hasPrefix("dark-") ? String(id.dropFirst(5)) : "dark-\(id)"
    }

    public func switchReadingThemeMode(
        currentId: String,
        targetMode: ReadingThemeMode
    ) -> ReadingThemeDefinition {
        let all = readingThemeDefinitions()
        return all.first(where: { $0.mode == targetMode }) ?? all[0]
    }

    public func needsDarkChipSubtleBorder(backgroundArgb: UInt32) -> Bool {
        let r = (backgroundArgb >> 16) & 0xFF
        let g = (backgroundArgb >> 8) & 0xFF
        let b = backgroundArgb & 0xFF
        return r + g + b < 120
    }

    public func readingThemeEnglishLabel(id: String) -> String? {
        readingThemeDefinitions().first(where: { $0.id == id })?.name
    }

    public func readingThemePreviewContent(rewayah: RewayahId) -> ReadingThemePreviewContentModel {
        let verses = [
            "قُلْ أَعُوذُ بِرَبِّ ٱلنَّاسِ ١",
            "مَلِكِ ٱلنَّاسِ ٢",
            "إِلَٰهِ ٱلنَّاسِ ٣",
            "مِن شَرِّ ٱلْوَسْوَاسِ ٱلْخَنَّاسِ ٤",
            "ٱلَّذِى يُوَسْوِسُ فِى صُدُورِ ٱلنَّاسِ ٥",
            "مِنَ ٱلْجِنَّةِ وَٱلنَّاسِ ٦",
        ]
        return ReadingThemePreviewContentModel(
            rewayah: rewayah,
            surahNumber: 114,
            basmala: "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ",
            verses: verses,
            joinedVersesText: verses.joined(separator: " "),
            isRewayahAuthentic: false
        )
    }

    public func settingsExternalLinks() -> [ExternalLinkSpecModel] { [] }

    public func settingsResolveExternalLinkUrls(
        kind: ExternalLinkKindModel,
        platform _: TargetPlatformKind
    ) -> ResolvedExternalLinkUrlsModel {
        ResolvedExternalLinkUrlsModel(
            primaryUrl: "https://thebayaan.com/support",
            fallbackUrl: nil,
            marksAsRatedBeforeOpen: kind == .rateApp
        )
    }

    public func settingsCanOpenAppStoreForReview(
        platform: TargetPlatformKind,
        appStoreId: String?
    ) -> Bool {
        platform == .android || !(appStoreId ?? "").isEmpty
    }

    public func settingsCreditsSections() -> [CreditSectionSpecModel] { [] }
    public func settingsChangelogReleases() throws -> [ChangelogReleaseModel] { [] }

    public func settingsLatestChangelogRelease() throws -> ChangelogReleaseModel {
        ChangelogReleaseModel(version: "2.3", releaseDate: "2026-10-18", title: "Wherever You Are", highlights: [], fullChangelog: nil)
    }

    public func settingsMissedChangelogReleases(
        lastSeenVersion _: String?,
        currentVersion _: String
    ) throws -> [ChangelogReleaseModel] { [] }

    public func settingsChangelogDisplaySections() -> [ChangelogSectionDisplaySpecModel] { [] }
    public func settingsWhatsNewAllPages() -> [WhatsNewPageSpecModel] { [] }
    public func settingsWhatsNewFilterPages(lastSeenVersion _: String?) -> [WhatsNewPageSpecModel] { [] }

    public func settingsEvaluateWhatsNewLaunch(
        lastSeenVersion _: String?,
        currentVersion _: String
    ) -> WhatsNewLaunchDecisionModel { .doNotShow }

    public func settingsEvaluateWhatsNewForCurrentUser(
        currentVersion _: String
    ) throws -> WhatsNewLaunchDecisionModel { .doNotShow }

    public func settingsEvaluateAnalyticsPolicy(
        buildAnalyticsEnabled: Bool,
        hasHydrated: Bool,
        userAnalyticsEnabled: Bool,
        posthogAttached: Bool
    ) -> AnalyticsPolicyStatusModel {
        let consent = hasHydrated && userAnalyticsEnabled
        return AnalyticsPolicyStatusModel(
            isConsentGranted: consent,
            canCapturePosthog: buildAnalyticsEnabled && consent && posthogAttached,
            isReadyToCapture: hasHydrated && (!buildAnalyticsEnabled || !userAnalyticsEnabled || posthogAttached),
            isSentryEnabled: buildAnalyticsEnabled && consent
        )
    }

    public func settingsSentryReleaseTag(
        appId: String,
        semanticVersion: String,
        buildNumber: String
    ) -> String {
        "\(appId)@\(semanticVersion)+\(buildNumber)"
    }

    public func settingsTelemetryConfig() -> TelemetryConfigModel {
        TelemetryConfigModel(
            posthogHost: "https://us.i.posthog.com",
            posthogFlushAt: 20,
            posthogFlushIntervalMs: 30_000,
            posthogPlatform: "mobile",
            sentryTracesSampleRate: 0.2,
            sentryAutoSessionTracking: true,
            analyticsConsentStorageKey: "analytics-consent-storage",
            analyticsOptOutDefault: true,
            errorBoundaryMaxSessionRetries: 2
        )
    }

    public func settingsAnalyticsLifecycleOnMount(
        initialState: AppLifecycleStateKind
    ) -> AnalyticsLifecycleStepModel {
        if initialState == .background {
            return AnalyticsLifecycleStepModel(nowBackgrounded: true, emittedEvent: nil)
        }
        return AnalyticsLifecycleStepModel(nowBackgrounded: false, emittedEvent: .appOpened)
    }

    public func settingsAnalyticsLifecycleTransition(
        wasBackgrounded: Bool,
        nextState: AppLifecycleStateKind
    ) -> AnalyticsLifecycleStepModel {
        switch nextState {
        case .background:
            return AnalyticsLifecycleStepModel(nowBackgrounded: true, emittedEvent: wasBackgrounded ? nil : .appBackgrounded)
        case .active:
            return AnalyticsLifecycleStepModel(nowBackgrounded: false, emittedEvent: wasBackgrounded ? .appOpened : nil)
        case .inactive:
            return AnalyticsLifecycleStepModel(nowBackgrounded: wasBackgrounded, emittedEvent: nil)
        }
    }

    public func settingsAboutMetadata() -> AboutSettingsMetadataModel {
        AboutSettingsMetadataModel(
            appName: "Bayaan",
            urlScheme: "bayaan",
            iosBundleId: "com.bayaan.app",
            androidBundleId: "com.bayaan.app",
            appStoreId: "6648769980",
            supportUrl: "https://thebayaan.com/support",
            termsUrl: "https://thebayaan.com/terms",
            privacyUrl: "https://thebayaan.com/privacy",
            githubUrl: "https://github.com/thebayaan/Bayaan",
            shareBaseUrl: "https://app.thebayaan.com",
            featureKeys: [],
            comingSoonKeys: [],
            subpageRoutes: [],
            splitMinWidth: 900,
            listWidth: 340,
            pageMaxWidth: 640,
            defaultRoute: "mushaf-settings"
        )
    }

    public func settingsPlanSplitNav(target: String, current: String) -> SettingsSplitNavActionModel {
        target == current ? .none : .replace(routeName: target)
    }

    public func settingsSelectedRoute(current: String) -> String {
        current == "index" ? "mushaf-settings" : current
    }

    public func settingsIsSplitViewActive(isTablet: Bool, widthPt: UInt32) -> Bool {
        isTablet && widthPt >= 900
    }

    public func shellPrimaryTabs() -> [PrimaryTabSpecModel] {
        [
            PrimaryTabSpecModel(index: 0, id: .home, routeName: "(a.home)", labelI18nKey: "tabs.home", role: nil),
            PrimaryTabSpecModel(index: 1, id: .surahs, routeName: "(b.surahs)", labelI18nKey: "tabs.surahs", role: nil),
            PrimaryTabSpecModel(index: 2, id: .search, routeName: "(b.search)", labelI18nKey: "tabs.search", role: "search"),
            PrimaryTabSpecModel(index: 3, id: .collection, routeName: "(c.collection)", labelI18nKey: "tabs.collection", role: nil),
            PrimaryTabSpecModel(index: 4, id: .settings, routeName: "(d.settings)", labelI18nKey: "tabs.settings", role: nil),
        ]
    }

    public func shellHifzTabEnabled() -> Bool { false }

    public func shellIsForbiddenRoute(_ path: String) -> Bool {
        let lower = path.lowercased()
        return lower.contains("hifz") || lower.contains("khatma")
    }

    public func shellRegisteredSheets() -> [RegisteredSheetSpecModel] { [] }
    public func shellClassifySheetId(_: String) -> SheetClassificationModel { .unknown }

    public func parseDeepLink(_ rawUrl: String) throws -> ParsedDeepLinkModel {
        try parseDeepLinkWithContext(rawUrl, isInitial: true)
    }

    public func parseDeepLinkWithContext(_ rawUrl: String, isInitial _: Bool) throws -> ParsedDeepLinkModel {
        ParsedDeepLinkModel(
            route: .player,
            pattern: .player,
            source: .customScheme,
            canonicalUrl: rawUrl,
            isDevOnly: false,
            reusesSingleMushafInstance: false,
            cancelsColdMushafRestore: true
        )
    }

    public func rewriteWarmNativeIntent(path: String, isInitial _: Bool) -> String { path }
    public func buildDeepLinkUrl(_: DeepLinkRouteModel) -> String { "bayaan://player" }
    public func buildUniversalLinkUrl(_: DeepLinkRouteModel) -> String? { nil }

    public func parseWidgetCommand(_: String) throws -> WidgetCommandModel {
        .setPlayback(playing: true)
    }

    public func planWidgetCommandDrain(
        commandsJson _: String,
        nowMs _: Int64,
        maxAgeMs _: Int64?
    ) -> WidgetCommandDrainPlanModel {
        WidgetCommandDrainPlanModel(commands: [], handledThroughMs: 0, staleDropped: 0, forceContinueListeningReload: false)
    }

    public func buildWidgetSnapshot(time: LocalTimeContext) throws -> WidgetSnapshotModel {
        WidgetSnapshotModel(
            generatedAtMs: time.nowUnixMs,
            localYmd: time.localYmd,
            surahOfTheDay: 1,
            situationalSurah: nil,
            adhkarTimeWindow: .morning,
            situationalAdhkarSuperId: "morning-adhkar",
            adhkarDailySummary: try getAdhkarDailySummary(time: time),
            lastListened: nil,
            readingProgress: nil,
            activeChannel: .idle,
            playbackState: audioState(),
            bundle: nil,
            snapshotJson: "{}",
            contentJson: "{}",
            catalogJson: "{}",
            coveredIosWidgets: WidgetKindModel.allCases,
            coveredAndroidGlanceWidgets: WidgetKindModel.allAndroidGlance,
            configurableWidgets: WidgetKindModel.configurable
        )
    }

    public func drainPendingWidgetTasbeeh(pendingJson _: String, time _: LocalTimeContext) throws -> UInt32 { 0 }

    public func drainPendingWidgetTasbeehDetailed(
        pendingJson _: String,
        time: LocalTimeContext
    ) throws -> TasbeehReconciliationReportModel {
        TasbeehReconciliationReportModel(
            localYmd: time.localYmd,
            appliedIncrements: 0,
            resetsApplied: 0,
            staleEntriesDropped: 0,
            perDhikrOps: []
        )
    }

    public func widgetValidateSnapshotCoverage(time _: LocalTimeContext) throws -> WidgetCoverageReportModel {
        WidgetCoverageReportModel(
            iosWidgetsCovered: WidgetKindModel.allCases,
            androidGlanceWidgetsCovered: WidgetKindModel.allAndroidGlance,
            configurableWidgetsCovered: WidgetKindModel.configurable,
            iosControlWidgetsCovered: ["PlaybackControl", "PlaySurahControl"],
            iosLiveActivitiesCovered: ["NowPlayingLiveActivity", "AdhkarSessionLiveActivity"],
            errors: [],
            isComplete: true
        )
    }

    public func widgetExpandReloadCascades(kinds: [WidgetKindModel]) -> WidgetReloadCascadePlanModel {
        WidgetReloadCascadePlanModel(widgets: kinds, controlWidgets: [])
    }

    public func widgetAdhkarSessionReduce(
        current: WidgetAdhkarSessionStateModel?,
        action _: WidgetAdhkarSessionActionKind,
        period: WidgetAdhkarPeriodKindModel,
        sessionDay: String,
        itemTargets: [UInt32],
        nowMs: Int64
    ) -> WidgetAdhkarSessionStepModel {
        let state = current ?? WidgetAdhkarSessionStateModel(
            period: period,
            day: sessionDay,
            index: 0,
            remaining: itemTargets.first ?? 1,
            completed: false,
            startedAtMs: nowMs
        )
        return WidgetAdhkarSessionStepModel(state: state, completion: nil)
    }

    public func widgetTasbeehDisplayCount(
        snapshotEntry: WidgetTasbeehEntryModel?,
        pendingJson _: String,
        dhikrId _: String,
        todayYmd: String
    ) throws -> UInt32 {
        snapshotEntry?.day == todayYmd ? (snapshotEntry?.count ?? 0) : 0
    }

    public func widgetAppendPendingTasbeeh(
        existingJson: String,
        dhikrId _: String,
        todayYmd _: String,
        reset _: Bool
    ) throws -> String { existingJson }

    public func carBuildSnapshot(time: LocalTimeContext) throws -> CarSnapshotModel {
        CarSnapshotModel(
            generatedAtMs: time.nowUnixMs,
            localYmd: time.localYmd,
            tabs: [.home, .library, .reciters, .surahs],
            searchTabEnabled: true,
            surahOfTheDay: 1,
            situationalSurah: nil,
            adhkarTimeWindow: .morning,
            situationalAdhkarSuperId: "morning-adhkar",
            recents: [],
            favoriteReciters: [],
            favoriteSurahs: [],
            userPlaylists: [],
            systemPlaylists: [],
            featuredReciters: [],
            surahsCount: 114,
            surahArtworkBase: "https://cdn.thebayaan.com/assets/car/surah/",
            topReciterId: nil,
            homeSections: [],
            libraryItems: [],
            lists: [],
            reciters: [],
            totalRecitersBeforeCap: 0,
            surahs: [],
            juzGroups: [],
            juz30Groups: [],
            downloadedKeys: [],
            searchRecents: [],
            voiceSearch: nil,
            snapshotJson: "{}"
        )
    }

    public func carVoiceSearch(
        query _: String?,
        artistHint _: String?,
        wantsPlaylist _: Bool,
        shuffle _: Bool,
        maxResults _: UInt32,
        time _: LocalTimeContext
    ) throws -> [CarVoiceMatchModel] { [] }

    public func carResolveTabBar(siriEnabled: Bool, maxTabCount: UInt32) -> CarPlayTabBarPlanModel {
        CarPlayTabBarPlanModel(
            titledTabs: Array([.home, .library, .reciters, .surahs].prefix(Int(maxTabCount))),
            detachedSearchTabEnabled: siriEnabled && maxTabCount > 0
        )
    }

    public func carNextPlaybackRate(_ current: Double) -> Double {
        current < 1.0 ? 1.0 : (current < 1.25 ? 1.25 : (current < 1.5 ? 1.5 : 0.75))
    }

    public func buildWidgetSnapshotWithOptions(
        time: LocalTimeContext,
        options _: WidgetSnapshotOptionsModel
    ) throws -> WidgetSnapshotModel {
        try buildWidgetSnapshot(time: time)
    }

    public func widgetParseArtworkRequests(rawJson _: String) -> WidgetArtworkRequestsModel {
        WidgetArtworkRequestsModel()
    }

    public func widgetDefaultArtworkSurahIds() -> [UInt16] {
        [1, 18, 36, 56, 67]
    }

    public func widgetSurahArtworkFilename(surahId: UInt16) -> String {
        "surah-\(surahId).jpg"
    }

    public func widgetReciterArtworkFilename(reciterId: String) -> String {
        "reciter-\(reciterId).jpg"
    }

    public func widgetParsePendingEvents(rawJson _: String) -> [WidgetPendingEventModel] {
        []
    }

    public func carBuildSurahArtworkUrl(baseOverride: String?, surahId: UInt16) -> String? {
        carBuildSurahArtworkUrlForStyle(baseOverride: baseOverride, surahId: surahId, isLight: false)
    }

    public func carBuildSurahArtworkUrlForStyle(
        baseOverride: String?,
        surahId: UInt16,
        isLight: Bool
    ) -> String? {
        guard (1 ... 114).contains(surahId) else { return nil }
        let base = baseOverride ?? "https://cdn.thebayaan.com/assets/car/surah/"
        return "\(base)\(surahId)\(isLight ? "-light" : "").png"
    }

    public func carDownloadKey(reciterId: String, rewayatId: String, surahId: UInt16) -> String {
        "\(reciterId):\(rewayatId):\(surahId)"
    }

    public func carValidateSnapshotCoverage(time _: LocalTimeContext) throws -> CarCoverageReportModel {
        CarCoverageReportModel(
            rootTabs: [.home, .library, .reciters, .surahs],
            recitersCount: 0,
            surahsCount: 114,
            juzSpanComplete: true,
            juz30Count: 30,
            searchRecentsCount: 0,
            surahArtworkBase: "https://cdn.thebayaan.com/assets/car/surah/",
            voiceAliasesPresent: true,
            errors: [],
            isValid: true
        )
    }
}
#endif
