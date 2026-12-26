import Foundation

/// Links, credits, the changelog and privacy settings.
public protocol BayaanSettingsBridge: AnyObject, Sendable {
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
}
