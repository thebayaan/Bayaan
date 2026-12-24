import Foundation

#if DEBUG
extension PreviewBayaanEngine {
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
}
#endif
