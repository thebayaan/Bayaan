import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiWidgetAmbientSound {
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

extension BayaanCoreModels.WidgetAmbientSoundKind {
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

extension BayaanFFI.FfiWidgetCommand {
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

extension BayaanCoreModels.WidgetCommandModel {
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

extension BayaanFFI.FfiWidgetCommandDrainPlan {
    func toCoreModel() -> BayaanCoreModels.WidgetCommandDrainPlanModel {
        BayaanCoreModels.WidgetCommandDrainPlanModel(
            commands: commands.map { $0.toCoreModel() },
            handledThroughMs: handledThroughMs,
            staleDropped: staleDropped,
            forceContinueListeningReload: forceContinueListeningReload
        )
    }
}

extension BayaanFFI.FfiWidgetKind {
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

extension BayaanCoreModels.WidgetKindModel {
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

extension BayaanFFI.FfiWidgetTrack {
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

extension BayaanFFI.FfiWidgetShelfItem {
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

extension BayaanFFI.FfiWidgetPlaylist {
    func toCoreModel() -> BayaanCoreModels.WidgetPlaylistModel {
        BayaanCoreModels.WidgetPlaylistModel(
            id: id,
            name: name,
            itemCount: itemCount,
            items: items.map { $0.toCoreModel() }
        )
    }
}

extension BayaanFFI.FfiWidgetSpotlightReciter {
    func toCoreModel() -> BayaanCoreModels.WidgetSpotlightReciterModel {
        BayaanCoreModels.WidgetSpotlightReciterModel(
            id: id,
            name: name,
            artworkFile: artworkFile,
            surahIds: surahIds
        )
    }
}

extension BayaanFFI.FfiWidgetTasbeehEntry {
    func toCoreModel() -> BayaanCoreModels.WidgetTasbeehEntryModel {
        BayaanCoreModels.WidgetTasbeehEntryModel(count: count, target: target, day: day)
    }
}

extension BayaanCoreModels.WidgetTasbeehEntryModel {
    func toFfi() -> BayaanFFI.FfiWidgetTasbeehEntry {
        BayaanFFI.FfiWidgetTasbeehEntry(count: count, target: target, day: day)
    }
}

extension BayaanFFI.FfiTasbeehReconciliationReport {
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
