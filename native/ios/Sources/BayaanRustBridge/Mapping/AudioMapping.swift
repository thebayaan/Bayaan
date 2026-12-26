import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanCoreModels.AudioSourceKind {
    func toFfi() -> BayaanFFI.AudioSourceKind {
        switch self {
        case .main: return .main
        case .mushaf: return .mushaf
        case .adhkar: return .adhkar
        case .ambient: return .ambient
        }
    }
}

extension BayaanFFI.AudioSourceKind {
    func toCoreModel() -> BayaanCoreModels.AudioSourceKind {
        switch self {
        case .main: return .main
        case .mushaf: return .mushaf
        case .adhkar: return .adhkar
        case .ambient: return .ambient
        }
    }
}

extension BayaanCoreModels.RepeatMode {
    func toFfi() -> BayaanFFI.RepeatMode {
        switch self {
        case .off: return .off
        case .one: return .one
        case .all: return .all
        case .ayahRange: return .ayahRange
        }
    }
}

extension BayaanFFI.RepeatMode {
    func toCoreModel() -> BayaanCoreModels.RepeatMode {
        switch self {
        case .off: return .off
        case .one: return .one
        case .all: return .all
        case .ayahRange: return .ayahRange
        }
    }
}

extension BayaanFFI.PlaybackStatus {
    func toCoreModel() -> BayaanCoreModels.PlaybackStatus {
        switch self {
        case .idle: return .idle
        case .loading: return .loading
        case .buffering: return .buffering
        case .playing: return .playing
        case .paused: return .paused
        case .ended: return .ended
        case .error: return .error
        }
    }
}

extension BayaanCoreModels.AudioTrack {
    func toFfi() -> BayaanFFI.AudioTrack {
        BayaanFFI.AudioTrack(
            id: id,
            source: source.toFfi(),
            title: title,
            subtitle: subtitle,
            artist: artist,
            url: url,
            localPath: localPath,
            artworkUrl: artworkUrl,
            durationMs: durationMs,
            surah: surah,
            ayah: ayah,
            reciterId: reciterId,
            rewayahId: rewayahId
        )
    }
}

extension BayaanFFI.AudioTrack {
    func toCoreModel() -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: id,
            source: source.toCoreModel(),
            title: title,
            subtitle: subtitle,
            artist: artist,
            artworkUrl: artworkUrl,
            url: url,
            durationMs: durationMs,
            surah: surah,
            ayah: ayah,
            localPath: localPath,
            reciterId: reciterId,
            rewayahId: rewayahId
        )
    }
}

extension BayaanCoreModels.PlayerCommand {
    func toFfi() -> BayaanFFI.PlayerCommand {
        switch self {
        case .play: return .play
        case .pause: return .pause
        case .togglePlayPause: return .togglePlayPause
        case .stop: return .stop
        case let .seekTo(positionMs): return .seekTo(positionMs: positionMs)
        case .skipNext: return .skipNext
        case .skipPrevious: return .skipPrevious
        case let .setRate(rate): return .setRate(rate: rate)
        case let .setRepeatMode(mode): return .setRepeatMode(mode: mode.toFfi())
        case let .loadQueue(source, tracks, startIndex, autoPlay):
            return .loadQueue(
                source: source.toFfi(),
                tracks: tracks.map { $0.toFfi() },
                startIndex: startIndex,
                autoPlay: autoPlay
            )
        case let .activateSource(source): return .activateSource(source: source.toFfi())
        case let .releaseSource(source): return .releaseSource(source: source.toFfi())
        }
    }
}

extension BayaanFFI.FfiRemoteCapabilities {
    func toCoreModel() -> BayaanCoreModels.RemoteCapabilities {
        BayaanCoreModels.RemoteCapabilities(
            canPlay: canPlay,
            canPause: canPause,
            canNext: canNext,
            canPrevious: canPrevious,
            canSeek: canSeek,
            canStop: canStop
        )
    }
}

extension BayaanFFI.LockScreenMetadata {
    func toCoreModel() -> BayaanCoreModels.LockScreenMetadata {
        BayaanCoreModels.LockScreenMetadata(
            source: source.toCoreModel(),
            title: title,
            artist: artist,
            album: album,
            artworkUrl: artworkUrl,
            durationMs: durationMs,
            positionMs: positionMs,
            isPlaying: isPlaying,
            playbackRate: playbackRate
        )
    }
}

extension BayaanFFI.PlaybackState {
    func toCoreModel() -> BayaanCoreModels.PlaybackState {
        BayaanCoreModels.PlaybackState(
            activeSource: activeSource?.toCoreModel(),
            status: status.toCoreModel(),
            currentTrack: currentTrack?.toCoreModel(),
            positionMs: positionMs,
            durationMs: durationMs,
            playbackRate: playbackRate,
            repeatMode: repeatMode.toCoreModel(),
            queueIndex: queueIndex,
            queueLen: queueLen,
            errorMessage: errorMessage
        )
    }
}

extension BayaanFFI.FfiAudioEffect {
    func toCoreModel() -> BayaanCoreModels.AudioEffect {
        switch self {
        case let .loadAndPlay(source, track, startPositionMs, playbackRate):
            return .loadAndPlay(source: source.toCoreModel(), track: track.toCoreModel(), startPositionMs: startPositionMs, playbackRate: playbackRate)
        case let .loadPaused(source, track, startPositionMs, playbackRate):
            return .loadPaused(source: source.toCoreModel(), track: track.toCoreModel(), startPositionMs: startPositionMs, playbackRate: playbackRate)
        case let .pause(source): return .pause(source: source.toCoreModel())
        case let .resume(source): return .resume(source: source.toCoreModel())
        case let .seekToMs(source, positionMs): return .seekToMs(source: source.toCoreModel(), positionMs: positionMs)
        case let .stop(source): return .stop(source: source.toCoreModel())
        case let .setPlaybackRate(source, rate): return .setPlaybackRate(source: source.toCoreModel(), rate: rate)
        case let .setAmbientVolume(volume): return .setAmbientVolume(volume: volume)
        case let .updateLockScreen(metadata, capabilities):
            return .updateLockScreen(metadata: metadata.toCoreModel(), capabilities: capabilities.toCoreModel())
        case .clearLockScreen: return .clearLockScreen
        }
    }
}

