import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func m4ConfigureTimestampsCacheDb(dbPath: String) throws { _ = dbPath }

    public func m4TimestampsCacheSurahJson(rewayatId: String, surah: UInt16, json: String, source: String) throws -> UInt32 { 0 }

    public func m4TimestampsIsSurahCachedLocally(rewayatId: String, surah: UInt16) -> Bool { false }

    public func m4TimestampsLocalSurahStatus(rewayatId: String, surah: UInt16) -> LocalTimestampsStatusModel {
        LocalTimestampsStatusModel(isCached: false, isFresh: false, dataVersion: 0, source: nil)
    }

    public func m4TimestampsRawForSurah(rewayatId: String, surah: UInt16) throws -> [RawAyahTimingModel] { [] }

    public func m4TimingMapHafsToRewayah(rewayah: RewayahId, surah: UInt16, timings: [AyahTimingModel]) throws -> SurahTimingMappingModel {
        SurahTimingMappingModel(
            surah: surah,
            mode: .hafs,
            reciterRewayahSlug: "hafs",
            reason: "preview",
            needsSetClass: false,
            hasBasmalaIntro: surah >= 2 && surah <= 114 && surah != 9,
            entries: []
        )
    }

    public func m4TimingResolveSurahNumbering(rewayatId: String, surah: UInt16, timingsJson: String, reciterRewayahName: String?, mushafRewayah: RewayahId) throws -> SurahTimingMappingModel {
        try m4TimingMapHafsToRewayah(rewayah: mushafRewayah, surah: surah, timings: [])
    }

    public func m4TimingResolveLocalSurahNumbering(rewayatId: String, surah: UInt16, reciterRewayahName: String?, mushafRewayah: RewayahId) throws -> SurahTimingMappingModel? { nil }

    public func m4TimingLookupAyahAtPosition(rewayatId: String, surah: UInt16, positionMs: UInt64, reciterRewayahName: String?, mushafRewayah: RewayahId) throws -> MappedAyahTimingModel? { nil }

    public func m4TimingTrackPositionCached(rewayatId: String, surah: UInt16, positionMs: UInt64, reciterRewayahName: String?, mushafRewayah: RewayahId) throws -> TrackedPositionResultModel {
        TrackedPositionResultModel(mode: .disabled, inBasmalaIntro: false, activeAyah: nil)
    }

    public func m4TimingLookupWordAtPosition(segments: [WordTimingSegmentModel], positionMs: UInt64) -> WordTimingSegmentModel? {
        let sorted = segments.sorted { ($0.timestampFromMs, $0.wordPosition) < ($1.timestampFromMs, $1.wordPosition) }
        guard !sorted.isEmpty, positionMs >= sorted[0].timestampFromMs else { return nil }
        guard let candidate = sorted.last(where: { $0.timestampFromMs <= positionMs }) else { return nil }
        if candidate.timestampToMs > candidate.timestampFromMs && positionMs >= candidate.timestampToMs {
            return nil
        }
        return candidate
    }

    public func m4TimingIsInBasmalaIntro(surah: UInt16, timings: [RawAyahTimingModel], positionMs: UInt64) -> Bool {
        guard surah >= 2, surah <= 114, surah != 9 else { return false }
        guard let first = timings.first(where: { $0.ayah > 0 }) else { return false }
        return positionMs < first.timestampFromMs
    }

    public func m4TimingStartEntryForHafsAyah(rewayatId: String, surah: UInt16, hafsAyah: UInt16, reciterRewayahName: String?) throws -> RawAyahTimingModel? { nil }

    public func m4TimingEntryRangeForHafsAyah(rewayatId: String, surah: UInt16, hafsAyah: UInt16, reciterRewayahName: String?) throws -> EntryAyahRangeModel? { nil }

    public func m4TimingDiscriminatingSampleSurahs(rewayah: RewayahId) -> [UInt16] { [] }

    public func m4TimingMissingSampleSurahs(rewayatId: String, reciterRewayahName: String?) -> [UInt16] { [] }

    public func m4TimingCompleteSetVote(rewayatId: String, reciterRewayahName: String?, timedOut: Bool) throws -> TimingSetClassKind { .unknown }

    public func m4TimingRememberRewayah(rewayatId: String, rewayahName: String) throws -> String? { nil }

    public func m4TimingGetRememberedRewayah(rewayatId: String) -> String? { nil }

    public func m4TimingKnownSetClass(rewayatId: String, reciterRewayahName: String?) -> TimingSetClassKind? { nil }
}
#endif
