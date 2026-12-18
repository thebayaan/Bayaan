import BayaanCoreModels
import Foundation

// MARK: - Device RAM-Aware Tilawa v5 Model Tiering

public enum TilawaV5Tier: String, Codable, Sendable {
    case full
    case lite

    /// 5.5 GB threshold separates 6 GB+ RAM devices (`full`, 79 MB) from <= 4 GB devices (`lite`, 36 MB).
    public static let fullTierMinRamBytes: UInt64 = 5_500_000_000

    public static func resolve(physicalMemoryBytes: UInt64 = ProcessInfo.processInfo.physicalMemory) -> TilawaV5Tier {
        if physicalMemoryBytes > 0 {
            return physicalMemoryBytes >= fullTierMinRamBytes ? .full : .lite
        }
        return .full
    }

    public var isFullTier: Bool { self == .full }

    public var acousticArtifact: HifzModelArtifact {
        switch self {
        case .full: return .tilawaV3Full
        case .lite: return .tilawaV3Lite
        }
    }

    public var downloadMB: Int {
        switch self {
        case .full: return HifzModelArtifact.v5FullDownloadMB
        case .lite: return HifzModelArtifact.v5LiteDownloadMB
        }
    }
}

// MARK: - Tilawa v5 Error Classes, Beta/Alpha Grouping & Plain-Language Explanations

public enum TilawaV5StabilityBadge: String, Codable, Sendable {
    case beta
    case alpha
}

public enum TilawaV5Pronunciation {
    public static let memorizationClasses: [String] = [
        "wrong_word",
        "omitted_word",
        "added_word",
        "skipped_passage",
    ]

    /// Tashkeel (Beta): harakat (short/long vowels, vowel length) and shadda.
    public static let tashkeelClasses: [String] = [
        "short_vowel",
        "long_vowel",
        "vowel_length",
        "missing_shadda",
    ]

    /// Tajweed (Alpha): madd, ghunna, qalqalah, tafkheem, and all 11 makharij consonant pairs.
    public static let tajweedClasses: [String] = [
        "madd_natural",
        "ghunna",
        "qalqalah",
        "tafkheem",
        "consonant_h_ha",
        "consonant_ain_hamza",
        "consonant_sad_sin",
        "consonant_dad_dal",
        "consonant_ta_ta",
        "consonant_qaf_kaf",
        "consonant_dhal_zay",
        "consonant_tha_sin",
        "consonant_zha_dhal",
        "consonant_kha_ha",
        "consonant_shin_sin",
    ]

    public static let tashkeelSet: Set<String> = Set(tashkeelClasses)
    public static let tajweedSet: Set<String> = Set(tajweedClasses)
    public static let allErrorClasses: Set<String> = Set(memorizationClasses + tashkeelClasses + tajweedClasses)

    public static func isTashkeelClass(_ errorClass: String) -> Bool {
        tashkeelSet.contains(errorClass)
    }

    public static func isTajweedClass(_ errorClass: String) -> Bool {
        tajweedSet.contains(errorClass)
    }

    public static func isPronunciationClass(_ errorClass: String) -> Bool {
        tashkeelSet.contains(errorClass) || tajweedSet.contains(errorClass)
    }

    public static func markKind(for errorClass: String) -> RecitationMarkKind {
        switch errorClass {
        case "wrong_word":
            return .wrong
        case "omitted_word", "skipped_passage":
            return .missed
        case "added_word":
            return .added
        default:
            return isTashkeelClass(errorClass) ? .tashkeel : .tajweed
        }
    }

    /// Builds Tilawa v5's `SessionPolicy.pronunciation.classes` array (or `nil` when both toggles are off).
    public static func enabledClasses(tashkeel: Bool, tajweed: Bool) -> [String]? {
        var out: [String] = []
        if tashkeel { out.append(contentsOf: tashkeelClasses) }
        if tajweed { out.append(contentsOf: tajweedClasses) }
        return out.isEmpty ? nil : out
    }

    public struct Explanation: Equatable, Sendable {
        public let label: String
        public let text: String
        public let badge: TilawaV5StabilityBadge

        public func badgePillText(engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
            let tag: String
            switch badge {
            case .beta:
                tag = RecitationL10n.tr(
                    "sheets:recitationMistake.betaTag",
                    engine: engine,
                    language: language,
                    en: "Beta",
                    ar: "تجريبي"
                )
            case .alpha:
                tag = RecitationL10n.tr(
                    "sheets:recitationMistake.alphaTag",
                    engine: engine,
                    language: language,
                    en: "Alpha",
                    ar: "أوّلي"
                )
            }
            return "\(label) · \(tag)"
        }
    }

