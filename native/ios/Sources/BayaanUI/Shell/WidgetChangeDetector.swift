import BayaanCoreModels

// MARK: - Widget Change Detection

/// Which widgets show something new, as `widgetKinds.ts` and `contentKinds.ts` decide it. The
/// widgets animate the playing position themselves, so neither it nor `generatedAt` counts as a
/// change. A missing previous document changes every widget.
enum WidgetChangeDetector {
    /// Seconds a playing track's start may drift before it counts as a seek (`SEEK_TOLERANCE_SEC`).
    static let seekToleranceSec: Double = 2
    /// Rust rebuilds the end of the sleep timer from the time that is left, so it moves slightly.
    static let sleepTimerToleranceMs: Int64 = 5_000

    private static let everyKind = Set(WidgetKindModel.allCases)

    private struct PlayingKey: Equatable {
        let surahId: UInt16
        let reciterId: String
        let isPlaying: Bool

        init(_ nowPlaying: WidgetNowPlayingModel) {
            surahId = nowPlaying.track.surahId
            reciterId = nowPlaying.track.reciterId
            isPlaying = nowPlaying.isPlaying
        }
    }

    static func changedKinds(
        from previous: WidgetSnapshotDocumentModel?,
        to next: WidgetSnapshotDocumentModel
    ) -> Set<WidgetKindModel> {
        guard let previous, previous.theme == next.theme else { return everyKind }
        let playingChanged = previous.nowPlaying.map(PlayingKey.init) != next.nowPlaying.map(PlayingKey.init)
        let reciterChanged = previous.defaultReciter != next.defaultReciter
        let recentChanged = previous.recent != next.recent
        let adhkarChanged = previous.adhkar != next.adhkar
        let listeningChanged = recentChanged || reciterChanged
            || previous.upNext != next.upNext
            || nowPlayingChanged(from: previous, to: next)

        var kinds: Set<WidgetKindModel> = []
        if listeningChanged { kinds.formUnion([.continueListening, .bayaanNow]) }
        if adhkarChanged { kinds.formUnion([.adhkar, .bayaanNow]) }
        if playingChanged { kinds.formUnion([.ayahOfTheDay, .libraryShelf, .reciterSpotlight]) }
        if playingChanged || reciterChanged { kinds.formUnion([.quickSurah, .pinnedReciter, .bedtime]) }
        if playingChanged || reciterChanged || recentChanged { kinds.insert(.recentlyPlayed) }
        if previous.reciterRecents != next.reciterRecents { kinds.insert(.pinnedReciter) }
        if previous.lastRead != next.lastRead { kinds.insert(.continueReading) }
        if previous.tasbeeh != next.tasbeeh { kinds.insert(.tasbeeh) }
        return kinds
    }

    static func changedKinds(
        from previous: WidgetContentDocumentModel?,
        to next: WidgetContentDocumentModel
    ) -> Set<WidgetKindModel> {
        guard let previous else { return everyKind }
        var kinds: Set<WidgetKindModel> = []
        if previous.downloads != next.downloads
            || previous.downloadCount != next.downloadCount
            || previous.playlists != next.playlists
        {
            kinds.insert(.libraryShelf)
        }
        if previous.spotlight != next.spotlight { kinds.insert(.reciterSpotlight) }
        if sleepTimerChanged(from: previous.sleepTimerEndsAt, to: next.sleepTimerEndsAt) {
            kinds.formUnion([.bedtime, .bayaanNow])
        }
        return kinds
    }

    static func changedKinds(
        from previous: WidgetCatalogDocumentModel?,
        to next: WidgetCatalogDocumentModel
    ) -> Set<WidgetKindModel> {
        guard let previous else { return everyKind }
        return previous == next ? [] : [.quickSurah, .pinnedReciter, .tasbeeh]
    }

    /// The previous document is the last written one, so small drifts add up.
    private static func nowPlayingChanged(
        from previous: WidgetSnapshotDocumentModel,
        to next: WidgetSnapshotDocumentModel
    ) -> Bool {
        guard let old = previous.nowPlaying, let new = next.nowPlaying else {
            return previous.nowPlaying != next.nowPlaying
        }
        guard old.track == new.track,
              old.isPlaying == new.isPlaying,
              old.rate == new.rate,
              old.durationSec.rounded() == new.durationSec.rounded()
        else { return true }
        guard new.isPlaying else {
            return old.positionSec.rounded() != new.positionSec.rounded()
        }
        let drift = trackStartSec(old, at: previous.generatedAt) - trackStartSec(new, at: next.generatedAt)
        return abs(drift) > seekToleranceSec
    }

    private static func trackStartSec(_ nowPlaying: WidgetNowPlayingModel, at generatedAt: Int64) -> Double {
        let rate = nowPlaying.rate > 0 && nowPlaying.rate.isFinite ? nowPlaying.rate : 1
        return Double(generatedAt) / 1000.0 - nowPlaying.positionSec / rate
    }

    private static func sleepTimerChanged(from previous: Int64?, to next: Int64?) -> Bool {
        guard let previous, let next else { return previous != next }
        return abs(previous - next) > sleepTimerToleranceMs
    }
}
