import AVFoundation
import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

public struct PlaylistTrackItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let surahId: UInt16
    public let surahName: String
    public let reciterId: String
    public let reciterName: String
    public let rewayahId: String
    public let audioUrl: String
    public let userRecitationId: String?

    public init(
        id: String = UUID().uuidString,
        surahId: UInt16,
        surahName: String,
        reciterId: String,
        reciterName: String,
        rewayahId: String,
        audioUrl: String,
        userRecitationId: String? = nil
    ) {
        self.id = id
        self.surahId = surahId
        self.surahName = surahName
        self.reciterId = reciterId
        self.reciterName = reciterName
        self.rewayahId = rewayahId
        self.audioUrl = audioUrl
        self.userRecitationId = userRecitationId
    }
}

public struct UserPlaylist: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public var name: String
    public var accentHex: UInt32
    public var items: [PlaylistTrackItem]
    public var updatedAtMs: Int64

    public var colorHexString: String {
        String(format: "#%06X", accentHex & 0x00FF_FFFF)
    }

    public init(
        id: String = UUID().uuidString,
        name: String,
        accentHex: UInt32 = 0x6366F1,
        items: [PlaylistTrackItem] = [],
        updatedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id
        self.name = name
        self.accentHex = accentHex
        self.items = items
        self.updatedAtMs = updatedAtMs
    }
}

public struct LovedTrack: Codable, Hashable, Sendable, Identifiable {
    public var id: String {
        if let userRecitationId, !userRecitationId.isEmpty {
            return "upload-\(userRecitationId)"
        }
        return "\(reciterId)-\(surahId)-\(rewayahId)"
    }

    public let surahId: UInt16
    public let surahName: String
    public let reciterId: String
    public let reciterName: String
    public let rewayahId: String
    public let audioUrl: String
    public let lovedAtMs: Int64
    public let userRecitationId: String?

    public init(
        surahId: UInt16,
        surahName: String,
        reciterId: String,
        reciterName: String,
        rewayahId: String,
        audioUrl: String,
        lovedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        userRecitationId: String? = nil
    ) {
        self.surahId = surahId
        self.surahName = surahName
        self.reciterId = reciterId
        self.reciterName = reciterName
        self.rewayahId = rewayahId
        self.audioUrl = audioUrl
        self.lovedAtMs = lovedAtMs
        self.userRecitationId = userRecitationId
    }
}

public struct ListeningHistoryEntry: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let reciterId: String
    public let surahId: UInt16?
    public let rewayahId: String?
    public let audioUrl: String
    public let timestampMs: Int64

    public init(
        id: String,
        title: String,
        subtitle: String,
        reciterId: String,
        surahId: UInt16?,
        rewayahId: String?,
        audioUrl: String,
        timestampMs: Int64
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.reciterId = reciterId
        self.surahId = surahId
        self.rewayahId = rewayahId
        self.audioUrl = audioUrl
        self.timestampMs = timestampMs
    }
}

public struct UserAudioUpload: Codable, Hashable, Sendable, Identifiable {
    /// Legacy English sentinel value that must be resolved via localized i18n at display time.
    public static let personalRecordingSentinel = "Personal Recording"

    /// Resolves the localized label for an uploaded/personal recording without an assigned reciter.
    /// Checks verified i18n key `sheets:uploads.uploadedAudio` first, with verified AR/EN fallbacks.
    public static func localizedPersonalRecordingLabel(
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let key = "sheets:uploads.uploadedAudio"
            let translated = engine.translateLocalized(key, localizeDigits: true)
            if !translated.isEmpty && translated != key && !translated.hasPrefix("sheets:") {
                return translated
            }
        }
        return language == .ar ? "تسجيل شخصي" : "Personal Recording"
    }

    public let id: String
    public var title: String
    public var originalFilename: String
    public var reciterName: String
    public var reciterId: String?
    public var customReciterId: String?
    public var surahId: UInt16?
    public var startAyah: UInt16?
    public var endAyah: UInt16?
    public var rewayahId: String
    public var style: String?
    public var uploadType: UserUploadTypeKind?
    public var category: UserUploadCategoryKind?
    public var recordingType: UploadRecordingTypeKind?
    public var durationMs: UInt64?
    public var isPersonal: Bool
    public var localFilename: String
    public let fileSizeBytes: UInt64
    public let createdAtMs: Int64

    public init(
        id: String = UUID().uuidString,
        title: String,
        reciterName: String = "",
        surahId: UInt16? = nil,
        startAyah: UInt16? = nil,
        endAyah: UInt16? = nil,
        rewayahId: String = "hafs",
        localFilename: String,
        fileSizeBytes: UInt64,
        createdAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        originalFilename: String? = nil,
        reciterId: String? = nil,
        customReciterId: String? = nil,
        style: String? = nil,
        uploadType: UserUploadTypeKind? = nil,
        category: UserUploadCategoryKind? = nil,
        recordingType: UploadRecordingTypeKind? = nil,
        durationMs: UInt64? = nil,
        isPersonal: Bool = true
    ) {
        self.id = id
        self.title = title
        self.originalFilename = originalFilename ?? localFilename
        self.reciterName = reciterName
        self.reciterId = reciterId
        self.customReciterId = customReciterId
        self.surahId = surahId
        self.startAyah = startAyah
        self.endAyah = endAyah
        self.rewayahId = rewayahId
        self.style = style
        self.uploadType = uploadType
        self.category = category
        self.recordingType = recordingType
        self.durationMs = durationMs
        self.isPersonal = isPersonal
        self.localFilename = localFilename
        self.fileSizeBytes = fileSizeBytes
        self.createdAtMs = createdAtMs
    }
}

/// Canonical 5-color highlight palette + Bookmark Teal (`0x5740BEBE` / `rgba(64,190,190,0.34)`).
public extension BayaanHighlightPalette {
    static let bookmarkTealARGB: UInt32 = 0x5740BEBE
    static let bookmarkTealColor = Color(red: 64.0 / 255.0, green: 190.0 / 255.0, blue: 190.0 / 255.0, opacity: 0.34)

    static let fiveHighlightHexes: [(name: String, hex: String, color: Color)] = [
        ("Yellow", "#FFF3B0", Color(red: 1.0, green: 243.0 / 255.0, blue: 176.0 / 255.0, opacity: 0.30)),
        ("Green", "#B8F0C0", Color(red: 184.0 / 255.0, green: 240.0 / 255.0, blue: 192.0 / 255.0, opacity: 0.30)),
        ("Blue", "#B0D4FF", Color(red: 176.0 / 255.0, green: 212.0 / 255.0, blue: 1.0, opacity: 0.30)),
        ("Orange", "#FFD4B0", Color(red: 1.0, green: 212.0 / 255.0, blue: 176.0 / 255.0, opacity: 0.30)),
        ("Purple", "#D4B0FF", Color(red: 212.0 / 255.0, green: 176.0 / 255.0, blue: 1.0, opacity: 0.30)),
    ]

    /// Solid swatch colors matching `HighlightContent.tsx` `44x44` circular swatches.
    static func swatchColor(for kind: HighlightColorKind) -> Color {
        switch kind {
        case .yellow: return Color(red: 1.0, green: 243.0 / 255.0, blue: 176.0 / 255.0)
        case .green: return Color(red: 184.0 / 255.0, green: 240.0 / 255.0, blue: 192.0 / 255.0)
        case .blue: return Color(red: 176.0 / 255.0, green: 212.0 / 255.0, blue: 1.0)
        case .orange: return Color(red: 1.0, green: 212.0 / 255.0, blue: 176.0 / 255.0)
        case .purple: return Color(red: 212.0 / 255.0, green: 176.0 / 255.0, blue: 1.0)
        }
    }
}

