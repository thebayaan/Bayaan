import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiRecommendedContent {
    func toCoreModel() -> BayaanCoreModels.RecommendedContentModel {
        BayaanCoreModels.RecommendedContentModel(
            language: language.toCoreModel(),
            translationId: translationId,
            tafseerId: tafseerId,
            needsTranslation: needsTranslation,
            defaultActiveTranslations: defaultActiveTranslations,
            defaultActiveTafseer: defaultActiveTafseer
        )
    }
}

extension BayaanCoreModels.HomeShelfKindModel {
    func toFfi() -> BayaanFFI.FfiHomeShelfKind {
        switch self {
        case .continueListening: return .continueListening
        case .newToQuran: return .newToQuran
        case .favorites: return .favorites
        case .featured: return .featured
        case .adhkar: return .adhkar
        case .followAlong: return .followAlong
        case .playlists: return .playlists
        case .exclusives: return .exclusives
        case .tajweed: return .tajweed
        case .memorization: return .memorization
        case .rewayat: return .rewayat
        case .collection: return .collection
        }
    }
}

extension BayaanFFI.FfiHomeShelfKind {
    func toCoreModel() -> BayaanCoreModels.HomeShelfKindModel {
        switch self {
        case .continueListening: return .continueListening
        case .newToQuran: return .newToQuran
        case .favorites: return .favorites
        case .featured: return .featured
        case .adhkar: return .adhkar
        case .followAlong: return .followAlong
        case .playlists: return .playlists
        case .exclusives: return .exclusives
        case .tajweed: return .tajweed
        case .memorization: return .memorization
        case .rewayat: return .rewayat
        case .collection: return .collection
        }
    }
}

extension BayaanFFI.FfiHomeShelfVariant {
    func toCoreModel() -> BayaanCoreModels.HomeShelfVariantModel {
        switch self {
        case .recent: return .recent
        case .default: return .default
        case .circular: return .circular
        case .adhkarHorizontal: return .adhkarHorizontal
        case .playlist: return .playlist
        case .featured: return .featured
        case .rewayat: return .rewayat
        }
    }
}

extension BayaanCoreModels.HomePinnedKindModel {
    func toFfi() -> BayaanFFI.FfiHomePinnedKind {
        switch self {
        case .activeAdhkarSession: return .activeAdhkarSession
        case .readingBookmark: return .readingBookmark
        case .savedAdhkarCollection: return .savedAdhkarCollection
        case .custom: return .custom
        }
    }
}

extension BayaanFFI.FfiHomePinnedKind {
    func toCoreModel() -> BayaanCoreModels.HomePinnedKindModel {
        switch self {
        case .activeAdhkarSession: return .activeAdhkarSession
        case .readingBookmark: return .readingBookmark
        case .savedAdhkarCollection: return .savedAdhkarCollection
        case .custom: return .custom
        }
    }
}

extension BayaanCoreModels.HomeFeedOptionsModel {
    func toFfi() -> BayaanFFI.FfiHomeFeedOptions {
        BayaanFFI.FfiHomeFeedOptions(
            sessionSeed: sessionSeed,
            recitersViewOpenCount: recitersViewOpenCount,
            timestampsRegistryLoaded: timestampsRegistryLoaded,
            activeAdhkarSession: activeAdhkarSession.map {
                BayaanFFI.FfiActiveAdhkarSessionSummary(
                    listId: $0.listId,
                    listTitle: $0.listTitle,
                    dhikrId: $0.dhikrId,
                    currentIndex: $0.currentIndex,
                    totalItems: $0.totalItems,
                    isPlaying: $0.isPlaying
                )
            },
            isAudioPlaying: isAudioPlaying,
            rowConfig: rowConfig?.map {
                BayaanFFI.FfiHomeRowConfigEntry(kind: $0.kind.toFfi(), enabled: $0.enabled)
            },
            lastCompletedRecitation: lastCompletedRecitation.map {
                BayaanFFI.FfiLastCompletedRecitation(
                    reciterId: $0.reciterId,
                    rewayatId: $0.rewayatId,
                    surahId: $0.surahId,
                    availableSurahIds: $0.availableSurahIds
                )
            },
            customPinnedItems: customPinnedItems.map {
                BayaanFFI.FfiHomePinnedItem(
                    id: $0.id,
                    kind: $0.kind.toFfi(),
                    title: $0.title,
                    subtitle: $0.subtitle,
                    route: $0.route
                )
            },
            recentLimit: recentLimit
        )
    }
}

