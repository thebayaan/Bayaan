import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Catalogue Revision

private struct BayaanCatalogRevisionKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    /// Goes up when the reciter catalogue changes, when the bundled data is open, and once more on the first
    /// start when the bundled translations and tafseer are installed, so that what is on screen reloads.
    var bayaanCatalogRevision: Int {
        get { self[BayaanCatalogRevisionKey.self] }
        set { self[BayaanCatalogRevisionKey.self] = newValue }
    }
}

// MARK: - Browse All 224+ Reciters View (`develop-ref/components/browse/BrowseReciters.tsx` + `FilterModal.tsx` 1:1)

/// Exact 1:1 port of `BrowseReciters.tsx` + `FilterModal.tsx`:
/// - Powered 100% by Rust canonical Qira'at registry (`qiraatTeachers`, `qiraatStudentsForTeacher`,
///   `availableRewayatChips`, `resolveRewayatInput`, `browseReciters` with cooperative cancellation)
/// - Inline `"Search reciters..."` input bar + trailing `ms(44)×ms(44)` `sliders` filter button
/// - Canonical 10 Qira'at teacher order (`Nafi'`, `Ibn Kathir`, `Abu Amr`, `Ibn Amir`, `Asim`, ...)
/// - Exact `BrowseReciters.tsx:873-897` chip borders & active translucent fill
/// - FilterModal with Styles and available-only Rewayat chips; the list is always A-Z
public struct BrowseAllRecitersView: View {
    @Environment(\.bayaanTheme) var theme
    @Environment(\.bayaanLanguage) var language
    @Environment(\.bayaanCatalogRevision) private var catalogRevision
    @Environment(\.horizontalSizeClass) private var sizeClass

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let initialTitle: String
    public let onOpenSurahInMushaf: ((UInt16) -> Void)?
    public let surahId: UInt16?
    private let initialRewayatName: String?

    @State private var searchQuery: String = ""
    @State var selectedTeacherKey: String? = nil
    @State var selectedStudentName: String? = nil
    @State var activeRawRewayatName: String? = nil
    @State private var selectedStyles: Set<RecitationStyleKind> = []
    @State private var selectedRewayatChipKeys: Set<String> = []
    @State private var showFilterModal: Bool = false
    @State private var hasPickedReciter: Bool = false
    @State private var windowWidth: CGFloat = 0
    @FocusState var isSearchFocused: Bool

