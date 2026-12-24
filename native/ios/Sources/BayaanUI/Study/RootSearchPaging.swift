import Foundation

/// How many ayahs of a root the root screen shows: 30 at first, 30 more on request
/// (`QURAN_PAGE_SIZE` in `quranResultRows.ts`). Another root or form starts over.
struct RootSearchPaging: Equatable, Sendable {
    struct Query: Hashable, Sendable {
        let root: String
        let lemmaId: UInt32?
        let lemma: String?
    }

    static let pageSize = 30

    private var query: Query?
    private var extra = 0

    init() {}

    func shown(of total: Int, for query: Query) -> Int {
        min(total, Self.pageSize + (query == self.query ? extra : 0))
    }

    /// The number of ayahs the "Show more" button adds; 0 when all are shown.
    func nextPage(of total: Int, for query: Query) -> Int {
        min(Self.pageSize, total - shown(of: total, for: query))
    }

    mutating func showMore(for query: Query) {
        extra = (query == self.query ? extra : 0) + Self.pageSize
        self.query = query
    }
}

/// Where the lookup of a root stands (`status` of `useQuranRootSearch`).
public enum RootSearchState: Equatable, Sendable {
    case searching
    case done
    case failed
}
