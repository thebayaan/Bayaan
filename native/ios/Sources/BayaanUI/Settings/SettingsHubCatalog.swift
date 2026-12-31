import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

// MARK: - Canonical 11 Settings Subpage Routes (`app/(tabs)/(d.settings)/`)

public enum SettingsRoute: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case mushafSettings = "mushaf-settings"
    case readingTheme = "reading-theme"
    case translations = "translations"
    case reminders = "reminders"
    case defaultReciter = "default-reciter"
    case reciterChoice = "reciter-choice"
    case language = "language"
    case storage = "storage"
    case whatsNew = "whats-new"
    case about = "about"
    case credits = "credits"
    /// Not in RN: listed only after an import from the old app was left out or failed.
    case dataMigration = "data-migration"

    public var id: String { rawValue }

    /// Nested subpages keep their back button even in iPad Split-View (`_layout.tsx:122-126`).
    public var isNestedRoute: Bool {
        self == .readingTheme
    }
}

// MARK: - Settings Hub Catalog Model (1:1 `components/settings/settingsItems.ts`)

public struct SettingsHubItemSpec: Identifiable, Hashable, Sendable {
    public let id: String
    public let route: SettingsRoute?
    public let externalKind: ExternalLinkKindModel?
    public let icon: SettingsVectorIconKind
    public let isFeatherIcon: Bool
    public let titleI18nKey: String
    public let titleFallback: String
    public let descriptionI18nKey: String
    public let descriptionFallback: String
    public let interpolatesAppNameInTitle: Bool
    public let interpolatesAppNameInDescription: Bool

    public var isExternal: Bool { externalKind != nil }
}

public struct SettingsHubSectionSpec: Identifiable, Hashable, Sendable {
    public let id: String
    public let headerI18nKey: String
    public let headerFallback: String
    public let interpolatesAppName: Bool
    public let items: [SettingsHubItemSpec]
}

