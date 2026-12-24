import AVFoundation
import BayaanCoreModels
import Foundation
import MediaPlayer
import Observation
import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - Playback Constants & Domain State

public enum BayaanPlaybackConstants {
    public static let playbackSpeeds: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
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

    public init(
        surahNumber: UInt16 = 1,
        fromAyah: UInt16 = 1,
        toAyah: UInt16 = 1,
        verseRepeatCount: Int = 2,
        rangeRepeatCount: Int = 1,
        rate: Float = 1.0,
        isActive: Bool = false
    ) {
        let total = max(UInt16(1), QuranCatalog.verseCount(forSurah: surahNumber))
        let clampedFrom = min(total, max(1, fromAyah))
        let clampedTo = min(total, max(clampedFrom, toAyah))
        self.surahNumber = surahNumber
        self.fromAyah = clampedFrom
        self.toAyah = clampedTo
        self.verseRepeatCount = max(0, verseRepeatCount)
        self.rangeRepeatCount = max(0, rangeRepeatCount)
        self.rate = min(2.0, max(0.5, rate))
        self.isActive = isActive
    }

    public mutating func clampRange() {
        let total = max(UInt16(1), QuranCatalog.verseCount(forSurah: surahNumber))
        fromAyah = min(total, max(1, fromAyah))
        toAyah = min(total, max(fromAyah, toAyah))
    }
}

// MARK: - Deterministic Audio URL Resolver (Streams, Offline MP3s, Uploads, Bundled Adhkar)

/// Pure local-first URL resolver for all Bayaan playback sources:
/// 1. User uploaded recitations (`Documents/user-recitations/<relativePath>`)
/// 2. Offline downloaded surahs (`Documents/{padded3}_{reciterId}[_{rewayatId}].mp3`, bypassed when remote URL has `?v=`)
/// 3. Bundled Adhkar MP3s (`bayaan_data/audio/adhkar/<filename>.mp3`)
/// 4. Remote CDN/stream URLs (`https://...`)
public enum BayaanAudioURLResolver {
    public static func defaultDocumentsDirectory() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    public static func defaultBundledDataRoots() -> [URL] {
        let fm = FileManager.default
        var roots: [URL] = []
        if let bundleRes = Bundle.main.resourceURL?.appendingPathComponent("bayaan_data", isDirectory: true),
           fm.fileExists(atPath: bundleRes.path) {
            roots.append(bundleRes)
        }
        if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let extracted = appSupport
                .appendingPathComponent("Bayaan", isDirectory: true)
                .appendingPathComponent("bayaan_data", isDirectory: true)
            if fm.fileExists(atPath: extracted.path) {
                roots.append(extracted)
            }
        }
        return roots
    }

    /// Resolves an uploaded recitation file inside `Documents/user-recitations/`.
    /// Safely re-anchors stale absolute paths if the iOS app container UUID rotated across updates.
    public static func resolveUploadedRecitationURL(
        localPath: String,
        documentsDirectory: URL = defaultDocumentsDirectory()
    ) -> URL? {
        let trimmed = localPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fm = FileManager.default

        if trimmed.hasPrefix("file://"), let fileURL = URL(string: trimmed), fm.fileExists(atPath: fileURL.path) {
            return fileURL
        }
        if trimmed.hasPrefix("/"), fm.fileExists(atPath: trimmed) {
            return URL(fileURLWithPath: trimmed)
        }

        // Re-anchor moved iOS container paths containing `user-recitations/`
        if let range = trimmed.range(of: "user-recitations/") {
            let tail = String(trimmed[range.upperBound...])
            let anchored = documentsDirectory
                .appendingPathComponent("user-recitations", isDirectory: true)
                .appendingPathComponent(tail)
            if fm.fileExists(atPath: anchored.path) {
                return anchored
            }
        }

        let directUnderUploads = documentsDirectory
            .appendingPathComponent("user-recitations", isDirectory: true)
            .appendingPathComponent(trimmed)
        if fm.fileExists(atPath: directUnderUploads.path) {
            return directUnderUploads
        }

        let directUnderDocs = documentsDirectory.appendingPathComponent(trimmed)
        if fm.fileExists(atPath: directUnderDocs.path) {
            return directUnderDocs
        }
        return nil
    }

    /// Resolves an offline downloaded surah MP3 (`Documents/{padded3}_{reciterId}[_{rewayatId}].mp3`).
    ///
    /// A file without a rewayah in its name holds the reciter's first catalogue rewayah, passed as
    /// `unkeyedRewayatId`. It never stands in for another rewayah, nor for a requested one when
    /// `unkeyedRewayatId` is unknown (`utils/audioUtils.ts` `findDownloadForPlayback`).
    public static func resolveOfflineSurahURL(
        surah: UInt16,
        reciterId: String,
        rewayatId: String? = nil,
        unkeyedRewayatId: String? = nil,
        documentsDirectory: URL = defaultDocumentsDirectory()
    ) -> URL? {
        guard (1...114).contains(surah), !reciterId.isEmpty else { return nil }
        let fm = FileManager.default
        let padded = String(format: "%03d", surah)

        if let rewayatId, !rewayatId.isEmpty {
            let withRewayat = documentsDirectory.appendingPathComponent("\(padded)_\(reciterId)_\(rewayatId).mp3")
            if fm.fileExists(atPath: withRewayat.path) {
                return withRewayat
            }
            guard rewayatId == unkeyedRewayatId else { return nil }
        }
        let plain = documentsDirectory.appendingPathComponent("\(padded)_\(reciterId).mp3")
        if fm.fileExists(atPath: plain.path) {
            return plain
        }
        return nil
    }

    /// Resolves a bundled Adhkar MP3 (`bayaan_data/audio/adhkar/<filename>.mp3`).
    public static func resolveBundledAdhkarURL(
        audioFileOrURL: String,
        bundledDataRoots: [URL] = defaultBundledDataRoots()
    ) -> URL? {
        let trimmed = audioFileOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fm = FileManager.default

        if trimmed.hasPrefix("file://"), let fileURL = URL(string: trimmed), fm.fileExists(atPath: fileURL.path) {
            return fileURL
        }
        if trimmed.hasPrefix("/"), fm.fileExists(atPath: trimmed) {
            return URL(fileURLWithPath: trimmed)
        }

        let candidateName: String
        if let parsed = URL(string: trimmed), !parsed.lastPathComponent.isEmpty {
            candidateName = parsed.lastPathComponent
        } else {
            candidateName = (trimmed as NSString).lastPathComponent
        }
        guard !candidateName.isEmpty else { return nil }
        let filename = candidateName.lowercased().hasSuffix(".mp3") ? candidateName : "\(candidateName).mp3"

        for root in bundledDataRoots {
            let candidate = root
                .appendingPathComponent("audio", isDirectory: true)
                .appendingPathComponent("adhkar", isDirectory: true)
                .appendingPathComponent(filename)
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        if let bundleURL = Bundle.main.url(forResource: (filename as NSString).deletingPathExtension, withExtension: "mp3", subdirectory: "bayaan_data/audio/adhkar")
            ?? Bundle.main.url(forResource: (filename as NSString).deletingPathExtension, withExtension: "mp3", subdirectory: "audio/adhkar")
        {
            return bundleURL
        }
        return nil
    }

    /// Resolves the best playable `URL` for an `AudioTrack`, enforcing `audio_contract_reference.json`:
    /// - Uploads resolve via `Documents/user-recitations/`
    /// - Adhkar prefers bundled `bayaan_data/audio/adhkar/*.mp3`
    /// - Catalog surahs prefer offline `Documents/{padded3}_{reciterId}[_{rewayatId}].mp3` UNLESS
    ///   the remote URL carries `?v=` (replaced CDN recording must stream updated audio!)
    public static func resolvePlayableURL(
        for track: AudioTrack,
        unkeyedRewayatId: String? = nil,
        recordedDownload: URL? = nil,
        documentsDirectory: URL = defaultDocumentsDirectory(),
        bundledDataRoots: [URL] = defaultBundledDataRoots()
    ) -> URL? {
        let hasVersionedRemoteOverride = track.url.contains("?v=") || track.url.contains("&v=")

        // 1. Explicit localPath (uploads or pre-resolved local downloads)
        if let localPath = track.localPath, !localPath.isEmpty, !hasVersionedRemoteOverride,
           !isUnkeyedDownloadOfOtherRewayah(localPath, track: track, unkeyedRewayatId: unkeyedRewayatId) {
            if let resolved = resolveUploadedRecitationURL(localPath: localPath, documentsDirectory: documentsDirectory) {
                return resolved
            }
        }

        // 2. Bundled Adhkar audio
        if track.source == .adhkar {
            if let bundled = resolveBundledAdhkarURL(audioFileOrURL: track.url, bundledDataRoots: bundledDataRoots) {
                return bundled
            }
        }

        // 3. Offline downloaded catalog surah MP3 (unless remote URL carries `?v=` version override). An
        //    upload whose file is gone must not play the catalogue recording under its title.
        if !hasVersionedRemoteOverride,
           !track.id.hasPrefix("upload-"),
           let surah = track.surah,
           let reciterId = track.reciterId,
           let offline = recordedDownload ?? resolveOfflineSurahURL(
               surah: surah,
               reciterId: reciterId,
               rewayatId: track.rewayahId,
               unkeyedRewayatId: unkeyedRewayatId,
               documentsDirectory: documentsDirectory
           ) {
            return offline
        }

        // 4. Local file URL / relative upload path / remote stream URL
        if let upload = resolveUploadedRecitationURL(localPath: track.url, documentsDirectory: documentsDirectory) {
            return upload
        }
        if track.url.hasPrefix("/") {
            return URL(fileURLWithPath: track.url)
        }
        return URL(string: track.url)
    }

    /// Saved sessions can still carry the path of another rewayah's download.
    private static func isUnkeyedDownloadOfOtherRewayah(
        _ localPath: String,
        track: AudioTrack,
        unkeyedRewayatId: String?
    ) -> Bool {
        guard let unkeyedRewayatId,
              let surah = track.surah,
              let reciterId = track.reciterId,
              let rewayahId = track.rewayahId,
              !rewayahId.isEmpty,
              rewayahId != unkeyedRewayatId
        else { return false }
        let unkeyedName = "\(String(format: "%03d", surah))_\(reciterId).mp3"
        return (localPath as NSString).lastPathComponent == unkeyedName
    }
}

// MARK: - Execution Backend Protocol & Production AVFoundation Backend

/// Low-level audio execution seam driven by Rust's deterministic [`AudioEffect`] stream.
@MainActor
public protocol AudioExecutionBackend: AnyObject {
    func execute(effect: AudioEffect)
    func configureRemoteCommands(handler: @escaping @MainActor (PlayerCommand) -> Void)
    func currentPositionMs() -> UInt64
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

/// Production Apple `AVFoundation` + `MediaPlayer` backend executing Rust [`AudioEffect`]s.
///
/// Enforces:
/// - Single-owner lock-screen metadata through `MPNowPlayingInfoCenter` with bounded artwork caching
/// - `#if os(iOS)` `AVAudioSession(.playback, mode: .spokenAudio)` with interruption & route-change recovery
/// - Full `MPRemoteCommandCenter` parity (Play/Pause/Next/Prev/±10s/Scrub/Rate/Repeat, Adhkar Next/Prev,
///   CarPlay carMode seek suppression & track-control handoff)
/// - `50 ms` (20 Hz) periodic time observer for minimal word-sync & verse-sync jitter
/// - Pitch-preserving playback speed (`audioTimePitchAlgorithm = .timeDomain`) + automatic rate re-application
/// - Zero lock-screen interference from Ambient overlay (RN #503 / #468)
@MainActor
public final class AVFoundationAudioBackend: LockScreenContextAwareAudioBackend {
    private var primaryPlayer = AVPlayer()
    private var ambientPlayer = AVPlayer()
    private let audioSessionCoordinator: BayaanAudioSessionCoordinator
    private let documentsDirectory: URL
    private let bundledDataRoots: [URL]

    private var activePrimarySource: AudioSourceKind?
    private var activePrimaryURL: URL?
    private var activePrimaryStartMs: UInt64 = 0
    private var lastKnownPositionMs: UInt64 = 0
    private var loadGeneration: UInt64 = 0
    private var hasRetriedCurrentLoad = false
    private var failureRetryTask: Task<Void, Never>?
    public private(set) var isPrimaryPlaybackActive = false
    private var isAwaitingInitialSeekForPlay = false
    private var hasConfirmedPlayingForCurrentLoad = false
    private var isReportingBuffering = false
    private var lastPlayCommandUptimeNs: UInt64 = 0
    private var wasPlayingBeforeInterruption = false
    private var desiredPlaybackRate: Float = 1.0
    private var remoteConfigured = false
    private var carMode = false
    private var adhkarTrackControls: TrackControlsModel?
    private var currentRepeatMode: RepeatMode = .off
    private var lastLockScreenMetadata: LockScreenMetadata?
    private var lastCapabilities: RemoteCapabilities = RemoteCapabilities()
    private var nowPlayingGeneration: UInt64 = 0
    private var artworkTask: Task<Void, Never>?
    /// `true` while this backend has attached targets on `MPRemoteCommandCenter.nextTrackCommand`
    /// and `previousTrackCommand` (`MediaController.swift` `ownsTrackCommands` parity; detached in CarPlay).
    public private(set) var ownsTrackCommands: Bool = false
    /// Count of `AVPlayer` rebuilds triggered by `AVAudioSession.mediaServicesWereResetNotification`.
    public private(set) var mediaServicesRebuildCount: Int = 0
    private let artworkCache: NSCache<NSString, MPMediaItemArtwork> = {
        let cache = NSCache<NSString, MPMediaItemArtwork>()
        cache.countLimit = 40
        return cache
    }()

    private let observerCleanup = ObserverCleanupBox()
    private var itemStatusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var remoteHandler: (@MainActor (PlayerCommand) -> Void)?

    public weak var delegate: (any AudioPlaybackDelegate)?

    /// First catalogue rewayah of a reciter, which is what a download saved without a rewayah holds.
    var unkeyedRewayatId: ((_ reciterId: String) -> String?)?
    var recordedDownload: (@MainActor (_ track: AudioTrack) -> URL?)?

    public init(
        audioSessionCoordinator: BayaanAudioSessionCoordinator = .shared,
        documentsDirectory: URL = BayaanAudioURLResolver.defaultDocumentsDirectory(),
        bundledDataRoots: [URL] = BayaanAudioURLResolver.defaultBundledDataRoots()
    ) {
        self.audioSessionCoordinator = audioSessionCoordinator
        self.documentsDirectory = documentsDirectory
        self.bundledDataRoots = bundledDataRoots
        primaryPlayer.automaticallyWaitsToMinimizeStalling = true
        installPlaybackObservers()
    }

    private final class ObserverCleanupBox: @unchecked Sendable {
        var player: AVPlayer?
        var timeToken: Any?
        var notificationTokens: [NSObjectProtocol] = []
        var remoteCommandTargets: [(MPRemoteCommand, Any)] = []
        var nextTrackTarget: Any?
        var previousTrackTarget: Any?
        var sessionCoordinator: BayaanAudioSessionCoordinator?
        var sessionListenerToken: UUID?
        var transitionListenerToken: UUID?

        func detachTimeObserver() {
            if let player, let timeToken {
                player.removeTimeObserver(timeToken)
            }
            timeToken = nil
            player = nil
        }

        func detachTrackTargets() {
            let center = MPRemoteCommandCenter.shared()
            if let nextTrackTarget {
                center.nextTrackCommand.removeTarget(nextTrackTarget)
                self.nextTrackTarget = nil
            }
            if let previousTrackTarget {
                center.previousTrackCommand.removeTarget(previousTrackTarget)
                self.previousTrackTarget = nil
            }
        }

        deinit {
            if let player, let timeToken {
                player.removeTimeObserver(timeToken)
            }
            for token in notificationTokens {
                NotificationCenter.default.removeObserver(token)
            }
            for (command, target) in remoteCommandTargets {
                command.removeTarget(target)
            }
            let center = MPRemoteCommandCenter.shared()
            if let nextTrackTarget {
                center.nextTrackCommand.removeTarget(nextTrackTarget)
            }
            if let previousTrackTarget {
                center.previousTrackCommand.removeTarget(previousTrackTarget)
            }
            if let sessionCoordinator, let sessionListenerToken {
                sessionCoordinator.removeEventListener(sessionListenerToken)
            }
            if let sessionCoordinator, let transitionListenerToken {
                sessionCoordinator.removeTransitionListener(transitionListenerToken)
            }
        }
    }

    public func updateLockScreenContext(
        carMode: Bool,
        adhkarTrackControls: TrackControlsModel?,
        repeatMode: RepeatMode
    ) {
        let changed = self.carMode != carMode
            || self.adhkarTrackControls != adhkarTrackControls
            || self.currentRepeatMode != repeatMode
        self.carMode = carMode
        self.adhkarTrackControls = adhkarTrackControls
        self.currentRepeatMode = repeatMode
        if carMode {
            detachTrackCommandTargets()
            if changed, lastLockScreenMetadata == nil {
                let center = MPRemoteCommandCenter.shared()
                center.skipForwardCommand.isEnabled = false
                center.skipBackwardCommand.isEnabled = false
                center.nextTrackCommand.isEnabled = true
                center.previousTrackCommand.isEnabled = true
            }
        } else if remoteConfigured && lastLockScreenMetadata == nil {
            attachTrackCommandTargetsIfNeeded()
            if changed {
                let center = MPRemoteCommandCenter.shared()
                center.nextTrackCommand.isEnabled = false
                center.previousTrackCommand.isEnabled = false
            }
        }
        if changed, let meta = lastLockScreenMetadata {
            applyRemoteCommandState(metadata: meta, capabilities: lastCapabilities)
        }
    }

    private nonisolated static func addRemoteTarget(
        _ command: MPRemoteCommand,
        _ handler: @escaping @Sendable (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus
    ) -> Any {
        command.addTarget(handler: handler)
    }

    private func attachTrackCommandTargetsIfNeeded() {
        guard remoteConfigured, !carMode else { return }
        let center = MPRemoteCommandCenter.shared()
        if observerCleanup.nextTrackTarget == nil {
            observerCleanup.nextTrackTarget = Self.addRemoteTarget(center.nextTrackCommand) { [weak self] _ in
                Task { @MainActor [weak self] in self?.remoteHandler?(.skipNext) }
                return .success
            }
        }
        if observerCleanup.previousTrackTarget == nil {
            observerCleanup.previousTrackTarget = Self.addRemoteTarget(center.previousTrackCommand) { [weak self] _ in
                Task { @MainActor [weak self] in self?.remoteHandler?(.skipPrevious) }
                return .success
            }
        }
        ownsTrackCommands = true
    }

    private func detachTrackCommandTargets() {
        observerCleanup.detachTrackTargets()
        ownsTrackCommands = false
    }

    public func configureRemoteCommands(handler: @escaping @MainActor (PlayerCommand) -> Void) {
        self.remoteHandler = handler
        guard !remoteConfigured else { return }
        remoteConfigured = true

        // Do NOT activate `AVAudioSession` eagerly at cold launch (`MINOR-5`): activating
        // `.playback` before playback starts interrupts other apps' background audio during
        // silent reading. `.loadAndPlay` / `.resume` activate the session on demand.
        let center = MPRemoteCommandCenter.shared()
        let playTarget = Self.addRemoteTarget(center.playCommand) { [weak self] _ in
            Task { @MainActor [weak self] in self?.remoteHandler?(.play) }
            return .success
        }
        let pauseTarget = Self.addRemoteTarget(center.pauseCommand) { [weak self] _ in
            Task { @MainActor [weak self] in self?.remoteHandler?(.pause) }
            return .success
        }
        let toggleTarget = Self.addRemoteTarget(center.togglePlayPauseCommand) { [weak self] _ in
            Task { @MainActor [weak self] in self?.remoteHandler?(.togglePlayPause) }
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [
            NSNumber(value: BayaanPlaybackConstants.lockScreenSeekIntervalSeconds),
        ]
        let skipFwdTarget = Self.addRemoteTarget(center.skipForwardCommand) { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval
                ?? BayaanPlaybackConstants.lockScreenSeekIntervalSeconds
            Task { @MainActor [weak self] in
                guard let self else { return }
                let cur = self.remoteSeekBaseMs
                let next = cur + UInt64(max(0, interval) * 1000.0)
                self.remoteHandler?(.seekTo(positionMs: next))
            }
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [
            NSNumber(value: BayaanPlaybackConstants.lockScreenSeekIntervalSeconds),
        ]
        let skipBackTarget = Self.addRemoteTarget(center.skipBackwardCommand) { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval
                ?? BayaanPlaybackConstants.lockScreenSeekIntervalSeconds
            Task { @MainActor [weak self] in
                guard let self else { return }
                let cur = self.remoteSeekBaseMs
                let delta = UInt64(max(0, interval) * 1000.0)
                let prev = cur > delta ? cur - delta : 0
                self.remoteHandler?(.seekTo(positionMs: prev))
            }
            return .success
        }
        let scrubTarget = Self.addRemoteTarget(center.changePlaybackPositionCommand) { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let ms = UInt64(max(0.0, posEvent.positionTime) * 1000.0)
            Task { @MainActor [weak self] in self?.remoteHandler?(.seekTo(positionMs: ms)) }
            return .success
        }
        center.changePlaybackRateCommand.supportedPlaybackRates =
            BayaanPlaybackConstants.playbackSpeeds.map { NSNumber(value: $0) }
        let rateTarget = Self.addRemoteTarget(center.changePlaybackRateCommand) { [weak self] event in
            guard let rateEvent = event as? MPChangePlaybackRateCommandEvent else {
                return .commandFailed
            }
            let clamped = max(0.5, min(2.0, rateEvent.playbackRate))
            Task { @MainActor [weak self] in self?.remoteHandler?(.setRate(rate: clamped)) }
            return .success
        }
        let repeatTarget = Self.addRemoteTarget(center.changeRepeatModeCommand) { [weak self] event in
            guard let repEvent = event as? MPChangeRepeatModeCommandEvent else {
                return .commandFailed
            }
            let mapped: RepeatMode = switch repEvent.repeatType {
            case .off: .off
            case .one: .one
            case .all: .all
            @unknown default: .off
            }
            Task { @MainActor [weak self] in self?.remoteHandler?(.setRepeatMode(mode: mapped)) }
            return .success
        }

        observerCleanup.remoteCommandTargets = [
            (center.playCommand, playTarget),
            (center.pauseCommand, pauseTarget),
            (center.togglePlayPauseCommand, toggleTarget),
            (center.skipForwardCommand, skipFwdTarget),
            (center.skipBackwardCommand, skipBackTarget),
            (center.changePlaybackPositionCommand, scrubTarget),
            (center.changePlaybackRateCommand, rateTarget),
            (center.changeRepeatModeCommand, repeatTarget),
        ]

        if !carMode {
            attachTrackCommandTargetsIfNeeded()
        }
    }

    public func execute(effect: AudioEffect) {
        switch effect {
        case let .loadAndPlay(source, track, startPositionMs, playbackRate):
            configureAudioSessionIfAvailable()
            let player = playerFor(source)
            let clampedRate = max(0.5, min(2.0, playbackRate))
            if source != .ambient {
                loadGeneration &+= 1
                hasRetriedCurrentLoad = false
                hasConfirmedPlayingForCurrentLoad = false
                isReportingBuffering = false
                isAwaitingInitialSeekForPlay = false
                lastPlayCommandUptimeNs = DispatchTime.now().uptimeNanoseconds
                failureRetryTask?.cancel()
                failureRetryTask = nil
                activePrimarySource = source
                isPrimaryPlaybackActive = true
                wasPlayingBeforeInterruption = false
                desiredPlaybackRate = clampedRate
            }
            guard let url = BayaanAudioURLResolver.resolvePlayableURL(
                for: track,
                unkeyedRewayatId: track.reciterId.flatMap { unkeyedRewayatId?($0) },
                recordedDownload: recordedDownload?(track),
                documentsDirectory: documentsDirectory,
                bundledDataRoots: bundledDataRoots
            ) else {
                if source != .ambient {
                    isPrimaryPlaybackActive = false
                    delegate?.audioBackendDidEncounterError("Invalid audio URL: \(track.url)")
                }
                return
            }
            if source != .ambient {
                activePrimaryURL = url
                activePrimaryStartMs = startPositionMs
                lastKnownPositionMs = startPositionMs
                isAwaitingInitialSeekForPlay = startPositionMs > 0
            }
            let item = AVPlayerItem(url: url)
            item.audioTimePitchAlgorithm = .timeDomain
            if source != .ambient {
                observePrimaryItemStatus(item, generation: loadGeneration)
            }
            player.replaceCurrentItem(with: item)
            if source != .ambient && startPositionMs > 0 {
                // Hold playback until `.readyToPlay` completes the exact seek so audio never
                // plays an audible snippet of 0:00 before jumping to `startPositionMs`.
                player.pause()
            } else {
                if startPositionMs > 0 {
                    let target = CMTime(value: Int64(startPositionMs), timescale: 1000)
                    player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                }
                player.playImmediately(atRate: clampedRate)
            }

        case let .loadPaused(source, track, startPositionMs, playbackRate):
            let player = playerFor(source)
            let clampedRate = max(0.5, min(2.0, playbackRate))
            if source != .ambient {
                loadGeneration &+= 1
                hasRetriedCurrentLoad = false
                hasConfirmedPlayingForCurrentLoad = false
                isReportingBuffering = false
                isAwaitingInitialSeekForPlay = false
                failureRetryTask?.cancel()
                failureRetryTask = nil
                isPrimaryPlaybackActive = false
                wasPlayingBeforeInterruption = false
                desiredPlaybackRate = clampedRate
            }
            guard let url = BayaanAudioURLResolver.resolvePlayableURL(
                for: track,
                unkeyedRewayatId: track.reciterId.flatMap { unkeyedRewayatId?($0) },
                recordedDownload: recordedDownload?(track),
                documentsDirectory: documentsDirectory,
                bundledDataRoots: bundledDataRoots
            ) else {
                return
            }
            if source != .ambient {
                activePrimarySource = source
                activePrimaryURL = url
                activePrimaryStartMs = startPositionMs
                lastKnownPositionMs = startPositionMs
            }
            let item = AVPlayerItem(url: url)
            item.audioTimePitchAlgorithm = .timeDomain
            if source != .ambient {
                observePrimaryItemStatus(item, generation: loadGeneration)
            }
            player.replaceCurrentItem(with: item)
            if startPositionMs > 0 {
                let target = CMTime(value: Int64(startPositionMs), timescale: 1000)
                player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
            }
            player.pause()

        case let .pause(source):
            if source != .ambient {
                isPrimaryPlaybackActive = false
                hasConfirmedPlayingForCurrentLoad = false
                isReportingBuffering = false
                isAwaitingInitialSeekForPlay = false
                failureRetryTask?.cancel()
                failureRetryTask = nil
            }
            playerFor(source).pause()

        case let .resume(source):
            configureAudioSessionIfAvailable()
            if source != .ambient {
                lastPlayCommandUptimeNs = DispatchTime.now().uptimeNanoseconds
                hasConfirmedPlayingForCurrentLoad = false
                isPrimaryPlaybackActive = true
                wasPlayingBeforeInterruption = false
                let player = playerFor(source)
                // If a cold-launch restored paused item failed while offline (or was purged),
                // transparently reload it from `activePrimaryURL` at `lastKnownPositionMs` when Play is tapped.
                if (player.currentItem == nil || player.currentItem?.status == .failed),
                   let reloadURL = activePrimaryURL
                {
                    loadGeneration &+= 1
                    hasRetriedCurrentLoad = false
                    hasConfirmedPlayingForCurrentLoad = false
                    failureRetryTask?.cancel()
                    failureRetryTask = nil
                    activePrimaryStartMs = lastKnownPositionMs
                    isAwaitingInitialSeekForPlay = lastKnownPositionMs > 0
                    let item = AVPlayerItem(url: reloadURL)
                    item.audioTimePitchAlgorithm = .timeDomain
                    observePrimaryItemStatus(item, generation: loadGeneration)
                    player.replaceCurrentItem(with: item)
                    if lastKnownPositionMs > 0 {
                        player.pause()
                    } else {
                        player.playImmediately(atRate: desiredPlaybackRate)
                    }
                } else if isAwaitingInitialSeekForPlay && activePrimaryStartMs > 0 {
                    // Initial seek is still pending `.readyToPlay`; let the ready handler start playback.
                    player.pause()
                } else {
                    player.playImmediately(atRate: desiredPlaybackRate)
                }
            } else {
                playerFor(source).play()
            }

        case let .seekToMs(source, positionMs):
            if source != .ambient {
                lastKnownPositionMs = positionMs
                if isAwaitingInitialSeekForPlay {
                    activePrimaryStartMs = positionMs
                }
            }
            let target = CMTime(value: Int64(positionMs), timescale: 1000)
            playerFor(source).seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)

        case let .stop(source):
            let player = playerFor(source)
            player.pause()
            if source != .ambient {
                loadGeneration &+= 1
                hasConfirmedPlayingForCurrentLoad = false
                isReportingBuffering = false
                isAwaitingInitialSeekForPlay = false
                failureRetryTask?.cancel()
                failureRetryTask = nil
                activePrimaryURL = nil
                lastKnownPositionMs = 0
                itemStatusObservation?.invalidate()
                itemStatusObservation = nil
                isPrimaryPlaybackActive = false
                wasPlayingBeforeInterruption = false
            }
            player.replaceCurrentItem(with: nil)
            if source == activePrimarySource { activePrimarySource = nil }

        case let .setPlaybackRate(source, rate):
            let clampedRate = max(0.5, min(2.0, rate))
            let player = playerFor(source)
            if source != .ambient {
                desiredPlaybackRate = clampedRate
                // Setting a rate starts AVPlayer, which must wait for the pending start seek.
                if isAwaitingInitialSeekForPlay { return }
            }
            if player.rate > 0 || (source != .ambient && isPrimaryPlaybackActive) {
                player.rate = clampedRate
            }

        case let .setAmbientVolume(volume):
            ambientPlayer.volume = min(1.0, max(0.0, volume))

        case let .updateLockScreen(metadata, capabilities):
            lastLockScreenMetadata = metadata
            lastCapabilities = capabilities
            publishNowPlaying(metadata: metadata, capabilities: capabilities)

        case .clearLockScreen:
            nowPlayingGeneration &+= 1
            artworkTask?.cancel()
            artworkTask = nil
            lastLockScreenMetadata = nil
            lastCapabilities = RemoteCapabilities()
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            let center = MPRemoteCommandCenter.shared()
            center.playCommand.isEnabled = false
            center.pauseCommand.isEnabled = false
            if !carMode {
                center.nextTrackCommand.isEnabled = false
                center.previousTrackCommand.isEnabled = false
            }
            center.changePlaybackPositionCommand.isEnabled = false
            center.skipForwardCommand.isEnabled = false
            center.skipBackwardCommand.isEnabled = false
            center.changePlaybackRateCommand.isEnabled = false
        }
    }

    public func currentPositionMs() -> UInt64 {
        let seconds = primaryPlayer.currentTime().seconds
        guard seconds.isFinite && seconds >= 0 else { return 0 }
        return UInt64(seconds * 1000.0)
    }

    /// The lock screen can show a paused track while the player is empty or still holds another source's item.
    private var remoteSeekBaseMs: UInt64 {
        if let shown = lastLockScreenMetadata,
           primaryPlayer.currentItem == nil || shown.source != activePrimarySource {
            return shown.positionMs
        }
        return currentPositionMs()
    }

    private func playerFor(_ source: AudioSourceKind) -> AVPlayer {
        source == .ambient ? ambientPlayer : primaryPlayer
    }

    private func configureAudioSessionIfAvailable() {
        if audioSessionCoordinator.currentMode != .playback
            || audioSessionCoordinator.sessionNeedsReactivation
            || !audioSessionCoordinator.isSessionActive {
            audioSessionCoordinator.apply(mode: .playback, synchronous: false)
        }
    }

    private func observePrimaryItemStatus(_ item: AVPlayerItem, generation: UInt64) {
        itemStatusObservation?.invalidate()
        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            let status = observedItem.status
            let durationSec = observedItem.duration.seconds
            let errorMessage = observedItem.error?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self,
                      self.loadGeneration == generation,
                      self.primaryPlayer.currentItem === observedItem
                else { return }
                switch status {
                case .readyToPlay:
                    self.failureRetryTask?.cancel()
                    self.failureRetryTask = nil
                    let durationMs: UInt64? = (durationSec.isFinite && durationSec > 0)
                        ? UInt64(durationSec * 1000.0)
                        : nil
                    if self.activePrimaryStartMs > 0 {
                        let startMs = self.activePrimaryStartMs
                        self.activePrimaryStartMs = 0
                        let shouldStartAfterSeek = self.isAwaitingInitialSeekForPlay && self.isPrimaryPlaybackActive
                        let observedItemId = ObjectIdentifier(observedItem)
                        let target = CMTime(value: Int64(startMs), timescale: 1000)
                        self.primaryPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                            Task { @MainActor [weak self] in
                                guard let self,
                                      self.loadGeneration == generation,
                                      self.primaryPlayer.currentItem.map(ObjectIdentifier.init) == observedItemId
                                else { return }
                                self.isAwaitingInitialSeekForPlay = false
                                if shouldStartAfterSeek && self.isPrimaryPlaybackActive {
                                    self.lastPlayCommandUptimeNs = DispatchTime.now().uptimeNanoseconds
                                    self.primaryPlayer.playImmediately(atRate: self.desiredPlaybackRate)
                                }
                            }
                        }
                    } else {
                        self.isAwaitingInitialSeekForPlay = false
                        if self.isPrimaryPlaybackActive && abs(self.primaryPlayer.rate - self.desiredPlaybackRate) > 0.01 {
                            self.primaryPlayer.rate = self.desiredPlaybackRate
                        }
                    }
                    self.delegate?.audioBackendDidBecomeReady(durationMs: durationMs)
                case .failed:
                    self.isAwaitingInitialSeekForPlay = false
                    let shouldSurfaceFailure = self.isPrimaryPlaybackActive
                        && self.audioSessionCoordinator.currentMode != .micCapture
                    guard shouldSurfaceFailure else {
                        self.isPrimaryPlaybackActive = false
                        return
                    }
                    // Retry once after `RETRY_AFTER_FAILURE_MS` (1500 ms, `audio_contract_reference.json:127`)
                    // before declaring a fatal load error so transient hiccups or immediate pause/mic handovers
                    // never clobber playback state.
                    if !self.hasRetriedCurrentLoad, let retryURL = self.activePrimaryURL {
                        self.hasRetriedCurrentLoad = true
                        let startMs = self.activePrimaryStartMs
                        let rate = self.desiredPlaybackRate
                        self.failureRetryTask?.cancel()
                        self.failureRetryTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: BayaanPlaybackConstants.retryAfterFailureMs * 1_000_000)
                            guard !Task.isCancelled,
                                  let self,
                                  self.loadGeneration == generation,
                                  self.isPrimaryPlaybackActive,
                                  self.audioSessionCoordinator.currentMode != .micCapture
                            else { return }
                            let retryItem = AVPlayerItem(url: retryURL)
                            retryItem.audioTimePitchAlgorithm = .timeDomain
                            self.activePrimaryStartMs = startMs
                            self.isAwaitingInitialSeekForPlay = startMs > 0
                            self.observePrimaryItemStatus(retryItem, generation: generation)
                            self.primaryPlayer.replaceCurrentItem(with: retryItem)
                            if startMs > 0 {
                                self.primaryPlayer.pause()
                            } else {
                                self.primaryPlayer.playImmediately(atRate: rate)
                            }
                        }
                        return
                    }
                    self.isPrimaryPlaybackActive = false
                    self.delegate?.audioBackendDidEncounterError(
                        errorMessage ?? "Unable to load recitation audio."
                    )
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }
    }

