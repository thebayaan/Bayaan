import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func m4AudioQueueSnapshot(
        source: BayaanCoreModels.AudioSourceKind
    ) throws -> BayaanCoreModels.AudioQueueSnapshotModel {
        try mapError {
            let snap = try engine.audioQueueSnapshot(source: source.toFfi())
            return BayaanCoreModels.AudioQueueSnapshotModel(
                tracks: snap.tracks.map { $0.toCoreModel() },
                currentIndex: snap.currentIndex,
                shuffled: snap.shuffled,
                repeatMode: snap.repeatMode.toCoreModel()
            )
        }
    }

    public func m4AudioQueuePlayNext(
        source: BayaanCoreModels.AudioSourceKind,
        track: BayaanCoreModels.AudioTrack
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioQueuePlayNext(source: source.toFfi(), track: track.toFfi()).toCoreModel()
        }
    }

    public func m4AudioQueueAdd(
        source: BayaanCoreModels.AudioSourceKind,
        tracks: [BayaanCoreModels.AudioTrack]
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioQueueAdd(
                source: source.toFfi(),
                tracks: tracks.map { $0.toFfi() }
            ).toCoreModel()
        }
    }

    public func m4AudioQueueRemove(
        source: BayaanCoreModels.AudioSourceKind,
        index: UInt32
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioQueueRemove(source: source.toFfi(), index: index).toCoreModel()
        }
    }

    public func m4AudioQueueReorder(
        source: BayaanCoreModels.AudioSourceKind,
        fromIndex: UInt32,
        toIndex: UInt32
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioQueueReorder(
                source: source.toFfi(),
                fromIndex: fromIndex,
                toIndex: toIndex
            ).toCoreModel()
        }
    }

    public func m4AudioQueueJumpTo(
        source: BayaanCoreModels.AudioSourceKind,
        index: UInt32,
        autoPlay: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioQueueJumpTo(
                source: source.toFfi(),
                index: index,
                autoPlay: autoPlay
            ).toCoreModel()
        }
    }

    public func m4AudioQueueClear(
        source: BayaanCoreModels.AudioSourceKind
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioQueueClear(source: source.toFfi()).toCoreModel() }
    }

    public func m4AudioQueueClearUpNext(
        source: BayaanCoreModels.AudioSourceKind
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioQueueClearUpNext(source: source.toFfi()).toCoreModel() }
    }

    public func m4AudioQueueShuffle(
        source: BayaanCoreModels.AudioSourceKind,
        seed: UInt64
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioQueueShuffle(source: source.toFfi(), seed: seed).toCoreModel() }
    }

    public func m4AudioQueueUnshuffle(
        source: BayaanCoreModels.AudioSourceKind
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioQueueUnshuffle(source: source.toFfi()).toCoreModel() }
    }

    public func m4AudioQueueShuffleUpNext(
        source: BayaanCoreModels.AudioSourceKind,
        seed: UInt64
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioQueueShuffleUpNext(source: source.toFfi(), seed: seed).toCoreModel()
        }
    }

    public func m4AudioCycleRepeatMode() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioCycleRepeatMode().toCoreModel() }
    }

    public func m4AudioSetVerseRepeatRange(
        source: BayaanCoreModels.AudioSourceKind,
        start: BayaanCoreModels.VerseKey,
        end: BayaanCoreModels.VerseKey,
        remainingRepeats: UInt32
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioSetVerseRepeatRange(
                source: source.toFfi(),
                start: start.toFfi(),
                end: end.toFfi(),
                remainingRepeats: remainingRepeats
            ).toCoreModel()
        }
    }

    public func m4AudioRepeatStudioStart(
        _ request: BayaanCoreModels.RepeatStudioRequestModel
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            let ffiReq = BayaanFFI.FfiRepeatStudioRequest(
                source: request.source.toFfi(),
                surah: request.surah,
                fromAyah: request.fromAyah,
                toAyah: request.toAyah,
                verseRepeatCount: request.verseRepeatCount,
                rangeRepeatCount: request.rangeRepeatCount,
                rewayatId: request.rewayatId,
                reciterRewayahName: request.reciterRewayahName,
                mushafRewayah: request.mushafRewayah?.toFfi(),
                rawTimings: request.rawTimings.map { $0.toFfi() },
                seekToStart: request.seekToStart,
                rangeStartUnit: request.rangeStartUnit?.toFfi(),
                rangeEndUnit: request.rangeEndUnit?.toFfi()
            )
            return try engine.audioRepeatStudioStart(req: ffiReq).toCoreModel()
        }
    }

    public func m4AudioRepeatStudioSetTimings(
        surah: UInt16,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: [BayaanCoreModels.RawAyahTimingModel]
    ) throws -> BayaanCoreModels.RepeatStudioSnapshotModel {
        try mapError {
            try engine.audioRepeatStudioSetTimings(
                surah: surah,
                rewayatId: rewayatId,
                reciterRewayahName: reciterRewayahName,
                rawTimings: rawTimings.map { $0.toFfi() }
            ).toCoreModel()
        }
    }

    public func m4AudioRepeatStudioAttachTimings(
        surah: UInt16,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: [BayaanCoreModels.RawAyahTimingModel]
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioRepeatStudioAttachTimings(
                surah: surah,
                rewayatId: rewayatId,
                reciterRewayahName: reciterRewayahName,
                rawTimings: rawTimings.map { $0.toFfi() }
            ).toCoreModel()
        }
    }

    public func m4AudioRepeatStudioStop() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioRepeatStudioStop().toCoreModel() }
    }

    public func m4AudioRepeatStudioSnapshot() throws -> BayaanCoreModels.RepeatStudioSnapshotModel {
        try mapError { try engine.audioRepeatStudioSnapshot().toCoreModel() }
    }

    public func m4AudioRepeatStudioTick(
        source: BayaanCoreModels.AudioSourceKind,
        positionMs: UInt64,
        nowMs: UInt64?,
        enforceSeekSettle: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioRepeatStudioTick(
                source: source.toFfi(),
                positionMs: positionMs,
                nowMs: nowMs,
                enforceSeekSettle: enforceSeekSettle
            ).toCoreModel()
        }
    }
}
