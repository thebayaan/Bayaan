import BayaanCoreModels
import BayaanFFI
import Foundation

// MARK: - UniFfiBayaanEngine: BayaanM8M9Bridge

extension UniFfiBayaanEngine {
    // MARK: - M8: Localization (i18n) Helpers & Parity Audit

    public func isCurrentLanguageRTL() -> Bool {
        rawEngine.isCurrentLanguageRtl()
    }

    public func isLanguageRTL(_ language: BayaanCoreModels.LanguageCode) -> Bool {
        rawEngine.isLanguageRtl(language: language.toFfi())
    }

    public func shippedIosLanguages() -> [BayaanCoreModels.LanguageCode] {
        rawEngine.shippedIosLanguages().map { $0.toCoreModel() }
    }

    public func translateLocalized(_ key: String, localizeDigits: Bool) -> String {
        rawEngine.translateLocalized(key: key, localizeDigits: localizeDigits)
    }

    public func translateWithLocalized(
        key: String,
        params: [BayaanCoreModels.TranslationParam],
        localizeDigits: Bool
    ) -> String {
        rawEngine.translateWithLocalized(
            key: key,
            params: params.map { BayaanFFI.FfiTranslationParam(key: $0.key, value: $0.value) },
            localizeDigits: localizeDigits
        )
    }

    public func resolveLanguagePreference(
        storedPreference: String?,
        deviceLocaleTags: [String],
        shippedOnly: Bool
    ) -> BayaanCoreModels.ResolvedLanguagePreferenceModel {
        rawEngine.resolveLanguagePreference(
            storedPreference: storedPreference,
            deviceLocaleTags: deviceLocaleTags,
            shippedOnly: shippedOnly
        ).toCoreModel()
    }

    public func languageChangeRequiresRestart(
        currentLanguage: BayaanCoreModels.LanguageCode,
        sessionIsRTL: Bool,
        nextPreference: String,
        deviceLocaleTags: [String],
        shippedOnly: Bool
    ) -> Bool {
        rawEngine.languageChangeRequiresRestart(
            currentLanguage: currentLanguage.toFfi(),
            sessionIsRtl: sessionIsRTL,
            nextPreference: nextPreference,
            deviceLocaleTags: deviceLocaleTags,
            shippedOnly: shippedOnly
        )
    }

    public func latinLetterSpacing(
        language: BayaanCoreModels.LanguageCode,
        value: Float
    ) -> Float {
        rawEngine.latinLetterSpacing(language: language.toFfi(), value: value)
    }

    public func localizeDigits(
        language: BayaanCoreModels.LanguageCode,
        text: String
    ) -> String {
        rawEngine.localizeDigits(language: language.toFfi(), text: text)
    }

    public func formatDecimal(
        language: BayaanCoreModels.LanguageCode,
        value: Double,
        decimals: UInt32
    ) -> String {
        rawEngine.formatDecimal(language: language.toFfi(), value: value, decimals: decimals)
    }

    public func formatDurationLocalized(
        language: BayaanCoreModels.LanguageCode,
        seconds: UInt64
    ) -> String {
        rawEngine.formatDurationLocalized(language: language.toFfi(), seconds: seconds)
    }

    public func auditBundledEnArParity() throws -> [BayaanCoreModels.LocaleParityReportModel] {
        try mapError { try rawEngine.auditBundledEnArParity().map { $0.toCoreModel() } }
    }

    // MARK: - M8: Storage Manager & Android `IR-AND-002`

    public func downloadPlanOrphanSweepWithBundledAssets(
        docsDir: String,
        cachesDir: String?,
        bundledAssetsDir: String?
    ) throws -> BayaanCoreModels.OrphanSweepPlanModel {
        try mapError {
            try rawEngine.downloadPlanOrphanSweepWithBundledAssets(
                docsDir: docsDir,
                cachesDir: cachesDir,
                bundledAssetsDir: bundledAssetsDir
            ).toCoreModel()
        }
    }

    public func planClearCacheDirectoryWithExclusions(
        cachesDir: String,
        bundledAssetsDir: String?
    ) -> [String] {
        rawEngine.planClearCacheDirectoryWithExclusions(
            cachesDir: cachesDir,
            bundledAssetsDir: bundledAssetsDir
        )
    }

    @discardableResult
    public func clearCacheDirectoryResilient(
        cachesDir: String,
        bundledAssetsDir: String?
    ) -> BayaanCoreModels.ClearCacheReportModel {
        rawEngine.clearCacheDirectoryResilient(
            cachesDir: cachesDir,
            bundledAssetsDir: bundledAssetsDir
        ).toCoreModel()
    }

    public func storageCategories() -> [BayaanCoreModels.StorageCategorySpecModel] {
        rawEngine.storageCategories().map { $0.toCoreModel() }
    }

    public func storageClearPlayerCacheKeys() -> [String] {
        rawEngine.storageClearPlayerCacheKeys()
    }

    public func formatStorageBytes(
        bytes: UInt64,
        language: BayaanCoreModels.LanguageCode?
    ) -> BayaanCoreModels.FormattedStorageBytesModel {
        rawEngine.formatStorageBytes(bytes: bytes, language: language?.toFfi()).toCoreModel()
    }

    public func storageUsageSummaryForDevice(
        paths: BayaanCoreModels.StoragePathsModel,
        deviceTotalBytes: UInt64,
        deviceFreeBytes: UInt64
    ) -> BayaanCoreModels.StorageUsageSummaryModel {
        let ffiPaths = BayaanFFI.FfiStoragePaths(
            documentsDir: paths.documentsDir,
            cachesDir: paths.cachesDir,
            sqliteDir: paths.sqliteDir,
            bundledAssetsDir: paths.bundledAssetsDir
        )
        return rawEngine.storageUsageSummaryForDevice(
            paths: ffiPaths,
            deviceTotalBytes: deviceTotalBytes,
            deviceFreeBytes: deviceFreeBytes
        ).toCoreModel()
    }

    // MARK: - M8: Translations (117+2), Tafaseer (20+Ibn Kathir) & Reading Themes (14)

    public func listTranslationCatalog(
        language: BayaanCoreModels.LanguageCode?
    ) throws -> [BayaanCoreModels.TranslationCatalogEntryModel] {
        try mapError {
            try rawEngine.listTranslationCatalog(lang: language?.toFfi()).map { $0.toCoreModel() }
        }
    }

    public func fetchVerseTranslations(
        surah: UInt16,
        ayah: UInt16,
        editionIds: [String]
    ) throws -> [BayaanCoreModels.VerseTranslationEntryModel] {
        try mapError {
            try rawEngine.getVerseTranslations(
                surah: surah,
                ayah: ayah,
                editionIds: editionIds
            ).map { $0.toCoreModel() }
        }
    }

    @discardableResult
    public func deleteDownloadedTranslation(editionId: String) throws -> Bool {
        try mapError { try rawEngine.deleteDownloadedTranslation(editionId: editionId) }
    }

    public func searchTranslations(
        query: String,
        editionIds: [String],
        limit: UInt32,
        cancel: (any BayaanCoreModels.EngineCancellationToken)?
    ) throws -> [BayaanCoreModels.TranslationSearchHitModel] {
        try mapError {
            try rawEngine.searchTranslations(
                query: query,
                editionIds: editionIds,
                limit: limit,
                cancel: unwrapFfiCancelToken(cancel)
            ).map { $0.toCoreModel() }
        }
    }

    public func isTranslationDeletable(editionId: String) -> Bool {
        rawEngine.isTranslationDeletable(editionId: editionId)
    }

    public func resolveTranslationFallbackAfterDelete(
        activeId: String,
        deletedId: String
    ) -> String {
        rawEngine.resolveTranslationFallbackAfterDelete(activeId: activeId, deletedId: deletedId)
    }

    public func translationLanguageCodesForPicker(codes: [String]?) -> [String] {
        rawEngine.translationLanguageCodesForPicker(codes: codes)
    }

    public func translationLanguageCodesForPicker(
        codes: [String]?,
        language: BayaanCoreModels.LanguageCode
    ) -> [String] {
        rawEngine.translationLanguageCodesForPickerInLanguage(
            codes: codes,
            language: language.toFfi()
        )
    }

    public func translationLanguageDisplayName(
        code: String,
        language: BayaanCoreModels.LanguageCode?
    ) -> String {
        rawEngine.translationLanguageDisplayName(code: code, language: language?.toFfi())
    }

    public func listTafseerCatalog(
        language: BayaanCoreModels.LanguageCode?
    ) throws -> [BayaanCoreModels.TafseerCatalogEntryModel] {
        try mapError {
            try rawEngine.listTafseerCatalog(lang: language?.toFfi()).map { $0.toCoreModel() }
        }
    }

    public func fetchVerseTafaseer(
        surah: UInt16,
        ayah: UInt16,
        editionIds: [String]
    ) throws -> [BayaanCoreModels.VerseTafseerEntryModel] {
        try mapError {
            try rawEngine.getVerseTafaseer(
                surah: surah,
                ayah: ayah,
                editionIds: editionIds
            ).map { $0.toCoreModel() }
        }
    }

    @discardableResult
    public func deleteDownloadedTafseer(editionId: String) throws -> Bool {
        try mapError { try rawEngine.deleteDownloadedTafseer(editionId: editionId) }
    }

    public func bundledIbnKathirMeta() -> BayaanCoreModels.BundledIbnKathirMetaModel {
        rawEngine.bundledIbnKathirMeta().toCoreModel()
    }

    public func resolveTafseerFallbackAfterDelete(
        activeId: String?,
        deletedId: String,
        remainingDownloadedIds: [String]
    ) -> String? {
        rawEngine.resolveTafseerFallbackAfterDelete(
            activeId: activeId,
            deletedId: deletedId,
            remainingDownloadedIds: remainingDownloadedIds
        )
    }

    public func defaultTranslationsTabIsTafseer(language: BayaanCoreModels.LanguageCode) -> Bool {
        rawEngine.defaultTranslationsTabIsTafseer(lang: language.toFfi())
    }

    public func tafseerStaticLanguages() -> [String] {
        rawEngine.tafseerStaticLanguages()
    }

    public func directionForContentLanguage(_ language: String) -> BayaanCoreModels.TextDirection {
        rawEngine.directionForContentLanguage(language: language) == .rtl ? .rtl : .ltr
    }

    public func pairedReadingThemeId(id: String) -> String? {
        rawEngine.pairedReadingThemeId(id: id)
    }

