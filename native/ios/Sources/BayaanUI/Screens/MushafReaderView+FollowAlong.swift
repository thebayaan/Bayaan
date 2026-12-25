import BayaanCoreModels
import SwiftUI

extension MushafReaderView {
    /// Returns `true` iff `token` contains at least one Arabic base letter (filtering out standalone
    /// Uthmani waqf/pause marks like `ۖ`, `ۗ`, `ۘ`, `ۙ`, `ۚ`, `ۛ`, `ۜ`, `۞`, `۩`, and ayah-end medallions).
    public nonisolated static func containsArabicBaseLetter(_ token: Substring) -> Bool {
        token.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (v >= 0x0621 && v <= 0x063A)
                || (v >= 0x0641 && v <= 0x064A)
                || (v >= 0x066E && v <= 0x066F)
                || (v >= 0x0671 && v <= 0x06D3)
                || (v >= 0x06FA && v <= 0x06FF)
        }
    }

    /// Splits a Hafs verse string into canonical Quran words, excluding standalone Uthmani pause marks.
    public nonisolated static func tokenizeQuranWords(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace)
            .filter(containsArabicBaseLetter)
            .map(String.init)
    }

    /// Builds a cross-surah follow-along passage anchored at the current Mushaf page:
    /// - Prepends leading words of a split top-of-page ayah (`firstWord.position > 1`) so word indices align with Rust.
    /// - Extends by `extensionAyat` (default `PASSAGE_AYAT = 10`) ayahs **beyond** the last ayah on the page,
    ///   even on pages that already contain `>= 10` ayahs (e.g. Juz 29–30).
    /// - Excludes standalone Uthmani pause marks (`ۖ`..`ۜ`) so word counts stay synchronized with `ref-v3.json`.
    public nonisolated static func buildFollowAlongPassage(
        pageWords: [(verseKey: VerseKey, position: UInt16, text: String)],
        extensionAyat: Int = 10,
        fetchAyahWords: (_ verseKey: VerseKey) -> [String]
    ) -> [HifzPassageWord] {
        let filteredPageWords = pageWords.filter { containsArabicBaseLetter(Substring($0.text)) }
        guard let firstWord = filteredPageWords.first else { return [] }

        var passage: [HifzPassageWord] = []
        var seenCoords: Set<String> = []
        passage.reserveCapacity(filteredPageWords.count + extensionAyat * 8)

        // If the page begins mid-ayah (split ayah at top of page), prepend positions `1 ..< firstWord.position`
        // so `passage` matches Rust's `startFollowSessionV1(fromSurah, fromAyah)` starting at word 0.
        if firstWord.position > 1 {
            let leadingWords = fetchAyahWords(firstWord.verseKey)
            let needed = Int(firstWord.position - 1)
            for idx in 0..<min(needed, leadingWords.count) {
                let wInAyah = UInt16(idx)
                let coord = "\(firstWord.verseKey.surah):\(firstWord.verseKey.ayah):\(wInAyah)"
                if seenCoords.insert(coord).inserted {
                    passage.append(
                        HifzPassageWord(
                            surah: firstWord.verseKey.surah,
                            ayah: firstWord.verseKey.ayah,
                            wordInAyah: wInAyah,
                            arabicText: leadingWords[idx]
                        )
                    )
                }
            }
        }

        for w in filteredPageWords {
            let wInAyah = w.position > 0 ? w.position - 1 : 0
            let coord = "\(w.verseKey.surah):\(w.verseKey.ayah):\(wInAyah)"
            if seenCoords.insert(coord).inserted {
                passage.append(
                    HifzPassageWord(
                        surah: w.verseKey.surah,
                        ayah: w.verseKey.ayah,
                        wordInAyah: wInAyah,
                        arabicText: w.text
                    )
                )
            }
        }

        // Extend seamlessly by `extensionAyat` ayahs BEYOND the last ayah on the current page
        // (supporting cross-page auto-turn and cross-surah continuation on >= 10-ayah pages!).
        let lastKey = filteredPageWords.last?.verseKey ?? firstWord.verseKey
        var seenAyat = Set(filteredPageWords.map(\.verseKey))
        var cursorSurah = lastKey.surah
        var cursorAyah = lastKey.ayah
        var addedExtensionCount = 0

        while addedExtensionCount < extensionAyat {
            let maxAyahInSurah = QuranCatalog.verseCount(forSurah: cursorSurah)
            if cursorAyah < maxAyahInSurah {
                cursorAyah += 1
            } else if cursorSurah < 114 {
                cursorSurah += 1
                cursorAyah = 1
            } else {
                break
            }
            let nextKey = VerseKey(surah: cursorSurah, ayah: cursorAyah)
            if seenAyat.insert(nextKey).inserted {
                let words = fetchAyahWords(nextKey)
                if !words.isEmpty {
                    for (wIdx, tok) in words.enumerated() {
                        let wInAyah = UInt16(wIdx)
                        let coord = "\(nextKey.surah):\(nextKey.ayah):\(wInAyah)"
                        if seenCoords.insert(coord).inserted {
                            passage.append(
                                HifzPassageWord(
                                    surah: nextKey.surah,
                                    ayah: nextKey.ayah,
                                    wordInAyah: wInAyah,
                                    arabicText: tok
                                )
                            )
                        }
                    }
                } else {
                    let coord = "\(nextKey.surah):\(nextKey.ayah):0"
                    if seenCoords.insert(coord).inserted {
                        passage.append(
                            HifzPassageWord(
                                surah: nextKey.surah,
                                ayah: nextKey.ayah,
                                wordInAyah: 0,
                                arabicText: ""
                            )
                        )
                    }
                }
                addedExtensionCount += 1
            }
        }

        return passage
    }

    private func recitationAyahWords(_ key: VerseKey) -> [String] {
        let text = (try? engine.verseArabicText(rewayah: .hafs, verseKey: key)) ?? ""
        if !text.isEmpty {
            return HifzWordText.words(of: key, in: text)
        }
        return engine.wbwForVerse(verseKey: key, language: .en)
            .map(\.textUthmani)
            .filter { Self.containsArabicBaseLetter(Substring($0)) }
    }

    /// The words on `page`, without the ayah-end signs.
    private func recitationPageWords(_ page: UInt16) -> [(verseKey: VerseKey, position: UInt16, text: String)] {
        var currentPageWords = (store.loadedPages[page]?.lines ?? [])
            .flatMap(\.words)
            .filter { !$0.isAyahEnd }
            .map { (verseKey: $0.verseKey, position: $0.position, text: $0.text) }

        if currentPageWords.isEmpty,
           let fallbackLayout = try? engine.loadPage(script: store.script, rewayah: .hafs, pageNumber: page) {
            currentPageWords = fallbackLayout.lines
                .flatMap(\.words)
                .filter { !$0.isAyahEnd }
                .map { (verseKey: $0.verseKey, position: $0.position, text: $0.text) }
        }

        if currentPageWords.isEmpty,
           let qcfPage = store.qcfPages[page] ?? store.dataSource?.qcfGetPage(pageNumber: page) {
            var ayahWordsCache: [VerseKey: [String]] = [:]
            currentPageWords = qcfPage.lines
                .flatMap(\.words)
                .filter { !$0.isAyahEnd }
                .compactMap { word -> (verseKey: VerseKey, position: UInt16, text: String)? in
                    let vk = word.verseKey
                    let tokens: [String]
                    if let cached = ayahWordsCache[vk] {
                        tokens = cached
                    } else {
                        let fetched = recitationAyahWords(vk)
                        ayahWordsCache[vk] = fetched
                        tokens = fetched
                    }
                    let idx = Int(word.position > 0 ? word.position - 1 : 0)
                    guard tokens.indices.contains(idx) else { return nil }
                    return (verseKey: vk, position: word.position, text: tokens[idx])
                }
        }
        return currentPageWords
    }

    private nonisolated static func ayat(
        of pageWords: [(verseKey: VerseKey, position: UInt16, text: String)]
    ) -> [VerseKey] {
        var seen: Set<VerseKey> = []
        return pageWords.map(\.verseKey).filter { seen.insert($0).inserted }
    }

    /// The ayahs of `page`, as a free take gets them: the first one is its hint.
    func recitationPageAyat(_ page: UInt16) -> [VerseKey] {
        Self.ayat(of: recitationPageWords(page))
    }

    /// Builds a cross-surah follow-along passage (extending `PASSAGE_AYAT = 10` ayahs beyond the
    /// current Mushaf page across surah and page boundaries per `origin/develop`).
    ///
    /// Handles QCF V4 pages cleanly even before DK `loadedPages` finishes hydrating by falling back
    /// through `engine.loadPage(...)` and `store.qcfPages[page]` (hydrated with real Hafs Arabic text
    /// rather than QCF Private-Use-Area glyph codepoints).
    func startPreparedFollowAlongOnCurrentPage(ctrl: IosRecitationController) {
        let page = store.currentPage
        let fetchAyahWords: (VerseKey) -> [String] = { recitationAyahWords($0) }
        let currentPageWords = recitationPageWords(page)

        let passage = Self.buildFollowAlongPassage(
            pageWords: currentPageWords,
            extensionAyat: 10,
            fetchAyahWords: fetchAyahWords
        )
        guard !passage.isEmpty else {
            store.showToast(
                title: RecitationL10n.tr(
                    "reader:recitation.stoppedTitle",
                    engine: engine,
                    language: language,
                    en: "Recitation stopped",
                    ar: "توقفت المتابعة"
                ),
                message: RecitationL10n.tr(
                    "reader:mushaf.pageLoadFailed",
                    engine: engine,
                    language: language,
                    en: "Unable to load this page.",
                    ar: "تعذّر تحميل هذه الصفحة."
                ),
                preset: .error
            )
            return
        }

        let pageStr = RecitationL10n.formatNumber(Int(page), engine: engine, language: language)
        let passageTitle = RecitationL10n.tr(
            "reader:search.pageWithSurah",
            params: [
                TranslationParam(key: "page", value: pageStr),
                TranslationParam(key: "surah", value: surahTitle),
            ],
            engine: engine,
            language: language,
            en: "Page {{page}} · {{surah}}",
            ar: "صفحة {{page}} · {{surah}}"
        )

        let pageAyat = Self.ayat(of: currentPageWords)

        ctrl.setCheckMistakesEnabled(store.recitationCheckMistakes)
        ctrl.setMistakeHapticsEnabled(store.recitationMistakeHaptics)
        ctrl.prepareFreeRecitation(
            title: passageTitle,
            hint: pageAyat.first,
            pageAyat: pageAyat,
            fallbackPassageWords: passage,
            hideText: store.recitationHideText,
            currentPage: page,
            script: store.script
        )
        ctrl.startRecitation()
    }
}
