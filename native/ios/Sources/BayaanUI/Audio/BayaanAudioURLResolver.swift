import BayaanCoreModels
import Foundation

// MARK: - Deterministic Audio URL Resolver (Streams, Offline MP3s, Uploads, Bundled Adhkar)

/// Pure local-first URL resolver for all Bayaan playback sources:
/// 1. User uploaded recitations (`Documents/user-recitations/<relativePath>`)
/// 2. Offline downloaded surahs (`Documents/{padded3}_{reciterId}[_{rewayatId}].mp3`, bypassed when the Mushaf's stream has `?v=`)
/// 3. Bundled Adhkar MP3s (`bayaan_data/audio/adhkar/<filename>.mp3`)
/// 4. Remote CDN/stream URLs (`https://...`)
public enum BayaanAudioURLResolver {
    public static func defaultDocumentsDirectory() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    public static func defaultBundledDataRoots() -> [URL] {
        let fm = FileManager.default
        var roots: [URL] = []
        if let bundleRes = Bundle.main.resourceURL?.appendingPathComponent("bayaan_data", isDirectory: true),
           fm.fileExists(atPath: bundleRes.path) {
            roots.append(bundleRes)
        }
        if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let extracted = appSupport
                .appendingPathComponent("Bayaan", isDirectory: true)
                .appendingPathComponent("bayaan_data", isDirectory: true)
            if fm.fileExists(atPath: extracted.path) {
                roots.append(extracted)
            }
        }
        return roots
    }

    /// Resolves an uploaded recitation file inside `Documents/user-recitations/`.
    /// Safely re-anchors stale absolute paths if the iOS app container UUID rotated across updates.
    public static func resolveUploadedRecitationURL(
        localPath: String,
        documentsDirectory: URL = defaultDocumentsDirectory()
    ) -> URL? {
        let trimmed = localPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fm = FileManager.default

        if trimmed.hasPrefix("file://"), let fileURL = URL(string: trimmed), fm.fileExists(atPath: fileURL.path) {
            return fileURL
        }
        if trimmed.hasPrefix("/"), fm.fileExists(atPath: trimmed) {
            return URL(fileURLWithPath: trimmed)
        }

        // Re-anchor moved iOS container paths containing `user-recitations/`
        if let range = trimmed.range(of: "user-recitations/") {
            let tail = String(trimmed[range.upperBound...])
            let anchored = documentsDirectory
                .appendingPathComponent("user-recitations", isDirectory: true)
                .appendingPathComponent(tail)
            if fm.fileExists(atPath: anchored.path) {
                return anchored
            }
        }

        let directUnderUploads = documentsDirectory
            .appendingPathComponent("user-recitations", isDirectory: true)
            .appendingPathComponent(trimmed)
        if fm.fileExists(atPath: directUnderUploads.path) {
            return directUnderUploads
        }

        let directUnderDocs = documentsDirectory.appendingPathComponent(trimmed)
        if fm.fileExists(atPath: directUnderDocs.path) {
            return directUnderDocs
        }
        return nil
    }

    /// Resolves an offline downloaded surah MP3 (`Documents/{padded3}_{reciterId}[_{rewayatId}].mp3`).
    ///
    /// A file without a rewayah in its name holds the reciter's first catalogue rewayah, passed as
    /// `unkeyedRewayatId`. It never stands in for another rewayah, nor for a requested one when
    /// `unkeyedRewayatId` is unknown (`utils/audioUtils.ts` `findDownloadForPlayback`).
    public static func resolveOfflineSurahURL(
        surah: UInt16,
        reciterId: String,
        rewayatId: String? = nil,
        unkeyedRewayatId: String? = nil,
        documentsDirectory: URL = defaultDocumentsDirectory()
    ) -> URL? {
        guard (1...114).contains(surah), !reciterId.isEmpty else { return nil }
        let fm = FileManager.default
        let padded = String(format: "%03d", surah)

        if let rewayatId, !rewayatId.isEmpty {
            let withRewayat = documentsDirectory.appendingPathComponent("\(padded)_\(reciterId)_\(rewayatId).mp3")
            if fm.fileExists(atPath: withRewayat.path) {
                return withRewayat
            }
            guard rewayatId == unkeyedRewayatId else { return nil }
        }
        let plain = documentsDirectory.appendingPathComponent("\(padded)_\(reciterId).mp3")
        if fm.fileExists(atPath: plain.path) {
            return plain
        }
        return nil
    }

    /// Resolves a bundled Adhkar MP3 (`bayaan_data/audio/adhkar/<filename>.mp3`).
    public static func resolveBundledAdhkarURL(
        audioFileOrURL: String,
        bundledDataRoots: [URL] = defaultBundledDataRoots()
    ) -> URL? {
        let trimmed = audioFileOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fm = FileManager.default

        if trimmed.hasPrefix("file://"), let fileURL = URL(string: trimmed), fm.fileExists(atPath: fileURL.path) {
            return fileURL
        }
        if trimmed.hasPrefix("/"), fm.fileExists(atPath: trimmed) {
            return URL(fileURLWithPath: trimmed)
        }

        let candidateName: String
        if let parsed = URL(string: trimmed), !parsed.lastPathComponent.isEmpty {
            candidateName = parsed.lastPathComponent
        } else {
            candidateName = (trimmed as NSString).lastPathComponent
        }
        guard !candidateName.isEmpty else { return nil }
        let filename = candidateName.lowercased().hasSuffix(".mp3") ? candidateName : "\(candidateName).mp3"

        for root in bundledDataRoots {
            let candidate = root
                .appendingPathComponent("audio", isDirectory: true)
                .appendingPathComponent("adhkar", isDirectory: true)
                .appendingPathComponent(filename)
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        if let bundleURL = Bundle.main.url(forResource: (filename as NSString).deletingPathExtension, withExtension: "mp3", subdirectory: "bayaan_data/audio/adhkar")
            ?? Bundle.main.url(forResource: (filename as NSString).deletingPathExtension, withExtension: "mp3", subdirectory: "audio/adhkar")
        {
            return bundleURL
        }
        return nil
    }

    /// Resolves the best playable `URL` for an `AudioTrack`, enforcing `audio_contract_reference.json`:
    /// - Uploads resolve via `Documents/user-recitations/`
    /// - Adhkar prefers bundled `bayaan_data/audio/adhkar/*.mp3`
    /// - Catalog surahs prefer offline `Documents/{padded3}_{reciterId}[_{rewayatId}].mp3`. Only the Mushaf
    ///   streams an address with `?v=`: that recording was replaced, and an older download may hold the
    ///   one that the verse timings no longer fit (`mushafAudioUtils.ts`).
    public static func resolvePlayableURL(
        for track: AudioTrack,
        unkeyedRewayatId: String? = nil,
        recordedDownload: URL? = nil,
        catalogueStream: () -> URL? = { nil },
        documentsDirectory: URL = defaultDocumentsDirectory(),
        bundledDataRoots: [URL] = defaultBundledDataRoots()
    ) -> URL? {
        let address = track.url.hasPrefix("http")
            ? currentVersion(of: track.url, catalogue: catalogueStream())
            : track.url
        let mustStream = track.source == .mushaf && (address.contains("?v=") || address.contains("&v="))

        // 1. Explicit localPath (uploads or pre-resolved local downloads)
        if let localPath = track.localPath, !localPath.isEmpty, !mustStream,
           !isUnkeyedDownloadOfOtherRewayah(localPath, track: track, unkeyedRewayatId: unkeyedRewayatId) {
            if let resolved = resolveUploadedRecitationURL(localPath: localPath, documentsDirectory: documentsDirectory) {
                return resolved
            }
        }

        // 2. Bundled Adhkar audio
        if track.source == .adhkar {
            if let bundled = resolveBundledAdhkarURL(audioFileOrURL: track.url, bundledDataRoots: bundledDataRoots) {
                return bundled
            }
        }

        // 3. Offline downloaded catalog surah MP3. An
        //    upload whose file is gone must not play the catalogue recording under its title.
        if !mustStream,
           !track.id.hasPrefix("upload-"),
           let surah = track.surah,
           let reciterId = track.reciterId,
           let offline = recordedDownload ?? resolveOfflineSurahURL(
               surah: surah,
               reciterId: reciterId,
               rewayatId: track.rewayahId,
               unkeyedRewayatId: unkeyedRewayatId,
               documentsDirectory: documentsDirectory
           ) {
            return offline
        }

        // 4. Local file URL / relative upload path / remote stream URL. A download's address is its file,
        //    so the same two checks apply to it: another rewayah's file, or one removed since it was queued.
        if isUnkeyedDownloadOfOtherRewayah(track.url, track: track, unkeyedRewayatId: unkeyedRewayatId) {
            return catalogueStream()
        }
        if let upload = resolveUploadedRecitationURL(localPath: track.url, documentsDirectory: documentsDirectory) {
            return upload
        }
        let own = address.hasPrefix("/") ? URL(fileURLWithPath: address) : URL(string: address)
        let isGone = own.map {
            $0.scheme == nil || ($0.isFileURL && !FileManager.default.fileExists(atPath: $0.path))
        } ?? true
        return isGone ? catalogueStream() ?? own : own
    }

    /// A saved queue keeps the address it was built with, and the file behind it can have been replaced
    /// since, which only shows as a new `?v=` (`trackUrl.ts`). Another path is another recording.
    private static func currentVersion(of saved: String, catalogue: URL?) -> String {
        func file(_ address: String) -> Substring { address.prefix { $0 != "?" } }
        guard let current = catalogue?.absoluteString, file(current) == file(saved) else { return saved }
        return current
    }

    /// The address the catalogue gives a Quran track now.
    public static func catalogueStreamURL(for track: AudioTrack, engine: any BayaanEngineProtocol) -> URL? {
        guard track.source == .main,
              !track.id.hasPrefix("upload-"),
              let surah = track.surah,
              let reciterId = track.reciterId, !reciterId.isEmpty,
              let reciter = try? engine.reciter(id: reciterId),
              let stream = BayaanDownloadExecutor.stream(
                  in: reciter,
                  rewayatId: BayaanDownloadExecutor.trimmedRewayatId(track.rewayahId),
                  surah: surah
              ),
              let remote = try? engine.buildSurahAudioUrlFromServer(
                  serverUrl: stream.serverUrl, rewayatId: stream.id, surah: surah
              )
        else { return nil }
        return URL(string: remote)
    }

    /// Saved sessions can still carry the path of another rewayah's download.
    private static func isUnkeyedDownloadOfOtherRewayah(
        _ localPath: String,
        track: AudioTrack,
        unkeyedRewayatId: String?
    ) -> Bool {
        guard let unkeyedRewayatId,
              let surah = track.surah,
              let reciterId = track.reciterId,
              let rewayahId = track.rewayahId,
              !rewayahId.isEmpty,
              rewayahId != unkeyedRewayatId
        else { return false }
        let unkeyedName = "\(String(format: "%03d", surah))_\(reciterId).mp3"
        return (localPath as NSString).lastPathComponent == unkeyedName
    }
}
