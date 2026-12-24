import Foundation

/// Translations, tafaseer and reading themes.
public protocol BayaanStudyContentBridge: AnyObject, Sendable {
    func listTranslationCatalog(language: LanguageCode?) throws -> [TranslationCatalogEntryModel]

    func fetchVerseTranslations(
        surah: UInt16,
        ayah: UInt16,
        editionIds: [String]
    ) throws -> [VerseTranslationEntryModel]

    @discardableResult
    func deleteDownloadedTranslation(editionId: String) throws -> Bool

    func searchTranslations(
        query: String,
        editionIds: [String],
        limit: UInt32,
        cancel: (any EngineCancellationToken)?
    ) throws -> [TranslationSearchHitModel]

    func isTranslationDeletable(editionId: String) -> Bool

    func resolveTranslationFallbackAfterDelete(activeId: String, deletedId: String) -> String

    func translationLanguageCodesForPicker(codes: [String]?) -> [String]

    func translationLanguageCodesForPicker(codes: [String]?, language: LanguageCode) -> [String]

    func translationLanguageDisplayName(code: String, language: LanguageCode?) -> String

    func listTafseerCatalog(language: LanguageCode?) throws -> [TafseerCatalogEntryModel]

    func fetchVerseTafaseer(
        surah: UInt16,
        ayah: UInt16,
        editionIds: [String]
    ) throws -> [VerseTafseerEntryModel]

    @discardableResult
    func deleteDownloadedTafseer(editionId: String) throws -> Bool

    func bundledIbnKathirMeta() -> BundledIbnKathirMetaModel

    func resolveTafseerFallbackAfterDelete(
        activeId: String?,
        deletedId: String,
        remainingDownloadedIds: [String]
    ) -> String?

    func defaultTranslationsTabIsTafseer(language: LanguageCode) -> Bool

    func tafseerStaticLanguages() -> [String]

    func directionForContentLanguage(_ language: String) -> TextDirection

    func pairedReadingThemeId(id: String) -> String?

    func switchReadingThemeMode(
        currentId: String,
        targetMode: ReadingThemeMode
    ) -> ReadingThemeDefinition

    func needsDarkChipSubtleBorder(backgroundArgb: UInt32) -> Bool

    func readingThemeEnglishLabel(id: String) -> String?

    func readingThemePreviewContent(rewayah: RewayahId) -> ReadingThemePreviewContentModel
}
