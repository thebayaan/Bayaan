import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import Foundation

extension LiveRustMushafStudyDataSource {
    private static func isReadable(_ state: BayaanFFI.FfiEditionInstallState) -> Bool {
        state == .bundled || state == .installed
    }

    public func getAvailableTranslations() -> [TranslationEditionModel] {
        guard let catalog = try? rustEngine.rawEngine.listTranslationCatalog(lang: nil) else {
            return []
        }
        return catalog.filter { Self.isReadable($0.installState) }.map { entry in
            TranslationEditionModel(
                identifier: entry.identifier,
                name: entry.name,
                englishName: entry.englishName,
                language: entry.language,
                direction: entry.direction == .rtl ? .rtl : .ltr
            )
        }
    }

    public func getAvailableTafaseer() -> [TafseerEditionModel] {
        guard let catalog = try? rustEngine.rawEngine.listTafseerCatalog(lang: nil) else {
            return []
        }
        return catalog.filter { Self.isReadable($0.installState) }.map { entry in
            TafseerEditionModel(
                identifier: entry.identifier,
                name: entry.name,
                englishName: entry.englishName,
                authorName: entry.authorName,
                language: entry.language,
                direction: entry.direction == .rtl ? .rtl : .ltr
            )
        }
    }

    public func getParallelTranslations(verseKey: BayaanCoreModels.VerseKey, editionIds: [String]) -> [VerseTranslationModel] {
        guard let ffi = try? rustEngine.getVerseTranslations(
            surah: verseKey.surah,
            ayah: verseKey.ayah,
            editionIds: editionIds
        ) else {
            return []
        }
        return ffi.map { tr in
            VerseTranslationModel(
                editionId: tr.editionId,
                editionName: tr.editionName,
                language: tr.language,
                direction: tr.direction == .rtl ? .rtl : .ltr,
                verseKey: BayaanCoreModels.VerseKey(surah: tr.verseKey.surah, ayah: tr.verseKey.ayah),
                text: tr.text,
                footnotes: tr.footnotes
            )
        }
    }

    public func getVerseTafseer(verseKey: BayaanCoreModels.VerseKey, editionId: String) -> VerseTafseerModel {
        if let first = try? rustEngine.getVerseTafaseer(
            surah: verseKey.surah,
            ayah: verseKey.ayah,
            editionIds: [editionId]
        ).first {
            return VerseTafseerModel(
                editionId: first.editionId,
                editionName: first.editionName,
                authorName: first.authorName,
                language: first.language,
                direction: first.direction == .rtl ? .rtl : .ltr,
                surahNumber: first.surahNumber,
                fromAyah: first.fromAyah,
                toAyah: first.toAyah,
                groupVerseKey: first.groupVerseKey,
                rawHtml: first.rawHtml,
                plainText: first.plainText,
                sections: first.sections.map { sec in
                    switch sec {
                    case let .heading(_, text): return .heading(text: text)
                    case let .paragraph(spans): return .paragraph(spans: spans.map(Self.tafseerSpan))
                    }
                }
            )
        }
        return VerseTafseerModel(
            editionId: editionId,
            editionName: "",
            authorName: nil,
            language: "en",
            direction: .ltr,
            surahNumber: verseKey.surah,
            fromAyah: verseKey.ayah,
            toAyah: verseKey.ayah,
            groupVerseKey: verseKey.keyString,
            rawHtml: "",
            plainText: "",
            sections: []
        )
    }

    private static func tafseerSpan(_ span: BayaanFFI.FfiTafseerInlineSpan) -> BayaanCoreModels.TafseerInlineSpanModel {
        let kind: BayaanCoreModels.TafseerSpanKindModel
        switch span.kind {
        case .text: kind = .text
        case .narrator: kind = .narrator
        case .hadith: kind = .hadith
        case .quranQuote: kind = .quranQuote
        case .reference: kind = .reference
        }
        return BayaanCoreModels.TafseerInlineSpanModel(kind: kind, text: span.text)
    }
}
