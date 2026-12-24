import Foundation

/// Bookmarks, highlights, notes and loved recitations.
public protocol BayaanCollectionBridge: AnyObject, Sendable {
    @discardableResult
    func addFlatBookmark(_ bookmark: FlatBookmarkModel) throws -> Bool

    @discardableResult
    func removeFlatBookmark(anchor: String) throws -> Bool

    func isFlatBookmarked(anchor: String) throws -> Bool

    func listFlatBookmarks() throws -> [FlatBookmarkModel]

    /// `verseKeys` are the row's storage anchors (`"S:A"` or `"S:A:W"`, Hafs numbering).
    func describeSavedVerse(
        rewayah: RewayahId,
        verseKeys: [String]
    ) throws -> SavedVerseDescription

    func flatBookmarksForSurah(_ surah: UInt16) throws -> [FlatBookmarkModel]

    @discardableResult
    func upsertAnnotatedHighlight(_ highlight: AnnotatedHighlightModel) throws -> AnnotatedHighlightModel

    @discardableResult
    func removeHighlightByAnchor(_ anchor: String) throws -> Bool

    func listAnnotatedHighlights() throws -> [AnnotatedHighlightModel]

    func annotatedHighlightsForSurah(_ surah: UInt16) throws -> [AnnotatedHighlightModel]

    func applyAnnotationChanges(_ changes: AnnotationBatchChangesModel, nowMs: Int64) throws

    func addMultiVerseNote(_ note: MultiVerseNoteModel) throws

    @discardableResult
    func updateNoteContent(id: String, content: String, updatedAtMs: Int64) throws -> Bool

    @discardableResult
    func deleteNote(id: String) throws -> Bool

    func getMultiVerseNote(id: String) throws -> MultiVerseNoteModel?

    func listMultiVerseNotes() throws -> [MultiVerseNoteModel]

    func multiVerseNotesForVerse(anchor: String) throws -> [MultiVerseNoteModel]

    func multiVerseNotesCountForVerse(anchor: String) throws -> UInt32

    func multiVerseNotesForSurah(_ surah: UInt16) throws -> [MultiVerseNoteModel]

    func annotationsForSurah(_ surah: UInt16) throws -> SurahAnnotationsBundleModel

    /// Marks of the marked verses of `surah`, in `rewayah`'s own numbering and in reading order.
    func unitAnnotationsForSurah(
        rewayah: RewayahId,
        surah: UInt16
    ) throws -> [UnitAnnotationMarksModel]

    func collectionCounts() throws -> CollectionCountsModel

    func setFavoriteRecitersBatch(reciterIds: [String], nowMs: Int64) throws

    @discardableResult
    func remapReciterId(oldId: String, newId: String) throws -> ReciterRemapReportModel

    func isLovedRecitation(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?
    ) throws -> Bool

    @discardableResult
    func toggleLovedRecitation(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Int64
    ) throws -> Bool

    @discardableResult
    func clearFavoriteSurahs() throws -> UInt32

    func pickNextPlaylistColor(existingColors: [String]) -> String

    func validatePlaylistName(_ name: String) throws -> String

    @discardableResult
    func addPlaylistTrackDedup(_ track: PlaylistTrackRecord, nowMs: Int64) throws -> Bool
}