/// Thin SwiftUI observable Collection, Annotations, Downloads, Uploads & Adhkar progress facade
/// backed 100% by Rust `UserDb` & `DownloadCoordinator`.
///
/// Zero `UserDefaults` domain persistence (ADR-002); strictly flat bookmarks (zero folders);
/// exact 7 Collection categories (zero Highlights Collection screen);
/// user uploads stored under `Documents/user-recitations/` (ADR-007).
@MainActor
@Observable
public final class UserCollectionStore {
    public static let shareExtensionAppGroup: String = {
        if let configured = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String,
           !configured.isEmpty, !configured.contains("$(") {
            return configured
        }
        if let configured = Bundle.main.object(forInfoDictionaryKey: "BayaanAppGroup") as? String,
           !configured.isEmpty, !configured.contains("$(") {
            return configured
        }
        return "group.com.bayaan.app"
    }()
    public static let shareExtensionDefaultsKey = "bayaanShareKey"

    /// Exact 12 predefined playlist colors (`CreatePlaylistSheet.tsx:30-43`).
    public static let playlistColorsHex: [String] = [
        "#6366F1", "#8B5CF6", "#EC4899", "#EF4444",
        "#F97316", "#EAB308", "#22C55E", "#06B6D4",
        "#3B82F6", "#84CC16", "#F59E0B", "#10B981",
    ]
    public static let maxPlaylistNameLength: Int = 50

    public let engine: any BayaanEngineProtocol
    public let documentsDirectory: URL
    public let uploadsDirectory: URL

    public private(set) var bookmarks: [Bookmark] = []
    public private(set) var flatBookmarks: [FlatBookmarkModel] = []
    public private(set) var highlights: [AnnotatedHighlightModel] = []
    public private(set) var notes: [MultiVerseNoteModel] = []
    public private(set) var collectionCounts: CollectionCountsModel = CollectionCountsModel()
    public private(set) var playlists: [UserPlaylist] = []
    public private(set) var systemPlaylists: [SystemPlaylistLocalizedMetaModel] = []
    public private(set) var lovedTracks: [LovedTrack] = []
    public private(set) var favoriteReciterIds: Set<String> = []
    /// The same reciters, oldest favorite first.
    public private(set) var favoriteRecitersOrdered: [String] = []
    public private(set) var listeningHistory: [ListeningHistoryEntry] = []
    public private(set) var customReciters: [CustomReciterRecord] = []
    public private(set) var uploads: [UserAudioUpload] = []
    public private(set) var downloadedSurahs: [DownloadedSurahModel] = []
    public private(set) var groupedDownloads: [DownloadsListRowModel] = []
    public private(set) var recentSearches: [String] = []
    public private(set) var savedAdhkarIds: Set<String> = []
    public private(set) var adhkarDailySummary: AdhkarDailySummaryModel?

    /// Populated when an imported audio file exceeds 100 MB (warns without blocking).
    public var largeFileWarningFilename: String?
    /// Populated when a single audio file arrives via iOS ShareExtension handoff.
    public var pendingShareExtensionAction: ShareExtensionPostImportActionModel = .none

    private let searchScope = "quran"
    /// The upload whose size set `largeFileWarningFilename`, so deleting it clears the warning.
    private var largeFileWarningUploadId: String?
    /// The latest share pickup. A pickup that arrives meanwhile waits for it, so no share is dropped.
    @ObservationIgnored private var shareImportTask: Task<ShareExtensionPostImportActionModel, Never>?
    /// The orphan sweep must not touch a file that is copied but not in `user_uploads` yet.
    @ObservationIgnored private var audioImportsInFlight = 0
    @ObservationIgnored private var audioImportsStarted = 0

    let savedDownloads = SavedDownloads()

    /// Set when creating a playlist from the Add to Collection sheet failed, so that sheet can say so when it reopens.
    var hasPendingCreatePlaylistFailure = false

