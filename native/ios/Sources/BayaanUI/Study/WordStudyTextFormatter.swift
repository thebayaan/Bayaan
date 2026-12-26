import BayaanCoreModels
import SwiftUI

// MARK: - Word Study Text & BiDi Formatting Helpers (`irabFormat.ts`, `IrabContent.tsx`, `RasmSection.tsx`)

/// Pure formatting helpers for Word Study I'rab word-reference placeholder substitution,
/// Arabic morphology chip BiDi ordering, and Rasm explanation / source citations.
public enum WordStudyTextFormatter {
    /// Returns `true` when `text` contains any Arabic-script Unicode scalar.
    public nonisolated static func containsArabicScript(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (0x0600...0x06FF).contains(v)
                || (0x0750...0x077F).contains(v)
                || (0x08A0...0x08FF).contains(v)
                || (0xFB50...0xFDFF).contains(v)
                || (0xFE70...0xFEFF).contains(v)
        }
    }

    /// Strips pause (waqf) marks (`U+06D6`–`U+06DB`), rub el hizb (`U+06DE`), and sajdah (`U+06E9`)
    /// while preserving `U+06DC` (small high seen), matching `irabFormat.ts:quotableWord`.
    public nonisolated static func quotableWord(_ text: String) -> String {
        var filtered = String.UnicodeScalarView()
        filtered.reserveCapacity(text.unicodeScalars.count)
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x06D6...0x06DB).contains(v) || v == 0x06DE || v == 0x06E9 {
                continue
            }
            filtered.append(scalar)
        }
        let cleaned = String(filtered)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned
    }

    /// What the Root button does, for a screen reader (`WordCard.tsx`).
    static func searchRootLabel(_ root: String, engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        BayaanPlayerStudyL10n.tWith(
            "sheets:wordView.morphology.searchRoot",
            params: [TranslationParam(key: "root", value: root)],
            engine: engine,
            language: language,
            en: "Search the root {{root}}",
            ar: "ابحث بالجذر {{root}}"
        )
    }

    /// A run of an i'rab or morphology line: plain text, or a quoted word with the word it quotes.
    struct RefPiece {
        let text: String
        var ref: StudyWordRef?
    }

    /// Resolves `{{W}}` (same-verse) and `{{S:A:W}}` (cross-verse) word-reference placeholders
    /// from `verseWords` or `engine.wbwForVerse(...)`, matching `irabFormat.ts:splitRefs`
    /// and `IrabContent.tsx:refText`.
    @MainActor
    public static func resolveWordRefPlaceholders(
        _ text: String,
        verseKey: VerseKey,
        verseWords: [WbwWord],
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode = .en,
        rewayah: RewayahId = .hafs
    ) -> String {
        wordRefPieces(text, verseKey: verseKey, verseWords: verseWords, engine: engine, language: language, rewayah: rewayah)
            .map(\.text)
            .joined()
    }

    /// The same line with each quoted word that `canOpen` allows as a link to it, in the accent colour.
    @MainActor
    static func resolveWordRefs(
        _ text: String,
        verseKey: VerseKey,
        verseWords: [WbwWord],
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode,
        rewayah: RewayahId = .hafs,
        linkColor: Color,
        canOpen: (StudyWordRef) -> Bool
    ) -> AttributedString {
        var result = AttributedString()
        let pieces = wordRefPieces(
            text, verseKey: verseKey, verseWords: verseWords, engine: engine, language: language, rewayah: rewayah
        )
        for piece in pieces {
            var run = AttributedString(piece.text)
            if let ref = piece.ref, canOpen(ref), let url = ref.url {
                run.link = url
                run.foregroundColor = linkColor
                run.inlinePresentationIntent = .stronglyEmphasized
            }
            result.append(run)
        }
        return result
    }

    @MainActor
    static func wordRefPieces(
        _ text: String,
        verseKey: VerseKey,
        verseWords: [WbwWord],
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode,
        rewayah: RewayahId = .hafs
    ) -> [RefPiece] {
        let plain = [RefPiece(text: localizeDataDigits(text, language: language))]
        guard text.contains("{{") else { return plain }
        guard let regex = try? NSRegularExpression(pattern: #"\{\{(?:(\d+):(\d+):)?(\d+)\}\}"#) else {
            return plain
        }
        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else { return plain }

        var externalVerseCache: [VerseKey: [WbwWord]] = [:]
        var result: [RefPiece] = []
        result.reserveCapacity(matches.count * 2 + 1)
        var cursor = 0

        for match in matches {
            let fullRange = match.range
            if fullRange.location > cursor {
                let between = NSRange(location: cursor, length: fullRange.location - cursor)
                result.append(RefPiece(text: localizeDataDigits(nsText.substring(with: between), language: language)))
            }

            let surahRange = match.range(at: 1)
            let ayahRange = match.range(at: 2)
            let posRange = match.range(at: 3)

            let refVerseKey: VerseKey
            if surahRange.location != NSNotFound,
               ayahRange.location != NSNotFound,
               let s = UInt16(nsText.substring(with: surahRange)),
               let a = UInt16(nsText.substring(with: ayahRange))
            {
                refVerseKey = VerseKey(surah: s, ayah: a)
            } else {
                refVerseKey = verseKey
            }

            let position = posRange.location != NSNotFound
                ? (UInt16(nsText.substring(with: posRange)) ?? 0)
                : 0

            let rawWordText: String? = {
                guard position > 0 else { return nil }
                if refVerseKey == verseKey {
                    if let local = verseWords.first(where: { $0.position == position })?.textUthmani,
                       !local.isEmpty
                    {
                        return local
                    }
                }
                if let cached = externalVerseCache[refVerseKey] {
                    return cached.first(where: { $0.position == position })?.textUthmani
                }
                guard let engine else { return nil }
                let fetched = engine.wbwForVerse(verseKey: refVerseKey, language: nil)
                externalVerseCache[refVerseKey] = fetched
                return fetched.first(where: { $0.position == position })?.textUthmani
            }()

            let quoted: String
            if let rawWordText {
                let cleaned = quotableWord(rawWordText)
                if !cleaned.isEmpty {
                    quoted = "«\(cleaned)»"
                } else {
                    quoted = wordNumberLabel(position: position, engine: engine, language: language)
                }
            } else {
                quoted = wordNumberLabel(position: position, engine: engine, language: language)
            }

            let ref = StudyWordRef(verseKey: refVerseKey, position: position)
            if refVerseKey == verseKey {
                result.append(RefPiece(text: quoted, ref: ref))
            } else {
                let refDigits = ListeningFormatting.localizeDigits(refVerseKey.keyString, language: language)
                let refLabel = hafsVerseLabel(refDigits, rewayah: rewayah, engine: engine, language: language)
                let otherRef = BayaanPlayerStudyL10n.tWith(
                    "sheets:irab.otherVerseRef",
                    params: [
                        TranslationParam(key: "word", value: quoted),
                        TranslationParam(key: "verse", value: refLabel),
                    ],
                    engine: engine,
                    language: language,
                    en: "\(quoted) (\(refLabel))",
                    ar: "\(quoted) (\(refLabel))"
                )
                result.append(RefPiece(text: "\u{2068}\(otherRef)\u{2069}", ref: ref))
            }

            cursor = fullRange.location + fullRange.length
        }

        if cursor < nsText.length {
            result.append(RefPiece(text: localizeDataDigits(nsText.substring(from: cursor), language: language)))
        }
        return result
    }

    /// A Hafs verse number as a sheet names it: "Hafs 1:7" when it shows another rewayah.
    static func hafsVerseLabel(
        _ digits: String,
        rewayah: RewayahId,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        guard rewayah != .hafs else { return digits }
        return BayaanPlayerStudyL10n.tWith(
            "sheets:irab.hafsVerse",
            params: [TranslationParam(key: "verse", value: digits)],
            engine: engine,
            language: language,
            en: "Hafs {{verse}}",
            ar: "حفص {{verse}}"
        )
    }

    /// The digits of the data's own text in the app's language, such as a lemma's homonym number.
    /// Only the digits: a full stop stays a full stop.
    nonisolated static func localizeDataDigits(_ text: String, language: LanguageCode) -> String {
        guard language == .ar else { return text }
        var output = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if (0x30...0x39).contains(scalar.value), let digit = UnicodeScalar(0x0660 + scalar.value - 0x30) {
                output.append(digit)
            } else {
                output.append(scalar)
            }
        }
        return String(output)
    }

    /// "word 5": a word named by its place in the verse.
    static func wordNumberLabel(
        position: UInt16,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        let digits = ListeningFormatting.localizeDigits("\(position)", language: language)
        return BayaanPlayerStudyL10n.tWith(
            "sheets:irab.wordN",
            params: [TranslationParam(key: "n", value: digits)],
            engine: engine,
            language: language,
            en: "word \(digits)",
            ar: "الكلمة \(digits)"
        )
    }

    /// Formats a `label: value` morphology chip so Arabic-script chips keep natural RTL colon binding
    /// (`الأصل المعجمي: ذلك`) instead of inverting in an English LTR UI (`ذلك :الأصل المعجمي`).
    public nonisolated static func formatMorphChipText(label: String, value: String) -> String {
        if containsArabicScript(label) || containsArabicScript(value) {
            return "\u{200F}\(label)\u{200F}: \u{2068}\(value)\u{2069}"
        }
        return "\(label): \(value)"
    }

    /// Keeps LTR Rasm explanation sentences starting with Arabic letters (e.g. `"ا is not written in the mushaf."`)
    /// anchored in LTR base direction so trailing punctuation never jumps to the left edge.
    public nonisolated static func formatRasmExplanation(_ text: String, isRTL: Bool) -> String {
        guard !isRTL, !text.isEmpty else { return text }
        guard containsArabicScript(text) else { return text }
        var output = "\u{200E}"
        output.reserveCapacity(text.count + 8)
        var inArabicRun = false
        for scalar in text.unicodeScalars {
            let v = scalar.value
            let isArabic = (0x0600...0x06FF).contains(v)
                || (0x0750...0x077F).contains(v)
                || (0x08A0...0x08FF).contains(v)
                || (0xFB50...0xFDFF).contains(v)
                || (0xFE70...0xFEFF).contains(v)
            if isArabic && !inArabicRun {
                output.append("\u{2068}")
                inArabicRun = true
            } else if !isArabic && inArabicRun {
                output.append("\u{2069}")
                inArabicRun = false
            }
            output.unicodeScalars.append(scalar)
        }
        if inArabicRun {
            output.append("\u{2069}")
        }
        return output
    }

    /// Formats the canonical Rasm source attribution matching `RasmSection.tsx:75-77`: the publisher the
    /// data came through, or the source's own name and author when it names none.
    @MainActor
    public static func formatRasmSourceCitation(
        sources: [WordStudySourceModel],
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String? {
        guard let src = sources.sorted(by: { ($0.ord, $0.id) < ($1.ord, $1.id) }).first else {
            return nil
        }
        let name = language.isRTL
            ? (src.nameAr.isEmpty ? src.nameEn : src.nameAr)
            : (src.nameEn.isEmpty ? src.nameAr : src.nameEn)
        let author = language.isRTL
            ? (src.authorAr.isEmpty ? src.authorEn : src.authorAr)
            : (src.authorEn.isEmpty ? src.authorAr : src.authorEn)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAuthor = author.trimmingCharacters(in: .whitespacesAndNewlines)
        var via = WordStudyCitation.via(of: src, isRTL: language.isRTL)
        if via.isEmpty, !trimmedName.isEmpty {
            via = trimmedAuthor.isEmpty ? trimmedName : "\(trimmedName) — \(trimmedAuthor)"
        }
        guard !via.isEmpty else { return nil }
        let isolatedVia = "\u{2068}\(via)\u{2069}"
        return BayaanPlayerStudyL10n.tWith(
            "sheets:wordStudy.rasm.sources",
            params: [TranslationParam(key: "source", value: isolatedVia)],
            engine: engine,
            language: language,
            en: "Standard spelling from \(isolatedVia).",
            ar: "الرسم الإملائي من \(isolatedVia)."
        )
    }
}
