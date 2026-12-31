import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func verseUnitTexts(rewayah: RewayahId, unitKeys: [String]) throws -> [String] {
        unitKeys.map { _ in "" }
    }

    public func listTranslationCatalog(language _: LanguageCode?) throws -> [TranslationCatalogEntryModel] {
        [
            TranslationCatalogEntryModel(
                identifier: "saheeh",
                language: "en",
                name: "Saheeh International",
                englishName: "Saheeh International",
                direction: .ltr,
                installState: .bundled,
                isRecommended: false,
                verseCount: 6236
            ),
            TranslationCatalogEntryModel(
                identifier: BayaanTranslationDefaults.editionId,
                language: "en",
                name: "The Clear Quran",
                englishName: "The Clear Quran",
                direction: .ltr,
                installState: .bundled,
                isRecommended: true,
                verseCount: 6236
            ),
        ]
    }

    public func fetchVerseTranslations(
        surah: UInt16,
        ayah: UInt16,
        editionIds: [String]
    ) throws -> [VerseTranslationEntryModel] {
        let vk = VerseKey(surah: surah, ayah: ayah)
        return editionIds.map { ed in
            VerseTranslationEntryModel(
                editionId: ed,
                editionName: ed,
                language: "en",
                direction: .ltr,
                verseKey: vk,
                text: translationForVerse(verseKey: vk),
                rawText: translationForVerse(verseKey: vk)
            )
        }
    }

    public func deleteDownloadedTranslation(editionId _: String) throws -> Bool { false }

    public func searchTranslations(
        query _: String,
        editionIds _: [String],
        limit _: UInt32,
        cancel _: (any EngineCancellationToken)?
    ) throws -> [TranslationSearchHitModel] { [] }

    public func isTranslationDeletable(editionId: String) -> Bool {
        editionId != "saheeh" && editionId != "clear-quran"
    }

    public func resolveTranslationFallbackAfterDelete(activeId: String, deletedId: String) -> String {
        activeId == deletedId ? BayaanTranslationDefaults.editionId : activeId
    }

    public func translationLanguageCodesForPicker(codes: [String]?) -> [String] {
        codes ?? ["en", "ar"]
    }

    public func translationLanguageCodesForPicker(codes: [String]?, language _: LanguageCode) -> [String] {
        codes ?? ["en", "ar"]
    }

    public func translationLanguageDisplayName(code: String, language _: LanguageCode?) -> String {
        let lower = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let first = lower.first else { return "" }
        return String(first).uppercased() + lower.dropFirst()
    }

    public func listTafseerCatalog(language _: LanguageCode?) throws -> [TafseerCatalogEntryModel] {
        [
            TafseerCatalogEntryModel(
                identifier: "169",
                language: "English",
                name: "Ibn Kathir (Abridged)",
                englishName: "Ibn Kathir (Abridged)",
                authorName: "Hafiz Ibn Kathir",
                direction: .ltr,
                installState: .bundled,
                isRecommended: true,
                verseCount: 6236
            ),
        ]
    }

    public func fetchVerseTafaseer(
        surah: UInt16,
        ayah: UInt16,
        editionIds: [String]
    ) throws -> [VerseTafseerEntryModel] {
        let text = tafseerForVerse(verseKey: VerseKey(surah: surah, ayah: ayah))
        return editionIds.map { ed in
            VerseTafseerEntryModel(
                editionId: ed,
                editionName: ed,
                authorName: nil,
                language: "English",
                direction: .ltr,
                surahNumber: surah,
                fromAyah: ayah,
                toAyah: ayah,
                groupVerseKey: "\(surah):\(ayah)",
                rawHtml: text,
                plainText: text,
                sections: [.paragraph(spans: [TafseerInlineSpanModel(kind: .text, text: text)])]
            )
        }
    }

    public func deleteDownloadedTafseer(editionId _: String) throws -> Bool { false }

    public func bundledIbnKathirMeta() -> BundledIbnKathirMetaModel {
        BundledIbnKathirMetaModel(
            identifier: "169",
            name: "Ibn Kathir (Abridged)",
            authorName: "Hafiz Ibn Kathir",
            language: "English",
            compactAssetPath: "data/ibn-kathir-tafseer-compact.json",
            compactGroupCount: 1895,
            compactBytes: 11_134_698,
            compactSha256: ""
        )
    }

    public func resolveTafseerFallbackAfterDelete(
        activeId: String?,
        deletedId: String,
        remainingDownloadedIds: [String]
    ) -> String? {
        activeId == deletedId ? (remainingDownloadedIds.first ?? "169") : activeId
    }

    public func defaultTranslationsTabIsTafseer(language: LanguageCode) -> Bool {
        language == .ar
    }

    public func tafseerStaticLanguages() -> [String] {
        ["Arabic", "English", "Bengali", "Urdu", "Kurdish", "Russian"]
    }

    public func directionForContentLanguage(_ language: String) -> TextDirection {
        let lower = language.lowercased()
        return (lower == "ar" || lower == "arabic" || lower == "ur" || lower == "urdu") ? .rtl : .ltr
    }

    public func pairedReadingThemeId(id: String) -> String? {
        id.hasPrefix("dark-") ? String(id.dropFirst(5)) : "dark-\(id)"
    }

    public func switchReadingThemeMode(
        currentId: String,
        targetMode: ReadingThemeMode
    ) -> ReadingThemeDefinition {
        let all = readingThemeDefinitions()
        return all.first(where: { $0.mode == targetMode }) ?? all[0]
    }

    public func needsDarkChipSubtleBorder(backgroundArgb: UInt32) -> Bool {
        let r = (backgroundArgb >> 16) & 0xFF
        let g = (backgroundArgb >> 8) & 0xFF
        let b = backgroundArgb & 0xFF
        return r + g + b < 120
    }

    public func readingThemeEnglishLabel(id: String) -> String? {
        readingThemeDefinitions().first(where: { $0.id == id })?.name
    }

    public func readingThemePreviewContent(rewayah: RewayahId) -> ReadingThemePreviewContentModel {
        let verses = [
            "قُلْ أَعُوذُ بِرَبِّ ٱلنَّاسِ ١",
            "مَلِكِ ٱلنَّاسِ ٢",
            "إِلَٰهِ ٱلنَّاسِ ٣",
            "مِن شَرِّ ٱلْوَسْوَاسِ ٱلْخَنَّاسِ ٤",
            "ٱلَّذِى يُوَسْوِسُ فِى صُدُورِ ٱلنَّاسِ ٥",
            "مِنَ ٱلْجِنَّةِ وَٱلنَّاسِ ٦",
        ]
        return ReadingThemePreviewContentModel(
            rewayah: rewayah,
            surahNumber: 114,
            basmala: "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ",
            verses: verses,
            joinedVersesText: verses.joined(separator: " "),
            isRewayahAuthentic: false
        )
    }
}
#endif
