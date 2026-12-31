import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func audioDispatch(command: PlayerCommand) -> AudioTransition {
        lock.withLock {
            var effects: [AudioEffect] = []
            switch command {
            case let .loadQueue(source, tracks, startIndex, autoPlay):
                guard !tracks.isEmpty else { return snapshotLocked(effects: []) }
                let clampedIndex = min(Int(startIndex), tracks.count - 1)
                queues[source] = tracks
                indices[source] = clampedIndex
                let track = tracks[clampedIndex]
                if source == .ambient {
                    effects.append(autoPlay
                        ? .loadAndPlay(source: .ambient, track: track, startPositionMs: 0, playbackRate: 1.0)
                        : .loadPaused(source: .ambient, track: track, startPositionMs: 0, playbackRate: 1.0))
                    return snapshotLocked(effects: effects)
                }
                let shouldClaim = autoPlay || activeSource == nil || activeSource == source
                if shouldClaim {
                    if let prev = activeSource, prev != source, status == .playing {
                        effects.append(.pause(source: prev))
                    }
                    activeSource = source
                    positionMs = 0
                    status = autoPlay ? .playing : .paused
                }
                effects.append(autoPlay
                    ? .loadAndPlay(source: source, track: track, startPositionMs: 0, playbackRate: playbackRate)
                    : .loadPaused(source: source, track: track, startPositionMs: 0, playbackRate: playbackRate))
                if activeSource == source, let ls = lockScreenLocked() {
                    effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked()))
                }
            case .play:
                if let src = activeSource {
                    status = .playing
                    effects.append(.resume(source: src))
                    if let ls = lockScreenLocked() { effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())) }
                }
            case .pause:
                if let src = activeSource {
                    status = .paused
                    effects.append(.pause(source: src))
                    if let ls = lockScreenLocked() { effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())) }
                }
            case .togglePlayPause:
                if let src = activeSource {
                    if status == .playing { status = .paused; effects.append(.pause(source: src)) }
                    else { status = .playing; effects.append(.resume(source: src)) }
                    if let ls = lockScreenLocked() { effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())) }
                }
            case .stop:
                if let src = activeSource { effects.append(.stop(source: src)) }
                activeSource = nil; status = .idle; positionMs = 0
                effects.append(.clearLockScreen)
            case let .seekTo(ms):
                if let src = activeSource { positionMs = ms; effects.append(.seekToMs(source: src, positionMs: ms)) }
            case .skipNext:
                if let src = activeSource, let queue = queues[src], !queue.isEmpty {
                    let current = indices[src] ?? 0
                    if current + 1 < queue.count {
                        indices[src] = current + 1; positionMs = 0; status = .playing
                        effects.append(.loadAndPlay(source: src, track: queue[current + 1], startPositionMs: 0, playbackRate: playbackRate))
                        if let ls = lockScreenLocked() { effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())) }
                    }
                }
            case .skipPrevious:
                if let src = activeSource, let queue = queues[src], !queue.isEmpty {
                    let current = indices[src] ?? 0
                    if current > 0 {
                        indices[src] = current - 1; positionMs = 0; status = .playing
                        effects.append(.loadAndPlay(source: src, track: queue[current - 1], startPositionMs: 0, playbackRate: playbackRate))
                        if let ls = lockScreenLocked() { effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())) }
                    }
                }
            case let .setRate(rate):
                playbackRate = min(2.0, max(0.25, rate))
                if let src = activeSource {
                    effects.append(.setPlaybackRate(source: src, rate: playbackRate))
                    if let ls = lockScreenLocked() { effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())) }
                }
            case let .setRepeatMode(mode):
                repeatMode = mode
            case let .activateSource(source):
                if source != .ambient, let queue = queues[source], !queue.isEmpty {
                    if let prev = activeSource, prev != source, status == .playing { effects.append(.pause(source: prev)) }
                    activeSource = source
                    if let ls = lockScreenLocked() { effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())) }
                }
            case let .releaseSource(source):
                if activeSource == source {
                    effects.append(.stop(source: source))
                    activeSource = nil; status = .idle
                    effects.append(.clearLockScreen)
                }
            }
            return snapshotLocked(effects: effects)
        }
    }

    public func audioLoadQueue(source: AudioSourceKind, tracks: [AudioTrack], startIndex: UInt32, autoPlay: Bool) -> AudioTransition {
        audioDispatch(command: .loadQueue(source: source, tracks: tracks, startIndex: startIndex, autoPlay: autoPlay))
    }

    public func audioState() -> PlaybackState {
        lock.withLock { playbackStateLocked() }
    }

    public func audioSyncPositionMs(source: AudioSourceKind, positionMs ms: UInt64) -> [AudioEffect] {
        lock.withLock {
            if activeSource == source { positionMs = ms }
            return []
        }
    }

    public func setMicActive(_ active: Bool) throws -> UnifiedAudioTransition {
        lock.withLock {
            micActive = active
            var effects: [UnifiedAudioEffect] = []
            if active {
                if let src = activeSource, status == .playing {
                    status = .paused
                    effects.append(.coordinator(effect: .pause(source: src)))
                }
                effects.append(.pauseAllAmbient)
                effects.append(.configureAudioSession(mode: .micCapture))
            } else {
                effects.append(.configureAudioSession(mode: .playback))
            }
            return unifiedSnapshotLocked(effects: effects)
        }
    }

    public func audioUnifiedDispatch(command: PlayerCommand) throws -> UnifiedAudioTransition {
        let tr = audioDispatch(command: command)
        return lock.withLock {
            unifiedSnapshotLocked(effects: tr.effects.map { .coordinator(effect: $0) })
        }
    }

    public func audioUnifiedLoadQueue(source: AudioSourceKind, tracks: [AudioTrack], startIndex: UInt32, autoPlay: Bool) throws -> UnifiedAudioTransition {
        try audioUnifiedDispatch(command: .loadQueue(source: source, tracks: tracks, startIndex: startIndex, autoPlay: autoPlay))
    }

    public func audioUnifiedSnapshot() throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: []) }
    }

    public func audioSetAmbient(soundId: AmbientSoundKind, volume: Float, enabled: Bool) throws -> UnifiedAudioTransition {
        lock.withLock {
            unifiedSnapshotLocked(effects: [.setAmbientTrack(soundId: soundId, enabled: enabled, volume: volume)])
        }
    }

    public func audioStopAllAmbient() throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: [.stopAllAmbient]) }
    }

    public func audioSetSleepTimer(mode: SleepTimerModeModel?) throws -> UnifiedAudioTransition {
        lock.withLock {
            switch mode {
            case nil:
                sleepTimer = nil
            case .endOfSurah:
                sleepTimer = SleepTimerStateModel(mode: .endOfSurah, remainingMs: nil)
            case let .minutes(minutes):
                let clamped = max(1, minutes)
                sleepTimer = SleepTimerStateModel(
                    mode: .minutes(clamped),
                    remainingMs: UInt64(clamped) * 60_000
                )
            }
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func audioPlayWord(verseKey: VerseKey, position: UInt16, urlOverride: String?) throws -> UnifiedAudioTransition {
        let url = try urlOverride ?? buildWbwWordAudioUrl(surah: verseKey.surah, ayah: verseKey.ayah, position: position)
        return lock.withLock {
            unifiedSnapshotLocked(effects: [.playWord(verseKey: verseKey, position: position, url: url)])
        }
    }

    public func audioStopWord() throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: [.stopWord]) }
    }

    public func mushafPlayerStart(_ request: MushafPlaybackRequestModel) throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: []) }
    }

    public func mushafPlayerProvideTimestampsJson(rewayatId: String, surah: UInt16, json: String) throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: []) }
    }

    public func timestampsForSurah(rewayatId: String, surah: UInt16) throws -> [AyahTimingModel] {
        _ = rewayatId
        _ = surah
        return []
    }

    public func parseCdnTimestampsJson(surah: UInt16, json: String) throws -> [AyahTimingModel] {
        _ = surah
        _ = json
        return []
    }

    public func mushafPlayerPause() throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: [.mushafPlayer(effect: .pausePlayer)]) }
    }

    public func mushafPlayerResume() throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: [.mushafPlayer(effect: .resumePlayer)]) }
    }

    public func mushafPlayerStop() throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: [.mushafPlayer(effect: .stopPlayer)]) }
    }

    func unifiedSnapshotLocked(effects: [UnifiedAudioEffect]) -> UnifiedAudioTransition {
        let channel: AudioChannelKind
        if micActive {
            channel = .micActive
        } else if let src = activeSource {
            switch src {
            case .main: channel = .main
            case .mushaf: channel = .mushaf
            case .adhkar: channel = .adhkar
            case .ambient: channel = .idle
            }
        } else {
            channel = .idle
        }
        return UnifiedAudioTransition(
            activeChannel: channel,
            playbackState: playbackStateLocked(),
            mushafState: .idle,
            adhkarSession: nil,
            wordState: nil,
            ambientMixer: AmbientMixerStateModel(pausedForMic: micActive),
            micActive: micActive,
            sessionMode: micActive ? .micCapture : (channel == .idle ? .inactive : .playback),
            lockScreen: lockScreenLocked(),
            capabilities: capabilitiesLocked(),
            sleepTimer: sleepTimer,
            carMode: carMode,
            adhkarTrackControls: nil,
            notices: [],
            effects: effects
        )
    }

    private func playbackStateLocked() -> PlaybackState {
        guard let src = activeSource, let queue = queues[src], !queue.isEmpty else { return .idle }
        let idx = min(indices[src] ?? 0, queue.count - 1)
        let track = queue[idx]
        return PlaybackState(
            activeSource: src,
            status: status,
            currentTrack: track,
            positionMs: positionMs,
            durationMs: track.durationMs ?? 120_000,
            playbackRate: playbackRate,
            repeatMode: repeatMode,
            queueIndex: UInt32(idx),
            queueLen: UInt32(queue.count)
        )
    }

    func capabilitiesLocked() -> RemoteCapabilities {
        guard let src = activeSource, let queue = queues[src], !queue.isEmpty else { return RemoteCapabilities() }
        let idx = min(indices[src] ?? 0, queue.count - 1)
        return RemoteCapabilities(
            canPlay: status != .playing,
            canPause: status == .playing,
            canNext: idx + 1 < queue.count,
            canPrevious: idx > 0,
            canSeek: true,
            canStop: true
        )
    }

    func lockScreenLocked() -> LockScreenMetadata? {
        guard let src = activeSource, src != .ambient else { return nil }
        let state = playbackStateLocked()
        guard let track = state.currentTrack else { return nil }
        return LockScreenMetadata(
            source: src, title: track.title, artist: track.artist, album: track.subtitle,
            artworkUrl: track.artworkUrl, durationMs: state.durationMs, positionMs: state.positionMs,
            isPlaying: state.status == .playing, playbackRate: state.playbackRate
        )
    }

    private func snapshotLocked(effects: [AudioEffect]) -> AudioTransition {
        AudioTransition(state: playbackStateLocked(), capabilities: capabilitiesLocked(), lockScreen: lockScreenLocked(), effects: effects)
    }
}
#endif