    public init(engine: any BayaanEngineProtocol, uploadsDirectory: URL? = nil, documentsDirectory: URL? = nil) {
        self.engine = engine
        let docs = documentsDirectory
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.documentsDirectory = docs
        if let uploadsDirectory {
            self.uploadsDirectory = uploadsDirectory
        } else {
            self.uploadsDirectory = docs.appendingPathComponent("user-recitations", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.uploadsDirectory, withIntermediateDirectories: true)
        self.systemPlaylists = engine.listSystemPlaylistsLocalized()
        refreshFromEngine()
        // Players find a portrait by the Arabic artist name only after the catalogue is registered.
        if let reciters = try? engine.listRecitersSortedByName(arabic: false) {
            BayaanAssetResolver.shared.registerReciters(reciters)
        }
    }

    // MARK: - Reload from Rust `UserDb`

    public func refreshFromEngine(at time: LocalTimeContext = .now()) {
        loadBookmarksFromEngine()
        highlights = (try? engine.listAnnotatedHighlights()) ?? []
        loadNotesFromEngine()
        // Load custom reciters & uploads BEFORE playlists and loved tracks so upload URLs & titles resolve on cold launch!
        loadCustomRecitersFromEngine()
        loadUploadsFromEngine()
        loadPlaylistsFromEngine()
        loadFavoriteRecitersFromEngine()
        loadLovedTracksFromEngine()
        loadListeningHistoryFromEngine()
        loadDownloadsFromEngine()
        refreshCollectionCounts()
        recentSearches = (try? engine.searchHistoryList(scope: searchScope)) ?? []
        savedAdhkarIds = Set((try? engine.listFavoriteAdhkarIds()) ?? [])
        adhkarDailySummary = try? engine.getAdhkarDailySummary(time: time)
    }

    /// Targeted reload refreshing ONLY the `UserDataDomain` projections affected by an
    /// `EngineEvent.userDataChanged(domains)` event (e.g., `.recentlyPlayed` fired every 5s during
    /// playback reloads ONLY `listeningHistory`, avoiding 15+ SQLite queries & disk `stat` calls).
    public func refreshFromEngine(
        domains: Set<UserDataDomain>,
        at time: LocalTimeContext = .now()
    ) {
        guard !domains.isEmpty else { return }
        var needsCounts = false
        var reloadedPlaylists = false
        var reloadedLoved = false

        if domains.contains(.bookmarks) {
            loadBookmarksFromEngine()
            needsCounts = true
        }
        if domains.contains(.highlights) {
            highlights = (try? engine.listAnnotatedHighlights()) ?? []
        }
        if domains.contains(.notes) {
            loadNotesFromEngine()
            needsCounts = true
        }
        if domains.contains(.uploads) {
            loadCustomRecitersFromEngine()
            loadUploadsFromEngine()
            loadPlaylistsFromEngine()
            loadLovedTracksFromEngine()
            reloadedPlaylists = true
            reloadedLoved = true
            needsCounts = true
        }
        if domains.contains(.playlists) && !reloadedPlaylists {
            loadPlaylistsFromEngine()
            needsCounts = true
        }
        if domains.contains(.favoriteReciters) {
            loadFavoriteRecitersFromEngine()
            needsCounts = true
        }
        if domains.contains(.lovedTracks) && !reloadedLoved {
            loadLovedTracksFromEngine()
            needsCounts = true
        }
        if domains.contains(.recentlyPlayed) {
            loadListeningHistoryFromEngine()
        }
        if domains.contains(.downloads) {
            loadDownloadsFromEngine()
            needsCounts = true
        }
        if domains.contains(.searchHistory) {
            recentSearches = (try? engine.searchHistoryList(scope: searchScope)) ?? []
        }
        if domains.contains(.adhkar) {
            savedAdhkarIds = Set((try? engine.listFavoriteAdhkarIds()) ?? [])
            adhkarDailySummary = try? engine.getAdhkarDailySummary(time: time)
        }
        if needsCounts {
            refreshCollectionCounts()
        }
    }

    /// A failed read keeps the rows on screen; an empty list would look like lost data.
    private func loadBookmarksFromEngine() {
        guard let rows = try? engine.listFlatBookmarks() else { return }
        flatBookmarks = rows
        bookmarks = engine.listBookmarks()
    }

    /// Keeps the rows on screen when the read fails, like `loadBookmarksFromEngine()`.
    private func loadNotesFromEngine() {
        guard let rows = try? engine.listMultiVerseNotes() else { return }
        notes = rows.filter { !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public func refreshCollectionCounts() {
        let engineCounts = (try? engine.collectionCounts()) ?? CollectionCountsModel()
        collectionCounts = CollectionCountsModel(
            playlists: max(engineCounts.playlists, UInt32(playlists.count)),
            favoriteReciters: max(engineCounts.favoriteReciters, UInt32(favoriteReciterIds.count)),
            downloads: max(engineCounts.downloads, UInt32(downloadedSurahs.count)),
            lovedSurahs: max(engineCounts.lovedSurahs, UInt32(lovedTracks.count)),
            bookmarks: max(engineCounts.bookmarks, UInt32(flatBookmarks.count)),
            notes: UInt32(notes.count),
            uploads: max(engineCounts.uploads, UInt32(uploads.count))
        )
    }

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
        try? engine.createPlaylist(record)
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
        loadPlaylistsFromEngine()
        return inserted
    }

    public func removeTrack(itemId: String, fromPlaylist playlistId: String) {
        _ = try? engine.removePlaylistItem(itemId: itemId)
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
        let nowLoved = (try? engine.toggleLovedRecitation(
            surahNumber: surahNumber,
            reciterId: reciterId,
            rewayatId: rewayatId,
            userRecitationId: userRecitationId,
            nowMs: Self.nowMs()
        )) ?? false
        loadLovedTracksFromEngine()
        refreshCollectionCounts()
        return nowLoved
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

    // MARK: - Downloads View Grouping, Queues & Deletion (Driven 100% by Rust)

    public func loadDownloadsFromEngine() {
        downloadedSurahs = (try? engine.listDownloadedSurahs()) ?? []
        groupedDownloads = (try? engine.groupDownloadsForView()) ?? []
    }

    /// Registers a completed surah download into Rust `downloaded_surahs` with relative filename ONLY.
    public func recordDownloadedSurah(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16,
        localFileURL: URL
    ) {
        let attrs = try? FileManager.default.attributesOfItem(atPath: localFileURL.path)
        let size = (attrs?[.size] as? UInt64) ?? 0
        let record = DownloadedSurahModel(
            reciterId: reciterId,
            rewayatId: rewayatId,
            surahNumber: surahNumber,
            localPath: localFileURL.lastPathComponent,
            fileSizeBytes: size,
            downloadedAtMs: Self.nowMs()
        )
        try? engine.upsertDownloadedSurah(record)
        loadDownloadsFromEngine()
        refreshCollectionCounts()
    }

    public func downloadsForReciterSorted(_ reciterId: String) -> [DownloadedSurahModel] {
        (try? engine.downloadsForReciterSorted(reciterId: reciterId)) ?? []
    }

    public func buildDownloadsPlayAllQueue() -> [DownloadQueueItemModel] {
        (try? engine.buildDownloadsPlayAllQueue(documentsDir: documentsDirectory.path)) ?? []
    }

    public func buildReciterDownloadsPlayAllQueue(reciterId: String) -> [DownloadQueueItemModel] {
        (try? engine.buildReciterDownloadsPlayAllQueue(
            reciterId: reciterId,
            documentsDir: documentsDirectory.path
        )) ?? []
    }

    public func buildReciterDownloadsQueueFromTrack(
        reciterId: String,
        surahNumber: UInt16,
        rewayatId: String
    ) -> [DownloadQueueItemModel] {
        (try? engine.buildReciterDownloadsQueueFromTrack(
            reciterId: reciterId,
            surahNumber: surahNumber,
            rewayatId: rewayatId,
            documentsDir: documentsDirectory.path
        )) ?? []
    }

    public func buildDownloadsShuffleQueue(reciterId: String? = nil) -> [DownloadQueueItemModel] {
        let seed = UInt64.random(in: 1 ... UInt64.max)
        return (try? engine.buildDownloadsShuffleQueue(
            reciterId: reciterId,
            documentsDir: documentsDirectory.path,
            seed: seed
        )) ?? []
    }

    @discardableResult
    public func deleteDownloadedSurah(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16
    ) -> DownloadDeleteReportModel {
        let report = (try? engine.deleteDownloadedSurahAndFiles(
            reciterId: reciterId,
            rewayatId: rewayatId,
            surahNumber: surahNumber,
            documentsDir: documentsDirectory.path
        )) ?? DownloadDeleteReportModel()
        loadDownloadsFromEngine()
        refreshCollectionCounts()
        return report
    }

    @discardableResult
    public func deleteReciterDownloads(reciterId: String) -> DownloadDeleteReportModel {
        let report = (try? engine.deleteReciterDownloadsAndFiles(
            reciterId: reciterId,
            documentsDir: documentsDirectory.path
        )) ?? DownloadDeleteReportModel()
        loadDownloadsFromEngine()
        refreshCollectionCounts()
        return report
    }

    @discardableResult
    public func deleteAllDownloads() -> DownloadDeleteReportModel {
        let report: DownloadDeleteReportModel
        do {
            report = try engine.deleteAllDownloadsAndFiles(documentsDir: documentsDirectory.path)
        } catch {
            report = DownloadDeleteReportModel(errors: [error.localizedDescription])
        }
        loadDownloadsFromEngine()
        refreshCollectionCounts()
        return report
    }

    // MARK: - User Audio Uploads (`Documents/user-recitations/<filename>`), Organize, Cascade & ShareExtension

    private struct StagedAudioImport: Sendable {
        let uploadId: String
        let filename: String
        let originalFilename: String
        let title: String?
        let fileSizeBytes: UInt64
        let durationMs: UInt64?
    }

    /// Performs large audio file copy + `AVAudioFile` duration probing strictly off `@MainActor`,
    /// hopping back only to persist metadata into Rust `UserDb` and refresh observable state.
    /// Pass `originalFilename` when the file at `sourceURL` does not carry its real name.
    @discardableResult
    public func importAudioFileAsync(
        from sourceURL: URL,
        title: String? = nil,
        reciterId: String? = nil,
        originalFilename: String? = nil
    ) async throws -> UserAudioUpload {
        beginAudioImport()
        defer { audioImportsInFlight -= 1 }
        let staged = try await stageAudioFile(from: sourceURL, title: title, originalFilename: originalFilename)
        return try commitStagedAudioImport(staged, reciterId: reciterId)
    }

    /// Imports picked files one after another off `@MainActor`, reloading the uploads once at the
    /// end. A file that fails does not stop the others; `lastError` is the last failure.
    public func importAudioFilesAsync(
        from sourceURLs: [URL],
        reciterId: String? = nil
    ) async -> (imported: [UserAudioUpload], lastError: (any Error)?) {
        beginAudioImport()
        defer { audioImportsInFlight -= 1 }
        largeFileWarningFilename = nil
        var importedIds: [String] = []
        var lastError: (any Error)?
        for url in sourceURLs {
            do {
                let staged = try await stageAudioFile(from: url, title: nil, originalFilename: nil)
                try persistStagedAudioImport(staged, reciterId: reciterId, nowMs: Self.nowMs())
                importedIds.append(staged.uploadId)
            } catch {
                lastError = error
            }
        }
        loadUploadsFromEngine()
        refreshCollectionCounts()
        let imported = importedIds.compactMap { id in uploads.first(where: { $0.id == id }) }
        return (imported, lastError)
    }

    @discardableResult
    public func importAudioFile(
        from sourceURL: URL,
        title: String? = nil,
        reciterId: String? = nil,
        originalFilename: String? = nil
    ) throws -> UserAudioUpload {
        beginAudioImport()
        defer { audioImportsInFlight -= 1 }
        let staged = try Self.stageAudioFileOffMain(
            from: sourceURL,
            uploadsDirectory: uploadsDirectory,
            title: title,
            originalFilename: originalFilename
        )
        return try commitStagedAudioImport(staged, reciterId: reciterId)
    }

    private func beginAudioImport() {
        audioImportsStarted += 1
        audioImportsInFlight += 1
    }

    private func stageAudioFile(
        from sourceURL: URL,
        title: String?,
        originalFilename: String?
    ) async throws -> StagedAudioImport {
        let targetDir = uploadsDirectory
        return try await Task.detached(priority: .userInitiated) {
            try Self.stageAudioFileOffMain(
                from: sourceURL,
                uploadsDirectory: targetDir,
                title: title,
                originalFilename: originalFilename
            )
        }.value
    }

    private nonisolated static func stageAudioFileOffMain(
        from sourceURL: URL,
        uploadsDirectory: URL,
        title: String?,
        originalFilename: String?
    ) throws -> StagedAudioImport {
        let access = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if access { sourceURL.stopAccessingSecurityScopedResource() }
            cleanupTemporaryImportCopyIfSafeOffMain(sourceURL, uploadsDirectory: uploadsDirectory)
        }

        let fm = FileManager.default
        try fm.createDirectory(at: uploadsDirectory, withIntermediateDirectories: true)
        let ext = sourceURL.pathExtension.isEmpty ? "mp3" : sourceURL.pathExtension.lowercased()
        let uploadId = UUID().uuidString
        let filename = "\(uploadId).\(ext)"
        let dest = uploadsDirectory.appendingPathComponent(filename)
        if fm.fileExists(atPath: dest.path) {
            try fm.removeItem(at: dest)
        }
        try fm.copyItem(at: sourceURL, to: dest)

        let attrs = try fm.attributesOfItem(atPath: dest.path)
        let size = (attrs[.size] as? UInt64) ?? 0
        let durationMs = probeAudioDurationMsSync(url: dest)
        return StagedAudioImport(
            uploadId: uploadId,
            filename: filename,
            originalFilename: originalFilename ?? sourceURL.lastPathComponent,
            title: title,
            fileSizeBytes: size,
            durationMs: durationMs
        )
    }

    private func persistStagedAudioImport(
        _ staged: StagedAudioImport,
        reciterId: String?,
        nowMs: Int64
    ) throws {
        let record = UserUploadRecord(
            id: staged.uploadId,
            localPath: staged.filename,
            originalFilename: staged.originalFilename,
            // Without a title of its own an upload is shown under its file name.
            title: staged.title,
            reciterId: reciterId,
            customReciterId: nil,
            surahNumber: nil,
            startVerse: nil,
            endVerse: nil,
            durationMs: staged.durationMs,
            rewayah: "hafs",
            style: nil,
            isPersonal: reciterId == nil,
            uploadType: nil,
            category: nil,
            recordingType: nil,
            createdAtMs: nowMs,
            updatedAtMs: nowMs
        )
        try engine.upsertUserUpload(record)
        if engine.uploadRequiresLargeFileWarning(fileSizeBytes: staged.fileSizeBytes) {
            largeFileWarningFilename = staged.originalFilename
            largeFileWarningUploadId = staged.uploadId
        }
    }

    private func commitStagedAudioImport(
        _ staged: StagedAudioImport,
        reciterId: String?
    ) throws -> UserAudioUpload {
        let nowMs = Self.nowMs()
        try persistStagedAudioImport(staged, reciterId: reciterId, nowMs: nowMs)
        loadUploadsFromEngine()
        refreshCollectionCounts()
        let fallbackReciterName: String = {
            let language = engine.currentLanguage()
            if let rid = reciterId, !rid.isEmpty, let rec = try? engine.reciter(id: rid) {
                return M5Formatting.reciterDisplayName(rec, engine: engine, language: language)
            }
            return UserAudioUpload.localizedPersonalRecordingLabel(engine: engine, language: language)
        }()
        return uploads.first(where: { $0.id == staged.uploadId }) ?? UserAudioUpload(
            id: staged.uploadId,
            title: Self.uploadTitle(staged.title, originalFilename: staged.originalFilename),
            reciterName: fallbackReciterName,
            localFilename: staged.filename,
            fileSizeBytes: staged.fileSizeBytes,
            createdAtMs: nowMs,
            originalFilename: staged.originalFilename,
            reciterId: reciterId,
            durationMs: staged.durationMs,
            isPersonal: reciterId == nil
        )
    }

    public func updateUpload(_ upload: UserAudioUpload) {
        let nowMs = Self.nowMs()
        let record = UserUploadRecord(
            id: upload.id,
            localPath: upload.localFilename,
            originalFilename: upload.originalFilename,
            title: upload.title,
            reciterId: upload.reciterId,
            customReciterId: upload.customReciterId,
            surahNumber: upload.surahId,
            startVerse: upload.startAyah,
            endVerse: upload.endAyah,
            durationMs: upload.durationMs,
            rewayah: upload.rewayahId,
            style: upload.style,
            isPersonal: upload.isPersonal,
            uploadType: upload.uploadType,
            category: upload.category,
            recordingType: upload.recordingType,
            createdAtMs: upload.createdAtMs,
            updatedAtMs: nowMs
        )
        try? engine.upsertUserUpload(record)
        loadUploadsFromEngine()
    }

    @discardableResult
    public func createCustomReciter(name: String, imageUri: String? = nil) throws -> CustomReciterRecord {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = customReciters.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existing
        }
        let nowMs = Self.nowMs()
        let reciter = CustomReciterRecord(
            id: "custom-\(nowMs)-\(UUID().uuidString.prefix(8).lowercased())",
            name: trimmed,
            imageUri: imageUri,
            createdAtMs: nowMs
        )
        try engine.upsertCustomReciter(reciter)
        loadCustomRecitersFromEngine()
        return reciter
    }

    @discardableResult
    public func organizeUploadThrowing(
        uploadId: String,
        update: UserUploadOrganizeUpdateModel
    ) throws -> UserAudioUpload? {
        _ = try engine.organizeUserUpload(uploadId: uploadId, update: update, nowMs: Self.nowMs())
        loadCustomRecitersFromEngine()
        loadUploadsFromEngine()
        loadPlaylistsFromEngine()
        loadLovedTracksFromEngine()
        return uploads.first(where: { $0.id == uploadId })
    }

    @discardableResult
    public func organizeUpload(
        uploadId: String,
        update: UserUploadOrganizeUpdateModel
    ) -> UserAudioUpload? {
        try? organizeUploadThrowing(uploadId: uploadId, update: update)
    }

    public func deleteUpload(id: String) {
        _ = deleteUploadsCascade(ids: [id])
    }

    @discardableResult
    public func deleteUploadsCascade(ids: [String]) -> UploadDeletionCascadeReportModel {
        let localSnapshot = Dictionary(uniqueKeysWithValues: uploads.map { ($0.id, $0.localFilename) })
        // After a failed delete the rows remain, so their files must stay too.
        guard let report = try? engine.deleteUserUploadsCascade(uploadIds: ids) else {
            return UploadDeletionCascadeReportModel()
        }
        let fm = FileManager.default
        let pathsToRemove = report.filePathsToDelete.isEmpty
            ? ids.compactMap { localSnapshot[$0] }
            : report.filePathsToDelete
        for rel in pathsToRemove {
            let fileURL = uploadsDirectory.appendingPathComponent(URL(fileURLWithPath: rel).lastPathComponent)
            try? fm.removeItem(at: fileURL)
        }
        loadUploadsFromEngine()
        clearLargeFileWarningIfDeleted()
        loadLovedTracksFromEngine()
        loadPlaylistsFromEngine()
        loadListeningHistoryFromEngine()
        refreshCollectionCounts()
        return report
    }

    @discardableResult
    public func deleteAllUploadsCascade() -> UploadDeletionCascadeReportModel {
        let allFilenames = uploads.map(\.localFilename)
        guard let report = try? engine.deleteAllUserUploadsCascade() else {
            return UploadDeletionCascadeReportModel()
        }
        let fm = FileManager.default
        let pathsToRemove = report.filePathsToDelete.isEmpty ? allFilenames : report.filePathsToDelete
        for rel in pathsToRemove {
            let fileURL = uploadsDirectory.appendingPathComponent(URL(fileURLWithPath: rel).lastPathComponent)
            try? fm.removeItem(at: fileURL)
        }
        loadUploadsFromEngine()
        clearLargeFileWarningIfDeleted()
        loadLovedTracksFromEngine()
        loadPlaylistsFromEngine()
        loadListeningHistoryFromEngine()
        refreshCollectionCounts()
        return report
    }

    private func clearLargeFileWarningIfDeleted() {
        guard let id = largeFileWarningUploadId, !uploads.contains(where: { $0.id == id }) else { return }
        largeFileWarningFilename = nil
        largeFileWarningUploadId = nil
    }

    public func localURL(for upload: UserAudioUpload) -> URL {
        uploadsDirectory.appendingPathComponent(upload.localFilename)
    }

    /// Runs Rust's 7-day orphan file sweep inside `Documents/user-recitations/` off the main thread.
    public func runUploadOrphanCheckIfDue() {
        let nowMs = Self.nowMs()
        guard audioImportsInFlight == 0,
              (try? engine.shouldRunUploadOrphanCheck(nowMs: nowMs)) == true
        else { return }
        let importsStartedBefore = audioImportsStarted
        let engineRef = self.engine
        let docsPath = self.documentsDirectory.path
        Task.detached(priority: .utility) { [weak self] in
            guard let report = try? engineRef.detectOrphanUploadFiles(documentsDir: docsPath) else { return }
            // The scan may have seen the copy of an import that began meanwhile. Try again next time.
            guard await self?.audioImportsStarted == importsStartedBefore else { return }
            let fm = FileManager.default
            for path in report.orphanPaths {
                try? fm.removeItem(atPath: path)
            }
            try? engineRef.markUploadOrphanCheckRan(nowMs: nowMs)
        }
    }

    /// Returns true if an unprocessed ShareExtension handoff is staged in the App Group mailbox
    /// or persisted in Rust `UserDb`.
    public func hasPendingShareExtensionHandoff() -> Bool {
        if let suite = UserDefaults(suiteName: Self.shareExtensionAppGroup),
           suite.object(forKey: Self.shareExtensionDefaultsKey) != nil {
            return true
        }
        let pending = (try? engine.listPendingShareExtensionHandoffs()) ?? []
        return !pending.isEmpty
    }

    /// How many files the last share brought in, or nil. Reading it clears it, so the screen that
    /// lists the uploads announces a share once.
    public func takeShareImportCount() -> Int? {
        let count: Int
        switch pendingShareExtensionAction {
        case .openOrganizeSheet:
            count = 1
        case let .navigateToUploadsList(importedCount):
            count = Int(importedCount)
        case .none:
            return nil
        }
        pendingShareExtensionAction = .none
        return count
    }

    /// Asynchronous off-main ShareExtension audio pickup: file copies and `AVAudioFile` probes run
    /// detached so large shared audio files never stall `@MainActor`. Pickups run one after another,
    /// and each returns the action for the files that it imported itself.
    @discardableResult
    public func pickupPendingShareExtensionImportsAsync(
        handoffUrl: String? = nil
    ) async -> ShareExtensionPostImportActionModel {
        let previous = shareImportTask
        let task = Task { @MainActor in
            _ = await previous?.value
            return await self.importPendingShares(handoffUrl: handoffUrl)
        }
        shareImportTask = task
        let action = await task.value
        if shareImportTask == task {
            shareImportTask = nil
        }
        return action
    }

    private func importPendingShares(handoffUrl: String?) async -> ShareExtensionPostImportActionModel {
        let engineRef = self.engine
        let appGroup = Self.shareExtensionAppGroup
        let defaultsKey = Self.shareExtensionDefaultsKey
        let nowMs = Self.nowMs()
        let pending = await Task.detached(priority: .userInitiated) {
            Self.takePendingShareHandoffs(
                engine: engineRef,
                handoffUrl: handoffUrl,
                appGroup: appGroup,
                defaultsKey: defaultsKey,
                nowMs: nowMs
            )
        }.value

        if !pending.isEmpty { largeFileWarningFilename = nil }
        var importedIds: [String] = []
        for record in pending {
            for file in sharedAudioFiles(in: record) {
                if let uploaded = try? await importAudioFileAsync(from: file.url, originalFilename: file.name) {
                    importedIds.append(uploaded.id)
                    Self.removeAppGroupCopy(at: file.url)
                }
            }
            _ = try? engine.markShareExtensionHandoffProcessed(id: record.id, processedAtMs: Self.nowMs())
        }
        return finishShareImport(importedIds: importedIds)
    }

    /// Picks up pending iOS ShareExtension audio handoffs staged in the App Group
    /// (`group.com.bayaan.app`, key `bayaanShareKey`), persists the handoff & uploads
    /// in Rust `UserDb`, copies files into `Documents/user-recitations/`, cleans up the
    /// transient App Group staging files, and computes the Rust post-import action.
    /// Blocks the main thread while it copies; prefer `pickupPendingShareExtensionImportsAsync`.
    @discardableResult
    public func pickupPendingShareExtensionImports(
        handoffUrl: String? = nil
    ) -> ShareExtensionPostImportActionModel {
        guard shareImportTask == nil else {
            // The running pickup may have read the mailbox already, so look again after it.
            Task { await pickupPendingShareExtensionImportsAsync(handoffUrl: handoffUrl) }
            return .none
        }
        let pending = Self.takePendingShareHandoffs(
            engine: engine,
            handoffUrl: handoffUrl,
            appGroup: Self.shareExtensionAppGroup,
            defaultsKey: Self.shareExtensionDefaultsKey,
            nowMs: Self.nowMs()
        )
        if !pending.isEmpty { largeFileWarningFilename = nil }
        var importedIds: [String] = []
        for record in pending {
            for file in sharedAudioFiles(in: record) {
                if let uploaded = try? importAudioFile(from: file.url, originalFilename: file.name) {
                    importedIds.append(uploaded.id)
                    Self.removeAppGroupCopy(at: file.url)
                }
            }
            _ = try? engine.markShareExtensionHandoffProcessed(id: record.id, processedAtMs: Self.nowMs())
        }
        return finishShareImport(importedIds: importedIds)
    }

    /// Moves the App Group mailbox into Rust `UserDb` (read & clear immediately) and returns every
    /// handoff that is not processed yet.
    private nonisolated static func takePendingShareHandoffs(
        engine: any BayaanEngineProtocol,
        handoffUrl: String?,
        appGroup: String,
        defaultsKey: String,
        nowMs: Int64
    ) -> [ShareExtensionHandoffRecordModel] {
        if let suite = UserDefaults(suiteName: appGroup) {
            let rawPayload: String? = {
                if let data = suite.data(forKey: defaultsKey) {
                    return String(data: data, encoding: .utf8)
                }
                return suite.string(forKey: defaultsKey)
            }()
            if let rawPayload, !rawPayload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let handoff = try? engine.parseShareExtensionHandoff(
                    handoffUrl: handoffUrl,
                    payloadJson: rawPayload
                ) {
                    let handoffId = handoff.nonce ?? "share-\(nowMs)-\(UUID().uuidString.prefix(8))"
                    _ = try? engine.recordShareExtensionHandoff(
                        id: handoffId,
                        handoff: handoff,
                        receivedAtMs: nowMs
                    )
                }
                suite.removeObject(forKey: defaultsKey)
            }
        }
        return (try? engine.listPendingShareExtensionHandoffs()) ?? []
    }

