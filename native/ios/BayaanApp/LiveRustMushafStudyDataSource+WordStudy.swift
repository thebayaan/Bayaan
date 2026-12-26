import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import Foundation

extension LiveRustMushafStudyDataSource {
    public func getWbwWords(verseKey: BayaanCoreModels.VerseKey, language: BayaanCoreModels.LanguageCode) -> [BayaanCoreModels.WbwWord] {
        rustEngine.wbwForVerse(verseKey: verseKey, language: language)
    }

    public func getWordStudy(verseKey: BayaanCoreModels.VerseKey) -> WordStudyBundleModel {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        let irabWords: [IrabWordModel] = ((try? rustEngine.rawEngine.irabForVerse(verseKey: ffiKey)) ?? []).map { w in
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
        }
        let irabPassages: [IrabPassageModel] = ((try? rustEngine.rawEngine.irabPassagesForVerse(verseKey: ffiKey)) ?? []).map { p in
            IrabPassageModel(
                id: p.id,
                bookId: p.bookId,
                bookNameAr: p.bookNameAr,
                authorAr: p.authorAr,
                part: p.part,
                page: p.page,
                text: p.text
            )
        }
        let gharib: [GharibEntryModel] = ((try? rustEngine.rawEngine.gharibForVerse(verseKey: ffiKey)) ?? []).map { g in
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
        }
        let rasm: [RasmNoteModel] = ((try? rustEngine.rawEngine.rasmForVerse(verseKey: ffiKey)) ?? []).map { r in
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
        }
        // Populate classical I'rab, Gharib, and Rasm source citations directly from Rust DBs.
        // Each SQLite DB (`gharib-v1.db`, `rasm-v1.db`, `irab-v1.db`) has its own independent
        // `id` sequence starting at 1, so deduplicate strictly per `(sourceKind, id)` so no
        // Rasm or I'rab source citation is ever silently dropped on ID collision with Gharib.
        // Keep Gharib sources first so any legacy ID-only lookup resolves Gharib deterministically.
        struct SourceDedupKey: Hashable {
            let kind: UInt8
            let id: UInt32
        }
        var seenKeys: Set<SourceDedupKey> = []
        var sources: [WordStudySourceModel] = []
        for s in getGharibSources() where seenKeys.insert(SourceDedupKey(kind: 0, id: s.id)).inserted {
            sources.append(s)
        }
        for s in getRasmSources() where seenKeys.insert(SourceDedupKey(kind: 1, id: s.id)).inserted {
            sources.append(s)
        }
        for (idx, passage) in irabPassages.enumerated() where seenKeys.insert(SourceDedupKey(kind: 2, id: passage.bookId)).inserted {
            sources.append(
                WordStudySourceModel(
                    id: passage.bookId,
                    ord: UInt32(idx),
                    nameAr: passage.bookNameAr,
                    nameEn: passage.bookNameAr,
                    authorAr: passage.authorAr,
                    authorEn: passage.authorAr
                )
            )
        }
        return WordStudyBundleModel(
            verseKey: verseKey,
            irabWords: irabWords,
            irabPassages: irabPassages,
            gharibEntries: gharib,
            rasmNotes: rasm,
            sources: sources
        )
    }

    public func getSimilarVerses(verseKey: BayaanCoreModels.VerseKey) -> [SimilarVerseGroupModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let groups = try? rustEngine.rawEngine.similarVerses(verseKey: ffiKey) else {
            return []
        }
        return groups.map { g in
            SimilarVerseGroupModel(
                sourceVerseKey: BayaanCoreModels.VerseKey(surah: g.sourceVerseKey.surah, ayah: g.sourceVerseKey.ayah),
                phraseId: g.phraseId,
                sourceFrom: g.sourceFrom,
                sourceTo: g.sourceTo,
                surahsCount: g.surahsCount,
                ayahsCount: g.ayahsCount,
                matches: g.matches.map { m in
                    SimilarVerseMatchModel(
                        matchedVerseKey: BayaanCoreModels.VerseKey(surah: m.matchedVerseKey.surah, ayah: m.matchedVerseKey.ayah),
                        matchedWordsCount: m.matchedWordsCount,
                        coverage: m.coverage,
                        score: m.score,
                        wordRanges: m.wordRanges.map { WordRangeModel(fromWord: $0.from, toWord: $0.to) }
                    )
                }
            )
        }
    }

    // MARK: - M2 Separate 'similar' & 'phrases', Word Study 'words'/'books', Readings & Roots

    public func getSimilarVerseMatches(verseKey: BayaanCoreModels.VerseKey, minScore: UInt16) -> [SimilarVerseMatchModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let matches = try? rustEngine.rawEngine.studySimilarVerses(verseKey: ffiKey, minScore: minScore) else {
            return []
        }
        return matches.map(Self.mapSimilarMatch)
    }

