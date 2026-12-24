import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func isCurrentLanguageRTL() -> Bool { currentLanguage().isRTL }

    public func isLanguageRTL(_ language: LanguageCode) -> Bool { language.isRTL }

    public func shippedIosLanguages() -> [LanguageCode] { [.en, .ar] }

    public func translateLocalized(_ key: String, localizeDigits _: Bool) -> String {
        translate(key)
    }

    public func translateWithLocalized(
        key: String,
        params: [TranslationParam],
        localizeDigits _: Bool
    ) -> String {
        translateWith(key: key, params: params)
    }

    public func resolveLanguagePreference(
        storedPreference: String?,
        deviceLocaleTags: [String],
        shippedOnly _: Bool
    ) -> ResolvedLanguagePreferenceModel {
        let isAr = storedPreference == "ar" || deviceLocaleTags.first?.hasPrefix("ar") == true
        let resolved: LanguageCode = isAr ? .ar : .en
        return ResolvedLanguagePreferenceModel(
            preferenceKind: storedPreference == nil || storedPreference == "system" ? .system : .explicit,
            explicitLanguage: storedPreference == "ar" ? .ar : (storedPreference == "en" ? .en : nil),
            resolvedLanguage: resolved,
            isRTL: resolved.isRTL,
            defaultShowEnglishReadingAids: resolved != .ar,
            defaultShowTransliteration: resolved != .ar
        )
    }

    public func languageChangeRequiresRestart(
        currentLanguage: LanguageCode,
        sessionIsRTL: Bool,
        nextPreference: String,
        deviceLocaleTags: [String],
        shippedOnly: Bool
    ) -> Bool {
        let next = resolveLanguagePreference(
            storedPreference: nextPreference,
            deviceLocaleTags: deviceLocaleTags,
            shippedOnly: shippedOnly
        ).resolvedLanguage
        return next != currentLanguage || next.isRTL != sessionIsRTL
    }

    public func latinLetterSpacing(language: LanguageCode, value: Float) -> Float {
        language.isRTL ? 0 : value
    }

    public func localizeDigits(language _: LanguageCode, text: String) -> String { text }

    public func formatDecimal(language _: LanguageCode, value: Double, decimals: UInt32) -> String {
        String(format: "%.\(decimals)f", value)
    }

    public func formatDurationLocalized(language _: LanguageCode, seconds: UInt64) -> String {
        "\(seconds / 60):\(String(format: "%02llu", seconds % 60))"
    }

    public func auditBundledEnArParity() throws -> [LocaleParityReportModel] { [] }
}
#endif
