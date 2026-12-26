import BayaanCoreModels
import Foundation

/// Builds the track of an upload from its stored record, for CarPlay and widget commands, which can run
/// before any collection store has loaded (`createUserUploadTrack` in `utils/track.ts`).
@MainActor
struct UploadTrackBuilder {
    let engine: any BayaanEngineProtocol

    /// `nil` when the file is gone.
    func track(for upload: UserUploadRecord) -> AudioTrack? {
        guard let fileURL = BayaanAudioURLResolver.resolveUploadedRecitationURL(localPath: upload.localPath) else {
            return nil
        }
        let artist = artist(of: upload)
        return AudioTrack(
            id: "upload-\(upload.id)",
            source: .main,
            title: title(of: upload),
            subtitle: artist,
            artist: artist,
            artworkUrl: reciter(of: upload)?.imageUrl,
            url: fileURL.absoluteString,
            durationMs: upload.durationMs,
            surah: upload.surahNumber,
            ayah: upload.startVerse,
            localPath: fileURL.path,
            reciterId: upload.reciterId,
            // Without a matching stream the name stays, so the player can still show the rewayah.
            rewayahId: catalogStreamId(of: upload) ?? upload.rewayah
        )
    }

    /// The surah's name for a surah upload, its own title for another kind, else the file name.
    func title(of upload: UserUploadRecord) -> String {
        if upload.uploadType == .surah,
           let surahNumber = upload.surahNumber,
           let surah = try? engine.surah(number: surahNumber)
        {
            return M5Formatting.surahDisplayName(surah, language: engine.currentLanguage())
        }
        if upload.uploadType == .other, let title = upload.title, !title.isEmpty {
            return title
        }
        return (upload.originalFilename as NSString).deletingPathExtension
    }

    func artist(of upload: UserUploadRecord) -> String {
        let language = engine.currentLanguage()
        if let reciter = reciter(of: upload) {
            return M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
        }
        if let customId = upload.customReciterId,
           let custom = ((try? engine.listCustomReciters()) ?? []).first(where: { $0.id == customId })
        {
            return custom.name
        }
        return UserAudioUpload.localizedPersonalRecordingLabel(engine: engine, language: language)
    }

    private func reciter(of upload: UserUploadRecord) -> CatalogReciter? {
        upload.reciterId.flatMap { try? engine.reciter(id: $0) }
    }

    /// Uploads store their rewayah by name, but timings are keyed by the reciter's stream id.
    private func catalogStreamId(of upload: UserUploadRecord) -> String? {
        guard let rewayah = upload.rewayah, let reciter = reciter(of: upload) else { return nil }
        let style = upload.style ?? ""
        let streams = reciter.rewayat.filter {
            style.isEmpty || $0.rawStyle.caseInsensitiveCompare(style) == .orderedSame
        }
        return (streams.first { $0.rawName == rewayah } ?? streams.first { $0.slug == rewayah })?.id
    }
}
