import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiCarTabKind {
    func toCoreModel() -> BayaanCoreModels.CarTabKindModel {
        switch self {
        case .home: return .home
        case .library: return .library
        case .reciters: return .reciters
        case .surahs: return .surahs
        }
    }
}

extension BayaanFFI.FfiCarPlayTabBarPlan {
    func toCoreModel() -> BayaanCoreModels.CarPlayTabBarPlanModel {
        BayaanCoreModels.CarPlayTabBarPlanModel(
            titledTabs: titledTabs.map { $0.toCoreModel() },
            detachedSearchTabEnabled: detachedSearchTabEnabled
        )
    }
}

extension BayaanFFI.FfiCarArtwork {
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

extension BayaanFFI.FfiCarPlayRequest {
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

extension BayaanFFI.FfiCarItem {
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

extension BayaanFFI.FfiCarSection {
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

extension BayaanFFI.FfiCarList {
    func toCoreModel() -> BayaanCoreModels.CarListModel {
        BayaanCoreModels.CarListModel(id: id, title: title, items: items.map { $0.toCoreModel() })
    }
}

extension BayaanFFI.FfiCarReciter {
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

extension BayaanFFI.FfiCarSurah {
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

extension BayaanFFI.FfiCarJuzGroup {
    func toCoreModel() -> BayaanCoreModels.CarJuzGroupModel {
        BayaanCoreModels.CarJuzGroupModel(
            number: number,
            endNumber: endNumber,
            title: title,
            surahIds: surahIds
        )
    }
}

extension BayaanFFI.FfiCarVoiceSearchMetadata {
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

extension BayaanFFI.FfiCarVoiceMatch {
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

extension BayaanFFI.FfiCarCoverageReport {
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

extension BayaanFFI.FfiCarSnapshot {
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
            topRewayatId: topRewayatId,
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
