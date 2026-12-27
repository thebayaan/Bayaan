import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func setLanguage(_ language: LanguageCode) { lock.withLock { activeLanguage = language } }

    public func currentLanguage() -> LanguageCode { lock.withLock { activeLanguage } }

    public func translate(_ key: String) -> String {
        let lang = currentLanguage()
        let table: [String: [LanguageCode: String]] = [
            "nav.home": [.en: "Home", .ar: "الرئيسية", .ur: "ہوم", .fr: "Accueil", .id: "Beranda"],
            "nav.surahs": [.en: "Surahs", .ar: "السور", .ur: "سورتیں", .fr: "Sourates", .id: "Surah"],
            "nav.search": [.en: "Search", .ar: "بحث", .ur: "تلاش", .fr: "Recherche", .id: "Cari"],
            "nav.adhkar": [.en: "Adhkar", .ar: "الأذكار", .ur: "اذکار", .fr: "Adhkar", .id: "Dzikir"],
            "nav.settings": [.en: "Settings", .ar: "الإعدادات", .ur: "ترتیبات", .fr: "Paramètres", .id: "Pengaturan"],
            "mushaf.title": [.en: "Mushaf", .ar: "المصحف", .ur: "مصحف", .fr: "Mushaf", .id: "Mushaf"],
        ]
        return table[key]?[lang] ?? table[key]?[.en] ?? key
    }

    public func translateWith(key: String, params: [TranslationParam]) -> String {
        var result = translate(key)
        for p in params { result = result.replacingOccurrences(of: "{{\(p.key)}}", with: p.value) }
        return result
    }

    public func translatePlural(key: String, count: Int64, params: [TranslationParam]) -> String {
        translateWith(key: key, params: params + [TranslationParam(key: "count", value: formatNumber(count))])
    }

    public func formatNumber(_ value: Int64) -> String {
        let lang = currentLanguage()
        let formatted = NumberFormatter.localizedString(from: NSNumber(value: value), number: .decimal)
        switch lang {
        case .ar: return convertAsciiDigits(formatted, zeroScalar: 0x0660)
        case .fa: return convertAsciiDigits(formatted, zeroScalar: 0x06F0)
        case .bn: return convertAsciiDigits(formatted, zeroScalar: 0x09E6)
        case .hi: return convertAsciiDigits(formatted, zeroScalar: 0x0966)
        default: return formatted
        }
    }

    public func supportedLanguages() -> [LanguageCode] { LanguageCode.allCases }

    public func languageConfigs() -> [LanguageConfigModel] {
        LanguageCode.allCases.map { code in
            LanguageConfigModel(
                code: code,
                bcp47: code.rawValue,
                endonym: code.endonym,
                englishName: code.rawValue.uppercased(),
                direction: code.direction,
                script: code.isRTL ? .arab : .latn,
                uiFont: code.isRTL ? .plexSansArabic : .manrope,
                allowsLetterSpacing: !code.isRTL,
                scriptNameIsArabic: code == .ar,
                understandsArabic: code == .ar,
                recommendedTranslationId: code == .ar ? nil : BayaanTranslationDefaults.editionId,
                recommendedTafseerId: code == .ar ? "16" : "169"
            )
        }
    }

    public func recommendedContent(for language: LanguageCode) throws -> RecommendedContentModel {
        RecommendedContentModel(
            language: language,
            translationId: language == .ar ? nil : BayaanTranslationDefaults.editionId,
            tafseerId: language == .ar ? "16" : "169",
            needsTranslation: language != .ar,
            defaultActiveTranslations: language == .ar ? [] : [BayaanTranslationDefaults.editionId],
            defaultActiveTafseer: language == .ar ? "16" : "169"
        )
    }
}
#endif