extension BayaanFFI.FfiAudioTransition {
    func toCoreModel() -> BayaanCoreModels.AudioTransition {
        BayaanCoreModels.AudioTransition(
            state: state.toCoreModel(),
            capabilities: capabilities.toCoreModel(),
            lockScreen: lockScreen?.toCoreModel(),
            effects: effects.map { $0.toCoreModel() }
        )
    }
}

extension BayaanFFI.FfiAudioChannel {
    func toCoreModel() -> BayaanCoreModels.AudioChannelKind {
        switch self {
        case .idle: return .idle
        case .main: return .main
        case .mushaf: return .mushaf
        case .adhkar: return .adhkar
        case .word: return .word
        case .micActive: return .micActive
        }
    }
}

extension BayaanFFI.FfiAudioSessionMode {
    func toCoreModel() -> BayaanCoreModels.AudioSessionModeKind {
        switch self {
        case .inactive: return .inactive
        case .playback: return .playback
        case .micCapture: return .micCapture
        }
    }
}

extension BayaanCoreModels.AmbientSoundKind {
    func toFfi() -> BayaanFFI.FfiAmbientSoundId {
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
}

extension BayaanFFI.FfiAmbientSoundId {
    func toCoreModel() -> BayaanCoreModels.AmbientSoundKind {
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
}

extension BayaanFFI.FfiAmbientMixerState {
    func toCoreModel() -> BayaanCoreModels.AmbientMixerStateModel {
        BayaanCoreModels.AmbientMixerStateModel(
            tracks: tracks.map {
                BayaanCoreModels.AmbientTrackStateModel(
                    soundId: $0.soundId.toCoreModel(),
                    enabled: $0.enabled,
                    playing: $0.playing,
                    volume: $0.volume
                )
            },
            pausedForMic: pausedForMic
        )
    }
}

extension BayaanCoreModels.SleepTimerModeModel {
    func toFfi() -> BayaanFFI.FfiSleepTimerMode {
        switch self {
        case .endOfSurah: return .endOfSurah
        case let .minutes(minutes): return .minutes(minutes: minutes)
        }
    }
}

extension BayaanFFI.FfiSleepTimerState {
    func toCoreModel() -> BayaanCoreModels.SleepTimerStateModel {
        let mapped: BayaanCoreModels.SleepTimerModeModel = switch mode {
        case .endOfSurah: .endOfSurah
        case let .minutes(minutes): .minutes(minutes)
        }
        return BayaanCoreModels.SleepTimerStateModel(mode: mapped, remainingMs: remainingMs)
    }
}

extension BayaanFFI.FfiWordPlaybackState {
    func toCoreModel() -> BayaanCoreModels.WordPlaybackStateModel {
        BayaanCoreModels.WordPlaybackStateModel(
            verseKey: verseKey.toCoreModel(),
            position: position,
            url: url,
            isPlaying: isPlaying
        )
    }
}

extension BayaanFFI.FfiUnifiedAudioEffect {
    func toCoreModel() -> BayaanCoreModels.UnifiedAudioEffect {
        switch self {
        case let .configureAudioSession(mode): return .configureAudioSession(mode: mode.toCoreModel())
        case let .pauseChannel(channel): return .pauseChannel(channel: channel.toCoreModel())
        case let .stopRecitation(reason): return .stopRecitation(reason: reason)
        case let .coordinator(effect): return .coordinator(effect: effect.toCoreModel())
        case let .mushafPlayer(effect): return .mushafPlayer(effect: effect.toCoreModel())
        case let .playWord(verseKey, position, url):
            return .playWord(verseKey: verseKey.toCoreModel(), position: position, url: url)
        case .stopWord: return .stopWord
        case let .setAmbientTrack(soundId, enabled, volume):
            return .setAmbientTrack(soundId: soundId.toCoreModel(), enabled: enabled, volume: volume)
        case .pauseAllAmbient: return .pauseAllAmbient
        case .stopAllAmbient: return .stopAllAmbient
        }
    }
}

extension BayaanFFI.FfiUnifiedAudioTransition {
    func toCoreModel() -> BayaanCoreModels.UnifiedAudioTransition {
        BayaanCoreModels.UnifiedAudioTransition(
            activeChannel: activeChannel.toCoreModel(),
            playbackState: playbackState.toCoreModel(),
            mushafState: mushafState.toCoreModel(),
            adhkarSession: adhkarSession?.toCoreModel(),
            wordState: wordState?.toCoreModel(),
            ambientMixer: ambientMixer.toCoreModel(),
            micActive: micActive,
            sessionMode: sessionMode.toCoreModel(),
            lockScreen: lockScreen?.toCoreModel(),
            capabilities: capabilities.toCoreModel(),
            sleepTimer: sleepTimer?.toCoreModel(),
            carMode: carMode,
            adhkarTrackControls: adhkarTrackControls.map {
                BayaanCoreModels.TrackControlsModel(previous: $0.previous, next: $0.next)
            },
            notices: notices.map { $0.toCoreModel() },
            effects: effects.map { $0.toCoreModel() },
            transitionSeq: transitionSeq
        )
    }
}
