import AVFoundation
import BayaanCoreModels
import Foundation
import Observation

// MARK: - 7 Ambient Tracks & Presets

/// All 7 canonical ambient soundscapes matching `audio_contract_reference.json` (`types/ambient.ts`)
/// and bundled `bayaan_data/audio/ambient/*.mp3` assets.
public enum AmbientSoundTrack: String, CaseIterable, Codable, Sendable, Identifiable {
    case rain
    case forest
    case ocean
    case stream
    case thunder
    case fireplace
    case wind

    public var id: String { rawValue }

    public var i18nKey: String {
        "sheets:ambient.sounds.\(rawValue)"
    }

    public var displayName: String {
        switch self {
        case .rain: return "Rain"
        case .forest: return "Forest"
        case .ocean: return "Ocean"
        case .stream: return "Stream"
        case .thunder: return "Thunder"
        case .fireplace: return "Fireplace"
        case .wind: return "Wind"
        }
    }

    public func localizedDisplayName(
        language: LanguageCode,
        engine: (any BayaanEngineProtocol)? = nil
    ) -> String {
        let arFallback: String = switch self {
        case .rain: "مطر"
        case .forest: "غابة"
        case .ocean: "محيط"
        case .stream: "جدول ماء"
        case .thunder: "رعد"
        case .fireplace: "موقد"
        case .wind: "رياح"
        }
        return BayaanPlayerStudyL10n.t(
            i18nKey,
            engine: engine,
            language: language,
            en: displayName,
            ar: arFallback
        )
    }

    public var bundledFilename: String { rawValue }

    public var soundKind: AmbientSoundKind {
        switch self {
        case .rain: return .rain
        case .forest: return .forest
        case .ocean: return .ocean
        case .stream: return .stream
        case .thunder: return .thunder
        case .fireplace: return .fireplace
        case .wind: return .wind
        }
    }

    public init(soundKind: AmbientSoundKind) {
        switch soundKind {
        case .rain: self = .rain
        case .forest: self = .forest
        case .ocean: self = .ocean
        case .stream: self = .stream
        case .thunder: self = .thunder
        case .fireplace: self = .fireplace
        case .wind: self = .wind
        }
    }

    public var defaultMixVolume: Float {
        switch self {
        case .rain: return 0.55
        case .forest: return 0.45
        case .ocean: return 0.50
        case .stream: return 0.45
        case .thunder: return 0.35
        case .fireplace: return 0.50
        case .wind: return 0.40
        }
    }
}

public struct AmbientTrackChannel: Hashable, Codable, Sendable, Identifiable {
    public var id: AmbientSoundTrack { track }
    public let track: AmbientSoundTrack
    public var isEnabled: Bool
    public var volume: Float

    public init(track: AmbientSoundTrack, isEnabled: Bool = false, volume: Float = 0.5) {
        self.track = track
        self.isEnabled = isEnabled
        self.volume = min(1.0, max(0.0, volume))
    }
}

public struct AmbientPreset: Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let weights: [AmbientSoundTrack: Float]

    public init(id: String, name: String, subtitle: String, weights: [AmbientSoundTrack: Float]) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.weights = weights
    }

    public func localizedName(language: LanguageCode) -> String {
        guard language == .ar else { return name }
        switch id {
        case "night-rain": return "مطر ليلي"
        case "forest-stream": return "جدول الغابة"
        case "ocean-calm": return "هدوء المحيط"
        case "warm-hearth": return "موقد دافئ"
        default: return name
        }
    }

    public func localizedSubtitle(language: LanguageCode) -> String {
        guard language == .ar else { return subtitle }
        switch id {
        case "night-rain": return "مطر هادئ ورعد بعيد"
        case "forest-stream": return "نسيم الغابة وخرير الماء"
        case "ocean-calm": return "أمواج هادئة ورياح ساحلية"
        case "warm-hearth": return "دفء الموقد ومطر خفيف"
        default: return subtitle
        }
    }

    public static let allPresets: [AmbientPreset] = [
        AmbientPreset(
            id: "night-rain",
            name: "Night Rain",
            subtitle: "Gentle rain & distant thunder",
            weights: [.rain: 0.65, .thunder: 0.25]
        ),
        AmbientPreset(
            id: "forest-stream",
            name: "Forest Stream",
            subtitle: "Woodland breeze & flowing water",
            weights: [.forest: 0.55, .stream: 0.50, .wind: 0.20]
        ),
        AmbientPreset(
            id: "ocean-calm",
            name: "Ocean Calm",
            subtitle: "Rolling waves & coastal wind",
            weights: [.ocean: 0.70, .wind: 0.30]
        ),
        AmbientPreset(
            id: "warm-hearth",
            name: "Warm Hearth",
            subtitle: "Crackling fireplace & soft rain",
            weights: [.fireplace: 0.65, .rain: 0.35]
        ),
    ]
}

// MARK: - Dual-Player Gapless Crossfade Pair (Bundled MP3 Streaming)

