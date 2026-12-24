import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func buildWidgetSnapshot(
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> BayaanCoreModels.WidgetSnapshotModel {
        try mapError { try rawEngine.buildWidgetSnapshot(time: time.toFfi()).toCoreModel() }
    }

    public func buildWidgetSnapshotWithOptions(
        time: BayaanCoreModels.LocalTimeContext,
        options: BayaanCoreModels.WidgetSnapshotOptionsModel
    ) throws -> BayaanCoreModels.WidgetSnapshotModel {
        try mapError {
            try rawEngine.buildWidgetSnapshotWithOptions(
                time: time.toFfi(),
                options: options.toFfi()
            ).toCoreModel()
        }
    }

    public func widgetParseArtworkRequests(
        rawJson: String
    ) -> BayaanCoreModels.WidgetArtworkRequestsModel {
        rawEngine.widgetParseArtworkRequests(rawJson: rawJson).toCoreModel()
    }

    public func widgetRewayatId(
        forSurah surah: UInt16,
        reciterId: String?,
        hasAyah: Bool
    ) throws -> String? {
        try mapError {
            try rawEngine.widgetRewayatIdForSurah(
                surah: surah,
                reciterId: reciterId,
                hasAyah: hasAyah
            )
        }
    }

    public func widgetDefaultArtworkSurahIds() -> [UInt16] {
        rawEngine.widgetDefaultArtworkSurahIds()
    }

    public func widgetSurahArtworkFilename(surahId: UInt16) -> String {
        rawEngine.widgetSurahArtworkFilename(surahId: surahId)
    }

    public func widgetReciterArtworkFilename(reciterId: String) -> String {
        rawEngine.widgetReciterArtworkFilename(reciterId: reciterId)
    }

    public func widgetParsePendingEvents(
        rawJson: String
    ) -> [BayaanCoreModels.WidgetPendingEventModel] {
        rawEngine.widgetParsePendingEvents(rawJson: rawJson).map { $0.toCoreModel() }
    }

    @discardableResult
    public func drainPendingWidgetTasbeeh(
        pendingJson: String,
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> UInt32 {
        try mapError {
            try rawEngine.drainPendingWidgetTasbeeh(pendingJson: pendingJson, time: time.toFfi())
        }
    }

    @discardableResult
    public func drainPendingWidgetTasbeehDetailed(
        pendingJson: String,
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> BayaanCoreModels.TasbeehReconciliationReportModel {
        try mapError {
            try rawEngine.drainPendingWidgetTasbeehDetailed(
                pendingJson: pendingJson,
                time: time.toFfi()
            ).toCoreModel()
        }
    }

    public func widgetValidateSnapshotCoverage(
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> BayaanCoreModels.WidgetCoverageReportModel {
        try mapError { try rawEngine.widgetValidateSnapshotCoverage(time: time.toFfi()).toCoreModel() }
    }

    public func widgetExpandReloadCascades(
        kinds: [BayaanCoreModels.WidgetKindModel]
    ) -> BayaanCoreModels.WidgetReloadCascadePlanModel {
        rawEngine.widgetExpandReloadCascades(kinds: kinds.map { $0.toFfi() }).toCoreModel()
    }

    public func widgetAdhkarSessionReduce(
        current: BayaanCoreModels.WidgetAdhkarSessionStateModel?,
        action: BayaanCoreModels.WidgetAdhkarSessionActionKind,
        period: BayaanCoreModels.WidgetAdhkarPeriodKindModel,
        sessionDay: String,
        itemTargets: [UInt32],
        nowMs: Int64
    ) -> BayaanCoreModels.WidgetAdhkarSessionStepModel {
        rawEngine.widgetAdhkarSessionReduce(
            current: current?.toFfi(),
            action: action.toFfi(),
            period: period.toFfi(),
            sessionDay: sessionDay,
            itemTargets: itemTargets,
            nowMs: nowMs
        ).toCoreModel()
    }

    public func widgetTasbeehDisplayCount(
        snapshotEntry: BayaanCoreModels.WidgetTasbeehEntryModel?,
        pendingJson: String,
        dhikrId: String,
        todayYmd: String
    ) throws -> UInt32 {
        try mapError {
            try rawEngine.widgetTasbeehDisplayCount(
                snapshotEntry: snapshotEntry?.toFfi(),
                pendingJson: pendingJson,
                dhikrId: dhikrId,
                todayYmd: todayYmd
            )
        }
    }

    public func widgetAppendPendingTasbeeh(
        existingJson: String,
        dhikrId: String,
        todayYmd: String,
        reset: Bool
    ) throws -> String {
        try mapError {
            try rawEngine.widgetAppendPendingTasbeeh(
                existingJson: existingJson,
                dhikrId: dhikrId,
                todayYmd: todayYmd,
                reset: reset
            )
        }
    }
}
