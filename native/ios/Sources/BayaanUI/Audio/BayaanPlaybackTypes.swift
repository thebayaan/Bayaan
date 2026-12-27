import BayaanCoreModels
import Foundation

// MARK: - Playback Constants & Domain State

public enum BayaanPlaybackConstants {
    public static let playbackSpeeds: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
    /// What verse playback offers (`MushafPlayerOptionsSheet.tsx`, `MushafRepeatOptionsSheet.tsx`): the
    /// speeds above and a quarter speed before them.
    public static let versePlaybackSpeeds: [Float] = [slowestRate] + playbackSpeeds
    /// The rates the players take (`store/mushafPlayerStore.ts`, `ExpoAudioService.ts`).
    public static let slowestRate: Float = 0.25
    public static let fastestRate: Float = 2.0

    /// `rate` within what the players take.
    public static func clampedRate(_ rate: Float) -> Float {
        min(fastestRate, max(slowestRate, rate))
    }

    public static let carPlayCycleSpeeds: [Float] = [0.75, 1.0, 1.25, 1.5]
    public static let sleepTimerOptionsMinutes: [Int] = [5, 15, 30, 45, 60]
    /// Full-player UI ±15s transport button skip interval.
    public static let skipIntervalSeconds: Double = 15.0
    /// Lock-screen MPRemoteCommandCenter ±10s skip interval (`audio_contract_reference.json`).
    public static let lockScreenSeekIntervalSeconds: Double = 10.0
    /// Periodic time observer cadence (`50 ms` = 20 Hz) for low-jitter word & verse sync.
    public static let highPrecisionObserverIntervalSeconds: Double = 0.05
    /// Minimum interval between `PlaybackFailureNotice` toasts (`audio_contract_reference.json`).
    public static let playbackFailureDebounceMs: Int64 = 4_000
    /// Retry delay before surfacing an initial `AVPlayerItem` load failure (`RETRY_AFTER_FAILURE_MS = 1500`).
    public static let retryAfterFailureMs: UInt64 = 1_500
    /// Accumulation window for rapid ±15s seek taps (`PENDING_SEEK_MS = 3000`, `seekBy.ts:9`).
    public static let pendingSeekWindowMs: Int64 = 3_000
    /// Seek-settle window for A-B repeat seeks (`SEEK_SETTLE_TICKS = 10` at 200 ms = `2000 ms`, `MushafAudioService.ts`).
    public static let repeatSeekSettleMs: Int64 = 2_000
    /// Set-level timing vote timeout (`SET_CLASS_VOTE_TIMEOUT_MS = 5000`, `TimingNumberingService.ts`).
    public static let timingSetVoteTimeoutNs: UInt64 = 5_000_000_000
    /// EOF pause guard (`END_GUARD_S = 0.5`, `MushafAudioService.ts:53`): within 0.5s of EOF,
    /// `AVPlayer.timeControlStatus == .paused` is natural surah end, NOT an external OS pause.
    public static let eofEndGuardSeconds: Double = 0.5
}

public enum SleepTimerMode: Hashable, Codable, Sendable {
    case off
    case countdown(minutes: Int)
    case endOfSurah
}

public struct AyahTimestamp: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(surahNumber):\(ayahNumber)" }
    public let surahNumber: UInt16
    public let ayahNumber: UInt16
    public let timestampFromMs: UInt64
    public let timestampToMs: UInt64

    public init(surahNumber: UInt16, ayahNumber: UInt16, timestampFromMs: UInt64, timestampToMs: UInt64) {
        self.surahNumber = surahNumber
        self.ayahNumber = ayahNumber
        self.timestampFromMs = timestampFromMs
        self.timestampToMs = timestampToMs
    }

    public var durationMs: UInt64 {
        timestampToMs > timestampFromMs ? timestampToMs - timestampFromMs : 0
    }
}

public struct VerseRepeatStudioConfig: Hashable, Codable, Sendable {
    public var surahNumber: UInt16
    public var fromAyah: UInt16
    public var toAyah: UInt16
    /// `0` means infinite loop; `1, 2, 3...` means finite repetitions.
    public var verseRepeatCount: Int
    /// `0` means infinite loop; `1, 2, 3...` means finite repetitions.
    public var rangeRepeatCount: Int
    public var rate: Float
    public var isActive: Bool
    /// The range as verses of another rewayah, which can begin or end inside a Hafs verse. Together they
    /// replace `fromAyah` and `toAyah`, which then hold the Hafs verses around them.
    public var startUnit: AudioUnitTargetModel?
    public var endUnit: AudioUnitTargetModel?

