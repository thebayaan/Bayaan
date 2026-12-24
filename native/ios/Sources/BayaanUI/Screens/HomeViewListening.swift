import BayaanCoreModels
import Foundation

// MARK: - Continue Listening Shelf (`recentlyPlayedStore.ts`, `resumeRecent.ts`)

/// Rules for the Continue Listening cards and for the queue that a card starts.
enum HomeRecents {
    /// The history holds one row per surah, so many rows can collapse into one card.
    static let historyLimit: UInt32 = 200
    static let maxCards = 10

    /// An upload is its own recitation, whichever reciter it is tagged with.
    static func cardKey(for row: ListeningHistoryRecord) -> String {
        if row.isUserUpload {
            return "upload|\(row.userRecitationId ?? row.id)"
        }
        return "reciter|\(row.reciterId)"
    }

    /// Keeps the newest row of each reciter or upload. `rows` must be newest first.
    static func collapse(_ rows: [ListeningHistoryRecord], limit: Int = maxCards) -> [ListeningHistoryRecord] {
        var seen: Set<String> = []
        return Array(rows.filter { seen.insert(cardKey(for: $0)).inserted }.prefix(limit))
    }

    /// Ids of every row behind the card that shows `rowId`, in the order of `rows`.
    static func rowIds(sharingCardWith rowId: String, in rows: [ListeningHistoryRecord]) -> [String] {
        guard let target = rows.first(where: { $0.id == rowId }) else { return [rowId] }
        let key = cardKey(for: target)
        return rows.filter { cardKey(for: $0) == key }.map(\.id)
    }

    /// The saved rewayah, or the reciter's first one when none was saved. A saved rewayah that the
    /// reciter no longer has gives `nil`, so that no other recitation plays in its place.
    static func stream(rewayatId: String?, in reciter: CatalogReciter) -> CatalogRewayatStream? {
        guard let rewayatId, !rewayatId.isEmpty else { return reciter.rewayat.first }
        return reciter.rewayat.first(where: { $0.id == rewayatId })
    }

    /// Where a card starts. A recitation heard to its end starts again; cards imported from the
    /// React Native app keep that position. A position beyond the duration is not the end: the
    /// saved duration was then a guess that is too short.
    static func resumePositionMs(positionMs: UInt64, durationMs: UInt64) -> UInt64 {
        let isAtEnd = durationMs > 0 && positionMs <= durationMs && durationMs - positionMs <= 3_000
        return isAtEnd ? 0 : positionMs
    }

    /// The whole rewayah from `surahId` onwards, then the surahs before it.
    /// Only the surah itself when the rewayah does not list it.
    static func resumeOrder(
        startingAt surahId: UInt16,
        surahList: [UInt16],
        allSurahs: [SurahMeta]
    ) -> [SurahMeta] {
        let available = Set(surahList)
        let ordered = allSurahs
            .filter { available.isEmpty || available.contains($0.id) }
            .sorted { $0.id < $1.id }
        guard let start = ordered.firstIndex(where: { $0.id == surahId }) else {
            return allSurahs.filter { $0.id == surahId }
        }
        return Array(ordered[start...] + ordered[..<start])
    }

