import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func m4ConfigureTimestampsCacheDb(dbPath: String) throws {
        try mapError { try engine.configureTimestampsCacheDb(dbPath: dbPath) }
    }

    public func m4TimestampsCacheSurahJson(
        rewayatId: String,
        surah: UInt16,
        json: String,
        source: String
    ) throws -> UInt32 {
        try mapError {
            try engine.timestampsCacheSurahJson(
                rewayatId: rewayatId,
                surah: surah,
                json: json,
                source: source
            )
        }
    }

    public func m4TimestampsIsSurahCachedLocally(rewayatId: String, surah: UInt16) -> Bool {
        engine.timestampsIsSurahCachedLocally(rewayatId: rewayatId, surah: surah)
    }

    public func m4TimestampsLocalSurahStatus(
        rewayatId: String,
        surah: UInt16
    ) -> BayaanCoreModels.LocalTimestampsStatusModel {
        let s = engine.timestampsLocalSurahStatus(rewayatId: rewayatId, surah: surah)
        return BayaanCoreModels.LocalTimestampsStatusModel(
            isCached: s.isCached,
            isFresh: s.isFresh,
            dataVersion: s.dataVersion,
            source: s.source
        )
    }

    public func m4TimestampsRawForSurah(
        rewayatId: String,
        surah: UInt16
    ) throws -> [BayaanCoreModels.RawAyahTimingModel] {
        try mapError {
            try engine.timestampsRawForSurah(rewayatId: rewayatId, surah: surah).map { $0.toCoreModel() }
        }
    }

    public func m4TimingMapHafsToRewayah(
        rewayah: BayaanCoreModels.RewayahId,
        surah: UInt16,
        timings: [BayaanCoreModels.AyahTimingModel]
    ) throws -> BayaanCoreModels.SurahTimingMappingModel {
        try mapError {
            let ffiTimings = timings.map { t in
                BayaanFFI.FfiAyahTiming(
                    verseKey: t.verseKey.toFfi(),
                    timestampFromMs: t.timestampFromMs,
                    timestampToMs: t.timestampToMs,
                    durationMs: t.durationMs
                )
            }
            return try engine.timingMapHafsToRewayah(
                rewayah: rewayah.toFfi(),
                surah: surah,
                timings: ffiTimings
            ).toCoreModel()
        }
    }

    public func m4TimingResolveSurahNumbering(
        rewayatId: String,
        surah: UInt16,
        timingsJson: String,
        reciterRewayahName: String?,
        mushafRewayah: BayaanCoreModels.RewayahId
    ) throws -> BayaanCoreModels.SurahTimingMappingModel {
        try mapError {
            try engine.timingResolveSurahNumbering(
                rewayatId: rewayatId,
                surah: surah,
                timingsJson: timingsJson,
                reciterRewayahName: reciterRewayahName,
                mushafRewayah: mushafRewayah.toFfi()
            ).toCoreModel()
        }
    }

    public func m4TimingResolveLocalSurahNumbering(
        rewayatId: String,
        surah: UInt16,
        reciterRewayahName: String?,
        mushafRewayah: BayaanCoreModels.RewayahId
    ) throws -> BayaanCoreModels.SurahTimingMappingModel? {
        try mapError {
            try engine.timingResolveLocalSurahNumbering(
                rewayatId: rewayatId,
                surah: surah,
                reciterRewayahName: reciterRewayahName,
                mushafRewayah: mushafRewayah.toFfi()
            )?.toCoreModel()
        }
    }

    public func m4TimingLookupAyahAtPosition(
        rewayatId: String,
        surah: UInt16,
        positionMs: UInt64,
        reciterRewayahName: String?,
        mushafRewayah: BayaanCoreModels.RewayahId
    ) throws -> BayaanCoreModels.MappedAyahTimingModel? {
        try mapError {
            try engine.timingLookupAyahAtPosition(
                rewayatId: rewayatId,
                surah: surah,
                positionMs: positionMs,
                reciterRewayahName: reciterRewayahName,
                mushafRewayah: mushafRewayah.toFfi()
            )?.toCoreModel()
        }
    }

    public func m4TimingTrackPositionCached(
        rewayatId: String,
        surah: UInt16,
        positionMs: UInt64,
        reciterRewayahName: String?,
        mushafRewayah: BayaanCoreModels.RewayahId
    ) throws -> BayaanCoreModels.TrackedPositionResultModel {
        try mapError {
            let res = try engine.timingTrackPositionCached(
                rewayatId: rewayatId,
                surah: surah,
                positionMs: positionMs,
                reciterRewayahName: reciterRewayahName,
                mushafRewayah: mushafRewayah.toFfi()
            )
            return BayaanCoreModels.TrackedPositionResultModel(
                mode: res.mode.toCoreModel(),
                inBasmalaIntro: res.inBasmalaIntro,
                activeAyah: res.activeAyah?.toCoreModel()
            )
        }
    }

    public func m4TimingLookupWordAtPosition(
        segments: [BayaanCoreModels.WordTimingSegmentModel],
        positionMs: UInt64
    ) -> BayaanCoreModels.WordTimingSegmentModel? {
        let ffiSegments = segments.map {
            BayaanFFI.FfiWordTimingSegment(
                wordPosition: $0.wordPosition,
                timestampFromMs: $0.timestampFromMs,
                timestampToMs: $0.timestampToMs
            )
        }
        return engine.timingLookupWordAtPosition(segments: ffiSegments, positionMs: positionMs).map {
            BayaanCoreModels.WordTimingSegmentModel(
                wordPosition: $0.wordPosition,
                timestampFromMs: $0.timestampFromMs,
                timestampToMs: $0.timestampToMs
            )
        }
    }

    public func m4TimingIsInBasmalaIntro(
        surah: UInt16,
        timings: [BayaanCoreModels.RawAyahTimingModel],
        positionMs: UInt64
    ) -> Bool {
        engine.timingIsInBasmalaIntro(
            surah: surah,
            timings: timings.map { $0.toFfi() },
            positionMs: positionMs
        )
    }

    public func m4TimingStartEntryForHafsAyah(
        rewayatId: String,
        surah: UInt16,
        hafsAyah: UInt16,
        reciterRewayahName: String?
    ) throws -> BayaanCoreModels.RawAyahTimingModel? {
        try mapError {
            try engine.timingStartEntryForHafsAyah(
                rewayatId: rewayatId,
                surah: surah,
                hafsAyah: hafsAyah,
                reciterRewayahName: reciterRewayahName
            )?.toCoreModel()
        }
    }

    public func m4TimingEntryRangeForHafsAyah(
        rewayatId: String,
        surah: UInt16,
        hafsAyah: UInt16,
        reciterRewayahName: String?
    ) throws -> BayaanCoreModels.EntryAyahRangeModel? {
        try mapError {
            try engine.timingEntryRangeForHafsAyah(
                rewayatId: rewayatId,
                surah: surah,
                hafsAyah: hafsAyah,
                reciterRewayahName: reciterRewayahName
            ).map {
                BayaanCoreModels.EntryAyahRangeModel(
                    startEntryAyah: $0.startEntryAyah,
                    endEntryAyah: $0.endEntryAyah
                )
            }
        }
    }

    public func m4TimingDiscriminatingSampleSurahs(rewayah: BayaanCoreModels.RewayahId) -> [UInt16] {
        engine.timingDiscriminatingSampleSurahs(rewayah: rewayah.toFfi())
    }

    public func m4TimingMissingSampleSurahs(rewayatId: String, reciterRewayahName: String?) -> [UInt16] {
        engine.timingMissingSampleSurahs(rewayatId: rewayatId, reciterRewayahName: reciterRewayahName)
    }

    public func m4TimingCompleteSetVote(
        rewayatId: String,
        reciterRewayahName: String?,
        timedOut: Bool
    ) throws -> BayaanCoreModels.TimingSetClassKind {
        try mapError {
            try engine.timingCompleteSetVote(
                rewayatId: rewayatId,
                reciterRewayahName: reciterRewayahName,
                timedOut: timedOut
            ).toCoreModel()
        }
    }

    public func m4TimingRememberRewayah(rewayatId: String, rewayahName: String) throws -> String? {
        try mapError { try engine.timingRememberRewayah(rewayatId: rewayatId, rewayahName: rewayahName) }
    }

    public func m4TimingGetRememberedRewayah(rewayatId: String) -> String? {
        engine.timingGetRememberedRewayah(rewayatId: rewayatId)
    }

    public func m4TimingKnownSetClass(
        rewayatId: String,
        reciterRewayahName: String?
    ) -> BayaanCoreModels.TimingSetClassKind? {
        engine.timingKnownSetClass(rewayatId: rewayatId, reciterRewayahName: reciterRewayahName)?.toCoreModel()
    }
}
