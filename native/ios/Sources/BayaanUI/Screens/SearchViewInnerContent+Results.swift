import BayaanCoreModels
import Observation
import SwiftUI
#if os(iOS)
import UIKit
#endif

extension SearchViewInnerContent {
    // MARK: - Active Universal Search Results (Rust `searchUniversal(query:cancel:)`)

    @ViewBuilder
    func activeSearchResultsBody(viewportWidth: CGFloat, isTablet: Bool) -> some View {
        let lookup = surahById

        if state.isSearchingInFlight && state.searchResult == nil {
            searchingView
                .modifier(SearchReadingColumnModifier(isTablet: isTablet))
        } else if let result = state.searchResult {
            let isRootOutcome: Bool = {
                if case .root = result.quranOutcome { return true }
                return false
            }()
            let visibleCatalogHits = isRootOutcome ? [] : result.catalogHits
            let surahHits = visibleCatalogHits.compactMap { hit -> SurahMeta? in
                if case let .surah(sid, _) = hit { return lookup[sid] }
                return nil
            }
            let reciterHits = visibleCatalogHits.compactMap { hit -> CatalogReciter? in
                if case let .reciter(rid, _) = hit { return resolveReciter(id: rid) }
                return nil
            }
            let quranSearchFailed = state.quranSearchFailed && !state.isSearchingInFlight
            let hasAnyHits = !visibleCatalogHits.isEmpty
                || hasQuranHits(result.quranOutcome)
                || quranSearchFailed

            switch SearchFlow.phase(hasHits: hasAnyHits, isSearching: state.isSearchingInFlight) {
            case .searching:
                searchingView
                    .modifier(SearchReadingColumnModifier(isTablet: isTablet))
            case .noResults:
                noResultsView(isQuranQuery: result.isQuranQuery)
                    .modifier(SearchReadingColumnModifier(isTablet: isTablet))
            case .results:
                if isTablet && !isRootOutcome {
                    let quranText = extractTextOutcome(from: result.quranOutcome)
                    // The two-column breakpoint is about the window, not the pane beside the sidebar.
                    let breakpointWidth = windowWidth
                        ?? BrowseRecitersLayout.windowWidth(paneWidth: viewportWidth)
                    TabletSearchResultsView(
                        viewportWidth: viewportWidth,
                        windowWidth: breakpointWidth,
                        catalogHits: visibleCatalogHits,
                        surahHits: surahHits,
                        reciterHits: reciterHits,
                        verseHits: quranText.hits,
                        rootSuggestions: quranText.rootSuggestions,
                        visibleVerseCount: state.visibleQuranCount,
                        totalVerseCount: quranText.totalCount,
                        totalOccurrenceCount: quranText.occurrenceCount,
                        matchKind: quranText.matchKind,
                        showHafsNote: rewayah != .hafs,
                        quranSearchFailed: quranSearchFailed,
                        engine: engine,
                        renderer: MushafRenderer.from(script: script),
                        player: player,
                        collectionStore: collectionStore,
                        downloadExecutor: downloadExecutor,
                        onSelectSurah: { openSurahFromSearch($0) },
                        onSelectReciter: { recordRecentReciter($0) },
                        onSelectVerse: { openVerseFromSearch($0) },
                        onSelectRoot: { selectRootCandidate($0) },
                        onShowMoreVerses: { state.visibleQuranCount += M5SearchLayoutConstants.quranPageSize },
                        onOpenSurahInMushaf: onOpenSurah,
                        onPlaySurah: { playSurahFromSearch($0) },
                        onScopeChange: { state.scrollResultsToTop() }
                    )
                } else {
                    phoneUniversalResultsList(
                        result: result,
                        surahLookup: lookup,
                        hideCatalogHits: isRootOutcome,
                        quranSearchFailed: quranSearchFailed
                    )
                    .modifier(SearchReadingColumnModifier(isTablet: isTablet))
                }
            }
        }
    }

    @ViewBuilder
    private func phoneUniversalResultsList(
        result: UniversalSearchResultModel,
        surahLookup: [UInt16: SurahMeta],
        hideCatalogHits: Bool,
        quranSearchFailed: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // 1. Unified Ranked Catalog Rows (hidden on `.root` outcomes per `SearchView.tsx:311-314`)
            if !hideCatalogHits {
                // Lazy here only: a broad query matches 200 reciters. The ayahs come 30 at a time, and
                // their uneven heights would make the saved scroll offset land elsewhere.
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(result.catalogHits) { hit in
                        switch hit {
                        case let .surah(surahId, _):
                            if let surah = surahLookup[surahId] {
                                SurahItemRowView(
                                    surah: surah,
                                    engine: engine,
                                    showOptionsButton: false,
                                    accessibilityIdPrefix: "search_surah_row",
                                    pressAction: .read,
                                    onPress: { openSurahFromSearch(surah) },
                                    onLongPress: { playSurahFromSearch(surah) }
                                )
                            }

                        case let .reciter(reciterId, _):
                            if let reciter = resolveReciter(id: reciterId) {
                                reciterResultRow(reciter, prefix: "search_reciter_row", onRemove: nil)
                            }
                        }
                    }
                }
            }

            if quranSearchFailed {
                QuranSearchFailedRowView(engine: engine)
            }

