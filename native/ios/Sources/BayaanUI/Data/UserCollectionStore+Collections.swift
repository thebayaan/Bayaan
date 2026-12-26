import AVFoundation
import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

extension UserCollectionStore {
    // MARK: - Flat Bookmarks (ZERO Folders per `origin/develop`)

    public func toggleBookmark(
        verseKey: VerseKey,
        pageNumber: UInt16?,
        label: String? = nil,
        rewayahId: RewayahId = .hafs
    ) {
        let anchor = verseKey.keyString
        if isFlatBookmarked(anchor: anchor) {
            removeFlatBookmark(anchor: anchor, fallbackVerseKey: verseKey)
        } else {
            addFlatBookmark(
                anchor: anchor,
                surahNumber: verseKey.surah,
                ayahNumber: verseKey.ayah,
                pageNumber: pageNumber,
                label: label,
                rewayahId: rewayahId
            )
        }
    }

    public func isFlatBookmarked(anchor: String) -> Bool {
        if let res = try? engine.isFlatBookmarked(anchor: anchor), res {
            return true
        }
        return flatBookmarks.contains(where: { $0.verseKey == anchor })
    }

    public func addFlatBookmark(
        anchor: String,
        surahNumber: UInt16,
        ayahNumber: UInt16,
        pageNumber: UInt16? = nil,
        label: String? = nil,
        rewayahId: RewayahId = .hafs
    ) {
        let nowMs = Self.nowMs()
        let model = FlatBookmarkModel(
            id: "bm-\(anchor)",
            verseKey: anchor,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            pageNumber: pageNumber,
            label: label,
            rewayahId: rewayahId,
            createdAtMs: nowMs,
            updatedAtMs: nowMs
        )
        _ = try? engine.addFlatBookmark(model)
        reloadBookmarksFromEngine()
    }

    public func removeFlatBookmark(anchor: String, fallbackVerseKey: VerseKey? = nil) {
        let removed = (try? engine.removeFlatBookmark(anchor: anchor)) ?? false
        if !removed, let vk = fallbackVerseKey ?? Self.parseAnchorVerseKey(anchor) {
            _ = engine.removeBookmark(verseKey: vk)
        }
        reloadBookmarksFromEngine()
    }

    private func reloadBookmarksFromEngine() {
        loadBookmarksFromEngine()
        refreshCollectionCounts()
    }

    // MARK: - 5-Color Highlights (Mushaf Annotations ONLY — Never a Collection Category)

    public func upsertHighlight(
        anchor: String,
        surahNumber: UInt16,
        ayahNumber: UInt16,
        color: HighlightColorKind,
        pageNumber: UInt16? = nil,
        rewayahId: RewayahId = .hafs
    ) {
        let nowMs = Self.nowMs()
        let model = AnnotatedHighlightModel(
            id: "hl-\(anchor)",
            verseKey: anchor,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            color: color,
            pageNumber: pageNumber,
            rewayahId: rewayahId,
            createdAtMs: nowMs,
            updatedAtMs: nowMs
        )
        _ = try? engine.upsertAnnotatedHighlight(model)
        highlights = (try? engine.listAnnotatedHighlights()) ?? []
    }

    public func removeHighlight(anchor: String) {
        _ = try? engine.removeHighlightByAnchor(anchor)
        highlights = (try? engine.listAnnotatedHighlights()) ?? []
    }

    public func applyAnnotationChanges(_ changes: AnnotationBatchChangesModel) {
        try? engine.applyAnnotationChanges(changes, nowMs: Self.nowMs())
        reloadBookmarksFromEngine()
        highlights = (try? engine.listAnnotatedHighlights()) ?? []
    }

    // MARK: - Multi-Verse Notes

    public func addMultiVerseNote(
        anchor: String,
        surahNumber: UInt16,
        ayahNumber: UInt16,
        content: String,
        verseKeys: [String] = [],
        tags: [String] = [],
        rewayahId: RewayahId = .hafs
    ) {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let nowMs = Self.nowMs()
        let note = MultiVerseNoteModel(
            id: "note-\(nowMs)-\(UUID().uuidString.prefix(8))",
            verseKey: anchor,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            content: trimmed,
            verseKeys: verseKeys.isEmpty ? [anchor] : verseKeys,
            tags: tags,
            rewayahId: rewayahId,
            createdAtMs: nowMs,
            updatedAtMs: nowMs
        )
        try? engine.addMultiVerseNote(note)
        reloadNotesFromEngine()
    }

    public func updateNoteContent(id: String, content: String) {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        _ = try? engine.updateNoteContent(id: id, content: trimmed, updatedAtMs: Self.nowMs())
        reloadNotesFromEngine()
    }

