import BayaanCoreModels
import Foundation

// MARK: - Clipboard & Tafseer Text Formatting

public enum CopyFormatPreset: String, CaseIterable, Sendable, Identifiable {
    case arabicOnly = "Arabic Only"
    case translationOnly = "Translation Only"
    case bothWithCitation = "Arabic + Translation + Citation"

    public var id: String { rawValue }
    public var label: String { rawValue }

    public func localizedLabel(
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        switch self {
        case .arabicOnly:
            return BayaanPlayerStudyL10n.t("sheets:copy.arabic", engine: engine, language: language, en: "Arabic", ar: "النص العربي")
        case .translationOnly:
            return BayaanPlayerStudyL10n.t("common:terms.translation", engine: engine, language: language, en: "Translation", ar: "الترجمة")
        case .bothWithCitation:
            if language == .ar {
                let ar = BayaanPlayerStudyL10n.t("sheets:copy.arabic", engine: engine, language: .ar, en: "Arabic", ar: "النص العربي")
                let tr = BayaanPlayerStudyL10n.t("common:terms.translation", engine: engine, language: .ar, en: "Translation", ar: "الترجمة")
                let ref = BayaanPlayerStudyL10n.t("sheets:copy.verseReference", engine: engine, language: .ar, en: "Verse Reference", ar: "مرجع الآية")
                return "\(ar) + \(tr) + \(ref)"
            }
            return label
        }
    }
}

/// The words of one Hafs verse on the Word by Word screen of a verse that spans several.
struct WordByWordPart: Identifiable, Sendable {
    var id: VerseKey { verseKey }
    let verseKey: VerseKey
    let words: [WbwWord]
    let wordStudy: WordStudyBundleModel?
}

/// Aggregates Hafs-aligned parallel translations across multi-verse drag selections (`2:1–3`)
/// and merged non-Hafs verse units (e.g. Warsh `2:1` = Hafs `2:1` + `2:2`), deduplicating
/// constituent Hafs keys in reading order and joining non-empty edition texts with `separator`: each
/// Hafs verse gets its own line (`joinPartTexts`).
public enum VerseTranslationAggregator {
    public static func aggregate(
        verseKeys: [VerseKey],
        editionIds: [String],
        separator: String = "\n",
        fetch: (_ verseKey: VerseKey, _ editionIds: [String]) -> [VerseTranslationModel]
    ) -> [VerseTranslationModel] {
        var uniqueKeys: [VerseKey] = []
        var seenKeys: Set<VerseKey> = []
        for vk in verseKeys where seenKeys.insert(vk).inserted {
            uniqueKeys.append(vk)
        }
        guard let firstKey = uniqueKeys.first else { return [] }
        if uniqueKeys.count == 1 {
            return fetch(firstKey, editionIds)
        }

        let perVerseResults: [[VerseTranslationModel]] = uniqueKeys.map { vk in
            fetch(vk, editionIds)
        }

        var orderedEditionIds: [String] = []
        var seenEditions: Set<String> = []
        for id in editionIds where seenEditions.insert(id).inserted {
            orderedEditionIds.append(id)
        }
        for list in perVerseResults {
            for item in list where seenEditions.insert(item.editionId).inserted {
                orderedEditionIds.append(item.editionId)
            }
        }

        var aggregated: [VerseTranslationModel] = []
        aggregated.reserveCapacity(orderedEditionIds.count)

        for editionId in orderedEditionIds {
            var template: VerseTranslationModel?
            var joinedParts: [String] = []
            var mergedFootnotes: [String: String] = [:]

            for (idx, list) in perVerseResults.enumerated() {
                guard let match = list.first(where: { $0.editionId == editionId }) else { continue }
                if template == nil { template = match }
                let trimmed = match.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    joinedParts.append(trimmed)
                }
                for (fnKey, fnVal) in match.footnotes {
                    if mergedFootnotes[fnKey] == nil {
                        mergedFootnotes[fnKey] = fnVal
                    } else {
                        mergedFootnotes["\(uniqueKeys[idx].keyString):\(fnKey)"] = fnVal
                    }
                }
            }

            if let meta = template {
                aggregated.append(
                    VerseTranslationModel(
                        editionId: meta.editionId,
                        editionName: meta.editionName,
                        language: meta.language,
                        direction: meta.direction,
                        verseKey: firstKey,
                        text: joinedParts.joined(separator: separator),
                        footnotes: mergedFootnotes
                    )
                )
            }
        }
        return aggregated
    }
}

