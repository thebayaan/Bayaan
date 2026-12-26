import BayaanCoreModels
import SwiftUI

@MainActor
private final class PlayerQuranContentCache {
    static let shared = PlayerQuranContentCache()

    private struct WbwKey: Hashable {
        let engineId: ObjectIdentifier
        let surah: UInt16
        let ayah: UInt16
        let language: LanguageCode
    }

    private var wbwByKey: [WbwKey: [WbwWord]] = [:]

    func wbwForVerse(
        engine: any BayaanEngineProtocol,
        verseKey: VerseKey,
        language: LanguageCode
    ) -> [WbwWord] {
        let key = WbwKey(
            engineId: ObjectIdentifier(engine as AnyObject),
            surah: verseKey.surah,
            ayah: verseKey.ayah,
            language: language
        )
        if let cached = wbwByKey[key] {
            return cached
        }
        let fetched = engine.wbwForVerse(verseKey: verseKey, language: language)
        if wbwByKey.count >= 500 {
            wbwByKey.removeAll(keepingCapacity: true)
        }
        wbwByKey[key] = fetched
        return fetched
    }
}

extension PlayerQuranView {
    /// Always the calligraphic `basm=1` form, at a size of its own (`BasmalaHeader.tsx`).
    func basmalaHeader(_ text: String) -> some View {
        let isHafsSpelling = DigitalKhattBasmalaGlyphs.isCanonicalHafsBasmala(text)
        let shown = isHafsSpelling ? defaultVerseModeBasmallah : text
        return ReadingBasmalaHeaderView(
            text: shown,
            fontFilename: BayaanSurahHeaderGlyphs.fontFilename(for: textStyle.renderer, rewayah: displayedRewayah),
            fontSize: BayaanScale.ms(26),
            width: listWidth,
            textColor: theme.text,
            inks: basmalaInks(shown, isHafsSpelling: isHafsSpelling),
            arabicTextWeight: textStyle.weight,
            useBasmFeature: true
        )
        .frame(maxWidth: .infinity)
        .background(
            (followAlongLocked && isBasmalaActive) ? theme.text.opacity(0.12) : Color.clear,
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
        )
        .id(basmalaScrollId)
        .accessibilityIdentifier("player_basmala_header")
    }

    /// Tajweed colours (Hafs only), then the name of Allah over them.
    private func basmalaInks(_ text: String, isHafsSpelling: Bool) -> [ReadingBasmalaInk] {
        let isDark = theme.isDarkMode
        var inks: [ReadingBasmalaInk] = []
        if isHafsSpelling {
            for span in basmalaTajweedSpans where span.endChar > span.startChar {
                let color = TajweedRule.fromRuleKey(span.ruleKey)?.color(isDarkMode: isDark)
                    ?? Color(argb: span.colorArgb)
                inks.append(ReadingBasmalaInk(range: Int(span.startChar)..<Int(span.endChar), ink: color))
            }
        }
        if let palette = textStyle.allahNames, let name = ReadingListBasmala.divineName(in: text) {
            inks.append(ReadingBasmalaInk(range: name, ink: palette.color(isDark: isDark)))
        }
        return inks
    }

    /// No verse of its rewayah: no number and no verse actions, but the same words and the same
    /// Hafs 1:1 meanings and translation as a verse row (`VerseItem.tsx`).
    func unnumberedFatihaBasmalaRow(_ row: PlayerRewayahVerseModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if showWordByWord && !row.words.isEmpty {
                wordGrid(row, medallion: nil, identifierPrefix: "player_basmala_word_", isBasmala: true) { word in
                    openBasmalaWordStudy(word)
                }
            } else {
                verseText(row, medallion: nil)
                    .font(arabicDigitalKhattFont)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, .rightToLeft)
            }

