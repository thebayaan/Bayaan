import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Localized M5 Display & Formatting Helpers (Thin Presentation Only)

public enum M5Formatting {
    /// Formats an integer with localized digits via Rust i18n (`engine.formatNumber`).
    public static func formatInt(_ value: Int, engine: any BayaanEngineProtocol) -> String {
        engine.formatNumber(Int64(value))
    }

    public static func surahDisplayName(_ surah: SurahMeta, language: LanguageCode) -> String {
        if language == .ar {
            let trimmed = surah.nameArabic.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? surah.name : trimmed
        }
        return surah.name
    }

    /// Returns the translated English meaning for non-Arabic UIs (matching `getSurahMeaning`:
    /// Arabic UIs omit redundant English meaning and show verse count instead).
    public static func surahMeaning(_ surah: SurahMeta, language: LanguageCode) -> String? {
        guard language != .ar else { return nil }
        let trimmed = surah.translatedNameEnglish.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Resolves localized reciter name via Rust `reciterDisplayName(reciterId:arabic:)` with direct field fallback.
    public static func reciterDisplayName(
        _ reciter: CatalogReciter,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        if let localized = try? engine.reciterDisplayName(reciterId: reciter.id, arabic: language == .ar),
           !localized.isEmpty {
            return localized
        }
        if language == .ar, let ar = reciter.nameArabic, !ar.isEmpty {
            return ar
        }
        return reciter.name
    }

    /// Lightweight localized reciter display name when only `CatalogReciter` is in hand.
    public static func reciterDisplayName(_ reciter: CatalogReciter, language: LanguageCode) -> String {
        if language == .ar, let ar = reciter.nameArabic, !ar.isEmpty {
            return ar
        }
        return reciter.name
    }

    public static func revelationLabel(_ place: RevelationPlace, language: LanguageCode) -> String {
        switch (place, language == .ar) {
        case (.makkah, true): return "مكية"
        case (.madinah, true): return "مدنية"
        case (.makkah, false): return "Makkah"
        case (.madinah, false): return "Madinah"
        }
    }

    /// "7 verses". Surah cards pass `common:counts.ayahs`, as `SurahCard.tsx` does.
    public static func versesCountLabel(
        _ count: UInt16,
        engine: any BayaanEngineProtocol,
        language: LanguageCode,
        key: String = "home:surahItem.verses"
    ) -> String {
        let num = formatInt(Int(count), engine: engine)
        return BayaanLocalizedText.tPlural(
            engine,
            key,
            count: Int64(count),
            params: [TranslationParam(key: "count", value: num)],
            language: language,
            en: count == 1 ? "\(num) verse" : "\(num) verses",
            ar: arabicCount(
                Int(count),
                zero: "لا توجد آيات",
                one: "آية واحدة",
                two: "آيتان",
                few: "\(num) آيات",
                other: "\(num) آية"
            )
        )
    }

    public static func surahCountLabel(
        _ count: Int,
        engine: any BayaanEngineProtocol,
        language: LanguageCode,
        key: String = "common:counts.surahs"
    ) -> String {
        let num = formatInt(count, engine: engine)
        return BayaanLocalizedText.tPlural(
            engine,
            key,
            count: Int64(count),
            params: [TranslationParam(key: "count", value: num)],
            language: language,
            en: count == 1 ? "\(num) surah" : "\(num) surahs",
            ar: arabicCount(
                count,
                zero: "لا توجد سور",
                one: "سورة واحدة",
                two: "سورتان",
                few: "\(num) سور",
                other: "\(num) سورة"
            )
        )
    }

    /// Picks the Arabic plural form of `count`; the many and other forms are the same here.
    private static func arabicCount(
        _ count: Int,
        zero: String,
        one: String,
        two: String,
        few: String,
        other: String
    ) -> String {
        switch count {
        case 0: return zero
        case 1: return one
        case 2: return two
        default: return (3...10).contains(abs(count) % 100) ? few : other
        }
    }

    /// Formats the active filter result count in Browse Reciters (`"1 reciter found"` / `"4 reciters found"`
    /// in English, and proper singular/dual/few/many Arabic forms).
    public static func recitersFoundLabel(
        _ count: Int,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        let num = engine.map { formatInt(count, engine: $0) } ?? "\(count)"
        if language == .ar {
            if count == 0 { return "لا يوجد قرّاء" }
            if count == 1 { return "قارئ واحد" }
            if count == 2 { return "قارئان" }
            let mod100 = abs(count) % 100
            if (3...10).contains(mod100) { return "\(num) قرّاء" }
            return "\(num) قارئ"
        }
        return count == 1 ? "\(num) reciter found" : "\(num) reciters found"
    }

    // MARK: - Canonical 21-Slug Rewayat & Recitation Style Localization

    private static let canonicalRewayahFallbackNames: [String: (en: String, ar: String)] = [
        "hafs-an-assem": ("Hafs", "حفص"),
        "warsh-an-nafi": ("Warsh", "ورش"),
        "qalon-an-nafi": ("Qalun", "قالون"),
        "shubah-an-assem": ("Shu'bah", "شعبة"),
        "aldori-an-abi-amr": ("Al-Duri (Abu Amr)", "الدوري (أبو عمرو)"),
        "assosi-an-abi-amr": ("Al-Susi", "السوسي"),
        "albizi-an-ibn-katheer": ("Al-Bazzi", "البزي"),
        "qunbol-an-ibn-katheer": ("Qunbul", "قنبل"),
        "ibn-thakwan-an-ibn-amer": ("Ibn Dhakwan", "ابن ذكوان"),
        "hesham-an-ibn-amer": ("Hisham", "هشام"),
        "khalaf-an-hamzah": ("Khalaf (Hamzah)", "خلف (حمزة)"),
        "khallad-an-hamzah": ("Khallad", "خلاد"),
        "aldorai-an-alkisaai": ("Al-Duri (al-Kisa'i)", "الدوري (الكسائي)"),
        "abu-al-harith-an-alkisai": ("Abu al-Harith", "أبو الحارث"),
        "ibn-jammaz-an-abi-jafar": ("Ibn Jammaz", "ابن جماز"),
        "ibn-wardan-an-abi-jafar": ("Ibn Wardan", "ابن وردان"),
        "rowis-rawh-an-yakoob": ("Ruwais & Rawh", "رويس وروح"),
        "rawh-an-yaqub": ("Rawh", "روح"),
        "ruwais-an-yaqub": ("Ruwais", "رويس"),
        "idris-an-khalaf": ("Idris", "إدريس"),
        "ishaq-an-khalaf": ("Ishaq", "إسحاق"),
    ]

    private static let normalizedSlugToCanonicalLocaleKey: [String: String] = [
        // 1. Hafs
        "hafs": "hafs-an-assem",
        "hafs-an-assem": "hafs-an-assem",
        "hafs-an-asim": "hafs-an-assem",
        // 2. Warsh
        "warsh": "warsh-an-nafi",
        "warsh-an-nafi": "warsh-an-nafi",
        "warsh-asbahani": "warsh-an-nafi",
        "warsh-azraq": "warsh-an-nafi",
        "warsh-an-nafi-men-tariq-alazraq": "warsh-an-nafi",
        "warsh-an-nafi-men-tariq-abi-baker-alasbahani": "warsh-an-nafi",
        // 3. Qalun
        "qalon": "qalon-an-nafi",
        "qalun": "qalon-an-nafi",
        "qalon-an-nafi": "qalon-an-nafi",
        "qalun-an-nafi": "qalon-an-nafi",
        "qalon-nasheet": "qalon-an-nafi",
        "qalun-nasheet": "qalon-an-nafi",
        "qalon-an-nafi-men-tariq-abi-nasheet": "qalon-an-nafi",
        // 4. Shu'bah
        "shubah": "shubah-an-assem",
        "shuba": "shubah-an-assem",
        "shobah": "shubah-an-assem",
        "shubah-an-assem": "shubah-an-assem",
        "shubah-an-asim": "shubah-an-assem",
        "shobah-an-asim": "shubah-an-assem",
        "shobah-an-assem": "shubah-an-assem",
        // 5. Al-Duri (Abu Amr)
        "al-duri-amr": "aldori-an-abi-amr",
        "al-duri-abi-amr": "aldori-an-abi-amr",
        "al-duri-abu-amr": "aldori-an-abi-amr",
        "al-duri": "aldori-an-abi-amr",
        "duri": "aldori-an-abi-amr",
        "aldori": "aldori-an-abi-amr",
        "alduri": "aldori-an-abi-amr",
        "aldori-an-abi-amr": "aldori-an-abi-amr",
        "al-duri-an-abi-amr": "aldori-an-abi-amr",
        "al-duri-an-abu-amr": "aldori-an-abi-amr",
        "duri-an-abi-amr": "aldori-an-abi-amr",
        // 6. Al-Susi
        "al-susi": "assosi-an-abi-amr",
        "susi": "assosi-an-abi-amr",
        "alsusi": "assosi-an-abi-amr",
        "assosi": "assosi-an-abi-amr",
        "as-susi": "assosi-an-abi-amr",
        "as-sosi": "assosi-an-abi-amr",
        "assosi-an-abi-amr": "assosi-an-abi-amr",
        "al-susi-an-abi-amr": "assosi-an-abi-amr",
        "al-susi-an-abu-amr": "assosi-an-abi-amr",
        "susi-an-abi-amr": "assosi-an-abi-amr",
        // 7. Al-Bazzi
        "al-bazzi": "albizi-an-ibn-katheer",
        "bazzi": "albizi-an-ibn-katheer",
        "albazzi": "albizi-an-ibn-katheer",
        "albizi": "albizi-an-ibn-katheer",
        "al-bizi": "albizi-an-ibn-katheer",
        "al-bazzi-qunbul": "albizi-an-ibn-katheer",
        "albizi-an-ibn-katheer": "albizi-an-ibn-katheer",
        "albizi-and-qunbol-an-ibn-katheer": "albizi-an-ibn-katheer",
        "al-bazzi-an-ibn-kathir": "albizi-an-ibn-katheer",
        "al-bazzi-an-ibn-katheer": "albizi-an-ibn-katheer",
        "bazzi-an-ibn-kathir": "albizi-an-ibn-katheer",
        // 8. Qunbul
        "qunbul": "qunbol-an-ibn-katheer",
        "qunbol": "qunbol-an-ibn-katheer",
        "qunbol-an-ibn-katheer": "qunbol-an-ibn-katheer",
        "qunbul-an-ibn-kathir": "qunbol-an-ibn-katheer",
        "qunbul-an-ibn-katheer": "qunbol-an-ibn-katheer",
        // 9. Ibn Dhakwan
        "ibn-dhakwan": "ibn-thakwan-an-ibn-amer",
        "ibn-thakwan": "ibn-thakwan-an-ibn-amer",
        "dhakwan": "ibn-thakwan-an-ibn-amer",
        "thakwan": "ibn-thakwan-an-ibn-amer",
        "ibn-thakwan-an-ibn-amer": "ibn-thakwan-an-ibn-amer",
        "ibn-dhakwan-an-ibn-amir": "ibn-thakwan-an-ibn-amer",
        "ibn-dhakwan-an-ibn-amer": "ibn-thakwan-an-ibn-amer",
        // 10. Hisham
        "hisham": "hesham-an-ibn-amer",
        "hesham": "hesham-an-ibn-amer",
        "hesham-an-ibn-amer": "hesham-an-ibn-amer",
        "hesham-an-abi-amer": "hesham-an-ibn-amer",
        "hisham-an-ibn-amir": "hesham-an-ibn-amer",
        "hisham-an-ibn-amer": "hesham-an-ibn-amer",
        // 11. Khalaf (Hamzah)
        "khalaf": "khalaf-an-hamzah",
        "khalaf-hamzah": "khalaf-an-hamzah",
        "khalaf-an-hamzah": "khalaf-an-hamzah",
        "khalaf-an-hamza": "khalaf-an-hamzah",
        // 12. Khallad
        "khallad": "khallad-an-hamzah",
        "khallad-an-hamzah": "khallad-an-hamzah",
        "khallad-an-hamza": "khallad-an-hamzah",
        // 13. Al-Duri (al-Kisa'i)
        "al-duri-kisai": "aldorai-an-alkisaai",
        "al-duri-al-kisai": "aldorai-an-alkisaai",
        "al-duri-alkisai": "aldorai-an-alkisaai",
        "aldori-kisai": "aldorai-an-alkisaai",
        "aldorai-an-alkisaai": "aldorai-an-alkisaai",
        "aldorai-an-al-kisaai": "aldorai-an-alkisaai",
        "al-duri-an-al-kisai": "aldorai-an-alkisaai",
        "al-duri-an-alkisai": "aldorai-an-alkisaai",
        // 14. Abu al-Harith
        "abu-al-harith": "abu-al-harith-an-alkisai",
        "abu-harith": "abu-al-harith-an-alkisai",
        "abualharith": "abu-al-harith-an-alkisai",
        "abu-al-harith-an-alkisai": "abu-al-harith-an-alkisai",
        "abu-al-harith-an-al-kisai": "abu-al-harith-an-alkisai",
        // 15. Ibn Jammaz
        "ibn-jammaz": "ibn-jammaz-an-abi-jafar",
        "jammaz": "ibn-jammaz-an-abi-jafar",
        "ibn-jammaz-an-abi-jafar": "ibn-jammaz-an-abi-jafar",
        "ibn-jammaz-an-abu-jafar": "ibn-jammaz-an-abi-jafar",
        // 16. Ibn Wardan
        "ibn-wardan": "ibn-wardan-an-abi-jafar",
        "wardan": "ibn-wardan-an-abi-jafar",
        "ibn-wardan-an-abi-jafar": "ibn-wardan-an-abi-jafar",
        "ibn-wardan-an-abu-jafar": "ibn-wardan-an-abi-jafar",
        // 17. Ruwais & Rawh
        "ruwais-rawh": "rowis-rawh-an-yakoob",
        "rowis-rawh": "rowis-rawh-an-yakoob",
        "ruways-rawh": "rowis-rawh-an-yakoob",
        "rawh-ruwais": "rowis-rawh-an-yakoob",
        "ruwais-and-rawh": "rowis-rawh-an-yakoob",
        "rowis-rawh-an-yakoob": "rowis-rawh-an-yakoob",
        "rowis-and-rawh-an-yakoob-al-hadrami": "rowis-rawh-an-yakoob",
        "ruwais-rawh-an-yaqub": "rowis-rawh-an-yakoob",
        // 18. Rawh
        "rawh": "rawh-an-yaqub",
        "rawh-an-yaqub": "rawh-an-yaqub",
        "rawh-an-yakoob": "rawh-an-yaqub",
        // 19. Ruwais
        "ruwais": "ruwais-an-yaqub",
        "ruways": "ruwais-an-yaqub",
        "rowis": "ruwais-an-yaqub",
        "ruwais-an-yaqub": "ruwais-an-yaqub",
        "ruways-an-yaqub": "ruwais-an-yaqub",
        "ruwais-an-yakoob": "ruwais-an-yaqub",
        // 20. Idris
        "idris": "idris-an-khalaf",
        "idrees": "idris-an-khalaf",
        "idris-an-khalaf": "idris-an-khalaf",
        "idris-an-khalaf-al-bazzar": "idris-an-khalaf",
        // 21. Ishaq
        "ishaq": "ishaq-an-khalaf",
        "ishaaq": "ishaq-an-khalaf",
        "ishaq-an-khalaf": "ishaq-an-khalaf",
        "ishaq-an-khalaf-al-bazzar": "ishaq-an-khalaf",
    ]

    private static func normalizeRewayahToken(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return "" }
        var out = ""
        out.reserveCapacity(trimmed.count)
        var previousWasHyphen = false
        for scalar in trimmed.unicodeScalars {
            switch scalar {
            case "'", "\u{2018}", "\u{2019}", "`":
                // Strip apostrophes (e.g. `A'n` -> `an`, `Shu'bah` -> `shubah`, `Nafi'` -> `nafi`)
                continue
            case "&":
                if !previousWasHyphen && !out.isEmpty {
                    out.append("-")
                }
                out.append("and")
                previousWasHyphen = false
            case "-", "_", " ", "\t", "\n", "(", ")", "/", ".":
                if !previousWasHyphen && !out.isEmpty {
                    out.append("-")
                    previousWasHyphen = true
                }
            default:
                out.unicodeScalars.append(scalar)
                previousWasHyphen = false
            }
        }
        while out.hasSuffix("-") {
            out.removeLast()
        }
        return out
    }

