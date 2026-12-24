import BayaanCoreModels
import Foundation

extension VerseStudyStore {
    // MARK: - Rust Tajweed Spans for Study Surfaces (Zero Pure-Swift Tajweed Parsing)

    /// Returns Rust-computed character-offset Tajweed spans for a single verse string.
    /// Strictly returns empty for non-Hafs rewayat.
    public func rustTajweedSpans(
        forText text: String,
        verseKey target: VerseKey? = nil,
        darkMode: Bool
    ) -> [LineTajweedSpanModel] {
        guard rewayah == .hafs, !text.isEmpty, let ds = dataSource else { return [] }
        let resolvedKey = target ?? verseKey
        let cacheKey = "v:\(resolvedKey.keyString):\(darkMode ? 1 : 0):\(text)"
        if let cached = cachedTajweedSpansByKey[cacheKey] {
            return cached
        }
        let spans = ds.getVerseTajweedSpans(verseKey: resolvedKey, text: text, darkMode: darkMode)
        cachedTajweedSpansByKey[cacheKey] = spans
        return spans
    }

    /// Returns Rust-computed QPC-aligned Tajweed spans for a single word at exact 1-based `wordPosition`
    /// within `verseKey`. Strictly returns empty for non-Hafs rewayat.
    public func rustWordTajweedSpans(
        forText text: String,
        verseKey target: VerseKey? = nil,
        wordPosition: UInt16,
        darkMode: Bool
    ) -> [LineTajweedSpanModel] {
        guard rewayah == .hafs, wordPosition > 0, !text.isEmpty, let ds = dataSource else { return [] }
        let resolvedKey = target ?? verseKey
        let cacheKey = "w:\(resolvedKey.keyString):\(wordPosition):\(darkMode ? 1 : 0):\(text)"
        if let cached = cachedTajweedSpansByKey[cacheKey] {
            return cached
        }
        let spans = ds.getWordTajweedSpans(
            verseKey: resolvedKey,
            wordPosition: wordPosition,
            text: text,
            darkMode: darkMode
        )
        cachedTajweedSpansByKey[cacheKey] = spans
        return spans
    }

    /// Returns Rust-computed Tajweed spans of `shownArabicText`: the verse of the pager screens, or else
    /// aligned across the entire active selection (`arabicText`),
    /// computing each constituent Hafs verse against its own `VerseKey` and offsetting Unicode scalar
    /// ranges across joined multi-verse previews (`2:1–3`). Strictly returns empty for non-Hafs rewayat.
    public func rustSelectionArabicTajweedSpans(darkMode: Bool) -> [LineTajweedSpanModel] {
        guard rewayah == .hafs, !shownArabicText.isEmpty, let ds = dataSource else { return [] }
        if let page = pagerPage {
            return rustTajweedSpans(forText: pagerArabicText, verseKey: page.hafsKeys.first, darkMode: darkMode)
        }
        let keysToRead = effectiveSelectionKeys
        if keysToRead.count <= 1 {
            return rustTajweedSpans(forText: arabicText, verseKey: keysToRead.first ?? verseKey, darkMode: darkMode)
        }
        let cacheKey = "sel:\(keysToRead.map(\.keyString).joined(separator: ",")):\(darkMode ? 1 : 0):\(arabicText)"
        if let cached = cachedTajweedSpansByKey[cacheKey] {
            return cached
        }
        var combined: [LineTajweedSpanModel] = []
        var scalarOffset: UInt32 = 0
        var emittedAny = false
        for vk in keysToRead {
            guard let verseText = verseArabicByKey[vk], !verseText.isEmpty else { continue }
            if emittedAny {
                scalarOffset += 1 // single " " separator used when joining `arabicText`
            }
            let verseSpans = ds.getVerseTajweedSpans(verseKey: vk, text: verseText, darkMode: darkMode)
            for span in verseSpans {
                combined.append(
                    LineTajweedSpanModel(
                        ruleKey: span.ruleKey,
                        colorHex: span.colorHex,
                        colorArgb: span.colorArgb,
                        startChar: span.startChar + scalarOffset,
                        endChar: span.endChar + scalarOffset
                    )
                )
            }
            scalarOffset += UInt32(verseText.unicodeScalars.count)
            emittedAny = true
        }
        cachedTajweedSpansByKey[cacheKey] = combined
        return combined
    }

    /// The names of Allah in `shownArabicText`; empty while the data source cannot find them.
    func shownAllahNameSpans() -> [AllahNameSpanModel] {
        (dataSource as? any VerseTextAllahNameSource)?.allahNameSpans(inText: shownArabicText) ?? []
    }

    /// Returns per-word Rust Tajweed spans keyed by exact 1-based word position for `HafsWordGridView`.
    public func rustWordTajweedSpansByPosition(darkMode: Bool) -> [UInt16: [LineTajweedSpanModel]] {
        guard rewayah == .hafs, dataSource != nil, !verseWbwWords.isEmpty else { return [:] }
        var map: [UInt16: [LineTajweedSpanModel]] = [:]
        for word in verseWbwWords {
            map[word.position] = rustWordTajweedSpans(
                forText: word.textUthmani,
                verseKey: word.verseKey,
                wordPosition: word.position,
                darkMode: darkMode
            )
        }
        return map
    }
}