extension BayaanFFI.FfiHomeRichFeed {
    func toCoreModel() -> BayaanCoreModels.HomeRichFeedModel {
        let b = heroCards.browseAllHero
        let r = heroCards.randomRecitationHero
        let a = heroCards.allSurahsHero
        let cr = heroCards.continueReadingHero
        let sa = heroCards.savedAdhkarHero

        let heroBundle = BayaanCoreModels.HomeHeroBundleModel(
            sessionSeed: heroCards.sessionSeed,
            sharedTheme: heroCards.sharedTheme.toCoreModel(),
            browseAllHero: BayaanCoreModels.BrowseAllHeroCardModel(
                route: b.route,
                heightPt: b.heightPt,
                borderRadiusPt: b.borderRadiusPt,
                variantIndex: b.variantIndex,
                titleI18nKey: b.titleI18nKey,
                titleEn: b.titleEn,
                labelI18nKey: b.labelI18nKey,
                labelEn: b.labelEn,
                theme: b.theme.toCoreModel(),
                animatedColumnCount: b.animatedColumnCount
            ),
            randomRecitationHero: BayaanCoreModels.RandomRecitationHeroCardModel(
                heightPt: r.heightPt,
                borderRadiusPt: r.borderRadiusPt,
                paddingPt: r.paddingPt,
                backgroundDesign: r.backgroundDesign,
                darkBaseHex: r.darkBaseHex,
                lightBaseHex: r.lightBaseHex,
                variantIndex: r.variantIndex,
                labelEn: r.labelEn,
                subtitleEn: r.subtitleEn,
                picksCount: r.picksCount
            ),
            allSurahsHero: BayaanCoreModels.AllSurahsHeroCardModel(
                route: a.route,
                borderRadiusPt: a.borderRadiusPt,
                paddingPt: a.paddingPt,
                defaultSeedId: a.defaultSeedId,
                titleI18nKey: a.titleI18nKey,
                titleEn: a.titleEn,
                subtitleI18nKey: a.subtitleI18nKey,
                subtitleEn: a.subtitleEn,
                gradientColors: a.gradientColors
            ),
            continueReadingHero: BayaanCoreModels.ContinueReadingHeroCardModel(
                isContinueReading: cr.isContinueReading,
                headerLabel: cr.headerLabel,
                surahId: cr.surahId,
                surahName: cr.surahName,
                surahNameArabic: cr.surahNameArabic,
                translatedNameEnglish: cr.translatedNameEnglish,
                versesCount: cr.versesCount,
                revelationPlace: cr.revelationPlace == .makkah ? .makkah : .madinah,
                resumePage: cr.resumePage,
                route: cr.route,
                heightPt: cr.heightPt,
                borderRadiusPt: cr.borderRadiusPt,
                theme: cr.theme.toCoreModel(),
                meshPalette: cr.meshPalette.toCoreModel()
            ),
            savedAdhkarHero: sa.map {
                BayaanCoreModels.SavedAdhkarHeroCardModel(
                    savedCount: $0.savedCount,
                    titleEn: $0.titleEn,
                    subtitleEn: $0.subtitleEn,
                    route: $0.route,
                    heightPt: $0.heightPt,
                    borderRadiusPt: $0.borderRadiusPt,
                    theme: $0.theme.toCoreModel()
                )
            }
        )

        let dayPart: BayaanCoreModels.LocalDayPartModel
        switch situational.dayPart {
        case .morning: dayPart = .morning
        case .afternoon: dayPart = .afternoon
        case .evening: dayPart = .evening
        case .night: dayPart = .night
        }

        let nowMode: BayaanCoreModels.BayaanNowModeModel
        switch situational.bayaanNowMode {
        case .listening: nowMode = .listening
        case .morningAdhkar: nowMode = .morningAdhkar
        case .eveningAdhkar: nowMode = .eveningAdhkar
        case .bedtime: nowMode = .bedtime
        }

        let sitModel = BayaanCoreModels.HomeSituationalContextModel(
            dayPart: dayPart,
            isFridayKahfWindow: situational.isFridayKahfWindow,
            isBedtimeMulkWindow: situational.isBedtimeMulkWindow,
            surahOfTheDay: situational.surahOfTheDay,
            situationalSurah: situational.situationalSurah.map {
                BayaanCoreModels.SituationalSurahPromptModel(surah: $0.surah, reasonKey: $0.reasonKey)
            },
            adhkarClockWindow: situational.adhkarClockWindow.toCoreModel(),
            adhkarWidgetPeriod: situational.adhkarWidgetPeriod.toCoreModel(),
            situationalAdhkarSuperId: situational.situationalAdhkarSuperId,
            bayaanNowMode: nowMode,
            bayaanNowRelevance: situational.bayaanNowRelevance,
            situationalPicks: situational.situationalPicks.map { pick in
                let target: BayaanCoreModels.SituationalPickTargetModel
                switch pick.target {
                case let .surah(surahId, reciterId, rewayatId):
                    target = .surah(surahId: surahId, reciterId: reciterId, rewayatId: rewayatId)
                case let .systemPlaylist(playlistId, surahIds, color):
                    target = .systemPlaylist(playlistId: playlistId, surahIds: surahIds, color: color)
                }
                return BayaanCoreModels.SituationalPickModel(
                    id: pick.id,
                    title: pick.title,
                    subtitle: pick.subtitle,
                    priority: pick.priority,
                    target: target
                )
            },
            situationalAdhkarOrder: situational.situationalAdhkarOrder,
            situationalPlaylistOrder: situational.situationalPlaylistOrder.map {
                BayaanCoreModels.HomeSystemPlaylistModel(
                    id: $0.id,
                    title: $0.title,
                    subtitle: $0.subtitle,
                    description: $0.description,
                    backgroundColor: $0.backgroundColor,
                    surahIds: $0.surahIds
                )
            },
            situationalReciters: situational.situationalReciters.map { $0.toCoreModel() }
        )

        return BayaanCoreModels.HomeRichFeedModel(
            localYmd: localYmd,
            generatedAtMs: generatedAtMs,
            sessionSeed: sessionSeed,
            heroCards: heroBundle,
            situational: sitModel,
            continueReading: continueReading.map {
                BayaanCoreModels.ContinueReadingStateModel(
                    surahId: $0.surahId,
                    surahName: $0.surahName,
                    surahNameArabic: $0.surahNameArabic,
                    ayah: $0.ayah,
                    page: $0.page,
                    juz: $0.juz,
                    updatedAtMs: $0.updatedAtMs
                )
            },
            recentActivity: recentActivity.map {
                BayaanCoreModels.HomeRecentActivityItemModel(
                    entry: $0.entry.toCoreModel(),
                    remainingLabel: $0.remainingLabel,
                    progressFraction: $0.progressFraction
                )
            },
            pinnedItems: pinnedItems.map {
                BayaanCoreModels.HomePinnedItemModel(
                    id: $0.id,
                    kind: $0.kind.toCoreModel(),
                    title: $0.title,
                    subtitle: $0.subtitle,
                    route: $0.route
                )
            },
            shelves: shelves.map { s in
                BayaanCoreModels.HomeRichShelfModel(
                    order: s.order,
                    id: s.id,
                    kind: s.kind.toCoreModel(),
                    titleI18nKey: s.titleI18nKey,
                    titleEn: s.titleEn,
                    variant: s.variant.toCoreModel(),
                    enabled: s.enabled,
                    isVisible: s.isVisible,
                    headerAction: s.headerAction.map {
                        BayaanCoreModels.HomeShelfActionModel(
                            labelI18nKey: $0.labelI18nKey,
                            labelEn: $0.labelEn,
                            route: $0.route
                        )
                    },
                    cardMetricsPhone: BayaanCoreModels.HomeShelfCardMetricsModel(
                        widthPt: s.cardMetricsPhone.widthPt,
                        heightPt: s.cardMetricsPhone.heightPt,
                        borderRadiusPt: s.cardMetricsPhone.borderRadiusPt
                    ),
                    showAdhkarSessionTile: s.showAdhkarSessionTile,
                    reciters: s.reciters.map { $0.toCoreModel() },
                    userPlaylists: s.userPlaylists.map { $0.toCoreModel() },
                    adhkarCategories: s.adhkarCategories.map { $0.toCoreModel() },
                    rewayat: s.rewayat.map {
                        BayaanCoreModels.HomeRewayahCardModel(
                            slug: $0.slug,
                            displayName: $0.displayName,
                            canonicalName: $0.canonicalName,
                            teacher: $0.teacher,
                            student: $0.student,
                            mushafRewayah: $0.mushafRewayah?.toCoreModel(),
                            reciterCount: $0.reciterCount
                        )
                    },
                    listeningHistory: s.listeningHistory.map { $0.toCoreModel() }
                )
            }
        )
    }
}