    /// Maps every short Rust catalog slug (all 21 `CANONICAL_REWAYAT_REGISTRY` slugs),
    /// long locale key, underscore/case variant, or raw API name to its exact key in
    /// `content:rewayat.entries.<key>.displayName`.
    public static func canonicalRewayahLocaleKey(for slug: String) -> String {
        let normalized = normalizeRewayahToken(slug)
        guard !normalized.isEmpty else { return "" }
        if let exact = normalizedSlugToCanonicalLocaleKey[normalized] {
            return exact
        }
        // Safe ordered substring resolution (disambiguating compound/teacher names first).
        if (normalized.contains("ruwais") || normalized.contains("ruways") || normalized.contains("rowis"))
            && normalized.contains("rawh") {
            return "rowis-rawh-an-yakoob"
        }
        if normalized.contains("idris") || normalized.contains("idrees") {
            return "idris-an-khalaf"
        }
        if normalized.contains("ishaq") || normalized.contains("ishaaq") {
            return "ishaq-an-khalaf"
        }
        if normalized.contains("duri") || normalized.contains("dori") || normalized.contains("dorai") {
            if normalized.contains("kisa") {
                return "aldorai-an-alkisaai"
            }
            return "aldori-an-abi-amr"
        }
        if normalized.contains("harith") {
            return "abu-al-harith-an-alkisai"
        }
        if normalized.contains("hafs") {
            return "hafs-an-assem"
        }
        if normalized.contains("warsh") {
            return "warsh-an-nafi"
        }
        if normalized.contains("qalon") || normalized.contains("qalun") {
            return "qalon-an-nafi"
        }
        if normalized.contains("shubah") || normalized.contains("shobah") || normalized.contains("shuba") {
            return "shubah-an-assem"
        }
        if normalized.contains("bazzi") || normalized.contains("bizi") {
            return "albizi-an-ibn-katheer"
        }
        if normalized.contains("qunbul") || normalized.contains("qunbol") {
            return "qunbol-an-ibn-katheer"
        }
        if normalized.contains("susi") || normalized.contains("sosi") {
            return "assosi-an-abi-amr"
        }
        if normalized.contains("dhakwan") || normalized.contains("thakwan") {
            return "ibn-thakwan-an-ibn-amer"
        }
        if normalized.contains("hisham") || normalized.contains("hesham") {
            return "hesham-an-ibn-amer"
        }
        if normalized.contains("khallad") {
            return "khallad-an-hamzah"
        }
        if normalized.contains("khalaf") {
            return "khalaf-an-hamzah"
        }
        if normalized.contains("jammaz") {
            return "ibn-jammaz-an-abi-jafar"
        }
        if normalized.contains("wardan") {
            return "ibn-wardan-an-abi-jafar"
        }
        if normalized.contains("rawh") {
            return "rawh-an-yaqub"
        }
        if normalized.contains("ruwais") || normalized.contains("ruways") || normalized.contains("rowis") {
            return "ruwais-an-yaqub"
        }
        return normalized
    }

