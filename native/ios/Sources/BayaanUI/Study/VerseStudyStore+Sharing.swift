import BayaanCoreModels
import Foundation

extension VerseStudyStore {
    public func formatForClipboard(
        preset: CopyFormatPreset,
        rewayah overrideRewayah: RewayahId? = nil,
        language overrideLanguage: LanguageCode? = nil
    ) -> String {
        let resolvedRewayah = overrideRewayah ?? self.rewayah
        let resolvedLanguage = overrideLanguage ?? engine.currentLanguage()
        return VerseClipboardFormatter.formatPreset(
            preset,
            verseKey: verseKey,
            arabicText: VerseCopyText.joined(copiedVerseTexts),
            translationText: selectionTranslationText(language: resolvedLanguage),
            rewayah: resolvedRewayah,
            rangeLabel: rangeLabel,
            language: resolvedLanguage,
            engine: engine
        )
    }

    /// Each selected verse exactly as the mushaf shows it, with its own marker.
    private var copiedVerseTexts: [String] {
        guard selectedRewayahVerses.isEmpty else { return selectedRewayahVerses.map(\.text) }
        return effectiveSelectionKeys.map { key in
            (try? engine.verseShareText(rewayah: rewayah, verseKey: key)) ?? verseArabicByKey[key] ?? ""
        }
    }

    /// The translation that Copy and Share send: the first edition the sheet shows, of every Hafs verse the
    /// selection reads, one per line without footnote numbers, with a note under a Hafs verse whose other
    /// words belong to a verse that is not selected.
    private func selectionTranslationText(language: LanguageCode) -> String? {
        guard let dataSource, let editionId = translations.first?.editionId ?? selectedTranslationIds.first
        else { return nil }
        let units = selectedRewayahVerses.map(\.unit)
        let selected = Set(units.map(\.key))
        var keys = effectiveSelectionKeys
        var notes: [VerseKey: String] = [:]
        if !units.isEmpty {
            let pages = units.map { pager.page(of: $0) }
            keys = pages.flatMap(\.hafsKeys)
            for divided in pages.flatMap(\.dividedVerses) where !selected.isSuperset(of: divided.unitKeys) {
                notes[divided.hafsKey] = sharedHafsVerseNote(divided, isTafseer: false, language: language)
            }
        }
        let text = VerseCopyText.translation(of: keys) { key in
            let rows = dataSource.getParallelTranslations(verseKey: key, editionIds: [editionId])
            return VerseClipboardFormatter.plainTranslation(rows.first?.text ?? "")
        } note: { notes[$0] }
        return text.isEmpty ? nil : text
    }

    /// Builds a typed `ShareCardPresentationRequest` for M1's `ShareCardPresenter` protocol (`M-6`).
    public func makeShareCardRequest(readingThemeId: String) -> ShareCardPresentationRequest {
        let firstKey = hafsKeys.first ?? verseKey
        let lastSameSurah = hafsKeys.last { $0.surah == firstKey.surah } ?? firstKey
        return ShareCardPresentationRequest(
            surahNumber: firstKey.surah,
            surahName: surahTitle,
            ayahStart: firstKey.ayah,
            ayahEnd: lastSameSurah.ayah,
            arabicText: arabicText,
            translationText: selectionTranslationText(language: engine.currentLanguage()),
            rewayah: rewayah,
            readingThemeId: readingThemeId
        )
    }

    /// The share card of the selection: one entry per verse. In a rewayah other than Hafs the entries are
    /// its own verses, and the link names the first one by its Hafs anchor (`ShareContent.tsx`).
    func makeStudioShareCardInput(
        language: LanguageCode,
        digitalKhattFontFilename: String?
    ) -> StudioShareCardInput {
        let surahName = localizedSurahTitle(language: language)
        func reference(_ label: String) -> String {
            "\(surahName) \(ListeningFormatting.localizeDigits(label, language: language))"
        }
        let translation = selectionTranslationText(language: language)

        if let first = selectedRewayahVerses.first?.unit {
            let anchorVerse = Self.verseKey(fromAnchor: first.anchorKey, fallback: verseKey)
            return StudioShareCardInput(
                verses: selectedRewayahVerses.map { verse in
                    StudioVerseEntryModel(
                        surahNumber: verse.unit.surah,
                        verseKey: verse.unit.key,
                        text: verse.text,
                        basmallahText: nil
                    )
                },
                rewayah: rewayah,
                translation: translation,
                verseRefText: reference(rangeLabel),
                linkRefText: reference(first.key),
                anchorKey: first.anchorKey,
                linkSurah: anchorVerse.surah,
                linkAyah: anchorVerse.ayah,
                digitalKhattFontFilename: digitalKhattFontFilename
            )
        }

        let selectedKeys = hafsKeys.isEmpty ? [verseKey] : hafsKeys
        let firstKey = selectedKeys.first ?? verseKey
        let verses: [StudioVerseEntryModel] = selectedKeys.map { vk in
            // `verseShareText` keeps the verse-end markers of the rewayah.
            let shareText = (try? engine.verseShareText(rewayah: rewayah, verseKey: vk))
                ?? (try? engine.verseArabicText(rewayah: rewayah, verseKey: vk))
                ?? (vk == verseKey ? arabicText : "")
            let trimmed = shareText.trimmingCharacters(in: .whitespacesAndNewlines)
            let localizedKey = ListeningFormatting.localizeDigits(vk.keyString, language: language)
            return StudioVerseEntryModel(
                surahNumber: vk.surah,
                verseKey: vk.keyString,
                text: trimmed.isEmpty ? "\(surahName) (\(localizedKey))" : trimmed,
                // `nil` lets Rust add the basmala of the rewayah.
                basmallahText: nil
            )
        }
        return StudioShareCardInput(
            verses: verses,
            rewayah: rewayah,
            translation: translation,
            verseRefText: reference(rangeLabel),
            linkRefText: reference(firstKey.keyString),
            anchorKey: firstKey.keyString,
            linkSurah: firstKey.surah,
            linkAyah: firstKey.ayah,
            digitalKhattFontFilename: digitalKhattFontFilename
        )
    }

    /// Always constructs the Hafs 1-based word-only pronunciation URL via Rust
    /// (`https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3`), NEVER trusting a DB total-token `audio_url`.
    public func wbwAudioUrl(for word: WbwWord) -> String {
        wbwAudioUrl(verseKey: word.verseKey, position: word.position)
    }

    public func wbwAudioUrl(verseKey target: VerseKey, position: UInt16) -> String {
        if let dataSource {
            return dataSource.buildWbwAudioUrl(verseKey: target, wordPosition: position, explicitUrl: nil)
        }
        return (try? engine.buildWbwWordAudioUrl(surah: target.surah, ayah: target.ayah, position: position)) ?? ""
    }
}
