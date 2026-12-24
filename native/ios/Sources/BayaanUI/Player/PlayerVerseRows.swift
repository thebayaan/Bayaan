import BayaanCoreModels
import SwiftUI

// MARK: - Verse Rows

/// The mushaf settings the verse list draws its text with (`QuranView/index.tsx:348`).
struct PlayerTextStyle: Equatable, Sendable {
    var renderer: MushafRenderer = .dkV1
    var weight: MushafTextWeight = .normal
    var tajweed = false
    var allahNames: AllahNameHighlightPalette?
    var differences = false
    /// Nil hides the transliteration line, which spells the Hafs reading only.
    var transliterationSize: CGFloat?
    var wordMeaning = true
    var wordTransliteration = false

    @MainActor
    static func load(
        engine: any BayaanEngineProtocol,
        rewayah: RewayahId,
        tajweedEnabled: Bool
    ) -> PlayerTextStyle {
        let settings = try? engine.getAppSettings()
        var style = PlayerTextStyle()
        style.renderer = .from(script: FullPlayerView.readerScript(settings))
        style.tajweed = tajweedEnabled && rewayah == .hafs
        if let settings {
            switch settings.arabicTextWeight.lowercased() {
            case "bold": style.weight = .bold
            case "medium": style.weight = .medium
            default: style.weight = .normal
            }
            style.allahNames = AllahNameHighlightPalette(rawValue: settings.allahNameHighlightColor.rawValue)
            style.differences = settings.rewayahHighlightsEnabled && rewayah != .hafs && rewayah == settings.rewayah
        }
        let language = engine.currentLanguage()
        let aids = (try? engine.getReadingAidsForLanguage(language))
            ?? engine.defaultReadingAidsForLanguage(language)
        style.wordMeaning = aids.wbwShowTranslation
        style.wordTransliteration = rewayah == .hafs && aids.wbwShowTransliteration
        if rewayah == .hafs && aids.showTransliteration {
            let saved = (try? engine.getPreference(key: MushafReaderStore.transliterationFontSizePrefKey))
                .flatMap { Int($0) }
            style.transliterationSize = MushafReaderStore.actualFontSize(forDisplayLevel: saved ?? 3)
        }
        return style
    }

    /// Width of the stroke the mushaf thickens a heavier weight with (`skiaTextWeight.ts`).
    func strokeWidth(fontSize: CGFloat) -> CGFloat {
        switch weight {
        case .normal: return 0
        case .medium: return max(0.25, fontSize * 0.015)
        case .bold: return max(0.45, fontSize * 0.028)
        }
    }
}

/// Coloured and tinted parts of one DigitalKhatt word, in Unicode scalar offsets of the word.
struct PlayerWordDecoration: Equatable, Sendable {
    var tajweed: [LineTajweedSpanModel] = []
    var allahNames: [AllahNameSpanModel] = []
    var isDifferent = false
}

/// What the rows of one surah and rewayah gain from the reader's settings, by DigitalKhatt word id.
struct PlayerVerseOverlays: Equatable, Sendable {
    var key = ""
    var words: [UInt32: PlayerWordDecoration] = [:]
    var transliterations: [String: String] = [:]
    /// Offsets in `defaultVerseModeBasmallah`.
    var basmalaTajweed: [LineTajweedSpanModel] = []
}


struct PlayerVerseMarks: Equatable, Sendable {
    var isBookmarked = false
    var hasNote = false
    var highlight: HighlightColorKind?
}

enum PlayerVerseRows {
    enum Load: Sendable {
        case loading
        case ready(key: String, verses: [PlayerRewayahVerseModel], basmala: String)
        case failed(key: String)

        /// The rows of another surah or rewayah are never shown while `key` loads.
        func current(for key: String) -> Load {
            switch self {
            case .loading: return .loading
            case let .ready(loadedKey, _, _), let .failed(loadedKey):
                return loadedKey == key ? self : .loading
            }
        }
    }

    static func key(surah: UInt16, rewayah: RewayahId) -> String {
        "\(surah)|\(rewayah.rawValue)"
    }

    /// Every rewayah, Hafs included, is drawn from its DigitalKhatt words. The word-by-word
    /// database encodes tanween for another font and has lost letters in 55 words.
    static func load(
        engine: any BayaanEngineProtocol,
        studyService: (any MushafStudyDataSource)?,
        surah: UInt16,
        rewayah: RewayahId
    ) -> Load {
        let key = key(surah: surah, rewayah: rewayah)
        guard let verses = try? engine.playerRewayahSurahVerses(rewayah: rewayah, surah: surah),
              !verses.isEmpty
        else { return .failed(key: key) }
        let basmala = basmalaText(engine: engine, studyService: studyService, surah: surah, rewayah: rewayah)
        return .ready(key: key, verses: verses, basmala: basmala)
    }