/// Streams a bundled ambient MP3 seamlessly using a dual-`AVAudioPlayer` crossfade pair
/// (`audio_contract_reference.json` `dual_player_gapless_crossfade`: `CROSSFADE_WINDOW_S = 3.0`,
/// `CROSSFADE_DURATION_MS = 2500`, `PRE_BUFFER_TIME_S = 6.0`) to eliminate MP3 encoder padding clicks
/// while keeping RAM footprint minimal.
@MainActor
final class SeamlessAmbientLoopPlayer {
    static let preBufferSeconds: TimeInterval = 6.0
    static let crossfadeWindowSeconds: TimeInterval = 3.0
    static let crossfadeDurationSeconds: TimeInterval = 2.5

    let url: URL
    private var primary: AVAudioPlayer
    private var standby: AVAudioPlayer
    private var isCrossfading = false
    private var crossfadeStartTime: TimeInterval = 0
    private(set) var targetGain: Float = 0

    init?(url: URL) {
        guard let p1 = try? AVAudioPlayer(contentsOf: url),
              let p2 = try? AVAudioPlayer(contentsOf: url)
        else {
            return nil
        }
        self.url = url
        self.primary = p1
        self.standby = p2
        // Short assets (< 8s) use native looping directly; full bundled loops (~45-60s) crossfade.
        let useNativeLoop = p1.duration < 8.0
        p1.numberOfLoops = useNativeLoop ? -1 : 0
        p2.numberOfLoops = useNativeLoop ? -1 : 0
        p1.volume = 0
        p2.volume = 0
        p1.prepareToPlay()
        p2.prepareToPlay()
    }

    var isPlaying: Bool {
        primary.isPlaying || standby.isPlaying
    }

    func update(targetGain: Float) {
        self.targetGain = min(1.0, max(0.0, targetGain))
        if self.targetGain <= 0.0001 {
            pause()
            return
        }
        if !primary.isPlaying && !standby.isPlaying {
            isCrossfading = false
            primary.volume = self.targetGain
            primary.play()
        } else if !isCrossfading {
            primary.volume = self.targetGain
        }
    }

    func tickCrossfade() {
        guard targetGain > 0.0001 else { return }
        // Short loop fallback handled natively by AVAudioPlayer.numberOfLoops = -1
        guard primary.numberOfLoops == 0, primary.duration >= 8.0 else {
            primary.volume = targetGain
            if !primary.isPlaying {
                primary.play()
            }
            return
        }

        // Safety net: if primary finished without crossfade completing, swap immediately.
        if !primary.isPlaying {
            if !standby.isPlaying {
                standby.currentTime = 0
                standby.volume = targetGain
                standby.play()
            } else {
                standby.volume = targetGain
            }
            swap(&primary, &standby)
            standby.stop()
            standby.currentTime = 0
            standby.prepareToPlay()
            isCrossfading = false
            return
        }

        let remaining = primary.duration - primary.currentTime
        if !isCrossfading {
            if remaining <= Self.preBufferSeconds && !standby.isPlaying {
                standby.currentTime = 0
                standby.prepareToPlay()
            }
            if remaining <= Self.crossfadeWindowSeconds {
                isCrossfading = true
                crossfadeStartTime = Date().timeIntervalSinceReferenceDate
                standby.currentTime = 0
                standby.volume = 0
                standby.play()
            }
        } else {
            let elapsed = Date().timeIntervalSinceReferenceDate - crossfadeStartTime
            let progress = min(1.0, max(0.0, elapsed / Self.crossfadeDurationSeconds))
            let fadeIn = Float(progress)
            let fadeOut = Float(1.0 - progress)
            primary.volume = targetGain * fadeOut
            standby.volume = targetGain * fadeIn

            if progress >= 1.0 {
                primary.stop()
                primary.currentTime = 0
                primary.volume = 0
                primary.prepareToPlay()
                swap(&primary, &standby)
                primary.volume = targetGain
                isCrossfading = false
            }
        }
    }

    /// Clears `targetGain` too: `tickCrossfade()` runs for every cached loop while any sound plays,
    /// and restarts a silent one that still has a gain.
    func pause() {
        targetGain = 0
        primary.pause()
        standby.pause()
        primary.volume = 0
        standby.volume = 0
        isCrossfading = false
    }

    func stop() {
        targetGain = 0
        primary.stop()
        standby.stop()
        primary.currentTime = 0
        standby.currentTime = 0
        primary.volume = 0
        standby.volume = 0
        isCrossfading = false
    }
}

// MARK: - 7-Track AVAudioEngine / Seamless-Loop Ambient Mixer

/// Thin native 7-track multi-channel ambient sounds mixer (`rain`, `forest`, `ocean`, `stream`,
/// `thunder`, `fireplace`, `wind`) coordinated with Rust `UnifiedAudioState`.
///
/// Features:
/// - Independent per-track volume mixing + master volume + curated presets
/// - Dual-player gapless MP3 crossfade looping with `AVAudioEngine` procedural fallback
/// - `pauseWithMain` toggle (pause/resume alongside primary Quran/Adhkar playback)
/// - Smooth fade-in and sleep-timer fade-out (`500 ms` / `25 ms` step parity)
/// - Strict Tilawa `MicActive` exclusion & zero lock-screen ownership interference
@MainActor
@Observable
public final class AmbientSoundsMixer {
    public static let preferenceKey = "ambient-store"
    public static let defaultMasterVolume: Float = 0.30
    public static let defaultFadeDurationMs: Int = 500
    public static let defaultFadeStepMs: Int = 25

