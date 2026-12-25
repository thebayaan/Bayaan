import BayaanCoreModels
import SwiftUI

extension QuickJumpSheetView {
    // MARK: - Search Results (Navigation Commands + Live Rust Verse Search)

    private var quranStatus: MushafQuranStatus {
        MushafQuranStatus(
            hasRows: quranResults != nil || !suggestedRoots.isEmpty,
            isQuranQuery: store.engine.isQuranQuery(trimmedQuery),
            answered: searchedQuery == trimmedQuery,
            failed: quranSearchFailed
        )
    }

    @ViewBuilder
    func searchResultsList(theme: MushafReadingThemeSpec) -> some View {
        let nav = showsNavigationResults ? searchResults : []
        let quran = quranResults
        let hasQuranRows = quran != nil || !suggestedRoots.isEmpty
        let status = quranStatus
        if nav.isEmpty && !hasQuranRows && status == .idle {
            noSearchResults(theme: theme)
        } else {
            List {
                if !nav.isEmpty {
                    navigationSection(nav, theme: theme)
                }

                if hasQuranRows {
                    quranSection(quran, theme: theme)
                }

                if status != .idle {
                    quranStatusRow(status, theme: theme)
                        .listRowBackground(theme.background)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            // The answer to another query starts at the top.
            .id(searchedQuery)
        }
    }

    /// `common:status.noResults`, with the ayah hint under a Quran query (`MushafSearchView.tsx`).
    private func noSearchResults(theme: MushafReadingThemeSpec) -> some View {
        VStack(spacing: BayaanScale.ms(6)) {
            Spacer()
            Text(t("common:status.noResults", fallbackEn: "No results found", fallbackAr: "لا توجد نتائج"))
                .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: activeLanguage))
                .foregroundStyle(theme.textSecondary.opacity(0.65))
            if store.engine.isQuranQuery(trimmedQuery) {
                Text(QuranResultCopy.noResultsHint(isQuranQuery: true, engine: store.engine, language: activeLanguage))
                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .regular, language: activeLanguage))
                    .foregroundStyle(theme.textSecondary.opacity(0.65))
            }
            Spacer()
        }
        .multilineTextAlignment(.center)
        .padding()
        .accessibilityIdentifier("quick_jump_no_results")
    }

    @ViewBuilder
    private func quranStatusRow(_ status: MushafQuranStatus, theme: MushafReadingThemeSpec) -> some View {
        switch status {
        case .idle:
            EmptyView()
        case .searching:
            Text(QuranResultCopy.searching(engine: store.engine, language: activeLanguage))
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: activeLanguage))
                .foregroundStyle(theme.textSecondary)
                .padding(.horizontal, BayaanScale.ms(18))
                .padding(.vertical, BayaanScale.ms(16))
                .accessibilityIdentifier("quick_jump_quran_searching")
        case .failed:
            QuranSearchFailedRowView(engine: store.engine)
        }
    }

    private func navigationSection(_ nav: [QuickJumpResult], theme: MushafReadingThemeSpec) -> some View {
        Section {
            ForEach(nav) { result in
                navigationRow(result, theme: theme)
            }
        } header: {
            Text(isRTL ? "انتقال إلى" : "JUMP TO")
                .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: activeLanguage))
                .tracking(headerTracking)
                .foregroundStyle(theme.sectionLabelColor)
        }
    }

    private func navigationRow(_ result: QuickJumpResult, theme: MushafReadingThemeSpec) -> some View {
        let labels = localizedResultLabels(for: result)
        return Button {
            applyResult(result)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                    Text(labels.primary)
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: activeLanguage))
                        .foregroundStyle(theme.text)
                    Text(labels.secondary)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: activeLanguage))
                        .foregroundStyle(theme.textSecondary.opacity(0.75))
                }
                Spacer()
                Image(systemName: "arrow.forward")
                    .font(.system(size: BayaanScale.ms(12), weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
        }
        .listRowBackground(theme.background)
        .accessibilityIdentifier("quick_jump_result_\(result.id)")
    }

    /// The rows read `\.bayaanTheme`, which the reader sets on this sheet to its reading theme.
    private func quranSection(_ results: MushafQuranResults?, theme: MushafReadingThemeSpec) -> some View {
        Section {
            quranRows(results, theme: theme)
                .listRowBackground(theme.background)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
        } header: {
            if let results, rootResult == nil {
                quranSectionHeader(results, theme: theme)
            }
        }
    }

    @ViewBuilder
    private func quranRows(_ results: MushafQuranResults?, theme: MushafReadingThemeSpec) -> some View {
        let engine = store.engine
        if let rootResult {
            QuranRootHeaderView(root: rootResult.root, engine: engine)
        }
        if let note = results.flatMap({ quranNote($0.note) }) {
            Text(note)
                .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .medium, language: activeLanguage))
                .foregroundStyle(theme.text)
                .padding(.horizontal, BayaanScale.ms(18))
                .padding(.vertical, BayaanScale.ms(6))
                .accessibilityIdentifier("quick_jump_quran_note")
        }
        if let rootResult {
            if !rootResult.lemmas.isEmpty {
                QuranRootLemmaChipsView(
                    lemmas: rootResult.lemmas,
                    totalWords: rootResult.root.words,
                    selectedLemmaId: $selectedLemmaId,
                    engine: engine
                )
            }
        } else {
            rootSuggestionRow
        }
        if let results {
            quranHitRows(results)
        }
        if rootResult != nil {
            rootSuggestionRow
        }
    }

    @ViewBuilder
    private var rootSuggestionRow: some View {
        if !suggestedRoots.isEmpty {
            QuranRootSuggestionsView(roots: suggestedRoots, engine: store.engine, onSelectRoot: searchRoot)
        }
    }

    @ViewBuilder
    private func quranHitRows(_ results: MushafQuranResults) -> some View {
        let ellipsis = t("reader:quranSearch.ellipsis", fallbackEn: "…", fallbackAr: "…")
        ForEach(results.visibleHits) { hit in
            QuranVerseHitRowView(
                // The row draws the part around the match; `openHit` keeps the whole hit.
                hit: hit.cutToSnippet(ellipsis: ellipsis),
                engine: store.engine,
                renderer: store.renderer,
                label: hitLabel(hit)
            ) {
                openHit(hit)
                dismiss()
            }
        }
        if results.nextPageCount > 0 {
            showMoreRow(results.nextPageCount)
        }
    }

    private func showMoreRow(_ count: Int) -> some View {
        Button {
            visibleQuranCount += M5SearchLayoutConstants.quranPageSize
        } label: {
            Text(showMoreLabel(count))
                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: activeLanguage))
                .foregroundStyle(store.themeSpec.chrome.accent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quick_jump_quran_show_more")
    }

    private func quranSectionHeader(
        _ results: MushafQuranResults,
        theme: MushafReadingThemeSpec
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(t("common:terms.ayahs", fallbackEn: "Ayahs", fallbackAr: "آيات"))
                .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: activeLanguage))
                .textCase(isRTL ? nil : .uppercase)
                .tracking(headerTracking)
                .foregroundStyle(theme.sectionLabelColor)
            Spacer()
            Text(quranSummary(results))
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: activeLanguage))
                .textCase(nil)
                .foregroundStyle(theme.textSecondary)
                .accessibilityIdentifier("quick_jump_quran_summary")
        }
    }
}