    /// Resolves localized label, plain-language description (matching `tilawa.dev`'s `EXPLAIN` +
    /// 2.5.1 internal short-vowel omission rule), and Beta/Alpha badge for a pronunciation/tajweed mark.
    public static func explain(
        errorClass: String?,
        status: RecitationWordMarkStatusKind,
        expected: String? = nil,
        observed: String? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode = .en
    ) -> Explanation? {
        guard status != .corrected, let ec = errorClass, isPronunciationClass(ec) else {
            return nil
        }
        let badge: TilawaV5StabilityBadge = isTashkeelClass(ec) ? .beta : .alpha
        let isShortVowelOmission = ec == "short_vowel"
            && expected != nil
            && observed != nil
            && expected!.count == observed!.count + 1

        let fallback = fallbackCopy(for: ec, shortVowelOmission: isShortVowelOmission)
        let label = RecitationL10n.tr(
            "sheets:recitationMistake.classes.\(ec).label",
            engine: engine,
            language: language,
            en: fallback.enLabel,
            ar: fallback.arLabel
        )
        let textKey = isShortVowelOmission
            ? "sheets:recitationMistake.classes.short_vowel.omittedText"
            : "sheets:recitationMistake.classes.\(ec).text"
        let text = RecitationL10n.tr(
            textKey,
            engine: engine,
            language: language,
            en: fallback.enText,
            ar: fallback.arText
        )
        return Explanation(label: label, text: text, badge: badge)
    }

    private struct FallbackCopy {
        let enLabel: String
        let arLabel: String
        let enText: String
        let arText: String
    }