    public static func localizedRewayahName(
        slug: String,
        fallback: String,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        localizedRewayahName(slug: slug, fallback: fallback, optionalEngine: engine, language: language)
    }

    internal static func localizedRewayahName(
        slug: String,
        fallback: String,
        optionalEngine engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        let primaryKey = canonicalRewayahLocaleKey(for: slug)
        let canonicalKey: String = {
            if canonicalRewayahFallbackNames[primaryKey] != nil {
                return primaryKey
            }
            let fallbackKey = canonicalRewayahLocaleKey(for: fallback)
            if canonicalRewayahFallbackNames[fallbackKey] != nil {
                return fallbackKey
            }
            return primaryKey.isEmpty ? fallbackKey : primaryKey
        }()

        if !canonicalKey.isEmpty, let engine, engine.currentLanguage() == language {
            let i18nKey = "content:rewayat.entries.\(canonicalKey).displayName"
            let translated = engine.translateLocalized(i18nKey, localizeDigits: true)
            if !translated.isEmpty && translated != i18nKey && !translated.hasPrefix("content:") {
                return translated
            }
        }

        if let known = canonicalRewayahFallbackNames[canonicalKey] {
            return language == .ar ? known.ar : known.en
        }

        let trimmedFallback = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedFallback.isEmpty ? slug : trimmedFallback
    }

