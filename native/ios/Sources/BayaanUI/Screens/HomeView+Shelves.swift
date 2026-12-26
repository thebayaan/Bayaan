import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

extension HomeView {
    // MARK: - 12 `branding.js` Shelf Renderer

    /// Applies the iPad device's `BayaanScale.ms` density scaling (`SHELF_PADDING = ms(16)`,
    /// `TABLET_SHELF_GAP = ms(12)` matching `RecitersView.tsx:100-123` & `gridLayout.ts:58-72`)
    /// on top of Rust's unscaled layout so iPad cards align to `0px` with shelf headers (`[M9-2V-R2-04]`).
    func scaledTabletShelfLayout(
        from base: IpadShelfLayoutModel,
        paneWidth: CGFloat
    ) -> IpadShelfLayoutModel {
        let leadingPad = Double(BayaanScale.ms(16))
        let gap = Double(BayaanScale.ms(12))
        let peek = 0.3
        let visibleWidth = max(0.0, Double(paneWidth) - leadingPad)

        let cardFit = Int(floor((visibleWidth - peek * 150.0) / (150.0 + gap)))
        let cardCols = max(2, cardFit)
        let cardWidth = max(0.0, (visibleWidth - gap * Double(cardCols)) / (Double(cardCols) + peek))

        let avatarFit = Int(floor((visibleWidth - peek * 96.0) / (96.0 + gap)))
        let avatarCols = max(2, avatarFit)
        let avatarWidth = max(0.0, (visibleWidth - gap * Double(avatarCols)) / (Double(avatarCols) + peek))

        return IpadShelfLayoutModel(
            numColumns: UInt32(cardCols),
            cardWidth: cardWidth > 0 ? cardWidth : base.cardWidth,
            avatarWidth: avatarWidth > 0 ? avatarWidth : base.avatarWidth,
            leadingPadding: leadingPad,
            gap: gap
        )
    }

    private func presentHomeCardOptions(_ request: HomeCardOptionsRequest) {
        if let sheetCoordinator {
            sheetCoordinator.present(
                .homeCardOptions(request: request) { action in
                    handleHomeCardAction(action, for: request)
                }
            )
        } else {
            cardOptionsRequest = request
        }
    }

    private func presentAdhkarSessionOptions(_ session: AdhkarPlaybackSessionModel) {
        if let sheetCoordinator {
            sheetCoordinator.present(
                .adhkarSessionOptions(session: session) {
                    coordinator.stop(engine: engine, player: player)
                    scheduleRefreshFeed()
                }
            )
        } else {
            showAdhkarSessionOptions = true
        }
    }

    func shouldDisplayShelf(_ shelf: HomeRichShelfModel) -> Bool {
        guard shelf.enabled else { return false }
        if shelf.kind == .continueListening {
            return (shelf.showAdhkarSessionTile && coordinator.session != nil) || !recentEntries.isEmpty
        }
        return shelf.isVisible
    }

    private static func arabicShelfTitleFallback(for kind: HomeShelfKindModel) -> String {
        switch kind {
        case .continueListening: return "متابعة الاستماع"
        case .newToQuran: return "جديد على القرآن؟ ابدأ من هنا"
        case .favorites: return "المفضلة"
        case .featured: return "قرّاء مميّزون"
        case .adhkar: return "الأذكار"
        case .followAlong: return "المتابعة مع التلاوة"
        case .playlists: return "قوائم التشغيل"
        case .exclusives: return "حصريات"
        case .tajweed: return "الأفضل للتجويد"
        case .memorization: return "الأفضل للحفظ"
        case .rewayat: return "استكشف حسب الرواية"
        case .collection: return "من مكتبتي"
        }
    }

    func localizedSurahNumber(_ number: UInt16) -> String {
        BayaanLocalizedText.tWith(
            engine,
            "common:labels.surahNumber",
            params: [TranslationParam(key: "number", value: engine.formatNumber(Int64(number)))],
            language: language,
            en: "Surah \(number)",
            ar: "سورة \(number)"
        )
    }

