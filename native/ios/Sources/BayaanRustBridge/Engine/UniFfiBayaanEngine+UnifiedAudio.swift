import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func m4SetMicActive(_ active: Bool) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.setMicActive(active: active).toCoreModel() }
    }

    public func m4AudioUnifiedSnapshot() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioUnifiedSnapshot().toCoreModel() }
    }

    public func m4AudioUnifiedDispatch(
        command: BayaanCoreModels.PlayerCommand
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioUnifiedDispatch(command: command.toFfi()).toCoreModel() }
    }

    public func m4AudioUnifiedLoadQueue(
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

    public func m4AudioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: [BayaanCoreModels.AdhkarItemSpecModel],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            let specs = items.map { item in
                BayaanFFI.FfiAdhkarItemSpec(track: item.track.toFfi(), repeatCount: item.repeatCount)
            }
            return try engine.audioUnifiedStartAdhkarSession(
                categoryId: categoryId,
                categoryTitle: categoryTitle,
                items: specs,
                startIndex: startIndex,
                autoPlay: autoPlay
            ).toCoreModel()
        }
    }

    public func m4AudioUnifiedSyncPositionMs(
        source: BayaanCoreModels.AudioSourceKind,
        positionMs: UInt64
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedSyncPositionMs(
                source: source.toFfi(),
                positionMs: positionMs
            ).toCoreModel()
        }
    }

    public func m4AudioUnifiedOnTrackReady(
        source: BayaanCoreModels.AudioSourceKind,
        durationMs: UInt64
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedOnTrackReady(
                source: source.toFfi(),
                durationMs: durationMs
            ).toCoreModel()
        }
    }

    public func m4AudioUnifiedOnTrackEnded(
        source: BayaanCoreModels.AudioSourceKind
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioUnifiedOnTrackEnded(source: source.toFfi()).toCoreModel() }
    }

    public func m4AudioUnifiedOnLoadFailed(
        source: BayaanCoreModels.AudioSourceKind,
        errorMessage: String
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedOnLoadFailed(
                source: source.toFfi(),
                errorMessage: errorMessage
            ).toCoreModel()
        }
    }

    public func m4AudioUnifiedOnBuffering(
        source: BayaanCoreModels.AudioSourceKind,
        buffering: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedOnBuffering(
                source: source.toFfi(),
                buffering: buffering
            ).toCoreModel()
        }
    }

    public func m4AudioUnifiedOnExternalPause(
        source: BayaanCoreModels.AudioSourceKind
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioUnifiedOnExternalPause(source: source.toFfi()).toCoreModel() }
    }

    public func m4AudioSetAmbient(
        soundId: BayaanCoreModels.AmbientSoundKind,
        volume: Float,
        enabled: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioSetAmbient(
                soundId: soundId.toFfi(),
                volume: volume,
                enabled: enabled
            ).toCoreModel()
        }
    }

    public func m4AudioStopAllAmbient() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioStopAllAmbient().toCoreModel() }
    }

    public func m4AudioSetSleepTimer(
        mode: BayaanCoreModels.SleepTimerModeModel?
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioSetSleepTimer(mode: mode?.toFfi()).toCoreModel() }
    }

    public func m4AudioOnSleepTimerTick(elapsedMs: UInt64) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioOnSleepTimerTick(elapsedMs: elapsedMs).toCoreModel() }
    }

    public func m4AudioOnWordEnded() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioOnWordEnded().toCoreModel() }
    }

    public func m4AudioSetCarMode(_ enabled: Bool) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioSetCarMode(enabled: enabled).toCoreModel() }
    }

    public func m4AudioSetCarAyahLabel(_ label: String?) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioSetCarAyahLabel(label: label).toCoreModel() }
    }

    public func m4AudioPlaybackSpeedPresets() -> BayaanCoreModels.PlaybackSpeedPresetsModel {
        let p = engine.audioPlaybackSpeedPresets()
        return BayaanCoreModels.PlaybackSpeedPresetsModel(
            options: p.options,
            carplayCycleRates: p.carplayCycleRates,
            minRate: p.minRate,
            maxRate: p.maxRate,
            defaultRate: p.defaultRate
        )
    }

    public func m4AudioSleepTimerPresets() -> BayaanCoreModels.SleepTimerPresetsModel {
        let p = engine.audioSleepTimerPresets()
        return BayaanCoreModels.SleepTimerPresetsModel(
            presetMinutes: p.presetMinutes,
            toleranceMinutes: p.toleranceMinutes,
            supportsEndOfSurah: p.supportsEndOfSurah
        )
    }

    public func m4AudioSelectedSleepTimerOption() throws -> String? {
        try mapError { try engine.audioSelectedSleepTimerOption() }
    }

    public func m4AudioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Bool
    ) -> BayaanCoreModels.ResolvedTrackRewayahModel {
        let r = engine.audioResolveTrackRewayah(
            rewayahName: rewayahName,
            rawRewayahId: rawRewayahId,
            hadExplicitRewayah: hadExplicitRewayah
        )
        return BayaanCoreModels.ResolvedTrackRewayahModel(
            rewayah: r.rewayah.toCoreModel(),
            canonicalSlug: r.canonicalSlug,
            shortLabel: r.shortLabel,
            isFallback: r.isFallback
        )
    }

    public func m4AudioReportSavedRewayahFallback(
        fromRewayah: BayaanCoreModels.RewayahId
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioReportSavedRewayahFallback(fromRewayah: fromRewayah.toFfi()).toCoreModel()
        }
    }
}
