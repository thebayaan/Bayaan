import Foundation

public struct SearchMatchSpanModel: Hashable, Codable, Sendable {
    /// 1-based Digital Khatt word position.
    public let position: UInt16
    /// Number of consecutive matched words (`>= 1`).
    public let length: UInt16

    public init(position: UInt16, length: UInt16) {
        self.position = position
        self.length = length
    }
}

/// The part of an ayah a search result shows (`utils/search/verseSnippet.ts`).
public struct SearchVerseSnippetModel: Hashable, Sendable {
    public let text: String
    /// Words of the ayah were left out before / after `text`.
    public let cutStart: Bool
    public let cutEnd: Bool
    /// 1-based positions, among the words of `text`, of the words that matched.
    public let matchedPositions: [UInt32]
}

public struct SearchHit: Hashable, Codable, Sendable, Identifiable {
    public var id: String { verseKey.id }
    public let verseKey: VerseKey
    /// The whole ayah as Rust returns it. Result rows show `verseSnippet`.
    public let arabicSnippet: String
    public let translationSnippet: String
    public let pageNumber: UInt16
    public let score: UInt32
    /// Exact 1-based matched word spans computed by Rust `bayaan-db`.
    public let matches: [SearchMatchSpanModel]

    public init(
        verseKey: VerseKey,
        arabicSnippet: String,
        translationSnippet: String,
        pageNumber: UInt16,
        score: UInt32,
        matches: [SearchMatchSpanModel] = []
    ) {
        self.verseKey = verseKey
        self.arabicSnippet = arabicSnippet
        self.translationSnippet = translationSnippet
        self.pageNumber = pageNumber
        self.score = score
        self.matches = matches
    }

    /// Expanded sorted unique 1-based matched word positions derived strictly from Rust `matches`.
    public var matchedPositions: [UInt32] {
        guard !matches.isEmpty else { return [] }
        var set = Set<UInt32>()
        for span in matches {
            let count = max(UInt16(1), span.length)
            for offset in 0 ..< count {
                set.insert(UInt32(span.position) + UInt32(offset))
            }
        }
        return set.sorted()
    }

    /// The whole ayah up to 20 words, otherwise the 20 words from 5 before the first match, so a long
    /// ayah neither fills the results nor hides its matched words.
    public var verseSnippet: SearchVerseSnippetModel {
        let maxWords = 20
        let leadWords = 5
        let words = arabicSnippet.split(whereSeparator: \.isWhitespace)
        let matched = matchedPositions.filter { $0 >= 1 && Int($0) <= words.count }
        var start = 0
        var end = words.count
        if words.count > maxWords {
            let firstMatch = matched.first.map { Int($0) - 1 } ?? 0
            end = min(words.count, max(0, firstMatch - leadWords) + maxWords)
            start = end - maxWords
        }
        return SearchVerseSnippetModel(
            text: words[start..<end].joined(separator: " "),
            cutStart: start > 0,
            cutEnd: end < words.count,
            matchedPositions: matched.filter { Int($0) > start && Int($0) <= end }.map { $0 - UInt32(start) }
        )
    }
}

public enum QuranTextMatchKindModel: String, Hashable, Codable, Sendable {
    case phrase
    case allWords
}

public struct QuranTextSearchResultModel: Hashable, Codable, Sendable {
    public let kind: QuranTextMatchKindModel
    public let hits: [SearchHit]
    public let ayahCount: UInt32
    public let occurrenceCount: UInt32

    public init(
        kind: QuranTextMatchKindModel,
        hits: [SearchHit],
        ayahCount: UInt32,
        occurrenceCount: UInt32
    ) {
        self.kind = kind
        self.hits = hits
        self.ayahCount = ayahCount
        self.occurrenceCount = occurrenceCount
    }
}

public struct QuranRootSearchHitsModel: Hashable, Codable, Sendable {
    public let root: QuranRootModel
    public let lemmas: [QuranRootLemmaModel]
    public let hits: [SearchHit]

    public init(root: QuranRootModel, lemmas: [QuranRootLemmaModel], hits: [SearchHit]) {
        self.root = root
        self.lemmas = lemmas
        self.hits = hits
    }
}

public enum QuranSearchOutcomeModel: Hashable, Codable, Sendable {
    case none
    case text(result: QuranTextSearchResultModel, rootSuggestions: [QuranRootModel])
    case root(letters: String, candidates: [QuranRootModel], result: QuranRootSearchHitsModel?)
}

public struct CatalogSearchHitSurahModel: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt16 { surahId }
    public let surahId: UInt16
    public let score: Double

    public init(surahId: UInt16, score: Double) {
        self.surahId = surahId
        self.score = score
    }
}

public struct CatalogSearchHitReciterModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { reciterId }
    public let reciterId: String
    public let score: Double

    public init(reciterId: String, score: Double) {
        self.reciterId = reciterId
        self.score = score
    }
}

public enum UnifiedCatalogHitModel: Hashable, Codable, Sendable, Identifiable {
    case surah(surahId: UInt16, score: Double)
    case reciter(reciterId: String, score: Double)

    public var id: String {
        switch self {
        case let .surah(surahId, _): return "surah:\(surahId)"
        case let .reciter(reciterId, _): return "reciter:\(reciterId)"
        }
    }
}

public struct UniversalSearchResultModel: Hashable, Codable, Sendable {
    public let catalogHits: [UnifiedCatalogHitModel]
    public let quranOutcome: QuranSearchOutcomeModel
    public let swappedQuranQuery: String?
    public let isQuranQuery: Bool
    /// The Quran text search could not run, so `quranOutcome` is empty without having looked:
    /// show a load failure rather than "No results".
    public let quranSearchFailed: Bool

    public init(
        catalogHits: [UnifiedCatalogHitModel],
        quranOutcome: QuranSearchOutcomeModel,
        swappedQuranQuery: String?,
        isQuranQuery: Bool,
        quranSearchFailed: Bool = false
    ) {
        self.catalogHits = catalogHits
        self.quranOutcome = quranOutcome
        self.swappedQuranQuery = swappedQuranQuery
        self.isQuranQuery = isQuranQuery
        self.quranSearchFailed = quranSearchFailed
    }
}

public struct SearchHistoryEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(scope):\(query)" }
    public let scope: String
    public let query: String
    public let payloadJson: String?
    public let updatedAtMs: Int64

    public init(scope: String, query: String, payloadJson: String?, updatedAtMs: Int64) {
        self.scope = scope
        self.query = query
        self.payloadJson = payloadJson
        self.updatedAtMs = updatedAtMs
    }
}

public enum RecentSearchItemKindModel: String, Hashable, Codable, Sendable {
    case surah
    case reciter
    case verse
}

public struct RecentSearchItemModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(kind.rawValue):\(targetId)" }
    public let kind: RecentSearchItemKindModel
    public let targetId: String
    public let positions: [UInt32]
    public let displayLabel: String?
    public let payloadJson: String?
    public let timestampMs: Int64

    public init(
        kind: RecentSearchItemKindModel,
        targetId: String,
        positions: [UInt32] = [],
        displayLabel: String? = nil,
        payloadJson: String? = nil,
        timestampMs: Int64
    ) {
        self.kind = kind
        self.targetId = targetId
        self.positions = positions
        self.displayLabel = displayLabel
        self.payloadJson = payloadJson
        self.timestampMs = timestampMs
    }
}