            if showTranslation {
                translationBlock(for: row)
            }
        }
        .padding(.vertical, BayaanScale.vs(12))
        .padding(.horizontal, BayaanScale.ms(8))
        .background(
            (followAlongLocked && isBasmalaActive) ? theme.text.opacity(0.12) : Color.clear,
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
        )
        .overlay(alignment: .bottom) {
            PlayerVerseRule(color: theme.border)
        }
        .contentShape(Rectangle())
        .onTapGesture { tapRow() }
    }

    func rewayahVerseRow(verse: PlayerRewayahVerseModel, isActive: Bool) -> some View {
        let badgeLabel = PlayerVerseRows.label(of: verse)
        let displayAyahNum = verse.rewayahAyah ?? verse.verseKey.ayah
        let parsedHafsKeys = PlayerVerseRows.hafsKeys(of: verse)
        let anchorKey = parsedHafsKeys[0]
        let marks = marksByRow[verse.rowKey] ?? PlayerVerseMarks()
        // Digital Khatt (`DigitalKhattQuranicV1.otf`) renders a single crisp calligraphic ayah medallion via `U+06DD` + Eastern Arabic digits
        let ayahMedallion = "\u{06DD}\(MushafMetadata.toEasternArabicDigits(Int(displayAyahNum)))"

        let playVerseLabel = "\(BayaanPlayerStudyL10n.t("common:actions.play", engine: engine, language: language, en: "Play", ar: "تشغيل")) \(ListeningFormatting.localizeDigits(badgeLabel, language: language))"
        let moreVerseLabel = "\(BayaanPlayerStudyL10n.t("player:a11y.moreOptions", engine: engine, language: language, en: "More options", ar: "خيارات إضافية")) \(ListeningFormatting.localizeDigits(badgeLabel, language: language))"

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: BayaanScale.ms(4)) {
                Button {
                    if let unitKey = verse.unitKey, let onTapRewayahUnitPlay {
                        onTapRewayahUnitPlay(unitKey, anchorKey.ayah)
                    } else {
                        onTapAyahPlay(anchorKey.ayah)
                    }
                } label: {
                    Text(ListeningFormatting.localizeDigits(badgeLabel, language: language))
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                        .foregroundStyle(theme.text)
                        .padding(.horizontal, BayaanScale.ms(5))
                        .padding(.vertical, BayaanScale.ms(3))
                        .background(
                            theme.text.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(playVerseLabel)
                .accessibilityIdentifier("player_verse_seek_\(surahNumber)_\(displayAyahNum)")

                if marks.isBookmarked {
                    BayaanExtendedIconView(
                        .featherBookmark,
                        size: BayaanScale.ms(12),
                        color: theme.text.opacity(0.70)
                    )
                }
                if marks.hasNote {
                    BayaanExtendedIconView(
                        .featherFileText,
                        size: BayaanScale.ms(12),
                        color: theme.text.opacity(0.70)
                    )
                }

                Spacer()

                if onOpenVerseStudy != nil {
                    Button {
                        onOpenVerseStudy?(PlayerVerseRows.studyPayload(for: verse, rewayah: displayedRewayah))
                    } label: {
                        BayaanIconView(.moreHorizontal, size: BayaanScale.ms(18), color: theme.text.opacity(0.50))
                            .padding(BayaanScale.ms(4))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(moreVerseLabel)
                    .accessibilityIdentifier("player_verse_actions_\(surahNumber)_\(displayAyahNum)")
                }
            }
            .padding(.bottom, BayaanScale.vs(6))

            // Whole-verse follow-along ONLY — NO word-level karaoke highlight (`VerseItem.tsx`, `VISUAL_SPEC_M2_M3_M4.json:1367`)
            if showWordByWord && !verse.words.isEmpty {
                wordGrid(
                    verse,
                    medallion: ayahMedallion,
                    identifierPrefix: "player_word_\(surahNumber)_\(displayAyahNum)_",
                    isBasmala: false
                ) { word in
                    onOpenVerseStudy?(
                        PlayerVerseRows.studyPayload(for: verse, rewayah: displayedRewayah, word: word)
                    )
                }
            } else {
                verseText(verse, medallion: ayahMedallion)
                    .font(arabicDigitalKhattFont)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, .rightToLeft)
            }

            transliterationLine(verse)

            if showTranslation {
                translationBlock(for: verse)
            }
        }
        .padding(.vertical, BayaanScale.vs(12))
        .padding(.horizontal, BayaanScale.ms(8))
        .background(
            isActive ? theme.text.opacity(0.12) : highlightColor(marks.highlight),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
        )
        .overlay(alignment: .bottom) {
            PlayerVerseRule(color: theme.border)
        }
        .contentShape(Rectangle())
        .onTapGesture { tapRow() }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.40).onEnded { _ in
                // A long press on a word is the word's, and opens Word Study alone.
                guard DispatchTime.now().uptimeNanoseconds &- lastWordLongPressUptimeNs >= 350_000_000 else { return }
                lastVerseLongPressUptimeNs = DispatchTime.now().uptimeNanoseconds
                triggerMediumHaptic()
                onOpenVerseStudy?(PlayerVerseRows.studyPayload(for: verse, rewayah: displayedRewayah))
            }
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player_verse_row_\(surahNumber)_\(displayAyahNum)")
    }

    private func tapRow() {
        let now = DispatchTime.now().uptimeNanoseconds
        guard now &- lastVerseLongPressUptimeNs >= 350_000_000 else { return }
        onTapVerse()
    }

    /// The word-by-word grid of a row's own words, each with the meaning of its own Hafs verse.
    /// A tap on a word is the row's tap, a long press opens Word Study at it (`WBWVerseView.tsx`).
    private func wordGrid(
        _ row: PlayerRewayahVerseModel,
        medallion: String?,
        identifierPrefix: String,
        isBasmala: Bool,
        onStudy: @escaping (WbwWord) -> Void
    ) -> some View {
        let glosses = wordByWordTexts(of: row, field: \.translation, shown: textStyle.wordMeaning)
        let transliterations = wordByWordTexts(
            of: row,
            field: \.transliteration,
            shown: textStyle.wordTransliteration && displayedRewayah == .hafs
        )
        return VStack(alignment: .leading, spacing: 0) {
            if displayedRewayah != .hafs {
                wordByWordNotice(row)
            }
            RtlFlowLayout(horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(row.words) { word in
                    let slot = PlayerVerseRows.WordSlot(verseKey: word.verseKey, position: word.position)
                    gridWord(
                        word,
                        gloss: glosses[slot] ?? "",
                        transliteration: transliterations[slot] ?? "",
                        isStudied: PlayerVerseRows.isStudied(word, by: studiedWord, inBasmala: isBasmala),
                        onStudy: { onStudy(word) }
                    )
                    .accessibilityIdentifier("\(identifierPrefix)\(word.position)")
                }

                if let medallion {
                    Text(medallion)
                        .font(arabicDigitalKhattFont)
                        .foregroundStyle(theme.text)
                        .padding(.horizontal, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, .rightToLeft)
        }
    }

    private func gridWord(
        _ word: WbwWord,
        gloss: String,
        transliteration: String,
        isStudied: Bool,
        onStudy: @escaping () -> Void
    ) -> some View {
        let traits: AccessibilityTraits = isStudied ? [.isButton, .isSelected] : .isButton
        return wordCell(word, gloss: gloss, transliteration: transliteration)
            .background {
                if isStudied {
                    RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
                        .fill(theme.text.opacity(0.08))
                        .padding(.horizontal, -BayaanScale.ms(4))
                }
            }
            .onTapGesture { tapRow() }
            .onLongPressGesture(minimumDuration: 0.35) {
                let now = DispatchTime.now().uptimeNanoseconds
                lastVerseLongPressUptimeNs = now
                lastWordLongPressUptimeNs = now
                triggerMediumHaptic()
                onStudy()
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(traits)
            .accessibilityAction { onStudy() }
    }

    private func wordByWordTexts(
        of verse: PlayerRewayahVerseModel,
        field: KeyPath<WbwWord, String>,
        shown: Bool
    ) -> [PlayerVerseRows.WordSlot: String] {
        guard showWordByWord, shown else { return [:] }
        return PlayerVerseRows.glosses(for: verse.words, field: field) {
            PlayerQuranContentCache.shared.wbwForVerse(engine: engine, verseKey: $0, language: language)
        }
    }

    private func wordCell(_ word: WbwWord, gloss: String, transliteration: String) -> some View {
        VStack(spacing: 2) {
            wordText(word)
                .font(arabicDigitalKhattFont)

            if !transliteration.isEmpty {
                wordCaption(transliteration)
            }
            if !gloss.isEmpty {
                wordCaption(gloss)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func wordCaption(_ text: String) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
            .foregroundStyle(theme.textSecondary)
            .lineLimit(2)
            .multilineTextAlignment(.center)
    }

    private func wordByWordNotice(_ verse: PlayerRewayahVerseModel) -> some View {
        let notice = BayaanPlayerStudyL10n.t(
            "player:verse.wbwHafsNotice",
            engine: engine,
            language: language,
            en: "Word-by-word shown in Hafs",
            ar: "يُعرض كلمة بكلمة وفق رواية حفص"
        )
        let keys = PlayerVerseRows.wordByWordHafsKeys(of: verse, holders: translationHolders)
        return Text(keys.map { "\(notice) · \(ListeningFormatting.localizeDigits($0, language: language))" } ?? notice)
            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
            .foregroundStyle(theme.text.opacity(0.8))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.bottom, BayaanScale.vs(4))
            .accessibilityIdentifier("player_wbw_hafs_notice")
    }

    @ViewBuilder
    private func translationBlock(for verse: PlayerRewayahVerseModel) -> some View {
        let parts = PlayerVerseRows.translationParts(of: verse, holders: translationHolders)
        if !parts.isEmpty {
            VStack(alignment: .leading, spacing: BayaanScale.vs(6)) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    translationPartView(part)
                }
            }
            .padding(.top, BayaanScale.vs(8))
        }
    }

    @ViewBuilder
    private func translationPartView(_ part: PlayerVerseRows.TranslationPart) -> some View {
        let records = resolveTranslationRecords(for: part.keys)
        ForEach(Array(records.enumerated()), id: \.offset) { _, record in
            PlayerFormattedTranslationView(record: record, fontSize: BayaanScale.ms(translationFontSize))
        }
        if let key = part.dividedKey {
            Text(sharedTranslationNote(key, rows: part.dividedBetween))
                .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
                .foregroundStyle(theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("player_shared_translation_note")
        }
    }

    private func sharedTranslationNote(_ key: VerseKey, rows: [String]) -> String {
        let and = language == .ar ? " و" : " and "
        let comma = language == .ar ? "، " : ", "
        let list = rows.dropLast().joined(separator: comma) + and + (rows.last ?? "")
        return BayaanPlayerStudyL10n.tWith(
            "native:verseUnits.sharedTranslation",
            params: [
                TranslationParam(key: "hafs", value: key.keyString),
                TranslationParam(
                    key: "rewayah",
                    value: BayaanPlayerStudyL10n.shortRewayah(displayedRewayah, engine: engine, language: language)
                ),
                TranslationParam(key: "verses", value: list),
            ],
            engine: engine,
            language: language,
            en: "Translation of all of Hafs {{hafs}}, which {{rewayah}} divides between verses {{verses}}.",
            ar: "ترجمة الآية {{hafs}} برواية حفص كاملةً، وهي في رواية {{rewayah}} مقسومة بين {{verses}}."
        )
    }

    func resolveTranslationRecords(for verseKeys: [VerseKey]) -> [PlayerVerseTranslationRecord] {
        // Trigger reactivity once bundled footnotes finish loading off `@MainActor`.
        _ = bundledTranslationReady
        // On the first start the bundled editions are installed after the player can be open.
        _ = catalogRevision
        guard !verseKeys.isEmpty else { return [] }
        let editions: [String] = {
            var seen: Set<String> = []
            var ordered: [String] = []
            for raw in activeTranslationIds {
                let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !id.isEmpty, seen.insert(id).inserted {
                    ordered.append(id)
                }
            }
            return ordered.isEmpty ? ["saheeh"] : ordered
        }()

        var results: [PlayerVerseTranslationRecord] = []
        results.reserveCapacity(editions.count)

        for editionId in editions {
            if editionId == "saheeh" {
                if let record = saheehRecord(for: verseKeys) {
                    results.append(record)
                }
            } else {
                var htmlParts: [String] = []
                var mergedFootnotes: [String: String] = [:]
                var editionName = editionId
                var isRTL = false
                for key in verseKeys {
                    if let fetched = try? engine.fetchVerseTranslations(
                        surah: key.surah,
                        ayah: key.ayah,
                        editionIds: [editionId]
                    ), let entry = fetched.first {
                        let body = entry.rawText.isEmpty ? entry.text : entry.rawText
                        if !body.isEmpty && !htmlParts.contains(body) {
                            htmlParts.append(body)
                        }
                        if !entry.editionName.isEmpty {
                            editionName = entry.editionName
                        }
                        if entry.direction == .rtl {
                            isRTL = true
                        }
                        for (fnKey, fnVal) in entry.footnotes {
                            mergedFootnotes[fnKey] = fnVal
                        }
                    }
                }
                if !htmlParts.isEmpty {
                    results.append(
                        PlayerVerseTranslationRecord(
                            rawHtml: htmlParts.joined(separator: "\n"),
                            footnotes: mergedFootnotes,
                            editionName: editionName,
                            isRTL: isRTL
                        )
                    )
                }
            }
        }
        // An edition that is not on the device gives no text; RN falls back to Saheeh.
        if results.isEmpty, !editions.contains("saheeh"), let record = saheehRecord(for: verseKeys) {
            results.append(record)
        }
        return results
    }

    private func saheehRecord(for verseKeys: [VerseKey]) -> PlayerVerseTranslationRecord? {
        if verseKeys.count == 1, let only = verseKeys.first {
            return PlayerBundledTranslationLookup.shared.lookup(verseKey: only) {
                engine.translationForVerse(verseKey: only)
            }
        }
        return PlayerBundledTranslationLookup.shared.lookupCombined(verseKeys: verseKeys) {
            var parts: [String] = []
            for hk in verseKeys {
                let text = engine.translationForVerse(verseKey: hk)
                if !text.isEmpty && !parts.contains(text) {
                    parts.append(text)
                }
            }
            return parts.joined(separator: "\n")
        }
    }

    private func highlightColor(_ kind: HighlightColorKind?) -> Color {
        guard let kind else { return .clear }
        return BayaanHighlightPalette.resolveCanvasColor(hexOrKey: kind.rawValue, isDark: theme.isDarkMode)
    }

    /// The unnumbered basmala is no verse of its rewayah: only Word Study opens from it.
    private func openBasmalaWordStudy(_ word: WbwWord) {
        onOpenVerseStudy?(
            VerseSelectionPayload(
                verseKey: word.verseKey,
                wordPosition: word.position,
                rewayah: displayedRewayah,
                hafsKeys: [word.verseKey],
                rangeLabel: "1:0",
                initialScreen: .words,
                wordStudyOnly: true
            )
        )
    }

    private func triggerMediumHaptic() {
        #if os(iOS)
        BayaanHaptics.impact(.medium)
        #endif
    }
}

/// The line under a verse: one pixel, ending where the row's rounded corners begin to rise (the bottom
/// border of `VerseItem.tsx`).
private struct PlayerVerseRule: View {
    @Environment(\.displayScale) private var displayScale
    let color: Color

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(height: 1 / max(displayScale, 1))
            .padding(.horizontal, BayaanScale.ms(6))
    }
}
