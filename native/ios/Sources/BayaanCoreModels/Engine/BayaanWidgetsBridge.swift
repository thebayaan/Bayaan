import Foundation

/// Home screen widgets, controls and Live Activities.
public protocol BayaanWidgetsBridge: AnyObject, Sendable {
    func buildWidgetSnapshot(time: LocalTimeContext) throws -> WidgetSnapshotModel

    func buildWidgetSnapshotWithOptions(
        time: LocalTimeContext,
        options: WidgetSnapshotOptionsModel
    ) throws -> WidgetSnapshotModel

    func widgetParseArtworkRequests(rawJson: String) -> WidgetArtworkRequestsModel

    /// The rewayah a widget command without one plays, or nil when the reciter is unknown or
    /// has not recorded `surah`. A nil `reciterId` means the default reciter; set `hasAyah`
    /// when the command starts at a verse.
    func widgetRewayatId(
        forSurah surah: UInt16,
        reciterId: String?,
        hasAyah: Bool
    ) throws -> String?

    func widgetDefaultArtworkSurahIds() -> [UInt16]

    func widgetSurahArtworkFilename(surahId: UInt16) -> String

    func widgetReciterArtworkFilename(reciterId: String) -> String

    func widgetParsePendingEvents(rawJson: String) -> [WidgetPendingEventModel]

    @discardableResult
    func drainPendingWidgetTasbeeh(pendingJson: String, time: LocalTimeContext) throws -> UInt32

    @discardableResult
    func drainPendingWidgetTasbeehDetailed(
        pendingJson: String,
        time: LocalTimeContext
    ) throws -> TasbeehReconciliationReportModel

    func widgetValidateSnapshotCoverage(time: LocalTimeContext) throws -> WidgetCoverageReportModel

    func widgetExpandReloadCascades(kinds: [WidgetKindModel]) -> WidgetReloadCascadePlanModel

    func widgetAdhkarSessionReduce(
        current: WidgetAdhkarSessionStateModel?,
        action: WidgetAdhkarSessionActionKind,
        period: WidgetAdhkarPeriodKindModel,
        sessionDay: String,
        itemTargets: [UInt32],
        nowMs: Int64
    ) -> WidgetAdhkarSessionStepModel

    func widgetTasbeehDisplayCount(
        snapshotEntry: WidgetTasbeehEntryModel?,
        pendingJson: String,
        dhikrId: String,
        todayYmd: String
    ) throws -> UInt32

    func widgetAppendPendingTasbeeh(
        existingJson: String,
        dhikrId: String,
        todayYmd: String,
        reset: Bool
    ) throws -> String
}
