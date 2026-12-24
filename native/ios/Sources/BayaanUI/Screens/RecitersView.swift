import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - BrowseReciterCard (`develop-ref/components/browse/BrowseReciterCard.tsx` 1:1)

public struct BrowseReciterCardView: View {
    public let reciter: CatalogReciter
    public let width: CGFloat
    public let height: CGFloat
    public let showFollowAlong: Bool
    public let theme: BayaanTheme
    public let language: LanguageCode
    public let engine: (any BayaanEngineProtocol)?
    public let isTabletSquare: Bool
    public let showPlayBadge: Bool

    public init(
        reciter: CatalogReciter,
        width: CGFloat = 120,
        height: CGFloat = 140,
        showFollowAlong: Bool = false,
        theme: BayaanTheme,
        language: LanguageCode = .en,
        engine: (any BayaanEngineProtocol)? = nil,
        isTabletSquare: Bool = false,
        showPlayBadge: Bool = false
    ) {
        self.reciter = reciter
        self.width = width
        self.height = height
        self.showFollowAlong = showFollowAlong
        self.theme = theme
        self.language = language
        self.engine = engine
        self.isTabletSquare = isTabletSquare
        self.showPlayBadge = showPlayBadge
    }

    public var body: some View {
        let displayName = engine.map {
            M5Formatting.reciterDisplayName(reciter, engine: $0, language: language)
        } ?? M5Formatting.reciterDisplayName(reciter, language: language)
        let rewayatSubtitle = M5Formatting.browseReciterCardSubtitle(
            reciter,
            engine: engine,
            language: language
        )
        let radius = BayaanScale.ms(14)

        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay {
                        ReciterPortraitFillView(name: reciter.name, slug: reciter.slug, imageUrl: reciter.imageUrl)
                    }
                    .clipped()

                if showPlayBadge {
                    BayaanIconView(.play, size: 13, color: theme.background)
                        .offset(x: 1)
                        .frame(width: 32, height: 32)
                        .background(theme.text, in: Circle())
                        .padding(8)
                }
            }
            .frame(width: width)
            .frame(height: isTabletSquare ? width : nil)
            .frame(maxHeight: isTabletSquare ? width : .infinity)
            .clipped()

            VStack(alignment: .leading, spacing: isTabletSquare ? 2 : BayaanScale.ms(1)) {
                Text(displayName)
                    .font(BayaanFont.ui(
                        size: isTabletSquare ? 14 : BayaanScale.ms(11),
                        weight: .semibold,
                        language: language
                    ))
                    .tracking(BayaanTypographyRegistry.safeTracking(-0.2, for: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .frame(height: isTabletSquare ? 18 : BayaanScale.ms(14), alignment: .leading)
                    .offset(y: isTabletSquare ? 0 : -1)

                HStack(spacing: BayaanScale.ms(4)) {
                    Text(rewayatSubtitle)
                        .font(BayaanFont.ui(
                            size: isTabletSquare ? 12 : BayaanScale.ms(9),
                            weight: .regular,
                            language: language
                        ))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                        .frame(height: isTabletSquare ? 16 : BayaanScale.ms(12), alignment: .leading)

                    if showFollowAlong {
                        M5FollowAlongBadge(compact: true)
                    }
                }
            }
            .padding(.horizontal, isTabletSquare ? 10 : BayaanScale.ms(8))
            .padding(.vertical, isTabletSquare ? 8 : BayaanScale.ms(6))
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: isTabletSquare ? 52 : nil, alignment: .leading)
        }
        .frame(width: width, height: isTabletSquare ? (width + 52) : height, alignment: .top)
        .background(
            theme.text.opacity(0.04),
            in: RoundedRectangle(cornerRadius: radius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - Catalogue Revision

private struct BayaanCatalogRevisionKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    /// Goes up when the reciter catalogue changes, so that lists already on screen reload.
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
/// - FilterModal with `Sort By` (`Featured`, `Alphabetical`, `Favorites`), Styles, and available-only Rewayat chips
public struct BrowseAllRecitersView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanCatalogRevision) private var catalogRevision
    @Environment(\.horizontalSizeClass) private var sizeClass

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let initialTitle: String
    public let onOpenSurahInMushaf: ((UInt16) -> Void)?
    public let surahId: UInt16?

    @State private var searchQuery: String = ""
    @State private var selectedTeacherKey: String? = nil
    @State private var selectedStudentName: String? = nil
    @State private var activeRawRewayatName: String? = nil
    @State private var selectedStyles: Set<RecitationStyleKind> = []
    @State private var selectedRewayatChipKeys: Set<String> = []
    @State private var sortBy: ReciterBrowseSortModeKind = .alphabetical
    @State private var showFilterModal: Bool = false
    @State private var hasPickedReciter: Bool = false

    @State private var canonicalTeachers: [QiraatTeacherInfoModel] = []
    @State private var availableStudentsForSelectedTeacher: [String] = []
    @State private var availableRewayatChips: [AvailableRewayatChipModel] = []
    @State private var displayedReciters: [CatalogReciter] = []
    @State private var hasLoadedReciters: Bool = false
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
    /// Preserved exact signature for unit tests (`DataAndScreensTests.swift`).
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
        var count = selectedStyles.count + selectedRewayatChipKeys.count
        if sortBy != .alphabetical { count += 1 }
        return count
    }

