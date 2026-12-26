import AVFoundation
import BayaanCoreModels
import Foundation
import Observation

/// System audio session lifecycle events emitted by [`BayaanAudioSessionCoordinator`].
public enum AudioSessionEvent: Equatable, Sendable {
    case interruptionBegan
    case interruptionEnded(shouldResume: Bool)
    case oldDeviceUnavailable
    case mediaServicesReset
}

/// Thread-safe holder for `NotificationCenter` observer tokens and session event listeners
/// so `deinit` removes observers cleanly under Swift 6 strict concurrency without warnings.
private final class AudioSessionObserverBox: @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [NSObjectProtocol] = []
    private var listeners: [UUID: @MainActor (AudioSessionEvent) -> Void] = [:]
    private var transitionListeners: [UUID: @MainActor (UnifiedAudioTransition) -> Void] = [:]
    private var activityProbes: [UUID: @MainActor () -> Bool] = [:]

    func store(_ newTokens: [NSObjectProtocol]) {
        lock.lock()
        tokens.append(contentsOf: newTokens)
        lock.unlock()
    }

    func addListener(_ listener: @escaping @MainActor (AudioSessionEvent) -> Void) -> UUID {
        let id = UUID()
        lock.lock()
        listeners[id] = listener
        lock.unlock()
        return id
    }

    func removeListener(_ id: UUID) {
        lock.lock()
        listeners.removeValue(forKey: id)
        lock.unlock()
    }

    func snapshotListeners() -> [@MainActor (AudioSessionEvent) -> Void] {
        lock.lock()
        defer { lock.unlock() }
        return Array(listeners.values)
    }

    func addTransitionListener(_ listener: @escaping @MainActor (UnifiedAudioTransition) -> Void) -> UUID {
        let id = UUID()
        lock.lock()
        transitionListeners[id] = listener
        lock.unlock()
        return id
    }

    func removeTransitionListener(_ id: UUID) {
        lock.lock()
        transitionListeners.removeValue(forKey: id)
        lock.unlock()
    }

    func snapshotTransitionListeners() -> [@MainActor (UnifiedAudioTransition) -> Void] {
        lock.lock()
        defer { lock.unlock() }
        return Array(transitionListeners.values)
    }

    func addActivityProbe(_ probe: @escaping @MainActor () -> Bool) -> UUID {
        let id = UUID()
        lock.lock()
        activityProbes[id] = probe
        lock.unlock()
        return id
    }

    func removeActivityProbe(_ id: UUID) {
        lock.lock()
        activityProbes.removeValue(forKey: id)
        lock.unlock()
    }

    func snapshotActivityProbes() -> [@MainActor () -> Bool] {
        lock.lock()
        defer { lock.unlock() }
        return Array(activityProbes.values)
    }

    func removeAll() {
        lock.lock()
        let current = tokens
        tokens.removeAll()
        listeners.removeAll()
        transitionListeners.removeAll()
        activityProbes.removeAll()
        lock.unlock()
        for token in current {
            NotificationCenter.default.removeObserver(token)
        }
    }
}

/// Thread-safe monotonic generation latch guarding asynchronous `AVAudioSession` XPC calls
/// so stale out-of-order requests on the serial hardware queue are skipped cleanly.
private final class AudioSessionGenerationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: UInt64 = 0
    private var lastAppliedMode: AudioSessionModeKind?

    @discardableResult
    func advance() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        current &+= 1
        return current
    }

    func isCurrent(_ generation: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return current == generation
    }

    func recordAppliedHardwareMode(_ mode: AudioSessionModeKind?) {
        lock.lock()
        lastAppliedMode = mode
        lock.unlock()
    }

    func appliedHardwareMode() -> AudioSessionModeKind? {
        lock.lock()
        defer { lock.unlock() }
        return lastAppliedMode
    }

    @discardableResult
    func invalidateHardwareState() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        lastAppliedMode = nil
        current &+= 1
        return current
    }
}

