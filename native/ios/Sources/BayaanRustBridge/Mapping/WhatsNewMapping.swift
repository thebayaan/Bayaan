import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiChangelogRelease {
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

extension BayaanFFI.FfiChangelogSectionDisplaySpec {
    func toCoreModel() -> BayaanCoreModels.ChangelogSectionDisplaySpecModel {
        BayaanCoreModels.ChangelogSectionDisplaySpecModel(key: key, icon: icon, i18nKey: i18nKey)
    }
}

extension BayaanFFI.FfiWhatsNewPageSpec {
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

extension BayaanFFI.FfiWhatsNewLaunchDecision {
    func toCoreModel() -> BayaanCoreModels.WhatsNewLaunchDecisionModel {
        switch self {
        case let .showModal(pages): return .showModal(pages: pages.map { $0.toCoreModel() })
        case .silentMarkSeen: return .silentMarkSeen
        case .doNotShow: return .doNotShow
        }
    }
}
