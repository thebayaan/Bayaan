import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiTafseerSpanKind {
    func toCoreModel() -> BayaanCoreModels.TafseerSpanKindModel {
        switch self {
        case .text: return .text
        case .narrator: return .narrator
        case .hadith: return .hadith
        case .quranQuote: return .quranQuote
        case .reference: return .reference
        }
    }
}

extension BayaanFFI.FfiTafseerSectionNode {
    func toCoreModel() -> BayaanCoreModels.TafseerSectionBlockModel {
        switch self {
        case let .heading(level, text):
            return .heading(level: level, text: text)
        case let .paragraph(spans):
            return .paragraph(
                spans: spans.map {
                    BayaanCoreModels.TafseerInlineSpanModel(kind: $0.kind.toCoreModel(), text: $0.text)
                }
            )
        }
    }
}

extension BayaanFFI.FfiTafseerCatalogEntry {
    func toCoreModel() -> BayaanCoreModels.TafseerCatalogEntryModel {
        BayaanCoreModels.TafseerCatalogEntryModel(
            identifier: identifier,
            language: language,
            name: name,
            englishName: englishName,
            authorName: authorName,
            direction: direction == .rtl ? .rtl : .ltr,
            installState: installState.toCoreModel(),
            isRecommended: isRecommended,
            verseCount: verseCount,
            downloadedAtMs: downloadedAtMs
        )
    }
}

extension BayaanFFI.FfiVerseTafseer {
    func toCoreModel() -> BayaanCoreModels.VerseTafseerEntryModel {
        BayaanCoreModels.VerseTafseerEntryModel(
            editionId: editionId,
            editionName: editionName,
            authorName: authorName,
            language: language,
            direction: direction == .rtl ? .rtl : .ltr,
            surahNumber: surahNumber,
            fromAyah: fromAyah,
            toAyah: toAyah,
            groupVerseKey: groupVerseKey,
            rawHtml: rawHtml,
            plainText: plainText,
            sections: sections.map { $0.toCoreModel() }
        )
    }
}

extension BayaanFFI.FfiBundledIbnKathirMeta {
    func toCoreModel() -> BayaanCoreModels.BundledIbnKathirMetaModel {
        BayaanCoreModels.BundledIbnKathirMetaModel(
            identifier: identifier,
            name: name,
            authorName: authorName,
            language: language,
            compactAssetPath: compactAssetPath,
            compactGroupCount: compactGroupCount,
            compactBytes: compactBytes,
            compactSha256: compactSha256
        )
    }
}
