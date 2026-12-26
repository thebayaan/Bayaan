import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func addFlatBookmark(_ bookmark: FlatBookmarkModel) throws -> Bool { true }

    public func removeFlatBookmark(anchor: String) throws -> Bool { false }

    public func isFlatBookmarked(anchor: String) throws -> Bool { false }

    public func listFlatBookmarks() throws -> [FlatBookmarkModel] { [] }

    public func describeSavedVerse(rewayah: RewayahId, verseKeys: [String]) throws -> SavedVerseDescription {
        SavedVerseDescription(unitKeys: [], label: "", text: "")
    }

    public func flatBookmarksForSurah(_ surah: UInt16) throws -> [FlatBookmarkModel] { [] }

    public func upsertAnnotatedHighlight(_ highlight: AnnotatedHighlightModel) throws -> AnnotatedHighlightModel { highlight }

    public func removeHighlightByAnchor(_ anchor: String) throws -> Bool { false }

    public func listAnnotatedHighlights() throws -> [AnnotatedHighlightModel] { [] }

    public func annotatedHighlightsForSurah(_ surah: UInt16) throws -> [AnnotatedHighlightModel] { [] }

    public func applyAnnotationChanges(_ changes: AnnotationBatchChangesModel, nowMs: Int64) throws {}

    public func addMultiVerseNote(_ note: MultiVerseNoteModel) throws {}

    public func updateNoteContent(id: String, content: String, updatedAtMs: Int64) throws -> Bool { false }

    public func deleteNote(id: String) throws -> Bool { false }

    public func getMultiVerseNote(id: String) throws -> MultiVerseNoteModel? { nil }

    public func listMultiVerseNotes() throws -> [MultiVerseNoteModel] { [] }

    public func multiVerseNotesForVerse(anchor: String) throws -> [MultiVerseNoteModel] { [] }

    public func multiVerseNotesCountForVerse(anchor: String) throws -> UInt32 { 0 }

    public func multiVerseNotesForSurah(_ surah: UInt16) throws -> [MultiVerseNoteModel] { [] }

    public func annotationsForSurah(_ surah: UInt16) throws -> SurahAnnotationsBundleModel { SurahAnnotationsBundleModel() }

    public func unitAnnotationsForSurah(
        rewayah: RewayahId,
        surah: UInt16
    ) throws -> [UnitAnnotationMarksModel] { [] }

    public func collectionCounts() throws -> CollectionCountsModel { CollectionCountsModel() }

    public func setFavoriteRecitersBatch(reciterIds: [String], nowMs: Int64) throws {}

    public func remapReciterId(oldId: String, newId: String) throws -> ReciterRemapReportModel { ReciterRemapReportModel() }

    public func isLovedRecitation(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?
    ) throws -> Bool { false }

    public func toggleLovedRecitation(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Int64
    ) throws -> Bool {
        try toggleFavoriteSurah(
            surahNumber: surahNumber,
            reciterId: reciterId,
            rewayatId: rewayatId,
            userRecitationId: userRecitationId,
            nowMs: nowMs
        )
    }

    public func clearFavoriteSurahs() throws -> UInt32 { 0 }

    public func pickNextPlaylistColor(existingColors: [String]) -> String {
        let canonical = [
            "#6366F1", "#8B5CF6", "#EC4899", "#EF4444", "#F97316", "#EAB308",
            "#22C55E", "#06B6D4", "#3B82F6", "#84CC16", "#F59E0B", "#10B981",
        ]
        let used = Set(existingColors.map { $0.uppercased() })
        return canonical.first(where: { !used.contains($0) }) ?? canonical[0]
    }

    public func validatePlaylistName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 50 else {
            throw BayaanError.invalidArgument(message: "Playlist name must be 1..50 characters")
        }
        return trimmed
    }

    public func addPlaylistTrackDedup(_ track: PlaylistTrackRecord, nowMs: Int64) throws -> Bool {
        try addPlaylistTrack(track)
        return true
    }
}
#endif
