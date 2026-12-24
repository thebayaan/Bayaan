import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func setLanguage(_ language: BayaanCoreModels.LanguageCode) {
        engine.setLanguage(language: language.toFfi())
    }

    public func currentLanguage() -> BayaanCoreModels.LanguageCode {
        engine.currentLanguage().toCoreModel()
    }

    public func translate(_ key: String) -> String {
        engine.translate(key: key)
    }

    public func translateWith(key: String, params: [BayaanCoreModels.TranslationParam]) -> String {
        engine.translateWith(key: key, params: params.map { BayaanFFI.FfiTranslationParam(key: $0.key, value: $0.value) })
    }

    public func translatePlural(key: String, count: Int64, params: [BayaanCoreModels.TranslationParam]) -> String {
        engine.translatePlural(
            key: key,
            count: count,
            params: params.map { BayaanFFI.FfiTranslationParam(key: $0.key, value: $0.value) }
        )
    }

    public func formatNumber(_ value: Int64) -> String {
        engine.formatNumber(value: value)
    }

    public func supportedLanguages() -> [BayaanCoreModels.LanguageCode] {
        engine.supportedLanguages().map { $0.toCoreModel() }
    }

    public func languageConfigs() -> [BayaanCoreModels.LanguageConfigModel] {
        engine.languageConfigs().map { $0.toCoreModel() }
    }

    public func recommendedContent(for language: BayaanCoreModels.LanguageCode) throws -> BayaanCoreModels.RecommendedContentModel {
        try mapError {
            try engine.getRecommendedContent(lang: language.toFfi()).toCoreModel()
        }
    }
}