    private static func fallbackCopy(for errorClass: String, shortVowelOmission: Bool) -> FallbackCopy {
        switch errorClass {
        case "short_vowel":
            return FallbackCopy(
                enLabel: "Vowel (Harakah)",
                arLabel: "حركة (تشكيل)",
                enText: shortVowelOmission
                    ? "A short vowel inside this word sounded missing."
                    : "A short vowel sounded different on this word.",
                arText: shortVowelOmission
                    ? "بدت حركة قصيرة داخل هذه الكلمة محذوفة."
                    : "بدت حركة قصيرة مختلفة في هذه الكلمة."
            )
        case "long_vowel":
            return FallbackCopy(
                enLabel: "Long vowel",
                arLabel: "حرف مدّ",
                enText: "A long vowel sounded different on this word.",
                arText: "بدا حرف المدّ مختلفًا في هذه الكلمة."
            )
        case "vowel_length":
            return FallbackCopy(
                enLabel: "Vowel length",
                arLabel: "مقدار الحركة",
                enText: "A short or long vowel length sounded off here.",
                arText: "بدا مقدار الحركة أو المدّ غير دقيق هنا."
            )
        case "missing_shadda":
            return FallbackCopy(
                enLabel: "Shadda",
                arLabel: "الشدّة",
                enText: "A doubled letter (shadda) sounded shortened here.",
                arText: "بدا الحرف المشدّد مخفّفًا هنا."
            )
        case "madd_natural":
            return FallbackCopy(
                enLabel: "Madd",
                arLabel: "المدّ",
                enText: "This stretch (madd) sounded shorter than required.",
                arText: "بدا المدّ هنا أقصر من مقداره."
            )
        case "tafkheem":
            return FallbackCopy(
                enLabel: "Tafkheem",
                arLabel: "التفخيم والترقيق",
                enText: "Check the heaviness or lightness of ر / ل here.",
                arText: "راجع تفخيم أو ترقيق الراء أو اللام هنا."
            )
        case "ghunna":
            return FallbackCopy(
                enLabel: "Ghunna",
                arLabel: "الغُنّة",
                enText: "Hold the nasal sound (ghunna) a little longer here.",
                arText: "أطل الغُنّة قليلًا في هذا الموضع."
            )
        case "qalqalah":
            return FallbackCopy(
                enLabel: "Qalqalah",
                arLabel: "القلقلة",
                enText: "Give the bouncing stop (qalqalah) a clearer release.",
                arText: "أظهر نبرة القلقلة بوضوح أكبر هنا."
            )
        case "consonant_h_ha":
            return FallbackCopy(
                enLabel: "Letter (ح / ه)",
                arLabel: "مخرج (ح / ه)",
                enText: "Check the pronunciation between ح and ه.",
                arText: "راجع النطق بين حرفَي الحاء والهاء."
            )
        case "consonant_ain_hamza":
            return FallbackCopy(
                enLabel: "Letter (ع / ء)",
                arLabel: "مخرج (ع / ء)",
                enText: "Check the pronunciation between ع and ء.",
                arText: "راجع النطق بين حرفَي العين والهمزة."
            )
        case "consonant_sad_sin":
            return FallbackCopy(
                enLabel: "Letter (ص / س)",
                arLabel: "مخرج (ص / س)",
                enText: "Check the pronunciation between ص and س.",
                arText: "راجع النطق بين حرفَي الصاد والسين."
            )
        case "consonant_dad_dal":
            return FallbackCopy(
                enLabel: "Letter (ض / د)",
                arLabel: "مخرج (ض / د)",
                enText: "Check the pronunciation between ض and د.",
                arText: "راجع النطق بين حرفَي الضاد والدال."
            )
        case "consonant_ta_ta":
            return FallbackCopy(
                enLabel: "Letter (ط / ت)",
                arLabel: "مخرج (ط / ت)",
                enText: "Check the pronunciation between ط and ت.",
                arText: "راجع النطق بين حرفَي الطاء والتاء."
            )
        case "consonant_qaf_kaf":
            return FallbackCopy(
                enLabel: "Letter (ق / ك)",
                arLabel: "مخرج (ق / ك)",
                enText: "Check the pronunciation between ق and ك.",
                arText: "راجع النطق بين حرفَي القاف والكاف."
            )
        case "consonant_dhal_zay":
            return FallbackCopy(
                enLabel: "Letter (ذ / ز / د)",
                arLabel: "مخرج (ذ / ز / د)",
                enText: "Check the pronunciation of ذ / ز / د.",
                arText: "راجع نطق أحرف الذال والزاي والدال."
            )
        case "consonant_tha_sin":
            return FallbackCopy(
                enLabel: "Letter (ث / س / ت)",
                arLabel: "مخرج (ث / س / ت)",
                enText: "Check the pronunciation of ث / س / ت.",
                arText: "راجع نطق أحرف الثاء والسين والتاء."
            )
        case "consonant_zha_dhal":
            return FallbackCopy(
                enLabel: "Letter (ظ / ذ / ض)",
                arLabel: "مخرج (ظ / ذ / ض)",
                enText: "Check the pronunciation of ظ / ذ / ض.",
                arText: "راجع نطق أحرف الظاء والذال والضاد."
            )
        case "consonant_kha_ha":
            return FallbackCopy(
                enLabel: "Letter (خ / ح / غ)",
                arLabel: "مخرج (خ / ح / غ)",
                enText: "Check the pronunciation of خ / ح / غ.",
                arText: "راجع نطق أحرف الخاء والحاء والغين."
            )
        case "consonant_shin_sin":
            return FallbackCopy(
                enLabel: "Letter (ش / س)",
                arLabel: "مخرج (ش / س)",
                enText: "Check the pronunciation between ش and س.",
                arText: "راجع النطق بين حرفَي الشين والسين."
            )
        default:
            return FallbackCopy(
                enLabel: "Pronunciation",
                arLabel: "النطق",
                enText: "A pronunciation detail may need review here.",
                arText: "ربما يحتاج النطق هنا إلى مراجعة."
            )
        }
    }
}

// MARK: - Direct-Confirmation Tilawa v5 Mark Book (Exact Parity with RN `v1/marks.ts`)

public struct TilawaV5MarkBook: Sendable {
    public struct Entry: Sendable {
        public let id: String
        public let errorClass: String
        public let surah: UInt16
        public let ayah: UInt16
        /// 0-based word index in `(surah, ayah)`.
        public let word: UInt16
        public let totalWords: UInt16
        public var status: Status
        public let sinceMs: UInt64
        public var confirmedAtMs: UInt64?
        public var wentBack: Bool
        public var expected: String?
        public var observed: String?

        public enum Status: Sendable {
            case suspected
            case shown
            case corrected
            case dropped
        }
    }

    private var entries: [String: Entry] = [:]

    public init() {}

    public mutating func reset() {
        entries.removeAll(keepingCapacity: false)
    }

