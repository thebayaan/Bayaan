import AVFoundation
import BayaanCoreModels
import Foundation

/// Isolated word-by-word pronunciation audio player backed by Rust's `.word` channel
/// (`engine.audioPlayWord` / `audioStopWord` / `audioOnWordEnded`).
///
/// Plays 1-based Hafs word pronunciation clips (`https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3`)
/// on a dedicated `AVPlayer` instance so tapping a word inside Word Study, WBW, or Recitation
/// Mistake sheets NEVER replaces or clobbers the active `.mushaf` surah playback queue.
@MainActor
public final class WordPronunciationPlayer {
    public static let shared = WordPronunciationPlayer()

    public private(set) var lastPlayedUrl: String?
    public private(set) var lastPlayedVerseKey: VerseKey?
    public private(set) var lastPlayedPosition: UInt16?

    private var player: AVPlayer?
    private var endObserver: NSObjectProtocol?
    private var failedObserver: NSObjectProtocol?
    private var stalledObserver: NSObjectProtocol?
    private var itemStatusObservation: NSKeyValueObservation?
    private weak var activeEngine: (any BayaanEngineProtocol)?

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
        guard let remoteURL = URL(string: url) else {
            notifyWordEndedToEngine()
            return transition
        }
        let item = AVPlayerItem(url: remoteURL)
        let avPlayer = AVPlayer(playerItem: item)
        self.player = avPlayer

        let handleTerminalItemEvent: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.finishWordPlayback()
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main,
            using: handleTerminalItemEvent
        )
        failedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main,
            using: handleTerminalItemEvent
        )
        stalledObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main,
            using: handleTerminalItemEvent
        )
        itemStatusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            guard observedItem.status == .failed else { return }
            Task { @MainActor [weak self] in
                self?.finishWordPlayback()
            }
        }
        avPlayer.play()
        return transition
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

    private func finishWordPlayback() {
        guard player != nil
            || endObserver != nil
            || failedObserver != nil
            || stalledObserver != nil
            || itemStatusObservation != nil
        else {
            return
        }
        stopAVPlayerOnly()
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
        if let observer = stalledObserver {
            NotificationCenter.default.removeObserver(observer)
            stalledObserver = nil
        }
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        player?.pause()
        player = nil
    }
}
