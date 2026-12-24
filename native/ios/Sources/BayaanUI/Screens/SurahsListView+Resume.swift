import BayaanCoreModels
import Foundation

// MARK: - iPad Continue Listening Hero (`ContinueListeningHero.tsx`)

/// Picks the recitation on the hero and says how a tap on it behaves.
/// The queue itself is built by `HomeRecents`, as for the Home shelf.
enum SurahsListeningHero {
    struct Item: Equatable {
        let record: ListeningHistoryRecord
        let reciter: CatalogReciter
    }

    /// The newest row that can still be played from here. `rows` must be newest first.
    /// Uploads are left out: they resume from the Home shelf.
    static func newestResumable(
        in rows: [ListeningHistoryRecord],
        reciter: (String) -> CatalogReciter?
    ) -> Item? {
        for row in rows where !row.isUserUpload && !row.reciterId.isEmpty {
            guard let surah = row.surahNumber, (1...114).contains(surah),
                  let match = reciter(row.reciterId),
                  HomeRecents.stream(rewayatId: row.rewayatId, in: match) != nil
            else { continue }
            return Item(record: row, reciter: match)
        }
        return nil
    }

    /// Whether the main player already holds this recitation. The Mushaf player has its own track
    /// for the same surah, which this card must not pause.
    static func isCurrent(_ record: ListeningHistoryRecord, track: AudioTrack?) -> Bool {
        guard let track, track.source == .main, !record.isUserUpload,
              let surah = record.surahNumber, track.surah == surah,
              track.reciterId == record.reciterId
        else { return false }
        guard let saved = record.rewayatId, !saved.isEmpty,
              let playing = track.rewayahId, !playing.isEmpty
        else { return true }
        return saved == playing
    }

    static func progressFraction(positionMs: UInt64, durationMs: UInt64) -> Double {
        guard durationMs > 0 else { return 0 }
        return min(1, Double(positionMs) / Double(durationMs))
    }

    /// Resumes at the position saved now, not the one read when the card was drawn.
    @MainActor
    static func resume(
        _ record: ListeningHistoryRecord,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        language: LanguageCode
    ) {
        let rows = (try? engine.listListeningHistory(limit: HomeRecents.historyLimit)) ?? []
        let fresh = rows.first(where: { $0.id == record.id }) ?? record
        guard let item = newestResumable(in: [fresh], reciter: { try? engine.reciter(id: $0) }),
              let surah = item.record.surahNumber
        else {
            player.postNotice(failureNotice(engine: engine, language: language))
            return
        }
        HomeRecents.resume(
            surahId: surah,
            reciter: item.reciter,
            rewayatId: item.record.rewayatId,
            startPositionMs: HomeRecents.resumePositionMs(
                positionMs: item.record.positionMs,
                durationMs: item.record.durationMs
            ),
            engine: engine,
            player: player,
            language: language
        )
    }

    /// Not of kind `playbackFailure`: a tap on that one retries whatever is in the queue.
    private static func failureNotice(
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> AudioNoticeModel {
        AudioNoticeModel(
            kind: .mushafUntrackedSurah,
            preset: .error,
            title: BayaanLocalizedText.t(
                engine,
                "player:playback.failedTitle",
                language: language,
                en: "Couldn't play this recitation",
                ar: "تعذّر تشغيل هذه التلاوة"
            ),
            dedupeKey: "surahs-resume-failed|\(UUID().uuidString)"
        )
    }
}