    private func installPrimaryPlayerObservers() {
        observerCleanup.detachTimeObserver()
        timeControlObservation?.invalidate()
        timeControlObservation = nil

        observerCleanup.player = primaryPlayer
        let interval = CMTime(
            seconds: BayaanPlaybackConstants.highPrecisionObserverIntervalSeconds,
            preferredTimescale: 1000
        )
        observerCleanup.timeToken = primaryPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                let seconds = time.seconds
                guard seconds.isFinite && seconds >= 0 else { return }
                let ms = UInt64(seconds * 1000.0)
                self.lastKnownPositionMs = ms
                let durationSec = self.primaryPlayer.currentItem?.duration.seconds ?? .nan
                let durationMs: UInt64? = (durationSec.isFinite && durationSec > 0) ? UInt64(durationSec * 1000.0) : nil
                self.delegate?.audioBackendDidUpdatePosition(ms: ms, durationMs: durationMs)
            }
        }

        // Observe buffering, external OS pauses & external rate resets (`audio_contract_reference.json:136,157,418`).
        timeControlObservation = primaryPlayer.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let controlStatus = player.timeControlStatus
            let liveRate = player.rate
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Drop stale queued KVO callbacks superseded by a newer AVPlayer state (prevents
                // rapid Play/Pause taps from triggering false external pauses or state flicker).
                guard self.primaryPlayer.timeControlStatus == controlStatus else { return }
                let currentSec = self.primaryPlayer.currentTime().seconds
                let durationSec = self.primaryPlayer.currentItem?.duration.seconds ?? .nan
                self.handleTimeControlStatusChange(
                    controlStatus,
                    liveRate: liveRate,
                    currentSeconds: currentSec,
                    durationSeconds: durationSec,
                    hasCurrentItem: self.primaryPlayer.currentItem != nil
                )
            }
        }
    }

    /// Pure EOF pause guard matching `MushafAudioService.ts:53-56` (`END_GUARD_S = 0.5`).
    public static func isAtAudioEnd(currentSeconds: Double, durationSeconds: Double) -> Bool {
        durationSeconds.isFinite
            && durationSeconds > 0
            && currentSeconds.isFinite
            && currentSeconds >= durationSeconds - BayaanPlaybackConstants.eofEndGuardSeconds
    }

    internal func handleTimeControlStatusChange(
        _ controlStatus: AVPlayer.TimeControlStatus,
        liveRate: Float,
        currentSeconds: Double,
        durationSeconds: Double,
        hasCurrentItem: Bool
    ) {
        switch controlStatus {
        case .waitingToPlayAtSpecifiedRate:
            guard isPrimaryPlaybackActive else { return }
            if !isReportingBuffering {
                isReportingBuffering = true
                delegate?.audioBackendDidChangeBuffering(true)
            }
        case .playing:
            hasConfirmedPlayingForCurrentLoad = true
            if isReportingBuffering {
                isReportingBuffering = false
                delegate?.audioBackendDidChangeBuffering(false)
            }
            if abs(liveRate - desiredPlaybackRate) > 0.02 {
                primaryPlayer.rate = desiredPlaybackRate
            }
        case .paused:
            if isReportingBuffering {
                isReportingBuffering = false
                delegate?.audioBackendDidChangeBuffering(false)
            }
            let nowNs = DispatchTime.now().uptimeNanoseconds
            let elapsedSincePlayMs = nowNs >= lastPlayCommandUptimeNs
                ? (nowNs - lastPlayCommandUptimeNs) / 1_000_000
                : 0
            // `MushafAudioService.ts:50-56, 512` (`MAJOR-3`): within `END_GUARD_S` (0.5s) of
            // EOF, `timeControlStatus == .paused` is natural item completion preceding
            // `AVPlayerItemDidPlayToEndTime`, NOT an external OS pause.
            let atEnd = Self.isAtAudioEnd(
                currentSeconds: currentSeconds,
                durationSeconds: durationSeconds
            )
            if isPrimaryPlaybackActive,
               !isAwaitingInitialSeekForPlay,
               hasCurrentItem,
               !atEnd,
               hasConfirmedPlayingForCurrentLoad || elapsedSincePlayMs >= 1_000,
               !audioSessionCoordinator.isInterrupted,
               audioSessionCoordinator.currentMode != .micCapture {
                isPrimaryPlaybackActive = false
                delegate?.audioBackendDidPauseExternally()
            }
        @unknown default:
            break
        }
    }

    private func rebuildPlayersAfterMediaServicesReset() {
        let wasPlaying = isPrimaryPlaybackActive
        let resumeURL = activePrimaryURL
        let resumePosMs = max(lastKnownPositionMs, activePrimaryStartMs)
        let rate = desiredPlaybackRate

        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        observerCleanup.detachTimeObserver()

        primaryPlayer.pause()
        ambientPlayer.pause()

        let freshPrimary = AVPlayer()
        freshPrimary.automaticallyWaitsToMinimizeStalling = true
        self.primaryPlayer = freshPrimary
        self.ambientPlayer = AVPlayer()
        self.mediaServicesRebuildCount &+= 1

        installPrimaryPlayerObservers()

        if let resumeURL {
            loadGeneration &+= 1
            hasConfirmedPlayingForCurrentLoad = false
            activePrimaryStartMs = resumePosMs
            let shouldPlayAfterReset = wasPlaying && audioSessionCoordinator.currentMode != .micCapture
            isAwaitingInitialSeekForPlay = shouldPlayAfterReset && resumePosMs > 0
            let item = AVPlayerItem(url: resumeURL)
            item.audioTimePitchAlgorithm = .timeDomain
            observePrimaryItemStatus(item, generation: loadGeneration)
            freshPrimary.replaceCurrentItem(with: item)
            if shouldPlayAfterReset {
                lastPlayCommandUptimeNs = DispatchTime.now().uptimeNanoseconds
                if resumePosMs > 0 {
                    freshPrimary.pause()
                } else {
                    freshPrimary.playImmediately(atRate: rate)
                }
            } else {
                if resumePosMs > 0 {
                    let target = CMTime(value: Int64(resumePosMs), timescale: 1000)
                    freshPrimary.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                }
                freshPrimary.pause()
            }
        }

        if let meta = self.lastLockScreenMetadata {
            self.publishNowPlaying(metadata: meta, capabilities: self.lastCapabilities)
        }
    }

    private func installPlaybackObservers() {
        installPrimaryPlayerObservers()

        let endObs = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            let itemId = (note.object as? AVPlayerItem).map(ObjectIdentifier.init)
            Task { @MainActor in
                if let itemId, let cur = self.primaryPlayer.currentItem, ObjectIdentifier(cur) == itemId {
                    self.delegate?.audioBackendDidFinishCurrentItem()
                }
            }
        }
        observerCleanup.notificationTokens.append(endObs)

        let failEndObs = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            let itemId = (note.object as? AVPlayerItem).map(ObjectIdentifier.init)
            let errMsg = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
                ?? "Playback stopped unexpectedly."
            Task { @MainActor in
                if let itemId, let cur = self.primaryPlayer.currentItem, ObjectIdentifier(cur) == itemId {
                    let shouldSurfaceFailure = self.isPrimaryPlaybackActive
                        && self.audioSessionCoordinator.currentMode != .micCapture
                    self.isPrimaryPlaybackActive = false
                    if shouldSurfaceFailure {
                        self.delegate?.audioBackendDidEncounterError(errMsg)
                    }
                }
            }
        }
        observerCleanup.notificationTokens.append(failEndObs)

        observerCleanup.sessionCoordinator = audioSessionCoordinator
        observerCleanup.sessionListenerToken = audioSessionCoordinator.addEventListener { [weak self] event in
            guard let self else { return }
            switch event {
            case .interruptionBegan:
                let activelyPlaying = self.audioSessionCoordinator.currentMode == .playback
                    && (self.isPrimaryPlaybackActive
                        || self.primaryPlayer.rate > 0
                        || self.primaryPlayer.timeControlStatus == .playing)
                self.wasPlayingBeforeInterruption = activelyPlaying
                if activelyPlaying {
                    self.remoteHandler?(.pause)
                }
            case .oldDeviceUnavailable:
                // Headphones disconnected -> pause cleanly and NEVER auto-resume.
                self.wasPlayingBeforeInterruption = false
                let activelyPlaying = self.audioSessionCoordinator.currentMode == .playback
                    && (self.isPrimaryPlaybackActive
                        || self.primaryPlayer.rate > 0
                        || self.primaryPlayer.timeControlStatus == .playing)
                if activelyPlaying {
                    self.remoteHandler?(.pause)
                }
            case let .interruptionEnded(shouldResume):
                let shouldResumePlayback = shouldResume
                    && self.wasPlayingBeforeInterruption
                    && self.audioSessionCoordinator.currentMode != .micCapture
                self.wasPlayingBeforeInterruption = false
                if shouldResumePlayback {
                    self.remoteHandler?(.play)
                    if abs(self.desiredPlaybackRate - 1.0) > 0.01 {
                        self.remoteHandler?(.setRate(rate: self.desiredPlaybackRate))
                    }
                }
            case .mediaServicesReset:
                self.wasPlayingBeforeInterruption = false
                self.rebuildPlayersAfterMediaServicesReset()
            }
        }

        // Fallback execution of Rust unified audio effects when no `BayaanAudioPlayer` owns this backend,
        // plus immediate clearing of interruption-resume state whenever exclusive mic capture activates.
        observerCleanup.transitionListenerToken = audioSessionCoordinator.addTransitionListener { [weak self] transition in
            guard let self else { return }
            if transition.micActive {
                self.wasPlayingBeforeInterruption = false
                self.isPrimaryPlaybackActive = false
                self.failureRetryTask?.cancel()
                self.failureRetryTask = nil
            }
            guard self.delegate == nil else { return }
            self.applyUnifiedEffectsFallback(transition.effects)
        }
    }

    private func applyUnifiedEffectsFallback(_ effects: [UnifiedAudioEffect]) {
        for effect in effects {
            switch effect {
            case let .coordinator(audioEffect):
                execute(effect: audioEffect)
            case let .pauseChannel(channel):
                switch channel {
                case .main: execute(effect: .pause(source: .main))
                case .mushaf: execute(effect: .pause(source: .mushaf))
                case .adhkar: execute(effect: .pause(source: .adhkar))
                case .word, .micActive, .idle: break
                }
            case let .mushafPlayer(mushafEffect):
                switch mushafEffect {
                case .pausePlayer: execute(effect: .pause(source: .mushaf))
                case .stopPlayer: execute(effect: .stop(source: .mushaf))
                default: break
                }
            default:
                break
            }
        }
    }

    // MARK: - MPNowPlayingInfoCenter & MPRemoteCommandCenter Parity

    private func publishNowPlaying(metadata: LockScreenMetadata, capabilities: RemoteCapabilities) {
        nowPlayingGeneration &+= 1
        let generation = nowPlayingGeneration
        artworkTask?.cancel()
        artworkTask = nil

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: metadata.title,
            MPMediaItemPropertyArtist: metadata.artist,
            MPMediaItemPropertyAlbumTitle: metadata.album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(metadata.positionMs) / 1000.0,
            MPNowPlayingInfoPropertyPlaybackRate: metadata.isPlaying ? Double(metadata.playbackRate) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(metadata.playbackRate),
        ]
        if metadata.durationMs > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = Double(metadata.durationMs) / 1000.0
        }
        if #available(iOS 17.0, macOS 14.0, *) {
            info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
        }

        if let cachedArtwork = resolveImmediateArtwork(for: metadata) {
            info[MPMediaItemPropertyArtwork] = cachedArtwork
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        applyRemoteCommandState(metadata: metadata, capabilities: capabilities)

        // Load remote or uncached bundled artwork asynchronously, updating ONLY if generation still matches.
        if info[MPMediaItemPropertyArtwork] == nil,
           let artworkUrl = metadata.artworkUrl,
           isLoadableArtworkURL(artworkUrl) {
            let cacheKey = artworkUrl as NSString
            artworkTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let loaded = await self.loadArtworkAsync(urlString: artworkUrl)
                guard !Task.isCancelled, self.nowPlayingGeneration == generation, let artwork = loaded else {
                    return
                }
                self.artworkCache.setObject(artwork, forKey: cacheKey)
                var updated = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? info
                updated[MPMediaItemPropertyArtwork] = artwork
                MPNowPlayingInfoCenter.default().nowPlayingInfo = updated
            }
        }
    }

    private func applyRemoteCommandState(metadata: LockScreenMetadata, capabilities: RemoteCapabilities) {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = capabilities.canPlay
        center.pauseCommand.isEnabled = capabilities.canPause
        center.changePlaybackPositionCommand.isEnabled = capabilities.canSeek
        if !carMode {
            let expectedRates = BayaanPlaybackConstants.playbackSpeeds.map { NSNumber(value: $0) }
            if center.changePlaybackRateCommand.supportedPlaybackRates != expectedRates {
                center.changePlaybackRateCommand.supportedPlaybackRates = expectedRates
            }
        }
        center.changePlaybackRateCommand.isEnabled = (metadata.source == .main || metadata.source == .mushaf)

        let mpRepeat: MPRepeatType = switch currentRepeatMode {
        case .off, .ayahRange: .off
        case .one: .one
        case .all: .all
        }
        center.changeRepeatModeCommand.currentRepeatType = mpRepeat
        center.changeRepeatModeCommand.isEnabled = (metadata.source == .main)

        // Per `audio_contract_reference.json`:
        // - Main (phone): show ±10s seek forward/backward when `canSeek && !carMode`
        // - Main (carMode), Mushaf, Adhkar: hide ±10s seek buttons
        let showSeekButtons = capabilities.canSeek && metadata.source == .main && !carMode
        center.skipForwardCommand.isEnabled = showSeekButtons
        center.skipBackwardCommand.isEnabled = showSeekButtons

        // Per `audio_contract_reference.json` (`LockScreenService.ts` + `MediaController.swift` patch):
        // - In CarPlay (`carMode == true`): detach backend's `nextTrackCommand`/`previousTrackCommand`
        //   targets so CarPlay owns them exclusively (zero double-skip), while STILL keeping
        //   `isEnabled` synchronized with Rust's authoritative `capabilities` across Main, Mushaf,
        //   and Adhkar (`MAJOR-5`).
        // - In Adhkar Play-All (non-CarPlay): attach targets and apply explicit Rust `adhkarTrackControls`.
        // - In Adhkar single-dhikr (non-CarPlay): detach targets and disable next/previous.
        if carMode {
            detachTrackCommandTargets()
            switch metadata.source {
            case .main, .mushaf, .adhkar:
                center.nextTrackCommand.isEnabled = capabilities.canNext
                center.previousTrackCommand.isEnabled = capabilities.canPrevious
            case .ambient:
                break
            }
            return
        }

        switch metadata.source {
        case .adhkar:
            if let controls = adhkarTrackControls {
                attachTrackCommandTargetsIfNeeded()
                center.nextTrackCommand.isEnabled = controls.next
                center.previousTrackCommand.isEnabled = controls.previous
            } else {
                detachTrackCommandTargets()
                center.nextTrackCommand.isEnabled = false
                center.previousTrackCommand.isEnabled = false
            }
        case .main, .mushaf:
            attachTrackCommandTargetsIfNeeded()
            center.nextTrackCommand.isEnabled = capabilities.canNext
            center.previousTrackCommand.isEnabled = capabilities.canPrevious
        case .ambient:
            break
        }
    }

    /// Rejects bare drawable names, `data:` URIs, and empty strings (`audio_contract_reference.json:631`).
    private func isLoadableArtworkURL(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.hasPrefix("https://") || lower.hasPrefix("http://") || lower.hasPrefix("file://")
    }

    private func resolveImmediateArtwork(for metadata: LockScreenMetadata) -> MPMediaItemArtwork? {
        if let rawUrl = metadata.artworkUrl,
           let cached = artworkCache.object(forKey: rawUrl as NSString) {
            return cached
        }
        if metadata.source == .adhkar {
            if let img = BayaanAssetResolver.shared.adhkarImage(named: metadata.album, maxPixelSize: 360) {
                let art = Self.makeMediaItemArtwork(img)
                artworkCache.setObject(art, forKey: "adhkar:\(metadata.album)" as NSString)
                return art
            }
        } else if let img = BayaanAssetResolver.shared.cachedReciterPortrait(name: metadata.artist, maxPixelSize: 360) {
            let art = Self.makeMediaItemArtwork(img)
            artworkCache.setObject(art, forKey: "reciter:\(metadata.artist)" as NSString)
            return art
        }
        return nil
    }

    private func loadArtworkAsync(urlString: String) async -> MPMediaItemArtwork? {
        guard let url = URL(string: urlString) else { return nil }
        let data: Data? = await Task.detached(priority: .utility) {
            if url.isFileURL {
                return try? Data(contentsOf: url)
            }
            var req = URLRequest(url: url)
            req.timeoutInterval = 8
            return (try? await URLSession.shared.data(for: req))?.0
        }.value
        guard let data else { return nil }
        #if os(iOS)
        guard let image = UIImage(data: data) else { return nil }
        return Self.makeMediaItemArtwork(image)
        #elseif os(macOS)
        guard let image = NSImage(data: data) else { return nil }
        return Self.makeMediaItemArtwork(image)
        #endif
    }

    /// Constructed in a `nonisolated` context so Swift 6 NEVER infers `@MainActor` isolation on
    /// `MPMediaItemArtwork`'s `requestHandler` (which MediaPlayer invokes on its internal background
    /// `*/accessQueue` when serializing Now Playing info to MediaRemote).
    private nonisolated static func makeMediaItemArtwork(_ image: BayaanPlatformImage) -> MPMediaItemArtwork {
        #if os(iOS)
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        #elseif os(macOS)
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        #endif
    }
}

// MARK: - Observable SwiftUI Audio Controller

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

/// Thin observable SwiftUI playback controller driven by Rust's `UnifiedAudioState`,
/// `TimingNumberingService`, `LocalTimestampCacheDb` (`timestamps_v5.db`), `AmbientSoundsMixer`,
/// and `BayaanAudioSessionCoordinator`.
///
/// Zero queue/repeat/timing-numbering business logic is duplicated in Swift; all arbitration,
/// #503 lock-screen handover, shuffle/repeat/sleep-timer state, and rewayah numbering execute in Rust.
#if os(iOS)
/// Thread-safe iOS background-task guard ensuring async SQLite listening-history & session flushes
/// complete reliably before iOS suspends the process (`D6-10`).
private final class ListeningFlushBackgroundTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var taskId: UIBackgroundTaskIdentifier = .invalid

    @MainActor
    func begin() {
        let id = UIApplication.shared.beginBackgroundTask(withName: "com.bayaan.flushListeningProgress") { [weak self] in
            Task { @MainActor in
                self?.end()
            }
        }
        lock.lock()
        taskId = id
        lock.unlock()
    }

    @MainActor
    func end() {
        lock.lock()
        let id = taskId
        taskId = .invalid
        lock.unlock()
        if id != .invalid {
            UIApplication.shared.endBackgroundTask(id)
        }
    }
}
#endif

@MainActor
@Observable
public final class BayaanAudioPlayer: AudioPlaybackDelegate {
    public static let sessionPersistenceKey = "bayaan.mainPlayerSession.v1"
    public static let repeatModePrefKey = "player.repeatMode"
    public static let followAlongPrefKey = "follow-along-store"
    public static let sleepTimerPrefKey = "player.sleepTimer"
    /// Discrete playback state observed by views (`status`, `currentTrack`, `queueIndex`,
    /// `repeatMode`, `playbackRate`, `activeSource`, `durationMs`, etc.) with `positionMs`
    /// normalized to `0` so continuous position ticks NEVER mutate `BayaanAudioPlayer`'s
    /// `@Observable` registrar.
    private var discretePlaybackState: PlaybackState = .idle
    @ObservationIgnored private var livePositionMs: UInt64 = 0
    /// Standalone observable clock read ONLY by leaf scrubber & mini-player progress views.
    @ObservationIgnored public let timeClock = PlaybackTimeClock()

    /// Authoritative current playback state (exact live `positionMs` from Rust, while
    /// SwiftUI `@Observable` tracking triggers ONLY on discrete state changes).
    public var playbackState: PlaybackState {
        let base = discretePlaybackState
        return PlaybackState(
            activeSource: base.activeSource,
            status: base.status,
            currentTrack: base.currentTrack,
            positionMs: livePositionMs,
            durationMs: base.durationMs,
            playbackRate: base.playbackRate,
            repeatMode: base.repeatMode,
            queueIndex: base.queueIndex,
            queueLen: base.queueLen,
            errorMessage: base.errorMessage
        )
    }

    public private(set) var capabilities: RemoteCapabilities = RemoteCapabilities()
    @ObservationIgnored public private(set) var lockScreen: LockScreenMetadata?
    @ObservationIgnored public private(set) var lastEffects: [AudioEffect] = []

    // M4 Unified Channel, Mushaf, Adhkar, CarPlay & Queue State (Projected from Rust)
    public private(set) var activeChannel: AudioChannelKind = .idle
    public private(set) var mushafState: MushafPlaybackSnapshotModel = .idle
    public private(set) var adhkarSession: AdhkarSessionStateModel?
    public private(set) var adhkarTrackControls: TrackControlsModel?
    public private(set) var carMode: Bool = false
    public private(set) var isShuffled: Bool = false
    public private(set) var selectedSleepTimerOption: String?

    // Rich Full Player & Sheet State
    public private(set) var queueTracks: [AudioTrack] = []
    @ObservationIgnored public private(set) var activeTrackDurationMs: UInt64 = 0
    public private(set) var sleepTimerMode: SleepTimerMode = .off
    /// Live 1 Hz remaining seconds (read ONLY by `SleepTimerSheet` live countdown pill).
    public private(set) var sleepTimerRemainingSeconds: Int?
    /// Explicit active flag decoupled from 1 Hz `sleepTimerRemainingSeconds` ticks so
    /// `FullPlayerView`, `TabletPlayerLayout`, and `SleepTimerMenu` NEVER rebuild at 1 Hz.
    public private(set) var isSleepTimerActive: Bool = false
    /// Rounded-up minutes (`ceil(sec / 60)`) when `>= 60s` (changes at most once per minute).
    public private(set) var sleepTimerDisplayMinutes: Int?
    /// Sub-minute remaining seconds (`1...59`) when `< 60s` (`nil` while `>= 60s`).
    public private(set) var sleepTimerSubMinuteSeconds: Int?
    /// Wall-clock deadline for an active countdown sleep timer (persisted across launches).
    public private(set) var sleepTimerDeadline: Date?
    public var repeatStudio: VerseRepeatStudioConfig = VerseRepeatStudioConfig()
    public var followAlongEnabled: Bool = true {
        didSet {
            if oldValue != followAlongEnabled {
                persistFollowAlongEnabled(followAlongEnabled)
            }
        }
    }
    public private(set) var currentSurahTimestamps: [AyahTimestamp] = []
    public private(set) var currentAyahTimestamp: AyahTimestamp?
    public private(set) var currentRawTimings: [RawAyahTimingModel] = []
    public private(set) var currentSurahMapping: SurahTimingMappingModel?
    public private(set) var currentMappedAyah: MappedAyahTimingModel?
    public private(set) var currentWordSegment: WordTimingSegmentModel?
    public private(set) var isInBasmalaIntro: Bool = false
    public private(set) var lovedTrackIDs: Set<String> = []
    public private(set) var isBuffering: Bool = false
    /// Debounced spinner flag preventing transient 30–180 ms `AVPlayer` play/resume buffer spin-up
    /// from flashing a spinner between Play and Pause states.
    public private(set) var showBufferingSpinner: Bool = false
    @ObservationIgnored private var bufferingSpinnerTask: Task<Void, Never>?

    // User-Facing Notices & Toasts (`PlaybackFailureNotice`, Rewayah Switch/Fallback, Untracked Surah)
    public private(set) var activeNotice: AudioNoticeModel?
    public private(set) var lastRewayahNotice: AudioNoticeModel?
    public private(set) var playbackFailureMessage: String?
    public private(set) var playbackFailureCounter: Int = 0
    public private(set) var lastMushafErrorMessage: String?
    public var onNoticeEmitted: (@MainActor (AudioNoticeModel) -> Void)?

    /// Rewayah of the Mushaf reader, whose numbering verse labels and units use while Mushaf audio plays.
    public var displayedMushafRewayah: RewayahId = .hafs

    /// Rewayah whose verse numbers the timing mapping is expressed in: the full player shows Main's text
    /// in the track's own rewayah, whatever the Mushaf reader is set to.
    private var timingDisplayRewayah: RewayahId {
        guard discretePlaybackState.activeSource == .main,
              let track = discretePlaybackState.currentTrack
        else { return displayedMushafRewayah }
        if let trackRewayahCache, trackRewayahCache.trackId == track.id {
            return trackRewayahCache.rewayah
        }
        let rewayah = resolvedRewayah(for: track).rewayah
        trackRewayahCache = (trackId: track.id, rewayah: rewayah)
        return rewayah
    }

    /// Optional callback for tests or custom surfaces to inject clock time (ms) for failure debouncing.
    public var clockMsProvider: () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
    /// Timeout for parallel set-level timing votes (`SET_CLASS_VOTE_TIMEOUT_MS = 5000`).
    public var timingVoteTimeoutNs: UInt64 = BayaanPlaybackConstants.timingSetVoteTimeoutNs
    /// Optional injectable fetcher for set-level timing vote sample surahs (defaults to `downloadExecutor`).
    public var timingVoteSampleFetcher: (@Sendable (_ rewayatId: String, _ surah: UInt16) async throws -> String)?

    // Connected 7-track Ambient Mixer
    public let ambientMixer: AmbientSoundsMixer

    public let engine: any BayaanEngineProtocol
    private let backend: any AudioExecutionBackend
    public let downloadExecutor: BayaanDownloadExecutor?
    public let isReadOnlyPreview: Bool
    private let audioSessionCoordinator: BayaanAudioSessionCoordinator
    private let documentsDirectory: URL
    private let bundledDataRoots: [URL]
    private let transitionCleanup = PlayerTransitionCleanupBox()
    private var isApplyingOwnTransition: Bool = false
    private var sleepTimerTask: Task<Void, Never>?
    @ObservationIgnored private var sleepTimerLastSyncedMs: Int64 = 0
    @ObservationIgnored private var persistedPlaybackRate: Float = 1.0
    @ObservationIgnored private var persistedRepeatMode: RepeatMode = .off
    @ObservationIgnored private var isHydratingPreferences: Bool = false
    private struct LoadedTimestampsKey: Equatable {
        let surah: UInt16
        let rewayahId: String
        let reciterId: String?
    }

    private var timestampsTask: Task<Void, Never>?
    private var sampleSurahsTask: Task<Void, Never>?
    @ObservationIgnored private var lastRequestedTimestampsKey: LoadedTimestampsKey?
    @ObservationIgnored private var timestampsLoadGeneration: UInt64 = 0
    @ObservationIgnored
    private(set) var failedTimestampsRequest: (rewayahId: String, surah: UInt16, reciterRewayahName: String?)?
    private var activeRewayatIdForTimings: String?
    @ObservationIgnored public private(set) var activeReciterRewayahNameForTimings: String?
    private var activeMushafReciterId: String?
    private var mushafReciterRewayahName: String?
    /// Rewayat id that the current timings and mapping belong to.
    @ObservationIgnored private var loadedTimingsRewayatId: String?
    @ObservationIgnored private var trackRewayahCache: (trackId: String, rewayah: RewayahId)?

    /// The item in the one `AVPlayer` that Main, Mushaf and Adhkar share.
    private struct LoadedPrimaryItem {
        let source: AudioSourceKind
        let trackId: String
    }

    @ObservationIgnored private var loadedPrimary: LoadedPrimaryItem?
    @ObservationIgnored private var lastMushafTrack: AudioTrack?
    private var activeSurahCachedInRust: Bool = false
    private var activeTrackId: String?
    private var currentWordSegmentsByAyah: [UInt16: [WordTimingSegmentModel]] = [:]
    private var lastPlaybackFailureToastMs: Int64 = 0
    private var lastCoordinatorPositionSyncMs: UInt64 = 0
    private var lastCarAyahLabel: String?
    private var previousPrimaryPlaying: Bool = false
    private var persistedLovedSurahs: [FavoriteSurahRecord] = []

