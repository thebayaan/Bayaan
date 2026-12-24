import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func audioDispatch(command: BayaanCoreModels.PlayerCommand) -> BayaanCoreModels.AudioTransition {
        guard let transition = try? engine.audioDispatch(command: command.toFfi()) else {
            return AudioTransition(
                state: audioState(),
                capabilities: RemoteCapabilities(),
                lockScreen: nil,
                effects: []
            )
        }
        return transition.toCoreModel()
    }

    public func audioLoadQueue(
        source: BayaanCoreModels.AudioSourceKind,
        tracks: [BayaanCoreModels.AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) -> BayaanCoreModels.AudioTransition {
        guard let transition = try? engine.audioLoadQueue(
            source: source.toFfi(),
            tracks: tracks.map { $0.toFfi() },
            startIndex: startIndex,
            autoPlay: autoPlay
        ) else {
            return AudioTransition(
                state: audioState(),
                capabilities: RemoteCapabilities(),
                lockScreen: nil,
                effects: []
            )
        }
        return transition.toCoreModel()
    }

    public func audioState() -> BayaanCoreModels.PlaybackState {
        (try? engine.audioState().toCoreModel()) ?? .idle
    }

    public func audioSyncPositionMs(
        source: BayaanCoreModels.AudioSourceKind,
        positionMs: UInt64
    ) -> [BayaanCoreModels.AudioEffect] {
        (try? engine.audioSyncPositionMs(source: source.toFfi(), positionMs: positionMs)
            .map { $0.toCoreModel() }) ?? []
    }

    public func audioStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: [(track: BayaanCoreModels.AudioTrack, repeatCount: UInt16)],
        startIndex: UInt32 = 0,
        autoPlay: Bool = true
    ) throws -> BayaanCoreModels.AudioTransition {
        let specs = items.map { item in
            BayaanFFI.FfiAdhkarItemSpec(track: item.track.toFfi(), repeatCount: item.repeatCount)
        }
        return try mapError {
            try engine.audioStartAdhkarSession(
                categoryId: categoryId,
                categoryTitle: categoryTitle,
                items: specs,
                startIndex: startIndex,
                autoPlay: autoPlay
            ).toCoreModel()
        }
    }

    public func audioOnTrackReady(
        source: BayaanCoreModels.AudioSourceKind,
        durationMs: UInt64
    ) throws -> BayaanCoreModels.AudioTransition {
        try mapError {
            try engine.audioOnTrackReady(source: source.toFfi(), durationMs: durationMs).toCoreModel()
        }
    }

    public func setMicActive(_ active: Bool) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.setMicActive(active: active).toCoreModel()
        }
    }

    public func audioUnifiedDispatch(command: BayaanCoreModels.PlayerCommand) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedDispatch(command: command.toFfi()).toCoreModel()
        }
    }

    public func audioUnifiedLoadQueue(
        source: BayaanCoreModels.AudioSourceKind,
        tracks: [BayaanCoreModels.AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedLoadQueue(
                source: source.toFfi(),
                tracks: tracks.map { $0.toFfi() },
                startIndex: startIndex,
                autoPlay: autoPlay
            ).toCoreModel()
        }
    }

    public func audioUnifiedSnapshot() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedSnapshot().toCoreModel()
        }
    }

    public func audioSetAmbient(
        soundId: BayaanCoreModels.AmbientSoundKind,
        volume: Float,
        enabled: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioSetAmbient(soundId: soundId.toFfi(), volume: volume, enabled: enabled).toCoreModel()
        }
    }

    public func audioStopAllAmbient() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioStopAllAmbient().toCoreModel()
        }
    }

    public func audioSetSleepTimer(mode: BayaanCoreModels.SleepTimerModeModel?) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioSetSleepTimer(mode: mode?.toFfi()).toCoreModel()
        }
    }

    public func audioPlayWord(
        verseKey: BayaanCoreModels.VerseKey,
        position: UInt16,
        urlOverride: String?
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioPlayWord(verseKey: verseKey.toFfi(), position: position, urlOverride: urlOverride).toCoreModel()
        }
    }

    public func audioStopWord() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioStopWord().toCoreModel()
        }
    }

    public func mushafPlayerStart(_ request: BayaanCoreModels.MushafPlaybackRequestModel) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerStart(req: request.toFfi()).toCoreModel()
        }
    }

    public func mushafPlayerProvideTimestampsJson(rewayatId: String, surah: UInt16, json: String) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerProvideTimestampsJson(rewayatId: rewayatId, surah: surah, json: json).toCoreModel()
        }
    }

    public func timestampsForSurah(rewayatId: String, surah: UInt16) throws -> [BayaanCoreModels.AyahTimingModel] {
        try mapError {
            try engine.timestampsForSurah(reciterId: rewayatId, surah: surah).map { timing in
                BayaanCoreModels.AyahTimingModel(
                    verseKey: timing.verseKey.toCoreModel(),
                    timestampFromMs: timing.timestampFromMs,
                    timestampToMs: timing.timestampToMs,
                    durationMs: timing.durationMs
                )
            }
        }
    }

    public func parseCdnTimestampsJson(surah: UInt16, json: String) throws -> [BayaanCoreModels.AyahTimingModel] {
        try mapError {
            try engine.parseCdnTimestampsJson(surah: surah, json: json).map { timing in
                BayaanCoreModels.AyahTimingModel(
                    verseKey: timing.verseKey.toCoreModel(),
                    timestampFromMs: timing.timestampFromMs,
                    timestampToMs: timing.timestampToMs,
                    durationMs: timing.durationMs
                )
            }
        }
    }

    public func mushafPlayerPause() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerPause().toCoreModel()
        }
    }

    public func mushafPlayerResume() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerResume().toCoreModel()
        }
    }

    public func mushafPlayerStop() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerStop().toCoreModel()
        }
    }
}
