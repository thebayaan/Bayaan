import BayaanCoreModels
import Foundation

/// The words that share one Arabic root, as the root screen shows them (`useQuranRootSearch`).
struct RootLookup: Sendable {
    var root: QuranRootModel?
    var lemmas: [QuranRootLemmaModel] = []
    var hits: [SearchHit] = []
    var selectedLemma: String?
    var selectedLemmaId: UInt32?

    /// Finds a root written with or without spaces between its letters, on one of its forms if named.
    /// Throws when the search fails, which is not the same as finding no root.
    static func find(
        root rootText: String,
        initialLemma: String?,
        in source: any MushafStudyDataSource
    ) throws -> RootLookup {
        var result = try source.searchRoot(rootText: rootText)
        if result == nil, let resolved = similarRoot(to: rootText, in: source) {
            result = try source.searchRootById(rootId: resolved.id, lemmaId: nil)
            if result == nil {
                return RootLookup(root: resolved, lemmas: source.searchRootLemmas(rootId: resolved.id))
            }
        }
        guard let result else { return RootLookup() }

        let lemmas = result.lemmas.isEmpty ? source.searchRootLemmas(rootId: result.root.id) : result.lemmas
        var lookup = RootLookup(root: result.root, lemmas: lemmas, hits: result.hits)
        if let initialLemma,
           !initialLemma.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let lemma = lemma(named: initialLemma, in: lemmas),
           let filtered = try source.searchRootById(rootId: result.root.id, lemmaId: lemma.id)
        {
            lookup.selectedLemma = lemma.lemma ?? initialLemma
            lookup.selectedLemmaId = lemma.id
            lookup.hits = filtered.hits
        }
        return lookup
    }

    /// The hits of one form of a known root, or of the whole root when `lemmaId` is nil.
    static func filter(
        rootId: UInt32?,
        lemmaId: UInt32?,
        rootText: String?,
        in source: any MushafStudyDataSource
    ) throws -> RootLookup {
        if let rootId, let result = try source.searchRootById(rootId: rootId, lemmaId: lemmaId) {
            return RootLookup(root: result.root, lemmas: result.lemmas, hits: result.hits)
        }
        if let rootText, let result = try source.searchRoot(rootText: rootText) {
            return RootLookup(root: result.root, lemmas: result.lemmas, hits: result.hits)
        }
        return RootLookup()
    }

    static func lemma(named query: String, in lemmas: [QuranRootLemmaModel]) -> QuranRootLemmaModel? {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = lemmas.first(where: { $0.lemma == normalizedQuery }) {
            return exact
        }
        let strippedQuery = stripArabicDiacritics(normalizedQuery)
        return lemmas.first { item in
            guard let lemma = item.lemma else { return false }
            return stripArabicDiacritics(lemma) == strippedQuery
        }
    }

    private static func similarRoot(
        to rootText: String,
        in source: any MushafStudyDataSource
    ) -> QuranRootModel? {
        let compactRoot = rootText.replacingOccurrences(of: " ", with: "")
        func isSame(_ root: QuranRootModel) -> Bool {
            root.root == rootText || root.root.replacingOccurrences(of: " ", with: "") == compactRoot
        }
        var candidates = source.searchAllRoots(query: rootText)
        if candidates.isEmpty, compactRoot != rootText {
            candidates = source.searchAllRoots(query: compactRoot)
        }
        if candidates.isEmpty {
            candidates = source.searchAllRoots(query: nil).filter(isSame)
        }
        return candidates.first(where: isSame) ?? candidates.first
    }

    private static func stripArabicDiacritics(_ text: String) -> String {
        String(text.unicodeScalars.filter { scalar in
            let v = scalar.value
            return !((v >= 0x064B && v <= 0x065F) || v == 0x0670 || (v >= 0x06D6 && v <= 0x06ED))
        })
    }
}
