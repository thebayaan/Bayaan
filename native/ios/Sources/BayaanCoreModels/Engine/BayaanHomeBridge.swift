import Foundation

/// The home feed, hero cards, situational picks and adhkar.
public protocol BayaanHomeBridge: AnyObject, Sendable {
    func buildRichHomeFeed(
        time: LocalTimeContext,
        options: HomeFeedOptionsModel
    ) throws -> HomeRichFeedModel

    func pickRandomRecitations(count: UInt32, seed: Int64) throws -> [RandomRecitationPickModel]

    func computeIpadShelfLayout(paneWidth: Double) -> IpadShelfLayoutModel

    func resolveHomeCardOptions(_ input: HomeCardOptionsInputModel) -> HomeCardOptionsPlanModel

    func pickHeroTheme(sessionSeed: Int64) -> HeroColorThemeModel

    func meshPaletteForSurah(_ surahId: UInt16) -> SurahMeshPaletteModel

    func meshPaletteForKey(_ key: String) -> SurahMeshPaletteModel

    func formatRemainingTime(remainingSeconds: Double, effectiveDurationSeconds: Double) -> String

    @discardableResult
    func loadAdhkarJsonVerifiedV9(_ json: String) throws -> UInt32

    func adhkarIsVerifiedV9() throws -> Bool

    func adhkarBentoInterleaved(section: SuperCategorySectionModel) throws -> [AdhkarSuperCategoryModel]

    func adhkarIllustrationForSuperCategory(_ superId: String) -> AdhkarIllustrationSetModel?

    func adhkarAllIllustrations() -> [AdhkarIllustrationSetModel]

    func resolveAdhkarAudioDetailed(
        superId: String?,
        dhikrId: String
    ) throws -> ResolvedAdhkarAudioModel?

    func auditAdhkarBundledAudio() throws -> AdhkarAudioAuditModel

    func adhkarQuranPassagesForDhikr(_ dhikrId: String) throws -> AdhkarQuranPassagesModel?

    func adhkarResolvedQuranPassages(dhikrId: String) throws -> ResolvedAdhkarQuranPassagesModel?

    func adhkarJoinQuranSpanText(_ span: AdhkarQuranSpanModel) throws -> String

    func getAdhkarForSuperCategory(superId: String) throws -> SuperCategoryAdhkarModel

    func getAdhkarByIds(_ ids: [String]) throws -> [DhikrItem]

    func adhkarShortenCategoryTitle(_ title: String) -> String

    func adhkarCountKey(dhikrId: String, superCategoryId: String?) throws -> String

    func resetTasbih(
        dhikrId: String,
        superCategoryId: String?,
        dateYmd: String,
        nowMs: Int64
    ) throws

    func resetAdhkarProgress(dhikrKey: String, time: LocalTimeContext) throws

    @discardableResult
    func removeListeningHistoryEntry(id: String) throws -> Bool

    /// Recent reading places in the mushaf, the active one first.
    func listRecentReads() throws -> [RecentReadModel]

    /// Moves the active place; call when a page settles.
    @discardableResult
    func updateActiveRead(surahId: UInt16, page: UInt16, nowMs: Int64) throws -> [RecentReadModel]

    /// Starts a new place; call on a jump, and when the mushaf opens at a page.
    @discardableResult
    func startRecentRead(surahId: UInt16, page: UInt16, nowMs: Int64) throws -> [RecentReadModel]

    /// `index` is the entry's position in the unfiltered `listRecentReads()`.
    @discardableResult
    func resumeRecentRead(index: UInt32, nowMs: Int64) throws -> [RecentReadModel]

    func clearRecentReads() throws

    func adhkarRestoreSession(
        _ session: AdhkarPlaybackSessionModel,
        tzOffsetSeconds: Int32,
        nowMs: Int64
    ) throws -> AdhkarPlaybackSessionModel?

    func adhkarSegmentTranslation(_ translation: String) -> [AdhkarTranslationSegmentModel]

    func adhkarTranslationCopyText(_ translation: String) -> String

    func adhkarCardLabel(arabic: String, translation: String?) -> String

    /// Where the names of Allah stand in `text`, for colouring them in a Quran passage.
    func allahNameSpans(in text: String) -> [AllahNameSpanModel]

    func adhkarParseArabicSegments(
        arabic: String,
        quranRanges: [AdhkarTextRangeModel]
    ) -> [AdhkarArabicSegmentModel]

    func adhkarCopyText(_ arabic: String) -> String

    func adhkarPreviewText(_ arabic: String) -> String

    func adhkarBuildPlayAllQueueForSuperCategory(_ superId: String) throws -> AdhkarPlayAllQueueModel

    func adhkarBuildPlayAllQueueForTimeWindow(time: LocalTimeContext) throws -> AdhkarPlayAllQueueModel

    func adhkarBuildPlayAllQueueForSaved() throws -> AdhkarPlayAllQueueModel

    func adhkarWidgetPeriod(time: LocalTimeContext) throws -> AdhkarTimeWindowKind

    func adhkarPeriodSpec(_ period: AdhkarTimeWindowKind) -> AdhkarPeriodSpecModel

    func adhkarNextWindowBoundaryMs(time: LocalTimeContext) throws -> Int64

    func adhkarIsSessionExpired(
        listId: String,
        lastActiveAtMs: Int64,
        tzOffsetSeconds: Int32,
        nowMs: Int64
    ) -> Bool

    func adhkarPlayAllButtonState(
        session: AdhkarPlaybackSessionModel?,
        listId: String
    ) -> PlayAllButtonStateModel

    func adhkarReduceSession(
        state: AdhkarPlaybackSessionModel?,
        event: AdhkarSessionEventModel,
        nowMs: Int64
    ) -> AdhkarPlaybackSessionModel?
}

extension BayaanHomeBridge {
    public func allahNameSpans(in _: String) -> [AllahNameSpanModel] { [] }
}