    public func getSharedPhrases(verseKey: BayaanCoreModels.VerseKey) -> [SharedPhraseGroupModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let groups = try? rustEngine.rawEngine.studySharedPhrases(verseKey: ffiKey) else {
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

    public func getMushafWordSlots(
        verseKey: BayaanCoreModels.VerseKey,
        rewayah: BayaanCoreModels.RewayahId
    ) -> [SharedPhraseText.Slot] {
        let words = try? rustEngine.rawEngine.mushafVerseWords(
            script: .madani1421,
            rewayah: Self.toFfiRewayah(rewayah),
            verseKey: BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        )
        return (words ?? []).map { SharedPhraseText.Slot(position: $0.position, text: $0.text) }
    }

    public func hasSimilarVerses(verseKey: BayaanCoreModels.VerseKey) -> Bool {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        return (try? rustEngine.rawEngine.studyHasSimilarVerses(verseKey: ffiKey)) ?? false
    }

    public func hasSharedPhrases(verseKey: BayaanCoreModels.VerseKey) -> Bool {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        return (try? rustEngine.rawEngine.studyHasSharedPhrases(verseKey: ffiKey)) ?? false
    }

    public func getIrabBooks() -> [IrabBookInfoModel] {
        guard let books = try? rustEngine.rawEngine.irabBooks() else { return [] }
        return books.map { IrabBookInfoModel(id: $0.id, nameAr: $0.nameAr, authorAr: $0.authorAr) }
    }

    public func getIrabBookPassages(verseKeys: [BayaanCoreModels.VerseKey]) -> [IrabBookPassagesModel] {
        let ffiKeys = verseKeys.map { BayaanFFI.VerseKey(surah: $0.surah, ayah: $0.ayah) }
        guard let list = try? rustEngine.rawEngine.irabBookPassagesForVerses(verseKeys: ffiKeys) else {
            return []
        }
        return list.map(Self.mapIrabBookPassages)
    }

    public func getGharibSources() -> [WordStudySourceModel] {
        guard let sources = try? rustEngine.rawEngine.gharibSources() else { return [] }
        return sources.map(Self.mapWordStudySource)
    }

    public func getRasmSources() -> [WordStudySourceModel] {
        guard let sources = try? rustEngine.rawEngine.rasmSources() else { return [] }
        return sources.map(Self.mapWordStudySource)
    }

    public func getVerseReadings(verseKey: BayaanCoreModels.VerseKey) -> [WordReadingSlotModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let slots = try? rustEngine.rawEngine.mushafVerseReadings(verseKey: ffiKey) else {
            return []
        }
        return slots.map(Self.mapWordReadingSlot)
    }

    public func getVerseTransliteration(verseKey: BayaanCoreModels.VerseKey) -> String {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        return (try? rustEngine.rawEngine.getVerseTransliteration(verseKey: ffiKey)) ?? ""
    }

    public func getVerseTransliterationMarkup(verseKey: BayaanCoreModels.VerseKey) -> String {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        return (try? rustEngine.rawEngine.getVerseTransliterationMarkup(verseKey: ffiKey)) ?? ""
    }

    public func getWordStudyWordsTab(
        verseKey: BayaanCoreModels.VerseKey,
        language: BayaanCoreModels.LanguageCode?
    ) -> WordStudyWordsTabModel {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        let ffiLang = language.map(Self.toFfiLanguage)
        guard let tab = try? rustEngine.rawEngine.getWordStudyWordsTab(verseKey: ffiKey, language: ffiLang) else {
            return WordStudyWordsTabModel(verseKey: verseKey, wordsLoadFailed: true, irabLoadFailed: true)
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
            transliteration: tab.transliteration,
            wordsLoadFailed: tab.wbwWords.isEmpty && StudyRead.fails {
                try rustEngine.rawEngine.wbwForVerse(verseKey: ffiKey, language: ffiLang)
            },
            irabLoadFailed: tab.irabWords.isEmpty && StudyRead.fails {
                try rustEngine.rawEngine.irabForVerse(verseKey: ffiKey)
            }
        )
    }

    public func getWordStudyBooksTab(verseKeys: [BayaanCoreModels.VerseKey]) -> WordStudyBooksTabModel {
        let ffiKeys = verseKeys.map { BayaanFFI.VerseKey(surah: $0.surah, ayah: $0.ayah) }
        guard let tab = try? rustEngine.rawEngine.getWordStudyBooksTab(verseKeys: ffiKeys) else {
            return WordStudyBooksTabModel(verseKeys: verseKeys, books: [], loadFailed: true)
        }
        // With no database at all the engine answers with no books; reading a verse's i'rab then fails.
        let failed = tab.books.isEmpty && ffiKeys.prefix(1).contains { key in
            StudyRead.fails { try rustEngine.rawEngine.irabForVerse(verseKey: key) }
        }
        return WordStudyBooksTabModel(
            verseKeys: tab.verseKeys.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
            books: tab.books.map(Self.mapIrabBookPassages),
            loadFailed: failed
        )
    }

    public func searchAllRoots(query: String?) -> [QuranRootModel] {
        guard let all = try? rustEngine.rawEngine.searchAllRoots() else { return [] }
        let trimmed = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let filtered = trimmed.isEmpty ? all : all.filter { $0.root.contains(trimmed) }
        return filtered.map { QuranRootModel(id: $0.id, root: $0.root, words: $0.words, ayahs: $0.ayahs) }
    }

    public func searchRootLemmas(rootId: UInt32) -> [QuranRootLemmaModel] {
        guard let lemmas = try? rustEngine.rawEngine.searchRootLemmas(rootId: rootId) else { return [] }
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

    public func searchRootById(rootId: UInt32, lemmaId: UInt32?) throws -> RootSearchHitsModel? {
        mapRootSearchHits(try rustEngine.rawEngine.searchRootById(rootId: rootId, lemmaId: lemmaId))
    }

    public func searchRoot(rootText: String) throws -> RootSearchHitsModel? {
        try rustEngine.rawEngine.searchRoot(rootText: rootText).map { mapRootSearchHits($0) }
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
            return BayaanCoreModels.SearchHit(
                verseKey: vk,
                arabicSnippet: h.snippet ?? "",
                translationSnippet: "",
                // Not read on the root screen, and one root can have well over a thousand hits.
                pageNumber: 1,
                score: h.score,
                matches: h.matches.map {
                    BayaanCoreModels.SearchMatchSpanModel(position: $0.position, length: $0.length)
                }
            )
        }
        return RootSearchHitsModel(root: root, lemmas: lemmas, hits: hits)
    }
}
