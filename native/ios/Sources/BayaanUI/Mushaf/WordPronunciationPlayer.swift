import AVFoundation
import BayaanCoreModels
import Foundation
import Observation

/// Isolated word-by-word pronunciation audio player backed by Rust's `.word` channel
/// (`engine.audioPlayWord` / `audioStopWord` / `audioOnWordEnded`).
///
/// Plays 1-based Hafs word pronunciation clips (`https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3`)
/// on a dedicated `AVPlayer` instance so tapping a word inside Word Study, WBW, or Recitation
/// Mistake sheets NEVER replaces or clobbers the active `.mushaf` surah playback queue.
@MainActor
@Observable
public final class WordPronunciationPlayer {
    public static let shared = WordPronunciationPlayer()

    /// What the Play buttons show. Views that read it are redrawn when it changes.
    public private(set) var state = WordAudioState()

    @ObservationIgnored public private(set) var lastPlayedUrl: String?
    @ObservationIgnored public private(set) var lastPlayedVerseKey: VerseKey?
    @ObservationIgnored public private(set) var lastPlayedPosition: UInt16?

    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var failedObserver: NSObjectProtocol?
    @ObservationIgnored private var itemStatusObservation: NSKeyValueObservation?
    @ObservationIgnored private var timeControlObservation: NSKeyValueObservation?
    /// Counts the clips, so that a late event of a replaced clip is ignored.
    @ObservationIgnored private var clip = 0
    /// The clip has begun to load or play, so a pause from here on ends it.
    @ObservationIgnored private var hasClipStarted = false
    @ObservationIgnored private weak var activeEngine: (any BayaanEngineProtocol)?

    public init() {}

    @discardableResult
    public func playWord(
        verseKey: VerseKey,
        position: UInt16,
        url: String,
        engine: any BayaanEngineProtocol
    ) -> UnifiedAudioTransition? {
        guard !url.isEmpty else { return nil }
        lastPlayedUrl = url
        lastPlayedVerseKey = verseKey
        lastPlayedPosition = position
        activeEngine = engine

        let transition = try? engine.audioPlayWord(
            verseKey: verseKey,
            position: position,
            urlOverride: url
        )
        if let transition {
            BayaanAudioSessionCoordinator.shared.applyOwnedEffects(from: transition)
        }

        stopAVPlayerOnly()
        state = WordAudioState(verseKey: verseKey, position: position, phase: .loading)
        guard let remoteURL = URL(string: url) else {
            state.phase = .failed
            notifyWordEndedToEngine()
            return transition
        }
        let item = AVPlayerItem(url: remoteURL)
        let avPlayer = AVPlayer(playerItem: item)
        self.player = avPlayer
        observe(item, of: avPlayer)
        avPlayer.play()
        return transition
    }

    /// A stall is not an end: `AVPlayer` resumes by itself, and the button shows loading until it does.
    private func observe(_ item: AVPlayerItem, of avPlayer: AVPlayer) {
        let clip = self.clip
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.finishWordPlayback(clip: clip, failed: false)
            }
        }
        failedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.finishWordPlayback(clip: clip, failed: true)
            }
        }
        itemStatusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            guard observedItem.status == .failed else { return }
            Task { @MainActor [weak self] in
                self?.finishWordPlayback(clip: clip, failed: true)
            }
        }
        timeControlObservation = avPlayer.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.timeControlChanged(clip: clip)
            }
        }
    }

    private func timeControlChanged(clip: Int) {
        guard clip == self.clip, let player else { return }
        switch player.timeControlStatus {
        case .playing:
            hasClipStarted = true
            state.phase = .playing
        case .waitingToPlayAtSpecifiedRate:
            hasClipStarted = true
            state.phase = .loading
        case .paused:
            // Paused or interrupted, also while it loads. Before it started, `play()` has not taken effect yet.
            if hasClipStarted {
                finishWordPlayback(clip: clip, failed: player.currentItem?.error != nil)
            }
        @unknown default:
            break
        }
    }

    /// The clip of another word, or a failure that is still shown, is left behind.
    public func leaveWord(engine: (any BayaanEngineProtocol)? = nil) {
        if state.phase.isActive {
            stop(engine: engine)
        } else if state.phase != .idle {
            state.phase = .idle
        }
    }

    public func stop(engine: (any BayaanEngineProtocol)? = nil) {
        stopAVPlayerOnly()
        if let eng = engine ?? activeEngine, let stopTransition = try? eng.audioStopWord() {
            BayaanAudioSessionCoordinator.shared.applyOwnedEffects(from: stopTransition)
        }
    }

    /// Stops only the local `AVPlayer` without calling back into Rust `audioStopWord`
    /// (used when executing Rust-emitted `UnifiedAudioEffect.stopWord` / `setMicActive(true)`).
    public func stopPlaybackOnly() {
        stopAVPlayerOnly()
    }

    private func finishWordPlayback(clip: Int, failed: Bool) {
        guard clip == self.clip, player != nil else { return }
        stopAVPlayerOnly()
        if failed {
            state.phase = .failed
        }
        notifyWordEndedToEngine()
    }

    private func notifyWordEndedToEngine() {
        if let eng = activeEngine, let endTransition = try? eng.audioOnWordEnded() {
            BayaanAudioSessionCoordinator.shared.applyOwnedEffects(from: endTransition)
        }
    }

    private func stopAVPlayerOnly() {
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
            endObserver = nil
        }
        if let observer = failedObserver {
            NotificationCenter.default.removeObserver(observer)
            failedObserver = nil
        }
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        player?.pause()
        player = nil
        clip += 1
        hasClipStarted = false
        state.phase = .idle
    }
}
