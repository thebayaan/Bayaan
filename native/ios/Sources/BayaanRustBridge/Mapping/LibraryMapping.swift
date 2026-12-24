import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiUserPlaylist {
    func toCoreModel() -> BayaanCoreModels.UserPlaylistRecord {
        BayaanCoreModels.UserPlaylistRecord(
            id: id,
            name: name,
            description: description,
            color: color,
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs,
            itemCount: itemCount
        )
    }
}

extension BayaanCoreModels.UserPlaylistRecord {
    func toFfi() -> BayaanFFI.FfiUserPlaylist {
        BayaanFFI.FfiUserPlaylist(
            id: id,
            name: name,
            description: description,
            color: color,
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs,
            itemCount: itemCount
        )
    }
}

extension BayaanFFI.FfiPlaylistTrack {
    func toCoreModel() -> BayaanCoreModels.PlaylistTrackRecord {
        BayaanCoreModels.PlaylistTrackRecord(
            id: id,
            playlistId: playlistId,
            surahNumber: surahNumber,
            reciterId: reciterId,
            rewayatId: rewayatId,
            userRecitationId: userRecitationId,
            orderIndex: orderIndex,
            addedAtMs: addedAtMs
        )
    }
}

extension BayaanCoreModels.PlaylistTrackRecord {
    func toFfi() -> BayaanFFI.FfiPlaylistTrack {
        BayaanFFI.FfiPlaylistTrack(
            id: id,
            playlistId: playlistId,
            surahNumber: surahNumber,
            reciterId: reciterId,
            rewayatId: rewayatId,
            userRecitationId: userRecitationId,
            orderIndex: orderIndex,
            addedAtMs: addedAtMs
        )
    }
}

extension BayaanFFI.FfiFavoriteReciter {
    func toCoreModel() -> BayaanCoreModels.FavoriteReciterRecord {
        BayaanCoreModels.FavoriteReciterRecord(reciterId: reciterId, rewayatId: rewayatId, createdAtMs: createdAtMs)
    }
}

extension BayaanFFI.FfiFavoriteSurah {
    func toCoreModel() -> BayaanCoreModels.FavoriteSurahRecord {
        BayaanCoreModels.FavoriteSurahRecord(
            id: id,
            surahNumber: surahNumber,
            reciterId: reciterId,
            rewayatId: rewayatId,
            userRecitationId: userRecitationId,
            createdAtMs: createdAtMs
        )
    }
}

extension BayaanFFI.FfiListeningHistoryEntry {
    func toCoreModel() -> BayaanCoreModels.ListeningHistoryRecord {
        BayaanCoreModels.ListeningHistoryRecord(
            id: id,
            reciterId: reciterId,
            rewayatId: rewayatId,
            surahNumber: surahNumber,
            positionMs: positionMs,
            durationMs: durationMs,
            isUserUpload: isUserUpload,
            userRecitationId: userRecitationId,
            titleOverride: titleOverride,
            artistOverride: artistOverride,
            playCount: playCount,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanCoreModels.ListeningHistoryRecord {
    func toFfi() -> BayaanFFI.FfiListeningHistoryEntry {
        BayaanFFI.FfiListeningHistoryEntry(
            id: id,
            reciterId: reciterId,
            rewayatId: rewayatId,
            surahNumber: surahNumber,
            positionMs: positionMs,
            durationMs: durationMs,
            isUserUpload: isUserUpload,
            userRecitationId: userRecitationId,
            titleOverride: titleOverride,
            artistOverride: artistOverride,
            playCount: playCount,
            updatedAtMs: updatedAtMs
        )
    }
}
