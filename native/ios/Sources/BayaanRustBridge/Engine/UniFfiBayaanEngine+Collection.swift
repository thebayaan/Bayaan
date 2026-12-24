import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    @discardableResult
    public func addFlatBookmark(_ bookmark: BayaanCoreModels.FlatBookmarkModel) throws -> Bool {
        try mapError {
            try rawEngine.addFlatBookmark(bookmark: bookmark.toFfi())
        }
    }

    @discardableResult
    public func removeFlatBookmark(anchor: String) throws -> Bool {
        try mapError {
            try rawEngine.removeFlatBookmark(anchor: anchor)
        }
    }

    public func isFlatBookmarked(anchor: String) throws -> Bool {
        try mapError {
            try rawEngine.isFlatBookmarked(anchor: anchor)
        }
    }

    public func listFlatBookmarks() throws -> [BayaanCoreModels.FlatBookmarkModel] {
        try mapError {
            try rawEngine.listFlatBookmarks().map { $0.toCoreModel() }
        }
    }

    public func describeSavedVerse(
        rewayah: BayaanCoreModels.RewayahId,
        verseKeys: [String]
    ) throws -> BayaanCoreModels.SavedVerseDescription {
        try mapError {
            let saved = try rawEngine.describeSavedVerse(rewayah: rewayah.toFfi(), verseKeys: verseKeys)
            return BayaanCoreModels.SavedVerseDescription(
                unitKeys: saved.unitKeys,
                label: saved.label,
                text: saved.text
            )
        }
    }

    public func flatBookmarksForSurah(_ surah: UInt16) throws -> [BayaanCoreModels.FlatBookmarkModel] {
        try mapError {
            try rawEngine.flatBookmarksForSurah(surah: surah).map { $0.toCoreModel() }
        }
    }

    @discardableResult
    public func upsertAnnotatedHighlight(
        _ highlight: BayaanCoreModels.AnnotatedHighlightModel
    ) throws -> BayaanCoreModels.AnnotatedHighlightModel {
        try mapError {
            try rawEngine.upsertAnnotatedHighlight(highlight: highlight.toFfi()).toCoreModel()
        }
    }

    @discardableResult
    public func removeHighlightByAnchor(_ anchor: String) throws -> Bool {
        try mapError {
            try rawEngine.removeHighlightByAnchor(anchor: anchor)
        }
    }

    public func listAnnotatedHighlights() throws -> [BayaanCoreModels.AnnotatedHighlightModel] {
        try mapError {
            try rawEngine.listAnnotatedHighlights().map { $0.toCoreModel() }
        }
    }

    public func annotatedHighlightsForSurah(
        _ surah: UInt16
    ) throws -> [BayaanCoreModels.AnnotatedHighlightModel] {
        try mapError {
            try rawEngine.annotatedHighlightsForSurah(surah: surah).map { $0.toCoreModel() }
        }
    }

    public func applyAnnotationChanges(
        _ changes: BayaanCoreModels.AnnotationBatchChangesModel,
        nowMs: Int64
    ) throws {
        try mapError {
            try rawEngine.applyAnnotationChanges(changes: changes.toFfi(), nowMs: nowMs)
        }
    }

    public func addMultiVerseNote(_ note: BayaanCoreModels.MultiVerseNoteModel) throws {
        try mapError {
            try rawEngine.addMultiVerseNote(note: note.toFfi())
        }
    }

    @discardableResult
    public func updateNoteContent(id: String, content: String, updatedAtMs: Int64) throws -> Bool {
        try mapError {
            try rawEngine.updateNoteContent(id: id, content: content, updatedAtMs: updatedAtMs)
        }
    }

    @discardableResult
    public func deleteNote(id: String) throws -> Bool {
        try mapError {
            try rawEngine.deleteNote(id: id)
        }
    }

    public func getMultiVerseNote(id: String) throws -> BayaanCoreModels.MultiVerseNoteModel? {
        try mapError {
            try rawEngine.getMultiVerseNote(id: id)?.toCoreModel()
        }
    }

    public func listMultiVerseNotes() throws -> [BayaanCoreModels.MultiVerseNoteModel] {
        try mapError {
            try rawEngine.listMultiVerseNotes().map { $0.toCoreModel() }
        }
    }

    public func multiVerseNotesForVerse(anchor: String) throws -> [BayaanCoreModels.MultiVerseNoteModel] {
        try mapError {
            try rawEngine.multiVerseNotesForVerse(anchor: anchor).map { $0.toCoreModel() }
        }
    }

    public func multiVerseNotesCountForVerse(anchor: String) throws -> UInt32 {
        try mapError {
            try rawEngine.multiVerseNotesCountForVerse(anchor: anchor)
        }
    }

    public func multiVerseNotesForSurah(_ surah: UInt16) throws -> [BayaanCoreModels.MultiVerseNoteModel] {
        try mapError {
            try rawEngine.multiVerseNotesForSurah(surah: surah).map { $0.toCoreModel() }
        }
    }

    public func annotationsForSurah(
        _ surah: UInt16
    ) throws -> BayaanCoreModels.SurahAnnotationsBundleModel {
        try mapError {
            let b = try rawEngine.annotationsForSurah(surah: surah)
            return BayaanCoreModels.SurahAnnotationsBundleModel(
                bookmarks: b.bookmarks.map { $0.toCoreModel() },
                notes: b.notes.map { $0.toCoreModel() },
                highlights: b.highlights.map { $0.toCoreModel() }
            )
        }
    }

    public func unitAnnotationsForSurah(
        rewayah: BayaanCoreModels.RewayahId,
        surah: UInt16
    ) throws -> [BayaanCoreModels.UnitAnnotationMarksModel] {
        try mapError {
            try rawEngine.unitAnnotationsForSurah(rewayah: rewayah.toFfi(), surah: surah).map {
                BayaanCoreModels.UnitAnnotationMarksModel(
                    unitKey: $0.unitKey,
                    bookmarkRowKeys: $0.bookmarkRowKeys,
                    highlightRowKeys: $0.highlightRowKeys,
                    highlightColor: $0.highlightColor?.toCoreModel(),
                    noteIds: $0.noteIds
                )
            }
        }
    }

    public func collectionCounts() throws -> BayaanCoreModels.CollectionCountsModel {
        try mapError {
            let c = try rawEngine.collectionCounts()
            return BayaanCoreModels.CollectionCountsModel(
                playlists: c.playlists,
                favoriteReciters: c.favoriteReciters,
                downloads: c.downloads,
                lovedSurahs: c.lovedSurahs,
                bookmarks: c.bookmarks,
                notes: c.notes,
                uploads: c.uploads
            )
        }
    }

    public func setFavoriteRecitersBatch(reciterIds: [String], nowMs: Int64) throws {
        try mapError {
            try rawEngine.setFavoriteRecitersBatch(reciterIds: reciterIds, nowMs: nowMs)
        }
    }

    @discardableResult
    public func remapReciterId(
        oldId: String,
        newId: String
    ) throws -> BayaanCoreModels.ReciterRemapReportModel {
        try mapError {
            let r = try rawEngine.remapReciterId(oldId: oldId, newId: newId)
            return BayaanCoreModels.ReciterRemapReportModel(
                favoriteRecitersUpdated: r.favoriteRecitersUpdated,
                favoriteSurahsUpdated: r.favoriteSurahsUpdated,
                playlistItemsUpdated: r.playlistItemsUpdated,
                userUploadsUpdated: r.userUploadsUpdated,
                downloadedSurahsUpdated: r.downloadedSurahsUpdated
            )
        }
    }

    public func isLovedRecitation(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?
    ) throws -> Bool {
        try mapError {
            try rawEngine.isLovedRecitation(
                surahNumber: surahNumber,
                reciterId: reciterId,
                rewayatId: rewayatId,
                userRecitationId: userRecitationId
            )
        }
    }

    @discardableResult
    public func toggleLovedRecitation(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Int64
    ) throws -> Bool {
        try mapError {
            try rawEngine.toggleLovedRecitation(
                surahNumber: surahNumber,
                reciterId: reciterId,
                rewayatId: rewayatId,
                userRecitationId: userRecitationId,
                nowMs: nowMs
            )
        }
    }

    @discardableResult
    public func clearFavoriteSurahs() throws -> UInt32 {
        try mapError {
            try rawEngine.clearFavoriteSurahs()
        }
    }

    public func pickNextPlaylistColor(existingColors: [String]) -> String {
        rawEngine.pickNextPlaylistColor(existingColors: existingColors)
    }

    public func validatePlaylistName(_ name: String) throws -> String {
        try mapError {
            try rawEngine.validatePlaylistName(name: name)
        }
    }

    @discardableResult
    public func addPlaylistTrackDedup(
        _ track: BayaanCoreModels.PlaylistTrackRecord,
        nowMs: Int64
    ) throws -> Bool {
        try mapError {
            try rawEngine.addPlaylistTrackDedup(track: track.toFfi(), nowMs: nowMs)
        }
    }
}