    @State var canonicalTeachers: [QiraatTeacherInfoModel] = []
    @State var availableStudentsForSelectedTeacher: [String] = []
    @State private var availableRewayatChips: [AvailableRewayatChipModel] = []
    @State private var displayedReciters: [CatalogReciter] = []
    @State private var hasLoadedReciters: Bool = false
    @State private var hasFailedToLoad: Bool = false
    @State private var searchTask: Task<Void, Never>?
    @State private var activeCancelToken: (any EngineCancellationToken)?

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        initialRewayah: RewayahId? = nil,
        initialRawRewayatName: String? = nil,
        initialTitle: String = "Browse All",
        onOpenSurahInMushaf: ((UInt16) -> Void)? = nil,
        surahId: UInt16? = nil
    ) {
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.initialTitle = initialTitle
        self.onOpenSurahInMushaf = onOpenSurahInMushaf
        self.surahId = surahId

        let seedRaw = initialRawRewayatName ?? initialRewayah?.rawValue
        self.initialRewayatName = seedRaw
        if let seedRaw, !seedRaw.isEmpty {
            if let entry = engine.resolveRewayatInput(rawOrSlug: seedRaw) {
                self._selectedTeacherKey = State(initialValue: entry.teacher)
                self._selectedStudentName = State(initialValue: entry.student)
                self._activeRawRewayatName = State(initialValue: nil)
            } else if let pair = engine.resolveRewayatTeacherStudent(rawName: seedRaw) {
                self._selectedTeacherKey = State(initialValue: pair.teacher)
                self._selectedStudentName = State(initialValue: pair.student)
                self._activeRawRewayatName = State(initialValue: nil)
            } else {
                self._activeRawRewayatName = State(initialValue: seedRaw)
            }
        }
    }

    /// Executes reciter filtering off `@MainActor` (`FFI_SPEC.md` §1.1 & §1.4).
    /// `DataPlaybackTests.swift` calls it too.
    internal static func fetchFilteredRecitersOffMain(
        engine: any BayaanEngineProtocol,
        query: String?,
        rewayahFilter: String?,
        styleFilter: RecitationStyleKind?,
        favoritesOnly: Bool,
        followAlongOnly: Bool
    ) async -> [CatalogReciter] {
        let worker = Task.detached(priority: .userInitiated) { () -> [CatalogReciter] in
            guard !Task.isCancelled else { return [] }
            var list = (try? engine.searchReciters(
                query: query,
                rewayahFilter: rewayahFilter,
                styleFilter: styleFilter,
                favoritesOnly: favoritesOnly
            )) ?? []
            if followAlongOnly {
                list = list.filter(\.hasFollowAlongTimestamps)
            }
            return list
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private struct CatalogLoadKey: Equatable {
        let language: LanguageCode
        let revision: Int
    }

    private var activeFilterCount: Int {
        selectedStyles.count + selectedRewayatChipKeys.count
    }

    private var hasAnyActiveFilter: Bool {
        selectedTeacherKey != nil
            || selectedStudentName != nil
            || activeRawRewayatName != nil
            || !selectedStyles.isEmpty
            || !selectedRewayatChipKeys.isEmpty
            || !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var selectedTeacherInfo: QiraatTeacherInfoModel? {
        guard let key = selectedTeacherKey else { return nil }
        return canonicalTeachers.first(where: { $0.key == key })
    }

    public var body: some View {
        let isTablet = BayaanScale.isTablet || sizeClass == .regular
        let layout = BrowseRecitersLayout(isTablet: isTablet, windowWidth: windowWidth)
        #if os(iOS)
        let usesFilterPanel = !isTablet
        #else
        let usesFilterPanel = false
        #endif

        VStack(alignment: .leading, spacing: 0) {
            // 1. Inline `"Search reciters..."` input bar + trailing `ms(44)×ms(44)` sliders button (`BrowseReciters.tsx:671-723`)
            inlineSearchAndFilterRow(layout: layout)

            // 2. Canonical 10-Qira'at Teacher -> Student horizontal chip strip (`BrowseReciters.tsx:867-897`)
            hierarchicalQiraatChipBar(layout: layout)

            // 3. Active filter count & Clear All (phone)
            if hasAnyActiveFilter && !isTablet {
                phoneCountAndClear
            }

            // 4. 3-Column Reciter Grid
            ScrollView(.vertical, showsIndicators: false) {
                results(layout: layout)
                    .padding(.bottom, 108)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .onGeometryChange(for: CGFloat.self) { geo in
            geo.size.width
        } action: { paneWidth in
            windowWidth = BrowseRecitersLayout.windowWidth(paneWidth: paneWidth)
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(screenTitle(isTablet: isTablet))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(isPresented: filterShown(when: !usesFilterPanel)) {
            filterSheet(isTablet: isTablet)
        }
        #if os(iOS)
        .fullScreenCover(isPresented: filterShown(when: usesFilterPanel)) {
            filterPanel
        }
        #endif
        .task(id: CatalogLoadKey(language: language, revision: catalogRevision)) {
            await loadCatalogMetadataAndReciters()
        }
        .onChange(of: searchQuery) { _, _ in
            recomputeFilteredReciters(debounced: true)
        }
        .onChange(of: selectedTeacherKey) { _, newTeacher in
            refreshStudentsForTeacher(newTeacher)
            recomputeFilteredReciters(debounced: false)
        }
        .onChange(of: selectedStudentName) { _, _ in
            recomputeFilteredReciters(debounced: false)
        }
        .onChange(of: activeRawRewayatName) { _, _ in
            recomputeFilteredReciters(debounced: false)
        }
        .onChange(of: selectedStyles) { _, _ in
            recomputeFilteredReciters(debounced: false)
        }
        .onChange(of: selectedRewayatChipKeys) { _, _ in
            recomputeFilteredReciters(debounced: false)
        }
        .onDisappear {
            activeCancelToken?.cancel()
            searchTask?.cancel()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browse_reciters_screen")
    }

    /// Whether one of the two ways to show the filter is up; `applies` picks the one of this device.
    private func filterShown(when applies: Bool) -> Binding<Bool> {
        Binding(get: { showFilterModal && applies }, set: { if !$0 { showFilterModal = false } })
    }

    private func filterSheet(isTablet: Bool) -> some View {
        BrowseRecitersFilterSheet(
            engine: engine,
            availableChips: availableRewayatChips,
            selectedStyles: $selectedStyles,
            selectedRewayatChipKeys: $selectedRewayatChipKeys,
            isTablet: isTablet,
            onApply: { recomputeFilteredReciters() }
        )
    }

    #if os(iOS)
    /// The phone's filter (`FilterModal.tsx`): a panel 82% of the window high that leaves the page above it
    /// as it is, without dimming. A tap there closes it.
    private var filterPanel: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { showFilterModal = false }
                    .accessibilityHidden(true)
                filterSheet(isTablet: false)
                    .frame(height: geo.size.height * 0.82)
                    .clipShape(
                        UnevenRoundedRectangle(
                            topLeadingRadius: BayaanScale.ms(20),
                            topTrailingRadius: BayaanScale.ms(20),
                            style: .continuous
                        )
                    )
            }
        }
        .ignoresSafeArea()
        .presentationBackground(.clear)
        .reportsWindowInsets()
    }
    #endif

    private func screenTitle(isTablet: Bool) -> String {
        if let surahId, let surah = try? engine.surah(number: surahId) {
            let name = M5Formatting.surahDisplayName(surah, language: language)
            return BayaanLocalizedText.tWith(
                engine,
                isTablet ? "home:browse.chooseReciterForSurah" : "home:browse.browseRecitersForSurah",
                params: [TranslationParam(key: "surah", value: name)],
                language: language,
                en: isTablet ? "Choose a reciter · \(name)" : "Browse Reciters - \(name)",
                ar: isTablet ? "اختر قارئًا · \(name)" : "تصفّح القرّاء - \(name)"
            )
        }
        return BrowseRecitersText.title(
            initialTitle: initialTitle,
            rewayatName: initialRewayatName,
            engine: engine,
            language: language
        )
    }

    private var phoneCountAndClear: some View {
        HStack {
            Text(
                BrowseRecitersText.recitersFound(
                    displayedReciters.count,
                    engine: engine,
                    language: language
                )
            )
            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
            .foregroundStyle(theme.textTertiary)

            Spacer()

            clearAllButton()
        }
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.vertical, BayaanScale.ms(4))
    }

    @ViewBuilder
    private func results(layout: BrowseRecitersLayout) -> some View {
        if !displayedReciters.isEmpty {
            reciterGrid(layout: layout)
        } else if hasFailedToLoad {
            loadFailure
                .padding(.vertical, 36)
        } else if !hasLoadedReciters {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
        } else {
            noReciters
                .padding(.vertical, 36)
        }
    }

    private func reciterGrid(layout: BrowseRecitersLayout) -> some View {
        let gridGap = layout.isTablet ? 14.0 : BayaanScale.ms(10)
        let cols: [GridItem] = layout.isTablet
            ? [GridItem(.adaptive(minimum: 156, maximum: 190), spacing: 12)]
            : [
                GridItem(.flexible(), spacing: gridGap),
                GridItem(.flexible(), spacing: gridGap),
                GridItem(.flexible(), spacing: gridGap),
            ]
        return LazyVGrid(columns: cols, spacing: gridGap) {
            ForEach(displayedReciters) { reciter in
                reciterCardCell(reciter, isTablet: layout.isTablet)
            }
        }
        .padding(.horizontal, layout.isTablet ? layout.tabletMargin : BayaanScale.ms(10))
        .padding(.top, BayaanScale.ms(8))
    }

    private var noReciters: some View {
        ContentUnavailableView {
            Label(
                BayaanLocalizedText.t(
                    engine,
                    "sheets:reciterPicker.empty",
                    language: language,
                    en: "No reciters found",
                    ar: "لم يُعثر على قرّاء"
                ),
                systemImage: "magnifyingglass"
            )
        } actions: {
            if hasAnyActiveFilter {
                clearAllButton(id: "browse_reciters_empty_clear_all")
            }
        }
    }

    private var loadFailure: some View {
        ContentUnavailableView {
            Label(
                BayaanLocalizedText.t(
                    engine,
                    "common:status.error",
                    language: language,
                    en: "Something went wrong",
                    ar: "حدث خطأ ما"
                ),
                systemImage: "exclamationmark.triangle"
            )
        } actions: {
            Button(
                BayaanLocalizedText.t(
                    engine,
                    "common:actions.retry",
                    language: language,
                    en: "Retry",
                    ar: "إعادة المحاولة"
                )
            ) {
                recomputeFilteredReciters()
            }
            .accessibilityIdentifier("browse_reciters_retry_button")
        }
    }

    // MARK: - Inline Search Input & Rounded-Square Filter Button (`BrowseReciters.tsx:671-723`)

    private func inlineSearchAndFilterRow(layout: BrowseRecitersLayout) -> some View {
        let isTablet = layout.isTablet
        let placeholder = BayaanLocalizedText.t(
            engine,
            "home:browse.searchReciters",
            language: language,
            en: "Search reciters...",
            ar: "ابحث عن قارئ…"
        )
        return HStack(alignment: isTablet ? .center : .top, spacing: isTablet ? 12 : BayaanScale.ms(8)) {
            HStack(spacing: 0) {
                M5FeatherIconView(
                    .search,
                    size: BayaanScale.ms(16),
                    color: theme.text.opacity(0.25)
                )
                .padding(.horizontal, BayaanScale.ms(8))

                TextField(
                    "",
                    text: $searchQuery,
                    prompt: Text(placeholder)
                        .foregroundStyle(theme.text.opacity(0.35))
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .medium, language: language))
                .foregroundStyle(theme.text)
                .submitLabel(.search)
                .focused($isSearchFocused)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .accessibilityIdentifier("browse_reciters_search_field")

                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        M5FeatherIconView(.x, size: BayaanScale.ms(16), color: theme.text.opacity(0.45))
                            .frame(width: BayaanScale.ms(24), height: BayaanScale.ms(24))
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, BayaanScale.ms(8))
                    .accessibilityLabel(language == .ar ? "مسح" : "Clear search")
                }
            }
            .padding(.horizontal, BayaanScale.ms(12) + 1)
            .frame(maxWidth: isTablet ? 480 : nil)
            .frame(height: BayaanScale.ms(40))
            .background(
                theme.text.opacity(0.04),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
            )
            .padding(.vertical, BayaanScale.ms(4))
            // The field takes its full width before the count spreads over what is left.
            .layoutPriority(isTablet ? 1 : 0)

            Button {
                isSearchFocused = false
                showFilterModal = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    BayaanExtendedIconView(
                        .featherSliders,
                        size: BayaanScale.ms(18),
                        color: theme.text.opacity(0.70)
                    )
                    if activeFilterCount > 0 {
                        Circle()
                            .fill(theme.readableAccent())
                            .frame(width: 7, height: 7)
                            .offset(x: 4, y: -4)
                    }
                }
                .frame(width: BayaanScale.ms(44), height: BayaanScale.ms(44))
                .background(
                    theme.text.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                BayaanLocalizedText.t(
                    engine,
                    "home:filters.title",
                    language: language,
                    en: "Filter Reciters",
                    ar: "تصفية القرّاء"
                )
            )
            .accessibilityIdentifier("browse_reciters_filter_button")

            if isTablet {
                tabletCountAndClear
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.horizontal, isTablet ? layout.tabletMargin : BayaanScale.ms(16))
        .padding(.vertical, BayaanScale.ms(6))
    }

    /// iPad: the count ends the search row, with Clear All beside it (`BrowseReciters.tsx` `tabletCount`).
    private var tabletCountAndClear: some View {
        HStack(spacing: 4) {
            if hasLoadedReciters {
                Text(reciterCountLabel)
                    .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("browse_reciters_count")
            }

            if hasAnyActiveFilter {
                clearAllButton()
                    .padding(.horizontal, BayaanScale.ms(8))
                    .padding(.vertical, BayaanScale.ms(4))
            }
        }
        .fixedSize()
    }

    private var reciterCountLabel: String {
        let count = displayedReciters.count
        return BayaanLocalizedText.tPlural(
            engine,
            "home:browse.reciterCount",
            count: Int64(count),
            language: language,
            en: count == 1 ? "1 reciter" : "\(count) reciters",
            ar: M5Formatting.recitersFoundLabel(count, engine: engine, language: .ar)
        )
    }

    private func clearAllButton(id: String = "browse_reciters_clear_all") -> some View {
        Button {
            clearAllFilters()
        } label: {
            Text(
                BayaanLocalizedText.t(
                    engine,
                    "home:browse.clearAll",
                    language: language,
                    en: "Clear All",
                    ar: "مسح الكل"
                )
            )
            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
            .foregroundStyle(theme.text)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func reciterCardCell(_ reciter: CatalogReciter, isTablet: Bool) -> some View {
        let cardContent = GeometryReader { geo in
            let w = max(60, geo.size.width)
            let h = isTablet ? (w + 52) : (w * 1.2)
            BrowseReciterCardView(
                reciter: reciter,
                width: w,
                height: h,
                showFollowAlong: false,
                theme: theme,
                language: language,
                engine: engine,
                isTabletSquare: isTablet,
                showPlayBadge: isTablet && surahId != nil
            )
        }
        .aspectRatio(isTablet ? 0.76 : (1.0 / 1.2), contentMode: .fit)

        if let pickSurahId = surahId {
            PickReciterButton(onPick: { playSurahForPickedReciter(reciter, surahId: pickSurahId) }) {
                cardContent
            }
            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.97))
            .accessibilityIdentifier("browse_reciter_card_\(reciter.id)")
        } else {
            let filteredRewayatId = matchingRewayatId(in: reciter.rewayat)
            NavigationLink {
                ReciterDetailView(
                    reciter: reciter,
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    onOpenSurahInMushaf: onOpenSurahInMushaf,
                    initialRewayatId: filteredRewayatId
                )
            } label: {
                cardContent
            }
            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.97))
            .simultaneousGesture(
                TapGesture().onEnded {
                    if let filteredRewayatId {
                        savePreferredRewayat(filteredRewayatId, for: reciter)
                    }
                }
            )
            .accessibilityIdentifier("browse_reciter_card_\(reciter.id)")
        }
    }

    private func matchingRewayatId(in streams: [CatalogRewayatStream]) -> String? {
        ReciterRewayahPick.matchingRewayatId(
            in: streams,
            teacher: selectedTeacherKey,
            student: selectedStudentName,
            engine: engine
        )
    }

    private func savePreferredRewayat(_ rewayatId: String, for reciter: CatalogReciter) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(
            key: ReciterRewayahPick.preferenceKeyPrefix + reciter.id,
            value: rewayatId,
            updatedAtMs: nowMs
        )
    }

    /// Whether the surah started, so that the screen can close.
    private func playSurahForPickedReciter(_ reciter: CatalogReciter, surahId: UInt16) -> Bool {
        // One pick plays once: a second tap can land while the screen is closing.
        guard !hasPickedReciter, let surah = try? engine.surah(number: surahId) else { return false }
        let filteredId = matchingRewayatId(
            in: ReciterRewayahPick.streams(reciter.rewayat, withSurah: surahId)
        )
        let savedId = try? engine.getPreference(key: ReciterRewayahPick.preferenceKeyPrefix + reciter.id)
        guard let rew = ReciterRewayahPick.stream(
            forSurah: surahId,
            in: reciter.rewayat,
            filteredId: filteredId,
            preferredId: savedId
        ) else { return false }
        hasPickedReciter = true
        if let filteredId {
            savePreferredRewayat(filteredId, for: reciter)
        }
        player.playSurah(
            surah,
            reciterId: reciter.id,
            reciterName: M5Formatting.reciterDisplayName(reciter, engine: engine, language: language),
            rewayahId: rew.id,
            audioBaseUrl: rew.serverUrl,
            rewayahSubtitle: rew.displayName
        )
        return true
    }

    private func clearAllFilters() {
        isSearchFocused = false
        searchQuery = ""
        selectedTeacherKey = nil
        selectedStudentName = nil
        activeRawRewayatName = nil
        selectedStyles.removeAll()
        selectedRewayatChipKeys.removeAll()
    }

    // MARK: - Rust-Backed Qira'at Metadata, Filtering & Cooperative Cancellable Search

    private func loadCatalogMetadataAndReciters() async {
        let eng = engine
        let teacherKey = selectedTeacherKey
        let loaded = await Task.detached(priority: .userInitiated) { () -> ([QiraatTeacherInfoModel], [AvailableRewayatChipModel], [String]) in
            let teachers = eng.qiraatTeachers()
            let chips = (try? eng.availableRewayatChips()) ?? []
            let students = teacherKey.flatMap { try? eng.qiraatStudentsForTeacher($0) } ?? []
            return (teachers, chips, students)
        }.value
        guard !Task.isCancelled else { return }
        canonicalTeachers = loaded.0
        availableRewayatChips = loaded.1
        availableStudentsForSelectedTeacher = loaded.2
        recomputeFilteredReciters(debounced: false)
    }

    private func refreshStudentsForTeacher(_ teacher: String?) {
        guard let teacher else {
            availableStudentsForSelectedTeacher = []
            return
        }
        availableStudentsForSelectedTeacher = (try? engine.qiraatStudentsForTeacher(teacher)) ?? []
    }

    private func recomputeFilteredReciters(debounced: Bool = false) {
        activeCancelToken?.cancel()
        searchTask?.cancel()
        hasFailedToLoad = false

        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        var chipKeys = Array(selectedRewayatChipKeys)
        if let rawFallback = activeRawRewayatName, !rawFallback.isEmpty, selectedTeacherKey == nil {
            chipKeys.append(rawFallback)
        }
        let filter = BrowseRecitersFilterModel(
            surahId: surahId,
            query: trimmed.isEmpty ? nil : trimmed,
            teacher: selectedTeacherKey,
            student: selectedStudentName,
            styles: selectedStyles.map(\.rawValue),
            rewayatChipKeys: chipKeys,
            sortBy: .alphabetical
        )
        let eng = engine
        let isArabic = language == .ar
        let token = eng.createCancellationToken()
        activeCancelToken = token

        searchTask = Task { @MainActor in
            if debounced {
                do {
                    try await Task.sleep(nanoseconds: 120_000_000)
                } catch {
                    return
                }
            }
            guard !Task.isCancelled, !token.isCancelled else { return }
            let outcome = await Task.detached(priority: .userInitiated) { () -> Result<[CatalogReciter], any Error>? in
                guard !Task.isCancelled, !token.isCancelled else { return nil }
                return Result { try eng.browseReciters(filter: filter, arabic: isArabic, cancel: token) }
            }.value
            guard !Task.isCancelled, !token.isCancelled, let outcome else { return }
            switch outcome {
            case .success(let reciters):
                self.displayedReciters = reciters
                self.hasLoadedReciters = true
            case .failure(let error):
                self.hasFailedToLoad = (error as? BayaanError) != .cancelled
            }
        }
    }
}

/// Closes the browse screen once a pick has started playing. It reads `dismiss` itself, so that
/// pushing a profile from the normal browse screen does not redraw the whole grid.
private struct PickReciterButton<Label: View>: View {
    @Environment(\.dismiss) private var dismiss

    let onPick: () -> Bool
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            if onPick() {
                dismiss()
            }
        } label: {
            label()
        }
    }
}