    /// The basmala above the surah in the rewayah's own spelling (`BasmalaHeader.tsx:237`),
    /// empty for al-Fatihah and at-Tawbah.
    static func basmalaText(
        engine: any BayaanEngineProtocol,
        studyService: (any MushafStudyDataSource)?,
        surah: UInt16,
        rewayah: RewayahId
    ) -> String {
        guard surah != 1, surah != 9 else { return "" }
        if rewayah != .hafs, let studyService {
            return studyService.getRewayahBasmalaText(rewayah: rewayah, surah: surah)
        }
        return (try? engine.verseArabicText(rewayah: rewayah, verseKey: VerseKey(surah: 1, ayah: 1))) ?? ""
    }

    /// The word whose Word Study is open keeps a box until the sheet closes (`VerseItem.tsx`). The
    /// unnumbered basmala's words open Word Study alone, so a verse row's word is never one of them.
    static func isStudied(_ word: WbwWord, by payload: VerseSelectionPayload?, inBasmala: Bool) -> Bool {
        guard let payload, payload.initialScreen == .words, payload.wordStudyOnly == inBasmala else { return false }
        return payload.verseKey == word.verseKey && payload.wordPosition == word.position
    }

    struct WordSlot: Hashable {
        let verseKey: VerseKey
        let position: UInt16
    }

    /// Meanings (or another word-by-word `field`) by Hafs verse and word position: a rewayah
    /// verse can hold words of several Hafs verses, and positions restart in each of them.
    static func glosses(
        for words: [WbwWord],
        field: KeyPath<WbwWord, String> = \.translation,
        lookup: (VerseKey) -> [WbwWord]
    ) -> [WordSlot: String] {
        var result: [WordSlot: String] = [:]
        for verseKey in Set(words.map(\.verseKey)) {
            for word in lookup(verseKey) {
                result[WordSlot(verseKey: verseKey, position: word.position)] = word[keyPath: field]
            }
        }
        return result
    }

    /// The Hafs verses the notice over a rewayah row's word by word names, which is Hafs data:
    /// nil when the row is exactly one Hafs verse (`verseUnitRows.ts` `wordByWordNotice`).
    static func wordByWordHafsKeys(
        of row: PlayerRewayahVerseModel,
        holders: [VerseKey: [String]]
    ) -> String? {
        let keys = hafsKeys(of: row)
        if keys.count == 1, keys[0].keyString == row.unitKey, (holders[keys[0]]?.count ?? 1) == 1 {
            return nil
        }
        return keys.map(\.keyString).joined(separator: ", ")
    }

    static func hafsKeys(of row: PlayerRewayahVerseModel) -> [VerseKey] {
        let parsed = row.hafsKeys.compactMap { try? VerseKey.parse($0) }
        return parsed.isEmpty ? [row.verseKey] : parsed
    }

    /// A stretch of one row's translation: the Hafs verses the row shows the translation of,
    /// then the note for a Hafs verse the rewayah divides between rows.
    struct TranslationPart: Equatable {
        var keys: [VerseKey] = []
        var dividedKey: VerseKey?
        var dividedBetween: [String] = []
    }

    /// The numbered rows holding words of each Hafs verse, in reading order.
    static func translationHolders(of rows: [PlayerRewayahVerseModel]) -> [VerseKey: [String]] {
        var holders: [VerseKey: [String]] = [:]
        for row in rows where !row.isUnnumberedBasmala {
            for key in hafsKeys(of: row) {
                holders[key, default: []].append(row.unitKey ?? row.rowKey)
            }
        }
        return holders
    }

    /// Rust says which row shows a Hafs verse's translation and which verses are divided;
    /// `holders` names the rows in the note under a divided one.
    static func translationParts(
        of row: PlayerRewayahVerseModel,
        holders: [VerseKey: [String]]
    ) -> [TranslationPart] {
        var parts: [TranslationPart] = []
        var part = TranslationPart()
        for source in row.translationParts {
            guard let key = try? VerseKey.parse(source.hafsKey) else { continue }
            if source.ownedHere {
                part.keys.append(key)
            }
            if source.shared {
                part.dividedKey = key
                part.dividedBetween = holders[key] ?? []
                parts.append(part)
                part = TranslationPart()
            }
        }
        if !part.keys.isEmpty {
            parts.append(part)
        }
        return parts
    }

    static func label(of row: PlayerRewayahVerseModel) -> String {
        row.displayLabel ?? row.unitKey ?? row.verseKey.keyString
    }

