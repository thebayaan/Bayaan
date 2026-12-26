import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import SwiftUI
import XCTest

extension LiveRustMushafStudyAdapter {
    // MARK: - Word Study, Separate 'similar' & 'phrases', I'rab Books & Roots

    func getAvailableTranslations() -> [TranslationEditionModel] {
        guard let rows = try? rust.rawEngine.listTranslationCatalog(lang: nil) else { return [] }
        return rows.map { row in
            TranslationEditionModel(
                identifier: row.identifier,
                name: row.name,
                englishName: row.englishName,
                language: row.language,
                direction: row.direction == .rtl ? .rtl : .ltr
            )
        }
    }

    func getAvailableTafaseer() -> [TafseerEditionModel] {
        guard let rows = try? rust.rawEngine.listTafseerCatalog(lang: nil) else { return [] }
        return rows.map { row in
            TafseerEditionModel(
                identifier: row.identifier,
                name: row.name,
                englishName: row.englishName,
                authorName: row.authorName,
                language: row.language,
                direction: row.direction == .rtl ? .rtl : .ltr
            )
        }
    }

    func getParallelTranslations(
        verseKey: BayaanCoreModels.VerseKey,
        editionIds: [String]
    ) -> [VerseTranslationModel] {
        guard let rows = try? rust.getVerseTranslations(
            surah: verseKey.surah,
            ayah: verseKey.ayah,
            editionIds: editionIds
        ) else {
            return []
        }
        return rows.map { row in
            VerseTranslationModel(
                editionId: row.editionId,
                editionName: row.editionName,
                language: row.language,
                direction: row.direction == .rtl ? .rtl : .ltr,
                verseKey: verseKey,
                text: row.text,
                footnotes: row.footnotes
            )
        }
    }

    // @ai-start
    private static func tafseerSpan(_ span: BayaanFFI.FfiTafseerInlineSpan) -> TafseerInlineSpanModel {
        let kind: TafseerSpanKindModel
        switch span.kind {
        case .text: kind = .text
        case .narrator: kind = .narrator
        case .hadith: kind = .hadith
        case .quranQuote: kind = .quranQuote
        case .reference: kind = .reference
        }
        return TafseerInlineSpanModel(kind: kind, text: span.text)
    }
    // @ai-end

    func getVerseTafseer(verseKey: BayaanCoreModels.VerseKey, editionId: String) -> VerseTafseerModel {
        if let first = try? rust.getVerseTafaseer(
            surah: verseKey.surah,
            ayah: verseKey.ayah,
            editionIds: [editionId]
        ).first {
            let nodes: [TafseerSectionNodeModel] = first.sections.map { node in
                switch node {
                case .heading(_, let text): return .heading(text: text)
                // @ai-start
                case .paragraph(let spans): return .paragraph(spans: spans.map(Self.tafseerSpan))
                // @ai-end
                }
            }
            return VerseTafseerModel(
                editionId: first.editionId,
                editionName: first.editionName,
                authorName: first.authorName,
                language: first.language,
                direction: first.direction == .rtl ? .rtl : .ltr,
                surahNumber: first.surahNumber,
                fromAyah: first.fromAyah,
                toAyah: first.toAyah,
                groupVerseKey: first.groupVerseKey,
                rawHtml: first.rawHtml,
                plainText: first.plainText,
                sections: nodes
            )
        }
        return VerseTafseerModel(
            editionId: editionId,
            editionName: editionId,
            authorName: "",
            language: "en",
            direction: .ltr,
            surahNumber: verseKey.surah,
            fromAyah: verseKey.ayah,
            toAyah: verseKey.ayah,
            groupVerseKey: verseKey.keyString,
            rawHtml: "",
            plainText: "",
            sections: []
        )
    }

    func getWbwWords(verseKey: BayaanCoreModels.VerseKey, language: BayaanCoreModels.LanguageCode) -> [BayaanCoreModels.WbwWord] {
        rust.wbwForVerse(verseKey: verseKey, language: language)
    }

    func getWordStudy(verseKey: BayaanCoreModels.VerseKey) -> WordStudyBundleModel {
        let tab = getWordStudyWordsTab(verseKey: verseKey, language: .en)
        return WordStudyBundleModel(
            verseKey: verseKey,
            irabWords: tab.irabWords,
            irabPassages: [],
            gharibEntries: tab.gharibEntries,
            rasmNotes: tab.rasmNotes,
            sources: getGharibSources() + getRasmSources()
        )
    }