    public func deleteNote(id: String) {
        // Real SQLite DELETE via Rust `BayaanEngine::delete_note` (zero zombie empty rows!).
        _ = try? engine.deleteNote(id: id)
        reloadNotesFromEngine()
    }

    public func reloadNotesFromEngine() {
        loadNotesFromEngine()
        refreshCollectionCounts()
    }

    // MARK: - Playlists CRUD, Color Auto-Pick, Validation & Reorder

    public func nextPlaylistColorHex() -> String {
        let existing = playlists.map(\.colorHexString)
        return engine.pickNextPlaylistColor(existingColors: existing)
    }

    /// Cuts a name to the Unicode scalar limit of the database, dropping whole characters so a letter keeps its
    /// vowel marks. `previous` is the name before the edit: it stays when the cut would take letters the user
    /// already had, as with a vowel mark typed at the limit.
    public static func clampPlaylistName(_ name: String, after previous: String = "") -> String {
        var clamped = ""
        var count = 0
        for character in name {
            count += character.unicodeScalars.count
            if count > maxPlaylistNameLength { break }
            clamped.append(character)
        }
        let losesText = clamped.unicodeScalars.count < previous.unicodeScalars.count
        return losesText && name.unicodeScalars.starts(with: previous.unicodeScalars) ? previous : clamped
    }

