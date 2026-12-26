import Foundation

/// Language choice, formatting and the translation audit.
public protocol BayaanLocalizationBridge: AnyObject, Sendable {
    func isCurrentLanguageRTL() -> Bool

    func isLanguageRTL(_ language: LanguageCode) -> Bool

    func shippedIosLanguages() -> [LanguageCode]

    func translateLocalized(_ key: String, localizeDigits: Bool) -> String

    func translateWithLocalized(
        key: String,
        params: [TranslationParam],
        localizeDigits: Bool
    ) -> String

    func resolveLanguagePreference(
        storedPreference: String?,
        deviceLocaleTags: [String],
        shippedOnly: Bool
    ) -> ResolvedLanguagePreferenceModel

    func languageChangeRequiresRestart(
        currentLanguage: LanguageCode,
        sessionIsRTL: Bool,
        nextPreference: String,
        deviceLocaleTags: [String],
        shippedOnly: Bool
    ) -> Bool

    func latinLetterSpacing(language: LanguageCode, value: Float) -> Float

    func localizeDigits(language: LanguageCode, text: String) -> String

    func formatDecimal(language: LanguageCode, value: Double, decimals: UInt32) -> String

    func formatDurationLocalized(language: LanguageCode, seconds: UInt64) -> String

    func auditBundledEnArParity() throws -> [LocaleParityReportModel]
}