    private var hasAnyActiveFilter: Bool {
        selectedTeacherKey != nil
            || selectedStudentName != nil
            || activeRawRewayatName != nil
            || !selectedStyles.isEmpty
            || !selectedRewayatChipKeys.isEmpty
            || sortBy != .alphabetical
            || !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var selectedTeacherInfo: QiraatTeacherInfoModel? {
        guard let key = selectedTeacherKey else { return nil }
        return canonicalTeachers.first(where: { $0.key == key })
    }

    public var body: some View {
        let isTablet = BayaanScale.isTablet || sizeClass == .regular
        let gridPadding = isTablet ? 24.0 : BayaanScale.ms(10)
        let gridGap = isTablet ? 14.0 : BayaanScale.ms(10)
        let cols: [GridItem] = isTablet
            ? [GridItem(.adaptive(minimum: 156, maximum: 190), spacing: 12)]
            : [
                GridItem(.flexible(), spacing: gridGap),
                GridItem(.flexible(), spacing: gridGap),
                GridItem(.flexible(), spacing: gridGap),
            ]

        VStack(alignment: .leading, spacing: 0) {
            // 1. Inline `"Search reciters..."` input bar + trailing `ms(44)×ms(44)` sliders button (`BrowseReciters.tsx:671-723`)
            inlineSearchAndFilterRow(isTablet: isTablet)

            // 2. Canonical 10-Qira'at Teacher -> Student horizontal chip strip (`BrowseReciters.tsx:867-897`)
            hierarchicalQiraatChipBar

            // 3. Active filter count & Clear All (phone)
            if hasAnyActiveFilter && !isTablet {
                HStack {
                    Text(
                        M5Formatting.recitersFoundLabel(
                            displayedReciters.count,
                            engine: engine,
                            language: language
                        )
                    )
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                    .foregroundStyle(theme.textTertiary)

                    Spacer()

                    clearAllButton
                }
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.vertical, BayaanScale.ms(4))
            }

            // 4. 3-Column Reciter Grid
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    if !hasLoadedReciters && displayedReciters.isEmpty {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 48)
                    } else if displayedReciters.isEmpty {
                        ContentUnavailableView.search(text: searchQuery)
                            .padding(.vertical, 36)
                    } else {
                        LazyVGrid(columns: cols, spacing: gridGap) {
                            ForEach(displayedReciters) { reciter in
                                reciterCardCell(reciter, isTablet: isTablet)
                            }
                        }
                        .padding(.horizontal, gridPadding)
                        .padding(.top, BayaanScale.ms(8))
                    }
                }
                .padding(.bottom, 108)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(screenTitle(isTablet: isTablet))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(isPresented: $showFilterModal) {
            BrowseRecitersFilterSheet(
                engine: engine,
                availableChips: availableRewayatChips,
                selectedStyles: $selectedStyles,
                selectedRewayatChipKeys: $selectedRewayatChipKeys,
                sortBy: $sortBy,
                onApply: { recomputeFilteredReciters() }
            )
        }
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
        .onChange(of: sortBy) { _, _ in
            recomputeFilteredReciters(debounced: false)
        }
        .onDisappear {
            activeCancelToken?.cancel()
            searchTask?.cancel()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browse_reciters_screen")
    }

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
        return initialTitle == "Browse All" && language == .ar ? "تصفّح الكل" : initialTitle
    }

    // MARK: - Inline Search Input & Rounded-Square Filter Button (`BrowseReciters.tsx:671-723`)

    private func inlineSearchAndFilterRow(isTablet: Bool) -> some View {
        let placeholder = language == .ar ? "ابحث عن قارئ..." : "Search reciters..."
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
            .accessibilityLabel(language == .ar ? "تصفية" : "Filters")
            .accessibilityIdentifier("browse_reciters_filter_button")

            if isTablet {
                tabletCountAndClear
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.horizontal, isTablet ? 24 : BayaanScale.ms(16))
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
                clearAllButton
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

    private var clearAllButton: some View {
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
        .accessibilityIdentifier("browse_reciters_clear_all")
    }

    // MARK: - Canonical 10-Qira'at Teacher -> Student Horizontal Chip Strip (`BrowseReciters.tsx:867-897`)

    private func teacherAccessibilitySlug(_ teacher: QiraatTeacherInfoModel) -> String {
        if !teacher.i18nPersonKey.isEmpty {
            return teacher.i18nPersonKey
        }
        return teacher.key
            .lowercased()
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: " ", with: "_")
    }

    private func studentAccessibilitySlug(_ student: String) -> String {
        student
            .lowercased()
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: " ", with: "_")
    }

    private var hierarchicalQiraatChipBar: some View {
        let isAllActive = selectedTeacherKey == nil
            && selectedStudentName == nil
            && activeRawRewayatName == nil
            && selectedRewayatChipKeys.isEmpty

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: BayaanScale.ms(8)) {
                qiraatChip(
                    title: language == .ar ? "الكل" : "All",
                    active: isAllActive,
                    id: "all"
                ) {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        selectedTeacherKey = nil
                        selectedStudentName = nil
                        activeRawRewayatName = nil
                        selectedRewayatChipKeys.removeAll()
                    }
                }

                if let teacher = selectedTeacherInfo {
                    // Expanded Student -> `A'n` -> Teacher mode (`BrowseReciters.tsx:225-268`)
                    let displayedStudents: [String] = {
                        if let activeStudent = selectedStudentName,
                           availableStudentsForSelectedTeacher.contains(activeStudent) {
                            return [activeStudent]
                        }
                        return availableStudentsForSelectedTeacher
                    }()

                    ForEach(displayedStudents, id: \.self) { student in
                        let label = engine.qiraatPersonLabel(name: student, arabic: language == .ar)
                        qiraatChip(
                            title: label,
                            active: selectedStudentName == student,
                            id: "student_\(studentAccessibilitySlug(student))"
                        ) {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                selectedStudentName = (selectedStudentName == student) ? nil : student
                                activeRawRewayatName = nil
                            }
                        }
                    }

                    if !displayedStudents.isEmpty {
                        Text(language == .ar ? "عن" : "A'n")
                            .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .semibold, language: language))
                            .foregroundStyle(theme.textTertiary)
                            .padding(.horizontal, BayaanScale.ms(6))
                            .padding(.vertical, BayaanScale.ms(6))
                            .padding(.horizontal, BayaanScale.ms(2))
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            selectedTeacherKey = nil
                            selectedStudentName = nil
                            activeRawRewayatName = nil
                        }
                    } label: {
                        HStack(spacing: BayaanScale.ms(5)) {
                            Text(language == .ar ? teacher.nameAr : teacher.nameEn)
                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                            M5FeatherIconView(.x, size: BayaanScale.ms(12), color: theme.text)
                        }
                        .foregroundStyle(theme.text)
                        .padding(.horizontal, BayaanScale.ms(12) + 1)
                        .padding(.vertical, BayaanScale.ms(6) + 1)
                        .background(
                            theme.text.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                                .strokeBorder(theme.text.opacity(0.20), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, BayaanScale.ms(2))
                    .accessibilityIdentifier("browse_reciters_chip_teacher_\(teacherAccessibilitySlug(teacher))")
                } else {
                    // Root Level: Canonical 10 Qira'at Teachers from Rust
                    ForEach(canonicalTeachers) { teacher in
                        qiraatChip(
                            title: language == .ar ? teacher.nameAr : teacher.nameEn,
                            active: false,
                            id: "teacher_\(teacherAccessibilitySlug(teacher))"
                        ) {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                activeRawRewayatName = nil
                                selectedTeacherKey = teacher.key
                                selectedStudentName = nil
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.vertical, BayaanScale.ms(6))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browse_reciters_qiraat_bar")
    }

    private func qiraatChip(
        title: String,
        active: Bool,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(BayaanFont.ui(
                    size: BayaanScale.ms(12),
                    weight: active ? .semibold : .medium,
                    language: language
                ))
                .foregroundStyle(active ? theme.text : theme.textTertiary)
                .padding(.horizontal, BayaanScale.ms(12) + 1)
                .padding(.vertical, BayaanScale.ms(6) + 1)
                .background(
                    active ? theme.text.opacity(0.10) : theme.text.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                        .strokeBorder(
                            active ? theme.text.opacity(0.20) : theme.text.opacity(0.06),
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, BayaanScale.ms(2))
        .accessibilityIdentifier("browse_reciters_chip_\(id)")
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
        searchQuery = ""
        selectedTeacherKey = nil
        selectedStudentName = nil
        activeRawRewayatName = nil
        selectedStyles.removeAll()
        selectedRewayatChipKeys.removeAll()
        sortBy = .alphabetical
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
            sortBy: sortBy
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
            let result: [CatalogReciter]? = await Task.detached(priority: .userInitiated) {
                guard !Task.isCancelled, !token.isCancelled else { return nil }
                do {
                    return try eng.browseReciters(filter: filter, arabic: isArabic, cancel: token)
                } catch BayaanError.cancelled {
                    return nil
                } catch {
                    return nil
                }
            }.value
            guard !Task.isCancelled, !token.isCancelled, let result else { return }
            self.displayedReciters = result
            self.hasLoadedReciters = true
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

// MARK: - FilterModal Sheet (`develop-ref/components/browse/FilterModal.tsx` 1:1)

private struct BrowseRecitersFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let engine: any BayaanEngineProtocol
    let availableChips: [AvailableRewayatChipModel]
    @Binding var selectedStyles: Set<RecitationStyleKind>
    @Binding var selectedRewayatChipKeys: Set<String>
    @Binding var sortBy: ReciterBrowseSortModeKind
    let onApply: () -> Void

    @State private var draftStyles: Set<RecitationStyleKind>
    @State private var draftRewayatChipKeys: Set<String>
    @State private var draftSortBy: ReciterBrowseSortModeKind

    init(
        engine: any BayaanEngineProtocol,
        availableChips: [AvailableRewayatChipModel],
        selectedStyles: Binding<Set<RecitationStyleKind>>,
        selectedRewayatChipKeys: Binding<Set<String>>,
        sortBy: Binding<ReciterBrowseSortModeKind>,
        onApply: @escaping () -> Void
    ) {
        self.engine = engine
        self.availableChips = availableChips
        self._selectedStyles = selectedStyles
        self._selectedRewayatChipKeys = selectedRewayatChipKeys
        self._sortBy = sortBy
        self.onApply = onApply
        self._draftStyles = State(initialValue: selectedStyles.wrappedValue)
        self._draftRewayatChipKeys = State(initialValue: selectedRewayatChipKeys.wrappedValue)
        self._draftSortBy = State(initialValue: sortBy.wrappedValue)
    }

    private func sortLabel(_ mode: ReciterBrowseSortModeKind) -> String {
        switch (mode, language == .ar) {
        case (.featured, true): return "مميز"
        case (.alphabetical, true): return "أبجدي"
        case (.favorites, true): return "المفضلة"
        case (.featured, false): return "Featured"
        case (.alphabetical, false): return "Alphabetical"
        case (.favorites, false): return "Favorites"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: BayaanScale.ms(22)) {
                    // 1. Sort By (`FilterModal.tsx:39-43`: Featured / Alphabetical / Favorites)
                    VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                        sectionHeader(language == .ar ? "الترتيب حسب" : "Sort By")
                        HStack(spacing: BayaanScale.ms(8)) {
                            ForEach([ReciterBrowseSortModeKind.featured, .alphabetical, .favorites], id: \.self) { mode in
                                toggleChip(
                                    title: sortLabel(mode),
                                    active: draftSortBy == mode,
                                    id: "filter_sort_\(mode.rawValue)"
                                ) {
                                    draftSortBy = mode
                                }
                            }
                        }
                    }

                    // 2. Recitation Styles (`FilterModal.tsx:47-51`: Mojawwad / Molim / Murattal)
                    VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                        sectionHeader(language == .ar ? "أسلوب التلاوة" : "Recitation Style")
                        HStack(spacing: BayaanScale.ms(8)) {
                            ForEach([RecitationStyleKind.mojawwad, .muallim, .murattal]) { style in
                                let active = draftStyles.contains(style)
                                toggleChip(
                                    title: M5Formatting.localizedRecitationStyle(style, engine: engine, language: language),
                                    active: active,
                                    id: "filter_style_\(style.rawValue)"
                                ) {
                                    if active { draftStyles.remove(style) }
                                    else { draftStyles.insert(style) }
                                }
                            }
                        }
                    }

                    // 3. Available Catalog Rewayat Chips (sourced strictly from Rust `availableRewayatChips`)
                    if !availableChips.isEmpty {
                        VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                            sectionHeader(language == .ar ? "الروايات" : "Rewayat")
                            let cols = [GridItem(.adaptive(minimum: 145), spacing: BayaanScale.ms(8))]
                            LazyVGrid(columns: cols, alignment: .leading, spacing: BayaanScale.ms(8)) {
                                ForEach(availableChips) { chip in
                                    let active = draftRewayatChipKeys.contains(chip.key)
                                    Button {
                                        if active {
                                            draftRewayatChipKeys.remove(chip.key)
                                        } else {
                                            draftRewayatChipKeys.insert(chip.key)
                                        }
                                    } label: {
                                        Text(language == .ar ? chip.labelAr : chip.labelEn)
                                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                            .foregroundStyle(active ? theme.background : theme.text)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity)
                                            .padding(.horizontal, BayaanScale.ms(10))
                                            .frame(height: BayaanScale.ms(34))
                                            .background(
                                                active ? theme.text : theme.text.opacity(0.06),
                                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("filter_rewayah_\(chip.key)")
                                }
                            }
                        }
                    }
                }
                .padding(BayaanScale.ms(20))
            }
            .background(theme.background.ignoresSafeArea())
            .navigationTitle(language == .ar ? "تصفية القراء" : "Filters")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language == .ar ? "إعادة تعيين" : "Reset") {
                        draftStyles.removeAll()
                        draftRewayatChipKeys.removeAll()
                        draftSortBy = .alphabetical
                    }
                    .accessibilityIdentifier("browse_reciters_filter_reset")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language == .ar ? "تطبيق" : "Apply") {
                        selectedStyles = draftStyles
                        selectedRewayatChipKeys = draftRewayatChipKeys
                        sortBy = draftSortBy
                        onApply()
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .accessibilityIdentifier("browse_reciters_filter_apply")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .bold, language: language))
            .foregroundStyle(theme.text)
    }

    private func toggleChip(
        title: String,
        active: Bool,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: language))
                .foregroundStyle(active ? theme.background : theme.text)
                .padding(.horizontal, BayaanScale.ms(14))
                .frame(height: BayaanScale.ms(34))
                .background(
                    active ? theme.text : theme.text.opacity(0.06),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

// MARK: - Reciter Portrait Image Components (Preserved Public API)

/// A decoded portrait and the reciter it shows. SwiftUI keeps the state of a view that is given
/// another reciter, so the image counts only for its own key.
struct LoadedReciterPortrait {
    let key: String
    let image: BayaanPlatformImage?

    func image(for key: String) -> BayaanPlatformImage? {
        self.key == key ? image : nil
    }
}

public struct ReciterPortraitFillView: View {
    @Environment(\.bayaanTheme) private var theme
    public let name: String
    public let slug: String?
    public let imageUrl: String?

    @State private var portrait: LoadedReciterPortrait

    public init(name: String, slug: String? = nil, imageUrl: String? = nil) {
        self.name = name
        self.slug = slug
        self.imageUrl = imageUrl
        self._portrait = State(
            initialValue: LoadedReciterPortrait(
                key: Self.lookupKey(slug: slug, name: name),
                image: BayaanAssetResolver.shared.cachedReciterPortrait(slug: slug, name: name, maxPixelSize: 360)
            )
        )
    }

    private static func lookupKey(slug: String?, name: String) -> String {
        "\(slug ?? "")|\(name)"
    }

    public var body: some View {
        let lookupKey = Self.lookupKey(slug: slug, name: name)
        ZStack {
            if let localImage = portrait.image(for: lookupKey) ?? BayaanAssetResolver.shared.cachedReciterPortrait(slug: slug, name: name, maxPixelSize: 360) {
                #if os(iOS)
                Image(uiImage: localImage)
                    .resizable()
                    .scaledToFill()
                #elseif os(macOS)
                Image(nsImage: localImage)
                    .resizable()
                    .scaledToFill()
                #endif
            } else if let raw = imageUrl, let url = URL(string: raw) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        fallbackPlaceholder
                    }
                }
            } else {
                fallbackPlaceholder
            }
        }
        .task(id: lookupKey) {
            guard portrait.image(for: lookupKey) == nil else { return }
            let loaded = await BayaanAssetResolver.shared.loadReciterPortraitAsync(slug: slug, name: name, maxPixelSize: 360)
            guard !Task.isCancelled else { return }
            portrait = LoadedReciterPortrait(key: lookupKey, image: loaded)
        }
    }

    private var fallbackPlaceholder: some View {
        ZStack {
            theme.text.opacity(0.06)
            Image(systemName: "person.fill")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(theme.textSecondary.opacity(0.32))
        }
    }
}

