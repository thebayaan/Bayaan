import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func getHomeFeed(time: BayaanCoreModels.LocalTimeContext) throws -> BayaanFFI.FfiHomeFeed {
        try mapError { try engine.getHomeFeed(time: time.toFfi()) }
    }

    public func buildRichHomeFeed(
        time: BayaanCoreModels.LocalTimeContext,
        options: BayaanCoreModels.HomeFeedOptionsModel
    ) throws -> BayaanCoreModels.HomeRichFeedModel {
        try mapError {
            try rawEngine.buildRichHomeFeed(time: time.toFfi(), options: options.toFfi()).toCoreModel()
        }
    }

    public func pickRandomRecitations(
        count: UInt32,
        seed: Int64
    ) throws -> [BayaanCoreModels.RandomRecitationPickModel] {
        try mapError {
            try rawEngine.pickRandomRecitations(count: count, seed: seed).map {
                BayaanCoreModels.RandomRecitationPickModel(
                    reciterId: $0.reciterId,
                    reciterName: $0.reciterName,
                    rewayatId: $0.rewayatId,
                    surahId: $0.surahId
                )
            }
        }
    }

    public func computeIpadShelfLayout(paneWidth: Double) -> BayaanCoreModels.IpadShelfLayoutModel {
        let l = rawEngine.computeIpadShelfLayout(paneWidth: paneWidth)
        return BayaanCoreModels.IpadShelfLayoutModel(
            numColumns: l.numColumns,
            cardWidth: l.cardWidth,
            avatarWidth: l.avatarWidth,
            leadingPadding: l.leadingPadding,
            gap: l.gap
        )
    }

    public func resolveHomeCardOptions(
        _ input: BayaanCoreModels.HomeCardOptionsInputModel
    ) -> BayaanCoreModels.HomeCardOptionsPlanModel {
        rawEngine.resolveHomeCardOptions(input: input.toFfi()).toCoreModel()
    }

    public func pickHeroTheme(sessionSeed: Int64) -> BayaanCoreModels.HeroColorThemeModel {
        rawEngine.pickHeroTheme(sessionSeed: sessionSeed).toCoreModel()
    }

    public func meshPaletteForSurah(_ surahId: UInt16) -> BayaanCoreModels.SurahMeshPaletteModel {
        rawEngine.meshPaletteForSurah(surahId: surahId).toCoreModel()
    }

    public func meshPaletteForKey(_ key: String) -> BayaanCoreModels.SurahMeshPaletteModel {
        rawEngine.meshPaletteForKey(key: key).toCoreModel()
    }

    public func formatRemainingTime(
        remainingSeconds: Double,
        effectiveDurationSeconds: Double
    ) -> String {
        let label = rawEngine.formatRemainingTime(
            remainingSeconds: remainingSeconds,
            effectiveDurationSeconds: effectiveDurationSeconds
        )
        // Rust writes English units ("45s", "12m", "1h"; "—" when unknown). Say them in the app
        // language, as `RecentReciterCard.tsx` does with `t('duration.*')`.
        let key: String
        switch label.last {
        case "s": key = "home:duration.seconds"
        case "m": key = "home:duration.minutes"
        case "h": key = "home:duration.hours"
        default: return label
        }
        let localized = translateWithLocalized(
            key: key,
            params: [BayaanCoreModels.TranslationParam(key: "value", value: String(label.dropLast()))],
            localizeDigits: true
        )
        return localized == key ? label : localized
    }

    @discardableResult
    public func loadAdhkarJsonVerifiedV9(_ json: String) throws -> UInt32 {
        try mapError {
            try rawEngine.loadAdhkarJsonVerifiedV9(json: json)
        }
    }

    public func adhkarIsVerifiedV9() throws -> Bool {
        try mapError {
            try rawEngine.adhkarIsVerifiedV9()
        }
    }

    public func adhkarBentoInterleaved(
        section: BayaanCoreModels.SuperCategorySectionModel
    ) throws -> [BayaanCoreModels.AdhkarSuperCategoryModel] {
        try mapError {
            try rawEngine.adhkarBentoInterleaved(section: section.toFfi()).map { $0.toCoreModel() }
        }
    }

    public func adhkarIllustrationForSuperCategory(
        _ superId: String
    ) -> BayaanCoreModels.AdhkarIllustrationSetModel? {
        rawEngine.adhkarIllustrationForSuperCategory(superId: superId)?.toCoreModel()
    }

    public func adhkarAllIllustrations() -> [BayaanCoreModels.AdhkarIllustrationSetModel] {
        rawEngine.adhkarAllIllustrations().map { $0.toCoreModel() }
    }

    public func resolveAdhkarAudioDetailed(
        superId: String?,
        dhikrId: String
    ) throws -> BayaanCoreModels.ResolvedAdhkarAudioModel? {
        try mapError {
            try rawEngine.resolveAdhkarAudioDetailed(superId: superId, dhikrId: dhikrId)?.toCoreModel()
        }
    }

    public func auditAdhkarBundledAudio() throws -> BayaanCoreModels.AdhkarAudioAuditModel {
        try mapError {
            try rawEngine.auditAdhkarBundledAudio().toCoreModel()
        }
    }

    public func adhkarQuranPassagesForDhikr(
        _ dhikrId: String
    ) throws -> BayaanCoreModels.AdhkarQuranPassagesModel? {
        try mapError {
            try rawEngine.adhkarQuranPassagesForDhikr(dhikrId: dhikrId)?.toCoreModel()
        }
    }

    public func adhkarResolvedQuranPassages(
        dhikrId: String
    ) throws -> BayaanCoreModels.ResolvedAdhkarQuranPassagesModel? {
        try mapError {
            try rawEngine.adhkarResolvedQuranPassages(dhikrId: dhikrId)?.toCoreModel()
        }
    }

    public func adhkarJoinQuranSpanText(_ span: BayaanCoreModels.AdhkarQuranSpanModel) throws -> String {
        try mapError {
            try rawEngine.adhkarJoinQuranSpanText(span: span.toFfi())
        }
    }

    public func getAdhkarForSuperCategory(
        superId: String
    ) throws -> BayaanCoreModels.SuperCategoryAdhkarModel {
        try mapError {
            try rawEngine.getAdhkarForSuperCategory(superId: superId).toCoreModel()
        }
    }

    public func getAdhkarByIds(_ ids: [String]) throws -> [BayaanCoreModels.DhikrItem] {
        try mapError {
            try rawEngine.getAdhkarByIds(ids: ids).map { $0.toCoreModel() }
        }
    }

    public func adhkarShortenCategoryTitle(_ title: String) -> String {
        rawEngine.adhkarShortenCategoryTitle(title: title)
    }

    public func adhkarCountKey(dhikrId: String, superCategoryId: String?) throws -> String {
        try mapError {
            try rawEngine.adhkarCountKey(dhikrId: dhikrId, superCategoryId: superCategoryId)
        }
    }

    public func resetTasbih(
        dhikrId: String,
        superCategoryId: String?,
        dateYmd: String,
        nowMs: Int64
    ) throws {
        try mapError {
            try rawEngine.resetTasbih(
                dhikrId: dhikrId,
                superCategoryId: superCategoryId,
                dateYmd: dateYmd,
                nowMs: nowMs
            )
        }
    }

    public func resetAdhkarProgress(
        dhikrKey: String,
        time: BayaanCoreModels.LocalTimeContext
    ) throws {
        try mapError {
            try rawEngine.resetAdhkarProgress(dhikrKey: dhikrKey, time: time.toFfi())
        }
    }

    @discardableResult
    public func removeListeningHistoryEntry(id: String) throws -> Bool {
        try mapError {
            try rawEngine.removeListeningHistoryEntry(id: id)
        }
    }

    public func listRecentReads() throws -> [BayaanCoreModels.RecentReadModel] {
        try mapError { Self.recentReads(try rawEngine.listRecentReads()) }
    }

    @discardableResult
    public func updateActiveRead(
        surahId: UInt16,
        page: UInt16,
        nowMs: Int64
    ) throws -> [BayaanCoreModels.RecentReadModel] {
        try mapError {
            Self.recentReads(try rawEngine.updateActiveRead(surahId: surahId, page: page, nowMs: nowMs))
        }
    }

    @discardableResult
    public func startRecentRead(
        surahId: UInt16,
        page: UInt16,
        nowMs: Int64
    ) throws -> [BayaanCoreModels.RecentReadModel] {
        try mapError {
            Self.recentReads(try rawEngine.startRecentRead(surahId: surahId, page: page, nowMs: nowMs))
        }
    }

    @discardableResult
    public func resumeRecentRead(index: UInt32, nowMs: Int64) throws -> [BayaanCoreModels.RecentReadModel] {
        try mapError { Self.recentReads(try rawEngine.resumeRecentRead(index: index, nowMs: nowMs)) }
    }

    public func clearRecentReads() throws {
        try mapError { try rawEngine.clearRecentReads() }
    }

    private static func recentReads(
        _ reads: [BayaanFFI.FfiRecentRead]
    ) -> [BayaanCoreModels.RecentReadModel] {
        reads.map {
            BayaanCoreModels.RecentReadModel(surahId: $0.surahId, page: $0.page, timestampMs: $0.timestampMs)
        }
    }

    public func adhkarRestoreSession(
        _ session: BayaanCoreModels.AdhkarPlaybackSessionModel,
        tzOffsetSeconds: Int32,
        nowMs: Int64
    ) throws -> BayaanCoreModels.AdhkarPlaybackSessionModel? {
        try mapError {
            try rawEngine.adhkarRestoreSession(
                session: session.toFfi(),
                tzOffsetSeconds: tzOffsetSeconds,
                nowMs: nowMs
            )?.toCoreModel()
        }
    }

    public func adhkarSegmentTranslation(
        _ translation: String
    ) -> [BayaanCoreModels.AdhkarTranslationSegmentModel] {
        rawEngine.adhkarSegmentTranslation(translation: translation).map { $0.toCoreModel() }
    }

    public func adhkarTranslationCopyText(_ translation: String) -> String {
        rawEngine.adhkarTranslationCopyText(translation: translation)
    }

    public func adhkarCardLabel(arabic: String, translation: String?) -> String {
        rawEngine.adhkarCardLabel(arabic: arabic, translation: translation)
    }

    public func allahNameSpans(in text: String) -> [BayaanCoreModels.AllahNameSpanModel] {
        BayaanFFI.findTextAllahNameSpans(text: text).map {
            BayaanCoreModels.AllahNameSpanModel(
                startByte: $0.startByte,
                endByte: $0.endByte,
                startChar: $0.startChar,
                endChar: $0.endChar
            )
        }
    }

    public func adhkarParseArabicSegments(
        arabic: String,
        quranRanges: [BayaanCoreModels.AdhkarTextRangeModel]
    ) -> [BayaanCoreModels.AdhkarArabicSegmentModel] {
        rawEngine.adhkarParseArabicSegments(
            arabic: arabic,
            quranRanges: quranRanges.map { $0.toFfi() }
        ).map { $0.toCoreModel() }
    }

    public func adhkarCopyText(_ arabic: String) -> String {
        rawEngine.adhkarCopyText(arabic: arabic)
    }

    public func adhkarPreviewText(_ arabic: String) -> String {
        rawEngine.adhkarPreviewText(arabic: arabic)
    }

    public func adhkarBuildPlayAllQueueForSuperCategory(
        _ superId: String
    ) throws -> BayaanCoreModels.AdhkarPlayAllQueueModel {
        try mapError {
            try rawEngine.adhkarBuildPlayAllQueueForSuperCategory(superId: superId).toCoreModel()
        }
    }

    public func adhkarBuildPlayAllQueueForTimeWindow(
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> BayaanCoreModels.AdhkarPlayAllQueueModel {
        try mapError {
            try rawEngine.adhkarBuildPlayAllQueueForTimeWindow(time: time.toFfi()).toCoreModel()
        }
    }

    public func adhkarBuildPlayAllQueueForSaved() throws -> BayaanCoreModels.AdhkarPlayAllQueueModel {
        try mapError {
            try rawEngine.adhkarBuildPlayAllQueueForSaved().toCoreModel()
        }
    }

    public func adhkarWidgetPeriod(
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> BayaanCoreModels.AdhkarTimeWindowKind {
        try mapError {
            try rawEngine.adhkarWidgetPeriod(time: time.toFfi()).toCoreModel()
        }
    }

    public func adhkarPeriodSpec(
        _ period: BayaanCoreModels.AdhkarTimeWindowKind
    ) -> BayaanCoreModels.AdhkarPeriodSpecModel {
        rawEngine.adhkarPeriodSpec(period: period.toFfi()).toCoreModel()
    }

    public func adhkarNextWindowBoundaryMs(
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> Int64 {
        try mapError {
            try rawEngine.adhkarNextWindowBoundaryMs(time: time.toFfi())
        }
    }

    public func adhkarIsSessionExpired(
        listId: String,
        lastActiveAtMs: Int64,
        tzOffsetSeconds: Int32,
        nowMs: Int64
    ) -> Bool {
        rawEngine.adhkarIsSessionExpired(
            listId: listId,
            lastActiveAtMs: lastActiveAtMs,
            tzOffsetSeconds: tzOffsetSeconds,
            nowMs: nowMs
        )
    }

    public func adhkarPlayAllButtonState(
        session: BayaanCoreModels.AdhkarPlaybackSessionModel?,
        listId: String
    ) -> BayaanCoreModels.PlayAllButtonStateModel {
        rawEngine.adhkarPlayAllButtonState(
            session: session?.toFfi(),
            listId: listId
        ).toCoreModel()
    }

    public func adhkarReduceSession(
        state: BayaanCoreModels.AdhkarPlaybackSessionModel?,
        event: BayaanCoreModels.AdhkarSessionEventModel,
        nowMs: Int64
    ) -> BayaanCoreModels.AdhkarPlaybackSessionModel? {
        rawEngine.adhkarReduceSession(
            state: state?.toFfi(),
            event: event.toFfi(),
            nowMs: nowMs
        )?.toCoreModel()
    }
}