    func getSimilarVerses(verseKey: BayaanCoreModels.VerseKey) -> [SimilarVerseGroupModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let groups = try? rust.rawEngine.similarVerses(verseKey: ffiKey) else { return [] }
        return groups.map { g in
            SimilarVerseGroupModel(
                sourceVerseKey: BayaanCoreModels.VerseKey(surah: g.sourceVerseKey.surah, ayah: g.sourceVerseKey.ayah),
                phraseId: g.phraseId,
                sourceFrom: g.sourceFrom,
                sourceTo: g.sourceTo,
                surahsCount: g.surahsCount,
                ayahsCount: g.ayahsCount,
                matches: g.matches.map(Self.mapSimilarMatch)
            )
        }
    }

    func getSimilarVerseMatches(verseKey: BayaanCoreModels.VerseKey, minScore: UInt16) -> [SimilarVerseMatchModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let matches = try? rust.rawEngine.studySimilarVerses(verseKey: ffiKey, minScore: minScore) else {
            return []
        }
        return matches.map(Self.mapSimilarMatch)
    }

    func getSharedPhrases(verseKey: BayaanCoreModels.VerseKey) -> [SharedPhraseGroupModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let groups = try? rust.rawEngine.studySharedPhrases(verseKey: ffiKey) else {
            return []
        }
        return groups.map { g in
            SharedPhraseGroupModel(
                phraseId: g.phraseId,
                sourceVerseKey: BayaanCoreModels.VerseKey(surah: g.sourceVerseKey.surah, ayah: g.sourceVerseKey.ayah),
                sourceFrom: g.sourceFrom,
                sourceTo: g.sourceTo,
                surahsCount: g.surahsCount,
                ayahsCount: g.ayahsCount,
                totalOccurrences: g.totalOccurrences,
                matches: g.matches.map(Self.mapSimilarMatch)
            )
        }
    }

    // @ai-start
    func getMushafWordSlots(
        verseKey: BayaanCoreModels.VerseKey,
        rewayah: BayaanCoreModels.RewayahId
    ) -> [SharedPhraseText.Slot] {
        let words = try? rust.rawEngine.mushafVerseWords(
            script: .madani1421,
            rewayah: Self.toFfiRewayah(rewayah),
            verseKey: BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        )
        return (words ?? []).map { SharedPhraseText.Slot(position: $0.position, text: $0.text) }
    }
    // @ai-end

    func hasSimilarVerses(verseKey: BayaanCoreModels.VerseKey) -> Bool {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        return (try? rust.rawEngine.studyHasSimilarVerses(verseKey: ffiKey)) ?? false
    }

    func hasSharedPhrases(verseKey: BayaanCoreModels.VerseKey) -> Bool {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        return (try? rust.rawEngine.studyHasSharedPhrases(verseKey: ffiKey)) ?? false
    }

    func getIrabBooks() -> [IrabBookInfoModel] {
        guard let books = try? rust.rawEngine.irabBooks() else { return [] }
        return books.map { IrabBookInfoModel(id: $0.id, nameAr: $0.nameAr, authorAr: $0.authorAr) }
    }

    func getIrabBookPassages(verseKeys: [BayaanCoreModels.VerseKey]) -> [IrabBookPassagesModel] {
        let ffiKeys = verseKeys.map { BayaanFFI.VerseKey(surah: $0.surah, ayah: $0.ayah) }
        guard let list = try? rust.rawEngine.irabBookPassagesForVerses(verseKeys: ffiKeys) else {
            return []
        }
        return list.map(Self.mapIrabBookPassages)
    }

    func getGharibSources() -> [WordStudySourceModel] {
        if let stubGharibSources { return stubGharibSources }
        guard let sources = try? rust.rawEngine.gharibSources() else { return [] }
        return sources.map(Self.mapWordStudySource)
    }

    func getRasmSources() -> [WordStudySourceModel] {
        if let stubRasmSources { return stubRasmSources }
        guard let sources = try? rust.rawEngine.rasmSources() else { return [] }
        return sources.map(Self.mapWordStudySource)
    }

    func getVerseReadings(verseKey: BayaanCoreModels.VerseKey) -> [WordReadingSlotModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let slots = try? rust.rawEngine.mushafVerseReadings(verseKey: ffiKey) else {
            return []
        }
        return slots.map(Self.mapWordReadingSlot)
    }

    func getVerseTransliteration(verseKey: BayaanCoreModels.VerseKey) -> String {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        return (try? rust.rawEngine.getVerseTransliteration(verseKey: ffiKey)) ?? ""
    }