/// The parts of the text that Copy puts on the clipboard (`rewayahVerseText.ts`, `joinVerseTexts`;
/// `rewayahVerseSelection.ts`, `joinTranslationParts`).
enum VerseCopyText {
    /// A verse that ends with its number gets a line of its own. A Hafs verse without one is the first
    /// part of a longer verse of the rewayah, so the text runs on.
    static func joined(_ verseTexts: [String]) -> String {
        verseTexts.reduce(into: "") { out, text in
            guard !text.isEmpty else { return }
            if let last = out.unicodeScalars.last {
                out += (0x0660...0x0669).contains(last.value) ? "\n" : " "
            }
            out += text
        }
    }

    /// One translation per line, each with the note about its Hafs verse on the line after it. A missing
    /// translation is left out, and its note with it.
    static func translation(
        of keys: [VerseKey],
        text: (VerseKey) -> String,
        note: (VerseKey) -> String?
    ) -> String {
        var seen = Set<VerseKey>()
        var lines: [String] = []
        for key in keys where seen.insert(key).inserted {
            let line = text(key)
            guard !line.isEmpty else { continue }
            lines.append(line)
            if let note = note(key) {
                lines.append(note)
            }
        }
        return lines.joined(separator: "\n")
    }
}

public enum VerseClipboardFormatter {
    public static func format(
        verseKey: VerseKey,
        arabicText: String,
        translationText: String?,
        transliterationText: String? = nil,
        includeArabic: Bool = true,
        includeTransliteration: Bool = false,
        includeTranslation: Bool = true,
        includeCitation: Bool = true,
        rewayah: RewayahId = .hafs,
        rangeLabel: String? = nil,
        language: LanguageCode = .en,
        engine: (any BayaanEngineProtocol)? = nil
    ) -> String {
        var parts: [String] = []
        let trimmedArabic = arabicText.trimmingCharacters(in: .whitespacesAndNewlines)
        if includeArabic && !trimmedArabic.isEmpty {
            parts.append(trimmedArabic)
        }
        if includeTransliteration, let translit = transliterationText {
            let cleaned = stripHtmlTags(translit)
            if !cleaned.isEmpty { parts.append(cleaned) }
        }
        if includeTranslation, let trans = translationText {
            let cleaned = stripHtmlTags(trans)
            if !cleaned.isEmpty { parts.append(cleaned) }
        }
        if includeCitation {
            // "Quran 2:1 · Warsh" (`formatQuranCitation`), in the numbering of the copied rewayah.
            let trimmedRange = rangeLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawRef = (trimmedRange?.isEmpty == false) ? trimmedRange! : verseKey.keyString
            let citation = BayaanPlayerStudyL10n.tWith(
                "sheets:copy.quranReference",
                params: [TranslationParam(key: "ref", value: ListeningFormatting.localizeDigits(rawRef, language: language))],
                engine: engine,
                language: language,
                en: "Quran {{ref}}",
                ar: "القرآن الكريم {{ref}}"
            )
            if rewayah == .hafs {
                parts.append(citation)
            } else {
                let label = BayaanPlayerStudyL10n.shortRewayah(rewayah, engine: engine, language: language)
                parts.append("\(citation) · \(label)")
            }
        }
        return parts.joined(separator: "\n\n")
    }

    public static func formatPreset(
        _ preset: CopyFormatPreset,
        verseKey: VerseKey,
        arabicText: String,
        translationText: String?,
        rewayah: RewayahId = .hafs,
        rangeLabel: String? = nil,
        language: LanguageCode = .en,
        engine: (any BayaanEngineProtocol)? = nil
    ) -> String {
        switch preset {
        case .arabicOnly:
            return format(
                verseKey: verseKey,
                arabicText: arabicText,
                translationText: nil,
                includeArabic: true,
                includeTranslation: false,
                includeCitation: true,
                rewayah: rewayah,
                rangeLabel: rangeLabel,
                language: language,
                engine: engine
            )
        case .translationOnly:
            return format(
                verseKey: verseKey,
                arabicText: "",
                translationText: translationText,
                includeArabic: false,
                includeTranslation: true,
                includeCitation: true,
                rewayah: rewayah,
                rangeLabel: rangeLabel,
                language: language,
                engine: engine
            )
        case .bothWithCitation:
            return format(
                verseKey: verseKey,
                arabicText: arabicText,
                translationText: translationText,
                includeArabic: true,
                includeTranslation: true,
                includeCitation: true,
                rewayah: rewayah,
                rangeLabel: rangeLabel,
                language: language,
                engine: engine
            )
        }
    }

