import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.BayaanError {
    func toCoreError() -> BayaanCoreModels.BayaanError {
        switch self {
        case let .InvalidSurah(surah): return .invalidSurah(surah: surah)
        case let .InvalidAyah(surah, ayah, maxAyah): return .invalidAyah(surah: surah, ayah: ayah, maxAyah: maxAyah)
        case let .InvalidVerseKey(input): return .invalidVerseKey(input: input)
        case let .InvalidVerseIndex(index): return .invalidVerseIndex(index: index)
        case let .InvalidPage(page, maxPage): return .invalidPage(page: page, maxPage: maxPage)
        case let .UnsupportedRewayah(input): return .unsupportedRewayah(rewayah: input)
        case let .DatabaseNotOpen(name): return .databaseNotOpen(name: name)
        case let .DatabaseError(message): return .databaseError(message: message)
        case let .DecompressionError(message): return .decompressionError(message: message)
        case let .SerializationError(message): return .serializationError(message: message)
        case let .NotFound(entity, key): return .notFound(entity: entity, key: key)
        case let .InvalidArgument(message): return .invalidArgument(message: message)
        case let .AudioError(message): return .audioError(message: message)
        case let .IoError(message): return .ioError(message: message)
        case .Cancelled: return .cancelled
        }
    }
}

extension BayaanFFI.FfiAssetLoadReport {
    func toCoreModel() -> BayaanCoreModels.AssetLoadReport {
        BayaanCoreModels.AssetLoadReport(
            mushafLoaded: mushafLoaded,
            fontsLoadedCount: fontsLoadedCount,
            qpcTajweedLoaded: qpcTajweedLoaded,
            localesLoaded: localesLoaded,
            searchLoaded: searchLoaded,
            irabLoaded: irabLoaded,
            wordStudyLoaded: wordStudyLoaded,
            wbwLoaded: wbwLoaded,
            timestampsLoaded: timestampsLoaded,
            adhkarLoaded: adhkarLoaded,
            adhkarCount: adhkarCount,
            recitersLoaded: recitersLoaded,
            recitersCount: recitersCount,
            bundledTranslationsImported: bundledTranslationsImported,
            bundledTafaseerImported: bundledTafaseerImported
        )
    }
}

extension BayaanFFI.FfiMemoryEvictionReport {
    func toCoreModel() -> BayaanCoreModels.MemoryEvictionReport {
        BayaanCoreModels.MemoryEvictionReport(
            evictedPages: evictedPages,
            evictedGeometries: evictedGeometries,
            evictedIdleConnections: evictedIdleConnections,
            evictedRewayahUnits: evictedRewayahUnits,
            freedBytesEstimate: freedBytesEstimate
        )
    }
}

extension BayaanFFI.FfiUserDataDomain {
    func toCoreModel() -> BayaanCoreModels.UserDataDomain {
        switch self {
        case .settings: return .settings
        case .bookmarks: return .bookmarks
        case .highlights: return .highlights
        case .notes: return .notes
        case .playlists: return .playlists
        case .lovedTracks: return .lovedTracks
        case .favoriteReciters: return .favoriteReciters
        case .recentlyPlayed: return .recentlyPlayed
        case .adhkar: return .adhkar
        case .downloads: return .downloads
        case .uploads: return .uploads
        case .recitationLog: return .recitationLog
        case .searchHistory: return .searchHistory
        case .analytics: return .analytics
        }
    }
}

extension BayaanFFI.FfiEngineEvent {
    func toCoreModel() -> BayaanCoreModels.EngineEvent {
        switch self {
        case let .assetsHydrated(report):
            return .assetsHydrated(report: report.toCoreModel())
        case let .audioTransition(transition):
            return .audioTransition(transition: transition.toCoreModel())
        case let .downloadProgress(taskId, kind, bytesDone, bytesTotal, state):
            return .downloadProgress(
                taskId: taskId,
                kind: kind.toCoreModel(),
                bytesDone: bytesDone,
                bytesTotal: bytesTotal,
                state: state.toCoreModel()
            )
        case let .userDataChanged(domains):
            return .userDataChanged(domains: domains.map { $0.toCoreModel() })
        case let .migrationProgress(stage, completedStages, totalStages):
            return .migrationProgress(stage: stage, completedStages: completedStages, totalStages: totalStages)
        case let .memoryPressureHandled(freedBytesEstimate):
            return .memoryPressureHandled(freedBytesEstimate: freedBytesEstimate)
        case let .catalogUpdated(catalogVersion):
            return .catalogUpdated(catalogVersion: catalogVersion)
        }
    }
}