            // 2. Offline Quran Search Outcome (Text / Root / Lemma Chips / 30-item Pagination)
            quranOutcomeSection(result: result)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search_results_list")
    }

    @ViewBuilder
    private func quranOutcomeSection(result: UniversalSearchResultModel) -> some View {
        switch result.quranOutcome {
        case .none:
            EmptyView()

        case let .text(textResult, rootSuggestions):
            if !textResult.hits.isEmpty || !rootSuggestions.isEmpty {
                if !textResult.hits.isEmpty {
                    QuranSectionHeaderView(
                        ayahCount: textResult.ayahCount,
                        occurrenceCount: textResult.occurrenceCount,
                        matchKind: textResult.kind,
                        showHafsNote: rewayah != .hafs,
                        engine: engine
                    )
                }

                if !rootSuggestions.isEmpty {
                    QuranRootSuggestionsView(roots: rootSuggestions, engine: engine) { root in
                        selectRootCandidate(root)
                    }
                }

                let displayed = Array(textResult.hits.prefix(state.visibleQuranCount))
                ForEach(displayed) { hit in
                    QuranVerseHitRowView(hit: hit, engine: engine, renderer: MushafRenderer.from(script: script)) {
                        openVerseFromSearch(hit)
                    }
                }

                let remaining = max(0, textResult.hits.count - displayed.count)
                if remaining > 0 {
                    QuranShowMoreRowView(remainingCount: remaining, engine: engine) {
                        state.visibleQuranCount += M5SearchLayoutConstants.quranPageSize
                    }
                }
            }

        case let .root(_, candidates, rootHits):
            if let rootHits {
                QuranRootHeaderView(root: rootHits.root, showHafsNote: rewayah != .hafs, engine: engine)

                if !rootHits.lemmas.isEmpty {
                    QuranRootLemmaChipsView(
                        lemmas: rootHits.lemmas,
                        totalWords: rootHits.root.words,
                        selectedLemmaId: $state.selectedRootLemmaId,
                        engine: engine
                    )
                }

                let activeHits = QuranResultCopy.rootHits(
                    rootHits,
                    selectedLemmaId: state.selectedRootLemmaId,
                    lemmaHits: state.lemmaFilteredHits
                )
                let displayed = Array(activeHits.prefix(state.visibleQuranCount))
                ForEach(displayed) { hit in
                    QuranVerseHitRowView(hit: hit, engine: engine, renderer: MushafRenderer.from(script: script)) {
                        openVerseFromSearch(hit)
                    }
                }

                let remaining = max(0, activeHits.count - displayed.count)
                if remaining > 0 {
                    QuranShowMoreRowView(remainingCount: remaining, engine: engine) {
                        state.visibleQuranCount += M5SearchLayoutConstants.quranPageSize
                    }
                }

                let otherRoots = QuranResultCopy.otherRoots(candidates, shown: rootHits.root)
                if !otherRoots.isEmpty {
                    QuranRootSuggestionsView(roots: otherRoots, engine: engine) { root in
                        selectRootCandidate(root)
                    }
                }
            } else if !candidates.isEmpty {
                VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                    Text(language == .ar ? "الجذور المطابقة" : "Matching Roots")
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .bold, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .padding(.horizontal, BayaanScale.ms(18))
                        .padding(.top, BayaanScale.ms(12))

                    QuranRootSuggestionsView(roots: candidates, engine: engine) { root in
                        selectRootCandidate(root)
                    }
                }
            }
        }
    }

    func reloadLemmaFilteredHits(lemmaId: UInt32?) {
        state.lemmaFilterTask?.cancel()
        state.visibleQuranCount = M5SearchLayoutConstants.quranPageSize
        guard let lemmaId,
              case let .root(_, _, rootHits?) = state.searchResult?.quranOutcome
        else {
            state.lemmaFilteredHits = nil
            return
        }
        let rootId = rootHits.root.id
        let eng = engine
        let viewState = state
        state.lemmaFilterTask = Task { @MainActor in
            let fetched = await Task.detached(priority: .userInitiated) {
                (try? eng.searchRootById(rootId: rootId, lemmaId: lemmaId))?.hits
            }.value
            guard !Task.isCancelled, viewState.selectedRootLemmaId == lemmaId else { return }
            viewState.lemmaFilteredHits = fetched
        }
    }

    @ViewBuilder
    func reciterResultRow(
        _ reciter: CatalogReciter,
        prefix: String,
        onRemove: (() -> Void)?
    ) -> some View {
        if let player {
            NavigationLink {
                ReciterDetailView(
                    reciter: reciter,
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    onOpenSurahInMushaf: onOpenSurah
                )
            } label: {
                ReciterItemRowView(
                    reciter: reciter,
                    engine: engine,
                    accessibilityIdPrefix: prefix,
                    showFollowAlong: false,
                    onRemove: onRemove
                )
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded {
                recordRecentReciter(reciter)
            })
        } else {
            ReciterItemRowView(
                reciter: reciter,
                engine: engine,
                accessibilityIdPrefix: prefix,
                showFollowAlong: false,
                onRemove: onRemove
            )
        }
    }

    @ViewBuilder
    private var searchingView: some View {
        let query = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        if engine.isQuranQuery(query) {
            searchingSpinner
                .accessibilityLabel(QuranResultCopy.searching(engine: engine, language: language))
        } else {
            searchingSpinner
        }
    }

    private var searchingSpinner: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .padding(.vertical, BayaanScale.ms(40))
    }

    private func noResultsView(isQuranQuery: Bool) -> some View {
        VStack(spacing: BayaanScale.ms(8)) {
            M5FeatherIconView(
                .search,
                size: BayaanScale.ms(34),
                color: theme.textSecondary.opacity(0.45)
            )
            Text(
                BayaanLocalizedText.t(
                    engine,
                    "common:status.noResults",
                    language: language,
                    en: "No results found",
                    ar: "لا توجد نتائج"
                )
            )
                .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                .foregroundStyle(theme.textSecondary.opacity(0.80))
            Text(QuranResultCopy.noResultsHint(isQuranQuery: isQuranQuery, engine: engine, language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .regular, language: language))
                .foregroundStyle(theme.textSecondary.opacity(0.64))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, BayaanScale.ms(64))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("search_no_results")
    }
}