    func shelfSection(
        _ shelf: HomeRichShelfModel,
        isTablet: Bool,
        horizontalInset: CGFloat,
        tabletLayout: IpadShelfLayoutModel?
    ) -> some View {
        let shelfGap: CGFloat = isTablet
            ? CGFloat(tabletLayout?.gap ?? Double(BayaanScale.ms(12)))
            : BayaanScale.ms(8)
        let leadingPad: CGFloat = isTablet
            ? CGFloat(tabletLayout?.leadingPadding ?? Double(BayaanScale.ms(16)))
            : horizontalInset
        let shelfTitle = BayaanLocalizedText.t(
            engine,
            shelf.titleI18nKey,
            language: language,
            en: shelf.titleEn,
            ar: Self.arabicShelfTitleFallback(for: shelf.kind)
        )
        let clearActionLabel = BayaanLocalizedText.t(
            engine,
            shelf.headerAction?.labelI18nKey ?? "common:actions.clear",
            language: language,
            en: shelf.headerAction?.labelEn ?? "Clear",
            ar: "مسح"
        )
        let seeMoreActionLabel = BayaanLocalizedText.t(
            engine,
            shelf.headerAction?.labelI18nKey ?? "home:home.seeMore",
            language: language,
            en: shelf.headerAction?.labelEn ?? "See More",
            ar: "عرض المزيد"
        )

        return VStack(alignment: .leading, spacing: 0) {
            // Shelf Header
            HStack(alignment: .center, spacing: BayaanScale.ms(8)) {
                Text(shelfTitle)
                    .font(BayaanFont.ui(
                        size: isTablet ? 20 : BayaanScale.ms(18),
                        weight: .semibold,
                        language: language
                    ))
                    .foregroundStyle(theme.text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.78)
                    .layoutPriority(1)

                Spacer(minLength: BayaanScale.ms(8))

                if shelf.kind == .continueListening && !recentEntries.isEmpty {
                    Button {
                        clearRecentListening()
                    } label: {
                        Text(clearActionLabel)
                            .font(BayaanFont.ui(
                                size: BayaanScale.ms(13),
                                weight: .medium,
                                language: language
                            ))
                            .foregroundStyle(theme.textSecondary.opacity(0.5))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home_shelf_clear_recent")
                } else if shelf.kind == .adhkar {
                    Button {
                        onWillZoomFromSource?(nil)
                        onOpenAdhkar(nil)
                    } label: {
                        Text(seeMoreActionLabel)
                            .font(BayaanFont.ui(
                                size: BayaanScale.ms(13),
                                weight: .medium,
                                language: language
                            ))
                            .foregroundStyle(theme.textSecondary.opacity(0.5))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home_shelf_adhkar_see_more")
                }
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.bottom, BayaanScale.ms(16))

            // Horizontal Card Strip
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: shelfGap) {
                    shelfItemsContent(shelf, isTablet: isTablet, tabletLayout: tabletLayout)
                }
                .padding(.horizontal, leadingPad)
            }
        }
        .padding(.bottom, BayaanScale.ms(24))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_shelf_\(shelf.id)")
    }