    func getWordStudyWordsTab(
        verseKey: BayaanCoreModels.VerseKey,
        language: BayaanCoreModels.LanguageCode?
    ) -> WordStudyWordsTabModel {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        let ffiLang = language.map(Self.toFfiLanguage)
        guard let tab = try? rust.rawEngine.getWordStudyWordsTab(verseKey: ffiKey, language: ffiLang) else {
            return WordStudyWordsTabModel(verseKey: verseKey)
        }
        return WordStudyWordsTabModel(
            verseKey: verseKey,
            wbwWords: tab.wbwWords.map { w in
                BayaanCoreModels.WbwWord(
                    id: w.id,
                    verseKey: BayaanCoreModels.VerseKey(surah: w.verseKey.surah, ayah: w.verseKey.ayah),
                    position: w.position,
                    textUthmani: w.textUthmani ?? "",
                    translation: w.translation,
                    transliteration: w.transliteration ?? ""
                )
            },
            irabWords: tab.irabWords.map { w in
                IrabWordModel(
                    verseKey: BayaanCoreModels.VerseKey(surah: w.verseKey.surah, ayah: w.verseKey.ayah),
                    position: w.position,
                    entries: w.entries.map { e in
                        let kind: IrabEntryKindModel = switch e.kind {
                        case .prefix: .prefix
                        case .stem: .stem
                        case .suffix: .suffix
                        case .implied: .implied
                        case .phrase: .phrase
                        case .alt: .alt
                        }
                        return IrabEntryModel(kind: kind, label: e.label, text: e.text, spanFrom: e.spanFrom, spanTo: e.spanTo)
                    },
                    agreed: w.agreed,
                    morph: w.morph.map { MorphFactModel(label: $0.label, value: $0.value) }
                )
            },
            gharibEntries: tab.gharibEntries.map { g in
                GharibEntryModel(
                    verseKey: BayaanCoreModels.VerseKey(surah: g.verseKey.surah, ayah: g.verseKey.ayah),
                    sourceId: g.sourceId,
                    ord: g.ord,
                    wordFrom: g.wordFrom,
                    wordTo: g.wordTo,
                    tier: g.tier,
                    headword: g.headword,
                    gloss: g.gloss,
                    note: g.note,
                    part: g.part,
                    page: g.page
                )
            },
            rasmNotes: tab.rasmNotes.map { r in
                let kind: RasmKindModel = switch r.kind {
                case .hadhf: .hadhf
                case .ziyada: .ziyada
                case .badal: .badal
                case .hamz: .hamz
                case .wasl: .wasl
                case .fasl: .fasl
                }
                let basis: RasmBasisModel = switch r.basis {
                case .sign: .sign
                case .rule: .rule
                case .reviewed: .reviewed
                case .unconfirmed: .unconfirmed
                }
                return RasmNoteModel(
                    verseKey: BayaanCoreModels.VerseKey(surah: r.verseKey.surah, ayah: r.verseKey.ayah),
                    wordFrom: r.wordFrom,
                    wordTo: r.wordTo,
                    imlaei: r.imlaei,
                    kind: kind,
                    standard: r.standard,
                    mushaf: r.mushaf,
                    markFrom: r.markFrom,
                    markTo: r.markTo,
                    basis: basis,
                    reviewed: r.reviewed
                )
            },
            rewayahReadings: tab.rewayahReadings.map(Self.mapWordReadingSlot),
            transliteration: tab.transliteration
        )
    }

    func getWordStudyBooksTab(verseKeys: [BayaanCoreModels.VerseKey]) -> WordStudyBooksTabModel {
        let ffiKeys = verseKeys.map { BayaanFFI.VerseKey(surah: $0.surah, ayah: $0.ayah) }
        guard let tab = try? rust.rawEngine.getWordStudyBooksTab(verseKeys: ffiKeys) else {
            return WordStudyBooksTabModel(verseKeys: verseKeys, books: [])
        }
        return WordStudyBooksTabModel(
            verseKeys: tab.verseKeys.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
            books: tab.books.map(Self.mapIrabBookPassages)
        )
    }

    func searchAllRoots(query: String?) -> [QuranRootModel] {
        guard let all = try? rust.rawEngine.searchAllRoots() else { return [] }
        let trimmed = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let filtered = trimmed.isEmpty ? all : all.filter { $0.root.contains(trimmed) }
        return filtered.map { QuranRootModel(id: $0.id, root: $0.root, words: $0.words, ayahs: $0.ayahs) }
    }

    func searchRootLemmas(rootId: UInt32) -> [QuranRootLemmaModel] {
        guard let lemmas = try? rust.rawEngine.searchRootLemmas(rootId: rootId) else { return [] }
        return lemmas.map {
            QuranRootLemmaModel(
                id: $0.id,
                rootId: $0.rootId,
                lemma: $0.lemma,
                words: $0.words,
                ayahs: $0.ayahs,
                postings: $0.postings
            )
        }
    }

    func searchRootById(rootId: UInt32, lemmaId: UInt32?) -> RootSearchHitsModel? {
        guard let ffi = try? rust.rawEngine.searchRootById(rootId: rootId, lemmaId: lemmaId) else {
            return nil
        }
        return mapRootSearchHits(ffi)
    }

