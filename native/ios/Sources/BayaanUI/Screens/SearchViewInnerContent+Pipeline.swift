import BayaanCoreModels
import Observation
import SwiftUI
#if os(iOS)
import UIKit
#endif

extension SearchViewInnerContent {
    // MARK: - Cooperative Cancellable Rust Search Engine Pipeline

    func scheduleUniversalSearch(for rawQuery: String) {
        state.cancelPendingTasks()

        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != state.lastScrollQuery {
            state.lastScrollQuery = trimmed
            state.resultsScrollOffsetY = 0
        }
        guard !trimmed.isEmpty else {
            state.clearResult()
            state.isSearchingInFlight = false
            state.visibleQuranCount = M5SearchLayoutConstants.quranPageSize
            return
        }

        let eng = engine
        let viewState = state
        let token = eng.createCancellationToken()
        state.activeCancelToken = token
        state.isSearchingInFlight = true
        state.selectedRootLemmaId = nil
        state.lemmaFilteredHits = nil
        state.visibleQuranCount = M5SearchLayoutConstants.quranPageSize

        state.searchTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: Self.debounceNanoseconds)
            } catch {
                return
            }
            guard !Task.isCancelled, !token.isCancelled else { return }

            let payload: (SearchAnswer, [String: CatalogReciter])? =
                await Task.detached(priority: .userInitiated) {
                    guard !Task.isCancelled, !token.isCancelled else { return nil }
                    guard let answer = SearchFlow.answer(to: trimmed, engine: eng, cancel: token) else { return nil }
                    if Task.isCancelled || token.isCancelled { return nil }
                    var newlyLoaded: [String: CatalogReciter] = [:]
                    for hit in answer.result.catalogHits {
                        if case let .reciter(rid, _) = hit {
                            if let rec = try? eng.reciter(id: rid) {
                                newlyLoaded[rid] = rec
                            }
                        }
                    }
                    if Task.isCancelled || token.isCancelled { return nil }
                    return (answer, newlyLoaded)
                }.value

            guard !Task.isCancelled, !token.isCancelled else { return }
            guard let payload else {
                viewState.isSearchingInFlight = false
                return
            }
            for (k, v) in payload.1 {
                viewState.recitersById[k] = v
            }
            viewState.showAnswer(payload.0, for: trimmed)
            // A root lists its words only: the surahs and reciters were not searched (`SearchView.tsx`).
            if case .root = payload.0.result.quranOutcome {} else {
                BayaanAnalytics.track(.searchPerformed(query: trimmed, resultsCount: payload.0.result.catalogHits.count))
            }
            viewState.isSearchingInFlight = false
        }
    }

    // MARK: - Rust Recents & Catalog Hydration

    func hydrateRecentsAndCatalog() async {
        // First, so the list does not wait for the catalogue. Read on the main actor, where the
        // writes are made, so it cannot land over a newer list.
        state.recentItems = (try? engine.recentSearchItemsList()) ?? []
        state.hasLoadedRecents = true
        guard !state.hasHydratedCatalog else { return }

        let eng = engine
        let loaded = await Task.detached(priority: .userInitiated) { () -> ([String: CatalogReciter], [UInt16: SurahMeta]) in
            var recMap: [String: CatalogReciter] = [:]
            if let allReciters = try? eng.listRecitersSortedByName(arabic: false) {
                for r in allReciters {
                    recMap[r.id] = r
                }
            }
            let surahMap = Dictionary(uniqueKeysWithValues: eng.surahs().map { ($0.id, $0) })
            return (recMap, surahMap)
        }.value

        guard !Task.isCancelled else { return }
        state.recitersById = loaded.0
        state.surahsById = loaded.1
        state.hasHydratedCatalog = true
    }

    func resolveReciter(id: String) -> CatalogReciter? {
        if let cached = state.recitersById[id] { return cached }
        return try? engine.reciter(id: id)
    }

    func openSurahFromSearch(_ surah: SurahMeta) {
        recordRecentSurah(surah)
        onOpenSurah(surah.id)
    }

    /// A long press or play button on a surah result: it plays by the Reciter choice setting.
    func playSurahFromSearch(_ surah: SurahMeta) {
        #if os(iOS)
        // The keyboard would cover the player.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        recordRecentSurah(surah)
        player?.playSurahRespectingReciterChoice(surah, sheetCoordinator: sheetCoordinator)
    }

    func openVerseFromSearch(_ hit: SearchHit) {
        recordRecentVerse(verseKey: hit.verseKey, positions: hit.matchedPositions)
        onOpenQuranHit(hit.verseKey, hit.matchedPositions)
    }

    func recordRecentSurah(_ surah: SurahMeta) {
        let item = RecentSearchItemModel(
            kind: .surah,
            targetId: String(surah.id),
            displayLabel: surah.name,
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        if let updated = try? engine.recentSearchItemsPush(item) {
            state.recentItems = updated
        }
    }

    func recordRecentReciter(_ reciter: CatalogReciter) {
        let item = RecentSearchItemModel(
            kind: .reciter,
            targetId: reciter.id,
            displayLabel: reciter.name,
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        if let updated = try? engine.recentSearchItemsPush(item) {
            state.recentItems = updated
        }
    }

    func recordRecentVerse(verseKey: VerseKey, positions: [UInt32]) {
        let item = RecentSearchItemModel(
            kind: .verse,
            targetId: verseKey.keyString,
            positions: positions,
            displayLabel: verseKey.keyString,
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        if let updated = try? engine.recentSearchItemsPush(item) {
            state.recentItems = updated
        }
    }

    private func removeRecent(kind: RecentSearchItemKindModel, targetId: String) {
        _ = try? engine.recentSearchItemsRemove(kind: kind, targetId: targetId)
        state.recentItems = (try? engine.recentSearchItemsList()) ?? []
    }

    func clearAllRecents() {
        _ = try? engine.recentSearchItemsClear()
        collectionStore.clearRecentSearches()
        state.recentItems = []
    }

    func selectRootCandidate(_ root: QuranRootModel) {
        let keyword = BayaanLocalizedText.t(
            engine,
            "reader:quranSearch.rootKeyword",
            language: language,
            en: "root",
            ar: "جذر"
        )
        queryText = engine.rootQueryString(root: root.root, keyword: keyword)
    }

    // MARK: - Helpers

    func hasQuranHits(_ outcome: QuranSearchOutcomeModel) -> Bool {
        switch outcome {
        case .none:
            return false
        case let .text(result, rootSuggestions):
            return !result.hits.isEmpty || !rootSuggestions.isEmpty
        case let .root(_, candidates, result):
            return result != nil || !candidates.isEmpty
        }
    }

    func extractTextOutcome(
        from outcome: QuranSearchOutcomeModel
    ) -> (
        hits: [SearchHit],
        totalCount: UInt32,
        occurrenceCount: UInt32,
        matchKind: QuranTextMatchKindModel?,
        rootSuggestions: [QuranRootModel]
    ) {
        switch outcome {
        case let .text(result, rootSuggestions):
            return (result.hits, result.ayahCount, result.occurrenceCount, result.kind, rootSuggestions)
        case let .root(_, _, result):
            return (result?.hits ?? [], result?.root.ayahs ?? 0, result?.root.words ?? 0, nil, [])
        case .none:
            return ([], 0, 0, nil, [])
        }
    }
}
