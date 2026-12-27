import BayaanCoreModels
import Foundation

/// Feeds `PlaybackAnalyticsTracker` from a `BayaanAudioPlayer`. Only the main recitation player sends
/// listening events: uploads, Mushaf verses and adhkar send none.
@MainActor
final class PlayerListeningAnalytics {
    private var tracker = PlaybackAnalyticsTracker()
    private var lastTrack: PlaybackAnalyticsTracker.Track?

    /// After every state change, and on the backend's position and ready reports.
    func playerChanged(_ player: BayaanAudioPlayer, loadedDurationMs: UInt64? = nil) {
        guard !player.isReadOnlyPreview else { return }
        if let loadedDurationMs, let item = player.loadedPrimary, item.source == .main {
            tracker.loaded(trackId: item.trackId, durationMs: Int(loadedDurationMs))
        }
        let nowMs = player.clockMsProvider()
        let state = player.discretePlaybackState
        guard !player.readerOwnsPlayback, state.activeSource == nil || state.activeSource == .main else {
            BayaanAnalytics.track(tracker.otherSourceTookOver(nowMs: nowMs))
            return
        }
        let phase: PlaybackAnalyticsTracker.Phase = switch state.status {
        case .playing: player.isBuffering ? .waiting : .playing
        case .loading, .buffering: .waiting
        case .paused: .paused
        case .ended: .ended
        case .idle, .error: .failed
        }
        let track = state.currentTrack.map { listenTrack($0, player: player) }
        let events = tracker.update(
            track: track,
            phase: phase,
            positionMs: positionMs(of: player),
            nowMs: nowMs
        )
        BayaanAnalytics.track(events)
        // Listened today, whether or not analytics may be sent.
        if events.contains(where: { $0.name == "meaningful_listen" }) {
            BayaanReminders.current?.noteActivity()
        }
    }

    /// The loaded track played to its end. Call before the engine moves the queue.
    func itemFinished(_ player: BayaanAudioPlayer) {
        guard !player.isReadOnlyPreview, ownsPlayback(player) else { return }
        BayaanAnalytics.track(tracker.completed(nowMs: player.clockMsProvider()))
    }

    /// Call with each command before it runs.
    func willDispatch(_ command: PlayerCommand, on player: BayaanAudioPlayer) {
        guard !player.isReadOnlyPreview else { return }
        switch command {
        case let .setRate(rate):
            // The reader has its own speed, and neither a restore nor a re-applied speed is a change.
            guard !player.readerOwnsPlayback, !player.suppressLockScreenForSilentRestore else { return }
            let newRate = BayaanPlaybackConstants.clampedRate(rate)
            // Not the saved preference: `setPlaybackRate` writes it before the command.
            let oldRate = player.currentPlaybackRate
            if abs(newRate - oldRate) > 0.001 {
                BayaanAnalytics.track(.rateChanged(from: oldRate, to: newRate))
            }
        case let .seekTo(positionMs):
            guard !player.isSeekingToStartVerse, ownsPlayback(player),
                  let listen = player.discretePlaybackState.currentTrack.flatMap({ listenTrack($0, player: player).listen })
            else { return }
            BayaanAnalytics.track(.playbackSeeked(
                surahId: listen.surahId,
                fromMs: self.positionMs(of: player),
                toMs: Int(positionMs)
            ))
        case .skipNext:
            // At the end of a queue that does not repeat, the audio plays on.
            guard ownsPlayback(player),
                  player.currentQueueIndex + 1 < player.currentQueueLen || player.currentRepeatMode == .all
            else { return }
            skipped(.next, player)
        case .skipPrevious:
            guard ownsPlayback(player) else { return }
            skipped(.prev, player)
        default:
            break
        }
    }

    private func skipped(_ direction: BayaanAnalyticsEvent.SkipDirection, _ player: BayaanAudioPlayer) {
        BayaanAnalytics.track(tracker.skipped(
            direction,
            positionMs: positionMs(of: player),
            nowMs: player.clockMsProvider()
        ))
    }

    private func ownsPlayback(_ player: BayaanAudioPlayer) -> Bool {
        player.isMainPlayerActive && !player.readerOwnsPlayback
    }

    /// Rust's position: when a track restarts, the backend still reports the old one at the state change.
    private func positionMs(of player: BayaanAudioPlayer) -> Int {
        Int(player.livePositionMs)
    }

    private func listenTrack(_ track: AudioTrack, player: BayaanAudioPlayer) -> PlaybackAnalyticsTracker.Track {
        if let lastTrack, lastTrack.id == track.id { return lastTrack }
        let isUpload = track.id.hasPrefix("upload-") || track.url.contains("/user-recitations/")
        var listen: PlaybackAnalyticsTracker.Listen?
        if !isUpload, track.source == .main, let surah = track.surah, (1...114).contains(surah) {
            let reciterId = track.reciterId ?? ""
            listen = PlaybackAnalyticsTracker.Listen(
                surahId: Int(surah),
                reciterId: reciterId,
                // The catalogue's English name: events name a reciter alike in every app language.
                reciterName: (try? player.engine.reciter(id: reciterId))?.name ?? "",
                rewayahId: track.rewayahId ?? ""
            )
        }
        let result = PlaybackAnalyticsTracker.Track(id: track.id, listen: listen)
        lastTrack = result
        return result
    }
}
