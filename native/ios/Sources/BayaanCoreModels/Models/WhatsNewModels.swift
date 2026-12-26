import Foundation

public struct ChangelogHighlightModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(title):\(icon)" }
    public let title: String
    public let description: String
    public let icon: String

    public init(title: String, description: String, icon: String) {
        self.title = title
        self.description = description
        self.icon = icon
    }
}

public struct FullChangelogDetailsModel: Hashable, Codable, Sendable {
    public let features: [String]
    public let improvements: [String]
    public let fixes: [String]
    public let technical: [String]

    public init(features: [String], improvements: [String], fixes: [String], technical: [String]) {
        self.features = features
        self.improvements = improvements
        self.fixes = fixes
        self.technical = technical
    }
}

public struct ChangelogReleaseModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { version }
    public let version: String
    public let releaseDate: String
    public let title: String
    public let highlights: [ChangelogHighlightModel]
    public let fullChangelog: FullChangelogDetailsModel?

    public init(
        version: String,
        releaseDate: String,
        title: String,
        highlights: [ChangelogHighlightModel],
        fullChangelog: FullChangelogDetailsModel?
    ) {
        self.version = version
        self.releaseDate = releaseDate
        self.title = title
        self.highlights = highlights
        self.fullChangelog = fullChangelog
    }
}

public struct ChangelogSectionDisplaySpecModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let icon: String
    public let i18nKey: String

    public init(key: String, icon: String, i18nKey: String) {
        self.key = key
        self.icon = icon
        self.i18nKey = i18nKey
    }
}

public struct WhatsNewPageSpecModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let minVersion: String
    public let updateOnly: Bool
    public let icon: String
    public let isCustomIcon: Bool
    public let customIconName: String?
    public let gradientStartHex: String?
    public let gradientEndHex: String?
    public let titleI18nKey: String
    public let subtitleI18nKey: String?
    public let descriptionI18nKey: String
    public let interpolatesAppName: Bool

    public init(
        id: String,
        minVersion: String,
        updateOnly: Bool,
        icon: String,
        isCustomIcon: Bool,
        customIconName: String?,
        gradientStartHex: String?,
        gradientEndHex: String?,
        titleI18nKey: String,
        subtitleI18nKey: String?,
        descriptionI18nKey: String,
        interpolatesAppName: Bool
    ) {
        self.id = id
        self.minVersion = minVersion
        self.updateOnly = updateOnly
        self.icon = icon
        self.isCustomIcon = isCustomIcon
        self.customIconName = customIconName
        self.gradientStartHex = gradientStartHex
        self.gradientEndHex = gradientEndHex
        self.titleI18nKey = titleI18nKey
        self.subtitleI18nKey = subtitleI18nKey
        self.descriptionI18nKey = descriptionI18nKey
        self.interpolatesAppName = interpolatesAppName
    }
}

public enum WhatsNewLaunchDecisionModel: Hashable, Codable, Sendable {
    case showModal(pages: [WhatsNewPageSpecModel])
    case silentMarkSeen
    case doNotShow
}