    /// The staged files of a handoff that still exist, with their real names: the share extension
    /// stages each one under a random name.
    private func sharedAudioFiles(in record: ShareExtensionHandoffRecordModel) -> [(url: URL, name: String)] {
        let fm = FileManager.default
        let appGroupDir = fm.containerURL(forSecurityApplicationGroupIdentifier: Self.shareExtensionAppGroup)
        return record.handoff.audioFiles.compactMap { media in
            let url: URL = {
                if media.path.hasPrefix("file://"), let parsed = URL(string: media.path) {
                    return parsed
                }
                if !media.path.hasPrefix("/"), let appGroupDir {
                    return appGroupDir.appendingPathComponent(media.path)
                }
                return URL(fileURLWithPath: media.path)
            }()
            guard fm.fileExists(atPath: url.path) else { return nil }
            let name = (media.fileName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return (url: url, name: name.isEmpty ? engine.translate("common:app.sharedAudio") : name)
        }
    }

    private static func removeAppGroupCopy(at url: URL) {
        let fm = FileManager.default
        guard let appGroupDir = fm.containerURL(forSecurityApplicationGroupIdentifier: shareExtensionAppGroup),
              url.standardizedFileURL.path.hasPrefix(appGroupDir.standardizedFileURL.path)
        else { return }
        try? fm.removeItem(at: url)
    }

    private func finishShareImport(importedIds: [String]) -> ShareExtensionPostImportActionModel {
        let action = engine.shareExtensionPostImportAction(importedUploadIds: importedIds)
        if case .none = action {} else {
            pendingShareExtensionAction = action
        }
        return action
    }

    // MARK: - Audio Track Builder Helpers

    public func localizedReciterName(
        for upload: UserAudioUpload,
        language: LanguageCode? = nil
    ) -> String {
        let resolvedLanguage = language ?? engine.currentLanguage()
        if let rid = upload.reciterId, !rid.isEmpty,
           let rec = try? engine.reciter(id: rid)
        {
            return M5Formatting.reciterDisplayName(rec, engine: engine, language: resolvedLanguage)
        }
        if let customId = upload.customReciterId, !customId.isEmpty {
            if let existing = customReciters.first(where: { $0.id == customId }), !existing.name.isEmpty {
                return existing.name
            }
            if customReciters.isEmpty,
               let customName = resolveCustomReciterNamesById()[customId],
               !customName.isEmpty
            {
                return customName
            }
            let trimmed = upload.reciterName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, trimmed != UserAudioUpload.personalRecordingSentinel {
                return trimmed
            }
            return customId
        }
        let trimmed = upload.reciterName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty,
           trimmed != UserAudioUpload.personalRecordingSentinel,
           !upload.isPersonal
        {
            return trimmed
        }
        return UserAudioUpload.localizedPersonalRecordingLabel(
            engine: engine,
            language: resolvedLanguage
        )
    }

    /// The title an upload is listed and played under: the localized surah name for surah
    /// uploads, else its own title, else its file name without the extension.
    public func displayTitle(
        for upload: UserAudioUpload,
        language: LanguageCode? = nil
    ) -> String {
        if upload.uploadType == .surah,
           let surahId = upload.surahId,
           let surah = try? engine.surah(number: surahId)
        {
            return M5Formatting.surahDisplayName(surah, language: language ?? engine.currentLanguage())
        }
        return Self.uploadTitle(upload.title, originalFilename: upload.originalFilename)
    }

    /// `displayTitle(for:language:)` by upload id, or nil when the upload no longer exists.
    public func displayTitle(
        forUploadId uploadId: String,
        language: LanguageCode? = nil
    ) -> String? {
        uploads.first(where: { $0.id == uploadId }).map { displayTitle(for: $0, language: language) }
    }

    private static func uploadTitle(_ title: String?, originalFilename: String) -> String {
        if let title, title != originalFilename,
           !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return title
        }
        return (originalFilename as NSString).deletingPathExtension
    }

