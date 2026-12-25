import BayaanCoreModels
import SwiftUI

extension BayaanRootView {
    /// `shown` is the rewayah of a reader that a link opened in another one than the saved.
    func defaultShareCardView(for verseKey: VerseKey, shown: RewayahId? = nil) -> some View {
        ShareCardSheetView(
            engine: engine,
            input: Self.verseShareCardInput(
                engine: engine,
                verseKey: verseKey,
                rewayah: shown ?? rewayah,
                script: script,
                language: language,
                translationIds: settingsStore.activeTranslationIds
            )
        )
    }

    /// The share card of one Hafs verse. Another rewayah counts verses differently, so there it holds
    /// that rewayah's own verses with the words of the Hafs verse (Warsh 1:6 and 1:7 for Hafs 1:7).
    static func verseShareCardInput(
        engine: any BayaanEngineProtocol,
        verseKey: VerseKey,
        rewayah: RewayahId,
        script: MushafScript,
        language: LanguageCode,
        translationIds: [String]
    ) -> StudioShareCardInput {
        let surahNumLabel = language.isRTL ? engine.formatNumber(Int64(verseKey.surah)) : "\(verseKey.surah)"
        let ayahNumLabel = language.isRTL ? engine.formatNumber(Int64(verseKey.ayah)) : "\(verseKey.ayah)"
        let surahName: String = {
            if let surah = try? engine.surah(number: verseKey.surah) {
                return M5Formatting.surahDisplayName(surah, language: language)
            }
            return BayaanLocalizedText.tWith(
                engine,
                "common:labels.surahNumber",
                params: [TranslationParam(key: "number", value: surahNumLabel)],
                language: language,
                en: "Surah \(verseKey.surah)",
                ar: "سورة \(surahNumLabel)"
            )
        }()
        let selectedTranslation: String? = {
            let activeIds = translationIds.filter { !$0.isEmpty }
            if !activeIds.isEmpty,
               let fetched = try? engine.fetchVerseTranslations(
                   surah: verseKey.surah,
                   ayah: verseKey.ayah,
                   editionIds: [activeIds[0]]
               ),
               let firstText = fetched.first?.text.trimmingCharacters(in: .whitespacesAndNewlines),
               !firstText.isEmpty
            {
                return firstText
            }
            return nil
        }()
        let fontFilename = engine.studioFontFilenameForRewayah(rewayah: rewayah, script: script)

        let verses = rewayahVerses(engine: engine, holding: verseKey, rewayah: rewayah)
        if let first = verses.first?.unit,
           let anchor = VerseAnnotationAnchors.Position(first.anchorKey)?.verseKey,
           let range = SelectedRewayahVerse.rangeLabel(of: verses.map(\.unit))
        {
            func reference(_ label: String) -> String {
                "\(surahName) \(ListeningFormatting.localizeDigits(label, language: language))"
            }
            return StudioShareCardInput(
                verses: verses.map { verse in
                    StudioVerseEntryModel(
                        surahNumber: verse.unit.surah,
                        verseKey: verse.unit.key,
                        text: verse.text,
                        basmallahText: nil
                    )
                },
                rewayah: rewayah,
                translation: selectedTranslation,
                verseRefText: reference(range),
                linkRefText: reference(first.key),
                anchorKey: first.anchorKey,
                linkSurah: anchor.surah,
                linkAyah: anchor.ayah,
                digitalKhattFontFilename: fontFilename
            )
        }

        let arabicFromRust = (try? engine.verseShareText(rewayah: rewayah, verseKey: verseKey))
            ?? (try? engine.verseArabicText(rewayah: rewayah, verseKey: verseKey))
            ?? ""
        let arabicText: String = {
            if !arabicFromRust.isEmpty { return arabicFromRust }
            // The word-by-word rows hold Hafs text only.
            let words = rewayah == .hafs ? engine.wbwForVerse(verseKey: verseKey, language: language) : []
            let joined = words.map(\.textUthmani).joined(separator: " ")
            return joined.isEmpty ? "\(surahName) (\(verseKey.keyString))" : joined
        }()
        let entry = StudioVerseEntryModel(
            surahNumber: verseKey.surah,
            verseKey: verseKey.keyString,
            text: arabicText,
            basmallahText: nil
        )
        let singleRef = "\(surahName) \(surahNumLabel):\(ayahNumLabel)"
        return StudioShareCardInput(
            verses: [entry],
            rewayah: rewayah,
            translation: selectedTranslation,
            verseRefText: singleRef,
            linkRefText: singleRef,
            anchorKey: verseKey.keyString,
            linkSurah: verseKey.surah,
            linkAyah: verseKey.ayah,
            digitalKhattFontFilename: fontFilename
        )
    }

    /// Empty for Hafs, and when the text of one of the verses cannot be read.
    private static func rewayahVerses(
        engine: any BayaanEngineProtocol,
        holding verseKey: VerseKey,
        rewayah: RewayahId
    ) -> [SelectedRewayahVerse] {
        guard rewayah != .hafs else { return [] }
        let units = ((try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: verseKey.surah)) ?? [])
            .filter { $0.hafsKeys.contains(verseKey.keyString) }
        var verses: [SelectedRewayahVerse] = []
        for unit in units {
            let text = SelectedRewayahVerse.text(of: unit) { key in
                try? engine.verseShareText(rewayah: rewayah, verseKey: key)
            }
            guard let text else { return [] }
            verses.append(SelectedRewayahVerse(unit: unit, text: text))
        }
        return verses
    }
}