    public private(set) var isMasterEnabled: Bool = false
    public private(set) var masterVolume: Float = AmbientSoundsMixer.defaultMasterVolume
    public private(set) var channels: [AmbientSoundTrack: AmbientTrackChannel]
    public private(set) var activePresetId: String?
    /// Preferred ambient track hydrated from migrated/persisted `ambient-store` (paused/disabled on launch
    /// per `store/ambientStore.ts:102`, used when master enable is toggled on with no active tracks).
    public private(set) var preferredTrack: AmbientSoundTrack?

    /// When `true` (default, matching `ExpoAudioProvider.tsx:646-700`), ambient audio pauses and
    /// resumes alongside primary Quran/Adhkar playback; when `false`, ambient plays independently.
    public var pauseWithMain: Bool = true {
        didSet {
            if !pauseWithMain && isPausedWithMain {
                isPausedWithMain = false
                if isMasterEnabled && !isPausedForMic {
                    fadeMultiplier = 1.0
                    syncHardware()
                }
            }
            if oldValue != pauseWithMain {
                persistPreferenceToEngine()
            }
        }
    }

    /// `true` while hardware output is temporarily paused because primary playback paused
    /// (`pauseWithMain == true`), preserving user track selections for automatic resume.
    public private(set) var isPausedWithMain: Bool = false
    /// `true` while hardware output is paused due to exclusive Tilawa `MicActive` capture.
    public private(set) var isPausedForMic: Bool = false
    /// `true` while an animated fade-out (e.g. sleep timer or queue completion) is running.
    public private(set) var isFadingOut: Bool = false
    /// Monotonic counter incremented every time a smooth fade-out executes (useful for diagnostics & tests).
    public private(set) var fadeOutCount: Int = 0

    private weak var boundEngine: (any BayaanEngineProtocol)?
    internal var localizationEngine: (any BayaanEngineProtocol)? { boundEngine }
    private weak var audioSessionCoordinator: BayaanAudioSessionCoordinator?
    private var engine: AVAudioEngine?
    private var playerNodes: [AmbientSoundTrack: AVAudioPlayerNode] = [:]
    private var audioBuffers: [AmbientSoundTrack: AVAudioPCMBuffer] = [:]
    private var loopPlayers: [AmbientSoundTrack: SeamlessAmbientLoopPlayer] = [:]
    private var engineStarted = false
    private var fadeMultiplier: Float = 1.0
    private var fadeTask: Task<Void, Never>?
    private var crossfadeTask: Task<Void, Never>?
    private var isApplyingRustTransition = false
    private var isHydratingPreferences = false
    private var isInterrupted = false
    private var hasHydratedPreferences = false
    private let enableAudioHardware: Bool
    private let lifecycleCleanup = AmbientLifecycleCleanupBox()

    private final class AmbientLifecycleCleanupBox: @unchecked Sendable {
        var coordinator: BayaanAudioSessionCoordinator?
        var transitionToken: UUID?
        var sessionToken: UUID?
        deinit {
            if let coordinator, let transitionToken {
                coordinator.removeTransitionListener(transitionToken)
            }
            if let coordinator, let sessionToken {
                coordinator.removeEventListener(sessionToken)
            }
        }
    }

    public var activeTracks: [AmbientSoundTrack] {
        AmbientSoundTrack.allCases.filter { channels[$0]?.isEnabled == true }
    }

    /// Returns `true` when ambient tracks are enabled AND currently audible (not paused for mic,
    /// not paused-with-main, and not interrupted).
    public var isAudible: Bool {
        isMasterEnabled && !activeTracks.isEmpty && !isPausedForMic && !isPausedWithMain && !isInterrupted && fadeMultiplier > 0.001
    }

    public init(
        enableAudioHardware: Bool = true,
        audioSessionCoordinator: BayaanAudioSessionCoordinator = .shared
    ) {
        self.enableAudioHardware = enableAudioHardware
        var initial: [AmbientSoundTrack: AmbientTrackChannel] = [:]
        for track in AmbientSoundTrack.allCases {
            initial[track] = AmbientTrackChannel(
                track: track,
                isEnabled: false,
                volume: track.defaultMixVolume
            )
        }
        self.channels = initial
        self.audioSessionCoordinator = audioSessionCoordinator
        lifecycleCleanup.coordinator = audioSessionCoordinator
        lifecycleCleanup.transitionToken = audioSessionCoordinator.addTransitionListener { [weak self] transition in
            self?.applyUnifiedTransition(transition)
        }
        lifecycleCleanup.sessionToken = audioSessionCoordinator.addEventListener { [weak self] event in
            self?.handleSessionEvent(event)
        }
    }