    /// Uploads store their rewayah by name, but follow-along timings are keyed by the reciter's stream id.
    private func catalogStreamId(for upload: UserAudioUpload) -> String? {
        guard let reciterId = upload.reciterId, !reciterId.isEmpty,
              let reciter = try? engine.reciter(id: reciterId)
        else { return nil }
        let style = upload.style ?? ""
        let streams = reciter.rewayat.filter {
            style.isEmpty || $0.rawStyle.caseInsensitiveCompare(style) == .orderedSame
        }
        let match = streams.first(where: { $0.rawName == upload.rewayahId })
            ?? streams.first(where: { $0.slug == upload.rewayahId })
        return match?.id
    }

    public func audioTrack(for upload: UserAudioUpload) -> AudioTrack {
        let localURL = localURL(for: upload)
        let resolvedReciter = localizedReciterName(for: upload)
        return AudioTrack(
            id: "upload-\(upload.id)",
            source: .main,
            title: displayTitle(for: upload),
            subtitle: resolvedReciter,
            artist: resolvedReciter,
            url: localURL.absoluteString,
            durationMs: upload.durationMs,
            surah: upload.surahId,
            localPath: localURL.path,
            reciterId: upload.reciterId,
            // Without a matching stream the name stays, so the player can still show the rewayah.
            rewayahId: catalogStreamId(for: upload) ?? upload.rewayahId
        )
    }