extension BayaanCoreModels.HomeCardOptionsInputModel {
    func toFfi() -> BayaanFFI.FfiHomeCardOptionsInput {
        BayaanFFI.FfiHomeCardOptionsInput(
            reciterId: reciterId,
            reciterName: reciterName,
            surahId: surahId,
            surahName: surahName,
            rewayatId: rewayatId,
            userRecitationId: userRecitationId,
            uploadResolved: uploadResolved,
            uploadReciterId: uploadReciterId,
            uploadSurahId: uploadSurahId,
            isFavoriteReciter: isFavoriteReciter,
            isLoved: isLoved,
            variant: variant == .recent ? .recent : .reciter
        )
    }
}

extension BayaanFFI.FfiHomeCardOptionsPlan {
    func toCoreModel() -> BayaanCoreModels.HomeCardOptionsPlanModel {
        BayaanCoreModels.HomeCardOptionsPlanModel(
            title: title,
            subtitle: subtitle,
            isUpload: isUpload,
            canAddToQueue: canAddToQueue,
            canUseReciter: canUseReciter,
            canUseRecitation: canUseRecitation,
            canShare: canShare,
            actions: actions.map { action in
                let actionId: BayaanCoreModels.HomeCardActionIdModel
                switch action.id {
                case .continue: actionId = .continue
                case .queue: actionId = .queue
                case .reciter: actionId = .reciter
                case .favorite: actionId = .favorite
                case .love: actionId = .love
                case .collection: actionId = .collection
                case .share: actionId = .share
                case .remove: actionId = .remove
                }
                return BayaanCoreModels.HomeCardActionModel(
                    id: actionId,
                    labelEn: action.labelEn,
                    sfSymbol: action.sfSymbol,
                    destructive: action.destructive
                )
            }
        )
    }
}
