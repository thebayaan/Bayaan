import Foundation

/// CarPlay lists, playback and voice search.
public protocol BayaanCarPlayBridge: AnyObject, Sendable {
    func carBuildSnapshot(time: LocalTimeContext) throws -> CarSnapshotModel

    func carVoiceSearch(
        query: String?,
        artistHint: String?,
        wantsPlaylist: Bool,
        shuffle: Bool,
        maxResults: UInt32,
        time: LocalTimeContext
    ) throws -> [CarVoiceMatchModel]

    func carResolveTabBar(siriEnabled: Bool, maxTabCount: UInt32) -> CarPlayTabBarPlanModel

    func carNextPlaybackRate(_ current: Double) -> Double

    func carBuildSurahArtworkUrl(baseOverride: String?, surahId: UInt16) -> String?

    func carBuildSurahArtworkUrlForStyle(
        baseOverride: String?,
        surahId: UInt16,
        isLight: Bool
    ) -> String?

    func carDownloadKey(reciterId: String, rewayatId: String, surahId: UInt16) -> String

    func carValidateSnapshotCoverage(time: LocalTimeContext) throws -> CarCoverageReportModel

    /// Adds the time a player spent playing `surah` to the local day of `time`. The car's "On repeat"
    /// row counts it. It stays on the device, whatever the analytics consent.
    func analyticsRecordSurahListening(surah: UInt16, listenedMs: UInt64, time: LocalTimeContext) throws
    /// Adds to the listening total of a local day and returns the new total. Does nothing without
    /// analytics consent.
    @discardableResult
    func analyticsRecordDailyListening(dateYmd: String, durationMs: UInt64) throws -> UInt64
}

extension BayaanCarPlayBridge {
    public func analyticsRecordSurahListening(surah _: UInt16, listenedMs _: UInt64, time _: LocalTimeContext) throws {}
    @discardableResult
    public func analyticsRecordDailyListening(dateYmd _: String, durationMs _: UInt64) throws -> UInt64 { 0 }
}