    public func audioTrack(for queueItem: DownloadQueueItemModel) -> AudioTrack {
        catalogAudioTrack(
            id: "dl-\(queueItem.id)",
            surah: queueItem.surahNumber,
            reciterId: queueItem.reciterId,
            reciter: try? engine.reciter(id: queueItem.reciterId),
            rewayahId: playableRewayahId(
                reciterId: queueItem.reciterId,
                rewayatId: queueItem.rewayatId,
                surah: queueItem.surahNumber
            ),
            url: URL(fileURLWithPath: queueItem.resolvedLocalPath).absoluteString,
            localPath: queueItem.resolvedLocalPath
        )
    }

    /// The track of a playlist row, or nil when it has nothing to play: its upload was deleted, or
    /// its reciter or rewayah left the catalogue.
    public func audioTrack(for item: PlaylistTrackItem) -> AudioTrack? {
        savedRowTrack(
            id: item.id,
            surah: item.surahId,
            reciterId: item.reciterId,
            rewayatId: item.rewayahId,
            remoteUrl: item.audioUrl,
            uploadId: item.userRecitationId
        )
    }

    /// The track of a Loved row, or nil as for a playlist row.
    public func audioTrack(for track: LovedTrack) -> AudioTrack? {
        savedRowTrack(
            id: track.id,
            surah: track.surahId,
            reciterId: track.reciterId,
            rewayatId: track.rewayahId,
            remoteUrl: track.audioUrl,
            uploadId: track.userRecitationId
        )
    }

