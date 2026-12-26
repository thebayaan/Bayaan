import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    @discardableResult
    public func addBookmark(_ bookmark: BayaanCoreModels.Bookmark) -> Bool {
        let ffi = BayaanFFI.Bookmark(
            id: bookmark.id,
            verseKey: bookmark.verseKey.toFfi(),
            pageNumber: bookmark.pageNumber,
            folderId: nil,
            label: bookmark.label,
            createdAtMs: bookmark.createdAtMs,
            updatedAtMs: bookmark.createdAtMs
        )
        return (try? engine.addBookmark(bookmark: ffi)) != nil
    }

    public func removeBookmark(verseKey: BayaanCoreModels.VerseKey) -> Bool {
        (try? engine.removeBookmark(verseKey: verseKey.toFfi())) ?? false
    }

    public func listBookmarks() -> [BayaanCoreModels.Bookmark] {
        (try? engine.listFlatBookmarks().map { bm in
            BayaanCoreModels.Bookmark(
                id: bm.id,
                verseKey: BayaanCoreModels.VerseKey(surah: bm.surahNumber, ayah: bm.ayahNumber),
                pageNumber: bm.pageNumber,
                label: bm.label,
                createdAtMs: bm.createdAtMs,
                anchor: bm.verseKey,
                rewayahId: bm.rewayahId.toCoreModel()
            )
        }) ?? []
    }

    @discardableResult
    public func upsertNote(_ note: BayaanCoreModels.VerseNote) -> Bool {
        let ffi = BayaanFFI.VerseNote(
            id: note.id,
            verseKey: note.verseKey.toFfi(),
            body: note.body,
            tags: note.tags,
            createdAtMs: note.updatedAtMs,
            updatedAtMs: note.updatedAtMs
        )
        return (try? engine.upsertNote(note: ffi)) != nil
    }

    public func getNote(for verseKey: BayaanCoreModels.VerseKey) -> BayaanCoreModels.VerseNote? {
        guard let first = try? engine.notesForVerse(verseKey: verseKey.toFfi()).first else {
            return nil
        }
        return BayaanCoreModels.VerseNote(
            id: first.id,
            verseKey: first.verseKey.toCoreModel(),
            body: first.body,
            tags: first.tags,
            updatedAtMs: first.updatedAtMs
        )
    }

    public func upsertHighlight(_ highlight: BayaanCoreModels.VerseHighlight) {
        let ffi = BayaanFFI.VerseHighlight(
            id: highlight.id,
            verseKey: highlight.verseKey.toFfi(),
            wordFrom: nil,
            wordTo: nil,
            colorHex: highlight.colorHex,
            createdAtMs: highlight.updatedAtMs,
            updatedAtMs: highlight.updatedAtMs
        )
        try? engine.upsertHighlight(highlight: ffi, pageNumber: nil)
    }

    public func highlights(forSurah surah: UInt16) -> [BayaanCoreModels.VerseHighlight] {
        guard let rows = try? engine.highlightsForSurah(surah: surah) else { return [] }
        // `VerseHighlight` has the stored colour; only the annotated rows have the anchor and rewayah.
        let annotated = Dictionary(
            ((try? engine.annotatedHighlightsForSurah(surah: surah)) ?? []).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return rows.map { hl in
            BayaanCoreModels.VerseHighlight(
                id: hl.id,
                verseKey: hl.verseKey.toCoreModel(),
                colorHex: hl.colorHex,
                updatedAtMs: hl.updatedAtMs,
                anchor: annotated[hl.id]?.verseKey,
                rewayahId: annotated[hl.id]?.rewayahId.toCoreModel() ?? .hafs
            )
        }
    }

    @discardableResult
    public func deleteHighlight(id: String) throws -> Bool {
        try mapError { try engine.deleteHighlight(id: id) }
    }

    @discardableResult
    public func deleteHighlightsForVerse(verseKey: BayaanCoreModels.VerseKey) throws -> UInt32 {
        try mapError { try engine.deleteHighlightsForVerse(verseKey: verseKey.toFfi()) }
    }

    public func getAppSettings() throws -> BayaanCoreModels.AppSettingsSnapshotModel {
        try mapError { try appSettingsModel(engine.getAppSettings()) }
    }

    @discardableResult
    public func setAllahNameHighlightEnabled(_ enabled: Bool) throws -> BayaanCoreModels.AppSettingsSnapshotModel {
        try mapError { try appSettingsModel(engine.setAllahNameHighlightEnabled(enabled: enabled)) }
    }

    @discardableResult
    public func updateAppSettings(_ patch: BayaanCoreModels.AppSettingsPatchModel) throws -> BayaanCoreModels.AppSettingsSnapshotModel {
        try mapError {
            let switchesHighlightOff = patch.setAllahNameHighlight && patch.allahNameHighlightColor?.toFfi() == nil
            if switchesHighlightOff, let color = try engine.getAppSettings().allahNameHighlightColor {
                try engine.setPreference(
                    key: Self.keptAllahHighlightKey,
                    value: color.toCoreModel().rawValue,
                    updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
                )
            }
            return try appSettingsModel(engine.updateAppSettings(patch: patch.toFfi()))
        }
    }

    public func analyticsSetConsent(_ enabled: Bool) throws {
        try mapError { try engine.analyticsSetConsent(enabled: enabled) }
    }

    /// Rust's settings hold one nullable highlight colour, so switching the highlight off would lose the
    /// reader's choice. It is kept here, where the RN upgrade also imports it (as a JSON string).
    private static let keptAllahHighlightKey = "mushaf.allahNameHighlightColor"

    private func appSettingsModel(
        _ settings: BayaanFFI.FfiAppSettingsSnapshot
    ) -> BayaanCoreModels.AppSettingsSnapshotModel {
        var chosen = settings.allahNameHighlightColor?.toCoreModel()
        if chosen == nil, let kept = try? engine.getPreference(key: Self.keptAllahHighlightKey) {
            chosen = BayaanCoreModels.AllahHighlightStyle(rawValue: kept.trimmingCharacters(in: ["\""]))
        }
        return settings.toCoreModel(chosenAllahHighlight: chosen ?? .gold)
    }

    public func defaultReadingAidsForLanguage(
        _ language: BayaanCoreModels.LanguageCode
    ) -> BayaanCoreModels.ReadingAidsSettingsModel {
        engine.defaultReadingAidsForLanguage(language: language.toFfi()).toCoreModel()
    }

    public func getReadingAidsForLanguage(
        _ language: BayaanCoreModels.LanguageCode
    ) throws -> BayaanCoreModels.ReadingAidsSettingsModel {
        try mapError { try engine.getReadingAidsForLanguage(language: language.toFfi()).toCoreModel() }
    }

    @discardableResult
    public func updateReadingAidsForLanguage(
        _ language: BayaanCoreModels.LanguageCode,
        patch: BayaanCoreModels.ReadingAidsPatchModel
    ) throws -> BayaanCoreModels.ReadingAidsSettingsModel {
        try mapError {
            try engine.updateReadingAidsForLanguage(
                language: language.toFfi(),
                patch: patch.toFfi()
            ).toCoreModel()
        }
    }

    public func getMushafSessionState() throws -> BayaanCoreModels.MushafSessionStateModel? {
        try mapError { try engine.getMushafSessionState()?.toCoreModel() }
    }

    public func saveMushafSessionState(_ state: BayaanCoreModels.MushafSessionStateModel) throws {
        try mapError { try engine.saveMushafSessionState(state: state.toFfi()) }
    }

    public func getPreference(key: String) throws -> String? {
        try mapError { try engine.getPreference(key: key) }
    }

    public func setPreference(key: String, value: String, updatedAtMs: Int64) throws {
        try mapError { try engine.setPreference(key: key, value: value, updatedAtMs: updatedAtMs) }
    }

    @discardableResult
    public func deletePreference(key: String) throws -> Bool {
        try mapError { try engine.deletePreference(key: key) }
    }

    public func whatsNewShouldShow(currentVersion: String) throws -> Bool {
        try mapError { try engine.whatsNewShouldShow(currentVersion: currentVersion) }
    }

    public func whatsNewMarkSeen(version: String) throws {
        try mapError { try engine.whatsNewMarkSeen(version: version) }
    }

    public func listPlaylists() throws -> [BayaanCoreModels.UserPlaylistRecord] {
        try mapError { try engine.listPlaylists().map { $0.toCoreModel() } }
    }

    public func createPlaylist(_ playlist: BayaanCoreModels.UserPlaylistRecord) throws {
        try mapError { try engine.createPlaylist(playlist: playlist.toFfi()) }
    }

    @discardableResult
    public func updatePlaylist(id: String, name: String, description: String?, color: String, updatedAtMs: Int64) throws -> Bool {
        try mapError {
            try engine.updatePlaylist(playlistId: id, name: name, description: description, color: color, updatedAtMs: updatedAtMs)
        }
    }

    @discardableResult
    public func deletePlaylist(id: String) throws -> Bool {
        try mapError { try engine.deletePlaylist(playlistId: id) }
    }

    public func listPlaylistTracks(playlistId: String) throws -> [BayaanCoreModels.PlaylistTrackRecord] {
        try mapError { try engine.listPlaylistTracks(playlistId: playlistId).map { $0.toCoreModel() } }
    }

    public func addPlaylistTrack(_ track: BayaanCoreModels.PlaylistTrackRecord) throws {
        try mapError { try engine.addPlaylistTrack(track: track.toFfi()) }
    }

    @discardableResult
    public func removePlaylistItem(itemId: String) throws -> Bool {
        try mapError { try engine.removePlaylistItem(itemId: itemId) }
    }

    public func reorderPlaylistItems(playlistId: String, orderedItemIds: [String], updatedAtMs: Int64) throws {
        try mapError {
            try engine.reorderPlaylistItems(playlistId: playlistId, orderedItemIds: orderedItemIds, updatedAtMs: updatedAtMs)
        }
    }

    public func listFavoriteReciters() throws -> [BayaanCoreModels.FavoriteReciterRecord] {
        try mapError { try engine.listFavoriteReciters().map { $0.toCoreModel() } }
    }

    @discardableResult
    public func toggleFavoriteReciter(reciterId: String, rewayatId: String?, nowMs: Int64) throws -> Bool {
        try mapError { try engine.toggleFavoriteReciter(reciterId: reciterId, rewayatId: rewayatId, nowMs: nowMs) }
    }

    public func listFavoriteSurahs() throws -> [BayaanCoreModels.FavoriteSurahRecord] {
        try mapError { try engine.listFavoriteSurahs().map { $0.toCoreModel() } }
    }

    @discardableResult
    public func toggleFavoriteSurah(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Int64
    ) throws -> Bool {
        try mapError {
            try engine.toggleFavoriteSurah(
                surahNumber: surahNumber,
                reciterId: reciterId,
                rewayatId: rewayatId,
                userRecitationId: userRecitationId,
                nowMs: nowMs
            )
        }
    }

    public func listListeningHistory(limit: UInt32) throws -> [BayaanCoreModels.ListeningHistoryRecord] {
        try mapError { try engine.listListeningHistory(limit: limit).map { $0.toCoreModel() } }
    }

    public func recordListeningHistory(_ entry: BayaanCoreModels.ListeningHistoryRecord, incrementPlays: Bool) throws {
        try mapError { try engine.recordListeningHistory(entry: entry.toFfi(), incrementPlays: incrementPlays) }
    }

    @discardableResult
    public func clearListeningHistory() throws -> UInt32 {
        try mapError { try engine.clearListeningHistory() }
    }

    public func listUserUploads() throws -> [BayaanCoreModels.UserUploadRecord] {
        try mapError { try engine.listUserUploads().map { $0.toCoreModel() } }
    }

    public func upsertUserUpload(_ upload: BayaanCoreModels.UserUploadRecord) throws {
        try mapError { try engine.upsertUserUpload(upload: upload.toFfi()) }
    }

    @discardableResult
    public func deleteUserUpload(id: String) throws -> Bool {
        try mapError { try engine.deleteUserUpload(id: id) }
    }

    public func searchHistoryList(scope: String) throws -> [String] {
        try mapError { try engine.searchHistoryList(scope: scope) }
    }

    @discardableResult
    public func searchHistoryPush(scope: String, query: String) throws -> [String] {
        try mapError { try engine.searchHistoryPush(scope: scope, query: query) }
    }

    public func searchHistoryClear(scope: String) throws {
        try mapError { try engine.searchHistoryClear(scope: scope) }
    }

    public func setVerseHighlightColor(
        id: String,
        verseKey: BayaanCoreModels.VerseKey,
        color: BayaanFFI.FfiHighlightColor,
        pageNumber: UInt16? = nil,
        nowMs: Int64
    ) throws -> BayaanCoreModels.VerseHighlight {
        try mapError {
            let hl = try engine.setVerseHighlightColor(
                id: id,
                verseKey: verseKey.toFfi(),
                color: color,
                pageNumber: pageNumber,
                nowMs: nowMs
            )
            return BayaanCoreModels.VerseHighlight(
                id: hl.id,
                verseKey: hl.verseKey.toCoreModel(),
                colorHex: hl.colorHex,
                updatedAtMs: hl.updatedAtMs
            )
        }
    }
}