    public static func localizedRecitationStyle(
        _ style: RecitationStyleKind,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        localizedRecitationStyle(style, optionalEngine: engine, language: language)
    }

    internal static func localizedRecitationStyle(
        _ style: RecitationStyleKind,
        optionalEngine engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        let (key, en, ar): (String, String, String) = switch style {
        case .murattal:
            ("common:styles.murattal", "Murattal", "مرتل")
        case .mojawwad:
            ("common:styles.mojawwad", "Mojawwad", "مجوّد")
        case .muallim:
            ("common:styles.molim", "Molim", "معلّم")
        }
        if let engine, engine.currentLanguage() == language {
            let translated = engine.translateLocalized(key, localizeDigits: true)
            if !translated.isEmpty && translated != key && !translated.hasPrefix("common:") {
                return translated
            }
        }
        return language == .ar ? ar : en
    }

    public static func localizedRecitationStyleRaw(
        _ rawStyle: String,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        localizedRecitationStyleRaw(rawStyle, optionalEngine: engine, language: language)
    }

    internal static func localizedRecitationStyleRaw(
        _ rawStyle: String,
        optionalEngine engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        let trimmed = rawStyle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        guard let name = knownRecitationStyleName(trimmed, engine: engine, language: language) else {
            return trimmed.capitalized
        }
        guard let number = recitationStyleNumber(trimmed) else { return name }
        return "\(name) \(ListeningFormatting.localizeDigits(number, language: language))"
    }

    /// The number that tells two recordings in one style apart ("murattal 2"); a bare "4" is a style code.
    private static func recitationStyleNumber(_ style: String) -> String? {
        let digits = String(style.reversed().prefix { ("0"..."9").contains($0) }.reversed())
        guard !digits.isEmpty, digits.count < style.count else { return nil }
        return digits
    }