public enum SettingsHubCatalog {
    /// Builds the exact 5 grouped Settings sections (`Quran`, `Audio & Playback`, `App & Data`,
    /// `Feedback`, `About Bayaan`) honoring Rust branding gates for `rateApp` and `github`.
    public static func sections(engine: any BayaanEngineProtocol) -> [SettingsHubSectionSpec] {
        let meta = engine.settingsAboutMetadata()
        let canReview = engine.settingsCanOpenAppStoreForReview(
            platform: .ios,
            appStoreId: meta.appStoreId.isEmpty ? nil : meta.appStoreId
        )
        let hasGithub = !meta.githubUrl.isEmpty

        var feedbackItems: [SettingsHubItemSpec] = []
        if canReview {
            feedbackItems.append(
                SettingsHubItemSpec(
                    id: "rateApp",
                    route: nil,
                    externalKind: .rateApp,
                    icon: .threeStarsReview,
                    isFeatherIcon: false,
                    titleI18nKey: "settings:index.items.rateApp.title",
                    titleFallback: "Write a Review",
                    descriptionI18nKey: "settings:index.items.rateApp.description",
                    descriptionFallback: "Share your experience with others",
                    interpolatesAppNameInTitle: false,
                    interpolatesAppNameInDescription: false
                )
            )
        }
        feedbackItems.append(contentsOf: [
            SettingsHubItemSpec(
                id: "featureRequest",
                route: nil,
                externalKind: .featureRequest,
                icon: .lightbulb,
                isFeatherIcon: false,
                titleI18nKey: "settings:index.items.featureRequest.title",
                titleFallback: "Feature Requests",
                descriptionI18nKey: "settings:index.items.featureRequest.description",
                descriptionFallback: "Suggest improvements and new features",
                interpolatesAppNameInTitle: false,
                interpolatesAppNameInDescription: false
            ),
            SettingsHubItemSpec(
                id: "support",
                route: nil,
                externalKind: .support,
                icon: .chatBubble,
                isFeatherIcon: false,
                titleI18nKey: "settings:index.items.support.title",
                titleFallback: "Help & Support",
                descriptionI18nKey: "settings:index.items.support.description",
                descriptionFallback: "Get assistance with using \(meta.appName)",
                interpolatesAppNameInTitle: false,
                interpolatesAppNameInDescription: true
            ),
        ])

        var aboutItems: [SettingsHubItemSpec] = [
            SettingsHubItemSpec(
                id: "whatsNew",
                route: .whatsNew,
                externalKind: nil,
                icon: .giftBox,
                isFeatherIcon: false,
                titleI18nKey: "settings:index.items.whatsNew.title",
                titleFallback: "What's New",
                descriptionI18nKey: "settings:index.items.whatsNew.description",
                descriptionFallback: "See what's new in this version",
                interpolatesAppNameInTitle: false,
                interpolatesAppNameInDescription: false
            ),
            SettingsHubItemSpec(
                id: "about",
                route: .about,
                externalKind: nil,
                icon: .infoRounded,
                isFeatherIcon: false,
                titleI18nKey: "settings:index.items.about.title",
                titleFallback: "About \(meta.appName)",
                descriptionI18nKey: "settings:index.items.about.description",
                descriptionFallback: "Learn more about our mission",
                interpolatesAppNameInTitle: true,
                interpolatesAppNameInDescription: false
            ),
            SettingsHubItemSpec(
                id: "credits",
                route: .credits,
                externalKind: nil,
                icon: .medal,
                isFeatherIcon: false,
                titleI18nKey: "settings:index.items.credits.title",
                titleFallback: "Credits",
                descriptionI18nKey: "settings:index.items.credits.description",
                descriptionFallback: "View contributors and acknowledgments",
                interpolatesAppNameInTitle: false,
                interpolatesAppNameInDescription: false
            ),
        ]
        if hasGithub {
            aboutItems.append(
                SettingsHubItemSpec(
                    id: "github",
                    route: nil,
                    externalKind: .github,
                    icon: .featherGithub,
                    isFeatherIcon: true,
                    titleI18nKey: "settings:index.items.github.title",
                    titleFallback: "Contribute on GitHub",
                    descriptionI18nKey: "settings:index.items.github.description",
                    descriptionFallback: "\(meta.appName) is now open source. Star, report issues, or submit a PR",
                    interpolatesAppNameInTitle: false,
                    interpolatesAppNameInDescription: true
                )
            )
        }
        aboutItems.append(contentsOf: [
            SettingsHubItemSpec(
                id: "terms",
                route: nil,
                externalKind: .terms,
                icon: .docCheck,
                isFeatherIcon: false,
                titleI18nKey: "settings:index.items.terms.title",
                titleFallback: "Terms of Service",
                descriptionI18nKey: "settings:index.items.terms.description",
                descriptionFallback: "Read our terms of service",
                interpolatesAppNameInTitle: false,
                interpolatesAppNameInDescription: false
            ),
            SettingsHubItemSpec(
                id: "privacy",
                route: nil,
                externalKind: .privacy,
                icon: .shieldLock,
                isFeatherIcon: false,
                titleI18nKey: "settings:index.items.privacy.title",
                titleFallback: "Privacy Policy",
                descriptionI18nKey: "settings:index.items.privacy.description",
                descriptionFallback: "View our privacy policy",
                interpolatesAppNameInTitle: false,
                interpolatesAppNameInDescription: false
            ),
        ])

        var appDataExtras: [SettingsHubItemSpec] = []
        if RnUpgradeCoordinator.canImportLater(engine: engine) {
            let isArabic = engine.currentLanguage() == .ar
            appDataExtras.append(
                SettingsHubItemSpec(
                    id: "dataMigration",
                    route: .dataMigration,
                    externalKind: nil,
                    icon: .download,
                    isFeatherIcon: false,
                    titleI18nKey: "native:upgrade.pageTitle",
                    titleFallback: isArabic ? "نقل البيانات" : "Data Migration",
                    descriptionI18nKey: "native:upgrade.pageDescription",
                    descriptionFallback: isArabic ? "استيراد بيانات التطبيق السابق" : "Import the data of the old app",
                    interpolatesAppNameInTitle: false,
                    interpolatesAppNameInDescription: false
                )
            )
        }

        return [
            SettingsHubSectionSpec(
                id: "quran",
                headerI18nKey: "settings:index.sections.quran",
                headerFallback: "Quran",
                interpolatesAppName: false,
                items: [
                    SettingsHubItemSpec(
                        id: "mushafSettings",
                        route: .mushafSettings,
                        externalKind: nil,
                        icon: .quran,
                        isFeatherIcon: false,
                        titleI18nKey: "settings:index.items.mushafSettings.title",
                        titleFallback: "Mushaf Settings",
                        descriptionI18nKey: "settings:index.items.mushafSettings.description",
                        descriptionFallback: "Customize Quran display options",
                        interpolatesAppNameInTitle: false,
                        interpolatesAppNameInDescription: false
                    ),
                    SettingsHubItemSpec(
                        id: "translations",
                        route: .translations,
                        externalKind: nil,
                        icon: .dualPages,
                        isFeatherIcon: false,
                        titleI18nKey: "settings:index.items.translations.title",
                        titleFallback: "Translations & Tafaseer",
                        descriptionI18nKey: "settings:index.items.translations.description",
                        descriptionFallback: "Manage Quran translations and commentary",
                        interpolatesAppNameInTitle: false,
                        interpolatesAppNameInDescription: false
                    ),
                    SettingsHubItemSpec(
                        id: "reminders",
                        route: .reminders,
                        externalKind: nil,
                        icon: .featherBell,
                        isFeatherIcon: true,
                        titleI18nKey: "settings:index.items.reminders.title",
                        titleFallback: "Reminders",
                        descriptionI18nKey: "settings:index.items.reminders.description",
                        descriptionFallback: "Daily reading and Al-Kahf on Fridays",
                        interpolatesAppNameInTitle: false,
                        interpolatesAppNameInDescription: false
                    ),
                ]
            ),
            SettingsHubSectionSpec(
                id: "audio",
                headerI18nKey: "settings:index.sections.audio",
                headerFallback: "Audio & Playback",
                interpolatesAppName: false,
                items: [
                    SettingsHubItemSpec(
                        id: "defaultReciter",
                        route: .defaultReciter,
                        externalKind: nil,
                        icon: .personAudio,
                        isFeatherIcon: false,
                        titleI18nKey: "settings:index.items.defaultReciter.title",
                        titleFallback: "Default Reciter",
                        descriptionI18nKey: "settings:index.items.defaultReciter.description",
                        descriptionFallback: "Choose your preferred reciter",
                        interpolatesAppNameInTitle: false,
                        interpolatesAppNameInDescription: false
                    ),
                    SettingsHubItemSpec(
                        id: "reciterChoice",
                        route: .reciterChoice,
                        externalKind: nil,
                        icon: .selectionList,
                        isFeatherIcon: false,
                        titleI18nKey: "settings:index.items.reciterChoice.title",
                        titleFallback: "Reciter Choice",
                        descriptionI18nKey: "settings:index.items.reciterChoice.description",
                        descriptionFallback: "Customize reciter selection",
                        interpolatesAppNameInTitle: false,
                        interpolatesAppNameInDescription: false
                    ),
                ]
            ),
            SettingsHubSectionSpec(
                id: "appData",
                headerI18nKey: "settings:index.sections.appData",
                headerFallback: "App & Data",
                interpolatesAppName: false,
                items: [
                    SettingsHubItemSpec(
                        id: "language",
                        route: .language,
                        externalKind: nil,
                        icon: .featherGlobe,
                        isFeatherIcon: true,
                        titleI18nKey: "common:language.title",
                        titleFallback: "Language",
                        descriptionI18nKey: "common:language.description",
                        descriptionFallback: "Choose the app language",
                        interpolatesAppNameInTitle: false,
                        interpolatesAppNameInDescription: false
                    ),
                    SettingsHubItemSpec(
                        id: "storage",
                        route: .storage,
                        externalKind: nil,
                        icon: .database,
                        isFeatherIcon: false,
                        titleI18nKey: "settings:index.items.storage.title",
                        titleFallback: "Storage",
                        descriptionI18nKey: "settings:index.items.storage.description",
                        descriptionFallback: "View and manage storage usage",
                        interpolatesAppNameInTitle: false,
                        interpolatesAppNameInDescription: false
                    ),
                ] + appDataExtras
            ),
            SettingsHubSectionSpec(
                id: "feedback",
                headerI18nKey: "settings:index.sections.feedback",
                headerFallback: "Feedback",
                interpolatesAppName: false,
                items: feedbackItems
            ),
            SettingsHubSectionSpec(
                id: "about",
                headerI18nKey: "settings:index.sections.about",
                headerFallback: "About \(meta.appName)",
                interpolatesAppName: true,
                items: aboutItems
            ),
        ]
    }
}
