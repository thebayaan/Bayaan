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
}
