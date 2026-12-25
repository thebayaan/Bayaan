import AVFoundation
import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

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
    public internal(set) var highlights: [AnnotatedHighlightModel] = []
    public private(set) var notes: [MultiVerseNoteModel] = []
    public private(set) var collectionCounts: CollectionCountsModel = CollectionCountsModel()
    public private(set) var playlists: [UserPlaylist] = []
    public private(set) var systemPlaylists: [SystemPlaylistLocalizedMetaModel] = []
    public private(set) var lovedTracks: [LovedTrack] = []
    public private(set) var favoriteReciterIds: Set<String> = []
    /// The same reciters, oldest favorite first.
    public private(set) var favoriteRecitersOrdered: [String] = []
    public internal(set) var listeningHistory: [ListeningHistoryEntry] = []
    public private(set) var customReciters: [CustomReciterRecord] = []
    public private(set) var uploads: [UserAudioUpload] = []
    public private(set) var downloadedSurahs: [DownloadedSurahModel] = []
    public private(set) var groupedDownloads: [DownloadsListRowModel] = []
    public internal(set) var recentSearches: [String] = []
    public internal(set) var savedAdhkarIds: Set<String> = []
    public internal(set) var adhkarDailySummary: AdhkarDailySummaryModel?

    /// Populated when an imported audio file exceeds 100 MB (warns without blocking).
    public var largeFileWarningFilename: String?
    /// Populated when a single audio file arrives via iOS ShareExtension handoff.
    public var pendingShareExtensionAction: ShareExtensionPostImportActionModel = .none

    let searchScope = "quran"
    /// The upload whose size set `largeFileWarningFilename`, so deleting it clears the warning.
    var largeFileWarningUploadId: String?
    /// The latest share pickup. A pickup that arrives meanwhile waits for it, so no share is dropped.
    @ObservationIgnored var shareImportTask: Task<ShareExtensionPostImportActionModel, Never>?
    /// The orphan sweep must not touch a file that is copied but not in `user_uploads` yet.
    @ObservationIgnored var audioImportsInFlight = 0
    @ObservationIgnored var audioImportsStarted = 0

    let savedDownloads = SavedDownloads()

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
    func loadBookmarksFromEngine() {
        guard let rows = try? engine.listFlatBookmarks() else { return }
        flatBookmarks = rows
        bookmarks = engine.listBookmarks()
    }

    /// Keeps the rows on screen when the read fails, like `loadBookmarksFromEngine()`.
    func loadNotesFromEngine() {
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

    // MARK: - Private Rust Loaders

    func resolveCustomReciterNamesById() -> [String: String] {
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
        return Self.absentReciterName(id: reciterId, engine: engine, language: language)
    }

    /// The name of a reciter who left the catalogue, never the id.
    static func absentReciterName(id: String, engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
        id.isEmpty ? "" : DownloadRowText.reciterName(id: id, engine: engine, language: language)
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

    func loadPlaylistsFromEngine() {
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

    func loadFavoriteRecitersFromEngine() {
        let favs = (try? engine.listFavoriteReciters()) ?? []
        favoriteRecitersOrdered = favs.map(\.reciterId)
        favoriteReciterIds = Set(favoriteRecitersOrdered)
    }

    func loadLovedTracksFromEngine() {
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

    func loadListeningHistoryFromEngine() {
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

    func loadCustomRecitersFromEngine() {
        customReciters = (try? engine.listCustomReciters()) ?? []
    }

    func loadUploadsFromEngine() {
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

    static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    public static func parseHex(_ raw: String) -> UInt32? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        return UInt32(cleaned, radix: 16)
    }
}
