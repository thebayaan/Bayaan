import BayaanCoreModels

/// The "Ayahs" section of the reader search (`components/search/quran/quranResultRows.ts`): how much was
/// found, how it matched, and the rows shown so far.
struct MushafQuranResults: Equatable {
    enum Note: Equatable {
        case none
        /// Another rewayah is on screen, but the Hafs text was searched.
        case hafsText
        /// No ayah has the words as typed; these have all of them in another order or apart.
        case allWords
    }

    let ayahCount: Int
    let matchCount: Int
    let note: Note
    let visibleHits: [SearchHit]
    /// Rows the next "Show more" adds; 0 when every row is shown.
    let nextPageCount: Int

    /// - Parameter lemmaHits: the ayahs of the form chosen in a root search; `nil` for all forms.
    /// - Returns: `nil` when the search found no ayah.
    init?(
        outcome: QuranSearchOutcomeModel,
        lemmaHits: [SearchHit]? = nil,
        shown: Int,
        pageSize: Int,
        rewayah: RewayahId
    ) {
        let hits: [SearchHit]
        var note: Note = rewayah == .hafs ? .none : .hafsText
        switch outcome {
        case .none:
            return nil
        case let .text(result, _):
            hits = result.hits
            ayahCount = Int(result.ayahCount)
            matchCount = Int(result.occurrenceCount)
            if result.kind == .allWords { note = .allWords }
        case let .root(_, _, result):
            guard let result else { return nil }
            hits = lemmaHits ?? result.hits
            ayahCount = Int(result.root.ayahs)
            matchCount = Int(result.root.words)
        }
        guard !hits.isEmpty else { return nil }
        self.note = note
        visibleHits = Array(hits.prefix(shown))
        nextPageCount = min(pageSize, hits.count - visibleHits.count)
    }
}

/// What stands in the search when the Quran text has no rows to show
/// (`quranResultRows`, `MushafSearchView.tsx` `listData`).
enum MushafQuranStatus: Equatable {
    /// Rows are on screen (the last ones stay while the next search runs), or there is nothing to say.
    case idle
    case searching
    case failed

    /// - Parameter answered: the search of the query on screen has ended.
    init(hasRows: Bool, isQuranQuery: Bool, answered: Bool, failed: Bool) {
        if hasRows || !isQuranQuery {
            self = .idle
        } else if !answered {
            self = .searching
        } else {
            self = failed ? .failed : .idle
        }
    }
}
