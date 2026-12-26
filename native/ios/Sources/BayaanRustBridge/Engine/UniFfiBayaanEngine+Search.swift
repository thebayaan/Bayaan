import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func searchQuran(query: String, limit: UInt32, offset: UInt32) -> [BayaanCoreModels.SearchHit] {
        searchQuran(query: query, limit: limit, offset: offset, cancel: nil)
    }

    public func searchQuran(
        query: String,
        limit: UInt32,
        offset: UInt32,
        cancel: BayaanFFI.FfiCancellationToken?
    ) -> [BayaanCoreModels.SearchHit] {
        guard let hits = try? engine.searchQuranText(
            text: query,
            limit: limit,
            offset: offset,
            cancel: cancel
        ) else {
            return []
        }
        return hits.map { hit in
            let vk = hit.verseKey.toCoreModel()
            let page = (try? pageForVerse(script: .madani1421, verseKey: vk)) ?? 1
            return BayaanCoreModels.SearchHit(
                verseKey: vk,
                arabicSnippet: hit.snippet ?? vk.keyString,
                translationSnippet: "",
                pageNumber: page,
                score: hit.score,
                matches: hit.matches.map {
                    BayaanCoreModels.SearchMatchSpanModel(position: $0.position, length: $0.length)
                }
            )
        }
    }

    public func wbwForVerse(
        verseKey: BayaanCoreModels.VerseKey,
        language: BayaanCoreModels.LanguageCode?
    ) -> [BayaanCoreModels.WbwWord] {
        guard let words = try? engine.wbwForVerse(
            verseKey: verseKey.toFfi(),
            language: language?.toFfi()
        ) else {
            return []
        }
        return words.map { w in
            BayaanCoreModels.WbwWord(
                id: w.id,
                verseKey: w.verseKey.toCoreModel(),
                position: w.position,
                textUthmani: w.textUthmani ?? "",
                translation: w.translation,
                transliteration: w.transliteration ?? ""
            )
        }
    }

    public func translationForVerse(verseKey: BayaanCoreModels.VerseKey) -> String {
        guard let first = try? engine.getVerseTranslations(
            surah: verseKey.surah,
            ayah: verseKey.ayah,
            editionIds: ["saheeh", "clear-quran"]
        ).first else {
            return ""
        }
        return first.text
    }

    public func tafseerForVerse(verseKey: BayaanCoreModels.VerseKey) -> String {
        guard let first = try? engine.getVerseTafaseer(
            surah: verseKey.surah,
            ayah: verseKey.ayah,
            editionIds: ["169"]
        ).first else {
            return ""
        }
        return first.plainText
    }

    @discardableResult
    public func importTranslationJson(editionId: String, json: String) throws -> UInt32 {
        try mapError {
            try engine.importTranslationJson(editionId: editionId, json: json)
        }
    }

    @discardableResult
    public func importTafseerChapterJson(editionId: String, surah: UInt16, json: String) throws -> UInt32 {
        try mapError {
            try engine.importTafseerChapterJson(editionId: editionId, surah: surah, json: json)
        }
    }

    public func importTafseerChapterPagesJson(
        editionId: String,
        surah: UInt16,
        pagesJson: [String]
    ) throws -> UInt32 {
        try mapError {
            try engine.importTafseerChapterPagesJson(
                editionId: editionId,
                surah: surah,
                pagesJson: pagesJson
            )
        }
    }

    public func tafseerChapterNextPage(pageJson: String) throws -> UInt32? {
        try mapError {
            try engine.tafseerChapterNextPage(pageJson: pageJson)
        }
    }
}