    private static func knownRecitationStyleName(
        _ style: String,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String? {
        let compact = normalizeRewayahToken(style).replacingOccurrences(of: "-", with: "")
        if compact == "4" || compact.hasPrefix("murattal") || compact.hasPrefix("muratal") {
            return localizedRecitationStyle(.murattal, optionalEngine: engine, language: language)
        }
        if compact.hasPrefix("mojawwad") || compact.hasPrefix("mujawwad")
            || compact.hasPrefix("mojawad") || compact.hasPrefix("mujawad") {
            return localizedRecitationStyle(.mojawwad, optionalEngine: engine, language: language)
        }
        if compact.hasPrefix("molim") || compact.hasPrefix("muallim") || compact.hasPrefix("mualim")
            || compact.hasPrefix("moallim") || compact.hasPrefix("moalim") || compact == "teacher" {
            return localizedRecitationStyle(.muallim, optionalEngine: engine, language: language)
        }
        if compact.hasPrefix("hadr") {
            let key = "content:recitation.styles.hadr"
            if let engine, engine.currentLanguage() == language {
                let translated = engine.translateLocalized(key, localizeDigits: true)
                if !translated.isEmpty && translated != key && !translated.hasPrefix("content:") {
                    return translated
                }
            }
            return language == .ar ? "حدر" : "Hadr"
        }
        return nil
    }

    /// The reciter header passes `player:reciterProfile.rewayatCount`, whose Arabic forms differ.
    public static func rewayatCountLabel(
        _ count: Int,
        engine: any BayaanEngineProtocol,
        language: LanguageCode,
        key: String = "sheets:favoriteReciters.rewayatCount"
    ) -> String {
        let num = formatInt(count, engine: engine)
        return BayaanLocalizedText.tPlural(
            engine,
            key,
            count: Int64(count),
            params: [TranslationParam(key: "count", value: num)],
            language: language,
            en: count == 1 ? "\(num) rewayah" : "\(num) rewayat",
            ar: arabicCount(
                count,
                zero: "لا توجد روايات",
                one: "رواية واحدة",
                two: "روايتان",
                few: "\(num) روايات",
                other: "\(num) رواية"
            )
        )
    }

    public static func reciterRewayatSubtitle(
        _ reciter: CatalogReciter,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        let uniqueNames = uniqueRewayatNames(in: reciter.rewayat, engine: engine, language: language)
        if uniqueNames.count == 1, let only = uniqueNames.first {
            return only
        }
        let count = uniqueNames.isEmpty ? reciter.rewayat.count : uniqueNames.count
        return rewayatCountLabel(count, engine: engine, language: language)
    }

    public static func systemPlaylistDuration(
        seconds: UInt32,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String? {
        guard seconds > 0 else { return nil }
        let hours = Int(seconds / 3600)
        let minutes = Int((seconds % 3600) / 60)
        if hours > 0 {
            let hStr = formatInt(hours, engine: engine)
            if minutes > 0 {
                let mStr = formatInt(minutes, engine: engine)
                return language == .ar ? "\(hStr) س \(mStr) د" : "\(hStr)h \(mStr)m"
            }
            return language == .ar ? "\(hStr) س" : "\(hStr)h"
        }
        let mStr = formatInt(max(1, minutes), engine: engine)
        return language == .ar ? "\(mStr) د" : "\(mStr)m"
    }

    public static func rewayatTabLabel(_ rew: CatalogRewayatStream) -> String {
        let base = rew.displayName.isEmpty ? rew.rawName : rew.displayName
        let styleLabel = rew.style.displayName
        return styleLabel.isEmpty ? base : "\(base) · \(styleLabel)"
    }

    /// Deduplicates `streams` by canonical rewayah (merging Murattal / Mujawwad / Muallim style
    /// variants of the same rewayah so cards, collection rows, and reciter detail agree on the true count).
    public static func uniqueRewayatNames(
        in streams: [CatalogRewayatStream],
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode = .en
    ) -> [String] {
        var uniqueLocalizedNames: [String] = []
        var seen = Set<String>()
        for rew in streams {
            let rawFallback = rew.displayName.isEmpty ? rew.rawName : rew.displayName
            let canonicalKey = canonicalRewayahLocaleKey(for: rew.slug.isEmpty ? rew.rawName : rew.slug)
            let dedupeKey = canonicalKey.isEmpty
                ? rew.rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                : canonicalKey
            if !dedupeKey.isEmpty && seen.insert(dedupeKey).inserted {
                uniqueLocalizedNames.append(
                    localizedRewayahName(
                        slug: rew.slug,
                        fallback: rawFallback,
                        optionalEngine: engine,
                        language: language
                    )
                )
            }
        }
        return uniqueLocalizedNames
    }

    public static func countUniqueRewayat(in streams: [CatalogRewayatStream]) -> Int {
        let count = uniqueRewayatNames(in: streams).count
        return count > 0 ? count : streams.count
    }

    public static func countUniqueRewayat(for reciter: CatalogReciter) -> Int {
        countUniqueRewayat(in: reciter.rewayat)
    }

    /// Unique rewayah subtitle for `BrowseReciterCard` matching `BrowseReciterCard.tsx:162-199`:
    /// `> 1` unique rewayah names -> `"<N> rewayat available"`, else single localized rewayah display name.
    public static func browseReciterCardSubtitle(
        _ reciter: CatalogReciter,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        let uniqueLocalizedNames = uniqueRewayatNames(
            in: reciter.rewayat,
            engine: engine,
            language: language
        )
        if uniqueLocalizedNames.count > 1 {
            let count = uniqueLocalizedNames.count
            let countStr = engine.map { formatInt(count, engine: $0) } ?? "\(count)"
            if let engine, engine.currentLanguage() == language {
                let key = "collection:searchModal.rewayatAvailable"
                let translated = engine.translatePlural(
                    key: key,
                    count: Int64(count),
                    params: [TranslationParam(key: "count", value: countStr)]
                )
                if !translated.isEmpty && translated != key && !translated.hasPrefix("collection:") && !translated.contains("{{") {
                    return translated
                }
            }
            if language == .ar {
                if count == 2 { return "روايتان متاحتان" }
                let mod100 = abs(count) % 100
                if (3...10).contains(mod100) { return "\(countStr) روايات متاحة" }
                return "\(countStr) رواية متاحة"
            }
            return "\(countStr) rewayat available"
        }
        if let first = uniqueLocalizedNames.first, !first.isEmpty {
            return first
        }
        if let fallback = reciter.rewayat.first {
            let rawFallback = fallback.displayName.isEmpty ? fallback.rawName : fallback.displayName
            return localizedRewayahName(
                slug: fallback.slug,
                fallback: rawFallback,
                optionalEngine: engine,
                language: language
            )
        }
        return localizedRewayahName(
            slug: "hafs",
            fallback: "Hafs",
            optionalEngine: engine,
            language: language
        )
    }

    public static func countUniqueSurahs(for reciter: CatalogReciter) -> Int {
        var unique = Set<UInt16>()
        for rew in reciter.rewayat {
            if rew.surahList.isEmpty {
                if rew.surahTotal > 0 {
                    for id in UInt16(1)...min(UInt16(114), rew.surahTotal) {
                        unique.insert(id)
                    }
                }
            } else {
                for id in rew.surahList {
                    unique.insert(id)
                }
            }
        }
        return unique.count
    }

    public static func playlistTitle(_ meta: SystemPlaylistLocalizedMetaModel, language: LanguageCode) -> String {
        language == .ar ? meta.titleAr : meta.titleEn
    }

    public static func playlistSubtitle(_ meta: SystemPlaylistLocalizedMetaModel, language: LanguageCode) -> String? {
        guard language == .ar else { return meta.subtitleEn }
        return meta.subtitleAr.map { ListeningFormatting.localizeDigits($0, language: language) }
    }

    public static func playlistDescription(_ meta: SystemPlaylistLocalizedMetaModel, language: LanguageCode) -> String {
        language == .ar ? meta.descriptionAr : meta.descriptionEn
    }

    public static func juzLabel(
        juz: UInt8,
        labelEn: String,
        labelAr: String,
        language: LanguageCode
    ) -> String {
        let raw = language == .ar ? labelAr : labelEn
        if !raw.isEmpty { return ListeningFormatting.localizeDigits(raw, language: language) }
        if juz == 30 { return language == .ar ? "جزء عمّ" : "Juz 'Amma" }
        return ListeningFormatting.localizeDigits(language == .ar ? "الجزء \(juz)" : "Juz \(juz)", language: language)
    }

    // MARK: - Verse Labels in Another Rewayah (`mushafSearchVerses.ts` `hitLabel`)

    /// The verse of another rewayah that holds the Hafs word `slot` (1-based) of `hafsKey`: the last one that
    /// starts at or before it. `nil` for the Fatihah basmala where the rewayah does not number it.
    static func verseUnit(
        holding hafsKey: VerseKey,
        slot: UInt32,
        in units: [VerseUnitModel]
    ) -> VerseUnitModel? {
        let target = (UInt32(hafsKey.ayah), max(slot, 1))
        var found: VerseUnitModel?
        var foundStart: (UInt32, UInt32) = (0, 0)
        for unit in units where unit.surah == hafsKey.surah && unit.ayah > 0 {
            guard let start = anchorStart(unit.anchorKey, surah: hafsKey.surah),
                  start <= target,
                  start >= foundStart
            else { continue }
            found = unit
            foundStart = start
        }
        return found
    }

    /// The Hafs (ayah, word) of an anchor key "S:A" or "S:A:W".
    private static func anchorStart(_ key: String, surah: UInt16) -> (UInt32, UInt32)? {
        let parts = key.split(separator: ":").compactMap { UInt32($0) }
        guard (2...3).contains(parts.count), parts[0] == UInt32(surah) else { return nil }
        return (parts[1], parts.count == 3 ? parts[2] : 1)
    }

    /// Names an ayah found in the Hafs text as the mushaf on screen numbers it: "Quraysh 106:5 · Warsh".
    /// While `units` is empty, or no verse holds the word: "Quraysh 106:4 · Hafs".
    static func verseLabel(
        surahName: String,
        hafsKey: VerseKey,
        positions: [UInt32],
        rewayah: RewayahId,
        units: [VerseUnitModel],
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        guard rewayah != .hafs else {
            return "\(surahName) \(ListeningFormatting.localizeDigits(hafsKey.keyString, language: language))"
        }
        let unit = verseUnit(holding: hafsKey, slot: positions.min() ?? 1, in: units)
        let key = ListeningFormatting.localizeDigits(unit?.key ?? hafsKey.keyString, language: language)
        let shown: RewayahId = unit == nil ? .hafs : rewayah
        let short = BayaanPlayerStudyL10n.shortRewayah(shown, engine: engine, language: language)
        return "\(surahName) \(key) · \(short)"
    }

    /// Verse units by surah for `verseLabel`, read off the main actor; empty for Hafs, which needs none.
    static func loadVerseUnits(
        rewayah: RewayahId,
        surahs: Set<UInt16>,
        engine: any BayaanEngineProtocol
    ) async -> [UInt16: [VerseUnitModel]] {
        guard rewayah != .hafs, !surahs.isEmpty else { return [:] }
        return await Task.detached(priority: .userInitiated) {
            var units: [UInt16: [VerseUnitModel]] = [:]
            for surah in surahs {
                units[surah] = (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
            }
            return units
        }.value
    }
}

// MARK: - Gradient Text Palette (`VISUAL_SPEC_M5_M6_M7.json:102-113` `GRADIENT_COLORS`)

public enum M5GradientPalette {
    public static let colorsHex: [String] = [
        "#FF6B6B", "#4ECDC4", "#45B7D1", "#96CEB4", "#FF9F43", "#6C5CE7",
        "#A8E6CF", "#FFD93D", "#FF85A2", "#64B5F6", "#81C784", "#FFB74D",
    ]

    public static func pair(for seed: Int) -> [Color] {
        let idx1 = abs(seed) % colorsHex.count
        let idx2 = abs(seed + 4) % colorsHex.count
        return [Color(bayaanHex: colorsHex[idx1]), Color(bayaanHex: colorsHex[idx2])]
    }
}

/// Renders text with a deterministic diagonal gradient matching `GradientText` on playing tracks.
public struct M5GradientText: View {
    public let text: String
    public let font: Font
    public let seed: Int
    public let lineLimit: Int

    public init(_ text: String, font: Font, seed: Int, lineLimit: Int = 1) {
        self.text = text
        self.font = font
        self.seed = seed
        self.lineLimit = lineLimit
    }

    public var body: some View {
        Text(text)
            .font(font)
            .lineLimit(lineLimit)
            .foregroundStyle(
                LinearGradient(
                    colors: M5GradientPalette.pair(for: seed),
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
    }
}

// MARK: - Crisp Circular Progress Ring (`CircularProgress.tsx` 1:1)

public struct M5CircularProgressRing: View {
    public let progress: Double
    public let size: CGFloat
    public let strokeWidth: CGFloat
    public let color: Color

    public init(
        progress: Double,
        size: CGFloat = 14,
        strokeWidth: CGFloat = 1.8,
        color: Color
    ) {
        self.progress = min(1.0, max(0.0, progress))
        self.size = size
        self.strokeWidth = strokeWidth
        self.color = color
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.22), lineWidth: strokeWidth)
            Circle()
                .trim(from: 0, to: max(0.06, progress))
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Follow Along Badge (`FollowAlongBadge.tsx` 1:1)

public struct M5FollowAlongBadge: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public var compact: Bool

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public var body: some View {
        HStack(spacing: BayaanScale.ms(3)) {
            BayaanIconView(
                .locate,
                size: BayaanScale.ms(compact ? 9 : 10),
                color: theme.textSecondary
            )
            Text(BayaanLocalizedText.t(
                nil,
                "collection:followAlongBadge",
                language: language,
                en: "Follow Along",
                ar: "المتابعة مع التلاوة"
            ))
                .font(BayaanFont.ui(
                    size: compact ? BayaanScale.ms(8) : BayaanScale.ms(8.5),
                    weight: .medium,
                    language: language
                ))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, BayaanScale.ms(compact ? 5 : 6))
        .padding(.vertical, BayaanScale.ms(2))
        .background(
            theme.text.opacity(0.06),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
        )
    }
}

// MARK: - Exact Feather Vector Icons (`viewBox="0 0 24 24"`, `strokeWidth: 2`, round cap/join)

public enum M5FeatherGlyph: String, Sendable {
    case search
    case arrowUp
    case arrowDown
    case calendar
    case list
    case grid
    case moreHorizontal
    case sliders
    case bookOpen
    case music
    case clock
    case plus
    case x
    case chevronRight
    case heart
    case trash
    case share
    case mic

    var flipsForRTL: Bool {
        switch self {
        case .chevronRight, .list:
            return true
        case .search, .arrowUp, .arrowDown, .calendar, .grid, .moreHorizontal,
             .sliders, .bookOpen, .music, .clock, .plus, .x, .heart, .trash, .share, .mic:
            return false
        }
    }
}

public struct M5FeatherIconView: View {
    public let glyph: M5FeatherGlyph
    public let size: CGFloat
    public let color: Color
    public var lineWidth: CGFloat
    public var filled: Bool

    public init(
        _ glyph: M5FeatherGlyph,
        size: CGFloat = 18,
        color: Color,
        lineWidth: CGFloat = 2.0,
        filled: Bool = false
    ) {
        self.glyph = glyph
        self.size = size
        self.color = color
        self.lineWidth = lineWidth
        self.filled = filled
    }

    public var body: some View {
        Canvas { ctx, sz in
            let s = min(sz.width, sz.height) / 24.0
            let stroke = StrokeStyle(lineWidth: lineWidth * s, lineCap: .round, lineJoin: .round)

            switch glyph {
            case .search:
                ctx.stroke(Path(ellipseIn: CGRect(x: 3 * s, y: 3 * s, width: 16 * s, height: 16 * s)), with: .color(color), style: stroke)
                var handle = Path()
                handle.move(to: CGPoint(x: 21 * s, y: 21 * s))
                handle.addLine(to: CGPoint(x: 16.65 * s, y: 16.65 * s))
                ctx.stroke(handle, with: .color(color), style: stroke)

            case .arrowUp:
                var p = Path()
                p.move(to: CGPoint(x: 12 * s, y: 19 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 5 * s))
                p.move(to: CGPoint(x: 5 * s, y: 12 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 5 * s))
                p.addLine(to: CGPoint(x: 19 * s, y: 12 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .arrowDown:
                var p = Path()
                p.move(to: CGPoint(x: 12 * s, y: 5 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 19 * s))
                p.move(to: CGPoint(x: 19 * s, y: 12 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 19 * s))
                p.addLine(to: CGPoint(x: 5 * s, y: 12 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .calendar:
                ctx.stroke(
                    Path(roundedRect: CGRect(x: 3 * s, y: 4 * s, width: 18 * s, height: 18 * s), cornerRadius: 2 * s),
                    with: .color(color),
                    style: stroke
                )
                var p = Path()
                p.move(to: CGPoint(x: 16 * s, y: 2 * s))
                p.addLine(to: CGPoint(x: 16 * s, y: 6 * s))
                p.move(to: CGPoint(x: 8 * s, y: 2 * s))
                p.addLine(to: CGPoint(x: 8 * s, y: 6 * s))
                p.move(to: CGPoint(x: 3 * s, y: 10 * s))
                p.addLine(to: CGPoint(x: 21 * s, y: 10 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .list:
                var p = Path()
                for y in [6.0, 12.0, 18.0] {
                    p.move(to: CGPoint(x: 8 * s, y: y * s))
                    p.addLine(to: CGPoint(x: 21 * s, y: y * s))
                    p.move(to: CGPoint(x: 3 * s, y: y * s))
                    p.addLine(to: CGPoint(x: 3.01 * s, y: y * s))
                }
                ctx.stroke(p, with: .color(color), style: stroke)

            case .grid:
                for (x, y) in [(3.0, 3.0), (14.0, 3.0), (14.0, 14.0), (3.0, 14.0)] {
                    ctx.stroke(
                        Path(roundedRect: CGRect(x: x * s, y: y * s, width: 7 * s, height: 7 * s), cornerRadius: 1 * s),
                        with: .color(color),
                        style: stroke
                    )
                }

            case .moreHorizontal:
                for cx in [5.0, 12.0, 19.0] {
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: (cx - 1.5) * s, y: 10.5 * s, width: 3 * s, height: 3 * s)),
                        with: .color(color)
                    )
                }

            case .sliders:
                var p = Path()
                p.move(to: CGPoint(x: 4 * s, y: 21 * s)); p.addLine(to: CGPoint(x: 4 * s, y: 14 * s))
                p.move(to: CGPoint(x: 4 * s, y: 10 * s)); p.addLine(to: CGPoint(x: 4 * s, y: 3 * s))
                p.move(to: CGPoint(x: 12 * s, y: 21 * s)); p.addLine(to: CGPoint(x: 12 * s, y: 12 * s))
                p.move(to: CGPoint(x: 12 * s, y: 8 * s)); p.addLine(to: CGPoint(x: 12 * s, y: 3 * s))
                p.move(to: CGPoint(x: 20 * s, y: 21 * s)); p.addLine(to: CGPoint(x: 20 * s, y: 16 * s))
                p.move(to: CGPoint(x: 20 * s, y: 12 * s)); p.addLine(to: CGPoint(x: 20 * s, y: 3 * s))
                p.move(to: CGPoint(x: 1 * s, y: 14 * s)); p.addLine(to: CGPoint(x: 7 * s, y: 14 * s))
                p.move(to: CGPoint(x: 9 * s, y: 8 * s)); p.addLine(to: CGPoint(x: 15 * s, y: 8 * s))
                p.move(to: CGPoint(x: 17 * s, y: 16 * s)); p.addLine(to: CGPoint(x: 23 * s, y: 16 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .bookOpen:
                var p = Path()
                p.move(to: CGPoint(x: 2 * s, y: 3 * s))
                p.addLine(to: CGPoint(x: 8 * s, y: 3 * s))
                p.addQuadCurve(to: CGPoint(x: 12 * s, y: 7 * s), control: CGPoint(x: 12 * s, y: 3 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 21 * s))
                p.addQuadCurve(to: CGPoint(x: 9 * s, y: 18 * s), control: CGPoint(x: 12 * s, y: 18 * s))
                p.addLine(to: CGPoint(x: 2 * s, y: 18 * s))
                p.closeSubpath()

                p.move(to: CGPoint(x: 22 * s, y: 3 * s))
                p.addLine(to: CGPoint(x: 16 * s, y: 3 * s))
                p.addQuadCurve(to: CGPoint(x: 12 * s, y: 7 * s), control: CGPoint(x: 12 * s, y: 3 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 21 * s))
                p.addQuadCurve(to: CGPoint(x: 15 * s, y: 18 * s), control: CGPoint(x: 12 * s, y: 18 * s))
                p.addLine(to: CGPoint(x: 22 * s, y: 18 * s))
                p.closeSubpath()
                ctx.stroke(p, with: .color(color), style: stroke)

            case .music:
                var p = Path()
                p.move(to: CGPoint(x: 9 * s, y: 18 * s))
                p.addLine(to: CGPoint(x: 9 * s, y: 5 * s))
                p.addLine(to: CGPoint(x: 21 * s, y: 3 * s))
                p.addLine(to: CGPoint(x: 21 * s, y: 16 * s))
                ctx.stroke(p, with: .color(color), style: stroke)
                ctx.stroke(Path(ellipseIn: CGRect(x: 3 * s, y: 15 * s, width: 6 * s, height: 6 * s)), with: .color(color), style: stroke)
                ctx.stroke(Path(ellipseIn: CGRect(x: 15 * s, y: 13 * s, width: 6 * s, height: 6 * s)), with: .color(color), style: stroke)

            case .clock:
                ctx.stroke(Path(ellipseIn: CGRect(x: 2 * s, y: 2 * s, width: 20 * s, height: 20 * s)), with: .color(color), style: stroke)
                var hands = Path()
                hands.move(to: CGPoint(x: 12 * s, y: 6 * s))
                hands.addLine(to: CGPoint(x: 12 * s, y: 12 * s))
                hands.addLine(to: CGPoint(x: 16 * s, y: 14 * s))
                ctx.stroke(hands, with: .color(color), style: stroke)

            case .plus:
                var p = Path()
                p.move(to: CGPoint(x: 12 * s, y: 5 * s)); p.addLine(to: CGPoint(x: 12 * s, y: 19 * s))
                p.move(to: CGPoint(x: 5 * s, y: 12 * s)); p.addLine(to: CGPoint(x: 19 * s, y: 12 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .x:
                var p = Path()
                p.move(to: CGPoint(x: 18 * s, y: 6 * s)); p.addLine(to: CGPoint(x: 6 * s, y: 18 * s))
                p.move(to: CGPoint(x: 6 * s, y: 6 * s)); p.addLine(to: CGPoint(x: 18 * s, y: 18 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .chevronRight:
                var p = Path()
                p.move(to: CGPoint(x: 9 * s, y: 18 * s))
                p.addLine(to: CGPoint(x: 15 * s, y: 12 * s))
                p.addLine(to: CGPoint(x: 9 * s, y: 6 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .heart:
                var p = Path()
                p.move(to: CGPoint(x: 12 * s, y: 21.35 * s))
                p.addCurve(
                    to: CGPoint(x: 2 * s, y: 8.5 * s),
                    control1: CGPoint(x: 5.5 * s, y: 16 * s),
                    control2: CGPoint(x: 2 * s, y: 12.6 * s)
                )
                p.addCurve(
                    to: CGPoint(x: 7.5 * s, y: 3 * s),
                    control1: CGPoint(x: 2 * s, y: 5.2 * s),
                    control2: CGPoint(x: 4.5 * s, y: 3 * s)
                )
                p.addCurve(
                    to: CGPoint(x: 12 * s, y: 5.6 * s),
                    control1: CGPoint(x: 9.4 * s, y: 3 * s),
                    control2: CGPoint(x: 11 * s, y: 4 * s)
                )
                p.addCurve(
                    to: CGPoint(x: 16.5 * s, y: 3 * s),
                    control1: CGPoint(x: 13 * s, y: 4 * s),
                    control2: CGPoint(x: 14.6 * s, y: 3 * s)
                )
                p.addCurve(
                    to: CGPoint(x: 22 * s, y: 8.5 * s),
                    control1: CGPoint(x: 19.5 * s, y: 3 * s),
                    control2: CGPoint(x: 22 * s, y: 5.2 * s)
                )
                p.addCurve(
                    to: CGPoint(x: 12 * s, y: 21.35 * s),
                    control1: CGPoint(x: 22 * s, y: 12.6 * s),
                    control2: CGPoint(x: 18.5 * s, y: 16 * s)
                )
                p.closeSubpath()
                if filled {
                    ctx.fill(p, with: .color(color))
                }
                ctx.stroke(p, with: .color(color), style: stroke)

            case .trash:
                var p = Path()
                p.move(to: CGPoint(x: 3 * s, y: 6 * s)); p.addLine(to: CGPoint(x: 21 * s, y: 6 * s))
                p.move(to: CGPoint(x: 19 * s, y: 6 * s))
                p.addLine(to: CGPoint(x: 18 * s, y: 20 * s))
                p.addQuadCurve(to: CGPoint(x: 16 * s, y: 22 * s), control: CGPoint(x: 18 * s, y: 22 * s))
                p.addLine(to: CGPoint(x: 8 * s, y: 22 * s))
                p.addQuadCurve(to: CGPoint(x: 6 * s, y: 20 * s), control: CGPoint(x: 6 * s, y: 22 * s))
                p.addLine(to: CGPoint(x: 5 * s, y: 6 * s))
                p.move(to: CGPoint(x: 8 * s, y: 6 * s))
                p.addLine(to: CGPoint(x: 8 * s, y: 4 * s))
                p.addQuadCurve(to: CGPoint(x: 10 * s, y: 2 * s), control: CGPoint(x: 8 * s, y: 2 * s))
                p.addLine(to: CGPoint(x: 14 * s, y: 2 * s))
                p.addQuadCurve(to: CGPoint(x: 16 * s, y: 4 * s), control: CGPoint(x: 16 * s, y: 2 * s))
                p.addLine(to: CGPoint(x: 16 * s, y: 6 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .share:
                var p = Path()
                p.move(to: CGPoint(x: 4 * s, y: 12 * s))
                p.addLine(to: CGPoint(x: 4 * s, y: 20 * s))
                p.addQuadCurve(to: CGPoint(x: 6 * s, y: 22 * s), control: CGPoint(x: 4 * s, y: 22 * s))
                p.addLine(to: CGPoint(x: 18 * s, y: 22 * s))
                p.addQuadCurve(to: CGPoint(x: 20 * s, y: 20 * s), control: CGPoint(x: 20 * s, y: 22 * s))
                p.addLine(to: CGPoint(x: 20 * s, y: 12 * s))
                p.move(to: CGPoint(x: 16 * s, y: 6 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 2 * s))
                p.addLine(to: CGPoint(x: 8 * s, y: 6 * s))
                p.move(to: CGPoint(x: 12 * s, y: 2 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 15 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .mic:
                ctx.stroke(
                    Path(roundedRect: CGRect(x: 9 * s, y: 1 * s, width: 6 * s, height: 12 * s), cornerRadius: 3 * s),
                    with: .color(color),
                    style: stroke
                )
                var arc = Path()
                arc.addArc(
                    center: CGPoint(x: 12 * s, y: 10 * s),
                    radius: 7 * s,
                    startAngle: .degrees(0),
                    endAngle: .degrees(180),
                    clockwise: false
                )
                arc.move(to: CGPoint(x: 12 * s, y: 17 * s))
                arc.addLine(to: CGPoint(x: 12 * s, y: 23 * s))
                arc.move(to: CGPoint(x: 8 * s, y: 23 * s))
                arc.addLine(to: CGPoint(x: 16 * s, y: 23 * s))
                ctx.stroke(arc, with: .color(color), style: stroke)
            }
        }
        .frame(width: size, height: size)
        .flipsForRightToLeftLayoutDirection(glyph.flipsForRTL)
        .accessibilityHidden(true)
    }
}

// MARK: - Thin Native iOS Share Sheet Presenter (`UIActivityViewController` ONLY — Zero `PHPhotoLibrary`)

public enum M5ShareSheetPresenter {
    /// Turns web links into `URL`s: the share sheet treats a `String` as text, without link actions or a preview.
    static func shareItems(_ items: [Any]) -> [Any] {
        items.map { item in
            guard let text = item as? String,
                  !text.contains(where: \.isWhitespace),
                  let url = URL(string: text),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http",
                  url.host != nil
            else { return item }
            return url
        }
    }

    @MainActor
    public static func present(items: [Any]) {
        #if os(iOS)
        guard !items.isEmpty else { return }
        present(shareItems(items), retriesLeft: 20)
        #endif
    }

    #if os(iOS)
    @MainActor
    private static func present(_ items: [Any], retriesLeft: Int) {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        guard let root = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
            ?? scene?.windows.first?.rootViewController
        else { return }
        var top = root
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        if top.presentedViewController != nil, retriesLeft > 0 {
            // UIKit drops a presentation made while the menu that asked for it is still closing.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 50_000_000)
                present(items, retriesLeft: retriesLeft - 1)
            }
            return
        }
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let pop = activity.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(
                x: top.view.bounds.midX,
                y: top.view.bounds.midY,
                width: 1,
                height: 1
            )
            pop.permittedArrowDirections = []
        }
        top.present(activity, animated: true)
    }
    #endif
}

// MARK: - Safe iOS 26 Liquid Glass Surface Modifier

public struct M5GlassRoundedModifier: ViewModifier {
    public let cornerRadius: CGFloat
    public let fallbackFill: Color
    public let fallbackBorder: Color
    public let fallbackBorderWidth: CGFloat
    public let tintOverlay: Color?

    public init(
        cornerRadius: CGFloat,
        fallbackFill: Color,
        fallbackBorder: Color = .clear,
        fallbackBorderWidth: CGFloat = 1,
        tintOverlay: Color? = nil
    ) {
        self.cornerRadius = cornerRadius
        self.fallbackFill = fallbackFill
        self.fallbackBorder = fallbackBorder
        self.fallbackBorderWidth = fallbackBorderWidth
        self.tintOverlay = tintOverlay
    }

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if os(iOS) && compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if let tintOverlay {
                content.glassEffect(.regular.tint(tintOverlay), in: shape)
            } else {
                content.glassEffect(.regular, in: shape)
            }
        } else {
            fallbackStyled(content, shape: shape)
        }
        #else
        fallbackStyled(content, shape: shape)
        #endif
    }

    private func fallbackStyled(_ content: Content, shape: RoundedRectangle) -> some View {
        content
            .background(fallbackFill, in: shape)
            .overlay(
                shape.stroke(fallbackBorder, lineWidth: fallbackBorderWidth)
            )
    }
}

public extension View {
    func m5GlassCard(
        cornerRadius: CGFloat,
        fallbackFill: Color,
        fallbackBorder: Color = .clear,
        fallbackBorderWidth: CGFloat = 1,
        tintOverlay: Color? = nil
    ) -> some View {
        modifier(
            M5GlassRoundedModifier(
                cornerRadius: cornerRadius,
                fallbackFill: fallbackFill,
                fallbackBorder: fallbackBorder,
                fallbackBorderWidth: fallbackBorderWidth,
                tintOverlay: tintOverlay
            )
        )
    }
}
