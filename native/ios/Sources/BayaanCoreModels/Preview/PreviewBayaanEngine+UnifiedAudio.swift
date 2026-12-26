import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func m4SetMicActive(_ active: Bool) throws -> UnifiedAudioTransition {
        try setMicActive(active)
    }

    public func m4AudioUnifiedSnapshot() throws -> UnifiedAudioTransition {
        try audioUnifiedSnapshot()
    }

    public func m4AudioUnifiedDispatch(command: PlayerCommand) throws -> UnifiedAudioTransition {
        try audioUnifiedDispatch(command: command)
    }

    public func m4AudioUnifiedLoadQueue(
        source: AudioSourceKind,
        tracks: [AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition {
        lock.withLock {
            shuffledSources.remove(source)
            unshuffledQueues.removeValue(forKey: source)
        }
        return try audioUnifiedLoadQueue(source: source, tracks: tracks, startIndex: startIndex, autoPlay: autoPlay)
    }

    public func m4AudioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: [AdhkarItemSpecModel],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition {
        try audioUnifiedLoadQueue(
            source: .adhkar,
            tracks: items.map(\.track),
            startIndex: startIndex,
            autoPlay: autoPlay
        )
    }

    public func m4AudioUnifiedSyncPositionMs(
        source: AudioSourceKind,
        positionMs ms: UInt64
    ) throws -> UnifiedAudioTransition {
        _ = audioSyncPositionMs(source: source, positionMs: ms)
        return try audioUnifiedSnapshot()
    }

    public func m4AudioUnifiedOnTrackReady(
        source: AudioSourceKind,
        durationMs: UInt64
    ) throws -> UnifiedAudioTransition {
        _ = (source, durationMs)
        return try audioUnifiedSnapshot()
    }

    public func m4AudioUnifiedOnTrackEnded(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        let modeAndTimer: (RepeatMode, SleepTimerModeModel?) = lock.withLock {
            (repeatMode, sleepTimer?.mode)
        }
        if modeAndTimer.1 == .endOfSurah {
            _ = try audioSetSleepTimer(mode: nil)
            let paused = try audioUnifiedDispatch(command: .pause)
            return UnifiedAudioTransition(
                activeChannel: paused.activeChannel,
                playbackState: paused.playbackState,
                mushafState: paused.mushafState,
                adhkarSession: paused.adhkarSession,
                wordState: paused.wordState,
                ambientMixer: paused.ambientMixer,
                micActive: paused.micActive,
                sessionMode: paused.sessionMode,
                lockScreen: paused.lockScreen,
                capabilities: paused.capabilities,
                sleepTimer: nil,
                carMode: paused.carMode,
                adhkarTrackControls: paused.adhkarTrackControls,
                notices: paused.notices,
                effects: paused.effects + [.pauseAllAmbient]
            )
        }
        if modeAndTimer.0 == .one {
            _ = try audioUnifiedDispatch(command: .seekTo(positionMs: 0))
            return try audioUnifiedDispatch(command: .play)
        }
        let snap = try m4AudioQueueSnapshot(source: source)
        if Int(snap.currentIndex) + 1 < snap.tracks.count {
            return try audioUnifiedDispatch(command: .skipNext)
        }
        if modeAndTimer.0 == .all && !snap.tracks.isEmpty {
            return try m4AudioQueueJumpTo(source: source, index: 0, autoPlay: true)
        }
        return try audioUnifiedDispatch(command: .pause)
    }

    public func m4AudioUnifiedOnLoadFailed(
        source: AudioSourceKind,
        errorMessage: String
    ) throws -> UnifiedAudioTransition {
        let base = try audioUnifiedSnapshot()
        let notice = AudioNoticeModel(
            kind: .playbackFailure,
            preset: .error,
            title: "Couldn't play this recitation",
            message: errorMessage,
            dedupeKey: "playback-failure|\(source.rawValue)"
        )
        return UnifiedAudioTransition(
            activeChannel: base.activeChannel,
            playbackState: base.playbackState,
            mushafState: base.mushafState,
            adhkarSession: base.adhkarSession,
            wordState: base.wordState,
            ambientMixer: base.ambientMixer,
            micActive: base.micActive,
            sessionMode: base.sessionMode,
            lockScreen: base.lockScreen,
            capabilities: base.capabilities,
            sleepTimer: base.sleepTimer,
            carMode: base.carMode,
            adhkarTrackControls: base.adhkarTrackControls,
            notices: [notice],
            effects: base.effects
        )
    }

    public func m4AudioSetAmbient(
        soundId: AmbientSoundKind,
        volume: Float,
        enabled: Bool
    ) throws -> UnifiedAudioTransition {
        try audioSetAmbient(soundId: soundId, volume: volume, enabled: enabled)
    }

    public func m4AudioStopAllAmbient() throws -> UnifiedAudioTransition {
        try audioStopAllAmbient()
    }

    public func m4AudioSetSleepTimer(mode: SleepTimerModeModel?) throws -> UnifiedAudioTransition {
        try audioSetSleepTimer(mode: mode)
    }

    public func m4AudioOnSleepTimerTick(elapsedMs: UInt64) throws -> UnifiedAudioTransition {
        lock.withLock {
            guard let timer = sleepTimer, case let .minutes(mins) = timer.mode, let rem = timer.remainingMs else {
                return unifiedSnapshotLocked(effects: [])
            }
            if rem <= elapsedMs {
                sleepTimer = nil
                var fx: [UnifiedAudioEffect] = []
                if let src = activeSource, status == .playing || status == .loading || status == .buffering {
                    status = .paused
                    fx.append(.coordinator(effect: .pause(source: src)))
                    if let ls = lockScreenLocked() {
                        fx.append(.coordinator(effect: .updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())))
                    }
                }
                fx.append(.pauseAllAmbient)
                return unifiedSnapshotLocked(effects: fx)
            }
            sleepTimer = SleepTimerStateModel(mode: .minutes(mins), remainingMs: rem - elapsedMs)
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioOnWordEnded() throws -> UnifiedAudioTransition {
        try audioUnifiedSnapshot()
    }

    public func m4AudioSetCarMode(_ enabled: Bool) throws -> UnifiedAudioTransition {
        lock.withLock {
            carMode = enabled
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioSetCarAyahLabel(_ label: String?) throws -> UnifiedAudioTransition {
        lock.withLock {
            carAyahLabel = label
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioPlaybackSpeedPresets() -> PlaybackSpeedPresetsModel { .canonical }

    public func m4AudioSleepTimerPresets() -> SleepTimerPresetsModel { .canonical }

    public func m4AudioSelectedSleepTimerOption() throws -> String? {
        lock.withLock {
            guard let timer = sleepTimer else { return nil }
            switch timer.mode {
            case .endOfSurah: return "endOfSurah"
            case let .minutes(m): return "\(m)"
            }
        }
    }

    public func m4AudioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Bool
    ) -> ResolvedTrackRewayahModel {
        ResolvedTrackRewayahModel(
            rewayah: .hafs,
            canonicalSlug: "hafs",
            shortLabel: "Hafs",
            isFallback: hadExplicitRewayah
        )
    }

    public func m4AudioReportSavedRewayahFallback(fromRewayah: RewayahId) throws -> UnifiedAudioTransition {
        let base = try audioUnifiedSnapshot()
        let notice = AudioNoticeModel(
            kind: .savedRewayahFallback,
            preset: .error,
            title: "Couldn't load \(fromRewayah.displayNameEn)",
            message: "Showing Hafs instead.",
            rewayah: fromRewayah,
            dedupeKey: "saved-fallback|\(fromRewayah.rawValue)"
        )
        return UnifiedAudioTransition(
            activeChannel: base.activeChannel,
            playbackState: base.playbackState,
            mushafState: base.mushafState,
            adhkarSession: base.adhkarSession,
            wordState: base.wordState,
            ambientMixer: base.ambientMixer,
            micActive: base.micActive,
            sessionMode: base.sessionMode,
            lockScreen: base.lockScreen,
            capabilities: base.capabilities,
            sleepTimer: base.sleepTimer,
            carMode: base.carMode,
            adhkarTrackControls: base.adhkarTrackControls,
            notices: [notice],
            effects: base.effects
        )
    }

    public func m4AudioUnifiedOnBuffering(
        source: AudioSourceKind,
        buffering: Bool
    ) throws -> UnifiedAudioTransition {
        _ = (source, buffering)
        return try audioUnifiedSnapshot()
    }

    public func m4AudioUnifiedOnExternalPause(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        _ = source
        return try audioUnifiedDispatch(command: .pause)
    }
}
#endif