    // Rapid-tap ±15s seek accumulation (`PENDING_SEEK_MS = 3000`, `seekBy.ts:9-76`).
    private var pendingSeekTargetMs: UInt64?
    private var pendingSeekAtMs: Int64 = 0
    private var pendingSeekTrackId: String?
    // Deferred initial seek surah when Repeat Studio starts on an uncached surah with `fromAyah > 1` (`MAJOR-4`).
    private var pendingRepeatStudioInitialSeekSurah: UInt16?

    // Authoritative listening position persistence & auto-resume (`recentlyPlayedStore.ts` & `playerStore.ts` parity).
    private struct PersistedMainPlayerSession: Codable, Sendable {
        let tracks: [AudioTrack]
        let currentIndex: UInt32
        let positionMs: UInt64
        let durationMs: UInt64
        let playbackRate: Float
        let repeatModeRaw: String
        let updatedAtMs: Int64
    }

    @ObservationIgnored
    private let historyPersistQueue = DispatchQueue(label: "com.bayaan.history.persist", qos: .utility)
    @ObservationIgnored
    private let sessionPersistenceDefaults: UserDefaults
    @ObservationIgnored
    private let sessionPersistenceKey: String
    @ObservationIgnored
    private var savedPositionsByKey: [String: UInt64] = [:]
    @ObservationIgnored
    private var hasHydratedSavedPositions: Bool = false
    @ObservationIgnored
    private var lastHistoryPersistMs: UInt64 = 0
    @ObservationIgnored
    private var lastHistoryPersistTrackId: String?
    @ObservationIgnored
    private var lastHistoryPersistWallMs: Int64 = 0
    @ObservationIgnored
    private var suppressLockScreenForSilentRestore: Bool = false
    /// The session restored at launch has not been played yet, so it stays off the lock screen.
    @ObservationIgnored
    private var silentRestoreAwaitingPlay: Bool = false
    @ObservationIgnored
    private var hasRestoredPersistedSession: Bool = false

    private struct PersistedSleepTimer: Codable, Sendable {
        let mode: String
        let minutes: Int?
        let deadlineEpochMs: Int64?
    }

    private final class PlayerTransitionCleanupBox: @unchecked Sendable {
        var coordinator: BayaanAudioSessionCoordinator?
        var token: UUID?
        var willTerminateObserver: NSObjectProtocol?
        var didEnterBackgroundObserver: NSObjectProtocol?
        var willEnterForegroundObserver: NSObjectProtocol?
        deinit {
            if let coordinator, let token {
                coordinator.removeTransitionListener(token)
            }
            if let willTerminateObserver {
                NotificationCenter.default.removeObserver(willTerminateObserver)
            }
            if let didEnterBackgroundObserver {
                NotificationCenter.default.removeObserver(didEnterBackgroundObserver)
            }
            if let willEnterForegroundObserver {
                NotificationCenter.default.removeObserver(willEnterForegroundObserver)
            }
        }
    }

    /// Main's loaded track, also while Mushaf or Adhkar owns playback; `nil` once Main is stopped.
    public private(set) var mainPlayerTrack: AudioTrack?
    public private(set) var isMiniPlayerVisible: Bool = false
    public private(set) var currentTrackSummary: AudioTrack?
    public private(set) var currentPlaybackStatus: PlaybackStatus = .idle
    public private(set) var currentPlaybackRate: Float = 1.0
    public private(set) var currentRepeatMode: RepeatMode = .off
    public private(set) var currentQueueIndex: UInt32 = 0
    public private(set) var currentQueueLen: UInt32 = 0

    private func syncMiniPlayerMetadata(from state: PlaybackState) {
        // Production RN Bayaan parity (`app/(tabs)/_layout.tsx` & `2026-10-13-adhkar-playback-design.md`):
        // Quran MiniPlayer / FloatingPlayer / TabletDockedPlayer ONLY renders for the Quran `.main`
        // player — NEVER for `.adhkar` (dedicated Home card, Adhkar bar & reader controls) and NEVER
        // for `.mushaf` (dedicated `MushafToolbarView`).
        let nextVisible = state.currentTrack != nil
            && state.activeSource == .main
            && state.currentTrack?.source == .main
            && state.status != .idle
        if isMiniPlayerVisible != nextVisible {
            isMiniPlayerVisible = nextVisible
        }
        if currentTrackSummary != state.currentTrack {
            currentTrackSummary = state.currentTrack
        }
        if currentPlaybackStatus != state.status {
            currentPlaybackStatus = state.status
        }
        updateBufferingSpinnerDebounce()
        let effectiveRate = (state.activeSource == nil) ? persistedPlaybackRate : state.playbackRate
        if abs(currentPlaybackRate - effectiveRate) > 0.0001 {
            currentPlaybackRate = effectiveRate
        }
        let effectiveRepeat = (state.activeSource == nil) ? persistedRepeatMode : state.repeatMode
        if currentRepeatMode != effectiveRepeat {
            currentRepeatMode = effectiveRepeat
        }
        if currentQueueIndex != state.queueIndex {
            currentQueueIndex = state.queueIndex
        }
        if currentQueueLen != state.queueLen {
            currentQueueLen = state.queueLen
        }
    }

    private func syncMainPlayerTrack(from state: PlaybackState, effects: [AudioEffect]) {
        var next = mainPlayerTrack
        if state.activeSource == .main {
            next = state.status == .idle ? nil : state.currentTrack
        } else {
            for effect in effects {
                switch effect {
                case let .loadAndPlay(source, track, _, _) where source == .main:
                    next = track
                case let .loadPaused(source, track, _, _) where source == .main:
                    next = track
                case .stop(source: .main):
                    next = nil
                default:
                    break
                }
            }
        }
        if mainPlayerTrack != next {
            mainPlayerTrack = next
        }
    }

    /// Rust loads nothing for Main while another source owns playback, so after a change to Main's queue
    /// no effect may name its track.
    private func syncCuedMainTrack() {
        guard !isMainPlayerActive, let snapshot = try? engine.audioQueueSnapshot(source: .main) else { return }
        let index = Int(snapshot.currentIndex)
        let next = snapshot.tracks.indices.contains(index) ? snapshot.tracks[index] : nil
        if mainPlayerTrack != next {
            mainPlayerTrack = next
        }
    }

    /// `true` while Main owns playback, so `currentPlaybackStatus` and `timeClock` describe `mainPlayerTrack`.
    public var isMainPlayerActive: Bool {
        discretePlaybackState.activeSource == .main
    }

    /// Hands playback back to Main's loaded track, pausing Mushaf or Adhkar audio.
    public func activateMainPlayer() {
        guard mainPlayerTrack != nil, !isMainPlayerActive else { return }
        dispatch(.activateSource(source: .main))
    }

    public func playMainPlayer() {
        activateMainPlayer()
        dispatch(.play)
    }

    /// Closes Main without touching Mushaf or Adhkar audio that is playing.
    public func stopMainPlayer() {
        if isMainPlayerActive {
            dispatch(.stop)
        } else {
            clearQueue(source: .main)
        }
    }

    public var isActivelyPlaying: Bool {
        currentPlaybackStatus == .playing
            || currentPlaybackStatus == .buffering
            || (isBuffering && currentPlaybackStatus != .paused && currentPlaybackStatus != .idle && currentPlaybackStatus != .ended)
    }

    /// A paused reader session stays `active` while Main or adhkar plays, so ownership needs the channel too.
    private func mushafOwnsPlayback(_ channel: AudioChannelKind, _ state: MushafPlaybackSnapshotModel) -> Bool {
        channel == .mushaf && state.active
    }

    private var readerOwnsPlayback: Bool {
        mushafOwnsPlayback(activeChannel, mushafState)
    }

    public var activeVerseKey: VerseKey? {
        if isInBasmalaIntro {
            return nil
        }
        if currentSurahMapping?.mode == .disabled {
            return nil
        }
        if let mapped = currentMappedAyah, mapped.primaryHafsAyah > 0 {
            return VerseKey(surah: mapped.surah, ayah: mapped.primaryHafsAyah)
        }
        if let ts = currentAyahTimestamp, ts.ayahNumber > 0 {
            return VerseKey(surah: ts.surahNumber, ayah: ts.ayahNumber)
        }
        if readerOwnsPlayback,
           mushafState.numberingMode != .disabled,
           mushafState.currentSurah > 0,
           mushafState.currentAyah > 0 {
            return VerseKey(surah: mushafState.currentSurah, ayah: mushafState.currentAyah)
        }
        return nil
    }

    private func effectiveDiscreteState(_ state: PlaybackState) -> PlaybackState {
        let effectiveRate = (state.activeSource == nil) ? persistedPlaybackRate : state.playbackRate
        let effectiveRepeat = (state.activeSource == nil) ? persistedRepeatMode : state.repeatMode
        return PlaybackState(
            activeSource: state.activeSource,
            status: state.status,
            currentTrack: state.currentTrack,
            positionMs: 0,
            durationMs: state.durationMs,
            playbackRate: effectiveRate,
            repeatMode: effectiveRepeat,
            queueIndex: state.queueIndex,
            queueLen: state.queueLen,
            errorMessage: state.errorMessage
        )
    }

    private func setPlaybackState(_ next: PlaybackState, immediateClock: Bool = false) {
        livePositionMs = next.positionMs
        let discrete = effectiveDiscreteState(next)
        if discretePlaybackState != discrete {
            discretePlaybackState = discrete
        }
        let effDur = max(activeTrackDurationMs, next.durationMs)
        timeClock.update(positionMs: next.positionMs, durationMs: effDur, immediate: immediateClock)
    }

    public var effectiveDurationMs: UInt64 {
        max(activeTrackDurationMs, discretePlaybackState.durationMs)
    }

    public var progress: Double {
        let dur = effectiveDurationMs
        guard dur > 0 else { return 0 }
        return min(1.0, max(0.0, Double(livePositionMs) / Double(dur)))
    }

    public var isFollowAlongAvailable: Bool {
        if let mapping = currentSurahMapping, mapping.mode == .disabled {
            return false
        }
        if readerOwnsPlayback {
            return mushafState.hasTimestamps && mushafState.numberingMode != .disabled
        }
        return !currentSurahTimestamps.isEmpty
    }

    /// Exact `origin/develop` playback speed presets sourced from Rust.
    public var playbackSpeedPresets: PlaybackSpeedPresetsModel {
        engine.audioPlaybackSpeedPresets()
    }

    /// App-wide state-change callback so `AdhkarPlaybackCoordinator` observes every status, channel,
    /// and track change (including Play-All auto-advance & Lock Screen Next/Prev skips) regardless
    /// of which SwiftUI tab is currently mounted.
    @ObservationIgnored
    public var onUnifiedStateChanged: ((BayaanAudioPlayer) -> Void)?

    /// One-shot initial start position applied cleanly when `.loadAndPlay` or `.loadPaused` executes
    /// (guarantees `?t=<seconds>` deep-link & restored Adhkar positions seek reliably on `.readyToPlay`).
    @ObservationIgnored
    private var pendingInitialStartPositionMs: UInt64 = 0

    /// Exact `origin/develop` sleep timer presets sourced from Rust.
    public var sleepTimerPresets: SleepTimerPresetsModel {
        engine.audioSleepTimerPresets()
    }