    @ViewBuilder
    private func shelfItemsContent(
        _ shelf: HomeRichShelfModel,
        isTablet: Bool,
        tabletLayout: IpadShelfLayoutModel?
    ) -> some View {
        switch shelf.variant {
        case .recent:
            if shelf.showAdhkarSessionTile, let activeSession = coordinator.session {
                let sessionZoomID = "home-adhkar-session"
                AdhkarSessionCardView(
                    session: activeSession,
                    engine: engine,
                    isScreenActive: isOnScreen,
                    tabletLayout: tabletLayout,
                    zoomSourceID: sessionZoomID,
                    onOpenSession: {
                        onWillZoomFromSource?(sessionZoomID)
                        openAdhkarSession(activeSession)
                    },
                    onTogglePlayPause: {
                        coordinator.toggle(engine: engine, player: player)
                    },
                    onLongPress: isTablet ? nil : {
                        presentAdhkarSessionOptions(activeSession)
                    }
                )
                .modifier(HomeTabletContextMenuModifier(enabled: isTablet) {
                    Button(
                        BayaanLocalizedText.t(
                            engine,
                            "home:adhkar.stopSession",
                            language: language,
                            en: "Stop adhkar",
                            ar: "إنهاء الأذكار"
                        ),
                        role: .destructive
                    ) {
                        coordinator.stop(engine: engine, player: player)
                        scheduleRefreshFeed()
                    }
                })
            }

            ForEach(recentEntries) { entry in
                let reciter = recitersById[entry.reciterId]
                let surahTitle = entry.surahNumber.flatMap { surahNamesById[$0] } ?? localizedSurahNumber(entry.surahNumber ?? 1)
                let durSec = Double(entry.durationMs) / 1000.0
                let posSec = Double(entry.positionMs) / 1000.0
                let remSec = max(0, durSec - posSec)
                let remainingLabel = engine.formatRemainingTime(
                    remainingSeconds: remSec,
                    effectiveDurationSeconds: durSec
                )
                let progress = durSec > 0 ? min(1.0, max(0.0, posSec / durSec)) : 0.0
                let isLoaded = isHistoryEntryCurrent(entry)
                let isCurrent = isLoaded && player.isMainPlayerActive
                let isPlaying = isCurrent && player.isActivelyPlaying
                let recentZoomID: String? = !entry.isUserUpload ? "home-recent-\(entry.id)" : nil

                HomeRecentReciterCardView(
                    entry: entry,
                    reciter: reciter,
                    surahName: surahTitle,
                    remainingLabel: remainingLabel,
                    progressFraction: progress,
                    isCurrentTrack: isCurrent,
                    isPlaying: isPlaying,
                    isScreenActive: isOnScreen,
                    tabletLayout: tabletLayout,
                    engine: engine,
                    zoomSourceID: recentZoomID,
                    timeClock: isCurrent ? player.timeClock : nil,
                    onPress: {
                        if isCurrent {
                            player.dispatch(.togglePlayPause)
                        } else if isLoaded {
                            // Adhkar or Mushaf audio had paused it: its queue goes on, as from the mini player.
                            player.playMainPlayer()
                        } else {
                            resumeRecentEntry(entry, reciter: reciter)
                        }
                    },
                    onArtworkPress: !entry.isUserUpload ? {
                        onWillZoomFromSource?(recentZoomID)
                        if let reciter {
                            openCatalogReciter(reciter)
                        } else if let fresh = try? engine.reciter(id: entry.reciterId) {
                            openCatalogReciter(fresh)
                        } else {
                            onOpenReciter(HomeReciterSummary(
                                id: entry.reciterId,
                                name: HomeRecentCardText.reciterName(for: entry, reciter: nil, engine: engine, language: language)
                            ))
                        }
                    } : nil,
                    onLongPress: isTablet ? nil : {
                        presentHomeCardOptions(
                            makeOptionsRequest(forRecent: entry, reciter: reciter, surahTitle: surahTitle)
                        )
                    }
                )
                .modifier(HomeTabletContextMenuModifier(enabled: isTablet) {
                    contextMenuButtons(
                        for: makeOptionsRequest(forRecent: entry, reciter: reciter, surahTitle: surahTitle)
                    )
                })
            }

        case .default, .featured:
            let isFeatured = shelf.variant == .featured
            ForEach(shelf.reciters) { reciter in
                let zoomID = "home-reciter-\(shelf.id)-\(reciter.id)"
                HomeBrowseReciterCardView(
                    reciter: reciter,
                    isFeatured: isFeatured,
                    tabletLayout: tabletLayout,
                    engine: engine,
                    zoomSourceID: zoomID,
                    onPress: {
                        onWillZoomFromSource?(zoomID)
                        openCatalogReciter(reciter)
                    },
                    onLongPress: isTablet ? nil : {
                        presentHomeCardOptions(makeOptionsRequest(forReciter: reciter))
                    }
                )
                .modifier(HomeTabletContextMenuModifier(enabled: isTablet) {
                    contextMenuButtons(for: makeOptionsRequest(forReciter: reciter))
                })
            }

        case .circular:
            ForEach(shelf.reciters) { reciter in
                let zoomID = "home-reciter-\(shelf.id)-\(reciter.id)"
                HomeCircularReciterCardView(
                    reciter: reciter,
                    tabletLayout: tabletLayout,
                    engine: engine,
                    zoomSourceID: zoomID,
                    onPress: {
                        onWillZoomFromSource?(zoomID)
                        openCatalogReciter(reciter)
                    },
                    onLongPress: isTablet ? nil : {
                        presentHomeCardOptions(makeOptionsRequest(forReciter: reciter))
                    }
                )
                .modifier(HomeTabletContextMenuModifier(enabled: isTablet) {
                    contextMenuButtons(for: makeOptionsRequest(forReciter: reciter))
                })
            }

        case .adhkarHorizontal:
            let cardSize = HomeShelfSizing.cardSize(
                tabletLayout: tabletLayout,
                phoneWidth: BayaanScale.ms(140),
                phoneHeight: BayaanScale.ms(100)
            )
            ForEach(shelf.adhkarCategories) { category in
                let zoomID = "home-adhkar-\(category.id)"
                AdhkarBentoCardView(
                    category: category,
                    engine: engine,
                    width: cardSize.width,
                    height: cardSize.height,
                    isTablet: false
                ) {
                    onWillZoomFromSource?(zoomID)
                    onOpenAdhkar(category.id)
                }
                .bayaanZoomSource(id: zoomID, in: zoomNamespace, cornerRadius: BayaanScale.ms(5))
            }

        case .playlist:
            ForEach(shelf.userPlaylists) { playlist in
                let zoomID = "home-playlist-\(playlist.id)"
                HomePlaylistCardView(
                    playlist: playlist,
                    tabletLayout: tabletLayout,
                    engine: engine,
                    zoomSourceID: zoomID
                ) {
                    onWillZoomFromSource?(zoomID)
                    onOpenPlaylist(playlist.id)
                }
            }

        case .rewayat:
            ForEach(shelf.rewayat) { rewayah in
                let zoomID = "home-rewayah-\(rewayah.slug)"
                HomeRewayatCardView(
                    rewayah: rewayah,
                    tabletLayout: tabletLayout,
                    engine: engine,
                    zoomSourceID: zoomID
                ) {
                    onWillZoomFromSource?(zoomID)
                    onOpenRewayah(rewayah.canonicalName)
                }
            }
        }
    }

    @ViewBuilder
    private func contextMenuButtons(for request: HomeCardOptionsRequest) -> some View {
        let plan = HomeCardActionLocalization.resolvedPlan(for: request.input, engine: engine)
        ForEach(plan.actions) { action in
            Button(role: action.destructive ? .destructive : nil) {
                handleHomeCardAction(action.id, for: request)
            } label: {
                Label(
                    HomeCardActionLocalization.label(
                        for: action,
                        input: request.input,
                        engine: engine,
                        language: language
                    ),
                    systemImage: action.sfSymbol
                )
            }
        }
    }
}

private struct HomeTabletContextMenuModifier<MenuContent: View>: ViewModifier {
    let enabled: Bool
    @ViewBuilder let menuContent: () -> MenuContent

    func body(content: Content) -> some View {
        if enabled {
            content.contextMenu {
                menuContent()
            }
        } else {
            content
        }
    }
}
