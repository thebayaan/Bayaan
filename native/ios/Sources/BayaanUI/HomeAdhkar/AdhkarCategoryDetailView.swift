import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Category Detail View (All 134 Sub-Categories, 2-Up iPad Rows, Play-All & Jump Pill)

extension ToolbarItemPlacement {
    static var adhkarTrailing: ToolbarItemPlacement {
        #if os(iOS)
        return .topBarTrailing
        #else
        return .automatic
        #endif
    }
}

public struct AdhkarCategoryDetailView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(BayaanAnalyticsPolicyCoordinator.self) private var analytics: BayaanAnalyticsPolicyCoordinator?

    public let superCategory: AdhkarSuperCategoryModel
    public let initialDhikrId: String?
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var coordinator: AdhkarPlaybackCoordinator
    @Bindable public var settings: AdhkarLayoutSettingsStore
    /// `nil` uses the width of the pane for the breakpoints.
    public let windowWidth: CGFloat?
    public let isTabletShell: Bool
    /// `false` scrolls the list to `initialDhikrId` instead of opening the reader on it.
    public let openReader: Bool

    private struct CategorySectionGroup: Identifiable {
        let id: String
        let title: String
        let items: [(globalIndex: Int, localIndex: Int, dhikr: DhikrItem)]
    }

    @State private var superCategoryModel: SuperCategoryAdhkarModel?
    @State private var items: [DhikrItem] = []
    @State private var hasLoadedItems = false
    @State private var readerStart: DhikrReaderStart?
    @State private var visibleDhikrIds: Set<String> = []
    /// The last cards that were visible. A card taller than the screen leaves `visibleDhikrIds` empty.
    @State private var headerDhikrIds: Set<String> = []
    @State private var hasAutoOpenedInitialDhikr = false
    @State private var focusedDhikrId: String?

    public init(
        superCategory: AdhkarSuperCategoryModel,
        initialDhikrId: String? = nil,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        coordinator: AdhkarPlaybackCoordinator = .shared,
        settings: AdhkarLayoutSettingsStore = .shared,
        windowWidth: CGFloat? = nil,
        isTabletShell: Bool = false,
        openReader: Bool = true
    ) {
        self.windowWidth = windowWidth
        self.isTabletShell = isTabletShell
        self.openReader = openReader
        self.superCategory = superCategory
        self.initialDhikrId = initialDhikrId
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.coordinator = coordinator
        self.settings = settings
    }

    private var displayTitle: String {
        AdhkarMetadataLookup.superCategoryDisplayTitle(superCategory, language: language)
    }

    /// Reconstructs exact sub-category sections directly from Rust `getAdhkarForSuperCategory`.
    private var groupedSections: [CategorySectionGroup] {
        if let model = superCategoryModel, !model.categoryGroups.isEmpty {
            var offset = 0
            return model.categoryGroups.enumerated().map { idx, group in
                let mapped: [(globalIndex: Int, localIndex: Int, dhikr: DhikrItem)] = group.adhkar.enumerated().map { localIdx, dhikr in
                    let entry = (globalIndex: offset, localIndex: localIdx, dhikr: dhikr)
                    offset += 1
                    return entry
                }
                return CategorySectionGroup(
                    id: "\(group.categoryId)-\(idx)",
                    title: AdhkarLocalizedShortTitle.localizedTitle(
                        rawTitle: group.categoryTitle,
                        shortTitle: group.shortTitle.isEmpty
                            ? engine.adhkarShortenCategoryTitle(group.categoryTitle)
                            : group.shortTitle,
                        engine: engine
                    ),
                    items: mapped
                )
            }
        }
        return [
            CategorySectionGroup(
                id: superCategory.id,
                title: displayTitle,
                items: items.enumerated().map { (globalIndex: $0.offset, localIndex: $0.offset, dhikr: $0.element) }
            ),
        ]
    }

    private var isMultiCategory: Bool {
        groupedSections.count > 1
    }

    private var activeVisibleSubcategorySubtitle: String? {
        guard isMultiCategory else { return nil }
        for section in groupedSections {
            if section.items.contains(where: { headerDhikrIds.contains($0.dhikr.id) }) {
                return section.title
            }
        }
        return groupedSections.first?.title
    }

    private var jumpTargetInfo: (dhikrId: String, direction: AdhkarJumpDirection, isPlaying: Bool)? {
        guard let session = coordinator.session,
              session.listId == superCategory.id,
              let current = coordinator.currentItem,
              let playingIdx = items.firstIndex(where: { $0.id == current.dhikrId })
        else {
            return nil
        }
        let visibleIndices = items.enumerated().compactMap { visibleDhikrIds.contains($0.element.id) ? $0.offset : nil }
        guard let direction = AdhkarListRows.jumpDirection(visible: visibleIndices, target: playingIdx) else {
            return nil
        }
        return (current.dhikrId, direction, session.status == .playing)
    }

    public var body: some View {
        GeometryReader { proxy in
            let layout = AdhkarPaneLayout(
                paneWidth: proxy.size.width,
                windowWidth: windowWidth,
                isTabletShell: isTabletShell
            )
            let isTwoColumn = layout.isTwoColumn
            let horizontalInset: CGFloat = layout.isTablet ? layout.margin : BayaanScale.ms(16)

            ScrollViewReader { scrollProxy in
                ZStack(alignment: .top) {
                    if hasLoadedItems, items.isEmpty {
                        AdhkarNoneFoundView(engine: engine)
                    }

                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
                            if isMultiCategory {
                                ForEach(groupedSections) { section in
                                    AdhkarCategorySectionHeaderView(title: section.title)
                                    dhikrItemsBlock(section.items, isTwoColumn: isTwoColumn, gap: layout.gap)
                                }
                            } else {
                                let indexed = items.enumerated().map { (globalIndex: $0.offset, localIndex: $0.offset, dhikr: $0.element) }
                                dhikrItemsBlock(indexed, isTwoColumn: isTwoColumn, gap: layout.gap)
                            }

                            Spacer(minLength: 108)
                        }
                        .padding(.top, isTwoColumn ? 12 : BayaanScale.ms(8))
                        .padding(.horizontal, horizontalInset)
                        .frame(maxWidth: isTwoColumn ? .infinity : 720)
                        .frame(maxWidth: .infinity)
                    }
                    .task(id: focusedDhikrId) {
                        await scrollToFocusedDhikr(scrollProxy, isTwoColumn: isTwoColumn)
                    }

                    if let jump = jumpTargetInfo {
                        AdhkarJumpPillView(direction: jump.direction, isPlaying: jump.isPlaying, engine: engine) {
                            guard let target = scrollTarget(for: jump.dhikrId, isTwoColumn: isTwoColumn) else { return }
                            withAnimation(.easeInOut(duration: 0.30)) {
                                scrollProxy.scrollTo(target, anchor: .top)
                            }
                        }
                        .padding(.top, BayaanScale.ms(8))
                    }
                }
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(displayTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: BayaanScale.ms(1)) {
                    Text(displayTitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                    if let sub = activeVisibleSubcategorySubtitle {
                        Text(sub)
                            .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            ToolbarItem(placement: .adhkarTrailing) {
                Button {
                    let url = engine.shareAdhkarUrl(superId: superCategory.id)
                    BayaanAnalytics.track(.shareCreated(url: url))
                    BayaanSystemSharePresenter.present(items: [URL(string: url) ?? url])
                } label: {
                    BayaanExtendedIconView(.featherShare, size: BayaanScale.ms(20), color: theme.text)
                }
                .accessibilityLabel(
                    "\(AdhkarMetadataLookup.t(engine, "common:actions.share", fallback: language == .ar ? "مشاركة" : "Share")) \(displayTitle)"
                )
                .accessibilityIdentifier("adhkar_category_share_button")
            }
            ToolbarItem(placement: .adhkarTrailing) {
                playAllButton
                    .padding(.trailing, BayaanScale.ms(6))
            }
        }
        .navigationDestination(item: $readerStart) { start in
            DhikrReaderPagerScreen(
                listId: superCategory.id,
                listTitle: displayTitle,
                superCategory: superCategory,
                // In the update that pushes the reader, this closure can still see the empty list of before.
                items: items.isEmpty ? start.items : items,
                initialIndex: start.index,
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                settings: settings,
                coordinator: coordinator
            )
        }
        .onAppear {
            settings.hydrate(engine: engine, language: language)
            coordinator.hydrateIfNeeded(engine: engine)
            if items.isEmpty {
                if let model = try? engine.getAdhkarForSuperCategory(superId: superCategory.id),
                   !model.categoryGroups.isEmpty
                {
                    superCategoryModel = model
                    items = model.categoryGroups.flatMap(\.adhkar)
                } else {
                    items = engine.dhikrItems(categoryId: superCategory.id)
                }
                hasLoadedItems = true
                if !items.isEmpty {
                    analytics?.captureAdhkar(
                        .listOpened(superCategoryId: superCategory.id, title: superCategory.title)
                    )
                }
            }
        }
        // After the update that shows the list: pushed together with it, the reader would be made from the
        // empty list of before and stay on its first page.
        .onChange(of: items.isEmpty, initial: true) { _, _ in
            openInitialDhikr()
        }
        .onChange(of: language) { _, next in
            settings.applyLanguage(next)
        }
        .onChange(of: player.currentPlaybackStatus) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
        .onChange(of: player.activeChannel) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("adhkar_category_detail_\(superCategory.id)")
    }

    private func openInitialDhikr() {
        guard !hasAutoOpenedInitialDhikr,
              let targetId = initialDhikrId,
              let idx = items.firstIndex(where: { $0.id == targetId })
        else { return }
        hasAutoOpenedInitialDhikr = true
        if openReader {
            readerStart = DhikrReaderStart(index: idx, items: items)
        } else if idx > 0 {
            focusedDhikrId = targetId
        }
    }

    private var playAllButton: some View {
        let state = coordinator.playAllButtonState(listId: superCategory.id, engine: engine)
        return AdhkarPlayAllButtonView(state: state, engine: engine) {
            coordinator.pressPlayAll(listId: superCategory.id, engine: engine, player: player)
            if state == .idle,
               let firstPlayableId = coordinator.currentItem?.dhikrId,
               let idx = items.firstIndex(where: { $0.id == firstPlayableId })
            {
                readerStart = DhikrReaderStart(index: idx, items: items)
            }
        }
        .disabled(items.isEmpty)
    }

    private func scrollTarget(for dhikrId: String, isTwoColumn: Bool) -> String? {
        AdhkarListRows.scrollTarget(dhikrId: dhikrId, sections: groupedSections.map { $0.items.map(\.dhikr.id) }, isTwoColumn: isTwoColumn)
    }

    /// Puts the dhikr of a `?dhikr=` link at the top of the list.
    private func scrollToFocusedDhikr(_ proxy: ScrollViewProxy, isTwoColumn: Bool) async {
        guard let dhikrId = focusedDhikrId,
              let target = scrollTarget(for: dhikrId, isTwoColumn: isTwoColumn)
        else { return }
        // The rows exist after this update. The second pass corrects the first, which used
        // estimated heights for the rows above.
        await Task.yield()
        proxy.scrollTo(target, anchor: .top)
        try? await Task.sleep(for: .milliseconds(100))
        guard !Task.isCancelled else { return }
        proxy.scrollTo(target, anchor: .top)
        focusedDhikrId = nil
    }

    private func setCardVisible(_ dhikrId: String, _ visible: Bool) {
        guard visibleDhikrIds.contains(dhikrId) != visible else { return }
        if visible {
            visibleDhikrIds.insert(dhikrId)
        } else {
            visibleDhikrIds.remove(dhikrId)
        }
        if !visibleDhikrIds.isEmpty {
            headerDhikrIds = visibleDhikrIds
        }
    }

    @ViewBuilder
    private func dhikrItemsBlock(
        _ indexedItems: [(globalIndex: Int, localIndex: Int, dhikr: DhikrItem)],
        isTwoColumn: Bool,
        gap: CGFloat
    ) -> some View {
        if isTwoColumn {
            let rows = AdhkarListRows.pairs(indexedItems) { $0.dhikr.id }
            LazyVStack(spacing: gap) {
                ForEach(rows) { row in
                    HStack(alignment: .top, spacing: gap) {
                        ForEach(row.entries, id: \.dhikr.id) { entry in
                            cardView(entry: entry, fillHeight: true)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        if row.entries.count == 1 {
                            Color.clear
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            LazyVStack(spacing: BayaanScale.ms(12)) {
                ForEach(indexedItems, id: \.dhikr.id) { entry in
                    cardView(entry: entry, fillHeight: false)
                }
            }
        }
    }

    private func cardView(
        entry: (globalIndex: Int, localIndex: Int, dhikr: DhikrItem),
        fillHeight: Bool
    ) -> some View {
        let dhikr = entry.dhikr
        return DhikrListItemCardView(
            dhikr: dhikr,
            indexNumber: entry.localIndex + 1,
            isCurrent: coordinator.isDhikrCurrent(listId: superCategory.id, dhikrId: dhikr.id),
            isPlaying: coordinator.isDhikrPlaying(listId: superCategory.id, dhikrId: dhikr.id),
            showTranslation: settings.showTranslation,
            fillHeight: fillHeight,
            quranStyle: settings.quranStyle,
            engine: engine
        ) {
            readerStart = DhikrReaderStart(index: entry.globalIndex, items: items)
        }
        .id(dhikr.id)
        .modifier(AdhkarCardVisibilityModifier { visible in
            setCardVisible(dhikr.id, visible)
        })
    }
}