/// Thin Apple `AVAudioSession` coordinator bridging Rust `UnifiedAudioState` & `set_mic_active`
/// (`ADR-006`, `FFI_SPEC.md` §3.5) to iOS hardware session categories, interruptions, and route changes.
///
/// Strictly owns platform OS audio session mechanics — zero playback arbitration or channel
/// business logic lives in Swift.
@MainActor
@Observable
public final class BayaanAudioSessionCoordinator {
    public static let shared = BayaanAudioSessionCoordinator()

    public private(set) var currentMode: AudioSessionModeKind = .inactive
    public private(set) var isSessionActive: Bool = false
    public private(set) var sessionNeedsReactivation: Bool = false
    public private(set) var isInterrupted: Bool = false
    public private(set) var lastRouteChangeReason: String?
    public private(set) var lastErrorMessage: String?
    /// Monotonic counter incremented each time a hardware session configuration actually runs
    /// (excluding deduplicated no-op re-applications while already active in the requested mode).
    public private(set) var hardwareApplyCount: Int = 0

    /// Invoked when iOS begins an audio interruption (e.g., phone call, Siri).
    public var onInterruptionBegan: (@MainActor () -> Void)?
    /// Invoked when iOS ends an audio interruption (`shouldResume` reflects `.shouldResume` option).
    public var onInterruptionEnded: (@MainActor (_ shouldResume: Bool) -> Void)?
    /// Invoked when the previous output route becomes unavailable (e.g., headphones unplugged).
    public var onOldDeviceUnavailable: (@MainActor () -> Void)?
    /// Invoked when iOS resets media services and the active audio session must be re-applied.
    public var onMediaServicesReset: (@MainActor () -> Void)?

    private let observerBox = AudioSessionObserverBox()
    private let hardwareGenerationBox = AudioSessionGenerationBox()
    #if os(iOS)
    private let hardwareSessionQueue = DispatchQueue(label: "com.bayaan.audio.session", qos: .userInitiated)
    #endif
    private let enableHardwareSession: Bool
    private var isActivationInFlight: Bool = false
    private var pendingHardwareMode: AudioSessionModeKind?
    private var lastAppliedTransitionSeq: UInt64 = 0
    private var pendingOwnedEchoes: [(transition: UnifiedAudioTransition, recordedAtUptimeNs: UInt64)] = []
    private static let echoRetentionWindowNs: UInt64 = 5_000_000_000
    /// How long playback must have been silent before the session is released; outlasts the ambient fade-out.
    var idleReleaseDelayNs: UInt64 = 2_500_000_000
    private var idleReleaseTask: Task<Void, Never>?
    private var isReleasedWhileIdle = false

    public init(enableHardwareSession: Bool = true) {
        self.enableHardwareSession = enableHardwareSession
        #if os(iOS)
        if enableHardwareSession {
            installAudioSessionObservers()
        }
        #endif
    }

    deinit {
        observerBox.removeAll()
    }

    /// Registers an observer for `AVAudioSession` interruption, route-change, and reset events.
    /// Returns a token that may be passed to [`removeEventListener(_:)`] (safe from `nonisolated deinit`).
    @discardableResult
    public nonisolated func addEventListener(
        _ listener: @escaping @MainActor (AudioSessionEvent) -> Void
    ) -> UUID {
        observerBox.addListener(listener)
    }

    /// Removes a previously registered audio-session event listener.
    public nonisolated func removeEventListener(_ token: UUID) {
        observerBox.removeListener(token)
    }

    /// Registers an executor observer for Rust [`UnifiedAudioTransition`] effects
    /// (`PauseChannel`, `Coordinator(...)`, `PauseAllAmbient`, `StopAllAmbient`, `StopWord`,
    /// `StopRecitation`, etc.) emitted by `setMicActive` and engine audio transitions.
    @discardableResult
    public nonisolated func addTransitionListener(
        _ listener: @escaping @MainActor (UnifiedAudioTransition) -> Void
    ) -> UUID {
        observerBox.addTransitionListener(listener)
    }

