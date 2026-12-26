import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func buildRichHomeFeed(
        time: LocalTimeContext,
        options: HomeFeedOptionsModel
    ) throws -> HomeRichFeedModel {
        let theme = pickHeroTheme(sessionSeed: options.sessionSeed)
        let mesh = meshPaletteForSurah(1)
        return HomeRichFeedModel(
            localYmd: time.localYmd,
            generatedAtMs: time.nowUnixMs,
            sessionSeed: options.sessionSeed,
            heroCards: HomeHeroBundleModel(
                sessionSeed: options.sessionSeed,
                sharedTheme: theme,
                browseAllHero: BrowseAllHeroCardModel(
                    route: "/reciters",
                    heightPt: 180,
                    borderRadiusPt: 20,
                    variantIndex: 0,
                    titleI18nKey: "home.browseAll",
                    titleEn: "Browse All Reciters",
                    labelI18nKey: "home.explore",
                    labelEn: "Explore",
                    theme: theme,
                    animatedColumnCount: 3
                ),
                randomRecitationHero: RandomRecitationHeroCardModel(
                    heightPt: 160,
                    borderRadiusPt: 20,
                    paddingPt: 20,
                    backgroundDesign: "mesh",
                    darkBaseHex: "#050b10",
                    lightBaseHex: "#f4f3ec",
                    variantIndex: 0,
                    labelEn: "Random Recitation",
                    subtitleEn: "Discover a recitation",
                    picksCount: 15
                ),
                allSurahsHero: AllSurahsHeroCardModel(
                    route: "/surahs",
                    borderRadiusPt: 20,
                    paddingPt: 20,
                    defaultSeedId: 1,
                    titleI18nKey: "home.allSurahs",
                    titleEn: "All Surahs",
                    subtitleI18nKey: "home.allSurahsSubtitle",
                    subtitleEn: "114 Surahs",
                    gradientColors: mesh.colors
                ),
                continueReadingHero: ContinueReadingHeroCardModel(
                    isContinueReading: false,
                    headerLabel: "Surah of the Day",
                    surahId: 1,
                    surahName: "Al-Fatihah",
                    surahNameArabic: "الفاتحة",
                    translatedNameEnglish: "The Opener",
                    versesCount: 7,
                    revelationPlace: .makkah,
                    resumePage: 1,
                    route: "/mushaf/1",
                    heightPt: 180,
                    borderRadiusPt: 20,
                    theme: theme,
                    meshPalette: mesh
                ),
                savedAdhkarHero: nil
            ),
            situational: HomeSituationalContextModel(
                dayPart: .morning,
                isFridayKahfWindow: time.localWeekday == 6,
                isBedtimeMulkWindow: time.localHour >= 21 || time.localHour < 4,
                surahOfTheDay: 1,
                situationalSurah: nil,
                adhkarClockWindow: .morning,
                adhkarWidgetPeriod: .morning,
                situationalAdhkarSuperId: "morning-adhkar",
                bayaanNowMode: .listening,
                bayaanNowRelevance: 0.5,
                situationalPicks: [],
                situationalAdhkarOrder: [],
                situationalPlaylistOrder: [],
                situationalReciters: []
            ),
            continueReading: nil,
            recentActivity: [],
            pinnedItems: [],
            shelves: HomeShelfKindModel.allCases.enumerated().map { idx, kind in
                HomeRichShelfModel(
                    order: UInt8(idx),
                    id: kind.rawValue,
                    kind: kind,
                    titleI18nKey: "home.\(kind.rawValue)",
                    titleEn: kind.rawValue,
                    variant: .default,
                    enabled: true,
                    isVisible: false,
                    headerAction: nil,
                    cardMetricsPhone: HomeShelfCardMetricsModel(widthPt: 140, heightPt: 140, borderRadiusPt: 12),
                    showAdhkarSessionTile: false,
                    reciters: [],
                    userPlaylists: [],
                    adhkarCategories: [],
                    rewayat: [],
                    listeningHistory: []
                )
            }
        )
    }

    public func pickRandomRecitations(count: UInt32, seed: Int64) throws -> [RandomRecitationPickModel] { [] }

    public func computeIpadShelfLayout(paneWidth: Double) -> IpadShelfLayoutModel {
        IpadShelfLayoutModel(numColumns: 4, cardWidth: 160, avatarWidth: 120, leadingPadding: 24, gap: 16)
    }

    public func resolveHomeCardOptions(_ input: HomeCardOptionsInputModel) -> HomeCardOptionsPlanModel {
        HomeCardOptionsPlanModel(
            title: input.surahName ?? input.reciterName,
            subtitle: input.reciterName,
            isUpload: input.userRecitationId != nil,
            canAddToQueue: input.surahId != nil,
            canUseReciter: true,
            canUseRecitation: input.surahId != nil,
            canShare: true,
            actions: []
        )
    }

    public func pickHeroTheme(sessionSeed: Int64) -> HeroColorThemeModel {
        HeroColorThemeModel(
            key: "emerald",
            bgStart: "#0B2C28",
            bgEnd: "#071E1B",
            bgLightStart: "#E8F5F1",
            bgLightEnd: "#D4ECE5",
            accent: "#10B981",
            accentLight: "#34D399",
            accentDim: "#065F46",
            accentDark: "#047857"
        )
    }

    public func meshPaletteForSurah(_ surahId: UInt16) -> SurahMeshPaletteModel {
        SurahMeshPaletteModel(index: 0, name: "emerald", colors: ["#064E3B", "#047857", "#10B981", "#34D399"])
    }

    public func meshPaletteForKey(_ key: String) -> SurahMeshPaletteModel {
        meshPaletteForSurah(1)
    }

    public func formatRemainingTime(remainingSeconds: Double, effectiveDurationSeconds: Double) -> String {
        "\(Int(remainingSeconds / 60))m left"
    }

    public func loadAdhkarJsonVerifiedV9(_ json: String) throws -> UInt32 { 0 }

    public func adhkarIsVerifiedV9() throws -> Bool { false }

    public func adhkarBentoInterleaved(section: SuperCategorySectionModel) throws -> [AdhkarSuperCategoryModel] { [] }

    public func adhkarIllustrationForSuperCategory(_ superId: String) -> AdhkarIllustrationSetModel? { nil }

    public func adhkarAllIllustrations() -> [AdhkarIllustrationSetModel] { [] }

    public func resolveAdhkarAudioDetailed(superId: String?, dhikrId: String) throws -> ResolvedAdhkarAudioModel? { nil }

    public func auditAdhkarBundledAudio() throws -> AdhkarAudioAuditModel {
        AdhkarAudioAuditModel(
            totalBundledMp3s: 425,
            regularMp3s: 406,
            eveningMp3s: 19,
            activeEveningOverrides: 13,
            eveningVariantRowMp3s: 6,
            referencedUniqueMp3s: 0,
            dhikrWithMissingAudioFile: [],
            unbundledReferencedFiles: [],
            unreferencedBundledFiles: []
        )
    }

    public func adhkarQuranPassagesForDhikr(_ dhikrId: String) throws -> AdhkarQuranPassagesModel? { nil }

    public func adhkarResolvedQuranPassages(dhikrId: String) throws -> ResolvedAdhkarQuranPassagesModel? { nil }

    public func adhkarJoinQuranSpanText(_ span: AdhkarQuranSpanModel) throws -> String { "" }

    public func getAdhkarForSuperCategory(superId: String) throws -> SuperCategoryAdhkarModel {
        let items = dhikrItems(categoryId: superId)
        let sc = AdhkarSuperCategoryModel(
            id: superId,
            title: superId,
            arabicTitle: superId,
            color: "#10B981",
            heightMultiplier: 1,
            column: .left,
            sortOrder: 0,
            section: .main,
            categoryIds: [superId],
            dhikrIds: nil,
            audioOverrides: [:],
            itemCount: UInt32(items.count)
        )
        return SuperCategoryAdhkarModel(
            superCategory: sc,
            categoryGroups: [
                AdhkarCategoryGroupModel(
                    categoryId: superId,
                    categoryTitle: superId,
                    shortTitle: superId,
                    adhkar: items
                ),
            ],
            totalItems: UInt32(items.count),
            skipSubcategoryScreen: true
        )
    }

    public func getAdhkarByIds(_ ids: [String]) throws -> [DhikrItem] { [] }

    public func adhkarShortenCategoryTitle(_ title: String) -> String { title }

    public func adhkarCountKey(dhikrId: String, superCategoryId: String?) throws -> String {
        if let sid = superCategoryId, sid == "morning-adhkar" || sid == "evening-adhkar" {
            return "\(sid):\(dhikrId)"
        }
        return dhikrId
    }

    public func resetTasbih(dhikrId: String, superCategoryId: String?, dateYmd: String, nowMs: Int64) throws {}

    public func resetAdhkarProgress(dhikrKey: String, time: LocalTimeContext) throws {}

    public func removeListeningHistoryEntry(id: String) throws -> Bool { false }

    public func adhkarRestoreSession(
        _ session: AdhkarPlaybackSessionModel,
        tzOffsetSeconds: Int32,
        nowMs: Int64
    ) throws -> AdhkarPlaybackSessionModel? {
        AdhkarPlaybackSessionModel(
            listId: session.listId,
            listTitle: session.listTitle,
            items: session.items,
            index: session.index,
            mode: session.mode,
            loopSingle: session.loopSingle,
            status: .paused,
            error: false,
            trackToken: session.trackToken,
            positionSec: session.positionSec,
            durationSec: session.durationSec,
            lastActiveAtMs: session.lastActiveAtMs
        )
    }

    public func adhkarSegmentTranslation(_ translation: String) -> [AdhkarTranslationSegmentModel] {
        translation.isEmpty ? [] : [AdhkarTranslationSegmentModel(kind: .dhikr, text: translation)]
    }

    public func adhkarTranslationCopyText(_ translation: String) -> String { translation }

    public func adhkarCardLabel(arabic: String, translation: String?) -> String {
        if let translation, !translation.isEmpty {
            return "\(arabic). \(translation)"
        }
        return arabic
    }

    public func adhkarParseArabicSegments(
        arabic: String,
        quranRanges: [AdhkarTextRangeModel]
    ) -> [AdhkarArabicSegmentModel] {
        [AdhkarArabicSegmentModel(kind: .dhikr, text: arabic, quranIndex: nil)]
    }

    public func adhkarCopyText(_ arabic: String) -> String { arabic }

    public func adhkarPreviewText(_ arabic: String) -> String { arabic }

    public func adhkarBuildPlayAllQueueForSuperCategory(_ superId: String) throws -> AdhkarPlayAllQueueModel {
        AdhkarPlayAllQueueModel(
            listId: superId,
            listTitle: superId,
            listArabicTitle: nil,
            items: [],
            playableCount: 0,
            firstPlayableIndex: nil
        )
    }

    public func adhkarBuildPlayAllQueueForTimeWindow(time: LocalTimeContext) throws -> AdhkarPlayAllQueueModel {
        try adhkarBuildPlayAllQueueForSuperCategory("morning-adhkar")
    }

    public func adhkarBuildPlayAllQueueForSaved() throws -> AdhkarPlayAllQueueModel {
        try adhkarBuildPlayAllQueueForSuperCategory("saved")
    }

    public func adhkarWidgetPeriod(time: LocalTimeContext) throws -> AdhkarTimeWindowKind { .morning }

    public func adhkarPeriodSpec(_ period: AdhkarTimeWindowKind) -> AdhkarPeriodSpecModel {
        AdhkarPeriodSpecModel(
            period: period,
            superCategoryId: period == .morning ? "morning-adhkar" : "evening-adhkar",
            title: period == .morning ? "Morning Adhkar" : "Evening Adhkar",
            arabicTitle: period == .morning ? "أذكار الصباح" : "أذكار المساء",
            featuredDhikrIds: []
        )
    }

    public func adhkarNextWindowBoundaryMs(time: LocalTimeContext) throws -> Int64 { time.nowUnixMs + 3_600_000 }

    public func adhkarIsSessionExpired(
        listId: String,
        lastActiveAtMs: Int64,
        tzOffsetSeconds: Int32,
        nowMs: Int64
    ) -> Bool { false }

    public func adhkarPlayAllButtonState(
        session: AdhkarPlaybackSessionModel?,
        listId: String
    ) -> PlayAllButtonStateModel { .idle }

    public func adhkarReduceSession(
        state: AdhkarPlaybackSessionModel?,
        event: AdhkarSessionEventModel,
        nowMs: Int64
    ) -> AdhkarPlaybackSessionModel? { state }

    public func listRecentReads() throws -> [RecentReadModel] { [] }

    public func updateActiveRead(surahId: UInt16, page: UInt16, nowMs: Int64) throws -> [RecentReadModel] { [] }

    public func startRecentRead(surahId: UInt16, page: UInt16, nowMs: Int64) throws -> [RecentReadModel] { [] }

    public func resumeRecentRead(index: UInt32, nowMs: Int64) throws -> [RecentReadModel] { [] }

    public func clearRecentReads() throws {}
}
#endif