    private func savedRowTrack(
        id: String,
        surah: UInt16,
        reciterId: String,
        rewayatId: String,
        remoteUrl: String,
        uploadId: String?
    ) -> AudioTrack? {
        // An upload never falls back to the catalogue recording of its surah.
        if let uploadId, !uploadId.isEmpty {
            guard let upload = uploads.first(where: { $0.id == uploadId }) else { return nil }
            return audioTrack(for: upload)
        }
        guard let reciter = try? engine.reciter(id: reciterId) else { return nil }
        let rewayahId = Self.playableStream(in: reciter, rewayatId: rewayatId, surah: surah)?.id
            ?? (rewayatId.isEmpty ? nil : rewayatId)
        let playableUrl = ReciterDetailView.trackURL(remote: remoteUrl.isEmpty ? nil : remoteUrl) {
            BayaanAudioURLResolver.resolveOfflineSurahURL(
                surah: surah,
                reciterId: reciterId,
                rewayatId: rewayahId,
                unkeyedRewayatId: reciter.rewayat.first?.id,
                documentsDirectory: documentsDirectory
            )
        }
        guard let url = playableUrl else { return nil }
        return catalogAudioTrack(
            id: id,
            surah: surah,
            reciterId: reciterId,
            reciter: reciter,
            rewayahId: rewayahId,
            url: url
        )
    }

    private func catalogAudioTrack(
        id: String,
        surah: UInt16,
        reciterId: String,
        reciter: CatalogReciter?,
        rewayahId: String?,
        url: String,
        localPath: String? = nil
    ) -> AudioTrack {
        let language = engine.currentLanguage()
        let surahName = (try? engine.surah(number: surah))
            .map { M5Formatting.surahDisplayName($0, language: language) }
            ?? "Surah \(surah)"
        let reciterName = reciter
            .map { M5Formatting.reciterDisplayName($0, engine: engine, language: language) }
            ?? reciterId
        // The player finds portraits by artist name, which only matches the English one.
        let bundledPortrait = reciter.flatMap {
            BayaanAssetResolver.shared.reciterPortraitURL(slug: $0.slug, id: $0.id, name: $0.name)
        }?.absoluteString
        // A downloaded surah can play offline, where only the bundled portrait loads.
        let artworkUrl = localPath == nil
            ? reciter?.imageUrl ?? bundledPortrait
            : bundledPortrait ?? reciter?.imageUrl
        return AudioTrack(
            id: id,
            source: .main,
            title: surahName,
            subtitle: reciterName,
            artist: reciterName,
            artworkUrl: artworkUrl,
            url: url,
            surah: surah,
            localPath: localPath,
            reciterId: reciterId,
            rewayahId: rewayahId
        )
    }

    // MARK: - Saved Rows (playlists and Loved)

    /// The stream a saved recitation plays: its saved rewayah, or, when it was saved without one,
    /// the reciter's first that has the surah (`rewayatForSurah.ts`).
    static func playableStream(
        in reciter: CatalogReciter,
        rewayatId: String?,
        surah: UInt16
    ) -> CatalogRewayatStream? {
        if let rewayatId, !rewayatId.isEmpty {
            return reciter.rewayat.first { $0.id == rewayatId || $0.slug == rewayatId }
        }
        return reciter.rewayat.first { $0.surahList.isEmpty || $0.surahList.contains(surah) }
            ?? reciter.rewayat.first
    }

    /// `rewayatId`, or the id of the stream that plays when none was saved. Only for playing and
    /// showing: the saved value stays, because rows are matched and removed by it.
    public func playableRewayahId(reciterId: String, rewayatId: String?, surah: UInt16) -> String? {
        if let rewayatId, !rewayatId.isEmpty { return rewayatId }
        guard let reciter = try? engine.reciter(id: reciterId) else { return nil }
        return Self.playableStream(in: reciter, rewayatId: nil, surah: surah)?.id
    }

    /// The rows a playlist shows. The others stay saved, because their reciter can come back.
    func listedItems(of playlist: UserPlaylist) -> [PlaylistTrackItem] {
        listedRows(playlist.items, reciterId: { $0.reciterId }, uploadId: { $0.userRecitationId })
    }

    /// The rows Loved shows, by the same rule as a playlist.
    var listedLovedTracks: [LovedTrack] {
        listedRows(lovedTracks, reciterId: { $0.reciterId }, uploadId: { $0.userRecitationId })
    }

    /// Leaves out catalogue rows whose reciter left the catalogue. Upload rows stay even when their
    /// file was deleted, so that they can be removed.
    private func listedRows<Row>(
        _ rows: [Row],
        reciterId: (Row) -> String,
        uploadId: (Row) -> String?
    ) -> [Row] {
        var isKnown: [String: Bool] = [:]
        return rows.filter { row in
            if let upload = uploadId(row), !upload.isEmpty { return true }
            let id = reciterId(row)
            if let known = isKnown[id] { return known }
            let known = (try? engine.reciter(id: id)) != nil
            isKnown[id] = known
            return known
        }
    }

    /// `rows` as a queue that starts at the row `startId`, or at the first one. Rows without a track
    /// are left out. Nil when none is left, or when the tapped row is one of them: starting another
    /// row would play something the user did not tap.
    static func playbackQueue<Row: Identifiable>(
        _ rows: [Row],
        startingAt startId: Row.ID? = nil,
        track: (Row) -> AudioTrack?
    ) -> (tracks: [AudioTrack], startIndex: Int)? {
        var tracks: [AudioTrack] = []
        var start: Int? = startId == nil ? 0 : nil
        for row in rows {
            guard let rowTrack = track(row) else { continue }
            if let startId, row.id == startId { start = tracks.count }
            tracks.append(rowTrack)
        }
        guard let startIndex = start, !tracks.isEmpty else { return nil }
        return (tracks, startIndex)
    }

    // MARK: - Private Rust Loaders