    /// Removes a previously registered unified transition listener (safe from `nonisolated deinit`).
    public nonisolated func removeTransitionListener(_ token: UUID) {
        observerBox.removeTransitionListener(token)
    }

    /// Registers a player that must be silent before the session may be released.
    public nonisolated func addActivityProbe(_ isBusy: @escaping @MainActor () -> Bool) -> UUID {
        observerBox.addActivityProbe(isBusy)
    }

    public nonisolated func removeActivityProbe(_ token: UUID) {
        observerBox.removeActivityProbe(token)
    }

    /// Deactivates the session when nothing is playing, which tells the apps it interrupted to resume.
    private func scheduleIdleRelease(expectsSound: Bool) {
        idleReleaseTask?.cancel()
        idleReleaseTask = nil
        guard !expectsSound, currentMode == .playback else { return }
        let delay = idleReleaseDelayNs
        idleReleaseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled, let self else { return }
            guard AudioPlaybackDecisions.shouldReleaseSession(
                mode: self.currentMode,
                isInterrupted: self.isInterrupted,
                isPlayerBusy: self.isAnyPlayerBusy
            ) else { return }
            self.apply(mode: .inactive)
            self.isReleasedWhileIdle = true
        }
    }

    /// For a player that falls silent by itself, which no transition reports.
    func releaseWhenIdle() {
        scheduleIdleRelease(expectsSound: false)
    }

    private var isAnyPlayerBusy: Bool {
        observerBox.snapshotActivityProbes().contains { $0() }
            || WordPronunciationPlayer.shared.state.phase.isActive
    }

    private func notifyListeners(_ event: AudioSessionEvent) {
        for listener in observerBox.snapshotListeners() {
            listener(event)
        }
    }

    private func notifyTransitionListeners(_ transition: UnifiedAudioTransition) {
        for listener in observerBox.snapshotTransitionListeners() {
            listener(transition)
        }
    }

    /// Applies an authoritative [`AudioSessionModeKind`] emitted by Rust's `UnifiedAudioState`.
    /// Skips redundant `AVAudioSession.setCategory` / `setActive` calls when the session is already
    /// active in `mode` and does not require post-interruption/reset reactivation (preventing
    /// live `AVAudioEngine` mic tap disruption during active Tilawa capture).
    ///
    /// On iOS with hardware sessions enabled:
    /// - `.micCapture`, and `.playback` when `synchronous == true` (e.g., immediately before
    ///   `AVPlayer.playImmediately`), execute synchronously on `hardwareSessionQueue` so playback/capture
    ///   never races an unactivated `AVAudioSession`.
    /// - `.playback` (async) and `.inactive` execute asynchronously on `hardwareSessionQueue`,
    ///   updating `isSessionActive` strictly AFTER hardware activation succeeds rather than optimistically.
    public func apply(mode: AudioSessionModeKind, force: Bool = false, synchronous: Bool = false) {
        if !force && currentMode == mode {
            switch mode {
            case .inactive:
                if !isSessionActive && !isActivationInFlight {
                    return
                }
            case .playback, .micCapture:
                if isSessionActive && !sessionNeedsReactivation && !isActivationInFlight {
                    return
                }
                if !synchronous && mode == .playback && isActivationInFlight && pendingHardwareMode == .playback {
                    return
                }
            }
        }

        idleReleaseTask?.cancel()
        idleReleaseTask = nil
        isReleasedWhileIdle = false
        lastErrorMessage = nil
        let generation = hardwareGenerationBox.advance()
        hardwareApplyCount &+= 1
        currentMode = mode

        #if os(iOS)
        if enableHardwareSession {
            switch mode {
            case .micCapture:
                isActivationInFlight = false
                pendingHardwareMode = nil
                let genBox = hardwareGenerationBox
                let errorMessage = hardwareSessionQueue.sync {
                    if !force && genBox.appliedHardwareMode() == .micCapture {
                        return nil as String?
                    }
                    let err = Self.applyHardwareSession(mode: .micCapture)
                    genBox.recordAppliedHardwareMode(err == nil ? .micCapture : nil)
                    return err
                }
                if let errorMessage {
                    lastErrorMessage = errorMessage
                    isSessionActive = false
                    sessionNeedsReactivation = true
                } else {
                    sessionBecameActive()
                }
                return

            case .playback where synchronous:
                isActivationInFlight = false
                pendingHardwareMode = nil
                let genBox = hardwareGenerationBox
                let errorMessage = hardwareSessionQueue.sync {
                    if !force && genBox.appliedHardwareMode() == .playback {
                        return nil as String?
                    }
                    let err = Self.applyHardwareSession(mode: .playback)
                    genBox.recordAppliedHardwareMode(err == nil ? .playback : nil)
                    return err
                }
                if let errorMessage {
                    lastErrorMessage = errorMessage
                    isSessionActive = false
                    sessionNeedsReactivation = true
                } else {
                    sessionBecameActive()
                }
                return

            case .playback, .inactive:
                if mode == .inactive {
                    isSessionActive = false
                    sessionNeedsReactivation = false
                    isActivationInFlight = false
                    pendingHardwareMode = nil
                } else {
                    // Do NOT mark `isSessionActive = true` before `AVAudioSession.setActive(true)`
                    // actually completes so synchronous callers (`playImmediately`) never mistake
                    // an in-flight async XPC call for an active hardware session.
                    isActivationInFlight = true
                    pendingHardwareMode = .playback
                }
                let genBox = hardwareGenerationBox
                hardwareSessionQueue.async { [weak self] in
                    guard genBox.isCurrent(generation) else { return }
                    let errorMessage: String?
                    if !force && genBox.appliedHardwareMode() == mode {
                        errorMessage = nil
                    } else {
                        let err = Self.applyHardwareSession(mode: mode)
                        genBox.recordAppliedHardwareMode(err == nil ? mode : nil)
                        errorMessage = err
                    }
                    Task { @MainActor [weak self] in
                        guard let self, self.hardwareGenerationBox.isCurrent(generation) else { return }
                        self.isActivationInFlight = false
                        self.pendingHardwareMode = nil
                        if let errorMessage {
                            self.lastErrorMessage = errorMessage
                            if mode != .inactive {
                                self.isSessionActive = false
                                self.sessionNeedsReactivation = true
                            }
                        } else if mode == .inactive {
                            self.isSessionActive = false
                            self.sessionNeedsReactivation = false
                        } else {
                            self.sessionBecameActive()
                        }
                    }
                }
                return
            }
        }
        #endif

        isActivationInFlight = false
        pendingHardwareMode = nil
        if mode == .inactive {
            isSessionActive = false
            sessionNeedsReactivation = false
        } else {
            sessionBecameActive()
        }
    }

    /// iOS does not always report the end of an interruption. It is over when the session can be active again;
    /// otherwise no later pause would release it, and other apps would stay silent.
    private func sessionBecameActive() {
        isSessionActive = true
        sessionNeedsReactivation = false
        isInterrupted = false
    }

    #if os(iOS)
    private nonisolated static func applyHardwareSession(mode: AudioSessionModeKind) -> String? {
        let session = AVAudioSession.sharedInstance()
        do {
            switch mode {
            case .playback:
                try session.setCategory(
                    .playback,
                    mode: .spokenAudio,
                    options: [.allowAirPlay, .allowBluetoothA2DP]
                )
                try session.setActive(true)

            case .micCapture:
                // Unify with `HifzAudioCapture` & `tilawa_contract_reference.json`
                // (`iosCategory: "playAndRecord"`, `iosMode: "default"`, `iosAllowHaptics: true`)
                // so interruption-ended session re-application never clobbers mode or recording haptics.
                try session.setCategory(
                    .playAndRecord,
                    mode: .default,
                    options: [.defaultToSpeaker, .allowBluetoothHFP]
                )
                try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
                try session.setActive(true)

            case .inactive:
                try session.setActive(false, options: [.notifyOthersOnDeactivation])
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
    #endif

    /// Synchronously applies a caller-owned Rust [`UnifiedAudioTransition`] (e.g., from `setMicActive`
    /// or `BayaanAudioPlayer`) and records a deterministic deduplication entry so the subsequent
    /// async `EngineObserver` echo is cleanly suppressed across ALL listeners and `AVAudioSession`.
    public func applyOwnedEffects(from transition: UnifiedAudioTransition) {
        let nowNs = DispatchTime.now().uptimeNanoseconds
        pruneExpiredEchoes(nowNs: nowNs)
        if transition.transitionSeq > 0 {
            if transition.transitionSeq <= lastAppliedTransitionSeq {
                return
            }
            lastAppliedTransitionSeq = transition.transitionSeq
        }
        // Always record the core transition in `pendingOwnedEchoes` as defense-in-depth even
        // when `transitionSeq > 0`, so any unsequenced observer echo (`transitionSeq == 0`)
        // cannot re-trigger `.loadAndPlay` or `AVAudioSession` reconfiguration.
        pendingOwnedEchoes.append((transition: transition, recordedAtUptimeNs: nowNs))
        if pendingOwnedEchoes.count > 64 {
            pendingOwnedEchoes.removeFirst(pendingOwnedEchoes.count - 64)
        }
        performApplyEffects(from: transition)
    }

    /// Executes every imperative inside a Rust [`UnifiedAudioTransition`] — pausing active
    /// `AVPlayer`, ambient mixer, word pronunciation, and Lock Screen metadata before/alongside
    /// configuring `AVAudioSession` (`SPEC.md` exclusive mic mutual exclusion).
    ///
    /// Automatically suppresses async `EngineObserver` echoes for transitions already applied
    /// synchronously via [`applyOwnedEffects(from:)`].
    public func applyEffects(from transition: UnifiedAudioTransition) {
        let nowNs = DispatchTime.now().uptimeNanoseconds
        pruneExpiredEchoes(nowNs: nowNs)
        if transition.transitionSeq > 0 {
            if transition.transitionSeq <= lastAppliedTransitionSeq {
                return
            }
            lastAppliedTransitionSeq = transition.transitionSeq
            pendingOwnedEchoes.removeAll { $0.transition.transitionSeq == transition.transitionSeq }
        } else {
            if let echoIdx = pendingOwnedEchoes.firstIndex(where: { $0.transition.matchesCoreTransition(transition) }) {
                pendingOwnedEchoes.remove(at: echoIdx)
                return
            }
            if lastAppliedTransitionSeq > 0 {
                // Unsequenced (`transitionSeq == 0`) observer event cannot supersede an already-applied
                // monotonic Rust transition sequence (`lastAppliedTransitionSeq > 0`).
                return
            }
        }
        performApplyEffects(from: transition)
    }

    private func pruneExpiredEchoes(nowNs: UInt64) {
        pendingOwnedEchoes.removeAll { entry in
            nowNs >= entry.recordedAtUptimeNs
                && (nowNs - entry.recordedAtUptimeNs) > Self.echoRetentionWindowNs
        }
    }

    private func performApplyEffects(from transition: UnifiedAudioTransition) {
        // 1. Stop isolated word pronunciation immediately if requested.
        if transition.effects.contains(where: {
            if case .stopWord = $0 { return true }
            if case .pauseChannel(channel: .word) = $0 { return true }
            return false
        }) {
            WordPronunciationPlayer.shared.stopPlaybackOnly()
        }

        // 2. Dispatch full transition to all registered native audio executors (`BayaanAudioPlayer`,
        //    `AVFoundationAudioBackend`, `AmbientSoundsMixer`, `IosRecitationController`).
        notifyTransitionListeners(transition)

        // 3. Configure `AVAudioSession` category/mode strictly per Rust's authoritative transition.
        var appliedExplicitEffect = false
        for effect in transition.effects {
            if case let .configureAudioSession(mode) = effect {
                apply(mode: mode)
                appliedExplicitEffect = true
            }
        }
        let expectsSound = AudioPlaybackDecisions.expectsSound(transition)
        // A released session is taken back only for something that will be heard, so that a seek
        // while paused does not interrupt the other app again.
        let staysReleased = isReleasedWhileIdle && transition.sessionMode == .playback
            && !expectsSound && !isAnyPlayerBusy
        if !appliedExplicitEffect && currentMode != transition.sessionMode && !staysReleased {
            apply(mode: transition.sessionMode)
        }
        scheduleIdleRelease(expectsSound: expectsSound)
    }

    /// Atomically enters or exits exclusive Tilawa / Hifz microphone capture via Rust `setMicActive`
    /// and configures `AVAudioSession` according to Rust's returned transition.
    @discardableResult
    public func setMicActive(_ active: Bool, engine: any BayaanEngineProtocol) throws -> UnifiedAudioTransition {
        let transition = try engine.setMicActiveM4(active)
        applyOwnedEffects(from: transition)
        return transition
    }

    /// Dispatches an `AVAudioSession` interruption, route-change, or media-services-reset event
    /// through the coordinator's authoritative main-actor lifecycle path (invoked by iOS observers
    /// and deterministic unit tests).
    public func handleSystemEvent(_ event: AudioSessionEvent) {
        switch event {
        case .interruptionBegan:
            hardwareGenerationBox.invalidateHardwareState()
            isInterrupted = true
            isSessionActive = false
            isActivationInFlight = false
            pendingHardwareMode = nil
            sessionNeedsReactivation = true
            onInterruptionBegan?()
            notifyListeners(.interruptionBegan)
        case let .interruptionEnded(shouldResume):
            isInterrupted = false
            if shouldResume && currentMode != .inactive {
                apply(mode: currentMode, force: true)
            }
            onInterruptionEnded?(shouldResume)
            notifyListeners(.interruptionEnded(shouldResume: shouldResume))
        case .oldDeviceUnavailable:
            lastRouteChangeReason = "oldDeviceUnavailable"
            onOldDeviceUnavailable?()
            notifyListeners(.oldDeviceUnavailable)
        case .mediaServicesReset:
            hardwareGenerationBox.invalidateHardwareState()
            lastRouteChangeReason = "mediaServicesReset"
            isSessionActive = false
            isActivationInFlight = false
            pendingHardwareMode = nil
            sessionNeedsReactivation = true
            if currentMode != .inactive {
                apply(mode: currentMode, force: true)
            }
            onMediaServicesReset?()
            notifyListeners(.mediaServicesReset)
        }
    }

    // MARK: - iOS System Audio Session Notifications

    #if os(iOS)
    private func installAudioSessionObservers() {
        let nc = NotificationCenter.default

        let interruptionToken = nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let typeRaw = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeRaw)
            else {
                return
            }
            let optionsRaw = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch type {
                case .began:
                    self.handleSystemEvent(.interruptionBegan)
                case .ended:
                    self.handleSystemEvent(.interruptionEnded(shouldResume: options.contains(.shouldResume)))
                @unknown default:
                    break
                }
            }
        }

        let routeChangeToken = nc.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let reasonRaw = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw),
                  reason == .oldDeviceUnavailable
            else {
                return
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.handleSystemEvent(.oldDeviceUnavailable)
            }
        }

        let resetToken = nc.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.handleSystemEvent(.mediaServicesReset)
            }
        }

        observerBox.store([interruptionToken, routeChangeToken, resetToken])
    }
    #endif
}