    /// Validates and normalizes a playlist name against Rust's 1...50 Unicode scalar contract:
    /// trims whitespace, rejects empty names, and clamps names exceeding 50 scalars instead of
    /// bypassing validation with an unchecked `try?` fallback.
    private func sanitizePlaylistName(_ name: String) -> String? {
        if let valid = try? engine.validatePlaylistName(name) {
            return valid
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let clamped = String(trimmed.unicodeScalars.prefix(Self.maxPlaylistNameLength))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clamped.isEmpty else { return nil }
        return try? engine.validatePlaylistName(clamped)
    }

    /// Strict throwing playlist creation enforcing Rust `validatePlaylistName` (1...50 chars).
    @discardableResult
    public func createPlaylistValidated(name: String, colorHex: String? = nil) throws -> UserPlaylist {
        let validated = try engine.validatePlaylistName(name)
        let nowMs = Self.nowMs()
        let resolvedColor = colorHex ?? nextPlaylistColorHex()
        let id = "playlist_\(nowMs)_\(UUID().uuidString.prefix(8).lowercased())"
        let record = UserPlaylistRecord(
            id: id,
            name: validated,
            description: nil,
            color: resolvedColor,
            createdAtMs: nowMs,
            updatedAtMs: nowMs,
            itemCount: 0
        )
        try engine.createPlaylist(record)
        BayaanAnalytics.track(.playlistModified(.create, trackCount: 0))
        loadPlaylistsFromEngine()
        refreshCollectionCounts()
        return playlists.first(where: { $0.id == id })
            ?? UserPlaylist(
                id: id,
                name: validated,
                accentHex: Self.parseHex(resolvedColor) ?? 0x6366F1,
                items: [],
                updatedAtMs: nowMs
            )
    }

    @discardableResult
    public func createPlaylist(name: String, accentHex: UInt32 = 0x6366F1) -> UserPlaylist {
        createPlaylist(name: name, colorHex: Self.hexString(accentHex))
    }

    @discardableResult
    public func createPlaylist(name: String, colorHex: String? = nil) -> UserPlaylist {
        let nowMs = Self.nowMs()
        let resolvedColor = colorHex ?? nextPlaylistColorHex()
        guard let validated = sanitizePlaylistName(name) else {
            return UserPlaylist(
                id: "",
                name: "",
                accentHex: Self.parseHex(resolvedColor) ?? 0x6366F1,
                items: [],
                updatedAtMs: nowMs
            )
        }
        let id = "playlist_\(nowMs)_\(UUID().uuidString.prefix(8).lowercased())"
        let record = UserPlaylistRecord(
            id: id,
            name: validated,
            description: nil,
            color: resolvedColor,
            createdAtMs: nowMs,
            updatedAtMs: nowMs,
            itemCount: 0
        )
        if (try? engine.createPlaylist(record)) != nil {
            BayaanAnalytics.track(.playlistModified(.create, trackCount: 0))
        }
        loadPlaylistsFromEngine()
        refreshCollectionCounts()
        return playlists.first(where: { $0.id == id })
            ?? UserPlaylist(
                id: id,
                name: validated,
                accentHex: Self.parseHex(resolvedColor) ?? 0x6366F1,
                items: [],
                updatedAtMs: nowMs
            )
    }

    public func renamePlaylist(id: String, name: String) {
        guard let existing = playlists.first(where: { $0.id == id }) else { return }
        updatePlaylist(id: id, name: name, colorHex: existing.colorHexString)
    }

    /// Strict throwing playlist update enforcing Rust `validatePlaylistName` (1...50 chars).
    public func updatePlaylistValidated(id: String, name: String, colorHex: String) throws {
        let validated = try engine.validatePlaylistName(name)
        _ = try engine.updatePlaylist(
            id: id,
            name: validated,
            description: nil,
            color: colorHex,
            updatedAtMs: Self.nowMs()
        )
        loadPlaylistsFromEngine()
    }

    public func updatePlaylist(id: String, name: String, colorHex: String) {
        guard let validated = sanitizePlaylistName(name) else { return }
        _ = try? engine.updatePlaylist(
            id: id,
            name: validated,
            description: nil,
            color: colorHex,
            updatedAtMs: Self.nowMs()
        )
        loadPlaylistsFromEngine()
    }

    public func deletePlaylist(id: String) {
        _ = try? engine.deletePlaylist(id: id)
        loadPlaylistsFromEngine()
        refreshCollectionCounts()
    }

    /// Creates a playlist holding `item`. Throws when either the playlist or the track cannot be saved.
    @discardableResult
    public func createPlaylist(
        name: String,
        colorHex: String,
        adding item: PlaylistTrackItem
    ) throws -> UserPlaylist {
        let created = try createPlaylistValidated(name: sanitizePlaylistName(name) ?? name, colorHex: colorHex)
        try addTrackValidated(item, toPlaylist: created.id)
        return playlists.first(where: { $0.id == created.id }) ?? created
    }

    @discardableResult
    public func addTrack(_ item: PlaylistTrackItem, toPlaylist playlistId: String) -> Bool {
        (try? addTrackValidated(item, toPlaylist: playlistId)) ?? false
    }

    /// Returns `false` when the playlist already holds the same track, and throws when it cannot be saved.
    @discardableResult
    public func addTrackValidated(_ item: PlaylistTrackItem, toPlaylist playlistId: String) throws -> Bool {
        let existingCount = (try? engine.listPlaylistTracks(playlistId: playlistId).count) ?? 0
        let nowMs = Self.nowMs()
        let track = PlaylistTrackRecord(
            // `item` can be a row of another playlist, whose id is already a primary key.
            id: "item_\(nowMs)_\(UUID().uuidString.lowercased())",
            playlistId: playlistId,
            surahNumber: item.surahId,
            reciterId: item.reciterId,
            rewayatId: item.rewayahId.isEmpty ? nil : item.rewayahId,
            userRecitationId: item.userRecitationId,
            orderIndex: UInt32(existingCount),
            addedAtMs: nowMs
        )
        let inserted = try engine.addPlaylistTrackDedup(track, nowMs: nowMs)
        if inserted {
            BayaanAnalytics.track(.playlistModified(.addTrack, trackCount: existingCount + 1))
        }
        loadPlaylistsFromEngine()
        return inserted
    }

    public func removeTrack(itemId: String, fromPlaylist playlistId: String) {
        if (try? engine.removePlaylistItem(itemId: itemId)) == true {
            BayaanAnalytics.track(.playlistModified(.removeTrack, trackCount: 0))
        }
        loadPlaylistsFromEngine()
    }

    public func movePlaylistItems(playlistId: String, from source: IndexSet, to destination: Int) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        var reordered = playlists[idx].items
        reordered.move(fromOffsets: source, toOffset: destination)
        try? engine.reorderPlaylistItems(
            playlistId: playlistId,
            orderedItemIds: reordered.map(\.id),
            updatedAtMs: Self.nowMs()
        )
        loadPlaylistsFromEngine()
    }

    // MARK: - Favorite Reciters & Upload-Isolated Loved Surahs

    public func toggleFavoriteReciter(_ reciterId: String, rewayatId: String? = nil) {
        _ = try? engine.toggleFavoriteReciter(reciterId: reciterId, rewayatId: rewayatId, nowMs: Self.nowMs())
        loadFavoriteRecitersFromEngine()
        refreshCollectionCounts()
    }

    public func setFavoriteRecitersBatch(_ reciterIds: [String]) {
        try? engine.setFavoriteRecitersBatch(reciterIds: reciterIds, nowMs: Self.nowMs())
        loadFavoriteRecitersFromEngine()
        refreshCollectionCounts()
    }

