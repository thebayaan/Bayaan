import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Saved Adhkar List View (`app/(tabs)/(a.home)/adhkar/saved/index.tsx` 1:1)

public struct SavedAdhkarListView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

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

    @State private var savedItems: [DhikrItem] = []
    @State private var readerStart: DhikrReaderStart?
    @State private var visibleDhikrIds: Set<String> = []
    @State private var hasAutoOpenedInitial = false
    @State private var focusedDhikrId: String?

    public init(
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
        self.initialDhikrId = initialDhikrId
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.coordinator = coordinator
        self.settings = settings
    }

    private var jumpTargetInfo: (dhikrId: String, direction: AdhkarJumpDirection, isPlaying: Bool)? {
        guard let session = coordinator.session,
              session.listId == "saved",
              let current = coordinator.currentItem,
              let playingIdx = savedItems.firstIndex(where: { $0.id == current.dhikrId })
        else {
            return nil
        }
        let visibleIndices = savedItems.enumerated().compactMap { visibleDhikrIds.contains($0.element.id) ? $0.offset : nil }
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
                    if savedItems.isEmpty {
                        VStack(spacing: BayaanScale.ms(12)) {
                            Image(systemName: "bookmark")
                                .font(.system(size: BayaanScale.ms(38), weight: .light))
                                .foregroundStyle(theme.textSecondary.opacity(0.65))
                            Text(AdhkarMetadataLookup.t(engine, "home:adhkar.noSavedYet", fallback: language == .ar ? "لا توجد أذكار محفوظة بعد" : "No saved adhkar yet"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(17), weight: .semibold, language: language))
                                .foregroundStyle(theme.text)
                            Text(AdhkarMetadataLookup.t(engine, "home:adhkar.noSavedHint", fallback: language == .ar ? "اضغط على أيقونة الحفظ في أي ذكر لحفظه هنا" : "Tap the bookmark icon on any dhikr to save it here"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .regular, language: language))
                                .foregroundStyle(theme.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, BayaanScale.ms(32))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView(showsIndicators: false) {
                            VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
                                let indexed = Array(savedItems.enumerated().map { ($0.offset, $0.element) })
                                if isTwoColumn {
                                    let rows = AdhkarListRows.pairs(indexed) { $0.1.id }
                                    LazyVStack(spacing: layout.gap) {
                                        ForEach(rows) { row in
                                            HStack(alignment: .top, spacing: layout.gap) {
                                                ForEach(row.entries, id: \.1.id) { entry in
                                                    savedCard(entry: entry, fillHeight: true)
                                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                                }
                                                if row.entries.count == 1 {
                                                    Color.clear.frame(maxWidth: .infinity)
                                                }
                                            }
                                            .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                } else {
                                    LazyVStack(spacing: BayaanScale.ms(12)) {
                                        ForEach(indexed, id: \.1.id) { entry in
                                            savedCard(entry: entry, fillHeight: false)
                                        }
                                    }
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
        .navigationTitle(AdhkarMetadataLookup.t(engine, "home:adhkar.saved", fallback: language == .ar ? "المحفوظة" : "Saved"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: BayaanScale.ms(2)) {
                    Text(AdhkarMetadataLookup.t(engine, "home:adhkar.saved", fallback: language == .ar ? "المحفوظة" : "Saved"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                    Text(
                        AdhkarMetadataLookup.tPlural(
                            engine,
                            "home:adhkar.count",
                            count: Int64(savedItems.count),
                            fallback: language == .ar
                                ? (savedItems.count == 1 ? "ذكر واحد" : (savedItems.count == 2 ? "ذكران" : "\(savedItems.count) أذكار"))
                                : "\(savedItems.count) adhkar"
                        )
                    )
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                }
            }
            ToolbarItem(placement: .adhkarTrailing) {
                playAllButton
                    .padding(.trailing, BayaanScale.ms(6))
            }
        }
        .navigationDestination(item: $readerStart) { start in
            DhikrReaderPagerScreen(
                listId: "saved",
                listTitle: AdhkarMetadataLookup.t(engine, "home:adhkar.saved", fallback: language == .ar ? "المحفوظة" : "Saved"),
                superCategory: nil,
                // In the update that pushes the reader, this closure can still see the empty list of before.
                items: start.shownItems(savedNow: savedItems, savedIds: collectionStore.savedAdhkarIds),
                initialIndex: start.index,
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                settings: settings,
                coordinator: coordinator,
                onSavedChanged: {
                    reloadSavedItems()
                }
            )
        }
        .onAppear {
            settings.hydrate(engine: engine, language: language)
            coordinator.hydrateIfNeeded(engine: engine)
            reloadSavedItems()
        }
        // After the update that shows the list: pushed together with it, the reader would be made from the
        // empty list of before and stay on its first page.
        .onChange(of: savedItems.isEmpty, initial: true) { _, _ in
            openInitialDhikr()
        }
        .onChange(of: language) { _, next in
            settings.applyLanguage(next)
        }
        .onChange(of: collectionStore.savedAdhkarIds) { _, _ in
            reloadSavedItems()
        }
        .onChange(of: player.currentPlaybackStatus) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
        .onChange(of: player.activeChannel) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("saved_adhkar_list")
    }

    private func openInitialDhikr() {
        guard !hasAutoOpenedInitial,
              let targetId = initialDhikrId,
              let idx = savedItems.firstIndex(where: { $0.id == targetId })
        else { return }
        hasAutoOpenedInitial = true
        if openReader {
            readerStart = DhikrReaderStart(index: idx, items: savedItems)
        } else if idx > 0 {
            focusedDhikrId = targetId
        }
    }

    private var playAllButton: some View {
        let state = coordinator.playAllButtonState(listId: "saved", engine: engine)
        return AdhkarPlayAllButtonView(state: state, engine: engine) {
            coordinator.pressPlayAll(listId: "saved", engine: engine, player: player)
            if state == .idle,
               let firstPlayableId = coordinator.currentItem?.dhikrId,
               let idx = savedItems.firstIndex(where: { $0.id == firstPlayableId })
            {
                readerStart = DhikrReaderStart(index: idx, items: savedItems)
            }
        }
        .disabled(savedItems.isEmpty)
    }

    private func scrollTarget(for dhikrId: String, isTwoColumn: Bool) -> String? {
        AdhkarListRows.scrollTarget(dhikrId: dhikrId, sections: [savedItems.map(\.id)], isTwoColumn: isTwoColumn)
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
    }

    private func savedCard(entry: (Int, DhikrItem), fillHeight: Bool) -> some View {
        let dhikr = entry.1
        return DhikrListItemCardView(
            dhikr: dhikr,
            indexNumber: entry.0 + 1,
            isCurrent: coordinator.isDhikrCurrent(listId: "saved", dhikrId: dhikr.id),
            isPlaying: coordinator.isDhikrPlaying(listId: "saved", dhikrId: dhikr.id),
            showTranslation: settings.showTranslation,
            fillHeight: fillHeight,
            quranStyle: settings.quranStyle,
            engine: engine
        ) {
            readerStart = DhikrReaderStart(index: entry.0, items: savedItems)
        }
        .id(dhikr.id)
        .modifier(AdhkarCardVisibilityModifier { visible in
            setCardVisible(dhikr.id, visible)
        })
    }

    private func reloadSavedItems() {
        let orderedIds = (try? engine.listFavoriteAdhkarIds()) ?? Array(collectionStore.savedAdhkarIds)
        guard !orderedIds.isEmpty else {
            savedItems = []
            return
        }
        savedItems = (try? engine.getAdhkarByIds(orderedIds)) ?? []
    }
}