    public func switchReadingThemeMode(
        currentId: String,
        targetMode: BayaanCoreModels.ReadingThemeMode
    ) -> BayaanCoreModels.ReadingThemeDefinition {
        let ffiMode: BayaanFFI.ReadingThemeMode = targetMode == .dark ? .dark : .light
        return rawEngine.switchReadingThemeMode(currentId: currentId, targetMode: ffiMode).toCoreModel()
    }

    public func needsDarkChipSubtleBorder(backgroundArgb: UInt32) -> Bool {
        rawEngine.needsDarkChipSubtleBorder(backgroundArgb: backgroundArgb)
    }

    public func readingThemeEnglishLabel(id: String) -> String? {
        rawEngine.readingThemeEnglishLabel(id: id)
    }

    public func readingThemePreviewContent(
        rewayah: BayaanCoreModels.RewayahId
    ) -> BayaanCoreModels.ReadingThemePreviewContentModel {
        rawEngine.readingThemePreviewContent(rewayah: rewayah.toFfi()).toCoreModel()
    }

    // MARK: - M8: External Links (6), Credits (6/26), Changelog (5), WhatsNew (21), Privacy & Split-View

    public func settingsExternalLinks() -> [BayaanCoreModels.ExternalLinkSpecModel] {
        rawEngine.settingsExternalLinks().map { $0.toCoreModel() }
    }

    public func settingsResolveExternalLinkUrls(
        kind: BayaanCoreModels.ExternalLinkKindModel,
        platform: BayaanCoreModels.TargetPlatformKind
    ) -> BayaanCoreModels.ResolvedExternalLinkUrlsModel {
        rawEngine.settingsResolveExternalLinkUrls(
            kind: kind.toFfi(),
            platform: platform.toFfi()
        ).toCoreModel()
    }

    public func settingsCanOpenAppStoreForReview(
        platform: BayaanCoreModels.TargetPlatformKind,
        appStoreId: String?
    ) -> Bool {
        rawEngine.settingsCanOpenAppStoreForReview(
            platform: platform.toFfi(),
            appStoreId: appStoreId
        )
    }

    public func settingsCreditsSections() -> [BayaanCoreModels.CreditSectionSpecModel] {
        rawEngine.settingsCreditsSections().map { $0.toCoreModel() }
    }

    public func settingsChangelogReleases() throws -> [BayaanCoreModels.ChangelogReleaseModel] {
        try mapError { try rawEngine.settingsChangelogReleases().map { $0.toCoreModel() } }
    }

    public func settingsLatestChangelogRelease() throws -> BayaanCoreModels.ChangelogReleaseModel {
        try mapError { try rawEngine.settingsLatestChangelogRelease().toCoreModel() }
    }

    public func settingsMissedChangelogReleases(
        lastSeenVersion: String?,
        currentVersion: String
    ) throws -> [BayaanCoreModels.ChangelogReleaseModel] {
        try mapError {
            try rawEngine.settingsMissedChangelogReleases(
                lastSeenVersion: lastSeenVersion,
                currentVersion: currentVersion
            ).map { $0.toCoreModel() }
        }
    }

    public func settingsChangelogDisplaySections() -> [BayaanCoreModels.ChangelogSectionDisplaySpecModel] {
        rawEngine.settingsChangelogDisplaySections().map { $0.toCoreModel() }
    }

    public func settingsWhatsNewAllPages() -> [BayaanCoreModels.WhatsNewPageSpecModel] {
        rawEngine.settingsWhatsNewAllPages().map { $0.toCoreModel() }
    }

    public func settingsWhatsNewFilterPages(
        lastSeenVersion: String?
    ) -> [BayaanCoreModels.WhatsNewPageSpecModel] {
        rawEngine.settingsWhatsNewFilterPages(lastSeenVersion: lastSeenVersion).map { $0.toCoreModel() }
    }

    public func settingsEvaluateWhatsNewLaunch(
        lastSeenVersion: String?,
        currentVersion: String
    ) -> BayaanCoreModels.WhatsNewLaunchDecisionModel {
        rawEngine.settingsEvaluateWhatsNewLaunch(
            lastSeenVersion: lastSeenVersion,
            currentVersion: currentVersion
        ).toCoreModel()
    }

    public func settingsEvaluateWhatsNewForCurrentUser(
        currentVersion: String
    ) throws -> BayaanCoreModels.WhatsNewLaunchDecisionModel {
        try mapError {
            try rawEngine.settingsEvaluateWhatsNewForCurrentUser(
                currentVersion: currentVersion
            ).toCoreModel()
        }
    }

    public func settingsEvaluateAnalyticsPolicy(
        buildAnalyticsEnabled: Bool,
        hasHydrated: Bool,
        userAnalyticsEnabled: Bool,
        posthogAttached: Bool
    ) -> BayaanCoreModels.AnalyticsPolicyStatusModel {
        rawEngine.settingsEvaluateAnalyticsPolicy(
            buildAnalyticsEnabled: buildAnalyticsEnabled,
            hasHydrated: hasHydrated,
            userAnalyticsEnabled: userAnalyticsEnabled,
            posthogAttached: posthogAttached
        ).toCoreModel()
    }

    public func settingsSentryReleaseTag(
        appId: String,
        semanticVersion: String,
        buildNumber: String
    ) -> String {
        rawEngine.settingsSentryReleaseTag(
            appId: appId,
            semanticVersion: semanticVersion,
            buildNumber: buildNumber
        )
    }

    public func settingsTelemetryConfig() -> BayaanCoreModels.TelemetryConfigModel {
        rawEngine.settingsTelemetryConfig().toCoreModel()
    }

    public func settingsAnalyticsLifecycleOnMount(
        initialState: BayaanCoreModels.AppLifecycleStateKind
    ) -> BayaanCoreModels.AnalyticsLifecycleStepModel {
        rawEngine.settingsAnalyticsLifecycleOnMount(initialState: initialState.toFfi()).toCoreModel()
    }

    public func settingsAnalyticsLifecycleTransition(
        wasBackgrounded: Bool,
        nextState: BayaanCoreModels.AppLifecycleStateKind
    ) -> BayaanCoreModels.AnalyticsLifecycleStepModel {
        rawEngine.settingsAnalyticsLifecycleTransition(
            wasBackgrounded: wasBackgrounded,
            nextState: nextState.toFfi()
        ).toCoreModel()
    }

    public func settingsAboutMetadata() -> BayaanCoreModels.AboutSettingsMetadataModel {
        rawEngine.settingsAboutMetadata().toCoreModel()
    }

    public func settingsPlanSplitNav(
        target: String,
        current: String
    ) -> BayaanCoreModels.SettingsSplitNavActionModel {
        rawEngine.settingsPlanSplitNav(target: target, current: current).toCoreModel()
    }

    public func settingsSelectedRoute(current: String) -> String {
        rawEngine.settingsSelectedRoute(current: current)
    }

    public func settingsIsSplitViewActive(isTablet: Bool, widthPt: UInt32) -> Bool {
        rawEngine.settingsIsSplitViewActive(isTablet: isTablet, widthPt: widthPt)
    }

    // MARK: - M9: Shell Contract (5 Tabs, 32 Sheets) & Canonical Deep-Link Router

    public func shellPrimaryTabs() -> [BayaanCoreModels.PrimaryTabSpecModel] {
        rawEngine.shellPrimaryTabs().map { $0.toCoreModel() }
    }

    public func shellHifzTabEnabled() -> Bool {
        rawEngine.shellHifzTabEnabled()
    }

    public func shellIsForbiddenRoute(_ path: String) -> Bool {
        rawEngine.shellIsForbiddenRoute(path: path)
    }

    public func shellRegisteredSheets() -> [BayaanCoreModels.RegisteredSheetSpecModel] {
        rawEngine.shellRegisteredSheets().map { $0.toCoreModel() }
    }

    public func shellClassifySheetId(_ wireId: String) -> BayaanCoreModels.SheetClassificationModel {
        rawEngine.shellClassifySheetId(wireId: wireId).toCoreModel()
    }

    public func parseDeepLink(_ rawUrl: String) throws -> BayaanCoreModels.ParsedDeepLinkModel {
        try mapError { try rawEngine.parseDeepLink(rawUrl: rawUrl).toCoreModel() }
    }

    public func parseDeepLinkWithContext(
        _ rawUrl: String,
        isInitial: Bool
    ) throws -> BayaanCoreModels.ParsedDeepLinkModel {
        try mapError {
            try rawEngine.parseDeepLinkWithContext(rawUrl: rawUrl, isInitial: isInitial).toCoreModel()
        }
    }

    public func rewriteWarmNativeIntent(path: String, isInitial: Bool) -> String {
        rawEngine.rewriteWarmNativeIntent(path: path, isInitial: isInitial)
    }

    public func buildDeepLinkUrl(_ route: BayaanCoreModels.DeepLinkRouteModel) -> String {
        rawEngine.buildDeepLinkUrl(route: route.toFfi())
    }

    public func buildUniversalLinkUrl(_ route: BayaanCoreModels.DeepLinkRouteModel) -> String? {
        rawEngine.buildUniversalLinkUrl(route: route.toFfi())
    }

    public func parseWidgetCommand(_ raw: String) throws -> BayaanCoreModels.WidgetCommandModel {
        try mapError { try rawEngine.parseWidgetCommand(raw: raw).toCoreModel() }
    }

    public func planWidgetCommandDrain(
        commandsJson: String,
        nowMs: Int64,
        maxAgeMs: Int64?
    ) -> BayaanCoreModels.WidgetCommandDrainPlanModel {
        rawEngine.planWidgetCommandDrain(
            commandsJson: commandsJson,
            nowMs: nowMs,
            maxAgeMs: maxAgeMs
        ).toCoreModel()
    }

    // MARK: - M9: Widgets, ControlWidgets, Live Activities & Pending Tasbeeh (`IR-AND-003`)