    private func resolveCustomReciterNamesById() -> [String: String] {
        let records = customReciters.isEmpty ? ((try? engine.listCustomReciters()) ?? []) : customReciters
        return Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0.name) })
    }

    private func resolveReciterDisplayName(
        reciterId: String,
        upload: UserAudioUpload?,
        customById: [String: String]
    ) -> String {
        let language = engine.currentLanguage()
        if let upload {
            if let rid = upload.reciterId, !rid.isEmpty,
               let rec = try? engine.reciter(id: rid)
            {
                return M5Formatting.reciterDisplayName(rec, engine: engine, language: language)
            }
            if let customId = upload.customReciterId, let customName = customById[customId], !customName.isEmpty {
                return customName
            }
            let trimmedUploadName = upload.reciterName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedUploadName.isEmpty,
               trimmedUploadName != UserAudioUpload.personalRecordingSentinel,
               customById[trimmedUploadName] == nil
            {
                return trimmedUploadName
            }
            if upload.isPersonal || (upload.reciterId == nil && upload.customReciterId == nil) {
                return UserAudioUpload.localizedPersonalRecordingLabel(engine: engine, language: language)
            }
        }
        if !reciterId.isEmpty {
            if let rec = try? engine.reciter(id: reciterId) {
                return M5Formatting.reciterDisplayName(rec, engine: engine, language: language)
            }
            if let customName = customById[reciterId], !customName.isEmpty {
                return customName
            }
        }
        return reciterId
    }

    /// The stream address of a saved row that has no upload record, or "" when it cannot play. A row
    /// that names an upload has lost it, and must not play the reciter's recording instead.
    private func savedRowRemoteUrl(
        reciterId: String,
        rewayatId: String?,
        surah: UInt16,
        uploadId: String?
    ) -> String {
        if let uploadId, !uploadId.isEmpty { return "" }
        let rewayahId = playableRewayahId(reciterId: reciterId, rewayatId: rewayatId, surah: surah)
        return (try? engine.buildSurahAudioUrl(reciterId: reciterId, rewayahId: rewayahId, surah: surah)) ?? ""
    }

    private func loadPlaylistsFromEngine() {
        let records = (try? engine.listPlaylists()) ?? []
        let surahsById = Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0.name) })
        let customById = resolveCustomReciterNamesById()
        let uploadsById = Dictionary(uniqueKeysWithValues: uploads.map { ($0.id, $0) })
        playlists = records.map { rec in
            let tracks = (try? engine.listPlaylistTracks(playlistId: rec.id)) ?? []
            let items: [PlaylistTrackItem] = tracks.map { t in
                let matchedUpload = t.userRecitationId.flatMap { uploadsById[$0] }
                let surahName: String
                let url: String
                if let upload = matchedUpload {
                    surahName = upload.title
                    url = localURL(for: upload).absoluteString
                } else {
                    surahName = surahsById[t.surahNumber] ?? "Surah \(t.surahNumber)"
                    url = savedRowRemoteUrl(
                        reciterId: t.reciterId,
                        rewayatId: t.rewayatId,
                        surah: t.surahNumber,
                        uploadId: t.userRecitationId
                    )
                }
                let reciterName = resolveReciterDisplayName(
                    reciterId: t.reciterId,
                    upload: matchedUpload,
                    customById: customById
                )
                return PlaylistTrackItem(
                    id: t.id,
                    surahId: t.surahNumber,
                    surahName: surahName,
                    reciterId: t.reciterId,
                    reciterName: reciterName,
                    rewayahId: t.rewayatId ?? "",
                    audioUrl: url,
                    userRecitationId: t.userRecitationId
                )
            }
            return UserPlaylist(
                id: rec.id,
                name: rec.name,
                accentHex: Self.parseHex(rec.color) ?? 0x6366F1,
                items: items,
                updatedAtMs: rec.updatedAtMs
            )
        }
    }

    private func loadFavoriteRecitersFromEngine() {
        let favs = (try? engine.listFavoriteReciters()) ?? []
        favoriteRecitersOrdered = favs.map(\.reciterId)
        favoriteReciterIds = Set(favoriteRecitersOrdered)
    }

    private func loadLovedTracksFromEngine() {
        let favs = (try? engine.listFavoriteSurahs()) ?? []
        let surahsById = Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0.name) })
        let customById = resolveCustomReciterNamesById()
        let uploadsById = Dictionary(uniqueKeysWithValues: uploads.map { ($0.id, $0) })
        lovedTracks = favs.map { f in
            let reciterId = f.reciterId ?? ""
            let rewayahId = f.rewayatId ?? ""
            let matchedUpload = f.userRecitationId.flatMap { uploadsById[$0] }
            let url: String
            let surahTitle: String
            if let upload = matchedUpload {
                url = localURL(for: upload).absoluteString
                surahTitle = upload.title
            } else {
                url = savedRowRemoteUrl(
                    reciterId: reciterId,
                    rewayatId: rewayahId,
                    surah: f.surahNumber,
                    uploadId: f.userRecitationId
                )
                surahTitle = surahsById[f.surahNumber] ?? "Surah \(f.surahNumber)"
            }
            let reciterName = resolveReciterDisplayName(
                reciterId: reciterId,
                upload: matchedUpload,
                customById: customById
            )
            return LovedTrack(
                surahId: f.surahNumber,
                surahName: surahTitle,
                reciterId: reciterId,
                reciterName: reciterName,
                rewayahId: rewayahId,
                audioUrl: url,
                lovedAtMs: f.createdAtMs,
                userRecitationId: f.userRecitationId
            )
        }
    }

    private func loadListeningHistoryFromEngine() {
        let rows = (try? engine.listListeningHistory(limit: 50)) ?? []
        let surahsById = Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0.name) })
        let customById = resolveCustomReciterNamesById()
        listeningHistory = rows.map { row in
            let surahName = row.surahNumber.flatMap { surahsById[$0] } ?? ""
            let reciterName = resolveReciterDisplayName(
                reciterId: row.reciterId,
                upload: nil,
                customById: customById
            )
            let url: String
            if let surah = row.surahNumber {
                url = (try? engine.buildSurahAudioUrl(reciterId: row.reciterId, rewayahId: row.rewayatId, surah: surah)) ?? ""
            } else {
                url = ""
            }
            return ListeningHistoryEntry(
                id: row.id,
                title: row.titleOverride ?? surahName,
                subtitle: row.artistOverride ?? reciterName,
                reciterId: row.reciterId,
                surahId: row.surahNumber,
                rewayahId: row.rewayatId,
                audioUrl: url,
                timestampMs: row.updatedAtMs
            )
        }
    }

    private func loadCustomRecitersFromEngine() {
        customReciters = (try? engine.listCustomReciters()) ?? []
    }

    private func loadUploadsFromEngine() {
        let rows = (try? engine.listUserUploads()) ?? []
        let customById = Dictionary(uniqueKeysWithValues: customReciters.map { ($0.id, $0.name) })
        let fm = FileManager.default
        uploads = rows.map { row in
            let fileURL = uploadsDirectory.appendingPathComponent(row.localPath)
            let size = ((try? fm.attributesOfItem(atPath: fileURL.path)[.size]) as? UInt64) ?? 0
            let resolvedReciterName: String = {
                let language = engine.currentLanguage()
                if let rid = row.reciterId, !rid.isEmpty,
                   let rec = try? engine.reciter(id: rid)
                {
                    return M5Formatting.reciterDisplayName(rec, engine: engine, language: language)
                }
                if let custom = row.customReciterId, !custom.isEmpty {
                    return customById[custom] ?? custom
                }
                return UserAudioUpload.localizedPersonalRecordingLabel(
                    engine: engine,
                    language: language
                )
            }()
            return UserAudioUpload(
                id: row.id,
                title: Self.uploadTitle(row.title, originalFilename: row.originalFilename),
                reciterName: resolvedReciterName,
                surahId: row.surahNumber,
                startAyah: row.startVerse,
                endAyah: row.endVerse,
                rewayahId: row.rewayah ?? "hafs",
                localFilename: row.localPath,
                fileSizeBytes: size,
                createdAtMs: row.createdAtMs,
                originalFilename: row.originalFilename,
                reciterId: row.reciterId,
                customReciterId: row.customReciterId,
                style: row.style,
                uploadType: row.uploadType,
                category: row.category,
                recordingType: row.recordingType,
                durationMs: row.durationMs,
                isPersonal: row.isPersonal
            )
        }
    }

    /// Cleans up temporary picker/inbox copies (`tmp/` or `Caches/`) after safely copying into `Documents/user-recitations/`.
    private nonisolated static func cleanupTemporaryImportCopyIfSafeOffMain(
        _ sourceURL: URL,
        uploadsDirectory: URL
    ) {
        let fm = FileManager.default
        let stdPath = sourceURL.standardizedFileURL.path
        let tmpPath = fm.temporaryDirectory.standardizedFileURL.path
        let cachesPath = fm.urls(for: .cachesDirectory, in: .userDomainMask).first?.standardizedFileURL.path
        let uploadsPath = uploadsDirectory.standardizedFileURL.path
        guard !stdPath.hasPrefix(uploadsPath) else { return }
        if stdPath.hasPrefix(tmpPath) || (cachesPath.map { stdPath.hasPrefix($0) } ?? false) {
            try? fm.removeItem(at: sourceURL)
        }
    }

    private nonisolated static func probeAudioDurationMsSync(url: URL) -> UInt64? {
        if let file = try? AVAudioFile(forReading: url) {
            let sr = file.processingFormat.sampleRate
            if sr > 0 {
                let secs = Double(file.length) / sr
                if secs.isFinite && secs > 0 {
                    return UInt64((secs * 1000.0).rounded())
                }
            }
        }
        return nil
    }

    private static func parseAnchorVerseKey(_ anchor: String) -> VerseKey? {
        let parts = anchor.split(separator: ":")
        guard parts.count >= 2,
              let s = UInt16(parts[0]),
              let a = UInt16(parts[1])
        else { return nil }
        return VerseKey(surah: s, ayah: a)
    }

    private static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    private static func hexString(_ rgb: UInt32) -> String {
        String(format: "#%06X", rgb & 0x00FF_FFFF)
    }

    public static func parseHex(_ raw: String) -> UInt32? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        return UInt32(cleaned, radix: 16)
    }
}