    /// Verse actions of the row's own verse; with a word, Word Study at that word of its Hafs verse.
    static func studyPayload(
        for row: PlayerRewayahVerseModel,
        rewayah: RewayahId,
        word: WbwWord? = nil
    ) -> VerseSelectionPayload {
        let hafsKeys = hafsKeys(of: row)
        let label = label(of: row)
        return VerseSelectionPayload(
            verseKey: word?.verseKey ?? hafsKeys[0],
            wordPosition: word?.position,
            rewayah: rewayah,
            unitKeys: [row.unitKey ?? label],
            hafsKeys: hafsKeys,
            rangeLabel: label,
            initialScreen: word == nil ? .hub : .words
        )
    }

    /// Marks by row key (`unitAnnotations.ts`). Stored keys are Hafs anchors: "S:A", or "S:A:W"
    /// for a rewayah verse that starts inside a Hafs verse.
    static func marks(
        for rows: [PlayerRewayahVerseModel],
        annotations: SurahAnnotationsBundleModel,
        rewayah: RewayahId
    ) -> [String: PlayerVerseMarks] {
        var marks: [String: PlayerVerseMarks] = [:]
        let notes = annotations.notes.filter {
            !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        for row in rows where !row.isUnnumberedBasmala {
            var rowMarks = PlayerVerseMarks()
            var bestRank = -1
            rowMarks.isBookmarked = annotations.bookmarks.contains {
                isMarked(row, byAnchor: $0.verseKey, savedIn: $0.rewayahId, shownIn: rewayah)
            }
            rowMarks.hasNote = notes.contains { note in
                let anchors = note.verseKeys.isEmpty ? [note.verseKey] : note.verseKeys
                return anchors.contains {
                    isMarked(row, byAnchor: $0, savedIn: note.rewayahId, shownIn: rewayah)
                }
            }
            for highlight in annotations.highlights
            where isMarked(row, byAnchor: highlight.verseKey, savedIn: highlight.rewayahId, shownIn: rewayah) {
                // The colour saved for this very verse wins over one saved for a Hafs verse it shares.
                let rank: Int
                if highlight.rewayahId == rewayah {
                    rank = highlight.verseKey == row.hafsAnchor ? 3 : 2
                } else {
                    rank = highlight.rewayahId == .hafs ? 1 : 0
                }
                if rank > bestRank {
                    bestRank = rank
                    rowMarks.highlight = highlight.color
                }
            }
            if rowMarks != PlayerVerseMarks() {
                marks[row.rowKey] = rowMarks
            }
        }
        return marks
    }

    /// Reads from Rust; call it off the main thread.
    static func overlays(
        engine: any BayaanEngineProtocol,
        studyService: any MushafStudyDataSource,
        rows: [PlayerRewayahVerseModel],
        surah: UInt16,
        rewayah: RewayahId,
        style: PlayerTextStyle,
        darkMode: Bool
    ) -> PlayerVerseOverlays {
        var result = PlayerVerseOverlays(key: key(surah: surah, rewayah: rewayah))
        if style.tajweed {
            result.basmalaTajweed = studyService.getVerseTajweedSpans(
                verseKey: VerseKey(surah: 1, ayah: 1),
                text: defaultVerseModeBasmallah,
                darkMode: darkMode
            )
        }
        if style.transliterationSize != nil {
            for row in rows {
                let text = studyService.getVerseTransliteration(verseKey: row.verseKey)
                if !text.isEmpty { result.transliterations[row.rowKey] = text }
            }
        }
        guard style.tajweed || style.allahNames != nil || style.differences,
              let first = rows.first,
              let last = rows.last,
              let startPage = try? engine.pageForVerse(script: .madani1421, verseKey: first.verseKey),
              let lastPage = try? engine.pageForVerse(
                  script: .madani1421,
                  verseKey: hafsKeys(of: last).last ?? last.verseKey
              )
        else { return result }
        // The last verse can run onto the next page.
        let endPage = max(startPage, min(lastPage + 1, MushafRenderer.totalPagesAllRenderers))

        if style.tajweed || style.allahNames != nil {
            let pages = studyService.getVerseByVersePageRange(
                script: .madani1421,
                rewayah: rewayah,
                startPage: startPage,
                endPage: endPage,
                darkMode: darkMode,
                tajweedEnabled: style.tajweed
            )
            for page in pages {
                for verse in page.verses {
                    addDecorations(of: verse, surah: surah, style: style, to: &result.words)
                }
            }
        }
        if style.differences {
            for page in startPage...endPage {
                let diffs = studyService.getPageRewayahDiffs(script: .madani1421, rewayah: rewayah, page: page)
                let layout = {
                    studyService.loadPageForRenderer(renderer: .dkV2, rewayah: rewayah, page: page)?.layout
                }
                addDifferences(diffs, layout: layout, surah: surah, to: &result.words)
            }
        }
        return result
    }

    static func addDecorations(
        of verse: ReadingVerseProjectionModel,
        surah: UInt16,
        style: PlayerTextStyle,
        to words: inout [UInt32: PlayerWordDecoration]
    ) {
        for word in verse.readingWords where !word.isAyahEnd && word.verseKey.surah == surah {
            var decoration = PlayerWordDecoration()
            if style.tajweed {
                let sliced = TajweedSpanRenderer.sliceTajweedSpans(
                    verse.tajweedSpans,
                    startChar: word.startChar,
                    endChar: word.endChar
                )
                decoration.tajweed = sliced.isEmpty ? word.tajweedSpans : sliced
            }
            if style.allahNames != nil {
                decoration.allahNames = TajweedSpanRenderer.sliceAllahSpans(
                    verse.allahNameSpans,
                    startChar: word.startChar,
                    endChar: word.endChar
                )
            }
            if decoration != PlayerWordDecoration() {
                words[word.wordId] = decoration
            }
        }
    }

    /// "Show differences": whole words tinted, silah letters coloured (`verseOverlays.ts`).
    static func addDifferences(
        _ diffs: PageRewayahDiffsModel,
        layout: () -> PageLayout?,
        surah: UInt16,
        to words: inout [UInt32: PlayerWordDecoration]
    ) {
        for diff in diffs.wordDiffs where diff.verseKey.surah == surah {
            words[diff.wordId, default: PlayerWordDecoration()].isDifferent = true
        }
        guard !diffs.silahSpans.isEmpty, let layout = layout() else { return }
        // Silah offsets count along the page line, its words joined by one space.
        var wordStarts: [UInt32: UInt32] = [:]
        for line in layout.lines {
            var cursor: UInt32 = 0
            for (index, word) in line.words.enumerated() {
                if index > 0 { cursor += 1 }
                wordStarts[word.id] = cursor
                cursor += UInt32(word.text.unicodeScalars.count)
            }
        }
        for span in diffs.silahSpans where span.verseKey.surah == surah {
            guard let start = wordStarts[span.wordId], span.startChar >= start else { continue }
            words[span.wordId, default: PlayerWordDecoration()].tajweed.append(
                LineTajweedSpanModel(
                    ruleKey: TajweedRule.silah.rawValue,
                    colorHex: "#8A4FFF",
                    colorArgb: span.colorArgb,
                    startChar: span.startChar - start,
                    endChar: span.endChar - start
                )
            )
        }
    }

    /// The word decorations moved to their places in the verse's text.
    static func verseDecoration(
        text: String,
        words: [WbwWord],
        decorations: [UInt32: PlayerWordDecoration]
    ) -> (spans: PlayerWordDecoration, differences: [Range<Int>]) {
        var spans = PlayerWordDecoration()
        var differences: [Range<Int>] = []
        guard !decorations.isEmpty else { return (spans, differences) }
        let scalars = Array(text.unicodeScalars)
        var cursor = 0
        for word in words {
            let letters = Array(word.textUthmani.unicodeScalars)
            guard !letters.isEmpty,
                  let start = stride(from: cursor, through: scalars.count - letters.count, by: 1)
                      .first(where: { scalars[$0..<($0 + letters.count)].elementsEqual(letters) })
            else { continue }
            cursor = start + letters.count
            guard let decoration = decorations[word.id] else { continue }
            let offset = UInt32(start)
            spans.tajweed += decoration.tajweed.map {
                LineTajweedSpanModel(
                    ruleKey: $0.ruleKey,
                    colorHex: $0.colorHex,
                    colorArgb: $0.colorArgb,
                    startChar: $0.startChar + offset,
                    endChar: $0.endChar + offset
                )
            }
            spans.allahNames += decoration.allahNames.map {
                AllahNameSpanModel(
                    startByte: 0,
                    endByte: 0,
                    startChar: $0.startChar + offset,
                    endChar: $0.endChar + offset
                )
            }
            if decoration.isDifferent {
                differences.append(start..<cursor)
            }
        }
        return (spans, differences)
    }

    private static func isMarked(
        _ row: PlayerRewayahVerseModel,
        byAnchor anchor: String,
        savedIn savedRewayah: RewayahId,
        shownIn rewayah: RewayahId
    ) -> Bool {
        if rewayah == .hafs { return anchor == row.rowKey }
        let parts = anchor.split(separator: ":")
        guard parts.count >= 2 else { return false }
        let hafsKey = "\(parts[0]):\(parts[1])"
        guard row.hafsKeys.contains(hafsKey) else { return false }
        guard parts.count > 2, savedRewayah != .hafs, let word = UInt16(parts[2]) else { return true }
        return row.words.contains {
            $0.verseKey.keyString == hafsKey
                && (savedRewayah == rewayah ? $0.position == word : $0.position >= word)
        }
    }
}
