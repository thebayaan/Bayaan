import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func searchQuran(query: String, limit: UInt32, offset: UInt32) -> [SearchHit] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        let corpus: [SearchHit] = [
            SearchHit(
                verseKey: VerseKey(surah: 1, ayah: 1),
                arabicSnippet: "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ",
                translationSnippet: "In the name of Allah, the Entirely Merciful, the Especially Merciful.",
                pageNumber: 1,
                score: 100
            ),
            SearchHit(
                verseKey: VerseKey(surah: 2, ayah: 255),
                arabicSnippet: "ٱللَّهُ لَآ إِلَـٰهَ إِلَّا هُوَ ٱلْحَىُّ ٱلْقَيُّومُ",
                translationSnippet: "Allah — there is no deity except Him, the Ever-Living, the Sustainer of all existence.",
                pageNumber: 42,
                score: 98
            ),
        ]
        let filtered = corpus.filter {
            $0.arabicSnippet.localizedCaseInsensitiveContains(q)
                || $0.translationSnippet.localizedCaseInsensitiveContains(q)
                || $0.verseKey.keyString.contains(q)
        }
        let start = min(Int(offset), filtered.count)
        let end = min(start + Int(limit), filtered.count)
        return Array(filtered[start..<end])
    }

    public func wbwForVerse(verseKey: VerseKey, language: LanguageCode?) -> [WbwWord] {
        [
            WbwWord(id: 1, verseKey: verseKey, position: 1, textUthmani: "بِسْمِ", translation: "In the name", transliteration: "Bismi"),
            WbwWord(id: 2, verseKey: verseKey, position: 2, textUthmani: "ٱللَّهِ", translation: "of Allah", transliteration: "Allahi"),
        ]
    }

    public func translationForVerse(verseKey: VerseKey) -> String {
        "Preview translation for \(verseKey.keyString)."
    }

    public func tafseerForVerse(verseKey: VerseKey) -> String {
        "Preview tafseer for \(verseKey.keyString)."
    }

    @discardableResult
    public func importTranslationJson(editionId: String, json: String) throws -> UInt32 { 0 }

    @discardableResult
    public func importTafseerChapterJson(editionId: String, surah: UInt16, json: String) throws -> UInt32 { 0 }

    public func importTafseerChapterPagesJson(editionId: String, surah: UInt16, pagesJson: [String]) throws -> UInt32 { 0 }

    public func tafseerChapterNextPage(pageJson: String) throws -> UInt32? { nil }
}
#endif