/// Circular reciter avatar resolving downsampled bundled portraits asynchronously off the main thread.
public struct ReciterAvatarView: View {
    @Environment(\.bayaanPalette) private var palette
    public let name: String
    public let imageUrl: String?
    public let size: CGFloat

    @State private var portrait: LoadedReciterPortrait

    public init(name: String, imageUrl: String?, size: CGFloat) {
        self.name = name
        self.imageUrl = imageUrl
        self.size = size
        let px = max(120, Int(size * 3))
        self._portrait = State(
            initialValue: LoadedReciterPortrait(
                key: name,
                image: BayaanAssetResolver.shared.cachedReciterPortrait(name: name, maxPixelSize: px)
            )
        )
    }

    private var initials: String {
        let parts = name.split(separator: " ")
        return parts.prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    public var body: some View {
        let px = max(120, Int(size * 3))
        Group {
            if let localImage = portrait.image(for: name) ?? BayaanAssetResolver.shared.cachedReciterPortrait(name: name, maxPixelSize: px) {
                #if os(iOS)
                Image(uiImage: localImage)
                    .resizable()
                    .scaledToFill()
                #elseif os(macOS)
                Image(nsImage: localImage)
                    .resizable()
                    .scaledToFill()
                #endif
            } else if let raw = imageUrl, let url = URL(string: raw) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task(id: name) {
            guard portrait.image(for: name) == nil else { return }
            let loaded = await BayaanAssetResolver.shared.loadReciterPortraitAsync(name: name, maxPixelSize: px)
            guard !Task.isCancelled else { return }
            portrait = LoadedReciterPortrait(key: name, image: loaded)
        }
    }

    private var placeholder: some View {
        ZStack {
            Circle().fill(palette.primaryAccent.opacity(0.14))
            Text(initials.isEmpty ? "Q" : initials)
                .font(.system(size: size * 0.34, weight: .bold))
                .foregroundStyle(palette.primaryAccent)
        }
    }
}
