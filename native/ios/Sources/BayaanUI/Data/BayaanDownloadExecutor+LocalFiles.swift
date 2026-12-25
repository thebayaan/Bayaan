import BayaanCoreModels
import Foundation

/// Finds the downloaded file of a recitation, by the same rules as playback.
extension BayaanDownloadExecutor {
    /// The stream a download of `rewayatId` fetches: that rewayah, or without one the reciter's first
    /// that has the surah. `nil` when the reciter no longer has the rewayah.
    nonisolated static func stream(
        in reciter: CatalogReciter,
        rewayatId: String,
        surah: UInt16
    ) -> CatalogRewayatStream? {
        if !rewayatId.isEmpty {
            return reciter.rewayat.first { $0.id == rewayatId || $0.slug == rewayatId }
        }
        return reciter.rewayat.first { $0.surahList.isEmpty || $0.surahList.contains(surah) }
            ?? reciter.rewayat.first
    }

    nonisolated static func trimmedRewayatId(_ rewayatId: String?) -> String {
        rewayatId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// The downloaded MP3 of a recitation, or `nil` when it is not on disk
    /// (`utils/audioUtils.ts` `findDownloadForPlayback`).
    ///
    /// Goes by the download records first: files from the old app can have no rewayah in their name, or
    /// the id of a reciter who was merged into another since. A download without a rewayah counts only
    /// for the reciter's first catalogue rewayah.
    public func localSurahAudioURLIfDownloaded(reciterId: String, rewayatId: String?, surah: UInt16) -> URL? {
        localSurahAudioURL(
            surah,
            reciterId: reciterId,
            rewayatId: rewayatId,
            reciter: try? engine.reciter(id: reciterId)
        )
    }

    /// The surahs of one rewayah that are on disk, by the same rules.
    public func downloadedSurahIds(reciterId: String, rewayatId: String?) -> Set<UInt16> {
        let reciter = try? engine.reciter(id: reciterId)
        return Set((UInt16(1) ... 114).filter { surah in
            localSurahAudioURL(surah, reciterId: reciterId, rewayatId: rewayatId, reciter: reciter) != nil
        })
    }

    private func localSurahAudioURL(
        _ surah: UInt16,
        reciterId: String,
        rewayatId: String?,
        reciter: CatalogReciter?
    ) -> URL? {
        let asked = Self.trimmedRewayatId(rewayatId)
        let wanted = reciter.flatMap { Self.stream(in: $0, rewayatId: asked, surah: surah)?.id } ?? asked
        let unkeyedRewayatId = reciter?.rewayat.first?.id
        var reciterIds = [reciterId]
        if let currentId = reciter?.id, currentId != reciterId {
            reciterIds.append(currentId)
        }

        let records = downloadRecords(forSurah: surah).filter { reciterIds.contains($0.reciterId) }
        let exact = records.filter { $0.rewayatId == wanted || $0.rewayatId == asked }
        let unkeyed = wanted == unkeyedRewayatId ? records.filter { $0.rewayatId.isEmpty } : []
        for record in exact + unkeyed {
            // A record imported from the old app can have no path, which would name `Documents` itself.
            let fileName = (record.localPath as NSString).lastPathComponent
            guard !fileName.isEmpty else { continue }
            let fileURL = documentsDirectory.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                return fileURL
            }
        }

        for id in reciterIds {
            if let fileURL = BayaanAudioURLResolver.resolveOfflineSurahURL(
                surah: surah,
                reciterId: id,
                rewayatId: wanted,
                unkeyedRewayatId: unkeyedRewayatId,
                documentsDirectory: documentsDirectory
            ) {
                return fileURL
            }
        }
        return nil
    }

    /// The records were changed by something else than a finished download: an import can rename reciters.
    func forgetDownloadRecords() {
        downloadRecordsBySurah = nil
    }

    /// Lists call the lookup for each row, so the records are read once and again after each finished
    /// download. A record deleted meanwhile does no harm, because its file is gone too.
    private func downloadRecords(forSurah surah: UInt16) -> [DownloadedSurahModel] {
        if let cached = downloadRecordsBySurah {
            return cached[surah] ?? []
        }
        guard let records = try? engine.listDownloadedSurahs() else { return [] }
        let bySurah = Dictionary(grouping: records, by: \.surahNumber)
        downloadRecordsBySurah = bySurah
        return bySurah[surah] ?? []
    }
}