    public init(
        engine: any BayaanEngineProtocol,
        backend: (any AudioExecutionBackend)? = nil,
        ambientMixer: AmbientSoundsMixer? = nil,
        downloadExecutor: BayaanDownloadExecutor? = nil,
        audioSessionCoordinator: BayaanAudioSessionCoordinator = .shared,
        documentsDirectory: URL = BayaanAudioURLResolver.defaultDocumentsDirectory(),
        bundledDataRoots: [URL] = BayaanAudioURLResolver.defaultBundledDataRoots(),
        sessionPersistenceDefaults: UserDefaults = .standard,
        sessionPersistenceKey: String = BayaanAudioPlayer.sessionPersistenceKey,
        isReadOnlyPreview: Bool = false
    ) {
        self.engine = engine
        self.documentsDirectory = documentsDirectory
        self.bundledDataRoots = bundledDataRoots
        self.sessionPersistenceDefaults = sessionPersistenceDefaults
        self.sessionPersistenceKey = sessionPersistenceKey
        self.isReadOnlyPreview = isReadOnlyPreview
        let resolvedBackend = backend ?? AVFoundationAudioBackend(
            audioSessionCoordinator: audioSessionCoordinator,
            documentsDirectory: documentsDirectory,
            bundledDataRoots: bundledDataRoots
        )
        self.backend = resolvedBackend
        let resolvedMixer = ambientMixer ?? AmbientSoundsMixer(
            enableAudioHardware: !isReadOnlyPreview,
            audioSessionCoordinator: audioSessionCoordinator
        )
        self.ambientMixer = resolvedMixer
        self.downloadExecutor = downloadExecutor
        self.audioSessionCoordinator = audioSessionCoordinator

        // Hydrate persisted playback speed, repeat mode, and follow-along toggle BEFORE initial state sync.
        hydratePlayerPreferencesFromEngine()

        let initialState = engine.audioState()
        setPlaybackState(initialState, immediateClock: true)
        syncMiniPlayerMetadata(from: initialState)

        if !isReadOnlyPreview {
            resolvedMixer.bindEngine(engine)

            if let avBackend = resolvedBackend as? AVFoundationAudioBackend {
                avBackend.delegate = self
                avBackend.unkeyedRewayatId = { [engine] reciterId in
                    Self.unkeyedRewayatId(ofReciter: reciterId, engine: engine)
                }
                avBackend.recordedDownload = { [downloadExecutor] track in
                    guard let surah = track.surah, let reciterId = track.reciterId else { return nil }
                    return downloadExecutor?.localSurahAudioURLIfDownloaded(
                        reciterId: reciterId,
                        rewayatId: track.rewayahId,
                        surah: surah
                    )
                }
            }
            resolvedBackend.configureRemoteCommands { [weak self] command in
                self?.handleRemoteCommand(command)
            }
            transitionCleanup.coordinator = audioSessionCoordinator
            transitionCleanup.token = audioSessionCoordinator.addTransitionListener { [weak self] transition in
                self?.applyUnifiedTransition(transition)
            }
            #if os(iOS)
            transitionCleanup.willTerminateObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.flushListeningProgress(synchronous: true)
                }
            }
            transitionCleanup.didEnterBackgroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.flushListeningProgress(synchronous: false)
                }
            }
            transitionCleanup.willEnterForegroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.syncSleepTimerWithWallClock()
                    self?.retryFailedTimestampsIfNeeded()
                }
            }
            #endif
        }

        refreshLovedTracksFromEngine()

        if let snapshot = try? engine.audioUnifiedSnapshotM4() {
            syncPublishedState(from: snapshot)
        }

        if !isReadOnlyPreview {
            restorePersistedSleepTimerIfNeeded()
        }
    }

    private static func unkeyedRewayatId(ofReciter reciterId: String, engine: any BayaanEngineProtocol) -> String? {
        (try? engine.reciter(id: reciterId))?.rewayat.first?.id
    }

    /// The downloaded file of a recitation: the one its download record names, else the one named after it.
    private func downloadedSurahURL(surah: UInt16, reciterId: String, rewayatId: String?) -> URL? {
        downloadExecutor?.localSurahAudioURLIfDownloaded(reciterId: reciterId, rewayatId: rewayatId, surah: surah)
            ?? BayaanAudioURLResolver.resolveOfflineSurahURL(
                surah: surah,
                reciterId: reciterId,
                rewayatId: rewayatId,
                unkeyedRewayatId: Self.unkeyedRewayatId(ofReciter: reciterId, engine: engine),
                documentsDirectory: documentsDirectory
            )
    }

    /// Parses persisted `"follow-along-store"` supporting both RN Zustand JSON
    /// (`{"state":{"followAlongEnabled":false}}`) and simple boolean string values.
    public static func parseFollowAlongPreference(_ raw: String?) -> Bool? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        switch trimmed.lowercased() {
        case "1", "true", "yes": return true
        case "0", "false", "no": return false
        default: break
        }
        if let data = trimmed.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            let state = (json["state"] as? [String: Any]) ?? json
            if let flag = state["followAlongEnabled"] as? Bool {
                return flag
            }
            if let num = state["followAlongEnabled"] as? NSNumber {
                return num.boolValue
            }
        }
        return nil
    }

    private func hydratePlayerPreferencesFromEngine() {
        isHydratingPreferences = true
        defer { isHydratingPreferences = false }

        if let settings = try? engine.getAppSettings() {
            let speed = settings.playbackSpeed
            if speed.isFinite && speed >= 0.5 && speed <= 2.0 {
                persistedPlaybackRate = speed
            }
        }
        if let rawRepeat = (try? engine.getPreference(key: Self.repeatModePrefKey)) ?? nil {
            if let parsedRepeat = RepeatMode(rawValue: rawRepeat.trimmingCharacters(in: .whitespacesAndNewlines)),
               parsedRepeat != .ayahRange
            {
                persistedRepeatMode = parsedRepeat
            }
        } else if let rnSettings = rnPlayerState()?["settings"] as? [String: Any] {
            switch rnSettings["repeatMode"] as? String {
            case "queue": persistedRepeatMode = .all
            case "track": persistedRepeatMode = .one
            default: break
            }
        }
        if let rawFollowAlong = (try? engine.getPreference(key: Self.followAlongPrefKey)) ?? nil,
           let parsedFollowAlong = Self.parseFollowAlongPreference(rawFollowAlong)
        {
            followAlongEnabled = parsedFollowAlong
        }
    }

    private func persistPlaybackSpeedToEngine(_ rate: Float) {
        guard !isReadOnlyPreview, !isHydratingPreferences else { return }
        let clamped = min(2.0, max(0.5, rate))
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(playbackSpeed: clamped))
    }

    private func persistRepeatModeToEngine(_ mode: RepeatMode) {
        guard !isReadOnlyPreview, !isHydratingPreferences, mode != .ayahRange else { return }
        let nowMs = clockMsProvider()
        try? engine.setPreference(key: Self.repeatModePrefKey, value: mode.rawValue, updatedAtMs: nowMs)
    }

    private func persistFollowAlongEnabled(_ enabled: Bool) {
        guard !isReadOnlyPreview, !isHydratingPreferences else { return }
        let payload: [String: Any] = [
            "state": ["followAlongEnabled": enabled],
            "version": 1,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8)
        else { return }
        let nowMs = clockMsProvider()
        try? engine.setPreference(key: Self.followAlongPrefKey, value: json, updatedAtMs: nowMs)
    }

    private func persistSleepTimerPreference(_ record: PersistedSleepTimer) {
        guard !isReadOnlyPreview, !isHydratingPreferences else { return }
        guard let data = try? JSONEncoder().encode(record),
              let json = String(data: data, encoding: .utf8)
        else { return }
        let nowMs = clockMsProvider()
        try? engine.setPreference(key: Self.sleepTimerPrefKey, value: json, updatedAtMs: nowMs)
    }

    private func clearSleepTimerPreference() {
        guard !isReadOnlyPreview else { return }
        _ = try? engine.deletePreference(key: Self.sleepTimerPrefKey)
    }

    private func restorePersistedSleepTimerIfNeeded() {
        guard !isReadOnlyPreview else { return }
        guard let raw = (try? engine.getPreference(key: Self.sleepTimerPrefKey)) ?? nil,
              !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let persisted = try? JSONDecoder().decode(PersistedSleepTimer.self, from: data)
        else { return }

        if persisted.mode == "endOfSurah" {
            setSleepTimerEndOfSurah()
            return
        }
        guard persisted.mode == "countdown", let deadlineMs = persisted.deadlineEpochMs else {
            clearSleepTimerPreference()
            return
        }
        let nowMs = clockMsProvider()
        guard deadlineMs > nowMs else {
            clearSleepTimerPreference()
            return
        }

        let remainingMs = UInt64(deadlineMs - nowMs)
        let roundedUpMinutes = max(1, min(240, Int(ceil(Double(remainingMs) / 60_000.0))))
        let fullBucketMs = UInt64(roundedUpMinutes) * 60_000
        sleepTimerDeadline = Date(timeIntervalSince1970: Double(deadlineMs) / 1000.0)
        sleepTimerLastSyncedMs = nowMs

        if let transition = try? engine.audioSetSleepTimerM4(mode: .minutes(UInt32(roundedUpMinutes))) {
            applyOwnedUnifiedTransition(transition)
            if fullBucketMs > remainingMs {
                let trimMs = fullBucketMs - remainingMs
                if let trimmed = try? engine.audioOnSleepTimerTick(elapsedMs: trimMs) {
                    syncPublishedState(from: trimmed)
                }
            }
        } else {
            let remSec = Int((remainingMs + 999) / 1000)
            sleepTimerMode = .countdown(minutes: roundedUpMinutes)
            sleepTimerRemainingSeconds = remSec
            isSleepTimerActive = remSec > 0
            if remSec >= 60 {
                sleepTimerDisplayMinutes = max(1, Int(ceil(Double(remSec) / 60.0)))
                sleepTimerSubMinuteSeconds = nil
            } else {
                sleepTimerDisplayMinutes = nil
                sleepTimerSubMinuteSeconds = remSec
            }
        }
        startSleepTimerPollingTask()
    }

    /// Stops playback and resets ALL cached/persisted player state (`Storage -> Clear Cache`, D1-01):
    /// active queue, session snapshot (`UserDefaults` + `UserDb`), in-memory saved positions,
    /// active sleep timer, playback speed -> `1.0`, and repeat mode -> `.off`.
    public func resetPlayerCacheState() {
        guard !isReadOnlyPreview else { return }

        if repeatStudio.isActive {
            stopVerseRepeatStudio()
        }
        cancelSleepTimer()

        persistedPlaybackRate = 1.0
        persistPlaybackSpeedToEngine(1.0)

        persistedRepeatMode = .off
        _ = try? engine.deletePreference(key: Self.repeatModePrefKey)

        dispatch(.stop)
        clearQueue(source: .main)

        // Ensure all previously queued async history/session writes finish before clearing keys.
        historyPersistQueue.sync {}

        sessionPersistenceDefaults.removeObject(forKey: sessionPersistenceKey)
        _ = try? engine.deletePreference(key: sessionPersistenceKey)
        // Otherwise the next launch would restore the queue and repeat mode of the RN app.
        _ = try? engine.deletePreference(key: "player-store")

        savedPositionsByKey.removeAll()
        hasHydratedSavedPositions = false
        lastHistoryPersistMs = 0
        lastHistoryPersistTrackId = nil
        lastHistoryPersistWallMs = 0
        hasRestoredPersistedSession = false
        activeTrackDurationMs = 0
        livePositionMs = 0

        let idleState = engine.audioState()
        setPlaybackState(idleState, immediateClock: true)
        syncMiniPlayerMetadata(from: idleState)
    }

    // MARK: - Unified Transition Execution & M3 Zero-Double-Load Echo Suppression

    /// Executes every playback-channel effect inside a Rust [`UnifiedAudioTransition`]
    /// (e.g. `setMicActive(true)` pausing active `AVPlayer`, stopping word audio, pausing ambient
    /// soundscapes, and clearing Lock Screen / Now Playing metadata). Duplicate async observer
    /// echoes are deterministically suppressed inside [`BayaanAudioSessionCoordinator`].
    public func applyUnifiedTransition(_ transition: UnifiedAudioTransition) {
        if isApplyingOwnTransition {
            return
        }
        executeUnifiedPlayerEffects(transition, resetLastEffectsWhenEmpty: false)
        reloadTimestampsIfTrackChanged(for: transition)
    }

    /// Synchronously applies a player-originated [`UnifiedAudioTransition`] with strict M3 ordering:
    /// 1. Registers the transition inside `audioSessionCoordinator.applyOwnedEffects` so any async
    ///    `CoordinatorEngineObserver` echo is deterministically dropped across ALL listeners and
    ///    `AVAudioSession` (zero double `.loadAndPlay`, zero active-mic session reconfiguration).
    /// 2. Broadcasts coordination effects (`.stopRecitation`, `.stopWord`, `.pauseAllAmbient`)
    ///    and `AVAudioSession` mode transitions through `audioSessionCoordinator` FIRST while
    ///    deferring `BayaanAudioPlayer`'s own `.coordinator` playback effects — guaranteeing
    ///    `IosRecitationController` stops `AVAudioEngine` BEFORE `AVAudioSession` switches to `.playback`.
    /// 3. Executes `.coordinator` & `.mushafPlayer` playback effects ONCE.
    private func applyOwnedUnifiedTransition(_ transition: UnifiedAudioTransition) {
        isApplyingOwnTransition = true
        audioSessionCoordinator.applyOwnedEffects(from: transition)
        isApplyingOwnTransition = false

        executeUnifiedPlayerEffects(transition, resetLastEffectsWhenEmpty: true)
        reloadTimestampsIfTrackChanged(for: transition)
    }

    /// Reloads Follow-Along timestamps whenever a `.main` transition advances or skips to a new
    /// `(surah, rewayahId, reciterId)` (e.g. `.skipNext`, `.skipPrevious`, EOF auto-advance,
    /// queue removal, or lock-screen skip), preserving generation cancellation safety on rapid skips.
    private func reloadTimestampsIfTrackChanged(for transition: UnifiedAudioTransition) {
        guard transition.playbackState.activeSource == .main,
              !mushafOwnsPlayback(transition.activeChannel, transition.mushafState),
              let track = transition.playbackState.currentTrack,
              track.source == .main,
              let surah = track.surah,
              let rw = track.rewayahId,
              !rw.isEmpty
        else {
            return
        }
        let key = LoadedTimestampsKey(surah: surah, rewayahId: rw, reciterId: track.reciterId)
        guard lastRequestedTimestampsKey != key else { return }
        let rwName = track.reciterId.flatMap { timingRewayahName(reciterId: $0, rewayahId: rw) }
        loadLiveTimestamps(rewayahId: rw, surah: surah, seekToAyah: nil, reciterRewayahName: rwName)
    }

    private func syncPublishedState(from transition: UnifiedAudioTransition) {
        let previousTrackId = self.activeTrackId
        let nextTrack = transition.playbackState.currentTrack
        let nextTrackId = nextTrack?.id

        if self.activeChannel != transition.activeChannel {
            self.activeChannel = transition.activeChannel
        }
        setPlaybackState(transition.playbackState, immediateClock: true)
        syncMiniPlayerMetadata(from: transition.playbackState)
        syncMainPlayerTrack(
            from: transition.playbackState,
            effects: transition.effects.compactMap { effect in
                if case let .coordinator(audioEffect) = effect { return audioEffect }
                return nil
            }
        )
        if self.mushafState != transition.mushafState {
            self.mushafState = transition.mushafState
        }
        if self.adhkarSession != transition.adhkarSession {
            self.adhkarSession = transition.adhkarSession
        }
        if self.adhkarTrackControls != transition.adhkarTrackControls {
            self.adhkarTrackControls = transition.adhkarTrackControls
        }
        if self.carMode != transition.carMode {
            self.carMode = transition.carMode
        }
        if self.capabilities != transition.capabilities {
            self.capabilities = transition.capabilities
        }
        if self.lockScreen != transition.lockScreen {
            self.lockScreen = transition.lockScreen
        }

        // Track change cleanup: clear stale per-surah mapping/timings & rapid-seek target,
        // and sync persisted loved state for the newly active track.
        if nextTrackId != previousTrackId {
            self.activeTrackId = nextTrackId
            self.pendingSeekTargetMs = nil
            self.pendingSeekTrackId = nil
            if !mushafOwnsPlayback(transition.activeChannel, transition.mushafState) {
                let nextSurah = nextTrack?.surah
                let currentTimingsSurah = self.currentSurahTimestamps.first?.surahNumber
                    ?? self.currentSurahMapping?.surah
                let nextRewayat = nextTrack?.rewayahId
                if nextTrack == nil
                    || nextSurah != currentTimingsSurah
                    || nextRewayat != self.loadedTimingsRewayatId {
                    resetTrackTimingState()
                    if nextRewayat != self.activeRewayatIdForTimings {
                        self.activeRewayatIdForTimings = nextRewayat
                        self.activeReciterRewayahNameForTimings = nextTrack.flatMap { trk in
                            guard let rw = trk.rewayahId, !rw.isEmpty else { return nil }
                            return resolveReciterRewayahNameForTimings(explicit: nil, rewayahId: rw)
                        }
                    }
                }
            }
            if let nextTrack {
                syncLovedIDForTrack(nextTrack)
            }
        }

        // Sync sleep timer projection from Rust with strict equality guards so 1 Hz countdown ticks
        // NEVER trigger spurious `@Observable` rebuilds in `FullPlayerView` / `TabletPlayerLayout` / `SleepTimerMenu`.
        let nextTimerMode: SleepTimerMode
        let nextRemainingSeconds: Int?
        let nextTimerActive: Bool
        let nextDisplayMinutes: Int?
        let nextSubMinuteSeconds: Int?
        if let rustTimer = transition.sleepTimer {
            switch rustTimer.mode {
            case .endOfSurah:
                nextTimerMode = .endOfSurah
                nextRemainingSeconds = nil
                nextTimerActive = true
                nextDisplayMinutes = nil
                nextSubMinuteSeconds = nil
            case let .minutes(minutes):
                nextTimerMode = .countdown(minutes: Int(minutes))
                let remSec: Int? = rustTimer.remainingMs.map { Int(($0 + 999) / 1000) } ?? self.sleepTimerRemainingSeconds
                nextRemainingSeconds = remSec
                let sec = max(0, remSec ?? 0)
                nextTimerActive = sec > 0
                if sec >= 60 {
                    nextDisplayMinutes = max(1, Int(ceil(Double(sec) / 60.0)))
                    nextSubMinuteSeconds = nil
                } else if sec > 0 {
                    nextDisplayMinutes = nil
                    nextSubMinuteSeconds = sec
                } else {
                    nextDisplayMinutes = nil
                    nextSubMinuteSeconds = nil
                }
            }
        } else {
            if self.sleepTimerMode != .off {
                self.sleepTimerTask?.cancel()
                self.sleepTimerTask = nil
                self.sleepTimerDeadline = nil
                self.sleepTimerLastSyncedMs = 0
                self.clearSleepTimerPreference()
            }
            nextTimerMode = .off
            nextRemainingSeconds = nil
            nextTimerActive = false
            nextDisplayMinutes = nil
            nextSubMinuteSeconds = nil
        }

        if self.sleepTimerMode != nextTimerMode {
            self.sleepTimerMode = nextTimerMode
        }
        if self.sleepTimerRemainingSeconds != nextRemainingSeconds {
            self.sleepTimerRemainingSeconds = nextRemainingSeconds
        }
        if self.isSleepTimerActive != nextTimerActive {
            self.isSleepTimerActive = nextTimerActive
        }
        if self.sleepTimerDisplayMinutes != nextDisplayMinutes {
            self.sleepTimerDisplayMinutes = nextDisplayMinutes
        }
        if self.sleepTimerSubMinuteSeconds != nextSubMinuteSeconds {
            self.sleepTimerSubMinuteSeconds = nextSubMinuteSeconds
        }
        let nextSelectedOption: String? = transition.sleepTimer != nil
            ? ((try? engine.audioSelectedSleepTimerOption()) ?? nil)
            : nil
        if self.selectedSleepTimerOption != nextSelectedOption {
            self.selectedSleepTimerOption = nextSelectedOption
        }

        if mushafOwnsPlayback(transition.activeChannel, transition.mushafState),
           self.isInBasmalaIntro != transition.mushafState.inBasmalaIntro {
            self.isInBasmalaIntro = transition.mushafState.inBasmalaIntro
        }

        if self.repeatStudio.isActive,
           !mushafOwnsPlayback(transition.activeChannel, transition.mushafState),
           transition.playbackState.repeatMode != .ayahRange {
            self.repeatStudio.isActive = false
            self.pendingRepeatStudioInitialSeekSurah = nil
        }

        // Propagate CarPlay mode, Adhkar Next/Prev controls, and repeat mode to Lock Screen backend
        (backend as? any LockScreenContextAwareAudioBackend)?.updateLockScreenContext(
            carMode: transition.carMode,
            adhkarTrackControls: transition.adhkarTrackControls,
            repeatMode: transition.playbackState.repeatMode
        )

        // Surface Rust-emitted notices (rewayah switch/fallback, playback failure, untracked surah)
        if !transition.notices.isEmpty {
            handleRustNotices(transition.notices)
        }

        onUnifiedStateChanged?(self)
    }

    private func resetTrackTimingState() {
        timestampsLoadGeneration &+= 1
        lastRequestedTimestampsKey = nil
        timestampsTask?.cancel()
        timestampsTask = nil
        sampleSurahsTask?.cancel()
        sampleSurahsTask = nil
        failedTimestampsRequest = nil
        activeSurahCachedInRust = false
        pendingRepeatStudioInitialSeekSurah = nil
        clearLoadedTimings()
    }

    private func clearLoadedTimings() {
        loadedTimingsRewayatId = nil
        trackRewayahCache = nil
        if !currentSurahTimestamps.isEmpty {
            currentSurahTimestamps = []
        }
        if currentAyahTimestamp != nil {
            currentAyahTimestamp = nil
        }
        if !currentRawTimings.isEmpty {
            currentRawTimings = []
        }
        if currentSurahMapping != nil {
            currentSurahMapping = nil
        }
        if currentMappedAyah != nil {
            currentMappedAyah = nil
        }
        if currentWordSegment != nil {
            currentWordSegment = nil
        }
        if !currentWordSegmentsByAyah.isEmpty {
            currentWordSegmentsByAyah.removeAll()
        }
        if isInBasmalaIntro {
            isInBasmalaIntro = false
        }
    }

    /// Runs `effect` and returns what was executed, or `nil` when it was dropped.
    ///
    /// Rust treats Main, Mushaf and Adhkar as separate players, but they share one `AVPlayer`. A source
    /// that resumes after another one used the player gets its own track reloaded at Rust's position, and
    /// effects for a source whose item is no longer loaded must not reach the item of the other source.
    /// - Parameter mushafTrack: the Mushaf session's own track, which `playback.currentTrack` never holds.
    private func executeOnBackend(
        _ effect: AudioEffect,
        playback: PlaybackState,
        mushafTrack: AudioTrack? = nil
    ) -> AudioEffect? {
        func holdsOtherSource(than source: AudioSourceKind) -> Bool {
            guard source != .ambient, let loadedPrimary else { return false }
            return loadedPrimary.source != source
        }

        var executed = effect
        switch effect {
        case let .loadAndPlay(source, track, _, _):
            if source != .ambient {
                loadedPrimary = LoadedPrimaryItem(source: source, trackId: track.id)
            }

        case let .loadPaused(source, track, _, _):
            if source != .ambient {
                if let owner = playback.activeSource, owner != source { return nil }
                loadedPrimary = LoadedPrimaryItem(source: source, trackId: track.id)
            }

        case let .resume(source):
            guard source != .ambient else { break }
            let expected = mushafTrack ?? (playback.activeSource == source ? playback.currentTrack : nil)
            if let expected {
                if loadedPrimary?.source != source || loadedPrimary?.trackId != expected.id {
                    loadedPrimary = LoadedPrimaryItem(source: source, trackId: expected.id)
                    executed = .loadAndPlay(
                        source: source,
                        track: expected,
                        startPositionMs: playback.positionMs,
                        playbackRate: playback.playbackRate
                    )
                }
            } else if holdsOtherSource(than: source) {
                return nil
            }

        case let .pause(source):
            if holdsOtherSource(than: source) { return nil }

        case let .seekToMs(source, _):
            if holdsOtherSource(than: source) { return nil }

        case let .setPlaybackRate(source, _):
            if holdsOtherSource(than: source) { return nil }

        case let .stop(source):
            if holdsOtherSource(than: source) { return nil }
            if source != .ambient {
                loadedPrimary = nil
            }

        case let .updateLockScreen(metadata, capabilities):
            executed = .updateLockScreen(metadata: presentedLockScreen(metadata), capabilities: capabilities)

        case .setAmbientVolume, .clearLockScreen:
            break
        }
        backend.execute(effect: executed)
        return executed
    }

    // MARK: - Lock Screen Text

    /// Rust's Mushaf title names the surah in English; the app shows the Arabic name when it is in Arabic
    /// (`mushafLockScreenTitle` in `LockScreenService.ts`). The verse is the controller's, which is already the
    /// new one when a skip has not reached the audio yet.
    private func presentedLockScreen(_ metadata: LockScreenMetadata) -> LockScreenMetadata {
        guard metadata.source == .mushaf, mushafState.active,
              let surah = try? engine.surah(number: mushafState.currentSurah)
        else { return metadata }
        var title = localizedSurahTitle(surah)
        if mushafState.hasTimestamps, let label = mushafState.currentVerseLabel {
            title += " · \(label)"
        }
        return LockScreenMetadata(
            source: metadata.source,
            title: title,
            artist: metadata.artist,
            album: metadata.album,
            artworkUrl: metadata.artworkUrl,
            durationMs: metadata.durationMs,
            positionMs: metadata.positionMs,
            isPlaying: metadata.isPlaying,
            playbackRate: metadata.playbackRate
        )
    }

    /// Live position of the active source; the player may be empty or hold another source's item.
    private var activeSourcePositionMs: UInt64 {
        guard loadedPrimary?.source == playbackState.activeSource else { return livePositionMs }
        let backendPos = backend.currentPositionMs()
        return backendPos > 0 ? backendPos : livePositionMs
    }

    private func executeUnifiedPlayerEffects(
        _ transition: UnifiedAudioTransition,
        resetLastEffectsWhenEmpty: Bool
    ) {
        syncPublishedState(from: transition)

        var executedCoordinatorEffects: [AudioEffect] = []
        var pausedSources: Set<AudioSourceKind> = []
        var sawExplicitAmbientEffect = false
        let batchHasMushafPause = transition.effects.contains { effect in
            if case .mushafPlayer(.pausePlayer) = effect { return true }
            return false
        }

        for effect in transition.effects {
            switch effect {
            case let .coordinator(audioEffect):
                if suppressLockScreenForSilentRestore, case .updateLockScreen = audioEffect {
                    continue
                }
                // Cueing Main during a Mushaf session emits Main's metadata although Mushaf keeps the lock screen.
                if case let .updateLockScreen(metadata, _) = audioEffect,
                   let owner = transition.lockScreen?.source,
                   owner != metadata.source {
                    continue
                }
                if case let .pause(source) = audioEffect {
                    guard pausedSources.insert(source).inserted else { continue }
                }
                let effectiveEffect = applyingPendingInitialStartPosition(to: audioEffect)
                if let executed = executeOnBackend(effectiveEffect, playback: transition.playbackState) {
                    executedCoordinatorEffects.append(executed)
                }

            case let .pauseChannel(channel):
                switch channel {
                case .main:
                    if pausedSources.insert(.main).inserted,
                       let executed = executeOnBackend(.pause(source: .main), playback: transition.playbackState) {
                        executedCoordinatorEffects.append(executed)
                    }
                case .mushaf:
                    if pausedSources.insert(.mushaf).inserted,
                       let executed = executeOnBackend(.pause(source: .mushaf), playback: transition.playbackState) {
                        executedCoordinatorEffects.append(executed)
                    }
                case .adhkar:
                    if pausedSources.insert(.adhkar).inserted,
                       let executed = executeOnBackend(.pause(source: .adhkar), playback: transition.playbackState) {
                        executedCoordinatorEffects.append(executed)
                    }
                case .word:
                    WordPronunciationPlayer.shared.stopPlaybackOnly()
                case .micActive, .idle:
                    break
                }

            case let .mushafPlayer(mushafEffect):
                executeMushafPlayerEffect(
                    mushafEffect,
                    mushafSnapshot: transition.mushafState,
                    playback: transition.playbackState,
                    keepPausedInBatch: batchHasMushafPause || transition.mushafState.paused,
                    pausedSources: &pausedSources,
                    executedCoordinatorEffects: &executedCoordinatorEffects
                )

            case .pauseAllAmbient:
                sawExplicitAmbientEffect = true
                // Mic-driven pause is gated inside `AmbientSoundsMixer.applyUnifiedTransition` via
                // `isPausedForMic` without wiping `isMasterEnabled`; only non-mic pauses (sleep timer)
                // run fade-out (skip if `AmbientSoundsMixer` already initiated fade-out on this transition).
                if !transition.micActive && ambientMixer.isMasterEnabled && !ambientMixer.isFadingOut {
                    ambientMixer.fadeOut(
                        durationMs: AmbientSoundsMixer.defaultFadeDurationMs,
                        disableAfter: false
                    )
                }

            case .stopAllAmbient:
                sawExplicitAmbientEffect = true
                if ambientMixer.isMasterEnabled || !ambientMixer.activeTracks.isEmpty {
                    ambientMixer.stopAll()
                }

            case .stopWord:
                WordPronunciationPlayer.shared.stopPlaybackOnly()

            case .setAmbientTrack:
                sawExplicitAmbientEffect = true

            case .configureAudioSession, .stopRecitation, .playWord:
                break
            }
        }

        if resetLastEffectsWhenEmpty || !executedCoordinatorEffects.isEmpty {
            if self.lastEffects != executedCoordinatorEffects {
                self.lastEffects = executedCoordinatorEffects
            }
        }

        // Sync ambient mixer with primary playback state (`pauseWithMain`) unless Rust already
        // issued an explicit ambient stop/pause/set/mic effect on this transition.
        if !sawExplicitAmbientEffect && !transition.micActive {
            let nowPrimaryPlaying = isPrimaryPlayingState(transition)
            let primaryEnded = transition.playbackState.status == .ended
            let primaryPaused = transition.playbackState.status == .paused
                || (transition.activeChannel == .mushaf && transition.mushafState.active && transition.mushafState.paused)
                || (transition.activeChannel == .idle && previousPrimaryPlaying)
            if primaryEnded {
                ambientMixer.syncWithPrimaryPlayback(isPrimaryPlaying: false, primaryDidEnd: true)
            } else if primaryPaused && (previousPrimaryPlaying || ambientMixer.isMasterEnabled) {
                ambientMixer.syncWithPrimaryPlayback(isPrimaryPlaying: false, primaryDidEnd: false)
            } else if nowPrimaryPlaying && (!previousPrimaryPlaying || ambientMixer.isPausedWithMain) {
                ambientMixer.syncWithPrimaryPlayback(isPrimaryPlaying: true, primaryDidEnd: false)
            }
            previousPrimaryPlaying = nowPrimaryPlaying
        } else {
            previousPrimaryPlaying = false
        }
    }

    private func isPrimaryPlayingState(_ transition: UnifiedAudioTransition) -> Bool {
        if transition.activeChannel == .mushaf && transition.mushafState.active {
            return !transition.mushafState.paused
        }
        return transition.playbackState.status == .playing
            || transition.playbackState.status == .buffering
            || transition.playbackState.status == .loading
    }

    private func executeMushafPlayerEffect(
        _ effect: MushafPlayerEffectModel,
        mushafSnapshot: MushafPlaybackSnapshotModel,
        playback: PlaybackState,
        keepPausedInBatch: Bool,
        pausedSources: inout Set<AudioSourceKind>,
        executedCoordinatorEffects: inout [AudioEffect]
    ) {
        switch effect {
        case let .fetchTimestamps(rewayatId, surah, _):
            fetchMushafTimestampsFromCdn(rewayatId: rewayatId, surah: surah)

        case let .fetchTimingVoteSamples(rewayatId, surahs, _):
            fetchMushafTimingVoteSamples(rewayatId: rewayatId, surahs: surahs)

        case let .loadSurahAudio(url, surah, ayah, seekMs, rate, reciterName, reciterId, autoPlay):
            let surahName: String = {
                guard let meta = try? engine.surah(number: surah) else {
                    return engine.currentLanguage() == .ar ? "سورة \(surah)" : "Surah \(surah)"
                }
                return localizedSurahTitle(meta)
            }()
            let resolvedReciterId = reciterId
                ?? mushafSnapshot.reciterId
                ?? activeMushafReciterId
                ?? resolveReciterIdFromCatalog(rewayatId: mushafSnapshot.rewayatId, reciterName: reciterName)
            let hasVersionOverride = url.contains("?v=") || url.contains("&v=")
            let offlineURL: URL? = hasVersionOverride ? nil : resolvedReciterId.flatMap {
                downloadedSurahURL(surah: surah, reciterId: $0, rewayatId: mushafSnapshot.rewayatId)
            }
            let track = AudioTrack(
                id: "mushaf-\(mushafSnapshot.rewayatId)-\(surah)",
                source: .mushaf,
                title: "\(surahName) \(surah):\(ayah)",
                subtitle: reciterName,
                artist: reciterName,
                url: url,
                durationMs: 0,
                surah: surah,
                ayah: ayah,
                localPath: offlineURL?.path,
                reciterId: resolvedReciterId,
                rewayahId: mushafSnapshot.rewayatId
            )
            lastMushafTrack = track
            // Timestamps can arrive after another channel took over; its audio and timings stay.
            let otherSourceOwnsPlayback = playback.activeSource != nil && playback.activeSource != .mushaf
            if !otherSourceOwnsPlayback {
                resetTrackTimingState()
                activeRewayatIdForTimings = mushafSnapshot.rewayatId
                activeReciterRewayahNameForTimings = mushafReciterRewayahName
            }
            let shouldLoadPaused = !autoPlay || keepPausedInBatch || activeChannel != .mushaf
            let loadEffect: AudioEffect = shouldLoadPaused
                ? .loadPaused(
                    source: .mushaf,
                    track: track,
                    startPositionMs: seekMs,
                    playbackRate: rate
                )
                : .loadAndPlay(
                    source: .mushaf,
                    track: track,
                    startPositionMs: seekMs,
                    playbackRate: rate
                )
            if let executed = executeOnBackend(loadEffect, playback: playback) {
                executedCoordinatorEffects.append(executed)
            }
            if !otherSourceOwnsPlayback {
                hydrateTimingsFromLocalRustCache(rewayatId: mushafSnapshot.rewayatId, surah: surah)
            }
            if lastMushafErrorMessage != nil {
                lastMushafErrorMessage = nil
            }

        case let .seekToMs(positionMs, _, _):
            let seekEffect = AudioEffect.seekToMs(source: .mushaf, positionMs: positionMs)
            if let executed = executeOnBackend(seekEffect, playback: playback) {
                executedCoordinatorEffects.append(executed)
            }

        case let .setRate(rate):
            let rateEffect = AudioEffect.setPlaybackRate(source: .mushaf, rate: rate)
            if let executed = executeOnBackend(rateEffect, playback: playback) {
                executedCoordinatorEffects.append(executed)
            }

        case .pausePlayer:
            if pausedSources.insert(.mushaf).inserted,
               let executed = executeOnBackend(.pause(source: .mushaf), playback: playback) {
                executedCoordinatorEffects.append(executed)
            }

        case .resumePlayer:
            // While the next surah still waits for its timestamps there is no track for it yet.
            let track = lastMushafTrack.flatMap { last in
                last.surah == mushafSnapshot.currentSurah && last.rewayahId == mushafSnapshot.rewayatId ? last : nil
            }
            if let executed = executeOnBackend(.resume(source: .mushaf), playback: playback, mushafTrack: track) {
                executedCoordinatorEffects.append(executed)
                if case .loadAndPlay = executed {
                    // The source that used the player in between replaced the timings too.
                    resetTrackTimingState()
                    activeRewayatIdForTimings = mushafSnapshot.rewayatId
                    activeReciterRewayahNameForTimings = mushafReciterRewayahName
                    hydrateTimingsFromLocalRustCache(
                        rewayatId: mushafSnapshot.rewayatId,
                        surah: mushafSnapshot.currentSurah
                    )
                }
            }

        case .stopPlayer:
            // A requested key means the running fetch is for Main's track, not for this session.
            if lastRequestedTimestampsKey == nil {
                timestampsTask?.cancel()
                timestampsTask = nil
            }
            lastMushafTrack = nil
            if let executed = executeOnBackend(.stop(source: .mushaf), playback: playback) {
                executedCoordinatorEffects.append(executed)
            }

        case let .emitAyah(surah, ayah, _):
            guard activeChannel == .mushaf else { break }
            if isInBasmalaIntro {
                isInBasmalaIntro = false
            }
            if let hit = currentSurahTimestamps.first(where: { $0.surahNumber == surah && $0.ayahNumber == ayah }) {
                if currentAyahTimestamp != hit {
                    currentAyahTimestamp = hit
                }
            } else {
                let fallbackTs = AyahTimestamp(
                    surahNumber: surah,
                    ayahNumber: ayah,
                    timestampFromMs: 0,
                    timestampToMs: 0
                )
                if currentAyahTimestamp != fallbackTs {
                    currentAyahTimestamp = fallbackTs
                }
            }

        case let .emitBasmalaIntro(surah):
            let nextIntro = (surah > 0)
            if isInBasmalaIntro != nextIntro {
                isInBasmalaIntro = nextIntro
            }
            if nextIntro {
                if currentAyahTimestamp != nil { currentAyahTimestamp = nil }
                if currentMappedAyah != nil { currentMappedAyah = nil }
            }

        case let .emitError(message):
            if lastMushafErrorMessage != message {
                lastMushafErrorMessage = message
            }

        case .emitState:
            break
        }
    }

    private func resolveReciterIdFromCatalog(rewayatId: String, reciterName: String) -> String? {
        guard !rewayatId.isEmpty || !reciterName.isEmpty else { return nil }
        guard let reciters = try? engine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        ) else {
            return nil
        }
        if !rewayatId.isEmpty,
           let match = reciters.first(where: { rec in rec.rewayat.contains(where: { $0.id == rewayatId }) }) {
            return match.id
        }
        if !reciterName.isEmpty,
           let match = reciters.first(where: { $0.name.caseInsensitiveCompare(reciterName) == .orderedSame }) {
            return match.id
        }
        return nil
    }

    private func fetchMushafTimestampsFromCdn(rewayatId: String, surah: UInt16) {
        timestampsTask?.cancel()
        lastRequestedTimestampsKey = nil
        let engineRef = self.engine
        guard let executor = downloadExecutor else {
            // Defer failure by one MainActor turn so synchronous test harnesses that inject
            // `applyCdnTimestampsJson` immediately cancel this task cleanly, while production
            // callers without a download executor never hang indefinitely in `.loading`.
            timestampsTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled, let self, self.mushafState.active, !self.mushafState.hasTimestamps else {
                    return
                }
                let localizedTimingError = BayaanPlayerStudyL10n.t(
                    "reader:playback.timestampsLoadFailed",
                    engine: engineRef,
                    language: engineRef.currentLanguage(),
                    en: "Couldn't load the verse timings. Check your internet connection and try again.",
                    ar: "تعذّر تحميل توقيت الآيات. يُرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى."
                )
                if let failed = try? engineRef.mushafPlayerOnLoadFailed(
                    errorMessage: localizedTimingError
                ) {
                    self.applyOwnedUnifiedTransition(failed)
                }
            }
            return
        }
        timestampsTask = Task { @MainActor [weak self] in
            do {
                let json = try await executor.fetchTimestampsJSON(rewayahId: rewayatId, surah: surah)
                guard !Task.isCancelled, let self else { return }
                let transition = try engineRef.mushafPlayerProvideTimestampsJsonM4(
                    rewayatId: rewayatId,
                    surah: surah,
                    json: json
                )
                self.applyOwnedUnifiedTransition(transition)
                if self.activeChannel == .mushaf, self.activeRewayatIdForTimings == rewayatId {
                    self.hydrateTimingsFromLocalRustCache(rewayatId: rewayatId, surah: surah)
                }
            } catch {
                guard !Task.isCancelled, let self else { return }
                if let failed = try? engineRef.mushafPlayerOnLoadFailed(errorMessage: error.localizedDescription) {
                    self.applyOwnedUnifiedTransition(failed)
                }
            }
        }
    }

    private func resolvedSampleSurahFetcher() -> (@Sendable (String, UInt16) async throws -> String)? {
        if let custom = timingVoteSampleFetcher {
            return custom
        }
        guard let executor = downloadExecutor else { return nil }
        return { rewayatId, surah in
            try await executor.fetchTimestampsJSON(rewayahId: rewayatId, surah: surah)
        }
    }

    /// Thread-safe one-shot race latch enabling true non-blocking `Promise.race` timeout semantics
    /// (`withTaskGroup` always awaits child tasks before returning, whereas `VoteRaceBox` resumes
    /// immediately at `SET_CLASS_VOTE_TIMEOUT_MS = 5000` while letting downloads finish caching).
    private final class VoteRaceBox: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Bool, Never>?
        private var resolved: Bool?

        func wait() async -> Bool {
            await withCheckedContinuation { cont in
                lock.lock()
                if let value = resolved {
                    lock.unlock()
                    cont.resume(returning: value)
                } else {
                    continuation = cont
                    lock.unlock()
                }
            }
        }

        func finish(_ timedOut: Bool) {
            lock.lock()
            guard resolved == nil else {
                lock.unlock()
                return
            }
            resolved = timedOut
            let cont = continuation
            continuation = nil
            lock.unlock()
            cont?.resume(returning: timedOut)
        }
    }

    /// Fetches discriminating sample surahs **in parallel** (`withTaskGroup`), raced against a real
    /// `timeoutNs` (`SET_CLASS_VOTE_TIMEOUT_MS = 5000`). If the deadline expires, returns
    /// `timedOut = true` immediately while allowing in-flight downloads to finish populating
    /// `timestamps_v5.db` in the background (`TimingNumberingService.ts:361-416`).
    private func fetchSampleSurahsWithTimeout(
        rewayatId: String,
        surahs: [UInt16],
        reciterRewayahName: String?,
        fetcher: @escaping @Sendable (String, UInt16) async throws -> String,
        engineRef: any BayaanEngineProtocol,
        timeoutNs: UInt64
    ) async -> Bool {
        let race = VoteRaceBox()
        let downloadTask = Task.detached(priority: .utility) {
            await withTaskGroup(of: Void.self) { group in
                for sampleSurah in surahs {
                    group.addTask {
                        if let sampleJson = try? await fetcher(rewayatId, sampleSurah) {
                            _ = try? engineRef.timestampsCacheSurahJson(
                                rewayatId: rewayatId,
                                surah: sampleSurah,
                                json: sampleJson,
                                source: "r2"
                            )
                        }
                    }
                }
                await group.waitForAll()
            }
            race.finish(false)
        }

        let timerTask = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: timeoutNs)
            guard !Task.isCancelled else { return }
            race.finish(true)
        }

        let timedOut = await withTaskCancellationHandler {
            await race.wait()
        } onCancel: {
            timerTask.cancel()
            race.finish(true)
        }
        timerTask.cancel()

        if timedOut && !Task.isCancelled {
            // Keep background downloads running so late-arriving sample surahs still populate
            // `timestamps_v5.db`, immediately upgrade Rust's set-level verdict (clearing the
            // 5-min retry cooldown, `MAJOR-1`), and refresh active UI/Mushaf state
            // (`TimingNumberingService.ts:362-364`).
            Task.detached(priority: .utility) { [weak self] in
                _ = await downloadTask.value
                let bgVerdict = (try? engineRef.timingCompleteSetVote(
                    rewayatId: rewayatId,
                    reciterRewayahName: reciterRewayahName,
                    timedOut: false
                )) ?? .unknown
                await MainActor.run { [weak self] in
                    self?.completeBackgroundTimingVoteOnMainActor(
                        rewayatId: rewayatId,
                        reciterRewayahName: reciterRewayahName,
                        initialVerdict: bgVerdict
                    )
                }
            }
        }
        return timedOut
    }

    private func completeBackgroundTimingVoteOnMainActor(
        rewayatId: String,
        reciterRewayahName: String?,
        initialVerdict: TimingSetClassKind
    ) {
        var verdict = initialVerdict
        if mushafState.active && mushafState.rewayatId == rewayatId {
            if let done = try? engine.mushafPlayerCompleteTimingVote(
                rewayatId: rewayatId,
                timedOut: false
            ) {
                if !done.effects.isEmpty {
                    applyOwnedUnifiedTransition(done)
                } else {
                    isApplyingOwnTransition = true
                    audioSessionCoordinator.applyOwnedEffects(from: done)
                    isApplyingOwnTransition = false
                    syncPublishedState(from: done)
                }
                if done.mushafState.currentSurah > 0 {
                    hydrateTimingsFromLocalRustCache(
                        rewayatId: rewayatId,
                        surah: done.mushafState.currentSurah
                    )
                }
                if verdict == .unknown, let mapping = currentSurahMapping, mapping.mode != .disabled {
                    verdict = mapping.mode == .riwayah ? .riwayah : .hafs
                }
            }
        }
        guard verdict != .unknown else { return }
        guard activeRewayatIdForTimings == rewayatId else { return }
        let activeSurah = mushafState.active
            ? mushafState.currentSurah
            : (playbackState.currentTrack?.surah ?? 0)
        guard activeSurah > 0 else { return }
        let resolvedName = reciterRewayahName ?? activeReciterRewayahNameForTimings
        if let resolved = (try? engine.timingResolveLocalSurahNumbering(
            rewayatId: rewayatId,
            surah: activeSurah,
            reciterRewayahName: resolvedName,
            mushafRewayah: timingDisplayRewayah
        )) ?? nil {
            if currentSurahMapping != resolved {
                currentSurahMapping = resolved
            }
            _ = syncRepeatStudioTimingsToRust(surah: activeSurah)
            updateActiveTimestamp(atMs: playbackState.positionMs)
        }
    }

    private func fetchMushafTimingVoteSamples(rewayatId: String, surahs: [UInt16]) {
        sampleSurahsTask?.cancel()
        let engineRef = self.engine
        guard !surahs.isEmpty else {
            if let done = try? engineRef.mushafPlayerCompleteTimingVote(rewayatId: rewayatId, timedOut: false) {
                applyOwnedUnifiedTransition(done)
            }
            return
        }
        guard let fetcher = resolvedSampleSurahFetcher() else {
            sampleSurahsTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled, let self, self.mushafState.active, self.mushafState.rewayatId == rewayatId else {
                    return
                }
                if let done = try? engineRef.mushafPlayerCompleteTimingVote(rewayatId: rewayatId, timedOut: true) {
                    self.applyOwnedUnifiedTransition(done)
                }
            }
            return
        }
        let reciterRewayahName = activeReciterRewayahNameForTimings
        let timeoutNs = timingVoteTimeoutNs
        sampleSurahsTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let timedOut = await self.fetchSampleSurahsWithTimeout(
                rewayatId: rewayatId,
                surahs: surahs,
                reciterRewayahName: reciterRewayahName,
                fetcher: fetcher,
                engineRef: engineRef,
                timeoutNs: timeoutNs
            )
            guard !Task.isCancelled else { return }
            if let done = try? engineRef.mushafPlayerCompleteTimingVote(rewayatId: rewayatId, timedOut: timedOut) {
                self.applyOwnedUnifiedTransition(done)
                if self.mushafState.active && self.mushafState.currentSurah > 0 {
                    self.hydrateTimingsFromLocalRustCache(
                        rewayatId: rewayatId,
                        surah: self.mushafState.currentSurah
                    )
                }
            }
        }
    }

    private func hydrateTimingsFromLocalRustCache(rewayatId: String, surah: UInt16) {
        if let raw = try? engine.timestampsRawForSurah(rewayatId: rewayatId, surah: surah), !raw.isEmpty {
            activeSurahCachedInRust = true
            loadedTimingsRewayatId = rewayatId
            currentRawTimings = raw
            let mapped = raw
                .filter { $0.ayah > 0 }
                .map {
                    AyahTimestamp(
                        surahNumber: $0.surah == 0 ? surah : $0.surah,
                        ayahNumber: $0.ayah,
                        timestampFromMs: $0.timestampFromMs,
                        timestampToMs: $0.timestampToMs
                    )
                }
            currentSurahTimestamps = mapped
            resolveOfflineSurahMapping(
                rewayatId: rewayatId,
                surah: surah,
                raw: raw,
                reciterRewayahName: activeReciterRewayahNameForTimings
            )
        }
    }

    private func serializeRawTimingsJson(_ raw: [RawAyahTimingModel], fallbackSurah: UInt16) -> String {
        let items = raw.map { entry -> String in
            let s = entry.surah == 0 ? fallbackSurah : entry.surah
            return "{\"surah_number\":\(s),\"ayah_number\":\(entry.ayah),\"timestamp_from\":\(entry.timestampFromMs),\"timestamp_to\":\(entry.timestampToMs),\"duration\":\(entry.durationMs)}"
        }
        return "[\(items.joined(separator: ","))]"
    }

    private func resolveOfflineSurahMapping(
        rewayatId: String,
        surah: UInt16,
        raw: [RawAyahTimingModel],
        reciterRewayahName: String?
    ) {
        guard !raw.isEmpty else { return }
        let resolvedName = reciterRewayahName ?? activeReciterRewayahNameForTimings
        let mapping: SurahTimingMappingModel?
        if let local = (try? engine.timingResolveLocalSurahNumbering(
            rewayatId: rewayatId,
            surah: surah,
            reciterRewayahName: resolvedName,
            mushafRewayah: timingDisplayRewayah
        )) ?? nil {
            mapping = local
        } else {
            let json = serializeRawTimingsJson(raw, fallbackSurah: surah)
            mapping = try? engine.timingResolveSurahNumbering(
                rewayatId: rewayatId,
                surah: surah,
                timingsJson: json,
                reciterRewayahName: resolvedName,
                mushafRewayah: timingDisplayRewayah
            )
        }
        if let mapping {
            if currentSurahMapping != mapping {
                currentSurahMapping = mapping
            }
            syncRepeatStudioTimingsToRust(surah: surah)
            if mapping.needsSetClass {
                fetchDiscriminatingSampleSurahsIfNeeded(
                    rewayatId: rewayatId,
                    targetSurah: surah,
                    mapping: mapping,
                    reciterRewayahName: resolvedName
                )
            }
        }
    }

    private func fetchDiscriminatingSampleSurahsIfNeeded(
        rewayatId: String,
        targetSurah: UInt16,
        mapping: SurahTimingMappingModel,
        reciterRewayahName: String?
    ) {
        guard mapping.needsSetClass,
              let fetcher = resolvedSampleSurahFetcher()
        else { return }

        // Trust Rust's `timingMissingSampleSurahs` directly so the 5-minute retry cooldown
        // (`SET_CLASS_RETRY_AFTER_MS = 300_000`) is NEVER bypassed in Swift.
        let missing = engine.timingMissingSampleSurahs(
            rewayatId: rewayatId,
            reciterRewayahName: reciterRewayahName
        )
        guard !missing.isEmpty else { return }

        sampleSurahsTask?.cancel()
        let engineRef = self.engine
        let displayedRewayah = self.timingDisplayRewayah
        let timeoutNs = timingVoteTimeoutNs
        sampleSurahsTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let timedOut = await self.fetchSampleSurahsWithTimeout(
                rewayatId: rewayatId,
                surahs: missing,
                reciterRewayahName: reciterRewayahName,
                fetcher: fetcher,
                engineRef: engineRef,
                timeoutNs: timeoutNs
            )
            guard !Task.isCancelled, self.activeRewayatIdForTimings == rewayatId else {
                return
            }
            _ = try? engineRef.timingCompleteSetVote(
                rewayatId: rewayatId,
                reciterRewayahName: reciterRewayahName,
                timedOut: timedOut
            )
            if let resolved = (try? engineRef.timingResolveLocalSurahNumbering(
                rewayatId: rewayatId,
                surah: targetSurah,
                reciterRewayahName: reciterRewayahName,
                mushafRewayah: displayedRewayah
            )) ?? nil {
                if self.currentSurahMapping != resolved {
                    self.currentSurahMapping = resolved
                }
                _ = self.syncRepeatStudioTimingsToRust(surah: targetSurah)
            }
            if self.mushafState.active && self.mushafState.currentSurah == targetSurah && self.mushafState.rewayatId == rewayatId {
                if let reVoted = try? engineRef.mushafPlayerCompleteTimingVote(
                    rewayatId: rewayatId,
                    timedOut: timedOut
                ) {
                    self.applyOwnedUnifiedTransition(reVoted)
                }
            }
            self.updateActiveTimestamp(atMs: self.playbackState.positionMs)
        }
    }

    // MARK: - Core Dispatch & Remote Command Routing

    private func handleRemoteCommand(_ command: PlayerCommand) {
        // CarPlay iOS parity (`LockScreenService.skipMushafVerseIfHeld`): route Next/Prev directly
        // to Mushaf verse stepping whenever Mushaf holds the lock screen in car mode.
        if carMode, command == .skipNext || command == .skipPrevious {
            if skipMushafVerseIfHeld(forward: command == .skipNext) {
                return
            }
        }
        dispatch(command)
    }

    public func dispatch(_ command: PlayerCommand) {
        switch command {
        case .seekTo, .stop:
            pendingRepeatStudioInitialSeekSurah = nil
        case let .setRate(rate):
            let clamped = min(2.0, max(0.5, rate))
            persistedPlaybackRate = clamped
            persistPlaybackSpeedToEngine(clamped)
        case let .setRepeatMode(mode):
            // Only Main has a saved repeat mode; Mushaf and adhkar repeat on their own.
            if mode != .ayahRange, playbackState.activeSource == nil || isMainPlayerActive {
                persistedRepeatMode = mode
                persistRepeatModeToEngine(mode)
            }
        case .play, .togglePlayPause, .skipNext, .skipPrevious:
            silentRestoreAwaitingPlay = false
        default:
            break
        }
        let wasMainBeforeStop: Bool = {
            if case .stop = command {
                return playbackState.activeSource == .main
            }
            return false
        }()
        // Flush live listening position BEFORE pausing, stopping, or switching tracks so
        // resuming later ALWAYS picks up cleanly where the user left off.
        switch command {
        case .pause, .stop, .skipNext, .skipPrevious, .togglePlayPause:
            persistCurrentTrackProgress(force: true)
        case let .seekTo(positionMs):
            persistCurrentTrackProgress(force: true, overridePositionMs: positionMs)
        default:
            break
        }
        if let unified = try? engine.audioUnifiedDispatchM4(command: command) {
            applyOwnedUnifiedTransition(unified)
            switch command {
            case .skipNext, .skipPrevious, .stop:
                refreshQueueSnapshotIfNeeded(for: unified.activeChannel)
            default:
                break
            }
        } else if let unified = try? engine.audioUnifiedDispatch(command: command) {
            applyOwnedUnifiedTransition(unified)
        } else {
            let transition = engine.audioDispatch(command: command)
            apply(transition)
        }
        // When idle (`activeSource == nil`), Rust ignores `.setRate` / `.setRepeatMode`; re-project
        // so UI & observers immediately see the newly persisted preference even before a queue loads.
        if playbackState.activeSource == nil {
            switch command {
            case .setRate, .setRepeatMode:
                let current = playbackState
                setPlaybackState(current, immediateClock: false)
                syncMiniPlayerMetadata(from: current)
            default:
                break
            }
        }
        if wasMainBeforeStop {
            clearPersistedMainSession()
        } else {
            switch command {
            case .skipNext, .skipPrevious, .setRate, .setRepeatMode, .play, .pause, .togglePlayPause:
                if !suppressLockScreenForSilentRestore && playbackState.activeSource == .main {
                    persistMainSessionSnapshot()
                }
            default:
                break
            }
        }
    }

    private func syncPersistedRateAndRepeatIntoActiveMainIfNeeded() {
        guard playbackState.activeSource == .main else { return }
        if abs(playbackState.playbackRate - persistedPlaybackRate) > 0.01 {
            if let unified = try? engine.audioUnifiedDispatchM4(command: .setRate(rate: persistedPlaybackRate)) {
                applyOwnedUnifiedTransition(unified)
            } else if let unified = try? engine.audioUnifiedDispatch(command: .setRate(rate: persistedPlaybackRate)) {
                applyOwnedUnifiedTransition(unified)
            } else {
                apply(engine.audioDispatch(command: .setRate(rate: persistedPlaybackRate)))
            }
        }
        if !repeatStudio.isActive,
           persistedRepeatMode != .off,
           persistedRepeatMode != .ayahRange,
           playbackState.repeatMode != persistedRepeatMode
        {
            if let unified = try? engine.audioUnifiedDispatchM4(command: .setRepeatMode(mode: persistedRepeatMode)) {
                applyOwnedUnifiedTransition(unified)
            } else if let unified = try? engine.audioUnifiedDispatch(command: .setRepeatMode(mode: persistedRepeatMode)) {
                applyOwnedUnifiedTransition(unified)
            } else {
                apply(engine.audioDispatch(command: .setRepeatMode(mode: persistedRepeatMode)))
            }
        }
    }

    public func loadQueue(
        source: AudioSourceKind,
        tracks: [AudioTrack],
        startIndex: UInt32 = 0,
        autoPlay: Bool = true,
        startPositionMs: UInt64 = 0,
        allowAutoResume: Bool = true,
        recordListeningPlay: Bool = true
    ) {
        let previousActiveSource = playbackState.activeSource
        if source == .main {
            // Save the outgoing track's progress before replacing the main queue.
            if recordListeningPlay {
                persistCurrentTrackProgress(force: true)
            }
            queueTracks = tracks
            silentRestoreAwaitingPlay = false
        }

        let targetTrack: AudioTrack? = tracks.indices.contains(Int(startIndex))
            ? tracks[Int(startIndex)]
            : nil
        var resolvedStartPositionMs = startPositionMs
        if source == .main,
           resolvedStartPositionMs == 0,
           allowAutoResume,
           let targetTrack
        {
            let saved = savedPositionMs(for: targetTrack)
            let estDuration = targetTrack.durationMs ?? 0
            let nearEnd = estDuration > 10_000 && saved + 5_000 >= estDuration
            if saved >= 2_000 && !nearEnd {
                resolvedStartPositionMs = saved
            }
        }

        if source != .ambient {
            let shouldStageTimingForSource = source != .mushaf
                || autoPlay
                || previousActiveSource != .main
            if shouldStageTimingForSource {
                activeTrackDurationMs = targetTrack?.durationMs ?? 0
                pendingInitialStartPositionMs = resolvedStartPositionMs
            }
        }
        loadQueueUnified(
            source: source,
            tracks: tracks,
            startIndex: startIndex,
            autoPlay: autoPlay
        )
        if resolvedStartPositionMs > 0 {
            // Rust starts every load at 0; a later resume reloads the track at Rust's position.
            _ = try? engine.audioUnifiedSyncPositionMs(source: source, positionMs: resolvedStartPositionMs)
            if playbackState.activeSource == source {
                livePositionMs = resolvedStartPositionMs
                timeClock.update(positionMs: resolvedStartPositionMs, durationMs: effectiveDurationMs, immediate: true)
            }
            pendingInitialStartPositionMs = 0
        }
        if source == .main {
            if !suppressLockScreenForSilentRestore {
                syncPersistedRateAndRepeatIntoActiveMainIfNeeded()
            }
            refreshQueueSnapshot(source: .main)
            if recordListeningPlay, let targetTrack {
                persistTrackProgressRecord(
                    track: targetTrack,
                    positionMs: resolvedStartPositionMs,
                    // Catalogue tracks carry a guess (verses x 8 s); 0 keeps the saved duration.
                    durationMs: targetTrack.id.hasPrefix("upload-") ? targetTrack.durationMs ?? 0 : 0,
                    incrementPlays: true
                )
            }
            if !suppressLockScreenForSilentRestore {
                persistMainSessionSnapshot(overridePositionMs: resolvedStartPositionMs)
            }
        } else if source == .mushaf && playbackState.activeSource == .mushaf {
            refreshQueueSnapshot(source: .mushaf)
        }
    }

    /// Removes any queued or active upload tracks whose IDs or local paths were deleted
    /// (`collection_share_contract_reference.json:1002`, `forgetDeletedUploads.ts`).
    public func purgeDeletedUploads(uploadIds: Set<String>, filePaths: Set<String> = []) {
        guard !uploadIds.isEmpty || !filePaths.isEmpty else { return }
        let normalizedPaths = Set(filePaths.map { URL(fileURLWithPath: $0).standardizedFileURL.path })
        let deletedFilenames = Set(filePaths.map { URL(fileURLWithPath: $0).lastPathComponent }.filter { !$0.isEmpty })

        func matchesDeletedUpload(_ track: AudioTrack) -> Bool {
            for uid in uploadIds where track.id == "upload-\(uid)" || track.id == uid || track.id.hasSuffix("-\(uid)") {
                return true
            }
            if let local = track.localPath, !local.isEmpty {
                let std = URL(fileURLWithPath: local).standardizedFileURL.path
                if normalizedPaths.contains(std) || deletedFilenames.contains(URL(fileURLWithPath: local).lastPathComponent) {
                    return true
                }
            }
            if let url = URL(string: track.url), url.isFileURL {
                let std = url.standardizedFileURL.path
                if normalizedPaths.contains(std) || deletedFilenames.contains(url.lastPathComponent) {
                    return true
                }
            }
            return false
        }

        let activeMatches = playbackState.currentTrack.map(matchesDeletedUpload) ?? false
        let remaining = queueTracks.filter { !matchesDeletedUpload($0) }
        guard activeMatches || remaining.count != queueTracks.count else { return }

        if remaining.isEmpty {
            queueTracks = []
            dispatch(.stop)
            return
        }

        if activeMatches {
            let wasPlaying = isActivelyPlaying
            loadQueue(source: .main, tracks: remaining, startIndex: 0, autoPlay: wasPlaying)
        } else {
            let currentId = playbackState.currentTrack?.id
            queueTracks = remaining
            let newIdx = remaining.firstIndex(where: { $0.id == currentId }) ?? 0
            let wasPlaying = isActivelyPlaying
            let resumeMs = livePositionMs
            loadQueue(
                source: .main,
                tracks: remaining,
                startIndex: UInt32(newIdx),
                autoPlay: wasPlaying,
                startPositionMs: resumeMs
            )
        }
    }

    private func loadQueueUnified(
        source: AudioSourceKind,
        tracks: [AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) {
        if let unified = try? engine.audioUnifiedLoadQueueM4(
            source: source,
            tracks: tracks,
            startIndex: startIndex,
            autoPlay: autoPlay
        ) {
            applyOwnedUnifiedTransition(unified)
        } else if let unified = try? engine.audioUnifiedLoadQueue(
            source: source,
            tracks: tracks,
            startIndex: startIndex,
            autoPlay: autoPlay
        ) {
            applyOwnedUnifiedTransition(unified)
        } else {
            let transition = engine.audioLoadQueue(
                source: source,
                tracks: tracks,
                startIndex: startIndex,
                autoPlay: autoPlay
            )
            apply(transition)
        }
        if source == .main {
            syncCuedMainTrack()
        }
    }

    public static let defaultReciterId = "b3bca7d8-b004-4511-b46e-f3527f6b1f67"
    public static let defaultReciterName = "Mishary Alafasi"
    public static let defaultRewayahId = "5af2e1f8-8da2-47b1-adb4-ac0f2e33c246"
    public static let defaultAudioServer = "https://server8.mp3quran.net/afs"

    private func localizedSurahTitle(_ surah: SurahMeta) -> String {
        if engine.currentLanguage() == .ar, !surah.nameArabic.isEmpty {
            return surah.nameArabic
        }
        return surah.name
    }

    private func localizedReciterDisplayName(_ reciter: CatalogReciter) -> String {
        let isArabic = engine.currentLanguage() == .ar
        if let localized = try? engine.reciterDisplayName(reciterId: reciter.id, arabic: isArabic) {
            let trimmed = localized.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        if isArabic, let ar = reciter.nameArabic, !ar.isEmpty {
            return ar
        }
        return reciter.name
    }

    public func playSurah(
        _ surah: SurahMeta,
        reciterId: String? = nil,
        reciterName: String? = nil,
        rewayahId: String? = nil,
        audioBaseUrl: String? = nil,
        rewayahSubtitle: String? = nil,
        seekToAyah: UInt16? = nil,
        startPositionMs: UInt64 = 0
    ) {
        let resolved = resolvePreferredReciter(
            explicitReciterId: reciterId,
            forSurah: surah.id,
            preferTimestamps: false,
            preferMushafReciter: false
        )
        let effectiveReciterId = (reciterId?.isEmpty == false) ? reciterId! : resolved.reciterId
        let effectiveReciterName = (reciterName?.isEmpty == false) ? reciterName! : resolved.reciterName
        let effectiveRewayahId = (rewayahId?.isEmpty == false) ? rewayahId! : resolved.rewayahId
        let effectiveAudioBaseUrl = (audioBaseUrl?.isEmpty == false) ? audioBaseUrl! : resolved.audioBaseUrl

        let resolvedRewayahLabel = rewayahSubtitle ?? resolveCatalogRewayahDisplayName(
            reciterId: effectiveReciterId,
            rewayahId: effectiveRewayahId
        )
        let track = surahTrack(
            surah,
            reciterId: effectiveReciterId,
            reciterName: effectiveReciterName,
            rewayahId: effectiveRewayahId,
            audioBaseUrl: effectiveAudioBaseUrl,
            rewayahLabel: resolvedRewayahLabel
        )
        activeRewayatIdForTimings = effectiveRewayahId
        activeReciterRewayahNameForTimings = resolvedRewayahLabel
        loadQueue(
            source: .main,
            tracks: [track],
            startIndex: 0,
            autoPlay: true,
            startPositionMs: startPositionMs,
            allowAutoResume: seekToAyah == nil
        )
        loadLiveTimestamps(
            rewayahId: effectiveRewayahId,
            surah: surah.id,
            seekToAyah: seekToAyah,
            reciterRewayahName: resolvedRewayahLabel
        )
    }

    private func surahTrack(
        _ surah: SurahMeta,
        reciterId: String,
        reciterName: String,
        rewayahId: String,
        audioBaseUrl: String,
        rewayahLabel: String?
    ) -> AudioTrack {
        let padded = String(format: "%03d", surah.id)
        let cleanBase = audioBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let remoteUrlString = (try? engine.buildSurahAudioUrlFromServer(
            serverUrl: audioBaseUrl,
            rewayatId: rewayahId,
            surah: surah.id
        )) ?? "\(cleanBase)/\(padded).mp3"
        let offlineURL = remoteUrlString.contains("?v=")
            ? nil
            : downloadedSurahURL(surah: surah.id, reciterId: reciterId, rewayatId: rewayahId)
        let catalogReciter = try? engine.reciter(id: reciterId)
        return AudioTrack(
            id: "\(reciterId)-\(rewayahId)-\(surah.id)",
            source: .main,
            title: localizedSurahTitle(surah),
            subtitle: rewayahLabel ?? surah.nameArabic,
            artist: reciterName,
            artworkUrl: catalogReciter?.imageUrl,
            url: remoteUrlString,
            durationMs: UInt64(surah.versesCount) * 8_000,
            surah: surah.id,
            ayah: 1,
            localPath: offlineURL?.path,
            reciterId: reciterId,
            rewayahId: rewayahId
        )
    }

    /// Plays `surah` strictly honoring the user's "Reciter choice" & "Default reciter" settings
    /// (`develop-ref/utils/surahPlaybackChoice.ts` 1:1):
    /// - `askEveryTime == true` -> always presents `.selectReciter(surahNumber:)`
    /// - `defaultReciterSelection == .useDefault` -> plays with user's configured default reciter
    /// - `defaultReciterSelection == .randomReciter` -> plays with a random reciter carrying `surah`
    /// - `defaultReciterSelection == .browseAll` -> presents the browse-for-this-surah screen
    /// - otherwise -> presents `.selectReciter(surahNumber:)`
    public func playSurahRespectingReciterChoice(
        _ surah: SurahMeta,
        sheetCoordinator: BayaanSheetCoordinator?,
        onNeedReciterPicker: (() -> Void)? = nil
    ) {
        let askPref = (try? engine.getPreference(key: "settings.askEveryTime")) ?? nil
        let askEveryTime = askPref != "0"
        let selectionRaw = (try? engine.getPreference(key: "settings.defaultReciterSelection")) ?? nil

        func openPicker(showChoiceMenu: Bool) {
            if let sheetCoordinator {
                sheetCoordinator.present(
                    .selectReciter(
                        surahNumber: surah.id,
                        showChoiceMenu: showChoiceMenu,
                        browseForSurah: !showChoiceMenu
                    )
                )
            } else if let onNeedReciterPicker {
                onNeedReciterPicker()
            } else {
                // Fallback strictly to configured default reciter when no sheet host exists
                if !playSurahWithDefaultReciter(surah) {
                    playSurah(surah)
                }
            }
        }

        if askEveryTime {
            openPicker(showChoiceMenu: true)
            return
        }

        switch selectionRaw {
        case "browseAll", "searchFavorites":
            openPicker(showChoiceMenu: false)
        case "useDefault":
            if !playSurahWithDefaultReciter(surah) {
                // A default reciter without this surah is explained above the list of those who have it.
                openPicker(showChoiceMenu: !postNoticeIfDefaultReciterLacks(surah))
            }
        case "randomReciter":
            if !playSurahWithRandomReciter(surah) {
                openPicker(showChoiceMenu: true)
            }
        default:
            openPicker(showChoiceMenu: true)
        }
    }

    @discardableResult
    public func playSurahWithRandomReciter(_ surah: SurahMeta) -> Bool {
        let isArabic = engine.currentLanguage() == .ar
        guard let allReciters = try? engine.listRecitersSortedByName(arabic: isArabic) else {
            return false
        }
        var picks: [(reciterId: String, reciterName: String, rewayahId: String, serverUrl: String, displayName: String)] = []
        for rec in allReciters {
            guard let stream = rec.rewayat.first(where: { $0.surahList.contains(surah.id) || $0.surahTotal >= 114 })
                    ?? rec.rewayat.first(where: { $0.surahList.isEmpty }) else {
                continue
            }
            picks.append((rec.id, localizedReciterDisplayName(rec), stream.id, stream.serverUrl, stream.displayName))
        }
        guard let pick = picks.randomElement() else {
            return false
        }
        playSurah(
            surah,
            reciterId: pick.reciterId,
            reciterName: pick.reciterName,
            rewayahId: pick.rewayahId,
            audioBaseUrl: pick.serverUrl,
            rewayahSubtitle: pick.displayName
        )
        return true
    }

    @discardableResult
    public func playSurahWithDefaultReciter(_ surah: SurahMeta) -> Bool {
        // Strictly require a stream that covers `surah.id` (never fall back to an arbitrary
        // stream that lacks this surah and would 404 — return `false` so callers open the picker).
        guard let reciter = defaultCatalogReciter,
              let stream = preferredStream(for: reciter, surah: surah.id)
        else {
            return false
        }
        playSurah(
            surah,
            reciterId: reciter.id,
            reciterName: localizedReciterDisplayName(reciter),
            rewayahId: stream.id,
            audioBaseUrl: stream.serverUrl,
            rewayahSubtitle: stream.displayName
        )
        return true
    }

    // MARK: - Listening Position Save & Auto-Resume (`recentlyPlayedStore.ts` Parity)

    private static func historyKeys(for track: AudioTrack) -> (primaryId: String, secondaryKey: String?) {
        if track.id.hasPrefix("upload-") {
            return (track.id, nil)
        }
        let recId = track.reciterId ?? ""
        let rewId = track.rewayahId ?? ""
        if let surah = track.surah, !recId.isEmpty {
            let primary = rewId.isEmpty ? "\(recId):\(surah)" : "\(recId)-\(rewId)-\(surah)"
            return (primary, "\(recId):\(surah)")
        }
        return (track.id, nil)
    }

    private func ensureSavedPositionsHydrated() {
        guard !hasHydratedSavedPositions else { return }
        hasHydratedSavedPositions = true
        guard let entries = try? engine.listListeningHistory(limit: 200) else { return }
        for entry in entries where entry.positionMs > 0 {
            if savedPositionsByKey[entry.id] == nil {
                savedPositionsByKey[entry.id] = entry.positionMs
            }
            if let surah = entry.surahNumber, !entry.reciterId.isEmpty {
                let secondary = "\(entry.reciterId):\(surah)"
                if savedPositionsByKey[secondary] == nil {
                    savedPositionsByKey[secondary] = entry.positionMs
                }
                if let rew = entry.rewayatId, !rew.isEmpty {
                    let compound = "\(entry.reciterId)-\(rew)-\(surah)"
                    if savedPositionsByKey[compound] == nil {
                        savedPositionsByKey[compound] = entry.positionMs
                    }
                }
            }
        }
    }

    public func savedPositionMs(for track: AudioTrack) -> UInt64 {
        ensureSavedPositionsHydrated()
        let keys = Self.historyKeys(for: track)
        if let exact = savedPositionsByKey[keys.primaryId], exact > 0 {
            return exact
        }
        if let exactTrack = savedPositionsByKey[track.id], exactTrack > 0 {
            return exactTrack
        }
        // A rewayah does not resume at the position of another one.
        if (track.rewayahId ?? "").isEmpty,
           let secondary = keys.secondaryKey, let fallback = savedPositionsByKey[secondary], fallback > 0
        {
            return fallback
        }
        return 0
    }

    public func flushListeningProgress(synchronous: Bool = false) {
        guard !isReadOnlyPreview else { return }
        #if os(iOS)
        let bgBox: ListeningFlushBackgroundTaskBox? = synchronous ? nil : ListeningFlushBackgroundTaskBox()
        bgBox?.begin()
        #endif
        persistCurrentTrackProgress(force: true)
        if playbackState.activeSource == .main, playbackState.currentTrack != nil {
            persistMainSessionSnapshot()
        }
        if synchronous {
            historyPersistQueue.sync {}
        } else {
            #if os(iOS)
            if let bgBox {
                historyPersistQueue.async {
                    Task { @MainActor in
                        bgBox.end()
                    }
                }
            }
            #endif
        }
    }

    /// Restores the last paused Quran `.main` queue, current track, exact position, duration,
    /// playback rate, and repeat mode on cold launch (`develop-ref/services/player/store/playerStore.ts` 1:1).
    /// Silently populates the MiniPlayer & FullPlayer WITHOUT starting playback, activating
    /// `AVAudioSession`, or overwriting another app's Lock Screen until the user taps Play.
    @discardableResult
    public func restorePersistedSessionIfNeeded() -> Bool {
        guard !isReadOnlyPreview else { return false }
        guard !hasRestoredPersistedSession else { return false }
        hasRestoredPersistedSession = true
        guard playbackState.currentTrack == nil, playbackState.activeSource == nil else {
            return false
        }
        // An empty preference means that the player was closed; only a missing one can be the first launch
        // after the RN app.
        let savedPreference: String? = sessionPersistenceDefaults === UserDefaults.standard
            ? ((try? engine.getPreference(key: sessionPersistenceKey)) ?? nil)
            : nil
        let savedSession: PersistedMainPlayerSession?
        if let data = sessionPersistenceDefaults.data(forKey: sessionPersistenceKey)
            ?? savedPreference.map({ Data($0.utf8) })
        {
            savedSession = try? JSONDecoder().decode(PersistedMainPlayerSession.self, from: data)
        } else {
            savedSession = sessionFromRNPlayer()
        }
        guard let session = savedSession else {
            return false
        }

        let validTracks = session.tracks.filter { track in
            track.source == .main
                && !track.url.isEmpty
                && !track.url.contains("supabase.co")
        }
        guard !validTracks.isEmpty else {
            clearPersistedMainSession()
            return false
        }

        let safeIdx = min(Int(session.currentIndex), validTracks.count - 1)
        // The track may only carry an estimate, and Rust clamps seeks to the duration of the track.
        let savedTrack = validTracks[safeIdx]
        let knownDuration = session.durationMs > 0 ? session.durationMs : (savedTrack.durationMs ?? 0)
        let targetTrack = AudioTrack(
            id: savedTrack.id,
            source: savedTrack.source,
            title: savedTrack.title,
            subtitle: savedTrack.subtitle,
            artist: savedTrack.artist,
            artworkUrl: savedTrack.artworkUrl,
            url: savedTrack.url,
            durationMs: knownDuration > 0 ? knownDuration : nil,
            surah: savedTrack.surah,
            ayah: savedTrack.ayah,
            localPath: savedTrack.localPath,
            reciterId: savedTrack.reciterId,
            rewayahId: savedTrack.rewayahId
        )
        var restoredTracks = validTracks
        restoredTracks[safeIdx] = targetTrack
        let nearEnd = knownDuration > 10_000 && session.positionMs + 3_000 >= knownDuration
        let restoredPosMs: UInt64 = nearEnd ? 0 : session.positionMs
        let sessionRate = min(2.0, max(0.5, session.playbackRate))
        let restoredRate = abs(persistedPlaybackRate - 1.0) > 0.01 ? persistedPlaybackRate : sessionRate
        let restoredRepeat: RepeatMode = {
            if persistedRepeatMode != .off && persistedRepeatMode != .ayahRange {
                return persistedRepeatMode
            }
            if let fromSession = RepeatMode(rawValue: session.repeatModeRaw), fromSession != .ayahRange {
                return fromSession
            }
            return .off
        }()

        suppressLockScreenForSilentRestore = true
        defer { suppressLockScreenForSilentRestore = false }

        loadQueue(
            source: .main,
            tracks: restoredTracks,
            startIndex: UInt32(safeIdx),
            autoPlay: false,
            startPositionMs: restoredPosMs,
            allowAutoResume: false,
            recordListeningPlay: false
        )

        if abs(restoredRate - 1.0) > 0.01 {
            dispatch(.setRate(rate: restoredRate))
        }
        if restoredRepeat != .off {
            dispatch(.setRepeatMode(mode: restoredRepeat))
        }

        silentRestoreAwaitingPlay = true
        livePositionMs = restoredPosMs
        timeClock.update(positionMs: restoredPosMs, durationMs: effectiveDurationMs, immediate: true)

        if let rewId = targetTrack.rewayahId, !rewId.isEmpty, let surah = targetTrack.surah {
            let rwName = targetTrack.reciterId.flatMap {
                timingRewayahName(reciterId: $0, rewayahId: rewId)
            }
            loadLiveTimestamps(rewayahId: rewId, surah: surah, reciterRewayahName: rwName)
        }
        return true
    }

    /// `player-store` as the RN app saved it; the migration copies it into the user database.
    private func rnPlayerState() -> [String: Any]? {
        guard let raw = (try? engine.getPreference(key: "player-store")) ?? nil,
              let root = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any]
        else { return nil }
        return root["state"] as? [String: Any] ?? root
    }

    /// What the RN app would restore (`restoreSession.ts`): its saved queue, else the recitation on the newest
    /// recent card. Every url is chosen afresh, because local paths point into the old app container.
    private func sessionFromRNPlayer() -> PersistedMainPlayerSession? {
        guard let state = rnPlayerState() else { return nil }
        let queue = state["queue"] as? [String: Any]
        let playback = state["playback"] as? [String: Any]
        let uploads = (try? engine.listUserUploads()) ?? []
        let recent = (try? engine.listListeningHistory(limit: 1))?.first

        func milliseconds(_ key: String) -> UInt64 {
            guard let seconds = (playback?[key] as? NSNumber)?.doubleValue,
                  seconds > 0, seconds < 1_000_000
            else { return 0 }
            return UInt64(seconds * 1_000)
        }
        func session(_ tracks: [AudioTrack], at index: Int, positionMs: UInt64, durationMs: UInt64) -> PersistedMainPlayerSession {
            PersistedMainPlayerSession(
                tracks: tracks,
                currentIndex: UInt32(index),
                positionMs: positionMs,
                durationMs: durationMs,
                playbackRate: (playback?["rate"] as? NSNumber)?.floatValue ?? 1.0,
                repeatModeRaw: persistedRepeatMode.rawValue,
                updatedAtMs: clockMsProvider()
            )
        }

        let savedIndex = (queue?["currentIndex"] as? NSNumber)?.intValue ?? 0
        var tracks: [AudioTrack] = []
        var currentIndex: Int?
        for (offset, saved) in (queue?["tracks"] as? [[String: Any]] ?? []).enumerated() {
            guard let track = trackFromRNPlayer(saved, uploads: uploads) else { continue }
            if offset == savedIndex { currentIndex = tracks.count }
            tracks.append(track)
        }
        if let currentIndex {
            let current = tracks[currentIndex]
            let positionMs = milliseconds("position")
            // Some RN builds saved 0:00 for a track whose recent card kept the real place (`savedPlace`).
            if positionMs == 0, let recent, !recent.isUserUpload,
               recent.reciterId == current.reciterId,
               recent.surahNumber == current.surah,
               recent.rewayatId == current.rewayahId,
               recent.positionMs < recent.durationMs
            {
                return session(
                    tracks,
                    at: currentIndex,
                    positionMs: recent.positionMs,
                    durationMs: recent.durationMs
                )
            }
            return session(tracks, at: currentIndex, positionMs: positionMs, durationMs: milliseconds("duration"))
        }

        guard let recent else { return nil }
        if recent.isUserUpload {
            guard let upload = uploads.first(where: { $0.id == recent.userRecitationId }),
                  let track = trackFromRNUpload(upload)
            else { return nil }
            return session([track], at: 0, positionMs: recent.positionMs, durationMs: recent.durationMs)
        }
        guard let surahNumber = recent.surahNumber,
              let reciter = try? engine.reciter(id: recent.reciterId),
              let stream = reciter.rewayat.first(where: { $0.id == recent.rewayatId })
        else { return nil }
        let recorded = stream.surahList.isEmpty ? Array(UInt16(1)...114) : stream.surahList
        let start = recorded.firstIndex(of: surahNumber)
        let ordered = start.map { Array(recorded[$0...] + recorded[..<$0]) } ?? [surahNumber]
        let rest = ordered.compactMap { number in
            (try? engine.surah(number: number)).map { catalogueTrack($0, reciter: reciter, stream: stream) }
        }
        guard !rest.isEmpty else { return nil }
        return session(rest, at: 0, positionMs: recent.positionMs, durationMs: recent.durationMs)
    }

    private func trackFromRNPlayer(_ saved: [String: Any], uploads: [UserUploadRecord]) -> AudioTrack? {
        if saved["isUserUpload"] as? Bool == true {
            let id = saved["userRecitationId"] as? String
            return uploads.first { $0.id == id }.flatMap { trackFromRNUpload($0) }
        }
        guard let reciterId = saved["reciterId"] as? String, !reciterId.isEmpty,
              let surahNumber = (saved["surahId"] as? String).flatMap({ UInt16($0) }),
              let surah = try? engine.surah(number: surahNumber)
        else { return nil }
        let reciter = try? engine.reciter(id: reciterId)
        let rewayatId = (saved["rewayatId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let stream = reciter?.rewayat.first { stream in
            guard let rewayatId else {
                return stream.surahList.isEmpty || stream.surahList.contains(surahNumber)
            }
            return stream.id == rewayatId
        }
        if let reciter, let stream {
            return catalogueTrack(surah, reciter: reciter, stream: stream)
        }
        // The catalogue no longer has this recording: keep what the queue has.
        guard let url = saved["url"] as? String, url.hasPrefix("https://") else { return nil }
        return AudioTrack(
            id: "\(reciterId)-\(rewayatId ?? "default")-\(surahNumber)",
            source: .main,
            title: localizedSurahTitle(surah),
            subtitle: surah.nameArabic,
            artist: saved["reciterName"] as? String ?? "",
            url: url,
            surah: surahNumber,
            ayah: 1,
            reciterId: reciterId,
            rewayahId: rewayatId
        )
    }

    private func trackFromRNUpload(_ upload: UserUploadRecord) -> AudioTrack? {
        guard let fileURL = BayaanAudioURLResolver.resolveUploadedRecitationURL(
            localPath: upload.localPath,
            documentsDirectory: documentsDirectory
        ) else { return nil }
        let reciter = upload.reciterId.flatMap { try? engine.reciter(id: $0) }
        return uploadTrack(
            upload,
            fileURL: fileURL,
            reciterName: reciter.map { localizedReciterDisplayName($0) },
            surahMeta: upload.surahNumber.flatMap { try? engine.surah(number: $0) }
        )
    }

    private func catalogueTrack(
        _ surah: SurahMeta,
        reciter: CatalogReciter,
        stream: CatalogRewayatStream
    ) -> AudioTrack {
        surahTrack(
            surah,
            reciterId: reciter.id,
            reciterName: localizedReciterDisplayName(reciter),
            rewayahId: stream.id,
            audioBaseUrl: stream.serverUrl,
            rewayahLabel: stream.displayName
        )
    }

    private func persistMainSessionSnapshot(overridePositionMs: UInt64? = nil) {
        guard !isReadOnlyPreview else { return }
        guard playbackState.activeSource == .main,
              let track = playbackState.currentTrack,
              track.source == .main
        else { return }

        let tracksToSave = queueTracks.isEmpty ? [track] : queueTracks
        let safeIdx: UInt32 = {
            if tracksToSave.indices.contains(Int(playbackState.queueIndex)) {
                return playbackState.queueIndex
            }
            if let found = tracksToSave.firstIndex(where: { $0.id == track.id }) {
                return UInt32(found)
            }
            return 0
        }()

        let rawPos: UInt64 = {
            if let overridePositionMs { return overridePositionMs }
            return activeSourcePositionMs
        }()
        let durMs = effectiveDurationMs > 0 ? effectiveDurationMs : (track.durationMs ?? 0)
        let clampedPos: UInt64 = (durMs > 10_000 && rawPos + 3_000 >= durMs) ? 0 : rawPos

        let session = PersistedMainPlayerSession(
            tracks: tracksToSave,
            currentIndex: safeIdx,
            positionMs: clampedPos,
            durationMs: durMs,
            playbackRate: currentPlaybackRate,
            repeatModeRaw: currentRepeatMode.rawValue,
            updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        if let data = try? JSONEncoder().encode(session) {
            sessionPersistenceDefaults.set(data, forKey: sessionPersistenceKey)
            if sessionPersistenceDefaults === UserDefaults.standard,
               let jsonString = String(data: data, encoding: .utf8)
            {
                let engineRef = engine
                let key = sessionPersistenceKey
                let nowMs = session.updatedAtMs
                historyPersistQueue.async {
                    try? engineRef.setPreference(key: key, value: jsonString, updatedAtMs: nowMs)
                }
            }
        }
    }

    private func clearPersistedMainSession() {
        guard !isReadOnlyPreview else { return }
        sessionPersistenceDefaults.removeObject(forKey: sessionPersistenceKey)
        if sessionPersistenceDefaults === UserDefaults.standard {
            let engineRef = engine
            let key = sessionPersistenceKey
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            historyPersistQueue.async {
                try? engineRef.setPreference(key: key, value: "", updatedAtMs: nowMs)
            }
        }
    }

    private func persistCurrentTrackProgress(
        force: Bool,
        resetToZero: Bool = false,
        overridePositionMs: UInt64? = nil
    ) {
        guard !isReadOnlyPreview else { return }
        guard playbackState.activeSource == .main,
              let track = playbackState.currentTrack,
              track.source != .adhkar
        else { return }

        let nowWallMs = Int64(Date().timeIntervalSince1970 * 1000)
        let rawPosMs: UInt64 = {
            if resetToZero { return 0 }
            if let overridePositionMs { return overridePositionMs }
            return activeSourcePositionMs
        }()
        let durMs = effectiveDurationMs

        if !force {
            let movedMs = rawPosMs >= lastHistoryPersistMs
                ? (rawPosMs - lastHistoryPersistMs)
                : (lastHistoryPersistMs - rawPosMs)
            let elapsedWall = nowWallMs - lastHistoryPersistWallMs
            if lastHistoryPersistTrackId == track.id && movedMs < 4_500 && elapsedWall < 5_000 {
                return
            }
        }

        // If user finished within final 3 seconds of the surah, reset saved position to 0 so next play restarts cleanly.
        let clampedPosMs: UInt64 = {
            if resetToZero { return 0 }
            if durMs > 10_000 && rawPosMs + 3_000 >= durMs { return 0 }
            return rawPosMs
        }()

        lastHistoryPersistMs = clampedPosMs
        lastHistoryPersistTrackId = track.id
        lastHistoryPersistWallMs = nowWallMs

        persistTrackProgressRecord(
            track: track,
            positionMs: clampedPosMs,
            durationMs: durMs,
            incrementPlays: false
        )
        persistMainSessionSnapshot(overridePositionMs: clampedPosMs)
    }

    private func persistTrackProgressRecord(
        track: AudioTrack,
        positionMs: UInt64,
        durationMs: UInt64,
        incrementPlays: Bool
    ) {
        guard !isReadOnlyPreview else { return }
        guard track.source != .adhkar else { return }
        ensureSavedPositionsHydrated()

        let keys = Self.historyKeys(for: track)
        savedPositionsByKey[keys.primaryId] = positionMs
        savedPositionsByKey[track.id] = positionMs
        if let secondary = keys.secondaryKey {
            savedPositionsByKey[secondary] = positionMs
        }

        let isUpload = track.id.hasPrefix("upload-")
        let uploadId: String? = isUpload ? String(track.id.dropFirst("upload-".count)) : nil
        let reciterId = track.reciterId ?? (isUpload ? "user-upload" : "")
        guard !reciterId.isEmpty || isUpload else { return }

        let record = ListeningHistoryRecord(
            id: keys.primaryId,
            reciterId: reciterId,
            rewayatId: track.rewayahId,
            surahNumber: track.surah,
            positionMs: positionMs,
            durationMs: durationMs,
            isUserUpload: isUpload,
            userRecitationId: uploadId,
            titleOverride: track.title,
            artistOverride: track.artist,
            playCount: 1,
            updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        let eng = engine
        historyPersistQueue.async {
            try? eng.recordListeningHistory(record, incrementPlays: incrementPlays)
        }
    }

    /// Plays an offline downloaded surah MP3 (`Documents/{padded3}_{reciterId}[_{rewayatId}].mp3`).
    @discardableResult
    public func playOfflineSurah(
        _ surah: SurahMeta,
        reciterId: String,
        reciterName: String,
        rewayatId: String? = nil,
        rewayahSubtitle: String? = nil
    ) -> Bool {
        guard let fileURL = downloadedSurahURL(surah: surah.id, reciterId: reciterId, rewayatId: rewayatId) else {
            return false
        }
        let catalogReciter = try? engine.reciter(id: reciterId)
        let catalogRewayahName = rewayatId.flatMap { resolveCatalogRewayahDisplayName(reciterId: reciterId, rewayahId: $0) }
        let resolvedRewayahLabel = rewayahSubtitle ?? catalogRewayahName
        let track = AudioTrack(
            id: "offline-\(reciterId)-\(rewayatId ?? "default")-\(surah.id)",
            source: .main,
            title: localizedSurahTitle(surah),
            subtitle: resolvedRewayahLabel ?? surah.nameArabic,
            artist: reciterName,
            artworkUrl: catalogReciter?.imageUrl,
            url: fileURL.absoluteString,
            durationMs: UInt64(surah.versesCount) * 8_000,
            surah: surah.id,
            ayah: 1,
            localPath: fileURL.path,
            reciterId: reciterId,
            rewayahId: rewayatId
        )
        activeRewayatIdForTimings = rewayatId
        activeReciterRewayahNameForTimings = resolvedRewayahLabel
        loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
        if let rewayatId {
            loadLiveTimestamps(
                rewayahId: rewayatId,
                surah: surah.id,
                seekToAyah: nil,
                reciterRewayahName: resolvedRewayahLabel
            )
        }
        return true
    }

    /// Plays a user-uploaded local recitation (`Documents/user-recitations/<localPath>`).
    @discardableResult
    public func playUploadedRecitation(
        _ upload: UserUploadRecord,
        reciterName: String? = nil,
        surahMeta: SurahMeta? = nil,
        startPositionMs: UInt64 = 0
    ) -> Bool {
        guard let fileURL = BayaanAudioURLResolver.resolveUploadedRecitationURL(
            localPath: upload.localPath,
            documentsDirectory: documentsDirectory
        ) else {
            return false
        }
        let track = uploadTrack(upload, fileURL: fileURL, reciterName: reciterName, surahMeta: surahMeta)
        activeRewayatIdForTimings = track.rewayahId
        activeReciterRewayahNameForTimings = upload.rewayah
        loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true, startPositionMs: startPositionMs)
        return true
    }

    private func uploadTrack(
        _ upload: UserUploadRecord,
        fileURL: URL,
        reciterName: String?,
        surahMeta: SurahMeta?
    ) -> AudioTrack {
        let language = engine.currentLanguage()
        let surah = surahMeta ?? upload.surahNumber.flatMap { try? engine.surah(number: $0) }
        // As on its row (`UserCollectionStore.displayTitle`).
        let title: String = if upload.uploadType == .surah, let surah {
            M5Formatting.surahDisplayName(surah, language: language)
        } else {
            UserCollectionStore.uploadTitle(upload.title, originalFilename: upload.originalFilename)
        }
        let artist = reciterName ?? BayaanLocalizedText.t(
            engine,
            "home:home.myRecitations",
            language: language,
            en: "My Recitations",
            ar: "تلاواتي"
        )
        return AudioTrack(
            id: "upload-\(upload.id)",
            source: .main,
            title: title,
            subtitle: upload.rewayah ?? upload.style ?? "Upload",
            artist: artist,
            url: fileURL.absoluteString,
            durationMs: upload.durationMs,
            surah: upload.surahNumber,
            ayah: upload.startVerse,
            localPath: fileURL.path,
            reciterId: upload.reciterId,
            // Without a matching stream the name stays, so the player can still show the rewayah.
            rewayahId: uploadStreamId(upload) ?? upload.rewayah
        )
    }

    /// Uploads store their rewayah by name, but follow-along timings are keyed by the reciter's stream id.
    private func uploadStreamId(_ upload: UserUploadRecord) -> String? {
        guard let reciterId = upload.reciterId, let reciter = try? engine.reciter(id: reciterId) else { return nil }
        let style = upload.style ?? ""
        let streams = reciter.rewayat.filter {
            style.isEmpty || $0.rawStyle.caseInsensitiveCompare(style) == .orderedSame
        }
        let match = streams.first { $0.rawName == upload.rewayah }
            ?? streams.first { $0.slug == upload.rewayah }
        return match?.id
    }

    /// Plays a multi-track playlist queue on `Main`.
    public func playPlaylist(
        tracks: [AudioTrack],
        startIndex: UInt32 = 0,
        autoPlay: Bool = true
    ) {
        guard !tracks.isEmpty else { return }
        loadQueue(source: .main, tracks: tracks, startIndex: startIndex, autoPlay: autoPlay)
    }

    /// The rewayah to play for `reciter` when none is asked for: the one the user last chose for them
    /// (`pickRewayatId`), else Hafs (`withHafsFirst`), else the first in the catalogue.
    /// - Returns: `nil` when none of them has `surah` (and its timings, when `needsTimings`).
    func preferredStream(
        for reciter: CatalogReciter,
        surah: UInt16?,
        needsTimings: Bool = false
    ) -> CatalogRewayatStream? {
        let candidates = reciter.rewayat.filter { stream in
            if needsTimings {
                guard stream.hasTimestamps else { return false }
                if let surah, !stream.timestampsSurahList.isEmpty, !stream.timestampsSurahList.contains(surah) {
                    return false
                }
            }
            guard let surah else { return true }
            return stream.surahList.isEmpty || stream.surahTotal >= 114 || stream.surahList.contains(surah)
        }
        let lastChosenId = (try? engine.getPreference(key: "reciterPreferences:\(reciter.id)")) ?? nil
        return candidates.first { $0.id == lastChosenId }
            ?? candidates.first { $0.slug == "hafs" }
            ?? candidates.first
    }

    /// Resolves the user's preferred reciter & audio stream in priority order:
    /// 1. `explicitReciterId` (if supplied),
    /// 2. Mushaf reciter preference (`ui.mushafPlayerReciterId`), only with `preferMushafReciter`,
    /// 3. App Default Reciter (`app_settings.default_reciter_id`),
    /// 4. Built-in Mishary.
    public func resolvePreferredReciter(
        explicitReciterId: String? = nil,
        forSurah surah: UInt16? = nil,
        preferTimestamps: Bool = false,
        preferMushafReciter: Bool = true
    ) -> (reciterId: String, reciterName: String, rewayahId: String, audioBaseUrl: String) {
        let savedSettings = try? engine.getAppSettings()
        let savedMushafId = (try? engine.getPreference(key: MushafReaderStore.reciterPrefKey))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let savedDefaultId = savedSettings?.defaultReciterId?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let preferredRewayahId = savedSettings?.defaultRewayatId?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let orderedPrefs: [String?] = preferMushafReciter
            ? [savedMushafId, savedDefaultId, Self.defaultReciterId]
            : [savedDefaultId, Self.defaultReciterId]
        let candidates: [String] = ([explicitReciterId?.trimmingCharacters(in: .whitespacesAndNewlines)] + orderedPrefs)
            .compactMap { val in
                guard let val, !val.isEmpty else { return nil }
                return val
            }

        let coversSurah: (CatalogRewayatStream) -> Bool = { stream in
            guard let surah else { return true }
            return stream.surahList.contains(surah) || stream.surahTotal >= 114 || stream.surahList.isEmpty
        }

        for candidateId in candidates {
            if let rec = try? engine.reciter(id: candidateId) {
                let stream: CatalogRewayatStream? = {
                    if let preferredRewayahId, !preferredRewayahId.isEmpty,
                       let exact = rec.rewayat.first(where: { $0.id == preferredRewayahId && coversSurah($0) }) {
                        return exact
                    }
                    if preferTimestamps, let timed = preferredStream(for: rec, surah: surah, needsTimings: true) {
                        return timed
                    }
                    return preferredStream(for: rec, surah: surah) ?? rec.rewayat.first
                }()
                if let stream, !stream.serverUrl.isEmpty {
                    let isArabic = engine.currentLanguage() == .ar
                    let resolvedName: String = {
                        if let localized = try? engine.reciterDisplayName(reciterId: rec.id, arabic: isArabic) {
                            let trimmed = localized.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty { return trimmed }
                        }
                        if isArabic, let ar = rec.nameArabic, !ar.isEmpty { return ar }
                        return rec.name
                    }()
                    return (rec.id, resolvedName, stream.id, stream.serverUrl)
                }
            }
        }

        return (
            BayaanAudioPlayer.defaultReciterId,
            BayaanAudioPlayer.defaultReciterName,
            BayaanAudioPlayer.defaultRewayahId,
            BayaanAudioPlayer.defaultAudioServer
        )
    }

    public func playVerse(
        _ verseKey: VerseKey,
        surahName: String,
        reciterId: String? = nil,
        reciterName: String? = nil,
        rewayahId: String? = nil,
        audioBaseUrl: String? = nil
    ) {
        let resolved = resolvePreferredReciter(
            explicitReciterId: reciterId,
            forSurah: verseKey.surah,
            preferTimestamps: true
        )
        let effectiveReciterId = (reciterId?.isEmpty == false) ? reciterId! : resolved.reciterId
        let effectiveReciterName = (reciterName?.isEmpty == false) ? reciterName! : resolved.reciterName
        let effectiveRewayahId = (rewayahId?.isEmpty == false) ? rewayahId! : resolved.rewayahId
        let effectiveAudioBaseUrl = (audioBaseUrl?.isEmpty == false) ? audioBaseUrl! : resolved.audioBaseUrl

        // A queue on the Mushaf channel would not end a reader session, which then takes this audio's positions.
        if mushafState.active {
            _ = try? mushafStop()
        }
        if repeatStudio.isActive {
            stopVerseRepeatStudio()
        }
        _ = try? startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: effectiveRewayahId,
            reciterName: effectiveReciterName,
            serverUrl: effectiveAudioBaseUrl,
            surah: verseKey.surah,
            startAyah: verseKey.ayah,
            rangeStartSurah: verseKey.surah,
            rangeStartAyah: verseKey.ayah,
            rangeEndSurah: verseKey.surah,
            rangeEndAyah: QuranCatalog.verseCount(forSurah: verseKey.surah),
            rate: playbackState.playbackRate,
            reciterRewayahName: timingRewayahName(reciterId: effectiveReciterId, rewayahId: effectiveRewayahId),
            mushafRewayah: displayedMushafRewayah,
            reciterId: effectiveReciterId
        ))
    }

    // MARK: - Rust-Driven Mushaf Ayah-by-Ayah & Offline Cross-Surah Player

    /// Starts Rust's unified Mushaf ayah-by-ayah player (consulting local `timestamps_v5.db` /
    /// bundled `timestamps.db` BEFORE CDN `FetchTimestamps` and resolving non-Hafs rewayah numbering).
    @discardableResult
    public func startMushafPlayback(_ request: MushafPlaybackRequestModel) throws -> UnifiedAudioTransition {
        activeRewayatIdForTimings = request.rewayatId
        activeReciterRewayahNameForTimings = request.reciterRewayahName
        mushafReciterRewayahName = request.reciterRewayahName
        activeMushafReciterId = request.reciterId
            ?? resolveReciterIdFromCatalog(rewayatId: request.rewayatId, reciterName: request.reciterName)
        let transition = try engine.mushafPlayerStartM4(request)
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafNextVerse() throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerNextVerse()
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafPreviousVerse() throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerPreviousVerse()
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafPause() throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerPauseM4()
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafResume() throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerResumeM4()
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafStop() throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerStopM4()
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafSetRate(_ rate: Float) throws -> UnifiedAudioTransition {
        let clamped = min(2.0, max(0.5, rate))
        persistedPlaybackRate = clamped
        persistPlaybackSpeedToEngine(clamped)
        let transition = try engine.mushafPlayerSetRate(clamped)
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafSetRepeatCounts(verseRepeat: UInt32, rangeRepeat: UInt32) throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerSetRepeatCounts(
            verseRepeat: verseRepeat,
            rangeRepeat: rangeRepeat
        )
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafSetRange(
        start: VerseKey?,
        end: VerseKey?
    ) throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerSetRange(
            rangeStartSurah: start?.surah,
            rangeStartAyah: start?.ayah,
            rangeEndSurah: end?.surah,
            rangeEndAyah: end?.ayah
        )
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    // MARK: - Structured Hisnul Muslim Adhkar Session Playback

    /// Starts a structured Adhkar session in Rust (including Play-All Next/Prev lock-screen controls
    /// and bundled `bayaan_data/audio/adhkar/*.mp3` resolution).
    @discardableResult
    public func startAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: [AdhkarItemSpecModel],
        startIndex: UInt32 = 0,
        autoPlay: Bool = true,
        startPositionMs: UInt64 = 0
    ) throws -> UnifiedAudioTransition {
        let resolvedItems = items.map { item -> AdhkarItemSpecModel in
            let bundled = BayaanAudioURLResolver.resolveBundledAdhkarURL(
                audioFileOrURL: item.track.url,
                bundledDataRoots: bundledDataRoots
            )
            let updatedTrack = AudioTrack(
                id: item.track.id,
                source: .adhkar,
                title: item.track.title,
                subtitle: item.track.subtitle,
                artist: item.track.artist,
                artworkUrl: item.track.artworkUrl,
                url: bundled?.absoluteString ?? item.track.url,
                durationMs: item.track.durationMs,
                surah: item.track.surah,
                ayah: item.track.ayah,
                localPath: bundled?.path ?? item.track.localPath,
                reciterId: item.track.reciterId,
                rewayahId: item.track.rewayahId
            )
            return AdhkarItemSpecModel(track: updatedTrack, repeatCount: item.repeatCount)
        }
        pendingInitialStartPositionMs = startPositionMs
        let transition = try engine.audioUnifiedStartAdhkarSession(
            categoryId: categoryId,
            categoryTitle: categoryTitle,
            items: resolvedItems,
            startIndex: startIndex,
            autoPlay: autoPlay
        )
        applyOwnedUnifiedTransition(transition)
        if startPositionMs > 0 {
            _ = try? engine.audioUnifiedSyncPositionMs(source: .adhkar, positionMs: startPositionMs)
            livePositionMs = startPositionMs
            timeClock.update(positionMs: startPositionMs, durationMs: effectiveDurationMs, immediate: true)
            pendingInitialStartPositionMs = 0
        }
        return transition
    }

    // MARK: - CarPlay & Rewayah Notice Controls

    public func setCarMode(_ enabled: Bool) {
        if let transition = try? engine.audioSetCarMode(enabled) {
            applyOwnedUnifiedTransition(transition)
        } else {
            carMode = enabled
            (backend as? any LockScreenContextAwareAudioBackend)?.updateLockScreenContext(
                carMode: enabled,
                adhkarTrackControls: adhkarTrackControls,
                repeatMode: playbackState.repeatMode
            )
        }
    }

    public func setCarAyahLabel(_ label: String?) {
        guard lastCarAyahLabel != label else { return }
        lastCarAyahLabel = label
        if let transition = try? engine.audioSetCarAyahLabel(label) {
            applyOwnedUnifiedTransition(transition)
        }
    }

    @discardableResult
    public func skipMushafVerseIfHeld(forward: Bool) -> Bool {
        guard let transition = (try? engine.audioSkipMushafVerseIfHeld(forward: forward)) ?? nil else {
            return false
        }
        applyOwnedUnifiedTransition(transition)
        return true
    }

    public func reportSavedRewayahFallback(from rewayah: RewayahId) {
        if let transition = try? engine.audioReportSavedRewayahFallback(fromRewayah: rewayah) {
            applyOwnedUnifiedTransition(transition)
        }
    }

    /// Surfaces a user-facing notice banner through `PlayerNoticesOverlayHost`
    /// (e.g. download failures initiated from FullPlayer options).
    public func postNotice(_ notice: AudioNoticeModel) {
        activeNotice = notice
        onNoticeEmitted?(notice)
    }

    public func dismissActiveNotice() {
        activeNotice = nil
    }

    public func dismissPlaybackFailure() {
        playbackFailureMessage = nil
    }

    /// Resolves a track's canonical display rewayah via Rust `ReciterCatalog` + `TimingNumberingService`
    /// WITHOUT feeding Arabic surah subtitles (e.g. `"الفاتحة"`) or opaque UUID/numeric catalog IDs
    /// as explicit rewayah names (eliminating false `"Showing in Hafs"` fallback toasts).
    public func resolvedRewayah(for track: AudioTrack?) -> ResolvedTrackRewayahModel {
        guard let track else {
            return engine.audioResolveTrackRewayah(
                rewayahName: nil,
                rawRewayahId: nil,
                hadExplicitRewayah: false
            )
        }
        let catalogName: String? = {
            if let rid = track.reciterId, !rid.isEmpty, let rw = track.rewayahId, !rw.isEmpty {
                return timingRewayahName(reciterId: rid, rewayahId: rw)
            }
            return nil
        }()
        let rememberedName: String? = track.rewayahId.flatMap {
            $0.isEmpty ? nil : engine.timingGetRememberedRewayah(rewayatId: $0)
        }
        let isUpload = track.id.hasPrefix("upload-")
        let explicitName = catalogName ?? rememberedName
        let rawId = track.rewayahId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let isOpaqueCatalogId: Bool = {
            guard let rawId, !rawId.isEmpty else { return false }
            if UUID(uuidString: rawId) != nil { return true }
            return rawId.allSatisfy(\.isNumber)
        }()
        let effectiveRawId: String? = (isOpaqueCatalogId && !isUpload) ? nil : (rawId?.isEmpty == true ? nil : rawId)
        let hadExplicit = (explicitName?.isEmpty == false) || (effectiveRawId != nil)
        return engine.audioResolveTrackRewayah(
            rewayahName: explicitName,
            rawRewayahId: effectiveRawId,
            hadExplicitRewayah: hadExplicit
        )
    }

    private func resolveCatalogRewayahDisplayName(reciterId: String, rewayahId: String) -> String? {
        guard !reciterId.isEmpty, !rewayahId.isEmpty else { return nil }
        if let reciter = try? engine.reciter(id: reciterId),
           let stream = reciter.rewayat.first(where: { $0.id == rewayahId }),
           !stream.displayName.isEmpty {
            return stream.displayName
        }
        return nil
    }

    /// The catalogue's own name (`rewayat.name` in RN); Rust does not know every display name.
    private func timingRewayahName(reciterId: String, rewayahId: String) -> String? {
        guard !reciterId.isEmpty, !rewayahId.isEmpty,
              let reciter = try? engine.reciter(id: reciterId),
              let stream = reciter.rewayat.first(where: { $0.id == rewayahId }),
              !stream.rawName.isEmpty
        else { return nil }
        return stream.rawName
    }

    private func resolveReciterRewayahNameForTimings(
        explicit: String?,
        rewayahId: String
    ) -> String? {
        // The catalogue comes first: screens pass the label they show, which Rust may not know.
        if let track = playbackState.currentTrack,
           track.rewayahId == rewayahId,
           let reciterId = track.reciterId,
           let catalogName = timingRewayahName(reciterId: reciterId, rewayahId: rewayahId)
        {
            return catalogName
        }
        if let explicit, !explicit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return explicit
        }
        if !rewayahId.isEmpty,
           let remembered = engine.timingGetRememberedRewayah(rewayatId: rewayahId),
           !remembered.isEmpty
        {
            return remembered
        }
        return nil
    }

    // MARK: - Live & Offline Timestamps + TimingNumberingService + Word Sync

    /// Loads Follow-Along ayah timings offline-first from Rust `timestamps_v5.db` / bundled `timestamps.db`
    /// (`ADR-006`). Only when offline timings are absent does it fetch CDN JSON via the shared
    /// `downloadExecutor` and delegate JSON parsing & `timestamps_v5.db` caching 100% to Rust.
    public func loadLiveTimestamps(
        rewayahId: String,
        surah: UInt16,
        seekToAyah: UInt16? = nil,
        reciterRewayahName: String? = nil
    ) {
        timestampsLoadGeneration &+= 1
        let generation = timestampsLoadGeneration
        failedTimestampsRequest = nil
        let matchedReciterId: String? = {
            guard let track = playbackState.currentTrack,
                  track.surah == surah,
                  track.rewayahId == rewayahId
            else { return nil }
            return track.reciterId
        }()
        lastRequestedTimestampsKey = LoadedTimestampsKey(
            surah: surah,
            rewayahId: rewayahId,
            reciterId: matchedReciterId
        )
        timestampsTask?.cancel()
        timestampsTask = nil
        sampleSurahsTask?.cancel()
        activeRewayatIdForTimings = rewayahId
        // Always update `activeReciterRewayahNameForTimings` so a previous reciter's non-Hafs
        // rewayah (e.g. "Warsh") never leaks into subsequent tracks whose rewayah name is nil.
        activeReciterRewayahNameForTimings = resolveReciterRewayahNameForTimings(
            explicit: reciterRewayahName,
            rewayahId: rewayahId
        )
        trackRewayahCache = nil
        if loadedTimingsRewayatId != rewayahId || currentSurahTimestamps.first?.surahNumber != surah {
            clearLoadedTimings()
        }

        // 1. Synchronous offline-first fast path in Rust `timestamps_v5.db` / bundled `timestamps.db`
        //    (zero network, immediate `currentSurahMapping` + `isFollowAlongAvailable` hydration).
        //    If cached locally with stale `data_version < 2`, serve offline immediately AND trigger
        //    a non-blocking background CDN upgrade so `timestamps_v5.db` upgrades seamlessly.
        let localStatus = engine.timestampsLocalSurahStatus(rewayatId: rewayahId, surah: surah)
        if localStatus.isCached {
            if let rawTimings = try? engine.timestampsRawForSurah(rewayatId: rewayahId, surah: surah),
               !rawTimings.isEmpty {
                activeSurahCachedInRust = true
                loadedTimingsRewayatId = rewayahId
                currentRawTimings = rawTimings
                resolveOfflineSurahMapping(
                    rewayatId: rewayahId,
                    surah: surah,
                    raw: rawTimings,
                    reciterRewayahName: activeReciterRewayahNameForTimings
                )
                applyRustRawTimings(rawTimings, surah: surah, seekToAyah: seekToAyah)
                if localStatus.isFresh {
                    return
                }
            } else if let hafsTimings = try? engine.timestampsForSurah(rewayatId: rewayahId, surah: surah),
                      !hafsTimings.isEmpty {
                activeSurahCachedInRust = true
                applyRustTimings(hafsTimings, surah: surah, seekToAyah: seekToAyah)
                if localStatus.isFresh {
                    return
                }
            }
        } else {
            activeSurahCachedInRust = false
        }

        // 2. Online CDN fallback / stale v0/v1 upgrade via shared executor.
        guard let executor = downloadExecutor else { return }
        timestampsTask = Task { @MainActor [weak self] in
            let json = try? await executor.fetchTimestampsJSON(rewayahId: rewayahId, surah: surah)
            guard !Task.isCancelled, let self, self.timestampsLoadGeneration == generation else { return }
            self.timestampsTask = nil
            guard let json else {
                if !localStatus.isCached {
                    self.failedTimestampsRequest = (rewayahId, surah, reciterRewayahName)
                }
                return
            }
            self.applyCdnTimestampsJson(
                rewayahId: rewayahId,
                surah: surah,
                json: json,
                seekToAyah: localStatus.isCached ? nil : seekToAyah,
                reciterRewayahName: reciterRewayahName
            )
            // A file with no verses in it (damaged, or a captive portal's page) is a failed load too.
            if !localStatus.isCached, self.currentSurahTimestamps.isEmpty {
                self.failedTimestampsRequest = (rewayahId, surah, reciterRewayahName)
            }
        }
    }

    /// Loads verse timings again after a failed request (`retryTimestamps` in `timestampStore.ts`). Call
    /// when the connection returns and when the app becomes active.
    public func retryFailedTimestampsIfNeeded() {
        guard let request = failedTimestampsRequest,
              playbackState.activeSource == .main,
              !readerOwnsPlayback,
              let track = playbackState.currentTrack,
              track.surah == request.surah,
              track.rewayahId == request.rewayahId
        else { return }
        loadLiveTimestamps(
            rewayahId: request.rewayahId,
            surah: request.surah,
            reciterRewayahName: request.reciterRewayahName
        )
    }

    /// Applies raw CDN timestamp JSON strictly through Rust's parser, `timestamps_v5.db` cache,
    /// `TimingNumberingService`, and Mushaf player engine (zero Swift JSON parsing).
    public func applyCdnTimestampsJson(
        rewayahId: String,
        surah: UInt16,
        json: String,
        seekToAyah: UInt16? = nil,
        reciterRewayahName: String? = nil
    ) {
        timestampsLoadGeneration &+= 1
        timestampsTask?.cancel()
        timestampsTask = nil
        failedTimestampsRequest = nil
        activeRewayatIdForTimings = rewayahId
        if playbackState.activeSource == .main,
           !readerOwnsPlayback,
           let track = playbackState.currentTrack,
           track.surah == surah,
           track.rewayahId == rewayahId
        {
            lastRequestedTimestampsKey = LoadedTimestampsKey(
                surah: surah,
                rewayahId: rewayahId,
                reciterId: track.reciterId
            )
        }
        activeReciterRewayahNameForTimings = resolveReciterRewayahNameForTimings(
            explicit: reciterRewayahName,
            rewayahId: rewayahId
        )

        // Best-effort cache into local `timestamps_v5.db` for future offline cross-surah use.
        let cachedCount = (try? engine.timestampsCacheSurahJson(rewayatId: rewayahId, surah: surah, json: json, source: "r2")) ?? 0
        if cachedCount > 0 || engine.timestampsIsSurahCachedLocally(rewayatId: rewayahId, surah: surah) {
            activeSurahCachedInRust = true
        }

        // Resolve full `TimingNumberingService` rewayah mapping in Rust.
        if let mapping = try? engine.timingResolveSurahNumbering(
            rewayatId: rewayahId,
            surah: surah,
            timingsJson: json,
            reciterRewayahName: activeReciterRewayahNameForTimings,
            mushafRewayah: timingDisplayRewayah
        ) {
            loadedTimingsRewayatId = rewayahId
            currentSurahMapping = mapping
            if mapping.needsSetClass {
                fetchDiscriminatingSampleSurahsIfNeeded(
                    rewayatId: rewayahId,
                    targetSurah: surah,
                    mapping: mapping,
                    reciterRewayahName: activeReciterRewayahNameForTimings
                )
            }
        }

        // `MINOR-6`: Only feed Mushaf player engine when Mushaf playback is active so Main
        // playback CDN timing loads never bump `transition_seq`, emit an empty observer
        // `AudioTransition`, or wipe `lastEffects`.
        if mushafState.active,
           let transition = try? engine.mushafPlayerProvideTimestampsJsonM4(
               rewayatId: rewayahId,
               surah: surah,
               json: json
           ) {
            applyOwnedUnifiedTransition(transition)
        }

        if let raw = try? engine.timestampsRawForSurah(rewayatId: rewayahId, surah: surah), !raw.isEmpty {
            activeSurahCachedInRust = true
            loadedTimingsRewayatId = rewayahId
            currentRawTimings = raw
            applyRustRawTimings(raw, surah: surah, seekToAyah: seekToAyah)
            return
        }

        guard let parsed = try? engine.parseCdnTimestampsJson(surah: surah, json: json), !parsed.isEmpty else {
            return
        }
        applyRustTimings(parsed, surah: surah, seekToAyah: seekToAyah)
    }

    /// Registers word-level timing segments for `ayah` so 50 ms position ticks highlight words via
    /// Rust's O(log n) `timingLookupWordAtPosition`.
    public func setWordTimings(ayah: UInt16, segments: [WordTimingSegmentModel]) {
        currentWordSegmentsByAyah[ayah] = segments.sorted {
            ($0.timestampFromMs, $0.wordPosition) < ($1.timestampFromMs, $1.wordPosition)
        }
        updateActiveWordSegment(atMs: playbackState.positionMs)
    }

    public func clearWordTimings() {
        currentWordSegmentsByAyah.removeAll()
        currentWordSegment = nil
    }

    private func applyRustRawTimings(_ raw: [RawAyahTimingModel], surah: UInt16, seekToAyah: UInt16?) {
        let activeSurah = readerOwnsPlayback ? mushafState.currentSurah : playbackState.currentTrack?.surah
        guard activeSurah == surah else { return }
        let mapped = raw
            .filter { $0.ayah > 0 }
            .map { timing in
                AyahTimestamp(
                    surahNumber: timing.surah == 0 ? surah : timing.surah,
                    ayahNumber: timing.ayah,
                    timestampFromMs: timing.timestampFromMs,
                    timestampToMs: timing.timestampToMs
                )
            }
        guard !mapped.isEmpty else { return }
        let didSeekForRepeatStudio = applySurahTimestamps(mapped, fromRustCache: true)
        if !didSeekForRepeatStudio, let targetAyah = seekToAyah, targetAyah > 1 {
            if let rewayatId = activeRewayatIdForTimings,
               let startEntry = (try? engine.timingStartEntryForHafsAyah(
                   rewayatId: rewayatId,
                   surah: surah,
                   hafsAyah: targetAyah,
                   reciterRewayahName: activeReciterRewayahNameForTimings
               )) ?? nil {
                // First the verse, so that the lock screen update of the seek already names it.
                updateActiveTimestamp(atMs: startEntry.timestampFromMs)
                dispatch(.seekTo(positionMs: startEntry.timestampFromMs))
            } else {
                self.seekToAyah(targetAyah, notify: false)
            }
        }
    }

    private func applyRustTimings(_ timings: [AyahTimingModel], surah: UInt16, seekToAyah: UInt16?) {
        let activeSurah = readerOwnsPlayback ? mushafState.currentSurah : playbackState.currentTrack?.surah
        guard activeSurah == surah else { return }
        let mapped = timings.map { timing in
            AyahTimestamp(
                surahNumber: timing.verseKey.surah,
                ayahNumber: timing.verseKey.ayah,
                timestampFromMs: timing.timestampFromMs,
                timestampToMs: timing.timestampToMs
            )
        }
        guard !mapped.isEmpty else { return }
        let didSeekForRepeatStudio = applySurahTimestamps(mapped, fromRustCache: true)
        if !didSeekForRepeatStudio, let targetAyah = seekToAyah, targetAyah > 1 {
            self.seekToAyah(targetAyah, notify: false)
        }
    }

    public func syncPositionMs(_ ms: UInt64) {
        syncPositionMsInternal(ms, enforceRepeatSeekSettle: false, timestampsAlreadyUpdatedAtMs: nil)
    }

    private func syncPositionMsInternal(
        _ ms: UInt64,
        enforceRepeatSeekSettle: Bool,
        timestampsAlreadyUpdatedAtMs: UInt64?
    ) {
        if activeChannel == .mushaf && mushafState.active {
            if let transition = try? engine.mushafPlayerTick(positionMs: ms) {
                if !transition.effects.isEmpty {
                    applyOwnedUnifiedTransition(transition)
                } else if !transition.notices.isEmpty
                    || self.activeChannel != transition.activeChannel
                    || self.activeTrackId != transition.playbackState.currentTrack?.id
                {
                    syncPublishedState(from: transition)
                } else {
                    // Hot 20 Hz Mushaf tick with no effects/track change: update only the leaf
                    // `timeClock` and equality-guarded discrete fields without firing full lock-screen
                    // context sync, sleep-timer FFI, or `onUnifiedStateChanged` cascades.
                    setPlaybackState(transition.playbackState, immediateClock: false)
                    if self.mushafState != transition.mushafState {
                        self.mushafState = transition.mushafState
                    }
                    if self.isInBasmalaIntro != transition.mushafState.inBasmalaIntro {
                        self.isInBasmalaIntro = transition.mushafState.inBasmalaIntro
                    }
                    if self.lockScreen != transition.lockScreen {
                        self.lockScreen = transition.lockScreen
                    }
                }
            }
            if timestampsAlreadyUpdatedAtMs != ms {
                updateActiveTimestamp(atMs: ms)
                updateActiveWordSegment(atMs: ms)
            }
            return
        }

        guard let source = playbackState.activeSource else { return }
        var effectiveDisplayMs = ms
        let unifiedTransition: UnifiedAudioTransition?
        if repeatStudio.isActive {
            let nowMs = UInt64(max(0, clockMsProvider()))
            unifiedTransition = try? engine.audioRepeatStudioTick(
                source: source,
                positionMs: ms,
                nowMs: nowMs,
                enforceSeekSettle: enforceRepeatSeekSettle
            )
        } else {
            unifiedTransition = try? engine.audioUnifiedSyncPositionMs(source: source, positionMs: ms)
        }

        if let unified = unifiedTransition {
            setPlaybackState(unified.playbackState, immediateClock: false)
            syncMiniPlayerMetadata(from: unified.playbackState)
            if self.capabilities != unified.capabilities {
                self.capabilities = unified.capabilities
            }
            if self.lockScreen != unified.lockScreen {
                self.lockScreen = unified.lockScreen
            }
            var executed: [AudioEffect] = []
            var sawExplicitAmbientEffect = false
            for fx in unified.effects {
                switch fx {
                case let .coordinator(audioEffect):
                    if case let .seekToMs(_, seekPosMs) = audioEffect {
                        effectiveDisplayMs = seekPosMs
                    }
                    if let done = executeOnBackend(audioEffect, playback: unified.playbackState) {
                        executed.append(done)
                    }
                case .pauseAllAmbient:
                    sawExplicitAmbientEffect = true
                    if !unified.micActive && ambientMixer.isMasterEnabled && !ambientMixer.isFadingOut {
                        ambientMixer.fadeOut(
                            durationMs: AmbientSoundsMixer.defaultFadeDurationMs,
                            disableAfter: false
                        )
                    }
                default:
                    break
                }
            }
            if self.lastEffects != executed {
                self.lastEffects = executed
            }
            if repeatStudio.isActive {
                if unified.playbackState.repeatMode != .ayahRange {
                    repeatStudio.isActive = false
                    pendingRepeatStudioInitialSeekSurah = nil
                } else if let studioSnap = try? engine.audioRepeatStudioSnapshot(), !studioSnap.active {
                    repeatStudio.isActive = false
                    pendingRepeatStudioInitialSeekSurah = nil
                }
            }
            // `MINOR-2`: Route primary pause transitions (such as `RepeatStudioAction::CompleteAndPause`)
            // through `ambientMixer.syncWithPrimaryPlayback` so `ambientMixer.pauseWithMain` is honored
            // (preserving `isMasterEnabled` & selection) and `previousPrimaryPlaying` stays accurate.
            if !sawExplicitAmbientEffect && !unified.micActive {
                let nowPrimaryPlaying = isPrimaryPlayingState(unified)
                let primaryEnded = unified.playbackState.status == .ended
                let primaryPaused = unified.playbackState.status == .paused
                if primaryEnded {
                    ambientMixer.syncWithPrimaryPlayback(isPrimaryPlaying: false, primaryDidEnd: true)
                    previousPrimaryPlaying = false
                } else if primaryPaused && previousPrimaryPlaying {
                    ambientMixer.syncWithPrimaryPlayback(isPrimaryPlaying: false, primaryDidEnd: false)
                    previousPrimaryPlaying = false
                } else if nowPrimaryPlaying && (!previousPrimaryPlaying || ambientMixer.isPausedWithMain) {
                    ambientMixer.syncWithPrimaryPlayback(isPrimaryPlaying: true, primaryDidEnd: false)
                    previousPrimaryPlaying = true
                }
            } else {
                previousPrimaryPlaying = false
            }
        } else {
            let effects = engine.audioSyncPositionMs(source: source, positionMs: ms)
            if self.lastEffects != effects {
                self.lastEffects = effects
            }
            let updated = engine.audioState()
            for effect in effects {
                _ = executeOnBackend(effect, playback: updated)
            }
            setPlaybackState(updated, immediateClock: false)
            syncMiniPlayerMetadata(from: updated)
        }
        if timestampsAlreadyUpdatedAtMs != effectiveDisplayMs {
            updateActiveTimestamp(atMs: effectiveDisplayMs)
            updateActiveWordSegment(atMs: effectiveDisplayMs)
        }
    }

    // MARK: - Speed, Repeat, Seek ±15s (`PENDING_SEEK_MS`), Persisted Love (`UserDb`)

    public func setPlaybackRate(_ rate: Float) {
        let clamped = min(2.0, max(0.5, rate))
        persistedPlaybackRate = clamped
        persistPlaybackSpeedToEngine(clamped)
        if activeChannel == .mushaf && mushafState.active {
            _ = try? mushafSetRate(clamped)
        } else {
            dispatch(.setRate(rate: clamped))
        }
    }

    public func cycleRepeatMode() {
        if playbackState.activeSource == nil {
            let next: RepeatMode = switch persistedRepeatMode {
            case .off: .all
            case .all: .one
            case .one, .ayahRange: .off
            }
            persistedRepeatMode = next
            persistRepeatModeToEngine(next)
            let current = playbackState
            setPlaybackState(current, immediateClock: false)
            syncMiniPlayerMetadata(from: current)
            return
        }
        if let transition = try? engine.audioCycleRepeatMode() {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: playbackState.activeSource ?? .main)
            let updatedMode = playbackState.repeatMode
            if updatedMode != .ayahRange, isMainPlayerActive {
                persistedRepeatMode = updatedMode
                persistRepeatModeToEngine(updatedMode)
            }
            if !suppressLockScreenForSilentRestore && playbackState.activeSource == .main {
                persistMainSessionSnapshot()
            }
        } else {
            let next: RepeatMode = switch playbackState.repeatMode {
            case .off: .all
            case .all: .one
            case .one, .ayahRange: .off
            }
            dispatch(.setRepeatMode(mode: next))
        }
    }

    /// Relative seek with `PENDING_SEEK_MS = 3000` rapid-tap accumulation (`seekBy.ts:9-76`)
    /// so consecutive quick ±15s taps add up (+30s, +45s) while an `AVPlayer.seek` is in flight,
    /// resetting automatically on track change.
    public func seekBy(seconds: Double) {
        let nowMs = clockMsProvider()
        let trackId = playbackState.currentTrack?.id
        let livePosMs = activeSourcePositionMs
        let basePosMs: UInt64
        if let target = pendingSeekTargetMs,
           pendingSeekTrackId == trackId,
           nowMs >= pendingSeekAtMs,
           nowMs - pendingSeekAtMs < BayaanPlaybackConstants.pendingSeekWindowMs {
            basePosMs = target
        } else {
            basePosMs = livePosMs
        }
        let deltaMs = Int64((seconds * 1000.0).rounded())
        let unclamped = Int64(basePosMs) + deltaMs
        let dur = effectiveDurationMs
        let clamped: UInt64
        if unclamped <= 0 {
            clamped = 0
        } else if dur > 0 {
            clamped = min(dur, UInt64(unclamped))
        } else {
            clamped = UInt64(unclamped)
        }
        pendingSeekTargetMs = clamped
        pendingSeekAtMs = nowMs
        pendingSeekTrackId = trackId
        dispatch(.seekTo(positionMs: clamped))
    }

    public func skipForward15() {
        seekBy(seconds: BayaanPlaybackConstants.skipIntervalSeconds)
    }

    public func skipBackward15() {
        seekBy(seconds: -BayaanPlaybackConstants.skipIntervalSeconds)
    }

    public func refreshLovedTracksFromEngine() {
        persistedLovedSurahs = (try? engine.listFavoriteSurahs()) ?? []
        if let current = playbackState.currentTrack {
            syncLovedIDForTrack(current)
        }
    }

    public var isCurrentTrackLoved: Bool {
        currentTrackSummary.map(isTrackLoved) ?? false
    }

    private func uploadRecitationId(for track: AudioTrack) -> String? {
        guard track.id.hasPrefix("upload-") else { return nil }
        let suffix = String(track.id.dropFirst("upload-".count))
        return suffix.isEmpty ? nil : suffix
    }

    private func isPersistedLoved(track: AudioTrack) -> Bool {
        let uploadId = uploadRecitationId(for: track)
        let surahNum: UInt16 = {
            if let s = track.surah, (1...114).contains(s) {
                return s
            }
            return 0
        }()
        guard surahNum > 0 || uploadId != nil else { return false }

        if (try? engine.isLovedRecitation(
            surahNumber: surahNum,
            reciterId: track.reciterId,
            rewayatId: track.rewayahId,
            userRecitationId: uploadId
        )) == true {
            return true
        }

        let trackReciter = track.reciterId ?? ""
        let trackRewayah = track.rewayahId ?? ""
        let trackUploadId = uploadId ?? ""
        return persistedLovedSurahs.contains { fav in
            if !trackUploadId.isEmpty {
                return (fav.userRecitationId ?? "") == trackUploadId
                    && fav.surahNumber == surahNum
            }
            return fav.surahNumber == surahNum
                && (fav.reciterId ?? "") == trackReciter
                && (fav.rewayatId ?? "") == trackRewayah
                && (fav.userRecitationId ?? "").isEmpty
        }
    }

    private func syncLovedIDForTrack(_ track: AudioTrack) {
        let loved = isPersistedLoved(track: track)
        if loved && !lovedTrackIDs.contains(track.id) {
            lovedTrackIDs.insert(track.id)
        } else if !loved && lovedTrackIDs.contains(track.id) {
            lovedTrackIDs.remove(track.id)
        }
    }

    public func toggleLoveCurrentTrack() {
        guard let track = playbackState.currentTrack else { return }
        let nowMs = clockMsProvider()
        let uploadId = uploadRecitationId(for: track)
        let surahNum: UInt16 = {
            if let s = track.surah, (1...114).contains(s) {
                return s
            }
            return 0
        }()
        // Adhkar cannot be loved, and a love that cannot be saved must not show (`CarPlaybackBridge.ts` `lovedArgs`).
        if surahNum > 0 || uploadId != nil,
           let isNowLoved = try? engine.toggleLovedRecitation(
               surahNumber: surahNum,
               reciterId: track.reciterId,
               rewayatId: track.rewayahId,
               userRecitationId: uploadId,
               nowMs: nowMs
           )
        {
            persistedLovedSurahs = (try? engine.listFavoriteSurahs()) ?? persistedLovedSurahs
            if isNowLoved {
                lovedTrackIDs.insert(track.id)
            } else {
                lovedTrackIDs.remove(track.id)
            }
        }
    }

    public func toggleLoveTrack(id: String) {
        if let current = playbackState.currentTrack, current.id == id {
            toggleLoveCurrentTrack()
            return
        }
        if let track = queueTracks.first(where: { $0.id == id }) {
            let uploadId = uploadRecitationId(for: track)
            let surahNum: UInt16 = {
                if let s = track.surah, (1...114).contains(s) {
                    return s
                }
                return 0
            }()
            if (surahNum > 0 || uploadId != nil),
               let isNowLoved = try? engine.toggleLovedRecitation(
                   surahNumber: surahNum,
                   reciterId: track.reciterId,
                   rewayatId: track.rewayahId,
                   userRecitationId: uploadId,
                   nowMs: clockMsProvider()
               )
            {
                persistedLovedSurahs = (try? engine.listFavoriteSurahs()) ?? persistedLovedSurahs
                if isNowLoved {
                    lovedTrackIDs.insert(id)
                } else {
                    lovedTrackIDs.remove(id)
                }
                return
            }
        }
        if lovedTrackIDs.contains(id) {
            lovedTrackIDs.remove(id)
        } else {
            lovedTrackIDs.insert(id)
        }
    }

    public func isTrackLoved(_ id: String) -> Bool {
        if let current = currentTrackSummary, current.id == id {
            return isTrackLoved(current)
        }
        if let queued = queueTracks.first(where: { $0.id == id }) {
            return isTrackLoved(queued)
        }
        return lovedTrackIDs.contains(id)
    }

    private func matchesPersistedLovedInMemory(track: AudioTrack) -> Bool {
        let uploadId = uploadRecitationId(for: track)
        let surahNum: UInt16 = {
            if let s = track.surah, (1...114).contains(s) {
                return s
            }
            return 0
        }()
        guard surahNum > 0 || uploadId != nil else { return false }

        let trackReciter = track.reciterId ?? ""
        let trackRewayah = track.rewayahId ?? ""
        let trackUploadId = uploadId ?? ""
        return persistedLovedSurahs.contains { fav in
            if !trackUploadId.isEmpty {
                return (fav.userRecitationId ?? "") == trackUploadId
                    && fav.surahNumber == surahNum
            }
            return fav.surahNumber == surahNum
                && (fav.reciterId ?? "") == trackReciter
                && (fav.rewayatId ?? "") == trackRewayah
                && (fav.userRecitationId ?? "").isEmpty
        }
    }

    public func isTrackLoved(_ track: AudioTrack) -> Bool {
        lovedTrackIDs.contains(track.id) || matchesPersistedLovedInMemory(track: track)
    }

    // MARK: - Rust-Owned Queue Management (Play Next, Add, Reorder, Remove, Jump, Shuffle, Clear)

    public func refreshQueueSnapshot(source: AudioSourceKind? = nil) {
        let target = source ?? playbackState.activeSource ?? .main
        guard target == .main || target == .mushaf else { return }
        if let snap = try? engine.audioQueueSnapshot(source: target) {
            queueTracks = snap.tracks
            isShuffled = snap.shuffled
        }
    }

    private func refreshQueueSnapshotIfNeeded(for channel: AudioChannelKind) {
        switch channel {
        case .main: refreshQueueSnapshot(source: .main)
        case .mushaf where !mushafState.active: refreshQueueSnapshot(source: .mushaf)
        default: break
        }
    }

    public func playNext(_ track: AudioTrack, source: AudioSourceKind = .main) {
        if let transition = try? engine.audioQueuePlayNext(source: source, track: track) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
            if source == .main {
                syncCuedMainTrack()
                persistMainSessionSnapshot()
            }
        }
    }

    public func addToQueue(_ tracks: [AudioTrack], source: AudioSourceKind = .main) {
        guard !tracks.isEmpty else { return }
        if let transition = try? engine.audioQueueAdd(source: source, tracks: tracks) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
            if source == .main {
                syncCuedMainTrack()
                persistMainSessionSnapshot()
            }
        }
    }

    public func moveQueueTracks(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard !queueTracks.isEmpty else { return }
        let targetSource = (playbackState.activeSource == .mushaf) ? AudioSourceKind.mushaf : AudioSourceKind.main
        if source.count == 1, let from = source.first {
            let destIndex = destination > from ? (destination - 1) : destination
            let clampedDest = min(max(0, destIndex), queueTracks.count - 1)
            if let transition = try? engine.audioQueueReorder(
                source: targetSource,
                fromIndex: UInt32(from),
                toIndex: UInt32(clampedDest)
            ) {
                applyOwnedUnifiedTransition(transition)
                refreshQueueSnapshot(source: targetSource)
                if targetSource == .main {
                    persistMainSessionSnapshot()
                }
                return
            }
        }

        // Multi-index fallback preserving current track
        let currentTrackId = playbackState.currentTrack?.id
        var updated = queueTracks
        updated.move(fromOffsets: source, toOffset: destination)
        queueTracks = updated
        let newIndex = currentTrackId.flatMap { id in updated.firstIndex(where: { $0.id == id }) } ?? 0
        loadQueueUnified(
            source: targetSource,
            tracks: updated,
            startIndex: UInt32(newIndex),
            autoPlay: isActivelyPlaying
        )
        refreshQueueSnapshot(source: targetSource)
        if targetSource == .main {
            persistMainSessionSnapshot()
        }
    }

    public func removeQueueTrack(at index: Int) {
        guard queueTracks.indices.contains(index) else { return }
        let targetSource = (playbackState.activeSource == .mushaf) ? AudioSourceKind.mushaf : AudioSourceKind.main
        if let transition = try? engine.audioQueueRemove(source: targetSource, index: UInt32(index)) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: targetSource)
            if targetSource == .main {
                syncCuedMainTrack()
                if queueTracks.isEmpty || playbackState.currentTrack == nil {
                    clearPersistedMainSession()
                } else {
                    persistMainSessionSnapshot()
                }
            }
            return
        }
        dispatch(.stop)
    }

    public func jumpToQueueIndex(_ index: Int, autoPlay: Bool = true) {
        guard queueTracks.indices.contains(index) else { return }
        let targetSource = (playbackState.activeSource == .mushaf) ? AudioSourceKind.mushaf : AudioSourceKind.main
        if let transition = try? engine.audioQueueJumpTo(
            source: targetSource,
            index: UInt32(index),
            autoPlay: autoPlay
        ) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: targetSource)
            if targetSource == .main {
                syncCuedMainTrack()
                persistMainSessionSnapshot()
            }
            if let track = transition.playbackState.currentTrack,
               let surah = track.surah,
               let rw = track.rewayahId,
               !rw.isEmpty {
                let key = LoadedTimestampsKey(surah: surah, rewayahId: rw, reciterId: track.reciterId)
                if lastRequestedTimestampsKey != key {
                    let rwName = track.reciterId.flatMap { timingRewayahName(reciterId: $0, rewayahId: rw) }
                    loadLiveTimestamps(rewayahId: rw, surah: surah, seekToAyah: nil, reciterRewayahName: rwName)
                }
            }
        } else {
            loadQueue(source: targetSource, tracks: queueTracks, startIndex: UInt32(index), autoPlay: autoPlay)
        }
    }

    public func clearQueue(source: AudioSourceKind = .main) {
        if let transition = try? engine.audioQueueClear(source: source) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
        }
        if source == .main {
            syncCuedMainTrack()
            clearPersistedMainSession()
        }
    }

    public func clearUpNext() {
        let targetSource = (playbackState.activeSource == .mushaf) ? AudioSourceKind.mushaf : AudioSourceKind.main
        if let transition = try? engine.audioQueueClearUpNext(source: targetSource) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: targetSource)
            if targetSource == .main {
                persistMainSessionSnapshot()
            }
        }
    }

    public func shuffleQueue(source: AudioSourceKind = .main, seed: UInt64? = nil) {
        let resolvedSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        if let transition = try? engine.audioQueueShuffle(source: source, seed: resolvedSeed) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
            if source == .main {
                persistMainSessionSnapshot()
            }
        }
    }

    public func unshuffleQueue(source: AudioSourceKind = .main) {
        if let transition = try? engine.audioQueueUnshuffle(source: source) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
            if source == .main {
                persistMainSessionSnapshot()
            }
        }
    }

    public func shuffleUpNext(source: AudioSourceKind = .main, seed: UInt64? = nil) {
        let resolvedSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        if let transition = try? engine.audioQueueShuffleUpNext(source: source, seed: resolvedSeed) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
            if source == .main {
                persistMainSessionSnapshot()
            }
        }
    }

    public func toggleShuffle(source: AudioSourceKind = .main, seed: UInt64? = nil) {
        if isShuffled {
            unshuffleQueue(source: source)
        } else {
            shuffleQueue(source: source, seed: seed)
        }
    }

    // MARK: - Rust-Driven Sleep Timer (Wall-Clock Deadline Persistence)

    private func startSleepTimerPollingTask() {
        sleepTimerTask?.cancel()
        sleepTimerTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                self.syncSleepTimerWithWallClock()
            }
        }
    }

    public func setSleepTimer(minutes: Int) {
        let clamped = max(1, min(240, minutes))
        sleepTimerTask?.cancel()
        let nowMs = clockMsProvider()
        let deadlineMs = nowMs + Int64(clamped) * 60_000
        sleepTimerDeadline = Date(timeIntervalSince1970: Double(deadlineMs) / 1000.0)
        sleepTimerLastSyncedMs = nowMs
        persistSleepTimerPreference(
            PersistedSleepTimer(mode: "countdown", minutes: clamped, deadlineEpochMs: deadlineMs)
        )

        if let transition = try? engine.audioSetSleepTimerM4(mode: .minutes(UInt32(clamped))) {
            applyOwnedUnifiedTransition(transition)
        } else {
            sleepTimerMode = .countdown(minutes: clamped)
            sleepTimerRemainingSeconds = clamped * 60
            isSleepTimerActive = true
            sleepTimerDisplayMinutes = clamped
            sleepTimerSubMinuteSeconds = nil
        }

        startSleepTimerPollingTask()
    }

    public func setSleepTimerEndOfSurah() {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerDeadline = nil
        sleepTimerLastSyncedMs = 0
        persistSleepTimerPreference(
            PersistedSleepTimer(mode: "endOfSurah", minutes: nil, deadlineEpochMs: nil)
        )
        if let transition = try? engine.audioSetSleepTimerM4(mode: .endOfSurah) {
            applyOwnedUnifiedTransition(transition)
        } else {
            sleepTimerMode = .endOfSurah
            sleepTimerRemainingSeconds = nil
            isSleepTimerActive = true
            sleepTimerDisplayMinutes = nil
            sleepTimerSubMinuteSeconds = nil
        }
    }

    public func cancelSleepTimer() {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerDeadline = nil
        sleepTimerLastSyncedMs = 0
        clearSleepTimerPreference()
        if let transition = try? engine.audioSetSleepTimerM4(mode: nil) {
            applyOwnedUnifiedTransition(transition)
        } else {
            sleepTimerMode = .off
            sleepTimerRemainingSeconds = nil
            isSleepTimerActive = false
            sleepTimerDisplayMinutes = nil
            sleepTimerSubMinuteSeconds = nil
            selectedSleepTimerOption = nil
        }
    }

    /// Deterministic 1-second step (preserved for tight-loop unit tests and manual stepping).
    public func tickSleepTimerOneSecond() {
        guard case .countdown = sleepTimerMode else { return }
        if sleepTimerLastSyncedMs > 0 {
            sleepTimerLastSyncedMs &+= 1_000
        }
        advanceSleepTimer(elapsedMs: 1_000)
    }

    /// Wall-clock deadline synchronization used by the background polling task and
    /// `UIApplication.willEnterForegroundNotification` so iOS low-power / background throttling
    /// never stalls or drifts the countdown (`D2-06`).
    public func syncSleepTimerWithWallClock(nowEpochMs: Int64? = nil) {
        guard case .countdown = sleepTimerMode else { return }
        let currentMs = nowEpochMs ?? clockMsProvider()
        let elapsedMs: UInt64
        if let deadline = sleepTimerDeadline {
            let deadlineMs = Int64(deadline.timeIntervalSince1970 * 1000.0)
            if sleepTimerLastSyncedMs > 0 && currentMs > sleepTimerLastSyncedMs {
                elapsedMs = UInt64(currentMs - sleepTimerLastSyncedMs)
                sleepTimerLastSyncedMs = currentMs
            } else if currentMs >= deadlineMs {
                let fallbackRemaining = UInt64(max(1, sleepTimerRemainingSeconds ?? 1)) * 1_000
                elapsedMs = fallbackRemaining
                sleepTimerLastSyncedMs = currentMs
            } else {
                return
            }
        } else {
            elapsedMs = 1_000
        }
        guard elapsedMs > 0 else { return }
        advanceSleepTimer(elapsedMs: elapsedMs)
    }

    private func advanceSleepTimer(elapsedMs: UInt64) {
        guard case .countdown = sleepTimerMode, elapsedMs > 0 else { return }
        if let transition = try? engine.audioOnSleepTimerTick(elapsedMs: elapsedMs) {
            if transition.effects.isEmpty {
                // Non-expiring countdown tick: project state with strict equality guards
                // without broadcasting an unnecessary coordinator transition.
                syncPublishedState(from: transition)
            } else {
                applyOwnedUnifiedTransition(transition)
            }
            if transition.sleepTimer == nil {
                sleepTimerTask?.cancel()
                sleepTimerTask = nil
                sleepTimerDeadline = nil
                sleepTimerLastSyncedMs = 0
                clearSleepTimerPreference()
            }
            return
        }
        guard let remaining = sleepTimerRemainingSeconds else { return }
        let elapsedSec = max(1, Int((elapsedMs + 500) / 1_000))
        if remaining <= elapsedSec {
            cancelSleepTimer()
            dispatch(.pause)
            if ambientMixer.isMasterEnabled && !ambientMixer.isFadingOut {
                ambientMixer.fadeOut(durationMs: AmbientSoundsMixer.defaultFadeDurationMs, disableAfter: false)
            }
        } else {
            let nextSec = remaining - elapsedSec
            sleepTimerRemainingSeconds = nextSec
            if nextSec >= 60 {
                let mins = max(1, Int(ceil(Double(nextSec) / 60.0)))
                if sleepTimerDisplayMinutes != mins { sleepTimerDisplayMinutes = mins }
                if sleepTimerSubMinuteSeconds != nil { sleepTimerSubMinuteSeconds = nil }
            } else {
                if sleepTimerDisplayMinutes != nil { sleepTimerDisplayMinutes = nil }
                if sleepTimerSubMinuteSeconds != nextSec { sleepTimerSubMinuteSeconds = nextSec }
            }
        }
    }

    // MARK: - Follow-Along & Verse A-B Repeat Studio

    public func setTimestamps(_ timestamps: [AyahTimestamp]) {
        activeSurahCachedInRust = false
        if currentSurahMapping != nil { currentSurahMapping = nil }
        if !currentRawTimings.isEmpty { currentRawTimings = [] }
        applySurahTimestamps(timestamps, fromRustCache: false)
    }

    @discardableResult
    private func applySurahTimestamps(_ timestamps: [AyahTimestamp], fromRustCache: Bool) -> Bool {
        if fromRustCache {
            activeSurahCachedInRust = true
        }
        loadedTimingsRewayatId = fromRustCache ? activeRewayatIdForTimings : playbackState.currentTrack?.rewayahId
        let sorted = timestamps.sorted { $0.ayahNumber < $1.ayahNumber }
        if currentSurahTimestamps != sorted {
            currentSurahTimestamps = sorted
        }
        var didEmitRepeatStudioSeek = false
        if let surah = sorted.first?.surahNumber {
            didEmitRepeatStudioSeek = syncRepeatStudioTimingsToRust(surah: surah)
        }
        updateActiveTimestamp(atMs: playbackState.positionMs)
        return didEmitRepeatStudioSeek
    }

    private func currentRawTimingsForRepeatStudio(surah: UInt16) -> [RawAyahTimingModel] {
        let matchingRaw = currentRawTimings.filter { $0.surah == 0 || $0.surah == surah }
        if !matchingRaw.isEmpty {
            return matchingRaw
        }
        return currentSurahTimestamps
            .filter { $0.surahNumber == surah }
            .map {
                RawAyahTimingModel(
                    surah: $0.surahNumber,
                    ayah: $0.ayahNumber,
                    timestampFromMs: $0.timestampFromMs,
                    timestampToMs: $0.timestampToMs
                )
            }
    }

    @discardableResult
    private func syncRepeatStudioTimingsToRust(surah: UInt16) -> Bool {
        guard repeatStudio.isActive,
              !readerOwnsPlayback,
              repeatStudio.surahNumber == surah
        else { return false }
        let rawTimings = currentRawTimingsForRepeatStudio(surah: surah)
        guard !rawTimings.isEmpty else { return false }
        _ = try? engine.audioRepeatStudioSetTimings(
            surah: surah,
            rewayatId: activeSurahCachedInRust ? activeRewayatIdForTimings : nil,
            reciterRewayahName: activeReciterRewayahNameForTimings,
            rawTimings: rawTimings
        )
        // `MAJOR-4`: When Repeat Studio started on an uncached surah with `fromAyah > 1`,
        // immediately consume Rust's deferred initial seek (`pending_initial_seek`) once
        // usable timestamps arrive so playback jumps to `fromAyah` instead of playing from ayah 1.
        guard pendingRepeatStudioInitialSeekSurah == surah,
              currentSurahMapping?.mode != .disabled,
              let source = playbackState.activeSource
        else { return false }

        let nowMs = UInt64(max(0, clockMsProvider()))
        guard let tickTransition = try? engine.audioRepeatStudioTick(
            source: source,
            positionMs: playbackState.positionMs,
            nowMs: nowMs,
            enforceSeekSettle: true
        ) else { return false }

        var executed: [AudioEffect] = []
        var emittedSeekPosMs: UInt64?
        for fx in tickTransition.effects {
            if case let .coordinator(audioEffect) = fx {
                if case let .seekToMs(_, posMs) = audioEffect {
                    emittedSeekPosMs = posMs
                }
                if let done = executeOnBackend(audioEffect, playback: tickTransition.playbackState) {
                    executed.append(done)
                }
            }
        }
        pendingRepeatStudioInitialSeekSurah = nil
        if let seekPosMs = emittedSeekPosMs {
            setPlaybackState(tickTransition.playbackState, immediateClock: true)
            syncMiniPlayerMetadata(from: tickTransition.playbackState)
            if self.capabilities != tickTransition.capabilities {
                self.capabilities = tickTransition.capabilities
            }
            if self.lockScreen != tickTransition.lockScreen {
                self.lockScreen = tickTransition.lockScreen
            }
            if self.lastEffects != executed {
                self.lastEffects = executed
            }
            updateActiveTimestamp(atMs: seekPosMs)
            return true
        }
        return false
    }

    /// Seeks directly to a displayed rewayah verse unit (`unitKey`, e.g. Warsh `"1:7"` or
    /// Bazzi `"112:4"`) via Rust's `TimingNumberingService` mapping so tapping the second half
    /// of a split non-Hafs verse seeks to that segment instead of jumping back to the first half
    /// (`MINOR-4`). Falls back cleanly to `seekToAyah(fallbackHafsAyah)` when unavailable.
    public func seekToRewayahUnit(
        _ unitKey: String,
        rewayah: RewayahId,
        fallbackHafsAyah: UInt16
    ) {
        guard rewayah != .hafs,
              let surah = playbackState.currentTrack?.surah
        else {
            seekToAyah(fallbackHafsAyah)
            return
        }

        let resolvedMapping: SurahTimingMappingModel? = {
            if let rewayatId = activeRewayatIdForTimings,
               let local = (try? engine.timingResolveLocalSurahNumbering(
                   rewayatId: rewayatId,
                   surah: surah,
                   reciterRewayahName: activeReciterRewayahNameForTimings,
                   mushafRewayah: rewayah
               )) ?? nil {
                return local
            }
            if let current = currentSurahMapping, current.surah == surah {
                return current
            }
            return nil
        }()

        if let mapping = resolvedMapping, mapping.mode != .disabled {
            let matchedEntry: MappedAyahTimingModel? =
                mapping.entries.first(where: { $0.unitKeys.contains(unitKey) })
                ?? (mapping.mode == .riwayah
                    ? mapping.entries.first(where: { $0.reciterVerseKey == unitKey })
                    : nil)
            if let hit = matchedEntry {
                currentMappedAyah = hit
                let ts = AyahTimestamp(
                    surahNumber: hit.surah,
                    ayahNumber: hit.primaryHafsAyah,
                    timestampFromMs: hit.timestampFromMs,
                    timestampToMs: hit.timestampToMs
                )
                currentAyahTimestamp = ts
                dispatch(.seekTo(positionMs: hit.timestampFromMs))
                return
            }
        }
        seekToAyah(fallbackHafsAyah)
    }

    /// Moves to where Hafs verse `ayah` is recited, or says why it cannot (`getPlayFromHereTarget` in
    /// `timestampUtils.ts`). It never moves to another verse instead.
    public func seekToAyah(_ ayah: UInt16, notify: Bool = true) {
        let numbering = currentSurahMapping?.mode
        if numbering != .disabled {
            if let surah = playbackState.currentTrack?.surah,
               let rewayatId = activeRewayatIdForTimings,
               let startEntry = (try? engine.timingStartEntryForHafsAyah(
                   rewayatId: rewayatId,
                   surah: surah,
                   hafsAyah: ayah,
                   reciterRewayahName: activeReciterRewayahNameForTimings
               )) ?? nil {
                if let hit = currentSurahTimestamps.first(where: { $0.ayahNumber == startEntry.ayah }) {
                    currentAyahTimestamp = hit
                }
                dispatch(.seekTo(positionMs: startEntry.timestampFromMs))
                return
            }
            // Entry numbers are Hafs verses only for Hafs-numbered and caller-supplied timings.
            if numbering == .hafs || (numbering == nil && currentRawTimings.isEmpty),
               let ts = currentSurahTimestamps.first(where: { $0.ayahNumber == ayah }) {
                currentAyahTimestamp = ts
                dispatch(.seekTo(positionMs: ts.timestampFromMs))
                return
            }
        }
        if notify {
            postVerseStartUnavailableNotice()
            retryFailedTimestampsIfNeeded()
        }
    }

    private func postVerseStartUnavailableNotice() {
        guard let track = playbackState.currentTrack, let surah = track.surah else { return }
        let language = engine.currentLanguage()
        func text(_ key: String, _ en: String, _ ar: String) -> String {
            BayaanLocalizedText.t(engine, key, language: language, en: en, ar: ar)
        }
        let isPending = currentSurahMapping?.needsSetClass == true
            || (currentSurahTimestamps.isEmpty && timestampsTask != nil)
        let title = isPending
            ? text("native:playFromHere.preparing", "Preparing verse timing", "جارٍ تجهيز توقيت الآيات")
            : text("native:playFromHere.unavailable", "Can't start at this verse", "تعذّر البدء من هذه الآية")
        let message: String = if isPending {
            text("reader:verseUnits.tryAgainShortly", "Try again in a moment.", "حاول مرة أخرى بعد قليل.")
        } else if currentSurahMapping?.mode == .disabled || !currentSurahTimestamps.isEmpty {
            text(
                "native:playFromHere.unmatched",
                "This reciter's timings for this surah can't be matched to its verses.",
                "لا يمكن مطابقة توقيت هذا القارئ لهذه السورة مع آياتها."
            )
        } else if failedTimestampsRequest != nil && catalogueHasTimings(for: track) {
            text(
                "reader:playback.timestampsLoadFailed",
                "Couldn't load the verse timings. Check your internet connection and try again.",
                "تعذّر تحميل توقيت الآيات. يُرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى."
            )
        } else {
            text(
                "native:playFromHere.noTiming",
                "This reciter has no verse timing for this surah.",
                "لا يتوفر توقيت لآيات هذه السورة لدى هذا القارئ."
            )
        }
        postNotice(AudioNoticeModel(
            kind: .mushafUntrackedSurah,
            preset: isPending ? AudioNoticePresetKind.none : .error,
            title: title,
            message: message,
            surah: surah,
            // A repeated tap is a new notice, with its full time on screen.
            dedupeKey: "play-from-here|\(UUID().uuidString)"
        ))
    }

    /// `false` only when the catalogue says the reciter has no timing for the surah.
    private func catalogueHasTimings(for track: AudioTrack) -> Bool {
        guard let reciterId = track.reciterId,
              let stream = (try? engine.reciter(id: reciterId))?.rewayat.first(where: { $0.id == track.rewayahId }),
              let surah = track.surah
        else { return true }
        return stream.hasTimestamps
            && (stream.timestampsSurahList.isEmpty || stream.timestampsSurahList.contains(surah))
    }

    /// Atomically applies `config` to `repeatStudio` and delegates all loop/range/settle
    /// evaluation to Rust (`MushafPlaybackController` or `RepeatStudioController`) so stale
    /// loop counters never leak and iOS/Android share identical split-verse & settle semantics.
    public func configureRepeatStudio(_ config: VerseRepeatStudioConfig) {
        configureRepeatStudio(config, seekToStart: false)
    }

    private func configureRepeatStudio(_ config: VerseRepeatStudioConfig, seekToStart: Bool) {
        var resolved = config
        resolved.clampRange()
        repeatStudio = resolved
        if resolved.isActive {
            if readerOwnsPlayback {
                _ = try? mushafSetRange(
                    start: VerseKey(surah: resolved.surahNumber, ayah: resolved.fromAyah),
                    end: VerseKey(surah: resolved.surahNumber, ayah: resolved.toAyah)
                )
                _ = try? mushafSetRepeatCounts(
                    verseRepeat: UInt32(resolved.verseRepeatCount),
                    rangeRepeat: UInt32(resolved.rangeRepeatCount)
                )
            } else {
                let targetSource: AudioSourceKind = (playbackState.activeSource == .mushaf) ? .mushaf : .main
                let req = RepeatStudioRequestModel(
                    source: targetSource,
                    surah: resolved.surahNumber,
                    fromAyah: resolved.fromAyah,
                    toAyah: resolved.toAyah,
                    verseRepeatCount: UInt32(resolved.verseRepeatCount),
                    rangeRepeatCount: UInt32(resolved.rangeRepeatCount),
                    rewayatId: activeSurahCachedInRust
                        ? activeRewayatIdForTimings
                        : playbackState.currentTrack?.rewayahId,
                    reciterRewayahName: activeReciterRewayahNameForTimings,
                    // The studio's range is in Hafs verses, so Main must loop whole Hafs verses.
                    mushafRewayah: targetSource == .main ? .hafs : displayedMushafRewayah,
                    rawTimings: currentRawTimingsForRepeatStudio(surah: resolved.surahNumber),
                    seekToStart: seekToStart
                )
                if let transition = try? engine.audioRepeatStudioStart(req) {
                    applyOwnedUnifiedTransition(transition)
                    var emittedInitialSeek = false
                    if seekToStart {
                        for fx in transition.effects {
                            if case let .coordinator(effect: .seekToMs(_, posMs)) = fx {
                                emittedInitialSeek = true
                                updateActiveTimestamp(atMs: posMs)
                            }
                        }
                    }
                    pendingRepeatStudioInitialSeekSurah = (seekToStart && resolved.fromAyah > 1 && !emittedInitialSeek)
                        ? resolved.surahNumber
                        : nil
                } else {
                    pendingRepeatStudioInitialSeekSurah = nil
                    dispatch(.setRepeatMode(mode: .ayahRange))
                }
            }
        } else {
            pendingRepeatStudioInitialSeekSurah = nil
            if readerOwnsPlayback {
                _ = try? mushafSetRange(start: nil, end: nil)
                _ = try? mushafSetRepeatCounts(verseRepeat: 1, rangeRepeat: 1)
            } else if let transition = try? engine.audioRepeatStudioStop() {
                applyOwnedUnifiedTransition(transition)
            }
        }
    }

    public func startVerseRepeatStudio(_ config: VerseRepeatStudioConfig) {
        var resolved = config
        resolved.clampRange()
        resolved.isActive = true

        // 1. Ensure the target surah is loaded FIRST (preserving active reciter/rewayah when
        //    already playing) so `loadQueue` NEVER resets the repeat range/rate configured below.
        if !readerOwnsPlayback,
           playbackState.currentTrack?.surah != resolved.surahNumber,
           let surahMeta = try? engine.surah(number: resolved.surahNumber) {
            let cur = playbackState.currentTrack
            let preferred = resolvePreferredReciter(
                explicitReciterId: cur?.reciterId,
                forSurah: resolved.surahNumber,
                preferTimestamps: true
            )
            let rid = cur?.reciterId ?? preferred.reciterId
            let rname = (cur?.artist.isEmpty == false ? cur?.artist : nil) ?? preferred.reciterName
            let rwId = cur?.rewayahId ?? preferred.rewayahId
            let serverUrl: String = {
                if let rec = try? engine.reciter(id: rid),
                   let stream = rec.rewayat.first(where: { $0.id == rwId }),
                   !stream.serverUrl.isEmpty {
                    return stream.serverUrl
                }
                return preferred.audioBaseUrl
            }()
            let isCachedLocally = engine.timestampsIsSurahCachedLocally(
                rewayatId: rwId,
                surah: resolved.surahNumber
            )
            playSurah(
                surahMeta,
                reciterId: rid,
                reciterName: rname,
                rewayahId: rwId,
                audioBaseUrl: serverUrl,
                seekToAyah: (!isCachedLocally && resolved.fromAyah > 1) ? resolved.fromAyah : nil
            )
        }

        // 2. Delegate A-B repeat startup, split-verse bounds, 2,000 ms settle window, and
        //    initial start seek atomically to Rust `RepeatStudioController`.
        configureRepeatStudio(resolved, seekToStart: true)
        setPlaybackRate(repeatStudio.rate)
    }

    public func stopVerseRepeatStudio() {
        repeatStudio.isActive = false
        pendingRepeatStudioInitialSeekSurah = nil
        if readerOwnsPlayback {
            _ = try? mushafSetRange(start: nil, end: nil)
            _ = try? mushafSetRepeatCounts(verseRepeat: 1, rangeRepeat: 1)
            if playbackState.repeatMode == .ayahRange {
                dispatch(.setRepeatMode(mode: .off))
            }
        } else if let transition = try? engine.audioRepeatStudioStop() {
            applyOwnedUnifiedTransition(transition)
        } else if playbackState.repeatMode == .ayahRange {
            dispatch(.setRepeatMode(mode: .off))
        }
    }

    // MARK: - AudioPlaybackDelegate

    public func audioBackendDidUpdatePosition(ms: UInt64, durationMs: UInt64?) {
        // Emptying the player ticks once at 0:00, which is not the position of the source restored after a stop.
        guard loadedPrimary?.source == playbackState.activeSource else { return }
        if let durationMs, durationMs > 0 {
            let diff = durationMs >= activeTrackDurationMs
                ? (durationMs - activeTrackDurationMs)
                : (activeTrackDurationMs - durationMs)
            if activeTrackDurationMs == 0 || diff >= 500 {
                activeTrackDurationMs = durationMs
                timeClock.update(
                    positionMs: livePositionMs,
                    durationMs: max(activeTrackDurationMs, discretePlaybackState.durationMs),
                    immediate: false
                )
            }
        }

        // High-precision 50 ms word & verse sync on every periodic tick (minimal latency/jitter).
        let previousAyah = currentAyahTimestamp?.ayahNumber
        let previousWord = currentWordSegment?.wordPosition
        updateActiveTimestamp(atMs: ms)
        updateActiveWordSegment(atMs: ms)

        let ayahChanged = currentAyahTimestamp?.ayahNumber != previousAyah
        let wordChanged = currentWordSegment?.wordPosition != previousWord
        let delta = ms >= lastCoordinatorPositionSyncMs
            ? (ms - lastCoordinatorPositionSyncMs)
            : (lastCoordinatorPositionSyncMs - ms)

        if ayahChanged || wordChanged || delta >= 180 || repeatStudio.isActive || mushafState.active {
            lastCoordinatorPositionSyncMs = ms
            syncPositionMsInternal(ms, enforceRepeatSeekSettle: true, timestampsAlreadyUpdatedAtMs: ms)
        }
        persistCurrentTrackProgress(force: false, overridePositionMs: ms)
    }

    public func audioBackendDidBecomeReady(durationMs: UInt64?) {
        if isBuffering {
            isBuffering = false
            updateBufferingSpinnerDebounce()
        }
        guard loadedPrimary == nil || loadedPrimary?.source == playbackState.activeSource else { return }
        if let durationMs, durationMs > 0 {
            if activeTrackDurationMs != durationMs {
                activeTrackDurationMs = durationMs
                timeClock.update(
                    positionMs: livePositionMs,
                    durationMs: max(activeTrackDurationMs, discretePlaybackState.durationMs),
                    immediate: true
                )
            }
            if activeChannel == .mushaf && mushafState.active {
                if let transition = try? engine.audioUnifiedOnTrackReady(source: .mushaf, durationMs: durationMs) {
                    applyOwnedUnifiedTransition(transition)
                }
                // If Rust's Mushaf lock-screen metadata still reports durationMs == 0, push the
                // observed AVPlayerItem duration so iOS Lock Screen progress bar renders accurately.
                if let meta = lockScreen, meta.source == .mushaf, meta.durationMs == 0 {
                    let enriched = LockScreenMetadata(
                        source: meta.source,
                        title: meta.title,
                        artist: meta.artist,
                        album: meta.album,
                        artworkUrl: meta.artworkUrl,
                        durationMs: durationMs,
                        positionMs: backend.currentPositionMs(),
                        isPlaying: meta.isPlaying,
                        playbackRate: meta.playbackRate
                    )
                    lockScreen = enriched
                    _ = executeOnBackend(
                        .updateLockScreen(metadata: enriched, capabilities: capabilities),
                        playback: playbackState
                    )
                }
            } else if let source = playbackState.activeSource,
                      let transition = try? engine.audioUnifiedOnTrackReady(source: source, durationMs: durationMs) {
                let wasSuppressed = suppressLockScreenForSilentRestore
                if silentRestoreAwaitingPlay, source == .main {
                    // A queue jump also starts playback, without a `.play` command.
                    if transition.playbackState.status == .paused {
                        suppressLockScreenForSilentRestore = true
                    } else {
                        silentRestoreAwaitingPlay = false
                    }
                }
                applyOwnedUnifiedTransition(transition)
                suppressLockScreenForSilentRestore = wasSuppressed
            }
        }
    }

    public func audioBackendDidChangeBuffering(_ buffering: Bool) {
        if isBuffering != buffering {
            isBuffering = buffering
            updateBufferingSpinnerDebounce()
        }
        guard activeChannel != .idle, activeChannel != .micActive else { return }
        // Skip redundant Rust FFI when clearing buffering while already paused/idle/ended.
        if !buffering && currentPlaybackStatus != .buffering {
            return
        }
        let source: AudioSourceKind = (activeChannel == .mushaf && mushafState.active)
            ? .mushaf
            : (playbackState.activeSource ?? .main)
        if let transition = try? engine.audioUnifiedOnBuffering(source: source, buffering: buffering) {
            applyOwnedUnifiedTransition(transition)
        }
    }

    private func updateBufferingSpinnerDebounce() {
        let status = currentPlaybackStatus
        let needsSpinner = status == .loading
            || status == .buffering
            || (isBuffering && status != .paused && status != .idle && status != .ended)

        if !needsSpinner {
            bufferingSpinnerTask?.cancel()
            bufferingSpinnerTask = nil
            if showBufferingSpinner {
                showBufferingSpinner = false
            }
            return
        }

        if showBufferingSpinner || bufferingSpinnerTask != nil {
            return
        }

        let delayMs: UInt64 = (status == .loading) ? 200 : 350
        bufferingSpinnerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled, let self else { return }
            self.bufferingSpinnerTask = nil
            let liveStatus = self.currentPlaybackStatus
            let stillNeedsSpinner = liveStatus == .loading
                || liveStatus == .buffering
                || (self.isBuffering && liveStatus != .paused && liveStatus != .idle && liveStatus != .ended)
            if stillNeedsSpinner && !self.showBufferingSpinner {
                self.showBufferingSpinner = true
            }
        }
    }

    public func audioBackendDidPauseExternally() {
        guard activeChannel != .micActive, audioSessionCoordinator.currentMode != .micCapture else {
            return
        }
        persistCurrentTrackProgress(force: true)
        if activeChannel == .mushaf && mushafState.active && !mushafState.paused {
            if let transition = try? engine.audioUnifiedOnExternalPause(source: .mushaf) {
                applyOwnedUnifiedTransition(transition)
                return
            }
            _ = try? mushafPause()
        } else if playbackState.status == .playing || playbackState.status == .buffering,
                  let source = playbackState.activeSource {
            if let transition = try? engine.audioUnifiedOnExternalPause(source: source) {
                applyOwnedUnifiedTransition(transition)
                return
            }
            dispatch(.pause)
        }
    }

    public func audioBackendDidFinishCurrentItem() {
        persistCurrentTrackProgress(force: true, resetToZero: true)
        if activeChannel == .mushaf && mushafState.active {
            if let transition = try? engine.mushafPlayerOnSurahEnded() {
                applyOwnedUnifiedTransition(transition)
                return
            }
        }
        if let source = playbackState.activeSource,
           let transition = try? engine.audioUnifiedOnTrackEnded(source: source) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshotIfNeeded(for: transition.activeChannel)
            return
        }
        dispatch(.pause)
    }

    public func audioBackendDidEncounterError(_ message: String) {
        isBuffering = false
        updateBufferingSpinnerDebounce()
        guard activeChannel != .micActive, audioSessionCoordinator.currentMode != .micCapture else {
            return
        }
        if activeChannel == .mushaf && mushafState.active {
            if let transition = try? engine.mushafPlayerOnLoadFailed(errorMessage: message) {
                applyOwnedUnifiedTransition(transition)
                return
            }
        }
        if let source = playbackState.activeSource,
           let transition = try? engine.audioUnifiedOnLoadFailed(source: source, errorMessage: message) {
            applyOwnedUnifiedTransition(transition)
            return
        }
        let currentLang = engine.currentLanguage()
        handleRustNotices([
            AudioNoticeModel(
                kind: .playbackFailure,
                preset: .error,
                title: BayaanPlayerStudyL10n.t(
                    "player:playback.failedTitle",
                    engine: engine,
                    language: currentLang,
                    en: "Couldn't play this recitation",
                    ar: "تعذّر تشغيل هذه التلاوة"
                ),
                message: BayaanPlayerStudyL10n.t(
                    "player:playback.failedHint",
                    engine: engine,
                    language: currentLang,
                    en: "Check your internet connection and try again.",
                    ar: "يُرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى."
                ),
                dedupeKey: "playback-failure|\(message)"
            ),
        ])
    }

    // MARK: - Private Helpers

    private func handleRustNotices(_ notices: [AudioNoticeModel]) {
        let nowMs = clockMsProvider()
        for notice in notices {
            switch notice.kind {
            case .playbackFailure:
                // Enforce exact 4000 ms debounce (`audio_contract_reference.json:720`)
                if lastPlaybackFailureToastMs > 0,
                   nowMs - lastPlaybackFailureToastMs < BayaanPlaybackConstants.playbackFailureDebounceMs {
                    continue
                }
                lastPlaybackFailureToastMs = nowMs
                playbackFailureMessage = notice.message ?? notice.title
                playbackFailureCounter &+= 1
                activeNotice = notice
                onNoticeEmitted?(notice)

            case .playingRewayahSwitch, .playingRewayahFallbackToHafs, .savedRewayahFallback:
                lastRewayahNotice = notice
                activeNotice = notice
                onNoticeEmitted?(notice)

            case .mushafUntrackedSurah:
                activeNotice = notice
                onNoticeEmitted?(notice)
            }
        }
    }

    private func applyingPendingInitialStartPosition(to audioEffect: AudioEffect) -> AudioEffect {
        switch audioEffect {
        case let .loadAndPlay(source, track, startPos, rate):
            let targetPos: UInt64
            if pendingInitialStartPositionMs > 0 {
                targetPos = max(startPos, pendingInitialStartPositionMs)
                pendingInitialStartPositionMs = 0
            } else {
                targetPos = startPos
            }
            let effectiveRate = (source == .main && abs(rate - 1.0) < 0.001 && abs(persistedPlaybackRate - 1.0) > 0.001)
                ? persistedPlaybackRate
                : rate
            return .loadAndPlay(source: source, track: track, startPositionMs: targetPos, playbackRate: effectiveRate)
        case let .loadPaused(source, track, startPos, rate):
            let targetPos: UInt64
            if pendingInitialStartPositionMs > 0 {
                targetPos = max(startPos, pendingInitialStartPositionMs)
                pendingInitialStartPositionMs = 0
            } else {
                targetPos = startPos
            }
            let effectiveRate = (source == .main && abs(rate - 1.0) < 0.001 && abs(persistedPlaybackRate - 1.0) > 0.001)
                ? persistedPlaybackRate
                : rate
            return .loadPaused(source: source, track: track, startPositionMs: targetPos, playbackRate: effectiveRate)
        default:
            return audioEffect
        }
    }

    private func apply(_ transition: AudioTransition) {
        setPlaybackState(transition.state, immediateClock: true)
        syncMiniPlayerMetadata(from: transition.state)
        syncMainPlayerTrack(from: transition.state, effects: transition.effects)
        capabilities = transition.capabilities
        lockScreen = transition.lockScreen
        var executed: [AudioEffect] = []
        executed.reserveCapacity(transition.effects.count)
        for effect in transition.effects {
            if suppressLockScreenForSilentRestore, case .updateLockScreen = effect {
                continue
            }
            let effectiveEffect = applyingPendingInitialStartPosition(to: effect)
            if let done = executeOnBackend(effectiveEffect, playback: transition.state) {
                executed.append(done)
            }
        }
        lastEffects = executed
    }

    private func updateActiveTimestamp(atMs ms: UInt64) {
        let activeSurah = readerOwnsPlayback ? mushafState.currentSurah : playbackState.currentTrack?.surah

        // 1. Disabled / corrupt timing numbering (`TimingNumberingMode::Disabled`, e.g. doori-269/067):
        //    strictly suppress verse tracking ("no highlight is better than a wrong one").
        if currentSurahMapping?.mode == .disabled
            || (readerOwnsPlayback && mushafState.numberingMode == .disabled) {
            if isInBasmalaIntro { isInBasmalaIntro = false }
            if currentAyahTimestamp != nil { currentAyahTimestamp = nil }
            if currentMappedAyah != nil { currentMappedAyah = nil }
            if currentWordSegment != nil { currentWordSegment = nil }
            return
        }

        // 2. Single-call O(log n) Rust `timingTrackPositionCached` when timings are cached in Rust:
        //    ZERO SQLite reads, ZERO `TimingNumbering` rebuilds, authoritative `mode`,
        //    `inBasmalaIntro`, and `activeAyah` — NEVER falling through on `nil`/Basmala/Disabled.
        if let surah = activeSurah,
           let rewayatId = activeRewayatIdForTimings,
           activeSurahCachedInRust,
           let tracked = try? engine.timingTrackPositionCached(
               rewayatId: rewayatId,
               surah: surah,
               positionMs: ms,
               reciterRewayahName: activeReciterRewayahNameForTimings,
               mushafRewayah: timingDisplayRewayah
           ) {
            if tracked.mode == .disabled {
                if isInBasmalaIntro { isInBasmalaIntro = false }
                if currentAyahTimestamp != nil { currentAyahTimestamp = nil }
                if currentMappedAyah != nil { currentMappedAyah = nil }
                if currentWordSegment != nil { currentWordSegment = nil }
                return
            }
            if isInBasmalaIntro != tracked.inBasmalaIntro {
                isInBasmalaIntro = tracked.inBasmalaIntro
            }
            if tracked.inBasmalaIntro {
                if currentAyahTimestamp != nil { currentAyahTimestamp = nil }
                if currentMappedAyah != nil { currentMappedAyah = nil }
                if currentWordSegment != nil { currentWordSegment = nil }
                return
            }
            if let mapped = tracked.activeAyah {
                if currentMappedAyah != mapped {
                    currentMappedAyah = mapped
                }
                let ts = AyahTimestamp(
                    surahNumber: mapped.surah,
                    ayahNumber: mapped.primaryHafsAyah,
                    timestampFromMs: mapped.timestampFromMs,
                    timestampToMs: mapped.timestampToMs
                )
                if currentAyahTimestamp != ts {
                    currentAyahTimestamp = ts
                }
                if carMode && activeChannel == .main {
                    setCarAyahLabel(mapped.displayLabel ?? mapped.primaryHafsKey)
                }
            } else {
                if currentMappedAyah != nil { currentMappedAyah = nil }
                if currentAyahTimestamp != nil { currentAyahTimestamp = nil }
            }
            return
        }

        // 3. Fallback Basmala check for non-cached raw timings.
        let nextBasmalaIntro: Bool
        if let surah = activeSurah, !currentRawTimings.isEmpty {
            nextBasmalaIntro = engine.timingIsInBasmalaIntro(
                surah: surah,
                timings: currentRawTimings,
                positionMs: ms
            )
        } else {
            nextBasmalaIntro = false
        }
        if isInBasmalaIntro != nextBasmalaIntro {
            isInBasmalaIntro = nextBasmalaIntro
        }
        if nextBasmalaIntro {
            if currentAyahTimestamp != nil { currentAyahTimestamp = nil }
            if currentMappedAyah != nil { currentMappedAyah = nil }
            if currentWordSegment != nil { currentWordSegment = nil }
            return
        }

        // 4. Direct `setTimestamps` callers (unit tests / caller-supplied `[AyahTimestamp]`):
        //    delegate O(log n) range lookup strictly to Rust `timingLookupWordAtPosition` (zero Swift binary search).
        guard !currentSurahTimestamps.isEmpty else {
            if currentAyahTimestamp != nil { currentAyahTimestamp = nil }
            if currentMappedAyah != nil { currentMappedAyah = nil }
            return
        }
        let segments = currentSurahTimestamps.map {
            WordTimingSegmentModel(
                wordPosition: $0.ayahNumber,
                timestampFromMs: $0.timestampFromMs,
                timestampToMs: $0.timestampToMs
            )
        }
        let nextAyah: AyahTimestamp? = engine.timingLookupWordAtPosition(segments: segments, positionMs: ms)
            .flatMap { seg in currentSurahTimestamps.first(where: { $0.ayahNumber == seg.wordPosition }) }
        if currentAyahTimestamp != nextAyah {
            currentAyahTimestamp = nextAyah
        }
        if currentMappedAyah != nil {
            currentMappedAyah = nil
        }

        if carMode && activeChannel == .main, let next = nextAyah {
            setCarAyahLabel("\(next.surahNumber):\(next.ayahNumber)")
        }
    }

    private func updateActiveWordSegment(atMs ms: UInt64) {
        guard let ayah = activeVerseKey?.ayah,
              let segments = currentWordSegmentsByAyah[ayah],
              !segments.isEmpty
        else {
            if currentWordSegment != nil {
                currentWordSegment = nil
            }
            return
        }
        let hit = engine.timingLookupWordAtPosition(segments: segments, positionMs: ms)
        if currentWordSegment != hit {
            currentWordSegment = hit
        }
    }
}
