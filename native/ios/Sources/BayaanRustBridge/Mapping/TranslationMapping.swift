import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiEditionInstallState {
    func toCoreModel() -> BayaanCoreModels.EditionInstallStateKind {
        switch self {
        case .bundled: return .bundled
        case .installed: return .installed
        case .available: return .available
        }
    }
}

extension BayaanFFI.FfiTranslationCatalogEntry {
    func toCoreModel() -> BayaanCoreModels.TranslationCatalogEntryModel {
        BayaanCoreModels.TranslationCatalogEntryModel(
            identifier: identifier,
            language: language,
            name: name,
            englishName: englishName,
            direction: direction == .rtl ? .rtl : .ltr,
            installState: installState.toCoreModel(),
            isRecommended: isRecommended,
            verseCount: verseCount,
            downloadedAtMs: downloadedAtMs
        )
    }
}

extension BayaanFFI.FfiVerseTranslation {
    func toCoreModel() -> BayaanCoreModels.VerseTranslationEntryModel {
        BayaanCoreModels.VerseTranslationEntryModel(
            editionId: editionId,
            editionName: editionName,
            language: language,
            direction: direction == .rtl ? .rtl : .ltr,
            verseKey: verseKey.toCoreModel(),
            text: text,
            rawText: rawText,
            footnotes: footnotes
        )
    }
}

extension BayaanFFI.FfiTranslationSearchHit {
    func toCoreModel() -> BayaanCoreModels.TranslationSearchHitModel {
        BayaanCoreModels.TranslationSearchHitModel(
            editionId: editionId,
            editionName: editionName,
            language: language,
            direction: direction == .rtl ? .rtl : .ltr,
            verseKey: verseKey.toCoreModel(),
            text: text,
            snippet: snippet
        )
    }
}
