import Foundation

public extension BayaanEngineProtocol {
    /// Looks up the Rust-sourced [`LanguageConfigModel`] for `language` (falling back to English).
    func languageConfig(for language: LanguageCode) -> LanguageConfigModel {
        let all = languageConfigs()
        if let found = all.first(where: { $0.code == language }) {
            return found
        }
        return all.first ?? LanguageConfigModel(
            code: language,
            bcp47: language.rawValue,
            endonym: language.endonym,
            englishName: language.rawValue.uppercased(),
            direction: language.direction,
            script: language.isRTL ? .arab : .latn,
            uiFont: language.isRTL ? .plexSansArabic : .manrope,
            allowsLetterSpacing: !language.isRTL,
            scriptNameIsArabic: language == .ar,
            understandsArabic: language == .ar,
            recommendedTranslationId: language == .ar ? nil : BayaanTranslationDefaults.editionId,
            recommendedTafseerId: language == .ar ? "16" : "169"
        )
    }

    /// Looks up a canonical [`ReadingThemeDefinition`] by ID from Rust's 14-theme registry.
    func readingTheme(id: String) -> ReadingThemeDefinition? {
        readingThemeDefinitions().first(where: { $0.id == id })
    }

    /// Resolves exact renderer compatibility, 604-page bound, and Hafs-only gating metadata.
    func resolveMushafRenderer(renderer: MushafRenderer, rewayah: RewayahId) -> RendererResolutionModel {
        RendererResolutionModel.localDefault(renderer: renderer, rewayah: rewayah)
    }

    /// Canonical 1-based word-only Hafs WBW audio URL delegating to Rust (`wordAudio.ts:6-31`).
    func wordAudioUrl(surah: UInt16, ayah: UInt16, wordPosition: UInt16) throws -> String {
        try buildWbwWordAudioUrl(surah: surah, ayah: ayah, position: wordPosition)
    }
}