    /// A translation without its footnote markers, as copied text shows it.
    public static func plainTranslation(_ input: String) -> String {
        stripHtmlTags(
            input.replacingOccurrences(
                of: "<sup[^>]*>.*?</sup>",
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
        )
    }

    public static func stripHtmlTags(_ input: String) -> String {
        var s = input
        s = s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "</p\\s*>", with: "\n\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "&nbsp;", with: " ")
        s = s.replacingOccurrences(of: "&amp;", with: "&")
        s = s.replacingOccurrences(of: "&quot;", with: "\"")
        s = s.replacingOccurrences(of: "&#39;", with: "'")
        s = s.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum TafseerTextBlock: Hashable, Sendable {
    case heading(String)
    case paragraph(String)
    case quranQuote(String)
}

public enum TafseerTextFormatter {
    public static func parseBlocks(_ rawText: String) -> [TafseerTextBlock] {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var normalized = trimmed
        if let headingRegex = try? NSRegularExpression(
            pattern: "<h[1-6][^>]*>(.*?)</h[1-6]>",
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) {
            let range = NSRange(normalized.startIndex..., in: normalized)
            var out = normalized
            for match in headingRegex.matches(in: normalized, range: range).reversed() {
                if let full = Range(match.range, in: out),
                   let inner = Range(match.range(at: 1), in: out) {
                    let clean = VerseClipboardFormatter.stripHtmlTags(String(out[inner]))
                    out.replaceSubrange(full, with: "\n##HEADING##\(clean)\n")
                }
            }
            normalized = out
        }

        if let quoteRegex = try? NSRegularExpression(
            pattern: "<(?:blockquote|q)[^>]*>(.*?)</(?:blockquote|q)>",
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) {
            let range = NSRange(normalized.startIndex..., in: normalized)
            var out = normalized
            for match in quoteRegex.matches(in: normalized, range: range).reversed() {
                if let full = Range(match.range, in: out),
                   let inner = Range(match.range(at: 1), in: out) {
                    let clean = VerseClipboardFormatter.stripHtmlTags(String(out[inner]))
                    out.replaceSubrange(full, with: "\n##QUOTE##\(clean)\n")
                }
            }
            normalized = out
        }

        let cleaned = VerseClipboardFormatter.stripHtmlTags(normalized)
        return cleaned
            .components(separatedBy: CharacterSet.newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { line in
                if line.hasPrefix("##HEADING##") {
                    return .heading(String(line.dropFirst("##HEADING##".count)).trimmingCharacters(in: .whitespaces))
                } else if line.hasPrefix("##QUOTE##") {
                    return .quranQuote(String(line.dropFirst("##QUOTE##".count)).trimmingCharacters(in: .whitespaces))
                } else {
                    return .paragraph(line)
                }
            }
    }
}

public enum MutashabihatDiffHelper {
    public static func normalizeArabicToken(_ token: String) -> String {
        token.unicodeScalars.filter { scalar in
            let v = scalar.value
            return !((0x064B...0x065F).contains(v) || v == 0x0670 || (0x06D6...0x06ED).contains(v) || v == 0x0640)
        }.map { scalar -> Character in
            let ch = Character(scalar)
            return ch == "\u{0671}" ? "ا" : ch
        }.reduce(into: "") { $0.append($1) }
    }

    public static func sharedNormalizedTokens(source: String, target: String) -> Set<String> {
        let a = Set(source.split(separator: " ").map { normalizeArabicToken(String($0)) }.filter { !$0.isEmpty })
        let b = Set(target.split(separator: " ").map { normalizeArabicToken(String($0)) }.filter { !$0.isEmpty })
        return a.intersection(b)
    }
}
