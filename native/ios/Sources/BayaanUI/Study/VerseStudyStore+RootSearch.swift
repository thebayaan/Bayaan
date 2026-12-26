import BayaanCoreModels
import Foundation

extension VerseStudyStore {
    public func filterRootByLemma(_ lemma: String?) {
        let trimmed = lemma?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trimmed, !trimmed.isEmpty else {
            filterRootByLemmaId(nil, lemmaText: nil)
            return
        }
        if let matched = RootLookup.lemma(named: trimmed, in: rootLemmas) {
            filterRootByLemmaId(matched.id, lemmaText: matched.lemma ?? trimmed)
            return
        }
        selectedRootLemma = trimmed
        selectedRootLemmaId = nil
        if let ds = dataSource, let rootId = matchedRoot?.id {
            runRootLookup {
                try RootLookup.filter(rootId: rootId, lemmaId: nil, rootText: nil, in: ds)
            } publish: { store, found in
                store.rootSearchHits = found.hits
            }
        } else {
            rootSearchHits = engine.searchQuran(query: trimmed, limit: 40, offset: 0)
        }
    }

    public func filterRootByLemmaId(_ lemmaId: UInt32?, lemmaText: String? = nil) {
        selectedRootLemmaId = lemmaId
        if let lemmaId {
            selectedRootLemma = lemmaText ?? rootLemmas.first(where: { $0.id == lemmaId })?.lemma
        } else {
            selectedRootLemma = nil
        }

        guard let ds = dataSource else {
            if let q = selectedRootLemma ?? rootTarget?.root {
                rootSearchHits = engine.searchQuran(query: q, limit: 40, offset: 0)
            }
            return
        }

        // The old hits stay until the answer is there.
        let rootId = matchedRoot?.id
        let rootText = rootTarget?.root
        runRootLookup {
            try RootLookup.filter(rootId: rootId, lemmaId: lemmaId, rootText: rootText, in: ds)
        } publish: { store, found in
            store.rootSearchHits = found.hits
            if let root = found.root { store.matchedRoot = root }
            if !found.lemmas.isEmpty { store.rootLemmas = found.lemmas }
        }
    }
}
