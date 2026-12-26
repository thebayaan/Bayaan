import Foundation

/// Turns the main player's state and commands into listening events: `services/analytics/ListenSession.ts`,
/// `MeaningfulListenTracker.ts` and their feed in `ExpoAudioProvider.tsx`.
///
/// A session runs from the start of a track to its completion, a skip, or a replacement. Its listened time
/// only goes into the events: the session and history totals are `ListenClock`'s.
struct PlaybackAnalyticsTracker: Sendable {
    /// What an event says about the recitation.
    struct Listen: Equatable, Sendable {
        let surahId: Int
        let reciterId: String
        let reciterName: String
        let rewayahId: String
    }

    struct Track: Equatable, Sendable {
        let id: String
        /// `nil` for audio that sends nothing, such as an upload.
        let listen: Listen?
    }

    enum Phase: Equatable, Sendable {
        case playing
        /// Loading or stalled: not listened time, and not the listener's pause.
        case waiting
        case paused
        /// The queue finished: the stop is not a pause.
        case ended
        /// A source that failed or is not loaded stopped by itself.
        case failed
    }

    /// A stop this close to the end of the track is the track end, not a pause.
    static let trackEndWindowMs = 2_000
    static let meaningfulListenCapMs = 30_000.0

    private var trackId: String?
    /// The length the loaded file reported, never the catalogue's guess.
    private var loadedDuration: (trackId: String, ms: Int)?
    private var session: Listen?
    private var segmentStartedMs: Int64?
    private var listenedMs = 0
    /// A playback_paused went out, so the next play is a resume.
    private var paused = false
    private var nextIsAutoplay = false
    private var meaningfulThresholdMs = 0.0
    private var meaningfulSent = false
    private var lastPositionMs = 0

    var isOpen: Bool { session != nil }

    mutating func loaded(trackId: String, durationMs: Int) {
        if durationMs > 0 {
            loadedDuration = (trackId, durationMs)
        }
    }

    mutating func update(track: Track?, phase: Phase, positionMs: Int, nowMs: Int64) -> [BayaanAnalyticsEvent] {
        if track?.id != trackId {
            // A new queue took over, unless a skip or a completion ended the session.
            end(nowMs: nowMs)
            trackId = track?.id
        }
        lastPositionMs = positionMs
        var events = playingChanged(phase: phase, positionMs: positionMs, nowMs: nowMs)
        if session == nil, phase == .paused || phase == .ended || phase == .failed {
            // The queue did not go on by itself, so the next start is the listener's own.
            nextIsAutoplay = false
        }
        guard phase == .playing else { return events }
        if session == nil, let track, let listen = track.listen, let durationMs = loadedDurationMs(of: track.id) {
            session = listen
            listenedMs = 0
            paused = false
            segmentStartedMs = nowMs
            meaningfulThresholdMs = min(Self.meaningfulListenCapMs, Double(durationMs) * 0.1)
            meaningfulSent = false
            events.append(.playbackStarted(listen, isAutoplay: nextIsAutoplay, positionMs: positionMs))
            nextIsAutoplay = false
        }
        if let session, !meaningfulSent, Double(positionMs) >= meaningfulThresholdMs {
            meaningfulSent = true
            events.append(.meaningfulListen(session))
        }
        return events
    }

    /// Mushaf, adhkar or the microphone took the player; the main track stays where it was, paused.
    mutating func otherSourceTookOver(nowMs: Int64) -> [BayaanAnalyticsEvent] {
        let events = playingChanged(phase: .paused, positionMs: lastPositionMs, nowMs: nowMs)
        if session == nil {
            nextIsAutoplay = false
        }
        return events
    }

    /// The main track played to its end. Call before the queue moves on.
    mutating func completed(nowMs: Int64) -> [BayaanAnalyticsEvent] {
        guard let listen = session, let trackId, let durationMs = loadedDurationMs(of: trackId) else { return [] }
        end(nowMs: nowMs)
        // The next state takes this back when nothing plays on.
        nextIsAutoplay = true
        return [.playbackCompleted(listen, durationMs: durationMs, listenedMs: listenedMs)]
    }

    /// Next with a track to go to, or Previous (also when it only rewinds). Call before the queue moves.
    mutating func skipped(
        _ direction: BayaanAnalyticsEvent.SkipDirection,
        positionMs: Int,
        nowMs: Int64
    ) -> [BayaanAnalyticsEvent] {
        guard let listen = session else { return [] }
        end(nowMs: nowMs)
        return [.playbackSkipped(listen, positionMs: positionMs, listenedMs: listenedMs, direction: direction)]
    }

    private func loadedDurationMs(of trackId: String) -> Int? {
        loadedDuration.flatMap { $0.trackId == trackId ? $0.ms : nil }
    }

    private mutating func playingChanged(phase: Phase, positionMs: Int, nowMs: Int64) -> [BayaanAnalyticsEvent] {
        guard let listen = session else { return [] }
        if phase == .playing {
            guard segmentStartedMs == nil else { return [] }
            segmentStartedMs = nowMs
            guard paused else { return [] }
            paused = false
            return [.playbackResumed(listen, positionMs: positionMs)]
        }
        guard segmentStartedMs != nil else { return [] }
        let segmentMs = closeSegment(nowMs: nowMs)
        let durationMs = trackId.flatMap { loadedDurationMs(of: $0) } ?? 0
        let isTrackEnd = durationMs > 0 && durationMs - positionMs < Self.trackEndWindowMs
        guard phase == .paused, !isTrackEnd else { return [] }
        paused = true
        return [.playbackPaused(listen, positionMs: positionMs, listenedMs: segmentMs)]
    }

    private mutating func end(nowMs: Int64) {
        guard session != nil else { return }
        _ = closeSegment(nowMs: nowMs)
        session = nil
    }

    private mutating func closeSegment(nowMs: Int64) -> Int {
        guard let startedMs = segmentStartedMs else { return 0 }
        segmentStartedMs = nil
        let ms = Int(max(0, nowMs - startedMs))
        listenedMs += ms
        return ms
    }
}
