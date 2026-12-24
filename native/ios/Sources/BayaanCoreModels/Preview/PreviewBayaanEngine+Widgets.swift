import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func buildWidgetSnapshot(time: LocalTimeContext) throws -> WidgetSnapshotModel {
        WidgetSnapshotModel(
            generatedAtMs: time.nowUnixMs,
            localYmd: time.localYmd,
            surahOfTheDay: 1,
            situationalSurah: nil,
            adhkarTimeWindow: .morning,
            situationalAdhkarSuperId: "morning-adhkar",
            adhkarDailySummary: try getAdhkarDailySummary(time: time),
            lastListened: nil,
            readingProgress: nil,
            activeChannel: .idle,
            playbackState: audioState(),
            bundle: nil,
            snapshotJson: "{}",
            contentJson: "{}",
            catalogJson: "{}",
            coveredIosWidgets: WidgetKindModel.allCases,
            coveredAndroidGlanceWidgets: WidgetKindModel.allAndroidGlance,
            configurableWidgets: WidgetKindModel.configurable
        )
    }

    public func drainPendingWidgetTasbeeh(pendingJson _: String, time _: LocalTimeContext) throws -> UInt32 { 0 }

    public func drainPendingWidgetTasbeehDetailed(
        pendingJson _: String,
        time: LocalTimeContext
    ) throws -> TasbeehReconciliationReportModel {
        TasbeehReconciliationReportModel(
            localYmd: time.localYmd,
            appliedIncrements: 0,
            resetsApplied: 0,
            staleEntriesDropped: 0,
            perDhikrOps: []
        )
    }

    public func widgetValidateSnapshotCoverage(time _: LocalTimeContext) throws -> WidgetCoverageReportModel {
        WidgetCoverageReportModel(
            iosWidgetsCovered: WidgetKindModel.allCases,
            androidGlanceWidgetsCovered: WidgetKindModel.allAndroidGlance,
            configurableWidgetsCovered: WidgetKindModel.configurable,
            iosControlWidgetsCovered: ["PlaybackControl", "PlaySurahControl"],
            iosLiveActivitiesCovered: ["NowPlayingLiveActivity", "AdhkarSessionLiveActivity"],
            errors: [],
            isComplete: true
        )
    }

    public func widgetExpandReloadCascades(kinds: [WidgetKindModel]) -> WidgetReloadCascadePlanModel {
        WidgetReloadCascadePlanModel(widgets: kinds, controlWidgets: [])
    }

    public func widgetAdhkarSessionReduce(
        current: WidgetAdhkarSessionStateModel?,
        action _: WidgetAdhkarSessionActionKind,
        period: WidgetAdhkarPeriodKindModel,
        sessionDay: String,
        itemTargets: [UInt32],
        nowMs: Int64
    ) -> WidgetAdhkarSessionStepModel {
        let state = current ?? WidgetAdhkarSessionStateModel(
            period: period,
            day: sessionDay,
            index: 0,
            remaining: itemTargets.first ?? 1,
            completed: false,
            startedAtMs: nowMs
        )
        return WidgetAdhkarSessionStepModel(state: state, completion: nil)
    }

    public func widgetTasbeehDisplayCount(
        snapshotEntry: WidgetTasbeehEntryModel?,
        pendingJson _: String,
        dhikrId _: String,
        todayYmd: String
    ) throws -> UInt32 {
        snapshotEntry?.day == todayYmd ? (snapshotEntry?.count ?? 0) : 0
    }

    public func widgetAppendPendingTasbeeh(
        existingJson: String,
        dhikrId _: String,
        todayYmd _: String,
        reset _: Bool
    ) throws -> String { existingJson }

    public func buildWidgetSnapshotWithOptions(
        time: LocalTimeContext,
        options _: WidgetSnapshotOptionsModel
    ) throws -> WidgetSnapshotModel {
        try buildWidgetSnapshot(time: time)
    }

    public func widgetParseArtworkRequests(rawJson _: String) -> WidgetArtworkRequestsModel {
        WidgetArtworkRequestsModel()
    }

    public func widgetRewayatId(forSurah surah: UInt16, reciterId: String?, hasAyah: Bool) throws -> String? { nil }

    public func widgetDefaultArtworkSurahIds() -> [UInt16] {
        [1, 18, 36, 56, 67]
    }

    public func widgetSurahArtworkFilename(surahId: UInt16) -> String {
        "surah-\(surahId).jpg"
    }

    public func widgetReciterArtworkFilename(reciterId: String) -> String {
        "reciter-\(reciterId).jpg"
    }

    public func widgetParsePendingEvents(rawJson _: String) -> [WidgetPendingEventModel] {
        []
    }
}
#endif
