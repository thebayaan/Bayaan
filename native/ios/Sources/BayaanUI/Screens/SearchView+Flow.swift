import BayaanCoreModels

/// What one finished search puts on screen.
struct SearchAnswer: Sendable {
    let result: UniversalSearchResultModel
    /// The Quran text could not be searched. The surahs and reciters are still listed.
    let quranSearchFailed: Bool
}

/// The decisions of the Search tab (RN `components/search/SearchView.tsx`), apart from its views.
enum SearchFlow {
    enum ResultsPhase: Equatable, Sendable {
        case searching
        case noResults
        case results
    }

    /// Without hits, "No results" waits until the typed query has been searched.
    static func phase(hasHits: Bool, isSearching: Bool) -> ResultsPhase {
        if hasHits { return .results }
        return isSearching ? .searching : .noResults
    }

    /// Whether `query` still needs its search. Leaving the screen cancels a search before it answers.
    static func needsSearch(query: String, searchedQuery: String, isSearching: Bool) -> Bool {
        !query.isEmpty && !isSearching && query != searchedQuery
    }

    /// `nil` when the search was cancelled, which is not a failure.
    static func answer(
        to query: String,
        engine: any BayaanEngineProtocol,
        cancel token: any EngineCancellationToken
    ) -> SearchAnswer? {
        answer(
            universal: { try engine.searchUniversal(query: query, cancel: token) },
            catalogue: { try engine.searchUniversalCatalog(query: query, cancel: token) },
            isQuranQuery: { engine.isQuranQuery(query) },
            swappedQuery: { engine.swappedQuranQuery(query, catalogHitCount: $0) },
            isCancelled: { token.isCancelled }
        )
    }

    static func answer(
        universal: () throws -> UniversalSearchResultModel,
        catalogue: () throws -> [UnifiedCatalogHitModel],
        isQuranQuery: () -> Bool,
        swappedQuery: (UInt32) -> String?,
        isCancelled: () -> Bool
    ) -> SearchAnswer? {
        do {
            let result = try universal()
            // A Quran query always gets an outcome, unless the search index did not open.
            let askedQuran = result.isQuranQuery || result.swappedQuranQuery?.isEmpty == false
            guard result.quranSearchFailed || (askedQuran && result.quranOutcome == .none) else {
                return SearchAnswer(result: result, quranSearchFailed: false)
            }
            return failedAnswer(catalogHits: result.catalogHits, isQuranQuery: result.isQuranQuery)
        } catch BayaanError.cancelled {
            return nil
        } catch {
            // One failed part fails the whole engine call, so the catalogue is asked again on its own.
            guard !isCancelled() else { return nil }
            let catalogHits = try? catalogue()
            guard !isCancelled() else { return nil }

            let isQuran = isQuranQuery()
            let hits = catalogHits ?? []
            let isSwapped = catalogHits != nil && swappedQuery(UInt32(hits.count)) != nil
            guard isQuran || isSwapped else {
                return SearchAnswer(
                    result: UniversalSearchResultModel(
                        catalogHits: hits,
                        quranOutcome: .none,
                        swappedQuranQuery: nil,
                        isQuranQuery: false
                    ),
                    quranSearchFailed: false
                )
            }
            return failedAnswer(catalogHits: hits, isQuranQuery: isQuran)
        }
    }

    /// A failed search carries no swapped query: it has no Quran results.
    private static func failedAnswer(
        catalogHits: [UnifiedCatalogHitModel],
        isQuranQuery: Bool
    ) -> SearchAnswer {
        SearchAnswer(
            result: UniversalSearchResultModel(
                catalogHits: catalogHits,
                quranOutcome: .none,
                swappedQuranQuery: nil,
                isQuranQuery: isQuranQuery
            ),
            quranSearchFailed: true
        )
    }
}
