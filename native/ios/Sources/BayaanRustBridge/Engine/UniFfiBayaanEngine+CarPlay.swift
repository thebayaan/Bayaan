import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func carBuildSnapshot(
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> BayaanCoreModels.CarSnapshotModel {
        try mapError { try rawEngine.carBuildSnapshot(time: time.toFfi()).toCoreModel() }
    }

    public func carVoiceSearch(
        query: String?,
        artistHint: String?,
        wantsPlaylist: Bool,
        shuffle: Bool,
        maxResults: UInt32,
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> [BayaanCoreModels.CarVoiceMatchModel] {
        try mapError {
            try rawEngine.carVoiceSearch(
                query: query,
                artistHint: artistHint,
                wantsPlaylist: wantsPlaylist,
                shuffle: shuffle,
                maxResults: maxResults,
                time: time.toFfi()
            ).map { $0.toCoreModel() }
        }
    }

    public func carResolveTabBar(
        siriEnabled: Bool,
        maxTabCount: UInt32
    ) -> BayaanCoreModels.CarPlayTabBarPlanModel {
        rawEngine.carResolveTabBar(siriEnabled: siriEnabled, maxTabCount: maxTabCount).toCoreModel()
    }

    public func carNextPlaybackRate(_ current: Double) -> Double {
        rawEngine.carNextPlaybackRate(current: current)
    }

    public func carBuildSurahArtworkUrl(baseOverride: String?, surahId: UInt16) -> String? {
        rawEngine.carBuildSurahArtworkUrl(baseOverride: baseOverride, surahId: surahId)
    }

    public func carBuildSurahArtworkUrlForStyle(
        baseOverride: String?,
        surahId: UInt16,
        isLight: Bool
    ) -> String? {
        rawEngine.carBuildSurahArtworkUrlForStyle(
            baseOverride: baseOverride,
            surahId: surahId,
            isLight: isLight
        )
    }

    public func carDownloadKey(reciterId: String, rewayatId: String, surahId: UInt16) -> String {
        rawEngine.carDownloadKey(reciterId: reciterId, rewayatId: rewayatId, surahId: surahId)
    }

    public func carValidateSnapshotCoverage(
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> BayaanCoreModels.CarCoverageReportModel {
        try mapError { try rawEngine.carValidateSnapshotCoverage(time: time.toFfi()).toCoreModel() }
    }

    public func analyticsRecordSurahListening(
        surah: UInt16,
        listenedMs: UInt64,
        time: BayaanCoreModels.LocalTimeContext
    ) throws {
        try mapError {
            try rawEngine.analyticsRecordSurahListening(surah: surah, listenedMs: listenedMs, time: time.toFfi())
        }
    }

    @discardableResult
    public func analyticsRecordDailyListening(dateYmd: String, durationMs: UInt64) throws -> UInt64 {
        try mapError {
            try rawEngine.analyticsRecordDailyListening(dateYmd: dateYmd, durationMs: durationMs)
        }
    }
}
