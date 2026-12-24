import BayaanCoreModels
import Foundation

/// Where a freshly loaded item still has to get to before anything the player reports counts.
struct PrimaryStartSeek: Equatable {
    /// `nil` once the player is there.
    private(set) var pendingMs: UInt64?

    init(startMs: UInt64 = 0) {
        pendingMs = startMs > 0 ? startMs : nil
    }

    /// A seek made before the start landed replaces it, so the item becoming ready cannot undo it.
    mutating func userSeek(toMs positionMs: UInt64) {
        guard pendingMs != nil else { return }
        pendingMs = positionMs > 0 ? positionMs : nil
    }

    mutating func landed() {
        pendingMs = nil
    }

    /// An item that has not sought yet sits at 0:00, which is not where the listener is.
    func position(playerMs: UInt64) -> UInt64 {
        pendingMs ?? playerMs
    }

    /// Where to load the same audio again after it broke.
    func reloadMs(lastKnownMs: UInt64) -> UInt64 {
        pendingMs ?? lastKnownMs
    }
}

/// The choices the AVFoundation backend and the audio session make, apart from their callbacks.
enum AudioPlaybackDecisions {
    /// How long after asking to play the player must have started (`PLAYING_CONFIRM_MS`).
    static let playingConfirmMs: UInt64 = 1_500

    /// iOS can refuse to play (during a phone call, say) without any status change to report it.
    static func isPlayRefused(
        isPlaybackActive: Bool,
        isAwaitingStartSeek: Bool,
        isPlayerPaused: Bool,
        isItemNotReady: Bool,
        isAtEnd: Bool,
        isMicCapture: Bool
    ) -> Bool {
        isPlaybackActive && isPlayerPaused && !isAwaitingStartSeek && !isItemNotReady && !isAtEnd && !isMicCapture
    }

    /// Playing an item that sits at its end does nothing. Both positions must be there: a seek in the same
    /// batch moves the last known one before the player has moved.
    static func isItemFinished(lastKnownMs: UInt64, playerSeconds: Double, durationSeconds: Double) -> Bool {
        guard durationSeconds.isFinite, durationSeconds > 0, playerSeconds.isFinite else { return false }
        let end = durationSeconds - BayaanPlaybackConstants.eofEndGuardSeconds
        return playerSeconds >= end && Double(lastKnownMs) / 1000.0 >= end
    }

    /// Whether `transition` leaves something that is, or is about to be, heard.
    static func expectsSound(_ transition: UnifiedAudioTransition) -> Bool {
        if transition.micActive { return false }
        let startsSound = transition.effects.contains { effect in
            switch effect {
            case let .coordinator(audioEffect):
                switch audioEffect {
                case .loadAndPlay, .resume: return true
                default: return false
                }
            case let .mushafPlayer(mushafEffect):
                switch mushafEffect {
                case let .loadSurahAudio(_, _, _, _, _, _, _, autoPlay): return autoPlay
                case .resumePlayer: return true
                default: return false
                }
            case .playWord:
                return true
            default:
                return false
            }
        }
        if startsSound { return true }
        if !transition.ambientMixer.pausedForMic, transition.ambientMixer.tracks.contains(where: \.playing) {
            return true
        }
        if transition.activeChannel == .mushaf && transition.mushafState.active {
            return !transition.mushafState.paused
        }
        guard transition.activeChannel != .idle else { return false }
        switch transition.playbackState.status {
        case .playing, .loading, .buffering: return true
        default: return false
        }
    }

    /// The status the ambient sounds follow. RN ties them to the Quran player and the Mushaf only
    /// (`ExpoAudioProvider.tsx`), so adhkar never count as playing or ending, and a failed load pauses them.
    static func ambientPrimaryStatus(channel: AudioChannelKind, status: PlaybackStatus) -> PlaybackStatus {
        channel == .adhkar || status == .error ? .paused : status
    }

    /// Releasing the session lets other apps' audio resume, but would cut off anything still playing.
    static func shouldReleaseSession(
        mode: AudioSessionModeKind,
        isInterrupted: Bool,
        isPlayerBusy: Bool
    ) -> Bool {
        mode == .playback && !isInterrupted && !isPlayerBusy
    }
}
