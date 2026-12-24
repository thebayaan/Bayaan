import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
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
}