    public init(
        surahNumber: UInt16 = 1,
        fromAyah: UInt16 = 1,
        toAyah: UInt16 = 1,
        verseRepeatCount: Int = 2,
        rangeRepeatCount: Int = 1,
        rate: Float = 1.0,
        isActive: Bool = false,
        startUnit: AudioUnitTargetModel? = nil,
        endUnit: AudioUnitTargetModel? = nil
    ) {
        let total = max(UInt16(1), QuranCatalog.verseCount(forSurah: surahNumber))
        let clampedFrom = min(total, max(1, fromAyah))
        let clampedTo = min(total, max(clampedFrom, toAyah))
        self.surahNumber = surahNumber
        self.fromAyah = clampedFrom
        self.toAyah = clampedTo
        self.verseRepeatCount = max(0, verseRepeatCount)
        self.rangeRepeatCount = max(0, rangeRepeatCount)
        self.rate = BayaanPlaybackConstants.clampedRate(rate)
        self.isActive = isActive
        self.startUnit = startUnit
        self.endUnit = endUnit
    }

    public mutating func clampRange() {
        let total = max(UInt16(1), QuranCatalog.verseCount(forSurah: surahNumber))
        fromAyah = min(total, max(1, fromAyah))
        toAyah = min(total, max(fromAyah, toAyah))
    }
}

// MARK: - Execution Backend Protocol & Production AVFoundation Backend

/// Low-level audio execution seam driven by Rust's deterministic [`AudioEffect`] stream.
@MainActor
public protocol AudioExecutionBackend: AnyObject {
    func execute(effect: AudioEffect)
    func configureRemoteCommands(handler: @escaping @MainActor (PlayerCommand) -> Void)
    func currentPositionMs() -> UInt64
    /// What an interruption such as a call stopped is not to start again.
    func forgetInterruption()
}

public extension AudioExecutionBackend {
    func forgetInterruption() {}
}

/// Optional refined protocol for backends that own `MPRemoteCommandCenter` / Lock Screen state
/// (CarPlay `carMode`, Adhkar Play-All `adhkarTrackControls`, and `repeatMode`).
/// Uses a dedicated protocol requirement so dynamic dispatch works through `any AudioExecutionBackend`
/// while preserving 100% source compatibility with existing M1/M2/M3 mock backends.
@MainActor
public protocol LockScreenContextAwareAudioBackend: AudioExecutionBackend {
    func updateLockScreenContext(
        carMode: Bool,
        adhkarTrackControls: TrackControlsModel?,
        repeatMode: RepeatMode
    )
}

/// Extended optional hooks implemented by `AVFoundationAudioBackend` for periodic ticks, readiness,
/// buffering status, external OS pauses, completion, and item load/playback failures.
@MainActor
public protocol AudioPlaybackDelegate: AnyObject {
    func audioBackendDidUpdatePosition(ms: UInt64, durationMs: UInt64?)
    func audioBackendDidFinishCurrentItem()
    func audioBackendDidEncounterError(_ message: String)
    func audioBackendDidBecomeReady(durationMs: UInt64?)
    func audioBackendDidChangeBuffering(_ isBuffering: Bool)
    func audioBackendDidPauseExternally()
}

public extension AudioPlaybackDelegate {
    func audioBackendDidBecomeReady(durationMs: UInt64?) { _ = durationMs }
    func audioBackendDidChangeBuffering(_ isBuffering: Bool) { _ = isBuffering }
    func audioBackendDidPauseExternally() {}
}

/// Isolated playback clock for leaf scrubber and mini-player progress views.
///
/// Uses direct listener callbacks instead of `@Observable` so high-frequency playback
/// ticks update `CALayer`/`UILabel` scrubbers at 5.5 Hz with **zero** SwiftUI view-graph
/// invalidations, **zero** `UIHostingView` layout churn, and **zero** interference with
/// iOS 26 `_UIContextMenuAnimator` native menus.
@MainActor
public final class PlaybackTimeClock {
    public private(set) var positionMs: UInt64 = 0
    public private(set) var durationMs: UInt64 = 0

    private var observers: [UUID: @MainActor (UInt64, UInt64) -> Void] = [:]

    public init() {}

    @discardableResult
    public func addObserver(_ observer: @escaping @MainActor (UInt64, UInt64) -> Void) -> UUID {
        let token = UUID()
        observers[token] = observer
        observer(positionMs, durationMs)
        return token
    }

    public func removeObserver(_ token: UUID) {
        observers.removeValue(forKey: token)
    }

    public func update(positionMs: UInt64, durationMs: UInt64, immediate: Bool = false) {
        let changed = self.positionMs != positionMs || self.durationMs != durationMs
        self.positionMs = positionMs
        self.durationMs = durationMs
        if changed || immediate {
            for observer in observers.values {
                observer(positionMs, durationMs)
            }
        }
    }

    public var progress: Double {
        guard durationMs > 0 else { return 0 }
        return min(1.0, max(0.0, Double(positionMs) / Double(durationMs)))
    }
}
