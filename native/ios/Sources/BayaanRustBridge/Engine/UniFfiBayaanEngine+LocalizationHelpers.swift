import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func isCurrentLanguageRTL() -> Bool {
        rawEngine.isCurrentLanguageRtl()
    }

    public func isLanguageRTL(_ language: BayaanCoreModels.LanguageCode) -> Bool {
        rawEngine.isLanguageRtl(language: language.toFfi())
    }

    public func shippedIosLanguages() -> [BayaanCoreModels.LanguageCode] {
        rawEngine.shippedIosLanguages().map { $0.toCoreModel() }
    }

    public func translateLocalized(_ key: String, localizeDigits: Bool) -> String {
        rawEngine.translateLocalized(key: key, localizeDigits: localizeDigits)
    }

    public func translateWithLocalized(
        key: String,
        params: [BayaanCoreModels.TranslationParam],
        localizeDigits: Bool
    ) -> String {
        rawEngine.translateWithLocalized(
            key: key,
            params: params.map { BayaanFFI.FfiTranslationParam(key: $0.key, value: $0.value) },
            localizeDigits: localizeDigits
        )
    }

    public func resolveLanguagePreference(
        storedPreference: String?,
        deviceLocaleTags: [String],
        shippedOnly: Bool
    ) -> BayaanCoreModels.ResolvedLanguagePreferenceModel {
        rawEngine.resolveLanguagePreference(
            storedPreference: storedPreference,
            deviceLocaleTags: deviceLocaleTags,
            shippedOnly: shippedOnly
        ).toCoreModel()
    }

    public func languageChangeRequiresRestart(
        currentLanguage: BayaanCoreModels.LanguageCode,
        sessionIsRTL: Bool,
        nextPreference: String,
        deviceLocaleTags: [String],
        shippedOnly: Bool
    ) -> Bool {
        rawEngine.languageChangeRequiresRestart(
            currentLanguage: currentLanguage.toFfi(),
            sessionIsRtl: sessionIsRTL,
            nextPreference: nextPreference,
            deviceLocaleTags: deviceLocaleTags,
            shippedOnly: shippedOnly
        )
    }

    public func latinLetterSpacing(
        language: BayaanCoreModels.LanguageCode,
        value: Float
    ) -> Float {
        rawEngine.latinLetterSpacing(language: language.toFfi(), value: value)
    }

    public func localizeDigits(
        language: BayaanCoreModels.LanguageCode,
        text: String
    ) -> String {
        rawEngine.localizeDigits(language: language.toFfi(), text: text)
    }

    public func formatDecimal(
        language: BayaanCoreModels.LanguageCode,
        value: Double,
        decimals: UInt32
    ) -> String {
        rawEngine.formatDecimal(language: language.toFfi(), value: value, decimals: decimals)
    }

    public func formatDurationLocalized(
        language: BayaanCoreModels.LanguageCode,
        seconds: UInt64
    ) -> String {
        rawEngine.formatDurationLocalized(language: language.toFfi(), seconds: seconds)
    }

    public func auditBundledEnArParity() throws -> [BayaanCoreModels.LocaleParityReportModel] {
        try mapError { try rawEngine.auditBundledEnArParity().map { $0.toCoreModel() } }
    }
}