    /// Binds this mixer to the authoritative Rust `BayaanEngineProtocol` so user UI mutations
    /// mirror cleanly into Rust `UnifiedAudioState::ambient_mixer` (zero split-brain state),
    /// and hydrates any persisted/migrated `ambient-store` selection & volume (paused on launch).
    public func bindEngine(_ engine: any BayaanEngineProtocol) {
        self.boundEngine = engine
        hydrateSavedPreferenceIfNeeded(from: engine)
    }

    /// Reads persisted/migrated Fixed Key #5 (`ambient-store`) from Rust `UserDb` and stages
    /// the saved track paused-with-main (`isMasterEnabled = true`, `isPausedWithMain = true`,
    /// `channel.volume = 1.0`) so hardware stays silent on cold launch (`store/ambientStore.ts:102`)
    /// while resuming cleanly at exact `masterVolume` (never squared) once Quran playback starts.
    private func hydrateSavedPreferenceIfNeeded(from engine: any BayaanEngineProtocol) {
        guard !hasHydratedPreferences else { return }
        hasHydratedPreferences = true
        guard !isMasterEnabled, activeTracks.isEmpty else { return }
        guard let raw = try? engine.getPreference(key: Self.preferenceKey),
              let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return
        }
        isHydratingPreferences = true
        defer { isHydratingPreferences = false }