    static func tracks(
        for surahs: [SurahMeta],
        reciter: CatalogReciter,
        stream: CatalogRewayatStream,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> [AudioTrack] {
        let artist = M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
        let rewayahLabel = M5Formatting.localizedRewayahName(
            slug: stream.slug,
            fallback: stream.displayName,
            engine: engine,
            language: language
        )
        return surahs.compactMap { surah -> AudioTrack? in
            guard let url = try? engine.buildSurahAudioUrlFromServer(
                serverUrl: stream.serverUrl,
                rewayatId: stream.id,
                surah: surah.id
            ) else { return nil }
            // A versioned URL replaces an older recording, so an older download must not play.
            let offlineURL = url.contains("?v=")
                ? nil
                : BayaanAudioURLResolver.resolveOfflineSurahURL(
                    surah: surah.id,
                    reciterId: reciter.id,
                    rewayatId: stream.id
                )
            return AudioTrack(
                id: "\(reciter.id)-\(stream.id)-\(surah.id)",
                source: .main,
                title: M5Formatting.surahDisplayName(surah, language: language),
                subtitle: rewayahLabel,
                artist: artist,
                artworkUrl: reciter.imageUrl,
                url: url,
                durationMs: UInt64(surah.versesCount) * 8_000,
                surah: surah.id,
                ayah: 1,
                localPath: offlineURL?.path,
                reciterId: reciter.id,
                rewayahId: stream.id
            )
        }
    }

    /// Plays `surahId` and queues the rest of its rewayah. Does nothing and returns false when the
    /// rewayah or the surah is unknown. `startPositionMs` is where the card says the listener stopped; `nil` lets
    /// the player look up the saved position.
    @MainActor
    @discardableResult
    static func resume(
        surahId: UInt16,
        reciter: CatalogReciter,
        rewayatId: String?,
        startPositionMs: UInt64?,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        language: LanguageCode
    ) -> Bool {
        guard let stream = Self.stream(rewayatId: rewayatId, in: reciter) else { return false }
        let surahs = resumeOrder(
            startingAt: surahId,
            surahList: stream.surahList,
            allSurahs: engine.surahs()
        )
        let queue = tracks(for: surahs, reciter: reciter, stream: stream, engine: engine, language: language)
        guard queue.first?.surah == surahId else { return false }
        player.loadQueue(
            source: .main,
            tracks: queue,
            startIndex: 0,
            autoPlay: true,
            startPositionMs: startPositionMs ?? 0,
            allowAutoResume: startPositionMs == nil
        )
        player.loadLiveTimestamps(
            rewayahId: stream.id,
            surah: surahId,
            reciterRewayahName: stream.displayName.isEmpty ? stream.rawName : stream.displayName
        )
        return true
    }

    /// Not of kind `playbackFailure`: a tap on that one retries whatever is in the queue.
    static func failureNotice(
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
            dedupeKey: "home-resume-failed|\(UUID().uuidString)"
        )
    }
}

// MARK: - Random Recitation (`RandomRecitationHero.tsx`)

enum HomeRandomRecitation {
    /// Says what is about to play and plays it from its beginning, or says that nothing was found.
    @MainActor
    static func play(
        _ tracks: [AudioTrack],
        tapId: String,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        language: LanguageCode
    ) {
        player.postNotice(notice(for: tracks.first, tapId: tapId, engine: engine, language: language))
        guard !tracks.isEmpty else { return }
        player.loadQueue(
            source: .main,
            tracks: tracks,
            startIndex: 0,
            autoPlay: true,
            allowAutoResume: false
        )
    }

    /// `tapId` keeps a repeated message from being taken for the one already shown.
    static func notice(
        for track: AudioTrack?,
        tapId: String,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> AudioNoticeModel {
        guard let track else {
            return AudioNoticeModel(
                kind: .mushafUntrackedSurah,
                preset: .error,
                title: BayaanLocalizedText.t(
                    engine,
                    "home:randomHero.findFailed",
                    language: language,
                    en: "Failed to find random recitations. Please try again.",
                    ar: "تعذّر العثور على تلاوات عشوائية. يُرجى المحاولة مرة أخرى."
                ),
                dedupeKey: "random-recitation-failed|\(tapId)"
            )
        }
        return AudioNoticeModel(
            kind: .mushafUntrackedSurah,
            preset: .done,
            title: BayaanLocalizedText.tWith(
                engine,
                "home:randomHero.playing",
                params: [
                    TranslationParam(key: "surah", value: track.title),
                    TranslationParam(key: "reciter", value: track.artist),
                ],
                language: language,
                en: "Playing \(track.title) by \(track.artist)",
                ar: "تشغيل سورة \(track.title) بصوت \(track.artist)"
            ),
            surah: track.surah,
            dedupeKey: "random-recitation|\(tapId)"
        )
    }
}