    func searchRoot(rootText: String) -> RootSearchHitsModel? {
        guard let ffi = try? rust.rawEngine.searchRoot(rootText: rootText) else {
            return nil
        }
        return mapRootSearchHits(ffi)
    }

    private func mapRootSearchHits(_ ffi: BayaanFFI.FfiRootSearchHits) -> RootSearchHitsModel {
        let root = QuranRootModel(
            id: ffi.root.id,
            root: ffi.root.root,
            words: ffi.root.words,
            ayahs: ffi.root.ayahs
        )
        let lemmas = ffi.lemmas.map { l in
            QuranRootLemmaModel(
                id: l.id,
                rootId: l.rootId,
                lemma: l.lemma,
                words: l.words,
                ayahs: l.ayahs,
                postings: ""
            )
        }
        let hits = ffi.hits.map { h -> BayaanCoreModels.SearchHit in
            let vk = BayaanCoreModels.VerseKey(surah: h.verseKey.surah, ayah: h.verseKey.ayah)
            let page = (try? rust.pageForVerse(script: .madani1421, verseKey: vk)) ?? 1
            return BayaanCoreModels.SearchHit(
                verseKey: vk,
                arabicSnippet: h.snippet ?? "",
                translationSnippet: "",
                pageNumber: page,
                score: h.score
            )
        }
        return RootSearchHitsModel(root: root, lemmas: lemmas, hits: hits)
    }

    func getAyahTheme(verseKey: BayaanCoreModels.VerseKey) -> AyahThemeInfo {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        if let first = try? rust.rawEngine.themesForVerse(verseKey: ffiKey).first {
            return AyahThemeInfo(
                verseKey: verseKey,
                themeTitle: first.theme,
                summary: "Passage \(first.surahNumber):\(first.ayahFrom)–\(first.ayahTo) (\(first.totalAyahs) ayahs)",
                surahId: first.surahNumber,
                ayahFrom: first.ayahFrom,
                ayahTo: first.ayahTo,
                tags: first.keywords,
                relatedVerses: [verseKey]
            )
        }
        return AyahThemeInfo(
            verseKey: verseKey,
            themeTitle: "",
            summary: "",
            surahId: verseKey.surah,
            ayahFrom: verseKey.ayah,
            ayahTo: verseKey.ayah,
            tags: [],
            relatedVerses: [verseKey]
        )
    }

    func getVerseArabicText(
        verseKey: BayaanCoreModels.VerseKey,
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId
    ) -> String {
        (try? rust.verseArabicText(rewayah: rewayah, verseKey: verseKey)) ?? ""
    }

    /// CRITICAL: Always derive word audio URL strictly from 1-based word-only `wordPosition` via Rust
    /// `wordAudioUrl` (NEVER pass through DB's broken total-token `audio_url`!).
    func buildWbwAudioUrl(verseKey: BayaanCoreModels.VerseKey, wordPosition: UInt16, explicitUrl: String?) -> String {
        _ = explicitUrl
        return (try? BayaanFFI.wordAudioUrl(surah: verseKey.surah, ayah: verseKey.ayah, wordPosition: wordPosition))
            ?? (try? rust.buildWbwWordAudioUrl(surah: verseKey.surah, ayah: verseKey.ayah, position: wordPosition))
            ?? ""
    }

    func setVerseHighlight(verseKey: BayaanCoreModels.VerseKey, swatchKeyOrHex: String, pageNumber: UInt16?) {
        let color: FfiHighlightColor = switch swatchKeyOrHex.lowercased() {
        case "green", "#b8f0c0": .green
        case "blue", "#b0d4ff": .blue
        case "orange", "#ffd4b0": .orange
        case "purple", "#d4b0ff": .purple
        default: .yellow
        }
        _ = try? rust.setVerseHighlightColor(
            id: "hl-\(verseKey.keyString)",
            verseKey: verseKey,
            color: color,
            pageNumber: pageNumber,
            nowMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
    }

    func removeHighlight(verseKey: BayaanCoreModels.VerseKey) {
        _ = try? rust.deleteHighlightsForVerse(verseKey: verseKey)
    }

    func getAvailableReciters() -> [ReciterOptionModel] {
        guard let rows = try? rust.searchReciters(query: nil, rewayahFilter: nil, styleFilter: nil, favoritesOnly: false) else {
            return []
        }
        return rows.map { rec in
            let stream = rec.rewayat.first(where: \.hasTimestamps) ?? rec.rewayat.first
            return ReciterOptionModel(
                id: rec.id,
                name: rec.name,
                style: stream?.rawStyle ?? "Murattal",
                rewayahId: stream?.id ?? "hafs",
                audioServerUrl: stream?.serverUrl ?? "",
                hasTimestamps: stream?.hasTimestamps ?? rec.hasFollowAlongTimestamps
            )
        }
    }
}
