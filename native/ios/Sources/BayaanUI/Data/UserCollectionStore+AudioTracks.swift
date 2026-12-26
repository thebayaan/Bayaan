import AVFoundation
import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

extension UserCollectionStore {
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

    /// The surah and reciter that a saved row shows. Edit Details can change those of an upload, and the row
    /// keeps the ones it was saved with, which still find and remove it. Surah 0 is an upload without one.
    func shownIds(surahId: UInt16, reciterId: String, uploadId: String?) -> (surahId: UInt16, reciterId: String) {
        guard let uploadId, let upload = uploads.first(where: { $0.id == uploadId }) else { return (surahId, reciterId) }
        return (upload.uploadType == .surah ? upload.surahId ?? 0 : 0, upload.reciterId ?? "")
    }

    static func uploadTitle(_ title: String?, originalFilename: String) -> String {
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

    /// `track` as its recording is tagged now. The queue keeps the surah, title and reciter that an own recording
    /// had when it was queued; Edit Details can change them. Other tracks, and a recording that is not in the
    /// store, stay as they are.
    func shownTrack(_ track: AudioTrack) -> AudioTrack {
        let prefix = "upload-"
        guard track.id.hasPrefix(prefix), track.source != .adhkar,
              let upload = uploads.first(where: { $0.id == track.id.dropFirst(prefix.count) })
        else { return track }
        let current = audioTrack(for: upload)
        return AudioTrack(
            id: track.id,
            source: track.source,
            title: current.title,
            subtitle: current.subtitle,
            artist: current.artist,
            artworkUrl: current.reciterId == track.reciterId ? track.artworkUrl : nil,
            url: track.url,
            durationMs: track.durationMs,
            surah: upload.uploadType == .other ? nil : current.surah,
            ayah: track.ayah,
            localPath: track.localPath,
            reciterId: current.reciterId,
            rewayahId: current.rewayahId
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
            ?? Self.absentReciterName(id: reciterId, engine: engine, language: language)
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
}
