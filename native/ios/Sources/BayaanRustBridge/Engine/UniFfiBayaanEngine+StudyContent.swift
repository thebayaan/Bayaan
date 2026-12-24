import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func getVerseTranslations(surah: UInt16, ayah: UInt16, editionIds: [String]) throws -> [BayaanFFI.FfiVerseTranslation] {
        try mapError { try engine.getVerseTranslations(surah: surah, ayah: ayah, editionIds: editionIds) }
    }

    public func getVerseTafaseer(surah: UInt16, ayah: UInt16, editionIds: [String]) throws -> [BayaanFFI.FfiVerseTafseer] {
        try mapError { try engine.getVerseTafaseer(surah: surah, ayah: ayah, editionIds: editionIds) }
    }

    public func verseUnitTexts(
        rewayah: BayaanCoreModels.RewayahId,
        unitKeys: [String]
    ) throws -> [String] {
        try mapError {
            try rawEngine.getVerseUnitTexts(rewayah: rewayah.toFfi(), unitKeys: unitKeys)
        }
    }

    public func listTranslationCatalog(
        language: BayaanCoreModels.LanguageCode?
    ) throws -> [BayaanCoreModels.TranslationCatalogEntryModel] {
        try mapError {
            try rawEngine.listTranslationCatalog(lang: language?.toFfi()).map { $0.toCoreModel() }
        }
    }

    public func fetchVerseTranslations(
        surah: UInt16,
        ayah: UInt16,
        editionIds: [String]
    ) throws -> [BayaanCoreModels.VerseTranslationEntryModel] {
        try mapError {
            try rawEngine.getVerseTranslations(
                surah: surah,
                ayah: ayah,
                editionIds: editionIds
            ).map { $0.toCoreModel() }
        }
    }

    @discardableResult
    public func deleteDownloadedTranslation(editionId: String) throws -> Bool {
        try mapError { try rawEngine.deleteDownloadedTranslation(editionId: editionId) }
    }

    public func searchTranslations(
        query: String,
        editionIds: [String],
        limit: UInt32,
        cancel: (any BayaanCoreModels.EngineCancellationToken)?
    ) throws -> [BayaanCoreModels.TranslationSearchHitModel] {
        try mapError {
            try rawEngine.searchTranslations(
                query: query,
                editionIds: editionIds,
                limit: limit,
                cancel: unwrapFfiCancelToken(cancel)
            ).map { $0.toCoreModel() }
        }
    }

    public func isTranslationDeletable(editionId: String) -> Bool {
        rawEngine.isTranslationDeletable(editionId: editionId)
    }

    public func resolveTranslationFallbackAfterDelete(
        activeId: String,
        deletedId: String
    ) -> String {
        rawEngine.resolveTranslationFallbackAfterDelete(activeId: activeId, deletedId: deletedId)
    }

    public func translationLanguageCodesForPicker(codes: [String]?) -> [String] {
        rawEngine.translationLanguageCodesForPicker(codes: codes)
    }

    public func translationLanguageCodesForPicker(
        codes: [String]?,
        language: BayaanCoreModels.LanguageCode
    ) -> [String] {
        rawEngine.translationLanguageCodesForPickerInLanguage(
            codes: codes,
            language: language.toFfi()
        )
    }

    public func translationLanguageDisplayName(
        code: String,
        language: BayaanCoreModels.LanguageCode?
    ) -> String {
        rawEngine.translationLanguageDisplayName(code: code, language: language?.toFfi())
    }

    public func listTafseerCatalog(
        language: BayaanCoreModels.LanguageCode?
    ) throws -> [BayaanCoreModels.TafseerCatalogEntryModel] {
        try mapError {
            try rawEngine.listTafseerCatalog(lang: language?.toFfi()).map { $0.toCoreModel() }
        }
    }

    public func fetchVerseTafaseer(
        surah: UInt16,
        ayah: UInt16,
        editionIds: [String]
    ) throws -> [BayaanCoreModels.VerseTafseerEntryModel] {
        try mapError {
            try rawEngine.getVerseTafaseer(
                surah: surah,
                ayah: ayah,
                editionIds: editionIds
            ).map { $0.toCoreModel() }
        }
    }

    @discardableResult
    public func deleteDownloadedTafseer(editionId: String) throws -> Bool {
        try mapError { try rawEngine.deleteDownloadedTafseer(editionId: editionId) }
    }

    public func bundledIbnKathirMeta() -> BayaanCoreModels.BundledIbnKathirMetaModel {
        rawEngine.bundledIbnKathirMeta().toCoreModel()
    }

    public func resolveTafseerFallbackAfterDelete(
        activeId: String?,
        deletedId: String,
        remainingDownloadedIds: [String]
    ) -> String? {
        rawEngine.resolveTafseerFallbackAfterDelete(
            activeId: activeId,
            deletedId: deletedId,
            remainingDownloadedIds: remainingDownloadedIds
        )
    }

    public func defaultTranslationsTabIsTafseer(language: BayaanCoreModels.LanguageCode) -> Bool {
        rawEngine.defaultTranslationsTabIsTafseer(lang: language.toFfi())
    }

    public func tafseerStaticLanguages() -> [String] {
        rawEngine.tafseerStaticLanguages()
    }

    public func directionForContentLanguage(_ language: String) -> BayaanCoreModels.TextDirection {
        rawEngine.directionForContentLanguage(language: language) == .rtl ? .rtl : .ltr
    }

    public func pairedReadingThemeId(id: String) -> String? {
        rawEngine.pairedReadingThemeId(id: id)
    }

    public func switchReadingThemeMode(
        currentId: String,
        targetMode: BayaanCoreModels.ReadingThemeMode
    ) -> BayaanCoreModels.ReadingThemeDefinition {
        let ffiMode: BayaanFFI.ReadingThemeMode = targetMode == .dark ? .dark : .light
        return rawEngine.switchReadingThemeMode(currentId: currentId, targetMode: ffiMode).toCoreModel()
    }

    public func needsDarkChipSubtleBorder(backgroundArgb: UInt32) -> Bool {
        rawEngine.needsDarkChipSubtleBorder(backgroundArgb: backgroundArgb)
    }

    public func readingThemeEnglishLabel(id: String) -> String? {
        rawEngine.readingThemeEnglishLabel(id: id)
    }

    public func readingThemePreviewContent(
        rewayah: BayaanCoreModels.RewayahId
    ) -> BayaanCoreModels.ReadingThemePreviewContentModel {
        rawEngine.readingThemePreviewContent(rewayah: rewayah.toFfi()).toCoreModel()
    }
}
