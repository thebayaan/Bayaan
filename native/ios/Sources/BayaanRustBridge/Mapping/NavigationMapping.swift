import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiPrimaryTabSpec {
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

extension BayaanFFI.FfiRegisteredSheetSpec {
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

extension BayaanFFI.FfiSheetClassification {
    func toCoreModel() -> BayaanCoreModels.SheetClassificationModel {
        switch self {
        case let .registered(spec): return .registered(spec: spec.toCoreModel())
        case let .retired(replacementWireId): return .retired(replacementWireId: replacementWireId)
        case .unknown: return .unknown
        }
    }
}

extension BayaanFFI.FfiDeepLinkThemeHint {
    func toCoreModel() -> BayaanCoreModels.DeepLinkThemeHintKind {
        self == .dark ? .dark : .light
    }
}

extension BayaanCoreModels.DeepLinkThemeHintKind {
    func toFfi() -> BayaanFFI.FfiDeepLinkThemeHint {
        self == .dark ? .dark : .light
    }
}

extension BayaanFFI.FfiDeepLinkRoute {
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

extension BayaanCoreModels.DeepLinkRouteModel {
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

extension BayaanFFI.FfiParsedDeepLink {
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
