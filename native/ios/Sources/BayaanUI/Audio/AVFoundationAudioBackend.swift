import AVFoundation
import BayaanCoreModels
import Foundation
import MediaPlayer

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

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
    private var startSeek = PrimaryStartSeek()
    private var playConfirmTask: Task<Void, Never>?
    /// The track of the item in the primary player, for its lock-screen artwork.
    private(set) var loadedPrimaryTrack: AudioTrack?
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
    var carMode = false
    var adhkarTrackControls: TrackControlsModel?
    var currentRepeatMode: RepeatMode = .off
    var lastLockScreenMetadata: LockScreenMetadata?
    var lastCapabilities: RemoteCapabilities = RemoteCapabilities()
    var nowPlayingGeneration: UInt64 = 0
    var artworkTask: Task<Void, Never>?
    /// `true` while this backend has attached targets on `MPRemoteCommandCenter.nextTrackCommand`
    /// and `previousTrackCommand` (`MediaController.swift` `ownsTrackCommands` parity; detached in CarPlay).
    public private(set) var ownsTrackCommands: Bool = false
    /// Count of `AVPlayer` rebuilds triggered by `AVAudioSession.mediaServicesWereResetNotification`.
    public private(set) var mediaServicesRebuildCount: Int = 0
    let artworkCache: NSCache<NSString, MPMediaItemArtwork> = {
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
    /// The catalogue's address of a track now, for a removed download or a file replaced since it was queued.
    var catalogueStream: (@MainActor (_ track: AudioTrack) -> URL?)?
    var reciterEnglishName: (@MainActor (_ reciterId: String) -> String?)?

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
        observerCleanup.sessionCoordinator = audioSessionCoordinator
        observerCleanup.activityProbeToken = audioSessionCoordinator.addActivityProbe { [weak self] in
            self?.isProducingSound ?? false
        }
    }

    private var isProducingSound: Bool {
        isPrimaryPlaybackActive
            || primaryPlayer.timeControlStatus != .paused
            || ambientPlayer.timeControlStatus != .paused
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
        var activityProbeToken: UUID?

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
            if let sessionCoordinator, let activityProbeToken {
                sessionCoordinator.removeActivityProbe(activityProbeToken)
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

    func attachTrackCommandTargetsIfNeeded() {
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

    func detachTrackCommandTargets() {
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
            let clamped = BayaanPlaybackConstants.clampedRate(rateEvent.playbackRate)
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
            let clampedRate = BayaanPlaybackConstants.clampedRate(playbackRate)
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
            guard let url = playableURL(for: track) else {
                if source != .ambient {
                    isPrimaryPlaybackActive = false
                    unloadPrimaryItem()
                    delegate?.audioBackendDidEncounterError("Invalid audio URL: \(track.url)")
                }
                return
            }
            if source != .ambient {
                activePrimaryURL = url
                loadedPrimaryTrack = track
                startSeek = PrimaryStartSeek(startMs: startPositionMs)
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
                if source == .ambient {
                    player.playImmediately(atRate: clampedRate)
                } else {
                    startPrimaryPlayback(rate: clampedRate)
                }
            }

        case let .loadPaused(source, track, startPositionMs, playbackRate):
            let player = playerFor(source)
            let clampedRate = BayaanPlaybackConstants.clampedRate(playbackRate)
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
            guard let url = playableURL(for: track) else {
                if source != .ambient {
                    unloadPrimaryItem()
                }
                return
            }
            if source != .ambient {
                activePrimarySource = source
                activePrimaryURL = url
                loadedPrimaryTrack = track
                startSeek = PrimaryStartSeek(startMs: startPositionMs)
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
                // transparently reload it from `activePrimaryURL` where it was left when Play is tapped.
                if (player.currentItem == nil || player.currentItem?.status == .failed),
                   let reloadURL = activePrimaryURL
                {
                    loadGeneration &+= 1
                    hasRetriedCurrentLoad = false
                    hasConfirmedPlayingForCurrentLoad = false
                    failureRetryTask?.cancel()
                    failureRetryTask = nil
                    let reloadMs = startSeek.reloadMs(lastKnownMs: lastKnownPositionMs)
                    startSeek = PrimaryStartSeek(startMs: reloadMs)
                    lastKnownPositionMs = reloadMs
                    isAwaitingInitialSeekForPlay = reloadMs > 0
                    let item = AVPlayerItem(url: reloadURL)
                    item.audioTimePitchAlgorithm = .timeDomain
                    observePrimaryItemStatus(item, generation: loadGeneration)
                    player.replaceCurrentItem(with: item)
                    if reloadMs > 0 {
                        player.pause()
                    } else {
                        startPrimaryPlayback(rate: desiredPlaybackRate)
                    }
                } else if startSeek.pendingMs != nil {
                    // Not at its start position yet; the seek's completion starts playback.
                    isAwaitingInitialSeekForPlay = true
                    player.pause()
                } else if AudioPlaybackDecisions.isItemFinished(
                    lastKnownMs: lastKnownPositionMs,
                    playerSeconds: player.currentTime().seconds,
                    durationSeconds: player.currentItem?.duration.seconds ?? .nan
                ) {
                    reportCurrentItemFinished(generation: loadGeneration)
                } else {
                    startPrimaryPlayback(rate: desiredPlaybackRate)
                }
            } else {
                playerFor(source).play()
            }

        case let .seekToMs(source, positionMs):
            if source != .ambient {
                lastKnownPositionMs = positionMs
                startSeek.userSeek(toMs: positionMs)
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
                loadedPrimaryTrack = nil
                startSeek = PrimaryStartSeek()
                lastKnownPositionMs = 0
                itemStatusObservation?.invalidate()
                itemStatusObservation = nil
                isPrimaryPlaybackActive = false
                wasPlayingBeforeInterruption = false
            }
            player.replaceCurrentItem(with: nil)
            if source == activePrimarySource { activePrimarySource = nil }

        case let .setPlaybackRate(source, rate):
            let clampedRate = BayaanPlaybackConstants.clampedRate(rate)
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
        guard seconds.isFinite && seconds >= 0 else { return startSeek.position(playerMs: 0) }
        return startSeek.position(playerMs: UInt64(seconds * 1000.0))
    }

    /// Where `source`'s item is still heading, so the lock screen does not count up from 0:00 meanwhile.
    func pendingStartMs(for source: AudioSourceKind) -> UInt64? {
        source == activePrimarySource ? startSeek.pendingMs : nil
    }

    private func playableURL(for track: AudioTrack) -> URL? {
        BayaanAudioURLResolver.resolvePlayableURL(
            for: track,
            unkeyedRewayatId: track.reciterId.flatMap { unkeyedRewayatId?($0) },
            recordedDownload: recordedDownload?(track),
            catalogueStream: { self.catalogueStream?(track) },
            documentsDirectory: documentsDirectory,
            bundledDataRoots: bundledDataRoots
        )
    }

    /// A track that cannot be loaded must not leave the previous one to be resumed in its place.
    private func unloadPrimaryItem() {
        activePrimaryURL = nil
        loadedPrimaryTrack = nil
        startSeek = PrimaryStartSeek()
        lastKnownPositionMs = 0
        primaryPlayer.replaceCurrentItem(with: nil)
    }

    private func startPrimaryPlayback(rate: Float) {
        primaryPlayer.playImmediately(atRate: rate)
        confirmPlaybackStarted()
    }

    private func confirmPlaybackStarted() {
        playConfirmTask?.cancel()
        let generation = loadGeneration
        playConfirmTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: AudioPlaybackDecisions.playingConfirmMs * 1_000_000)
            guard !Task.isCancelled, let self, self.loadGeneration == generation else { return }
            let player = self.primaryPlayer
            guard AudioPlaybackDecisions.isPlayRefused(
                isPlaybackActive: self.isPrimaryPlaybackActive,
                isAwaitingStartSeek: self.isAwaitingInitialSeekForPlay,
                isPlayerPaused: player.timeControlStatus == .paused,
                // Still loading, or failed: the status observer deals with those.
                isItemNotReady: player.currentItem.map { $0.status != .readyToPlay } ?? false,
                isAtEnd: Self.isAtAudioEnd(
                    currentSeconds: player.currentTime().seconds,
                    durationSeconds: player.currentItem?.duration.seconds ?? .nan
                ),
                isMicCapture: self.audioSessionCoordinator.currentMode == .micCapture
            ) else { return }
            self.isPrimaryPlaybackActive = false
            self.delegate?.audioBackendDidPauseExternally()
        }
    }

    /// Reported after the current effects, which the finished item's successor must not interleave with.
    private func reportCurrentItemFinished(generation: UInt64) {
        Task { @MainActor [weak self] in
            guard let self, self.loadGeneration == generation, self.isPrimaryPlaybackActive else { return }
            self.isPrimaryPlaybackActive = false
            self.delegate?.audioBackendDidFinishCurrentItem()
        }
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
                    if let startMs = self.startSeek.pendingMs {
                        let observedItemId = ObjectIdentifier(observedItem)
                        let target = CMTime(value: Int64(startMs), timescale: 1000)
                        self.primaryPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                            Task { @MainActor [weak self] in
                                guard let self,
                                      self.loadGeneration == generation,
                                      self.primaryPlayer.currentItem.map(ObjectIdentifier.init) == observedItemId
                                else { return }
                                // Read here, not before the seek: Play or Pause may have been tapped since.
                                let shouldStart = self.isAwaitingInitialSeekForPlay && self.isPrimaryPlaybackActive
                                self.startSeek.landed()
                                self.isAwaitingInitialSeekForPlay = false
                                if shouldStart {
                                    self.lastPlayCommandUptimeNs = DispatchTime.now().uptimeNanoseconds
                                    self.startPrimaryPlayback(rate: self.desiredPlaybackRate)
                                }
                                self.republishLockScreen(atMs: self.lastKnownPositionMs)
                            }
                        }
                    } else {
                        self.isAwaitingInitialSeekForPlay = false
                        if self.isPrimaryPlaybackActive && abs(self.primaryPlayer.rate - self.desiredPlaybackRate) > 0.01 {
                            self.primaryPlayer.rate = self.desiredPlaybackRate
                            self.confirmPlaybackStarted()
                        }
                    }
                    self.delegate?.audioBackendDidBecomeReady(durationMs: durationMs)
                case .failed:
                    self.isAwaitingInitialSeekForPlay = false
                    // Nothing the broken item still reports may move the position.
                    let failedAtMs = self.startSeek.reloadMs(lastKnownMs: self.lastKnownPositionMs)
                    self.startSeek = PrimaryStartSeek(startMs: failedAtMs)
                    self.lastKnownPositionMs = failedAtMs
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
                            // Read after the wait: the user may have sought during it.
                            let startMs = self.startSeek.reloadMs(lastKnownMs: self.lastKnownPositionMs)
                            self.startSeek = PrimaryStartSeek(startMs: startMs)
                            self.lastKnownPositionMs = startMs
                            self.isAwaitingInitialSeekForPlay = startMs > 0
                            self.observePrimaryItemStatus(retryItem, generation: generation)
                            self.primaryPlayer.replaceCurrentItem(with: retryItem)
                            if startMs > 0 {
                                self.primaryPlayer.pause()
                            } else {
                                self.startPrimaryPlayback(rate: rate)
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
                // A new item sits at 0:00 until its start seek lands, and an emptied player ticks there too.
                guard self.startSeek.pendingMs == nil, self.primaryPlayer.currentItem != nil else { return }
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
        let resumePosMs = startSeek.reloadMs(lastKnownMs: lastKnownPositionMs)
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
            startSeek = PrimaryStartSeek(startMs: resumePosMs)
            lastKnownPositionMs = resumePosMs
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
                    startPrimaryPlayback(rate: rate)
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
                    // Silent from here unless the delegate starts something again.
                    self.isPrimaryPlaybackActive = false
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

    public func forgetInterruption() {
        wasPlayingBeforeInterruption = false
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
}