    public func buildWidgetSnapshot(
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> BayaanCoreModels.WidgetSnapshotModel {
        try mapError { try rawEngine.buildWidgetSnapshot(time: time.toFfi()).toCoreModel() }
    }

    public func buildWidgetSnapshotWithOptions(
        time: BayaanCoreModels.LocalTimeContext,
        options: BayaanCoreModels.WidgetSnapshotOptionsModel
    ) throws -> BayaanCoreModels.WidgetSnapshotModel {
        try mapError {
            try rawEngine.buildWidgetSnapshotWithOptions(
                time: time.toFfi(),
                options: options.toFfi()
            ).toCoreModel()
        }
    }

    public func widgetParseArtworkRequests(
        rawJson: String
    ) -> BayaanCoreModels.WidgetArtworkRequestsModel {
        rawEngine.widgetParseArtworkRequests(rawJson: rawJson).toCoreModel()
    }

    public func widgetDefaultArtworkSurahIds() -> [UInt16] {
        rawEngine.widgetDefaultArtworkSurahIds()
    }

    public func widgetSurahArtworkFilename(surahId: UInt16) -> String {
        rawEngine.widgetSurahArtworkFilename(surahId: surahId)
    }

    public func widgetReciterArtworkFilename(reciterId: String) -> String {
        rawEngine.widgetReciterArtworkFilename(reciterId: reciterId)
    }

    public func widgetParsePendingEvents(
        rawJson: String
    ) -> [BayaanCoreModels.WidgetPendingEventModel] {
        rawEngine.widgetParsePendingEvents(rawJson: rawJson).map { $0.toCoreModel() }
    }

    @discardableResult
    public func drainPendingWidgetTasbeeh(
        pendingJson: String,
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> UInt32 {
        try mapError {
            try rawEngine.drainPendingWidgetTasbeeh(pendingJson: pendingJson, time: time.toFfi())
        }
    }

    @discardableResult
    public func drainPendingWidgetTasbeehDetailed(
        pendingJson: String,
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> BayaanCoreModels.TasbeehReconciliationReportModel {
        try mapError {
            try rawEngine.drainPendingWidgetTasbeehDetailed(
                pendingJson: pendingJson,
                time: time.toFfi()
            ).toCoreModel()
        }
    }

    public func widgetValidateSnapshotCoverage(
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> BayaanCoreModels.WidgetCoverageReportModel {
        try mapError { try rawEngine.widgetValidateSnapshotCoverage(time: time.toFfi()).toCoreModel() }
    }

    public func widgetExpandReloadCascades(
        kinds: [BayaanCoreModels.WidgetKindModel]
    ) -> BayaanCoreModels.WidgetReloadCascadePlanModel {
        rawEngine.widgetExpandReloadCascades(kinds: kinds.map { $0.toFfi() }).toCoreModel()
    }

    public func widgetAdhkarSessionReduce(
        current: BayaanCoreModels.WidgetAdhkarSessionStateModel?,
        action: BayaanCoreModels.WidgetAdhkarSessionActionKind,
        period: BayaanCoreModels.WidgetAdhkarPeriodKindModel,
        sessionDay: String,
        itemTargets: [UInt32],
        nowMs: Int64
    ) -> BayaanCoreModels.WidgetAdhkarSessionStepModel {
        rawEngine.widgetAdhkarSessionReduce(
            current: current?.toFfi(),
            action: action.toFfi(),
            period: period.toFfi(),
            sessionDay: sessionDay,
            itemTargets: itemTargets,
            nowMs: nowMs
        ).toCoreModel()
    }

    public func widgetTasbeehDisplayCount(
        snapshotEntry: BayaanCoreModels.WidgetTasbeehEntryModel?,
        pendingJson: String,
        dhikrId: String,
        todayYmd: String
    ) throws -> UInt32 {
        try mapError {
            try rawEngine.widgetTasbeehDisplayCount(
                snapshotEntry: snapshotEntry?.toFfi(),
                pendingJson: pendingJson,
                dhikrId: dhikrId,
                todayYmd: todayYmd
            )
        }
    }

    public func widgetAppendPendingTasbeeh(
        existingJson: String,
        dhikrId: String,
        todayYmd: String,
        reset: Bool
    ) throws -> String {
        try mapError {
            try rawEngine.widgetAppendPendingTasbeeh(
                existingJson: existingJson,
                dhikrId: dhikrId,
                todayYmd: todayYmd,
                reset: reset
            )
        }
    }

    // MARK: - M9: CarPlay & Android Auto (`IR-AND-003`)

    public func carBuildSnapshot(
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> BayaanCoreModels.CarSnapshotModel {
        try mapError { try rawEngine.carBuildSnapshot(time: time.toFfi()).toCoreModel() }
    }

    public func carVoiceSearch(
        query: String?,
        artistHint: String?,
        wantsPlaylist: Bool,
        shuffle: Bool,
        maxResults: UInt32,
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> [BayaanCoreModels.CarVoiceMatchModel] {
        try mapError {
            try rawEngine.carVoiceSearch(
                query: query,
                artistHint: artistHint,
                wantsPlaylist: wantsPlaylist,
                shuffle: shuffle,
                maxResults: maxResults,
                time: time.toFfi()
            ).map { $0.toCoreModel() }
        }
    }

    public func carResolveTabBar(
        siriEnabled: Bool,
        maxTabCount: UInt32
    ) -> BayaanCoreModels.CarPlayTabBarPlanModel {
        rawEngine.carResolveTabBar(siriEnabled: siriEnabled, maxTabCount: maxTabCount).toCoreModel()
    }

    public func carNextPlaybackRate(_ current: Double) -> Double {
        rawEngine.carNextPlaybackRate(current: current)
    }

    public func carBuildSurahArtworkUrl(baseOverride: String?, surahId: UInt16) -> String? {
        rawEngine.carBuildSurahArtworkUrl(baseOverride: baseOverride, surahId: surahId)
    }

    public func carBuildSurahArtworkUrlForStyle(
        baseOverride: String?,
        surahId: UInt16,
        isLight: Bool
    ) -> String? {
        rawEngine.carBuildSurahArtworkUrlForStyle(
            baseOverride: baseOverride,
            surahId: surahId,
            isLight: isLight
        )
    }

    public func carDownloadKey(reciterId: String, rewayatId: String, surahId: UInt16) -> String {
        rawEngine.carDownloadKey(reciterId: reciterId, rewayatId: rewayatId, surahId: surahId)
    }

    public func carValidateSnapshotCoverage(
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> BayaanCoreModels.CarCoverageReportModel {
        try mapError { try rawEngine.carValidateSnapshotCoverage(time: time.toFfi()).toCoreModel() }
    }
}

// MARK: - FFI <-> CoreModel Conversions (M8 & M9)

private extension BayaanCoreModels.TargetPlatformKind {
    func toFfi() -> BayaanFFI.FfiTargetPlatform {
        switch self {
        case .ios: return .ios
        case .android: return .android
        }
    }
}

private extension BayaanFFI.FfiResolvedLanguagePreference {
    func toCoreModel() -> BayaanCoreModels.ResolvedLanguagePreferenceModel {
        BayaanCoreModels.ResolvedLanguagePreferenceModel(
            preferenceKind: preferenceKind == .system ? .system : .explicit,
            explicitLanguage: explicitLanguage?.toCoreModel(),
            resolvedLanguage: resolvedLanguage.toCoreModel(),
            isRTL: isRtl,
            defaultShowEnglishReadingAids: defaultShowEnglishReadingAids,
            defaultShowTransliteration: defaultShowTransliteration
        )
    }
}

private extension BayaanFFI.FfiLocaleParityReport {
    func toCoreModel() -> BayaanCoreModels.LocaleParityReportModel {
        BayaanCoreModels.LocaleParityReportModel(
            namespace: namespace,
            baseKeyCount: baseKeyCount,
            enKeyCount: enKeyCount,
            arKeyCount: arKeyCount,
            missingInAr: missingInAr,
            unexpectedInAr: unexpectedInAr,
            incompleteArPlurals: incompleteArPlurals,
            placeholderMismatches: placeholderMismatches,
            isClean: isClean
        )
    }
}

private extension BayaanFFI.FfiStorageCategorySpec {
    func toCoreModel() -> BayaanCoreModels.StorageCategorySpecModel {
        let mappedId: BayaanCoreModels.StorageCategoryIdKind = switch id {
        case .downloads: .downloads
        case .uploads: .uploads
        case .cache: .cache
        case .otherApps: .otherApps
        case .free: .free
        }
        return BayaanCoreModels.StorageCategorySpecModel(
            id: mappedId,
            key: key,
            labelI18nKey: labelI18nKey,
            colorHex: colorHex,
            isAppControlled: isAppControlled
        )
    }
}

private extension BayaanFFI.FfiFormattedStorageBytes {
    func toCoreModel() -> BayaanCoreModels.FormattedStorageBytesModel {
        let mappedUnit: BayaanCoreModels.StorageByteUnitKind = switch unit {
        case .bytes: .bytes
        case .kb: .kb
        case .mb: .mb
        case .gb: .gb
        }
        return BayaanCoreModels.FormattedStorageBytesModel(
            value: value,
            unit: mappedUnit,
            unitI18nKey: unitI18nKey
        )
    }
}

private extension BayaanFFI.FfiClearCacheReport {
    func toCoreModel() -> BayaanCoreModels.ClearCacheReportModel {
        BayaanCoreModels.ClearCacheReportModel(
            deletedEntries: deletedEntries,
            reclaimedBytes: reclaimedBytes,
            errors: errors
        )
    }
}

private extension BayaanFFI.FfiEditionInstallState {
    func toCoreModel() -> BayaanCoreModels.EditionInstallStateKind {
        switch self {
        case .bundled: return .bundled
        case .installed: return .installed
        case .available: return .available
        }
    }
}

private extension BayaanFFI.FfiTranslationCatalogEntry {
    func toCoreModel() -> BayaanCoreModels.TranslationCatalogEntryModel {
        BayaanCoreModels.TranslationCatalogEntryModel(
            identifier: identifier,
            language: language,
            name: name,
            englishName: englishName,
            direction: direction == .rtl ? .rtl : .ltr,
            installState: installState.toCoreModel(),
            isRecommended: isRecommended,
            verseCount: verseCount,
            downloadedAtMs: downloadedAtMs
        )
    }
}

private extension BayaanFFI.FfiVerseTranslation {
    func toCoreModel() -> BayaanCoreModels.VerseTranslationEntryModel {
        BayaanCoreModels.VerseTranslationEntryModel(
            editionId: editionId,
            editionName: editionName,
            language: language,
            direction: direction == .rtl ? .rtl : .ltr,
            verseKey: verseKey.toCoreModel(),
            text: text,
            rawText: rawText,
            footnotes: footnotes
        )
    }
}

private extension BayaanFFI.FfiTranslationSearchHit {
    func toCoreModel() -> BayaanCoreModels.TranslationSearchHitModel {
        BayaanCoreModels.TranslationSearchHitModel(
            editionId: editionId,
            editionName: editionName,
            language: language,
            direction: direction == .rtl ? .rtl : .ltr,
            verseKey: verseKey.toCoreModel(),
            text: text,
            snippet: snippet
        )
    }
}

private extension BayaanFFI.FfiTafseerSpanKind {
    func toCoreModel() -> BayaanCoreModels.TafseerSpanKindModel {
        switch self {
        case .text: return .text
        case .narrator: return .narrator
        case .hadith: return .hadith
        case .quranQuote: return .quranQuote
        case .reference: return .reference
        }
    }
}

private extension BayaanFFI.FfiTafseerSectionNode {
    func toCoreModel() -> BayaanCoreModels.TafseerSectionBlockModel {
        switch self {
        case let .heading(level, text):
            return .heading(level: level, text: text)
        case let .paragraph(spans):
            return .paragraph(
                spans: spans.map {
                    BayaanCoreModels.TafseerInlineSpanModel(kind: $0.kind.toCoreModel(), text: $0.text)
                }
            )
        }
    }
}

private extension BayaanFFI.FfiTafseerCatalogEntry {
    func toCoreModel() -> BayaanCoreModels.TafseerCatalogEntryModel {
        BayaanCoreModels.TafseerCatalogEntryModel(
            identifier: identifier,
            language: language,
            name: name,
            englishName: englishName,
            authorName: authorName,
            direction: direction == .rtl ? .rtl : .ltr,
            installState: installState.toCoreModel(),
            isRecommended: isRecommended,
            verseCount: verseCount,
            downloadedAtMs: downloadedAtMs
        )
    }
}

private extension BayaanFFI.FfiVerseTafseer {
    func toCoreModel() -> BayaanCoreModels.VerseTafseerEntryModel {
        BayaanCoreModels.VerseTafseerEntryModel(
            editionId: editionId,
            editionName: editionName,
            authorName: authorName,
            language: language,
            direction: direction == .rtl ? .rtl : .ltr,
            surahNumber: surahNumber,
            fromAyah: fromAyah,
            toAyah: toAyah,
            groupVerseKey: groupVerseKey,
            rawHtml: rawHtml,
            plainText: plainText,
            sections: sections.map { $0.toCoreModel() }
        )
    }
}

private extension BayaanFFI.FfiBundledIbnKathirMeta {
    func toCoreModel() -> BayaanCoreModels.BundledIbnKathirMetaModel {
        BayaanCoreModels.BundledIbnKathirMetaModel(
            identifier: identifier,
            name: name,
            authorName: authorName,
            language: language,
            compactAssetPath: compactAssetPath,
            compactGroupCount: compactGroupCount,
            compactBytes: compactBytes,
            compactSha256: compactSha256
        )
    }
}

private extension BayaanFFI.FfiExternalLinkKind {
    func toCoreModel() -> BayaanCoreModels.ExternalLinkKindModel {
        switch self {
        case .rateApp: return .rateApp
        case .featureRequest: return .featureRequest
        case .support: return .support
        case .github: return .github
        case .terms: return .terms
        case .privacy: return .privacy
        }
    }
}

private extension BayaanCoreModels.ExternalLinkKindModel {
    func toFfi() -> BayaanFFI.FfiExternalLinkKind {
        switch self {
        case .rateApp: return .rateApp
        case .featureRequest: return .featureRequest
        case .support: return .support
        case .github: return .github
        case .terms: return .terms
        case .privacy: return .privacy
        }
    }
}

private extension BayaanFFI.FfiExternalLinkSpec {
    func toCoreModel() -> BayaanCoreModels.ExternalLinkSpecModel {
        BayaanCoreModels.ExternalLinkSpecModel(
            id: id,
            kind: kind.toCoreModel(),
            titleI18nKey: titleI18nKey,
            descriptionI18nKey: descriptionI18nKey,
            iosPrimaryUrl: iosPrimaryUrl,
            iosFallbackUrl: iosFallbackUrl,
            androidPrimaryUrl: androidPrimaryUrl,
            androidFallbackUrl: androidFallbackUrl,
            marksAsRatedBeforeOpen: marksAsRatedBeforeOpen,
            conditionalGate: conditionalGate
        )
    }
}

private extension BayaanFFI.FfiResolvedExternalLinkUrls {
    func toCoreModel() -> BayaanCoreModels.ResolvedExternalLinkUrlsModel {
        BayaanCoreModels.ResolvedExternalLinkUrlsModel(
            primaryUrl: primaryUrl,
            fallbackUrl: fallbackUrl,
            marksAsRatedBeforeOpen: marksAsRatedBeforeOpen
        )
    }
}

private extension BayaanFFI.FfiCreditItemSpec {
    func toCoreModel() -> BayaanCoreModels.CreditItemSpecModel {
        BayaanCoreModels.CreditItemSpecModel(
            titleLiteral: titleLiteral,
            titleI18nKey: titleI18nKey,
            descriptionI18nKey: descriptionI18nKey,
            link: link,
            preserveLatinDigits: preserveLatinDigits,
            interpolatesAppName: interpolatesAppName,
            interpolatesSupportUrl: interpolatesSupportUrl
        )
    }
}

private extension BayaanFFI.FfiCreditSectionSpec {
    func toCoreModel() -> BayaanCoreModels.CreditSectionSpecModel {
        BayaanCoreModels.CreditSectionSpecModel(
            id: id,
            sectionI18nKey: sectionI18nKey,
            items: items.map { $0.toCoreModel() }
        )
    }
}

private extension BayaanFFI.FfiChangelogRelease {
    func toCoreModel() -> BayaanCoreModels.ChangelogReleaseModel {
        BayaanCoreModels.ChangelogReleaseModel(
            version: version,
            releaseDate: releaseDate,
            title: title,
            highlights: highlights.map {
                BayaanCoreModels.ChangelogHighlightModel(
                    title: $0.title,
                    description: $0.description,
                    icon: $0.icon
                )
            },
            fullChangelog: fullChangelog.map {
                BayaanCoreModels.FullChangelogDetailsModel(
                    features: $0.features,
                    improvements: $0.improvements,
                    fixes: $0.fixes,
                    technical: $0.technical
                )
            }
        )
    }
}

private extension BayaanFFI.FfiChangelogSectionDisplaySpec {
    func toCoreModel() -> BayaanCoreModels.ChangelogSectionDisplaySpecModel {
        BayaanCoreModels.ChangelogSectionDisplaySpecModel(key: key, icon: icon, i18nKey: i18nKey)
    }
}

private extension BayaanFFI.FfiWhatsNewPageSpec {
    func toCoreModel() -> BayaanCoreModels.WhatsNewPageSpecModel {
        BayaanCoreModels.WhatsNewPageSpecModel(
            id: id,
            minVersion: minVersion,
            updateOnly: updateOnly,
            icon: icon,
            isCustomIcon: isCustomIcon,
            customIconName: customIconName,
            gradientStartHex: gradientStartHex,
            gradientEndHex: gradientEndHex,
            titleI18nKey: titleI18nKey,
            subtitleI18nKey: subtitleI18nKey,
            descriptionI18nKey: descriptionI18nKey,
            interpolatesAppName: interpolatesAppName
        )
    }
}

private extension BayaanFFI.FfiWhatsNewLaunchDecision {
    func toCoreModel() -> BayaanCoreModels.WhatsNewLaunchDecisionModel {
        switch self {
        case let .showModal(pages): return .showModal(pages: pages.map { $0.toCoreModel() })
        case .silentMarkSeen: return .silentMarkSeen
        case .doNotShow: return .doNotShow
        }
    }
}

private extension BayaanFFI.FfiAnalyticsPolicyStatus {
    func toCoreModel() -> BayaanCoreModels.AnalyticsPolicyStatusModel {
        BayaanCoreModels.AnalyticsPolicyStatusModel(
            isConsentGranted: isConsentGranted,
            canCapturePosthog: canCapturePosthog,
            isReadyToCapture: isReadyToCapture,
            isSentryEnabled: isSentryEnabled
        )
    }
}

private extension BayaanCoreModels.AppLifecycleStateKind {
    func toFfi() -> BayaanFFI.FfiAppLifecycleState {
        switch self {
        case .active: return .active
        case .inactive: return .inactive
        case .background: return .background
        }
    }
}

private extension BayaanFFI.FfiAnalyticsLifecycleStep {
    func toCoreModel() -> BayaanCoreModels.AnalyticsLifecycleStepModel {
        let mapped: BayaanCoreModels.AnalyticsLifecycleEventKind? = emittedEvent.map {
            switch $0 {
            case .appOpened: return .appOpened
            case .appBackgrounded: return .appBackgrounded
            }
        }
        return BayaanCoreModels.AnalyticsLifecycleStepModel(
            nowBackgrounded: nowBackgrounded,
            emittedEvent: mapped
        )
    }
}

private extension BayaanFFI.FfiAboutSettingsMetadata {
    func toCoreModel() -> BayaanCoreModels.AboutSettingsMetadataModel {
        BayaanCoreModels.AboutSettingsMetadataModel(
            appName: appName,
            urlScheme: urlScheme,
            iosBundleId: iosBundleId,
            androidBundleId: androidBundleId,
            appStoreId: appStoreId,
            supportUrl: supportUrl,
            termsUrl: termsUrl,
            privacyUrl: privacyUrl,
            githubUrl: githubUrl,
            shareBaseUrl: shareBaseUrl,
            featureKeys: featureKeys,
            comingSoonKeys: comingSoonKeys,
            subpageRoutes: subpageRoutes,
            splitMinWidth: splitMinWidth,
            listWidth: listWidth,
            pageMaxWidth: pageMaxWidth,
            defaultRoute: defaultRoute
        )
    }
}

private extension BayaanFFI.FfiSettingsSplitNavAction {
    func toCoreModel() -> BayaanCoreModels.SettingsSplitNavActionModel {
        switch self {
        case .none: return .none
        case .home: return .home
        case let .push(routeName): return .push(routeName: routeName)
        case let .replace(routeName): return .replace(routeName: routeName)
        case let .reset(routeName): return .reset(routeName: routeName)
        }
    }
}

private extension BayaanFFI.FfiPrimaryTabSpec {
    func toCoreModel() -> BayaanCoreModels.PrimaryTabSpecModel {
        let mappedId: BayaanCoreModels.PrimaryTabIdKind = switch id {
        case .home: .home
        case .surahs: .surahs
        case .search: .search
        case .collection: .collection
        case .settings: .settings
        }
        return BayaanCoreModels.PrimaryTabSpecModel(
            index: index,
            id: mappedId,
            routeName: routeName,
            labelI18nKey: labelI18nKey,
            role: role
        )
    }
}

private extension BayaanFFI.FfiRegisteredSheetSpec {
    func toCoreModel() -> BayaanCoreModels.RegisteredSheetSpecModel {
        let mappedCat: BayaanCoreModels.SheetCategoryKind = switch category {
        case .catalogAndAudio: .catalogAndAudio
        case .collection: .collection
        case .playback: .playback
        case .mushaf: .mushaf
        case .adhkar: .adhkar
        case .tilawa: .tilawa
        }
        return BayaanCoreModels.RegisteredSheetSpecModel(
            index: index,
            wireId: wireId,
            componentName: componentName,
            category: mappedCat,
            returnsValue: returnsValue
        )
    }
}

private extension BayaanFFI.FfiSheetClassification {
    func toCoreModel() -> BayaanCoreModels.SheetClassificationModel {
        switch self {
        case let .registered(spec): return .registered(spec: spec.toCoreModel())
        case let .retired(replacementWireId): return .retired(replacementWireId: replacementWireId)
        case .unknown: return .unknown
        }
    }
}

private extension BayaanFFI.FfiWidgetAmbientSound {
    func toCoreModel() -> BayaanCoreModels.WidgetAmbientSoundKind {
        switch self {
        case .rain: return .rain
        case .forest: return .forest
        case .ocean: return .ocean
        case .stream: return .stream
        case .thunder: return .thunder
        case .fireplace: return .fireplace
        case .wind: return .wind
        }
    }
}

private extension BayaanCoreModels.WidgetAmbientSoundKind {
    func toFfi() -> BayaanFFI.FfiWidgetAmbientSound {
        switch self {
        case .rain: return .rain
        case .forest: return .forest
        case .ocean: return .ocean
        case .stream: return .stream
        case .thunder: return .thunder
        case .fireplace: return .fireplace
        case .wind: return .wind
        }
    }
}

private extension BayaanFFI.FfiWidgetCommand {
    func toCoreModel() -> BayaanCoreModels.WidgetCommandModel {
        switch self {
        case let .setPlayback(playing):
            return .setPlayback(playing: playing)
        case let .playTrack(surahId, reciterId, rewayatId, ayah):
            return .playTrack(surahId: surahId, reciterId: reciterId, rewayatId: rewayatId, ayah: ayah)
        case let .playReciter(reciterId):
            return .playReciter(reciterId: reciterId)
        case let .playPlaylist(playlistId, itemId):
            return .playPlaylist(playlistId: playlistId, itemId: itemId)
        case let .startBedtime(surahId, reciterId, sleepMinutes, ambient):
            return .startBedtime(
                surahId: surahId,
                reciterId: reciterId,
                sleepMinutes: sleepMinutes,
                ambient: ambient?.toCoreModel()
            )
        case let .playAdhkar(superId, dhikrId):
            return .playAdhkar(superId: superId, dhikrId: dhikrId)
        case let .setAdhkarPlayback(playing):
            return .setAdhkarPlayback(playing: playing)
        }
    }
}

private extension BayaanCoreModels.WidgetCommandModel {
    func toFfi() -> BayaanFFI.FfiWidgetCommand {
        switch self {
        case let .setPlayback(playing):
            return .setPlayback(playing: playing)
        case let .playTrack(surahId, reciterId, rewayatId, ayah):
            return .playTrack(surahId: surahId, reciterId: reciterId, rewayatId: rewayatId, ayah: ayah)
        case let .playReciter(reciterId):
            return .playReciter(reciterId: reciterId)
        case let .playPlaylist(playlistId, itemId):
            return .playPlaylist(playlistId: playlistId, itemId: itemId)
        case let .startBedtime(surahId, reciterId, sleepMinutes, ambient):
            return .startBedtime(
                surahId: surahId,
                reciterId: reciterId,
                sleepMinutes: sleepMinutes,
                ambient: ambient?.toFfi()
            )
        case let .playAdhkar(superId, dhikrId):
            return .playAdhkar(superId: superId, dhikrId: dhikrId)
        case let .setAdhkarPlayback(playing):
            return .setAdhkarPlayback(playing: playing)
        }
    }
}

private extension BayaanFFI.FfiWidgetCommandDrainPlan {
    func toCoreModel() -> BayaanCoreModels.WidgetCommandDrainPlanModel {
        BayaanCoreModels.WidgetCommandDrainPlanModel(
            commands: commands.map { $0.toCoreModel() },
            handledThroughMs: handledThroughMs,
            staleDropped: staleDropped,
            forceContinueListeningReload: forceContinueListeningReload
        )
    }
}

private extension BayaanFFI.FfiDeepLinkThemeHint {
    func toCoreModel() -> BayaanCoreModels.DeepLinkThemeHintKind {
        self == .dark ? .dark : .light
    }
}

private extension BayaanCoreModels.DeepLinkThemeHintKind {
    func toFfi() -> BayaanFFI.FfiDeepLinkThemeHint {
        self == .dark ? .dark : .light
    }
}

private extension BayaanFFI.FfiDeepLinkRoute {
    func toCoreModel() -> BayaanCoreModels.DeepLinkRouteModel {
        switch self {
        case .player: return .player
        case .adhkarPlaying: return .adhkarPlaying
        case .adhkarRoot: return .adhkarRoot
        case let .adhkarCategory(superId, focusDhikrId):
            return .adhkarCategory(superId: superId, focusDhikrId: focusDhikrId)
        case let .adhkarReader(superId, dhikrId):
            return .adhkarReader(superId: superId, dhikrId: dhikrId)
        case let .mushafPage(page, theme):
            return .mushafPage(page: page, theme: theme?.toCoreModel())
        case let .mushafQuery(page, surah, ayah, anchor, rewayah, theme):
            return .mushafQuery(
                page: page,
                surah: surah,
                ayah: ayah,
                anchor: anchor,
                rewayah: rewayah?.toCoreModel(),
                theme: theme?.toCoreModel()
            )
        case let .quranSurah(surah, ayah, rewayah, theme):
            return .quranSurah(
                surah: surah,
                ayah: ayah,
                rewayah: rewayah?.toCoreModel(),
                theme: theme?.toCoreModel()
            )
        case let .quranVerse(surah, ayah, rewayah, word, theme):
            return .quranVerse(
                surah: surah,
                ayah: ayah,
                rewayah: rewayah?.toCoreModel(),
                word: word,
                theme: theme?.toCoreModel()
            )
        case let .reciterRecitation(slug, surah, rewayahId, startSeconds):
            return .reciterRecitation(
                slug: slug,
                surah: surah,
                rewayahId: rewayahId,
                startSeconds: startSeconds
            )
        case let .reciterProfile(slug):
            return .reciterProfile(slug: slug)
        case .collectionDownloads: return .collectionDownloads
        case .collectionPlaylists: return .collectionPlaylists
        case let .shareExtensionHandoff(defaultsKey, nonce, redirectType):
            return .shareExtensionHandoff(
                defaultsKey: defaultsKey,
                nonce: nonce,
                redirectType: redirectType
            )
        case .devRecitationSpike: return .devRecitationSpike
        case let .widgetAction(command):
            return .widgetAction(command: command.toCoreModel())
        }
    }
}

private extension BayaanCoreModels.DeepLinkRouteModel {
    func toFfi() -> BayaanFFI.FfiDeepLinkRoute {
        switch self {
        case .player: return .player
        case .adhkarPlaying: return .adhkarPlaying
        case .adhkarRoot: return .adhkarRoot
        case let .adhkarCategory(superId, focusDhikrId):
            return .adhkarCategory(superId: superId, focusDhikrId: focusDhikrId)
        case let .adhkarReader(superId, dhikrId):
            return .adhkarReader(superId: superId, dhikrId: dhikrId)
        case let .mushafPage(page, theme):
            return .mushafPage(page: page, theme: theme?.toFfi())
        case let .mushafQuery(page, surah, ayah, anchor, rewayah, theme):
            return .mushafQuery(
                page: page,
                surah: surah,
                ayah: ayah,
                anchor: anchor,
                rewayah: rewayah?.toFfi(),
                theme: theme?.toFfi()
            )
        case let .quranSurah(surah, ayah, rewayah, theme):
            return .quranSurah(
                surah: surah,
                ayah: ayah,
                rewayah: rewayah?.toFfi(),
                theme: theme?.toFfi()
            )
        case let .quranVerse(surah, ayah, rewayah, word, theme):
            return .quranVerse(
                surah: surah,
                ayah: ayah,
                rewayah: rewayah?.toFfi(),
                word: word,
                theme: theme?.toFfi()
            )
        case let .reciterRecitation(slug, surah, rewayahId, startSeconds):
            return .reciterRecitation(
                slug: slug,
                surah: surah,
                rewayahId: rewayahId,
                startSeconds: startSeconds
            )
        case let .reciterProfile(slug):
            return .reciterProfile(slug: slug)
        case .collectionDownloads: return .collectionDownloads
        case .collectionPlaylists: return .collectionPlaylists
        case let .shareExtensionHandoff(defaultsKey, nonce, redirectType):
            return .shareExtensionHandoff(
                defaultsKey: defaultsKey,
                nonce: nonce,
                redirectType: redirectType
            )
        case .devRecitationSpike: return .devRecitationSpike
        case let .widgetAction(command):
            return .widgetAction(command: command.toFfi())
        }
    }
}

private extension BayaanFFI.FfiParsedDeepLink {
    func toCoreModel() -> BayaanCoreModels.ParsedDeepLinkModel {
        let mappedPattern: BayaanCoreModels.DeepLinkPatternKindModel = switch pattern {
        case .player: .player
        case .adhkarPlaying: .adhkarPlaying
        case .adhkarRoot: .adhkarRoot
        case .adhkarCategory: .adhkarCategory
        case .adhkarCategoryFocused: .adhkarCategoryFocused
        case .adhkarReader: .adhkarReader
        case .mushafPage: .mushafPage
        case .mushafQuery: .mushafQuery
        case .quranSurah: .quranSurah
        case .quranVerse: .quranVerse
        case .reciterRecitation: .reciterRecitation
        case .collectionDownloads: .collectionDownloads
        case .collectionPlaylists: .collectionPlaylists
        case .shareExtensionHandoff: .shareExtensionHandoff
        case .devRecitationSpike: .devRecitationSpike
        case .widgetAction: .widgetAction
        case .reciterProfile: .reciterProfile
        }
        let mappedSource: BayaanCoreModels.DeepLinkSourceKind = switch source {
        case .customScheme: .customScheme
        case .devScheme: .devScheme
        case .universalLink: .universalLink
        }
        return BayaanCoreModels.ParsedDeepLinkModel(
            route: route.toCoreModel(),
            pattern: mappedPattern,
            source: mappedSource,
            canonicalUrl: canonicalUrl,
            isDevOnly: isDevOnly,
            reusesSingleMushafInstance: reusesSingleMushafInstance,
            cancelsColdMushafRestore: cancelsColdMushafRestore
        )
    }
}

private extension BayaanFFI.FfiWidgetKind {
    func toCoreModel() -> BayaanCoreModels.WidgetKindModel {
        switch self {
        case .continueListening: return .continueListening
        case .continueReading: return .continueReading
        case .quickSurah: return .quickSurah
        case .pinnedReciter: return .pinnedReciter
        case .ayahOfTheDay: return .ayahOfTheDay
        case .tasbeeh: return .tasbeeh
        case .listeningAccessory: return .listeningAccessory
        case .verseOfTheDayAccessory: return .verseOfTheDayAccessory
        case .recentlyPlayed: return .recentlyPlayed
        case .libraryShelf: return .libraryShelf
        case .bedtime: return .bedtime
        case .reciterSpotlight: return .reciterSpotlight
        case .adhkar: return .adhkar
        case .bayaanNow: return .bayaanNow
        }
    }
}

private extension BayaanCoreModels.WidgetKindModel {
    func toFfi() -> BayaanFFI.FfiWidgetKind {
        switch self {
        case .continueListening: return .continueListening
        case .continueReading: return .continueReading
        case .quickSurah: return .quickSurah
        case .pinnedReciter: return .pinnedReciter
        case .ayahOfTheDay: return .ayahOfTheDay
        case .tasbeeh: return .tasbeeh
        case .listeningAccessory: return .listeningAccessory
        case .verseOfTheDayAccessory: return .verseOfTheDayAccessory
        case .recentlyPlayed: return .recentlyPlayed
        case .libraryShelf: return .libraryShelf
        case .bedtime: return .bedtime
        case .reciterSpotlight: return .reciterSpotlight
        case .adhkar: return .adhkar
        case .bayaanNow: return .bayaanNow
        }
    }
}

private extension BayaanFFI.FfiWidgetTrack {
    func toCoreModel() -> BayaanCoreModels.WidgetTrackModel {
        BayaanCoreModels.WidgetTrackModel(
            surahId: surahId,
            surahName: surahName,
            reciterId: reciterId,
            reciterName: reciterName,
            rewayatId: rewayatId,
            artworkFile: artworkFile,
            isUserUpload: isUserUpload
        )
    }
}

private extension BayaanFFI.FfiWidgetShelfItem {
    func toCoreModel() -> BayaanCoreModels.WidgetShelfItemModel {
        BayaanCoreModels.WidgetShelfItemModel(
            surahId: surahId,
            surahName: surahName,
            reciterId: reciterId,
            reciterName: reciterName,
            rewayatId: rewayatId,
            itemId: itemId
        )
    }
}

private extension BayaanFFI.FfiWidgetPlaylist {
    func toCoreModel() -> BayaanCoreModels.WidgetPlaylistModel {
        BayaanCoreModels.WidgetPlaylistModel(
            id: id,
            name: name,
            itemCount: itemCount,
            items: items.map { $0.toCoreModel() }
        )
    }
}

private extension BayaanFFI.FfiWidgetSpotlightReciter {
    func toCoreModel() -> BayaanCoreModels.WidgetSpotlightReciterModel {
        BayaanCoreModels.WidgetSpotlightReciterModel(
            id: id,
            name: name,
            artworkFile: artworkFile,
            surahIds: surahIds
        )
    }
}

private extension BayaanFFI.FfiWidgetTasbeehEntry {
    func toCoreModel() -> BayaanCoreModels.WidgetTasbeehEntryModel {
        BayaanCoreModels.WidgetTasbeehEntryModel(count: count, target: target, day: day)
    }
}

private extension BayaanCoreModels.WidgetTasbeehEntryModel {
    func toFfi() -> BayaanFFI.FfiWidgetTasbeehEntry {
        BayaanFFI.FfiWidgetTasbeehEntry(count: count, target: target, day: day)
    }
}

private extension BayaanFFI.FfiWidgetAdhkarPeriodKind {
    func toCoreModel() -> BayaanCoreModels.WidgetAdhkarPeriodKindModel {
        self == .morning ? .morning : .evening
    }
}

private extension BayaanCoreModels.WidgetAdhkarPeriodKindModel {
    func toFfi() -> BayaanFFI.FfiWidgetAdhkarPeriodKind {
        self == .morning ? .morning : .evening
    }
}

private extension BayaanCoreModels.WidgetAdhkarSessionActionKind {
    func toFfi() -> BayaanFFI.FfiWidgetAdhkarSessionAction {
        switch self {
        case .next: return .next
        case .prev: return .prev
        case .count: return .count
        case .restart: return .restart
        }
    }
}

private extension BayaanFFI.FfiWidgetAdhkarSessionState {
    func toCoreModel() -> BayaanCoreModels.WidgetAdhkarSessionStateModel {
        BayaanCoreModels.WidgetAdhkarSessionStateModel(
            period: period.toCoreModel(),
            day: day,
            index: index,
            remaining: remaining,
            completed: completed,
            startedAtMs: startedAtMs
        )
    }
}

private extension BayaanCoreModels.WidgetAdhkarSessionStateModel {
    func toFfi() -> BayaanFFI.FfiWidgetAdhkarSessionState {
        BayaanFFI.FfiWidgetAdhkarSessionState(
            period: period.toFfi(),
            day: day,
            index: index,
            remaining: remaining,
            completed: completed,
            startedAtMs: startedAtMs
        )
    }
}

private extension BayaanFFI.FfiWidgetAdhkarSessionStep {
    func toCoreModel() -> BayaanCoreModels.WidgetAdhkarSessionStepModel {
        BayaanCoreModels.WidgetAdhkarSessionStepModel(
            state: state.toCoreModel(),
            completion: completion.map {
                BayaanCoreModels.WidgetAdhkarSessionCompletionModel(
                    category: $0.category,
                    durationMs: $0.durationMs,
                    dhikrCount: $0.dhikrCount,
                    completedAtMs: $0.completedAtMs
                )
            }
        )
    }
}

private extension BayaanFFI.FfiCompleteWidgetBundle {
    func toCoreModel() -> BayaanCoreModels.CompleteWidgetBundleModel {
        let mappedTheme: BayaanCoreModels.WidgetThemeModeKind = switch snapshot.theme {
        case .light: .light
        case .dark: .dark
        case .system: .system
        }
        let snapModel = BayaanCoreModels.WidgetSnapshotDocumentModel(
            version: snapshot.version,
            generatedAt: snapshot.generatedAt,
            theme: mappedTheme,
            nowPlaying: snapshot.nowPlaying.map {
                BayaanCoreModels.WidgetNowPlayingModel(
                    track: $0.track.toCoreModel(),
                    isPlaying: $0.isPlaying,
                    positionSec: $0.positionSec,
                    durationSec: $0.durationSec,
                    rate: $0.rate
                )
            },
            upNext: snapshot.upNext.map { $0.toCoreModel() },
            recent: snapshot.recent.map { $0.toCoreModel() },
            defaultReciter: snapshot.defaultReciter.map {
                BayaanCoreModels.WidgetReciterModel(id: $0.id, name: $0.name, artworkFile: $0.artworkFile)
            },
            reciterRecents: snapshot.reciterRecents.mapValues { $0.map { $0.toCoreModel() } },
            lastRead: snapshot.lastRead.map {
                BayaanCoreModels.WidgetLastReadModel(
                    page: $0.page,
                    surahId: $0.surahId,
                    surahName: $0.surahName,
                    juz: $0.juz,
                    openingText: $0.openingText
                )
            },
            tasbeeh: snapshot.tasbeeh.mapValues { $0.toCoreModel() },
            adhkar: snapshot.adhkar.map {
                BayaanCoreModels.WidgetAdhkarPlaybackModel(
                    superId: $0.superId,
                    dhikrId: $0.dhikrId,
                    isPlaying: $0.isPlaying
                )
            }
        )
        let contentModel = BayaanCoreModels.WidgetContentDocumentModel(
            version: content.version,
            generatedAt: content.generatedAt,
            downloads: content.downloads.map { $0.toCoreModel() },
            downloadCount: content.downloadCount,
            playlists: content.playlists.map { $0.toCoreModel() },
            spotlight: content.spotlight.map { $0.toCoreModel() },
            sleepTimerEndsAt: content.sleepTimerEndsAt
        )
        let catalogModel = BayaanCoreModels.WidgetCatalogDocumentModel(
            version: catalog.version,
            reciters: catalog.reciters.map {
                BayaanCoreModels.WidgetCatalogReciterModel(
                    id: $0.id,
                    name: $0.name,
                    artworkFile: $0.artworkFile
                )
            },
            adhkar: catalog.adhkar.map {
                BayaanCoreModels.WidgetCatalogDhikrModel(
                    id: $0.id,
                    arabic: $0.arabic,
                    translation: $0.translation,
                    repeatCount: $0.repeatCount
                )
            },
            surahDefaults: catalog.surahDefaults,
            sleepMinuteOptions: catalog.sleepMinuteOptions,
            ambientOptions: catalog.ambientOptions,
            librarySources: catalog.librarySources.map {
                BayaanCoreModels.WidgetLibrarySourceOptionModel(id: $0.id, title: $0.title)
            }
        )
        let nowMode: BayaanCoreModels.WidgetBayaanNowModeKind = switch situational.bayaanNow.mode {
        case .listening: .listening
        case .morningAdhkar: .morningAdhkar
        case .eveningAdhkar: .eveningAdhkar
        case .bedtime: .bedtime
        }
        let libShelf: BayaanCoreModels.LibraryShelfWidgetStateModel = switch situational.defaultLibraryShelf {
        case let .downloads(items, count, deepLink):
            .downloads(items: items.map { $0.toCoreModel() }, count: count, deepLink: deepLink)
        case let .playlist(playlist, deepLink):
            .playlist(playlist: playlist.toCoreModel(), deepLink: deepLink)
        case let .playlistUnavailable(deepLink):
            .playlistUnavailable(deepLink: deepLink)
        case let .noContent(deepLink):
            .noContent(deepLink: deepLink)
        }
        let pinnedState: BayaanCoreModels.PinnedReciterWidgetStateModel = switch situational.defaultPinnedReciter {
        case let .ready(id, name, artworkFile, rows):
            .ready(
                id: id,
                name: name,
                artworkFile: artworkFile,
                rows: rows.map { BayaanCoreModels.PinnedReciterRowModel(surahId: $0.surahId, rewayatId: $0.rewayatId) }
            )
        case .unavailable: .unavailable
        case .unset: .unset
        }
        let sitModel = BayaanCoreModels.WidgetSituationalBundleModel(
            localYmd: situational.localYmd,
            surahOfTheDay: situational.surahOfTheDay,
            ayahOfTheDay: situational.ayahOfTheDay.map {
                BayaanCoreModels.AyahOfTheDayStateModel(
                    ayah: BayaanCoreModels.StaticAyahEntryModel(
                        key: $0.ayah.key,
                        surahId: $0.ayah.surahId,
                        ayah: $0.ayah.ayah,
                        surahName: $0.ayah.surahName,
                        arabic: $0.ayah.arabic,
                        translation: $0.ayah.translation
                    ),
                    reference: $0.reference,
                    deepLink: $0.deepLink
                )
            },
            bedtime: BayaanCoreModels.BedtimeWidgetStateModel(
                config: BayaanCoreModels.BedtimeWidgetConfigModel(
                    surahId: situational.bedtime.config.surahId,
                    reciterId: situational.bedtime.config.reciterId,
                    reciterName: situational.bedtime.config.reciterName,
                    sleepMinutes: situational.bedtime.config.sleepMinutes,
                    ambient: situational.bedtime.config.ambient?.toCoreModel()
                ),
                surahName: situational.bedtime.surahName,
                sleepTimerActive: situational.bedtime.sleepTimerActive,
                sleepTimerEndsAtMs: situational.bedtime.sleepTimerEndsAtMs,
                relevance: situational.bedtime.relevance
            ),
            spotlightReciter: situational.spotlightReciter?.toCoreModel(),
            adhkar: BayaanCoreModels.AdhkarWidgetStateModel(
                period: situational.adhkar.period.toCoreModel(),
                superId: situational.adhkar.superId,
                sessionDay: situational.adhkar.sessionDay,
                relevance: situational.adhkar.relevance,
                smallDeepLink: situational.adhkar.smallDeepLink,
                sessionDeepLink: situational.adhkar.sessionDeepLink
            ),
            bayaanNow: BayaanCoreModels.BayaanNowWidgetStateModel(
                mode: nowMode,
                relevance: situational.bayaanNow.relevance,
                nextBoundaryMinutes: situational.bayaanNow.nextBoundaryMinutes
            ),
            recentlyPlayed: BayaanCoreModels.RecentlyPlayedWidgetShelfModel(
                tracks: situational.recentlyPlayed.tracks.map { $0.toCoreModel() },
                isSuggestion: situational.recentlyPlayed.isSuggestion
            ),
            defaultLibraryShelf: libShelf,
            defaultPinnedReciter: pinnedState,
            quickSurahIds: situational.quickSurahIds
        )
        let controlsModel = BayaanCoreModels.ControlWidgetsBundleModel(
            playbackControl: BayaanCoreModels.PlaybackControlSnapshotModel(
                isPlaying: controls.playbackControl.isPlaying,
                hasTrack: controls.playbackControl.hasTrack,
                surahName: controls.playbackControl.surahName,
                reciterName: controls.playbackControl.reciterName
            ),
            playSurahControl: BayaanCoreModels.PlaySurahControlSnapshotModel(
                surahId: controls.playSurahControl.surahId,
                surahName: controls.playSurahControl.surahName,
                defaultReciterId: controls.playSurahControl.defaultReciterId,
                defaultReciterName: controls.playSurahControl.defaultReciterName
            )
        )
        let liveModel = BayaanCoreModels.LiveActivitiesBundleModel(
            nowPlaying: liveActivities.nowPlaying.map {
                BayaanCoreModels.NowPlayingActivityStateModel(
                    surahId: $0.surahId,
                    surahName: $0.surahName,
                    reciterName: $0.reciterName,
                    artworkFile: $0.artworkFile,
                    isPlaying: $0.isPlaying,
                    positionSec: $0.positionSec,
                    durationSec: $0.durationSec,
                    rate: $0.rate,
                    anchorAt: $0.anchorAt,
                    ayah: $0.ayah.map {
                        BayaanCoreModels.NowPlayingActivityAyahModel(
                            number: $0.number,
                            count: $0.count,
                            text: $0.text
                        )
                    },
                    deepLink: $0.deepLink
                )
            },
            adhkarSession: liveActivities.adhkarSession.map {
                BayaanCoreModels.AdhkarSessionActivityStateModel(
                    listTitle: $0.listTitle,
                    preview: $0.preview,
                    position: $0.position,
                    total: $0.total,
                    isPlaying: $0.isPlaying,
                    deepLink: $0.deepLink
                )
            }
        )
        return BayaanCoreModels.CompleteWidgetBundleModel(
            snapshot: snapModel,
            content: contentModel,
            catalog: catalogModel,
            situational: sitModel,
            controls: controlsModel,
            liveActivities: liveModel
        )
    }
}

private extension BayaanFFI.FfiWidgetReloadCascadePlan {
    func toCoreModel() -> BayaanCoreModels.WidgetReloadCascadePlanModel {
        BayaanCoreModels.WidgetReloadCascadePlanModel(
            widgets: widgets.map { $0.toCoreModel() },
            controlWidgets: controlWidgets
        )
    }
}

private extension BayaanFFI.FfiWidgetCoverageReport {
    func toCoreModel() -> BayaanCoreModels.WidgetCoverageReportModel {
        BayaanCoreModels.WidgetCoverageReportModel(
            iosWidgetsCovered: iosWidgetsCovered.map { $0.toCoreModel() },
            androidGlanceWidgetsCovered: androidGlanceWidgetsCovered.map { $0.toCoreModel() },
            configurableWidgetsCovered: configurableWidgetsCovered.map { $0.toCoreModel() },
            iosControlWidgetsCovered: iosControlWidgetsCovered,
            iosLiveActivitiesCovered: iosLiveActivitiesCovered,
            errors: errors,
            isComplete: isComplete
        )
    }
}

private extension BayaanFFI.FfiReadingProgress {
    func toCoreModel() -> BayaanCoreModels.ReadingProgressModel {
        BayaanCoreModels.ReadingProgressModel(
            id: id,
            lastPage: lastPage,
            lastVerseKey: lastVerseKey?.toCoreModel(),
            rewayah: rewayah.toCoreModel(),
            scrollOffset: scrollOffset,
            pagesRead: pagesRead,
            khatmCount: khatmCount,
            updatedAtMs: updatedAtMs
        )
    }
}

private extension BayaanFFI.FfiWidgetSnapshot {
    func toCoreModel() -> BayaanCoreModels.WidgetSnapshotModel {
        BayaanCoreModels.WidgetSnapshotModel(
            generatedAtMs: generatedAtMs,
            localYmd: localYmd,
            surahOfTheDay: surahOfTheDay,
            situationalSurah: situationalSurah.map {
                BayaanCoreModels.SituationalSurahPromptModel(surah: $0.surah, reasonKey: $0.reasonKey)
            },
            adhkarTimeWindow: adhkarTimeWindow.toCoreModel(),
            situationalAdhkarSuperId: situationalAdhkarSuperId,
            adhkarDailySummary: adhkarDailySummary.toCoreModel(),
            lastListened: lastListened?.toCoreModel(),
            readingProgress: readingProgress?.toCoreModel(),
            activeChannel: activeChannel.toCoreModel(),
            playbackState: playbackState.toCoreModel(),
            bundle: bundle?.toCoreModel(),
            snapshotJson: snapshotJson,
            contentJson: contentJson,
            catalogJson: catalogJson,
            coveredIosWidgets: coveredIosWidgets.map { $0.toCoreModel() },
            coveredAndroidGlanceWidgets: coveredAndroidGlanceWidgets.map { $0.toCoreModel() },
            configurableWidgets: configurableWidgets.map { $0.toCoreModel() }
        )
    }
}

private extension BayaanFFI.FfiTasbeehReconciliationReport {
    func toCoreModel() -> BayaanCoreModels.TasbeehReconciliationReportModel {
        BayaanCoreModels.TasbeehReconciliationReportModel(
            localYmd: localYmd,
            appliedIncrements: appliedIncrements,
            resetsApplied: resetsApplied,
            staleEntriesDropped: staleEntriesDropped,
            perDhikrOps: perDhikrOps.map {
                BayaanCoreModels.PlannedTasbeehOpModel(
                    dhikrKey: $0.dhikrKey,
                    reset: $0.reset,
                    increments: $0.increments,
                    targetCount: $0.targetCount
                )
            }
        )
    }
}

private extension BayaanFFI.FfiCarTabKind {
    func toCoreModel() -> BayaanCoreModels.CarTabKindModel {
        switch self {
        case .home: return .home
        case .library: return .library
        case .reciters: return .reciters
        case .surahs: return .surahs
        }
    }
}

private extension BayaanFFI.FfiCarPlayTabBarPlan {
    func toCoreModel() -> BayaanCoreModels.CarPlayTabBarPlanModel {
        BayaanCoreModels.CarPlayTabBarPlanModel(
            titledTabs: titledTabs.map { $0.toCoreModel() },
            detachedSearchTabEnabled: detachedSearchTabEnabled
        )
    }
}

private extension BayaanFFI.FfiCarArtwork {
    func toCoreModel() -> BayaanCoreModels.CarArtworkModel {
        switch self {
        case let .surah(surahId): return .surah(surahId: surahId)
        case let .url(url): return .url(url: url)
        case let .asset(uri): return .asset(uri: uri)
        case let .monogram(label, hex): return .monogram(label: label, hex: hex)
        case let .color(label, hex): return .color(label: label, hex: hex)
        case let .icon(name, hex):
            let mapped: BayaanCoreModels.CarIconNameKind = switch name {
            case .loved: .loved
            case .playlists: .playlists
            case .downloads: .downloads
            case .uploads: .uploads
            case .reciters: .reciters
            case .random: .random
            case .playlist: .playlist
            }
            return .icon(name: mapped, hex: hex)
        }
    }
}

private extension BayaanFFI.FfiCarPlayRequest {
    func toCoreModel() -> BayaanCoreModels.CarPlayRequestModel {
        switch self {
        case let .surah(reciterId, rewayatId, surahId, startAt):
            return .surah(reciterId: reciterId, rewayatId: rewayatId, surahId: surahId, startAt: startAt)
        case let .playlist(playlistId, system, startIndex):
            return .playlist(playlistId: playlistId, system: system, startIndex: startIndex)
        case let .loved(shuffle, startIndex):
            return .loved(shuffle: shuffle, startIndex: startIndex)
        case let .downloads(startIndex):
            return .downloads(startIndex: startIndex)
        case let .uploads(startIndex):
            return .uploads(startIndex: startIndex)
        case let .resume(recitationId):
            return .resume(recitationId: recitationId)
        case .random:
            return .random
        }
    }
}

private extension BayaanFFI.FfiCarItem {
    func toCoreModel() -> BayaanCoreModels.CarItemModel {
        let mappedComp: BayaanCoreModels.CarCompletionStatusKind = switch completionStatus {
        case .notPlayed: .notPlayed
        case .partiallyPlayed: .partiallyPlayed
        case .fullyPlayed: .fullyPlayed
        }
        let mappedAction: BayaanCoreModels.CarItemActionModel = switch action {
        case let .play(request): .play(request: request.toCoreModel())
        case let .browse(target):
            switch target {
            case let .list(listId): .browse(target: .list(listId: listId))
            case let .reciter(reciterId): .browse(target: .reciter(reciterId: reciterId))
            case let .surahReciters(surahId): .browse(target: .surahReciters(surahId: surahId))
            }
        }
        return BayaanCoreModels.CarItemModel(
            id: id,
            title: title,
            subtitle: subtitle,
            artwork: artwork.toCoreModel(),
            progress: progress,
            duration: duration,
            completionStatus: mappedComp,
            isDownloaded: isDownloaded,
            action: mappedAction
        )
    }
}

private extension BayaanFFI.FfiCarSection {
    func toCoreModel() -> BayaanCoreModels.CarSectionModel {
        let mappedStyle: BayaanCoreModels.CarSectionStyleKind = switch style {
        case .rows: .rows
        case .cards: .cards
        case .circles: .circles
        }
        return BayaanCoreModels.CarSectionModel(
            id: id,
            title: title,
            style: mappedStyle,
            items: items.map { $0.toCoreModel() }
        )
    }
}

private extension BayaanFFI.FfiCarList {
    func toCoreModel() -> BayaanCoreModels.CarListModel {
        BayaanCoreModels.CarListModel(id: id, title: title, items: items.map { $0.toCoreModel() })
    }
}

private extension BayaanFFI.FfiCarReciter {
    func toCoreModel() -> BayaanCoreModels.CarReciterModel {
        BayaanCoreModels.CarReciterModel(
            id: id,
            name: name,
            artwork: artwork.toCoreModel(),
            isFavorite: isFavorite,
            rewayat: rewayat.map {
                BayaanCoreModels.CarRewayahModel(
                    id: $0.id,
                    name: $0.name,
                    style: $0.style,
                    surahIds: $0.surahIds
                )
            }
        )
    }
}

private extension BayaanFFI.FfiCarSurah {
    func toCoreModel() -> BayaanCoreModels.CarSurahModel {
        BayaanCoreModels.CarSurahModel(
            id: id,
            name: name,
            nameArabic: nameArabic,
            translation: translation,
            versesCount: versesCount
        )
    }
}

private extension BayaanFFI.FfiCarJuzGroup {
    func toCoreModel() -> BayaanCoreModels.CarJuzGroupModel {
        BayaanCoreModels.CarJuzGroupModel(
            number: number,
            endNumber: endNumber,
            title: title,
            surahIds: surahIds
        )
    }
}

private extension BayaanFFI.FfiCarVoiceSearchMetadata {
    func toCoreModel() -> BayaanCoreModels.CarVoiceSearchMetadataModel {
        BayaanCoreModels.CarVoiceSearchMetadataModel(
            reciterVocabulary: reciterVocabulary,
            playlistVocabulary: playlistVocabulary,
            librarySurahCount: librarySurahCount,
            listAliases: listAliases,
            reciterSeparators: reciterSeparators,
            honorifics: honorifics
        )
    }
}

private extension BayaanFFI.FfiCarVoiceMatch {
    func toCoreModel() -> BayaanCoreModels.CarVoiceMatchModel {
        BayaanCoreModels.CarVoiceMatchModel(
            request: request.toCoreModel(),
            identifier: identifier,
            title: title,
            artist: artist,
            artwork: artwork.toCoreModel(),
            kind: kind == .playlist ? .playlist : .item,
            score: score
        )
    }
}

private extension BayaanFFI.FfiCarCoverageReport {
    func toCoreModel() -> BayaanCoreModels.CarCoverageReportModel {
        BayaanCoreModels.CarCoverageReportModel(
            rootTabs: rootTabs.map { $0.toCoreModel() },
            recitersCount: recitersCount,
            surahsCount: surahsCount,
            juzSpanComplete: juzSpanComplete,
            juz30Count: juz30Count,
            searchRecentsCount: searchRecentsCount,
            surahArtworkBase: surahArtworkBase,
            voiceAliasesPresent: voiceAliasesPresent,
            errors: errors,
            isValid: isValid
        )
    }
}

private extension BayaanFFI.FfiCarSnapshot {
    func toCoreModel() -> BayaanCoreModels.CarSnapshotModel {
        BayaanCoreModels.CarSnapshotModel(
            generatedAtMs: generatedAtMs,
            localYmd: localYmd,
            tabs: tabs.map { $0.toCoreModel() },
            searchTabEnabled: searchTabEnabled,
            surahOfTheDay: surahOfTheDay,
            situationalSurah: situationalSurah.map {
                BayaanCoreModels.SituationalSurahPromptModel(surah: $0.surah, reasonKey: $0.reasonKey)
            },
            adhkarTimeWindow: adhkarTimeWindow.toCoreModel(),
            situationalAdhkarSuperId: situationalAdhkarSuperId,
            recents: recents.map { $0.toCoreModel() },
            favoriteReciters: favoriteReciters.map { $0.toCoreModel() },
            favoriteSurahs: favoriteSurahs.map { $0.toCoreModel() },
            userPlaylists: userPlaylists.map { $0.toCoreModel() },
            systemPlaylists: systemPlaylists.map { $0.toCoreModel() },
            featuredReciters: featuredReciters.map { $0.toCoreModel() },
            surahsCount: surahsCount,
            surahArtworkBase: surahArtworkBase,
            topReciterId: topReciterId,
            homeSections: homeSections.map { $0.toCoreModel() },
            libraryItems: libraryItems.map { $0.toCoreModel() },
            lists: lists.map { $0.toCoreModel() },
            reciters: reciters.map { $0.toCoreModel() },
            totalRecitersBeforeCap: totalRecitersBeforeCap,
            surahs: surahs.map { $0.toCoreModel() },
            juzGroups: juzGroups.map { $0.toCoreModel() },
            juz30Groups: juz30Groups.map { $0.toCoreModel() },
            downloadedKeys: downloadedKeys,
            searchRecents: searchRecents.map { $0.toCoreModel() },
            voiceSearch: voiceSearch?.toCoreModel(),
            snapshotJson: snapshotJson
        )
    }
}

// MARK: - Round 2 Remediation FFI <-> CoreModel Conversions

private extension BayaanFFI.FfiStorageUsageSummary {
    func toCoreModel() -> BayaanCoreModels.StorageUsageSummaryModel {
        let diskModel = BayaanCoreModels.StorageBreakdownModel(
            totalBytes: disk.totalBytes,
            qcfFontsBytes: disk.qcfFontsBytes,
            qcfFontsCount: disk.qcfFontsCount,
            tilawaModelsBytes: disk.tilawaModelsBytes,
            surahAudioBytes: disk.surahAudioBytes,
            surahAudioCount: disk.surahAudioCount,
            uploadsBytes: disk.uploadsBytes,
            uploadsCount: disk.uploadsCount,
            databasesBytes: disk.databasesBytes,
            cachesBytes: disk.cachesBytes,
            otherBytes: disk.otherBytes
        )
        let usageModel = BayaanCoreModels.StorageUsageBreakdownInputModel(
            downloadsBytes: usage.downloadsBytes,
            uploadsBytes: usage.uploadsBytes,
            cacheBytes: usage.cacheBytes,
            deviceTotalBytes: usage.deviceTotalBytes,
            deviceFreeBytes: usage.deviceFreeBytes,
            otherAppsBytes: usage.otherAppsBytes
        )
        let segmentsModel = BayaanCoreModels.StorageBarSegmentsModel(
            otherAppsPct: segments.otherAppsPct,
            downloadsPct: segments.downloadsPct,
            uploadsPct: segments.uploadsPct,
            cachePct: segments.cachePct,
            freePct: segments.freePct
        )
        return BayaanCoreModels.StorageUsageSummaryModel(
            disk: diskModel,
            usage: usageModel,
            segments: segmentsModel,
            tilawaModelsSubdir: tilawaModelsSubdir,
            legacyTilawaModelsSubdir: legacyTilawaModelsSubdir
        )
    }
}

private extension BayaanFFI.FfiReadingThemePreviewContent {
    func toCoreModel() -> BayaanCoreModels.ReadingThemePreviewContentModel {
        BayaanCoreModels.ReadingThemePreviewContentModel(
            rewayah: rewayah.toCoreModel(),
            surahNumber: surahNumber,
            basmala: basmala,
            verses: verses,
            joinedVersesText: joinedVersesText,
            isRewayahAuthentic: isRewayahAuthentic
        )
    }
}

private extension BayaanFFI.FfiTelemetryConfig {
    func toCoreModel() -> BayaanCoreModels.TelemetryConfigModel {
        BayaanCoreModels.TelemetryConfigModel(
            posthogHost: posthogHost,
            posthogFlushAt: posthogFlushAt,
            posthogFlushIntervalMs: posthogFlushIntervalMs,
            posthogPlatform: posthogPlatform,
            sentryTracesSampleRate: sentryTracesSampleRate,
            sentryAutoSessionTracking: sentryAutoSessionTracking,
            analyticsConsentStorageKey: analyticsConsentStorageKey,
            analyticsOptOutDefault: analyticsOptOutDefault,
            errorBoundaryMaxSessionRetries: errorBoundaryMaxSessionRetries
        )
    }
}

private extension BayaanCoreModels.WidgetSnapshotOptionsModel {
    func toFfi() -> BayaanFFI.FfiWidgetSnapshotOptions {
        BayaanFFI.FfiWidgetSnapshotOptions(
            cachedSurahArtworkIds: cachedSurahArtworkIds,
            cachedReciterArtworkIds: cachedReciterArtworkIds,
            configuredPlaySurahControlId: configuredPlaySurahControlId,
            adhkarFeatureEnabled: adhkarFeatureEnabled,
            bedtimeFeatureEnabled: bedtimeFeatureEnabled,
            lastReadOpeningTextOverride: lastReadOpeningTextOverride
        )
    }
}

private extension BayaanFFI.FfiWidgetArtworkRequests {
    func toCoreModel() -> BayaanCoreModels.WidgetArtworkRequestsModel {
        BayaanCoreModels.WidgetArtworkRequestsModel(
            surahIds: surahIds,
            reciterIds: reciterIds
        )
    }
}

private extension BayaanFFI.FfiWidgetPendingEvent {
    func toCoreModel() -> BayaanCoreModels.WidgetPendingEventModel {
        BayaanCoreModels.WidgetPendingEventModel(
            name: name,
            propsJson: propsJson,
            completedAtMs: completedAtMs
        )
    }
}
