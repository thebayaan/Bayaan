import BayaanCoreModels
import Observation
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Complete Adhkar Experience (`components/AdhkarView.tsx` 1:1)

/// Production 1:1 Hisnul Muslim Adhkar Bento Hub & Navigation Container:
/// - Uniform **3:2 grid** on both iPhone (2-col) and iPad (responsive `minCardWidth: 160` + `48pt` label)
///   rendering all **58 pre-rendered paired dark/light PNG illustrations** across all **29 super-categories**
///   (13 Main + 16 Other from Rust `adhkarBentoInterleaved`).
/// - Floating `AdhkarSessionPlayerView` pill at top when a playback session is active.
/// - `SavedAdhkarHeroView` with `TasbihBeadsCanvas` (hidden when `savedCount == 0`).
/// - Category Detail (all 134 sub-categories), `DhikrReaderPagerScreen` (all 412 items, 425 bundled MP3s
///   with evening overrides via unified M4 player, 55 Digital Khatt Quran passages), `SavedAdhkarListView`,
///   `AdhkarLayoutSheetView`, `AdhkarCopyOptionsSheetView`, and exact concentric `TasbeehCounterView`.
public struct AdhkarView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    private enum AdhkarDestination: Hashable {
        case category(AdhkarSuperCategoryModel, initialDhikrId: String?)
        case saved(initialDhikrId: String?)
    }

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    public let initialCategoryId: String?
    public let initialDhikrId: String?
    public let openSavedInitially: Bool
    /// The app window, which is wider than this view beside the iPad sidebar. `nil` uses the pane.
    public let windowWidth: CGFloat?
    public let isTabletShell: Bool
    /// `false` scrolls the list to `initialDhikrId` instead of opening the reader on it.
    public let openReader: Bool
    @Bindable public var collectionStore: UserCollectionStore

    @State private var mainCategories: [AdhkarSuperCategoryModel] = []
    @State private var otherCategories: [AdhkarSuperCategoryModel] = []
    @State private var activeDestination: AdhkarDestination?
    @State private var coordinator = AdhkarPlaybackCoordinator.shared
    @State private var settings = AdhkarLayoutSettingsStore.shared

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        initialCategoryId: String? = nil,
        collectionStore: UserCollectionStore? = nil,
        initialDhikrId: String? = nil,
        openSavedInitially: Bool = false,
        windowWidth: CGFloat? = nil,
        isTabletShell: Bool = false,
        openReader: Bool = true
    ) {
        self.engine = engine
        self.player = player
        self.initialCategoryId = initialCategoryId
        self.initialDhikrId = initialDhikrId
        self.openSavedInitially = openSavedInitially
        self.windowWidth = windowWidth
        self.isTabletShell = isTabletShell
        self.openReader = openReader
        self.collectionStore = collectionStore ?? UserCollectionStore(engine: engine)
        // Hydrate synchronously from Rust so direct-entry deep links never flash the Bento Hub!
        let main = (try? engine.adhkarBentoInterleaved(section: .main)) ?? []
        let other = (try? engine.adhkarBentoInterleaved(section: .other)) ?? []
        self._mainCategories = State(initialValue: main)
        self._otherCategories = State(initialValue: other)
    }

    private var allCategories: [AdhkarSuperCategoryModel] {
        mainCategories + otherCategories
    }

    private var directInitialSuperCategory: AdhkarSuperCategoryModel? {
        guard let initialCategoryId, initialCategoryId != "saved" else { return nil }
        return allCategories.first { $0.id == initialCategoryId }
    }

    private var savedCount: Int {
        collectionStore.savedAdhkarIds.count
    }

    public var body: some View {
        Group {
            if openSavedInitially || initialCategoryId == "saved" {
                SavedAdhkarListView(
                    initialDhikrId: initialDhikrId,
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    coordinator: coordinator,
                    settings: settings,
                    windowWidth: windowWidth,
                    isTabletShell: isTabletShell,
                    openReader: openReader
                )
            } else if let directCategory = directInitialSuperCategory {
                AdhkarCategoryDetailView(
                    superCategory: directCategory,
                    initialDhikrId: initialDhikrId,
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    coordinator: coordinator,
                    settings: settings,
                    windowWidth: windowWidth,
                    isTabletShell: isTabletShell,
                    openReader: openReader
                )
            } else {
                bentoHubView
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationDestination(item: $activeDestination) { destination in
            switch destination {
            case let .category(superCat, dhikrId):
                AdhkarCategoryDetailView(
                    superCategory: superCat,
                    initialDhikrId: dhikrId,
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    coordinator: coordinator,
                    settings: settings,
                    windowWidth: windowWidth,
                    isTabletShell: isTabletShell
                )
            case let .saved(dhikrId):
                SavedAdhkarListView(
                    initialDhikrId: dhikrId,
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    coordinator: coordinator,
                    settings: settings,
                    windowWidth: windowWidth,
                    isTabletShell: isTabletShell
                )
            }
        }
        .onAppear {
            loadCatalogFromRust()
            settings.hydrate(engine: engine, language: language)
            coordinator.hydrateIfNeeded(engine: engine)
            coordinator.dropStaleSession(engine: engine, player: player)
            collectionStore.loadAdhkarDailySummary(at: .now())
        }
        .onChange(of: language) { _, newLang in
            settings.applyLanguage(newLang)
        }
        .onChange(of: player.currentPlaybackStatus) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
        .onChange(of: player.activeChannel) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
    }

    // MARK: - Bento Hub (`components/AdhkarView.tsx` 1:1)

    private var bentoHubView: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let layout = AdhkarPaneLayout(
                paneWidth: width,
                windowWidth: windowWidth,
                isTabletShell: isTabletShell
            )
            let isTablet = layout.isTablet
            let horizontalPadding: CGFloat = isTablet
                ? layout.margin
                : BayaanScale.s(width < 375 ? 12 : 16)
            let gridGap: CGFloat = isTablet ? layout.gap : BayaanScale.ms(8)

            let gridSpec: (columns: Int, itemWidth: CGFloat) = {
                if isTablet {
                    return HomeShelfSizing.computeGridLayout(
                        containerWidth: width,
                        minCardWidth: 160,
                        horizontalPadding: horizontalPadding,
                        gap: gridGap,
                        minColumns: 2
                    )
                } else {
                    let available = max(0, width - horizontalPadding * 2 - gridGap)
                    return (2, available / 2.0)
                }
            }()

            let cardWidth = max(80, gridSpec.itemWidth)
            // Exact uniform 3:2 grid:
            // - Phone: card height = cardWidth * (2 / 3) (total card footprint)
            // - iPad: image height = cardWidth * (2 / 3), plus 48pt 2-line label overhead
            let cardHeight: CGFloat = isTablet
                ? (cardWidth * (2.0 / 3.0) + AdhkarBentoCardView.tabletLabelOverhead)
                : (cardWidth * (2.0 / 3.0))

            let columns = Array(
                repeating: GridItem(.fixed(cardWidth), spacing: gridGap, alignment: .top),
                count: gridSpec.columns
            )

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // 1. Active Adhkar Session Player Pill
                    if let activeSession = coordinator.session {
                        AdhkarSessionPlayerView(
                            session: activeSession,
                            engine: engine,
                            onOpenSession: {
                                openActiveSession(activeSession)
                            },
                            onTogglePlayPause: {
                                coordinator.toggle(engine: engine, player: player)
                            },
                            onClose: {
                                coordinator.stop(engine: engine, player: player)
                            }
                        )
                        .padding(.horizontal, horizontalPadding)
                        .padding(.bottom, isTablet ? 16 : BayaanScale.ms(12))
                    }

                    // 2. Saved Adhkar Hero (hidden when savedCount == 0)
                    let count = savedCount
                    if count > 0 {
                        let heroTheme = engine.pickHeroTheme(sessionSeed: HomeSession.seed)
                        SavedAdhkarHeroView(
                            savedCount: count,
                            heroTheme: heroTheme,
                            formattedCount: engine.formatNumber(Int64(count)),
                            wide: isTablet,
                            engine: engine
                        ) {
                            activeDestination = .saved(initialDhikrId: nil)
                        }
                        .padding(.horizontal, horizontalPadding)
                        .padding(.bottom, isTablet ? 20 : BayaanScale.ms(14))
                    }

                    // 3. Main 13 Super-Categories (Uniform 3:2 Grid — No Section Header)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: gridGap) {
                        ForEach(mainCategories) { category in
                            AdhkarBentoCardView(
                                category: category,
                                engine: engine,
                                width: cardWidth,
                                height: cardHeight,
                                isTablet: isTablet
                            ) {
                                activeDestination = .category(category, initialDhikrId: nil)
                            }
                        }
                    }
                    .padding(.horizontal, horizontalPadding)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("adhkar_main_grid")

                    // 4. "Other" Section Header + Other 16 Super-Categories (Uniform 3:2 Grid)
                    if !otherCategories.isEmpty {
                        Text(AdhkarMetadataLookup.t(engine, "player:adhkar.otherSection", fallback: "Other"))
                            .font(BayaanFont.ui(
                                size: isTablet ? 22 : BayaanScale.ms(20),
                                weight: .bold,
                                language: language
                            ))
                            .foregroundStyle(theme.text)
                            .padding(.horizontal, horizontalPadding)
                            .padding(.top, isTablet ? 32 : BayaanScale.ms(16))
                            .padding(.bottom, isTablet ? 12 : BayaanScale.ms(16))
                            .accessibilityIdentifier("adhkar_other_section_header")

                        LazyVGrid(columns: columns, alignment: .leading, spacing: gridGap) {
                            ForEach(otherCategories) { category in
                                AdhkarBentoCardView(
                                    category: category,
                                    engine: engine,
                                    width: cardWidth,
                                    height: cardHeight,
                                    isTablet: isTablet
                                ) {
                                    activeDestination = .category(category, initialDhikrId: nil)
                                }
                            }
                        }
                        .padding(.horizontal, horizontalPadding)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("adhkar_other_grid")
                    }

                    Spacer(minLength: 112)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("adhkar_hub_scroll")
        }
        .navigationTitle(AdhkarMetadataLookup.t(engine, "common:terms.adhkar", fallback: "Adhkar"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(AdhkarMetadataLookup.t(engine, "common:terms.adhkar", fallback: "Adhkar"))
                    .font(BayaanFont.ui(size: 17, weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
            }
        }
    }

    // MARK: - Rust Catalog Loading & Session Navigation

    private func loadCatalogFromRust() {
        if let main = try? engine.adhkarBentoInterleaved(section: .main), !main.isEmpty {
            mainCategories = main
        }
        if let other = try? engine.adhkarBentoInterleaved(section: .other), !other.isEmpty {
            otherCategories = other
        }
    }

    private func openActiveSession(_ session: AdhkarPlaybackSessionModel) {
        let dhikrId = coordinator.currentItem?.dhikrId
        if session.listId == "saved" {
            activeDestination = .saved(initialDhikrId: dhikrId)
            return
        }
        if let match = allCategories.first(where: { $0.id == session.listId }) {
            activeDestination = .category(match, initialDhikrId: dhikrId)
        }
    }
}