    public func isLovedRecitation(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String? = nil
    ) -> Bool {
        // The engine answers, but only reading the list redraws the caller's view after a change.
        _ = lovedTracks
        if let matched = try? engine.isLovedRecitation(
            surahNumber: surahNumber,
            reciterId: reciterId,
            rewayatId: rewayatId,
            userRecitationId: userRecitationId
        ) {
            return matched
        }
        return lovedTracks.contains { track in
            if let uid = userRecitationId, !uid.isEmpty {
                return track.userRecitationId == uid
            }
            return track.userRecitationId == nil
                && track.surahId == surahNumber
                && track.reciterId == (reciterId ?? "")
                && (rewayatId == nil || rewayatId == "" || track.rewayahId == rewayatId)
        }
    }

    @discardableResult
    public func toggleLovedRecitation(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String? = nil
    ) -> Bool {
        let toggled = try? engine.toggleLovedRecitation(
            surahNumber: surahNumber,
            reciterId: reciterId,
            rewayatId: rewayatId,
            userRecitationId: userRecitationId,
            nowMs: Self.nowMs()
        )
        if let toggled {
            BayaanAnalytics.track(.favoriteToggled(surahId: Int(surahNumber), reciterId: reciterId, added: toggled))
        }
        loadLovedTracksFromEngine()
        refreshCollectionCounts()
        return toggled ?? false
    }

    public func toggleLovedTrack(_ track: LovedTrack) {
        _ = toggleLovedRecitation(
            surahNumber: track.surahId,
            reciterId: track.reciterId.isEmpty ? nil : track.reciterId,
            rewayatId: track.rewayahId.isEmpty ? nil : track.rewayahId,
            userRecitationId: track.userRecitationId
        )
    }

    public func clearAllLovedSurahs() {
        _ = try? engine.clearFavoriteSurahs()
        loadLovedTracksFromEngine()
        refreshCollectionCounts()
    }

    // MARK: - Listening History, Search History, Saved Adhkar

    public func recordListening(_ entry: ListeningHistoryEntry) {
        let record = ListeningHistoryRecord(
            id: entry.id,
            reciterId: entry.reciterId,
            rewayatId: entry.rewayahId,
            surahNumber: entry.surahId,
            positionMs: 0,
            durationMs: 0,
            isUserUpload: false,
            userRecitationId: nil,
            titleOverride: entry.title,
            artistOverride: entry.subtitle,
            playCount: 1,
            updatedAtMs: entry.timestampMs
        )
        try? engine.recordListeningHistory(record, incrementPlays: true)
        loadListeningHistoryFromEngine()
    }

    public func clearListeningHistory() {
        _ = try? engine.clearListeningHistory()
        listeningHistory = []
    }

    public func addRecentSearch(_ query: String) {
        if let updated = try? engine.searchHistoryPush(scope: searchScope, query: query) {
            recentSearches = updated
        }
    }

    public func clearRecentSearches() {
        try? engine.searchHistoryClear(scope: searchScope)
        recentSearches = []
    }

    public func toggleSavedDhikr(_ id: String) {
        _ = try? engine.toggleFavoriteDhikr(dhikrId: id, nowMs: Self.nowMs())
        savedAdhkarIds = Set((try? engine.listFavoriteAdhkarIds()) ?? [])
    }

    // MARK: - Adhkar Daily Progress & Streaks in Rust `UserDb`

    public func loadAdhkarDailySummary(at time: LocalTimeContext = .now()) {
        adhkarDailySummary = try? engine.getAdhkarDailySummary(time: time)
    }

    @discardableResult
    public func incrementAdhkarProgress(
        dhikrKey: String,
        targetCount: UInt32,
        wrapAtTarget: Bool = false,
        at time: LocalTimeContext = .now()
    ) -> AdhkarDailyEntryModel? {
        let entry = try? engine.incrementAdhkarProgress(
            dhikrKey: dhikrKey,
            time: time,
            targetCount: targetCount,
            wrapAtTarget: wrapAtTarget
        )
        adhkarDailySummary = try? engine.getAdhkarDailySummary(time: time)
        return entry
    }

    public func completedCount(for dhikrKey: String) -> UInt32 {
        adhkarDailySummary?.entries.first(where: { $0.dhikrKey == dhikrKey })?.count ?? 0
    }

    public func resetAdhkarProgress(for dateYmd: String, at time: LocalTimeContext = .now()) {
        _ = try? engine.resetAllAdhkarForDate(dateYmd)
        adhkarDailySummary = try? engine.getAdhkarDailySummary(time: time)
    }

    private static func parseAnchorVerseKey(_ anchor: String) -> VerseKey? {
        let parts = anchor.split(separator: ":")
        guard parts.count >= 2,
              let s = UInt16(parts[0]),
              let a = UInt16(parts[1])
        else { return nil }
        return VerseKey(surah: s, ayah: a)
    }

    private static func hexString(_ rgb: UInt32) -> String {
        String(format: "#%06X", rgb & 0x00FF_FFFF)
    }
}