        let state = (json["state"] as? [String: Any]) ?? json
        let savedVolume: Float? = {
            if let num = state["volume"] as? NSNumber {
                let f = num.floatValue
                return f.isFinite ? min(1.0, max(0.0, f)) : nil
            }
            return nil
        }()
        if let vol = savedVolume {
            masterVolume = vol
        }
        if let savedPauseWithMain = state["pauseWithMain"] as? Bool {
            pauseWithMain = savedPauseWithMain
        }
        if let savedPresetId = state["presetId"] as? String, !savedPresetId.isEmpty {
            activePresetId = savedPresetId
        }
        let rawSound = (state["currentSound"] as? String)
            ?? (state["selectedSound"] as? String)
        if let soundName = rawSound?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           let track = AmbientSoundTrack(rawValue: soundName)
        {
            preferredTrack = track
            var ch = channel(for: track)
            // Keep per-channel gain at unity so `effectiveGain == 1.0 * masterVolume` (never squared).
            ch.volume = 1.0
            ch.isEnabled = true
            channels[track] = ch
            isMasterEnabled = !isPausedForMic
            isPausedWithMain = true
            fadeMultiplier = 1.0
        } else {
            preferredTrack = nil
        }
    }

    /// Persists the active/preferred ambient selection, volume, preset, and `pauseWithMain` flag
    /// to Rust `UserDb` under Fixed Key #5 (`ambient-store`), matching the schema hydrated on launch.
    private func persistPreferenceToEngine() {
        guard !isHydratingPreferences, !isApplyingRustTransition, let boundEngine else { return }
        let selected = activeTracks.first ?? preferredTrack
        var statePayload: [String: Any] = [
            "currentSound": selected?.rawValue ?? NSNull(),
            "volume": Double(masterVolume),
            "pauseWithMain": pauseWithMain,
        ]
        if let activePresetId {
            statePayload["presetId"] = activePresetId
        }
        let root: [String: Any] = [
            "state": statePayload,
            "version": 1,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8)
        else {
            return
        }
        let nowMs = Int64(max(0, Date().timeIntervalSince1970 * 1000.0))
        try? boundEngine.setPreference(key: Self.preferenceKey, value: json, updatedAtMs: nowMs)
    }

    // MARK: - Rust Unified Transition Application

    public func applyUnifiedTransition(_ transition: UnifiedAudioTransition) {
        guard !isApplyingRustTransition else { return }
        isApplyingRustTransition = true
        defer { isApplyingRustTransition = false }

        let wasPausedForMic = isPausedForMic
        let nextPausedForMic = transition.micActive || transition.ambientMixer.pausedForMic
        if isPausedForMic != nextPausedForMic {
            isPausedForMic = nextPausedForMic
        }

        let rustAnyAmbientPlaying = transition.ambientMixer.tracks.contains(where: \.playing)
        if nextPausedForMic {
            // Gate hardware output via `isPausedForMic` (matching Rust `AmbientMixerState.paused_for_mic`)
            // without wiping `isMasterEnabled` or the user's selected ambient tracks.
            cancelFadeTask()
            syncHardware()
        } else if wasPausedForMic {
            // Exiting Tilawa mic (`setMicActive(false)`): Rust leaves `tracks[i].playing == false`
            // so ambient MUST NOT auto-resume over silence unless Rust explicitly marks a track playing.
            if rustAnyAmbientPlaying && isMasterEnabled && !activeTracks.isEmpty && !isPausedWithMain {
                syncHardware()
            } else if isMasterEnabled && !activeTracks.isEmpty {
                isPausedWithMain = true
                syncHardware()
            }
        }

        for effect in transition.effects {
            switch effect {
            case .pauseAllAmbient:
                if nextPausedForMic {
                    cancelFadeTask()
                    // Mic-driven pause gates hardware output via `isPausedForMic` without clearing `isMasterEnabled`.
                    syncHardware()
                } else if isMasterEnabled && !isFadingOut {
                    // Non-mic pause (e.g., sleep timer expiry) smoothly fades out active ambient
                    // instead of cutting it hard.
                    fadeOut(durationMs: Self.defaultFadeDurationMs, disableAfter: false)
                }
            case .stopAllAmbient:
                cancelFadeTask()
                if isMasterEnabled || !activeTracks.isEmpty {
                    clearAllChannelsLocally(clearPreferred: true)
                    syncHardware()
                }
            case let .setAmbientTrack(soundId, enabled, volume):
                let track = AmbientSoundTrack(soundKind: soundId)
                var ch = channel(for: track)
                ch.isEnabled = enabled
                ch.volume = min(1.0, max(0.0, volume))
                channels[track] = ch
                if enabled {
                    preferredTrack = track
                } else if preferredTrack == track {
                    preferredTrack = activeTracks.first
                }
                if !nextPausedForMic {
                    isMasterEnabled = !activeTracks.isEmpty
                    if isMasterEnabled {
                        fadeMultiplier = 1.0
                        isPausedWithMain = false
                    }
                }
                syncHardware()
            default:
                break
            }
        }
    }

    // MARK: - Public Controls (Track, Master, Presets, Sync, Fade)

    public func channel(for track: AmbientSoundTrack) -> AmbientTrackChannel {
        channels[track] ?? AmbientTrackChannel(track: track, isEnabled: false, volume: track.defaultMixVolume)
    }

    /// Selects a single exclusive ambient sound (`AmbientSoundsPanel.tsx:63-68`), mirroring the
    /// actual `masterVolume` to Rust and persisting the selection to `UserDb`.
    public func selectSingleTrack(_ track: AmbientSoundTrack) {
        cancelFadeTask()
        for other in AmbientSoundTrack.allCases where other != track {
            var ch = channel(for: other)
            if ch.isEnabled {
                ch.isEnabled = false
                channels[other] = ch
                mirrorTrackToRust(ch)
            }
        }
        var selected = channel(for: track)
        selected.isEnabled = true
        selected.volume = 1.0
        channels[track] = selected
        preferredTrack = track
        activePresetId = nil
        isPausedWithMain = false
        fadeMultiplier = 1.0
        isMasterEnabled = !isPausedForMic
        mirrorTrackToRust(selected)
        persistPreferenceToEngine()
        syncHardware()
    }

    public func toggleTrack(_ track: AmbientSoundTrack) {
        cancelFadeTask()
        var ch = channel(for: track)
        ch.isEnabled.toggle()
        channels[track] = ch
        if ch.isEnabled {
            preferredTrack = track
        } else if preferredTrack == track {
            preferredTrack = activeTracks.first
        }
        activePresetId = nil
        isPausedWithMain = false
        fadeMultiplier = 1.0
        isMasterEnabled = !activeTracks.isEmpty && !isPausedForMic
        mirrorTrackToRust(ch)
        persistPreferenceToEngine()
        syncHardware()
    }

    public func setTrackEnabled(_ track: AmbientSoundTrack, enabled: Bool) {
        cancelFadeTask()
        var ch = channel(for: track)
        ch.isEnabled = enabled
        channels[track] = ch
        if enabled {
            preferredTrack = track
        } else if preferredTrack == track {
            preferredTrack = activeTracks.first
        }
        activePresetId = nil
        isPausedWithMain = false
        fadeMultiplier = 1.0
        isMasterEnabled = !activeTracks.isEmpty && !isPausedForMic
        mirrorTrackToRust(ch)
        persistPreferenceToEngine()
        syncHardware()
    }

    public func setTrackVolume(_ track: AmbientSoundTrack, volume: Float) {
        cancelFadeTask()
        var ch = channel(for: track)
        ch.volume = min(1.0, max(0.0, volume))
        if ch.volume > 0 && !ch.isEnabled {
            ch.isEnabled = true
        }
        channels[track] = ch
        if ch.isEnabled {
            preferredTrack = track
        }
        activePresetId = nil
        isPausedWithMain = false
        fadeMultiplier = 1.0
        isMasterEnabled = !activeTracks.isEmpty && !isPausedForMic
        mirrorTrackToRust(ch)
        persistPreferenceToEngine()
        syncHardware()
    }

    public func setMasterVolume(_ volume: Float) {
        masterVolume = min(1.0, max(0.0, volume))
        if !isPausedWithMain {
            for track in activeTracks {
                mirrorTrackToRust(channel(for: track))
            }
        }
        persistPreferenceToEngine()
        syncHardware()
    }

    public func setMasterEnabled(_ enabled: Bool) {
        cancelFadeTask()
        if enabled && activeTracks.isEmpty {
            let fallbackTrack = preferredTrack ?? .rain
            var ch = channel(for: fallbackTrack)
            ch.isEnabled = true
            ch.volume = 1.0
            channels[fallbackTrack] = ch
            preferredTrack = fallbackTrack
        }
        isPausedWithMain = false
        fadeMultiplier = 1.0
        isMasterEnabled = enabled && !isPausedForMic
        if !enabled {
            for track in activeTracks {
                mirrorTrackToRust(AmbientTrackChannel(track: track, isEnabled: false, volume: channel(for: track).volume))
            }
        } else {
            for track in activeTracks {
                mirrorTrackToRust(channel(for: track))
            }
        }
        persistPreferenceToEngine()
        syncHardware()
    }

    public func applyPreset(_ preset: AmbientPreset) {
        cancelFadeTask()
        for track in AmbientSoundTrack.allCases {
            if let weight = preset.weights[track] {
                let ch = AmbientTrackChannel(track: track, isEnabled: true, volume: weight)
                channels[track] = ch
                mirrorTrackToRust(ch)
            } else {
                var ch = channel(for: track)
                ch.isEnabled = false
                channels[track] = ch
                mirrorTrackToRust(ch)
            }
        }
        preferredTrack = activeTracks.first
        activePresetId = preset.id
        isPausedWithMain = false
        fadeMultiplier = 1.0
        isMasterEnabled = !isPausedForMic
        persistPreferenceToEngine()
        syncHardware()
    }

    public func stopAll() {
        cancelFadeTask()
        clearAllChannelsLocally(clearPreferred: true)
        mirrorStopAllToRust()
        persistPreferenceToEngine()
        syncHardware()
    }

    /// When the ambient sheet closes while main Quran playback is idle/paused, silence the
    /// live preview audio WITHOUT wiping the user's selected sound (`channels` / `preferredTrack`),
    /// so reopening the sheet displays their selection and pressing Play resumes it seamlessly.
    public func stopSamplingIfMainIdle(isMainActivelyPlaying: Bool) {
        if !isMainActivelyPlaying && isMasterEnabled && !activeTracks.isEmpty {
            cancelFadeTask()
            if preferredTrack == nil {
                preferredTrack = activeTracks.first
            }
            isPausedWithMain = true
            syncHardware()
        }
    }

    /// Synchronizes ambient playback with primary Quran/Adhkar playback when `pauseWithMain == true`
    /// (`ExpoAudioProvider.tsx:646-700`).
    /// - Pausing primary playback pauses ambient hardware output without discarding active tracks.
    /// - Resuming primary playback resumes ambient cleanly with a short fade-in.
    /// - Queue completion (`primaryDidEnd == true`) smoothly fades out ambient audio.
    public func syncWithPrimaryPlayback(isPrimaryPlaying: Bool, primaryDidEnd: Bool = false) {
        guard !isPausedForMic else { return }
        if primaryDidEnd {
            if isMasterEnabled && !activeTracks.isEmpty {
                fadeOut(durationMs: Self.defaultFadeDurationMs, disableAfter: false)
            }
            return
        }
        if isPrimaryPlaying {
            if (isPausedWithMain || isFadingOut) && isMasterEnabled && !activeTracks.isEmpty {
                isPausedWithMain = false
                for track in activeTracks {
                    mirrorTrackToRust(channel(for: track))
                }
                fadeIn(durationMs: Self.defaultFadeDurationMs)
            }
            return
        }
        guard pauseWithMain else { return }

        if isMasterEnabled && !activeTracks.isEmpty && !isPausedWithMain {
            cancelFadeTask()
            isPausedWithMain = true
            syncHardware()
        }
    }

    /// Smoothly fades out active ambient tracks (used by sleep-timer expiry and queue completion).
    /// Unless `disableAfter`, the sound stays selected and ends paused with main, so the next
    /// playback resumes it (`AmbientAudioService.ts` `fadeOut`).
    /// Completes synchronously when `enableAudioHardware == false` for deterministic unit testing.
    public func fadeOut(
        durationMs: Int = AmbientSoundsMixer.defaultFadeDurationMs,
        stepMs: Int = AmbientSoundsMixer.defaultFadeStepMs,
        disableAfter: Bool = false
    ) {
        // The coordinator and the player can both report the same pause.
        if !disableAfter && (isFadingOut || isPausedWithMain) { return }
        cancelFadeTask()
        guard isMasterEnabled && !activeTracks.isEmpty else {
            if disableAfter {
                stopAll()
            }
            return
        }

        fadeOutCount &+= 1
        if !enableAudioHardware || durationMs <= 0 {
            fadeMultiplier = 0
            isFadingOut = false
            if disableAfter {
                clearAllChannelsLocally(clearPreferred: true)
                mirrorStopAllToRust()
            } else {
                isPausedWithMain = true
                fadeMultiplier = 1.0
            }
            syncHardware()
            return
        }

        isFadingOut = true
        let steps = max(1, durationMs / max(10, stepMs))
        let stepNs = UInt64(max(10, stepMs)) * 1_000_000
        let initialMultiplier = fadeMultiplier
        fadeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for i in 1...steps {
                try? await Task.sleep(nanoseconds: stepNs)
                guard !Task.isCancelled else { return }
                self.fadeMultiplier = initialMultiplier * Float(steps - i) / Float(steps)
                self.syncHardware()
            }
            self.isFadingOut = false
            if disableAfter {
                self.clearAllChannelsLocally()
                self.mirrorStopAllToRust()
            } else {
                self.isPausedWithMain = true
            }
            self.fadeMultiplier = 1.0
            self.syncHardware()
        }
    }

    /// Smoothly fades in active ambient tracks over `durationMs`.
    public func fadeIn(
        durationMs: Int = AmbientSoundsMixer.defaultFadeDurationMs,
        stepMs: Int = AmbientSoundsMixer.defaultFadeStepMs
    ) {
        cancelFadeTask()
        guard isMasterEnabled && !activeTracks.isEmpty && !isPausedForMic else { return }

        if !enableAudioHardware || durationMs <= 0 {
            fadeMultiplier = 1.0
            syncHardware()
            return
        }

        let steps = max(1, durationMs / max(10, stepMs))
        let stepNs = UInt64(max(10, stepMs)) * 1_000_000
        fadeMultiplier = 0.05
        syncHardware()
        fadeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for i in 1...steps {
                try? await Task.sleep(nanoseconds: stepNs)
                guard !Task.isCancelled else { return }
                self.fadeMultiplier = Float(i) / Float(steps)
                self.syncHardware()
            }
            self.fadeMultiplier = 1.0
            self.syncHardware()
        }
    }

    public func effectiveGain(for track: AmbientSoundTrack) -> Float {
        guard isMasterEnabled, !isPausedForMic, !isPausedWithMain, !isInterrupted else { return 0 }
        let ch = channel(for: track)
        guard ch.isEnabled else { return 0 }
        return min(1.0, max(0.0, ch.volume * masterVolume * fadeMultiplier))
    }

    // MARK: - Private Rust Sync & Lifecycle Helpers

    private func clearAllChannelsLocally(clearPreferred: Bool = true) {
        for track in AmbientSoundTrack.allCases {
            var ch = channel(for: track)
            ch.isEnabled = false
            channels[track] = ch
        }
        if clearPreferred {
            preferredTrack = nil
        }
        activePresetId = nil
        isMasterEnabled = false
        isPausedWithMain = false
        fadeMultiplier = 1.0
    }

    private func mirrorTrackToRust(_ channel: AmbientTrackChannel) {
        guard !isApplyingRustTransition, let boundEngine else { return }
        isApplyingRustTransition = true
        defer { isApplyingRustTransition = false }
        let scaledVolume = min(1.0, max(0.0, channel.volume * masterVolume))
        if let transition = try? boundEngine.audioSetAmbientM4(
            soundId: channel.track.soundKind,
            volume: scaledVolume,
            enabled: channel.isEnabled
        ) {
            audioSessionCoordinator?.applyOwnedEffects(from: transition)
        }
    }

    private func mirrorStopAllToRust() {
        guard !isApplyingRustTransition, let boundEngine else { return }
        isApplyingRustTransition = true
        defer { isApplyingRustTransition = false }
        if let transition = try? boundEngine.audioStopAllAmbientM4() {
            audioSessionCoordinator?.applyOwnedEffects(from: transition)
        }
    }

    private func cancelFadeTask() {
        fadeTask?.cancel()
        fadeTask = nil
        isFadingOut = false
    }

    private func handleSessionEvent(_ event: AudioSessionEvent) {
        switch event {
        case .interruptionBegan:
            isInterrupted = true
            syncHardware()
        case let .interruptionEnded(shouldResume):
            isInterrupted = false
            if shouldResume && isMasterEnabled && !isPausedForMic && !isPausedWithMain {
                syncHardware()
            }
        case .oldDeviceUnavailable:
            if pauseWithMain && isMasterEnabled {
                isPausedWithMain = true
                syncHardware()
            }
        case .mediaServicesReset:
            engine?.stop()
            engine = nil
            playerNodes.removeAll()
            engineStarted = false
            for loop in loopPlayers.values {
                loop.stop()
            }
            loopPlayers.removeAll()
            if isMasterEnabled && !isPausedForMic && !isPausedWithMain && !isInterrupted {
                syncHardware()
            }
        }
    }

    // MARK: - AVAudioPlayer Gapless Loop + AVAudioEngine Fallback Wiring

    private func syncHardware() {
        guard enableAudioHardware else { return }

        let shouldPlayAny = isMasterEnabled && !activeTracks.isEmpty && !isPausedForMic && !isPausedWithMain && !isInterrupted
        if !shouldPlayAny {
            stopCrossfadeLoop()
            for lp in loopPlayers.values {
                lp.pause()
            }
            for node in playerNodes.values {
                node.pause()
                node.volume = 0
            }
            engine?.pause()
            engineStarted = false
            return
        }

        var hasActiveLoopPlayers = false
        var needsAudioEngine = false

        for track in AmbientSoundTrack.allCases {
            let gain = effectiveGain(for: track)

            // Prefer streaming the real bundled ambient MP3 via SeamlessAmbientLoopPlayer
            // (dual-AVAudioPlayer gapless crossfade with minimal RAM footprint).
            if let mp3URL = BayaanAssetResolver.shared.ambientAudioURL(trackName: track.bundledFilename) {
                if gain > 0.0001 {
                    let loopPlayer: SeamlessAmbientLoopPlayer?
                    if let existing = loopPlayers[track] {
                        loopPlayer = existing
                    } else if let created = SeamlessAmbientLoopPlayer(url: mp3URL) {
                        loopPlayers[track] = created
                        loopPlayer = created
                    } else {
                        loopPlayer = nil
                    }
                    if let loopPlayer {
                        loopPlayer.update(targetGain: gain)
                        hasActiveLoopPlayers = true
                        continue
                    }
                } else {
                    loopPlayers[track]?.pause()
                    continue
                }
            }

            if gain > 0.0001 {
                needsAudioEngine = true
            }
        }

        if hasActiveLoopPlayers {
            startCrossfadeLoopIfNeeded()
        } else {
            stopCrossfadeLoop()
        }

        if needsAudioEngine {
            ensureEngineConfigured()
            guard let engine else { return }
            if !engineStarted {
                do {
                    try engine.start()
                    engineStarted = true
                } catch {
                    return
                }
            }
            for track in AmbientSoundTrack.allCases where loopPlayers[track] == nil {
                guard let node = playerNodes[track] else { continue }
                let gain = effectiveGain(for: track)
                node.volume = gain
                if gain > 0.0001 {
                    if !node.isPlaying, let buffer = loadOrSynthesizeBuffer(for: track) {
                        node.scheduleBuffer(buffer, at: nil, options: [.loops], completionHandler: nil)
                        node.play()
                    }
                } else if node.isPlaying {
                    node.pause()
                }
            }
        } else if engineStarted {
            for node in playerNodes.values {
                node.pause()
                node.volume = 0
            }
            engine?.pause()
            engineStarted = false
        }
    }

    private func startCrossfadeLoopIfNeeded() {
        guard crossfadeTask == nil else { return }
        crossfadeTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 50_000_000) // 50 ms matching STATUS_UPDATE_INTERVAL_MS
                guard !Task.isCancelled else { break }
                for player in self.loopPlayers.values {
                    player.tickCrossfade()
                }
            }
        }
    }

    private func stopCrossfadeLoop() {
        crossfadeTask?.cancel()
        crossfadeTask = nil
    }

    private func ensureEngineConfigured() {
        guard engine == nil else { return }
        let audioEngine = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)
        guard let format else { return }

        for track in AmbientSoundTrack.allCases {
            let node = AVAudioPlayerNode()
            audioEngine.attach(node)
            audioEngine.connect(node, to: audioEngine.mainMixerNode, format: format)
            playerNodes[track] = node
        }
        self.engine = audioEngine
    }

    private func loadOrSynthesizeBuffer(for track: AmbientSoundTrack) -> AVAudioPCMBuffer? {
        if let cached = audioBuffers[track] {
            return cached
        }

        for ext in ["mp3", "m4a", "wav"] {
            if let url = Bundle.main.url(forResource: track.bundledFilename, withExtension: ext, subdirectory: "ambient")
                ?? Bundle.main.url(forResource: track.bundledFilename, withExtension: ext),
               let file = try? AVAudioFile(forReading: url),
               let buffer = AVAudioPCMBuffer(
                   pcmFormat: file.processingFormat,
                   frameCapacity: AVAudioFrameCount(file.length)
               )
            {
                do {
                    try file.read(into: buffer)
                    audioBuffers[track] = buffer
                    return buffer
                } catch {
                    continue
                }
            }
        }

        // Procedural seamless 2-second stereo buffer fallback when running without bundled MP3s.
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 88_200)
        else { return nil }

        buffer.frameLength = 88_200
        guard let left = buffer.floatChannelData?[0], let right = buffer.floatChannelData?[1] else {
            return nil
        }

        var brownL: Float = 0
        var brownR: Float = 0
        let damping: Float
        let amplitude: Float
        switch track {
        case .rain: damping = 0.28; amplitude = 0.08
        case .forest: damping = 0.14; amplitude = 0.05
        case .ocean: damping = 0.08; amplitude = 0.09
        case .stream: damping = 0.22; amplitude = 0.06
        case .thunder: damping = 0.04; amplitude = 0.11
        case .fireplace: damping = 0.18; amplitude = 0.07
        case .wind: damping = 0.10; amplitude = 0.07
        }

        var seed: UInt64 = UInt64(track.rawValue.hashValue & 0x7FFF_FFFF) + 17
        for i in 0..<Int(buffer.frameLength) {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let whiteL = Float(Int32(truncatingIfNeeded: seed >> 32)) / Float(Int32.max)
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let whiteR = Float(Int32(truncatingIfNeeded: seed >> 32)) / Float(Int32.max)

            brownL = (brownL + damping * whiteL) / (1.0 + damping)
            brownR = (brownR + damping * whiteR) / (1.0 + damping)

            let phase = Float(i) / 44_100.0
            let swell = track == .ocean ? (0.65 + 0.35 * sin(phase * Float.pi)) : 1.0
            left[i] = brownL * amplitude * swell
            right[i] = brownR * amplitude * swell
        }
        audioBuffers[track] = buffer
        return buffer
    }
}