    @discardableResult
    public mutating func noteMark(
        id: String,
        state: String,
        errorClass: String,
        surah: UInt16,
        ayah: UInt16,
        word0Based: UInt16,
        totalWords: UInt16,
        timeMs: UInt64,
        expected: String?,
        observed: String?
    ) -> (changed: Bool, shownNow: Bool) {
        guard TilawaV5Pronunciation.allErrorClasses.contains(errorClass) else {
            return (false, false)
        }
        let known = entries[id]
        let mergedExpected = expected ?? known?.expected
        let mergedObserved = observed ?? known?.observed

        switch state {
        case "suspected":
            guard known == nil else { return (false, false) }
            entries[id] = Entry(
                id: id,
                errorClass: errorClass,
                surah: surah,
                ayah: ayah,
                word: word0Based,
                totalWords: totalWords,
                status: .suspected,
                sinceMs: timeMs,
                confirmedAtMs: nil,
                wentBack: false,
                expected: mergedExpected,
                observed: mergedObserved
            )
            return (false, false)

        case "confirmed":
            if let known, known.status != .suspected {
                return (false, false)
            }
            entries[id] = Entry(
                id: id,
                errorClass: errorClass,
                surah: surah,
                ayah: ayah,
                word: word0Based,
                totalWords: totalWords,
                status: .shown,
                sinceMs: known?.sinceMs ?? timeMs,
                confirmedAtMs: timeMs,
                wentBack: false,
                expected: mergedExpected,
                observed: mergedObserved
            )
            return (true, true)

        case "resolved":
            guard var entry = known else { return (false, false) }
            if entry.status == .shown {
                entry.status = .corrected
                entry.wentBack = false
                entries[id] = entry
                return (true, false)
            }
            if entry.status == .suspected {
                entry.status = .dropped
                entries[id] = entry
                return (false, false)
            }
            return (false, false)

        case "uncertain":
            guard var entry = known, entry.status == .suspected else { return (false, false) }
            entry.status = .dropped
            entries[id] = entry
            return (false, false)

        default:
            return (false, false)
        }
    }

    /// Restart rule: going back before a shown mark in the same ayah and reciting past it
    /// turns the mark `.corrected` unless a newer mark stands on the same word.
    @discardableResult
    public mutating func notePlace(surah: UInt16, ayah: UInt16, word0Based: UInt16) -> Bool {
        var changed = false
        let snapshot = entries
        for (id, var entry) in snapshot {
            guard entry.status == .shown,
                  entry.surah == surah,
                  entry.ayah == ayah,
                  entry.errorClass == "wrong_word"
                    || entry.errorClass == "omitted_word"
                    || TilawaV5Pronunciation.isPronunciationClass(entry.errorClass)
            else { continue }

            if word0Based < entry.word {
                if !entry.wentBack {
                    entry.wentBack = true
                    entries[id] = entry
                }
            } else if word0Based > entry.word && entry.wentBack {
                let myTime = entry.confirmedAtMs ?? entry.sinceMs
                let hasNewer = snapshot.values.contains { other in
                    other.id != id
                        && other.surah == entry.surah
                        && other.ayah == entry.ayah
                        && other.word == entry.word
                        && other.status == .shown
                        && !other.wentBack
                        && (other.confirmedAtMs ?? other.sinceMs) > myTime
                }
                if !hasNewer {
                    entry.status = .corrected
                    entry.wentBack = false
                    entries[id] = entry
                    changed = true
                }
            }
        }
        return changed
    }

    private static func kindPriority(_ kind: RecitationMarkKind) -> Int {
        switch kind {
        case .wrong, .missed: return 3
        case .tashkeel: return 2
        case .tajweed: return 1
        case .added: return 0
        }
    }

    public func shownMarks() -> [HifzWordMark] {
        var byKey: [String: HifzWordMark] = [:]
        for entry in entries.values where entry.status == .shown || entry.status == .corrected {
            let kind = TilawaV5Pronunciation.markKind(for: entry.errorClass)
            let key = "\(entry.surah):\(entry.ayah):\(entry.word)\(kind == .added ? "+" : "")"
            let status: RecitationWordMarkStatusKind = entry.status == .shown ? .mistake : .corrected
            if let existing = byKey[key] {
                if existing.status == .mistake && status != .mistake {
                    continue
                }
                if existing.status == status && Self.kindPriority(existing.kind) >= Self.kindPriority(kind) {
                    continue
                }
            }
            byKey[key] = HifzWordMark(
                surah: entry.surah,
                ayah: entry.ayah,
                word: entry.word,
                totalWords: entry.totalWords,
                kind: kind,
                status: status,
                sinceMs: entry.sinceMs,
                errorClass: entry.errorClass,
                expected: entry.expected,
                observed: entry.observed
            )
        }
        return byKey.values.sorted { a, b in
            if a.surah != b.surah { return a.surah < b.surah }
            if a.ayah != b.ayah { return a.ayah < b.ayah }
            if a.word != b.word { return a.word < b.word }
            return (a.kind == .added ? 1 : 0) < (b.kind == .added ? 1 : 0)
        }
    }
}
