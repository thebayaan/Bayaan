import BayaanCoreModels
import SwiftUI

extension ReadingListSurfaceView {
    // MARK: - Ornamental Calligraphic SurahDivider & `basm=1` Basmala (`SurahDivider.tsx` + `BasmalaHeader.tsx` 1:1)

    @ViewBuilder
    func surahHeaderSection(
        surahId: UInt16,
        pageNumber: UInt16,
        width: CGFloat,
        showBismillah: Bool,
        basmalaText: String?
    ) -> some View {
        let theme = store.themeSpec

        VStack(spacing: 0) {
            ReadingSurahDividerView(
                surahNumber: surahId,
                width: width,
                dividerColor: theme.textSecondary,
                nameColor: theme.text,
                fallbackLabel: t(
                    "common:labels.surahNumber",
                    params: [TranslationParam(key: "number", value: "\(surahId)")],
                    fallbackEn: "Surah \(surahId)",
                    fallbackAr: "سورة \(localizedDigits("\(surahId)"))"
                ),
                accessibilityName: surahName(surahId),
                language: activeLanguage
            )
            .padding(.vertical, BayaanScale.vs(4))

            if showBismillah {
                basmalaHeader(surahId: surahId, pageNumber: pageNumber, width: width, basmalaText: basmalaText)
            }
        }
    }

    private func surahName(_ surahId: UInt16) -> String? {
        let meta = store.surahs.first { $0.id == surahId }
        let name = isRTL ? meta?.nameArabic : meta?.name
        return name?.isEmpty == false ? name : nil
    }

    private func basmalaHeader(
        surahId: UInt16,
        pageNumber: UInt16,
        width: CGFloat,
        basmalaText: String?
    ) -> some View {
        let theme = store.themeSpec
        let shown = basmalaText ?? defaultVerseModeBasmallah
        // Some Hafs sources spell it with a tatweel. The colours are placed in the spelling without one, as
        // RN draws it (`BASMALLAH_TEXT`).
        let isHafsSpelling = DigitalKhattBasmalaGlyphs.isCanonicalHafsBasmala(shown)
        let text = isHafsSpelling ? defaultVerseModeBasmallah : shown
        // Lit while the recitation is in it, as a recited verse is.
        let isRecited = store.isAudioPlaying && store.playingBasmalaSurah == surahId

        return ReadingBasmalaHeaderView(
            text: text,
            fontFilename: BayaanSurahHeaderGlyphs.fontFilename(for: store.renderer, rewayah: store.rewayah),
            fontSize: BayaanScale.ms(26),
            width: width,
            textColor: theme.text,
            inks: basmalaInks(text: text, isHafsSpelling: isHafsSpelling),
            arabicTextWeight: store.arabicTextWeight,
            useBasmFeature: VerseByVerseView.shouldUseBasmOpentypeFeature(
                pageNumber: pageNumber,
                surahId: surahId
            )
        )
        .background(
            isRecited ? theme.text.opacity(0.12) : Color.clear,
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
        )
    }

    /// Tajweed colours (Hafs only), then the name of Allah over them.
    private func basmalaInks(text: String, isHafsSpelling: Bool) -> [ReadingBasmalaInk] {
        let isDark = store.themeSpec.isDark
        var inks: [ReadingBasmalaInk] = []
        if store.rewayah == .hafs && isHafsSpelling {
            for span in store.rustSampleTajweedSpans(text: text, darkMode: isDark) where span.endChar > span.startChar {
                let color = TajweedRule.fromRuleKey(span.ruleKey)?.color(isDarkMode: isDark)
                    ?? Color(argb: span.colorArgb)
                inks.append(ReadingBasmalaInk(range: Int(span.startChar)..<Int(span.endChar), ink: color))
            }
        }
        if store.allahNameHighlightEnabled, let name = ReadingListBasmala.divineName(in: text) {
            inks.append(ReadingBasmalaInk(range: name, ink: store.allahNamePalette.color(isDark: isDark)))
        }
        return inks
    }

    // MARK: - Unnumbered Fatiha Basmala Row (`1:0` in Warsh/Qalun/Al-Duri/Al-Susi)

    @ViewBuilder
    func unnumberedBasmalaRow(
        row: VerseByVerseRowItem,
        availableWidth: CGFloat,
        rewayahMarks: [UInt32: ReadingListRewayahMark],
        translationKeys: [VerseKey],
        mushafTexts: [VerseKey: [UInt16: String]],
        wordsAreCut: Bool
    ) -> some View {
        let theme = store.themeSpec
        let arabicSize = BayaanScale.ms(store.arabicFontSizePt)
        let wordTokens = interactiveWordTokens(for: row, rewayahMarks: rewayahMarks)
        let fontFilename = BayaanSurahHeaderGlyphs.fontFilename(for: store.renderer, rewayah: store.rewayah)

        VStack(alignment: .center, spacing: 0) {
            if ReadingListTargets.showsWordGrid(inlineWords: store.wbwInlineEnabled, row: row) {
                wordByWord(row: row, wordsAreCut: wordsAreCut, mushafTexts: mushafTexts) { tapped in
                    store.openWordStudyFromReadingList(
                        verseKey: tapped.verseKey,
                        wordPosition: tapped.position,
                        isUnnumberedBasmala: true
                    )
                }
                .accessibilityIdentifier("reading_list_basmala_wbw_grid")
            } else {
                ReadingListArabicTextView(
                    words: wordTokens.map { token in
                        ReadingListArabicWord(
                            text: token.text,
                            isKaraoke: false,
                            tajweedSpans: [],
                            allahSpans: token.allahSpans,
                            rewayahMark: token.rewayahMark
                        )
                    },
                    ayahMedallionText: nil,
                    fontFilename: fontFilename,
                    fontSize: arabicSize,
                    availableWidth: availableWidth,
                    isCentered: true,
                    textColor: theme.text,
                    karaokeFillColor: theme.activeWordFill,
                    divineNameColor: store.allahNamePalette.color(isDark: theme.isDark),
                    isDark: theme.isDark,
                    tajweedEnabled: false,
                    highlightDivineNames: store.allahNameHighlightEnabled,
                    arabicTextWeight: store.arabicTextWeight,
                    onTap: {
                        store.toggleImmersive()
                    },
                    // The unnumbered basmala is no verse: it has no actions (RN `VerseItem.tsx`).
                    onLongPress: nil
                )
                .frame(maxWidth: .infinity)
            }

            // It has the translation of a Hafs verse that no verse of the rewayah holds.
            translationStack(of: row, ownedKeys: translationKeys)
        }
        .padding(.horizontal, BayaanScale.ms(8))
        .padding(.vertical, BayaanScale.vs(12))
        .overlay(alignment: .bottom) {
            ReadingListRowRule(color: theme.edgeBorderColor)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            store.toggleImmersive()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reading_list_unnumbered_basmala")
    }

    /// Word study of a word in `row`, naming the row's own verse: Warsh 1:6 and 1:7 are both parts of Hafs 1:7.
    private func openWordStudy(verseKey: VerseKey, wordPosition: UInt16, in row: VerseByVerseRowItem) {
        store.selectedHit = SelectedVerseHit(
            verseKey: verseKey,
            wordPosition: wordPosition,
            initialScreen: .words,
            wordStudyOnly: false,
            unitKeys: row.unitKey.map { [$0] } ?? [],
            hafsKeys: row.hafsKeys,
            rangeLabel: row.displayVerseLabel
        )
    }

    // MARK: - Word by Word

    /// The words with their glosses in place of the verse line, one grid for each Hafs verse of the row.
    private func wordByWord(
        row: VerseByVerseRowItem,
        wordsAreCut: Bool,
        timedVerse: VerseKey? = nil,
        mushafTexts: [VerseKey: [UInt16: String]] = [:],
        tajweedSpans: [UInt16: [LineTajweedSpanModel]] = [:],
        onWordPress: @escaping (WbwWord) -> Void
    ) -> some View {
        // The mushaf face, size, Text Thickness and Allah-name colour of the verse line it stands for.
        let style = StudyArabicStyle(
            fontScale: store.fontScale,
            weight: store.arabicTextWeight,
            renderer: store.renderer,
            divineNames: store.allahNameHighlightEnabled ? store.allahNamePalette : nil
        )
        let allahNames = store.dataSource as? any VerseTextAllahNameSource
        return VStack(alignment: isRTL ? .trailing : .leading, spacing: 6) {
            ForEach(ReadingListWordGrid.grids(of: row.wbwWords)) { grid in
                if store.rewayah != .hafs {
                    wordByWordNotice(
                        grid.verseKey,
                        namesVerse: ReadingListTargets.noticeNamesHafsVerse(
                            grid.verseKey, row: row, wordsAreCut: wordsAreCut
                        )
                    )
                }
                HafsWordGridView(
                    words: grid.words,
                    selectedWordPosition: ReadingListTargets.markedWordPosition(
                        of: grid.verseKey,
                        in: row,
                        hit: store.selectedHit,
                        timedVerse: timedVerse,
                        timedPosition: store.activeWordPosition
                    ),
                    themeSpec: store.themeSpec,
                    language: store.language,
                    showTranslation: store.wbwShowTranslation,
                    showTransliteration: store.wbwShowTransliteration,
                    tajweedEnabled: store.effectiveTajweedEnabled,
                    tajweedSpansByPosition: tajweedSpans,
                    arabicStyle: style,
                    divineNamePositions: style.divineNamePositions(in: grid.words, source: allahNames),
                    mushafTexts: mushafTexts[grid.verseKey] ?? [:],
                    selectOnTap: false,
                    onTapBackground: {
                        store.toggleImmersive()
                    },
                    onWordPress: onWordPress
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: isRTL ? .trailing : .leading)
    }

    private func wordByWordNotice(_ verse: VerseKey, namesVerse: Bool) -> some View {
        let theme = store.themeSpec
        let notice = t(
            "player:verse.wbwHafsNotice",
            fallbackEn: "Word-by-word shown in Hafs",
            fallbackAr: "يُعرض كلمة بكلمة وفق رواية حفص"
        )
        return Text(namesVerse ? "\(notice) \(localizedDigits(verse.keyString))" : notice)
            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: activeLanguage))
            .foregroundStyle(theme.textSecondary.opacity(0.8))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(theme.pillBackground, in: Capsule())
    }

    // MARK: - Flat Borderless Verse Row (`VerseItem.tsx` 1:1)

    @ViewBuilder
    func verseRow(
        row: VerseByVerseRowItem,
        availableWidth: CGFloat,
        bands: ReadingListBands,
        rewayahMarks: [UInt32: ReadingListRewayahMark],
        translationKeys: [VerseKey],
        mushafTexts: [VerseKey: [UInt16: String]],
        wordTajweedSpans: [UInt16: [LineTajweedSpanModel]],
        wordsAreCut: Bool
    ) -> some View {
        let theme = store.themeSpec
        let isPlaying = ReadingListTargets.isLit(row, in: bands.recited)
        // The word timing is the player's, not the reader's.
        let timedVerse = isPlaying ? bands.timedVerse : nil
        let isSelected = ReadingListTargets.isLit(row, in: bands.selected)
        let showsWordGrid = ReadingListTargets.showsWordGrid(inlineWords: store.wbwInlineEnabled, row: row)
        // Do not paint a transient 3.5s search-flash grey box over the opening ayah of a surah at the
        // very top of the page (eliminates `int_04` `t=1.3s` timer-expiry repaint pop-in while preserving
        // mid-page search result highlighting).
        let isOpeningSurahStart = fixedPage != nil && row.isSurahStart && row.id == pageRows.first?.id
        let isSearchFlash = !isOpeningSurahStart
            && row.isFlashed(verse: store.searchHighlightedVerse, unitKey: store.searchHighlightedUnitKey)
        let isBookmarked = ReadingListTargets.isLit(row, in: bands.bookmarked)
        // The continuous list shows no themes (RN `ContinuousListView.tsx`).
        let isThemeZebra = store.showThemes && fixedPage != nil
            && (loader.pages[page]?.shadedThemeVerses.contains(row.verseKey) ?? false)
        let hasNote = bands.hasNote(row)
        let highlight = bands.highlightColor(of: row)

        // Exact `VerseItem.tsx` flat row fills: the same precedence as the pages, a bookmark being an icon here.
        let tint = MushafVerseTint.top(
            selected: isSelected || isSearchFlash, playing: isPlaying, highlight: highlight
        )
        let rowTint: Color = switch tint {
        case .selected: theme.text.opacity(0.06)
        case .playing: theme.text.opacity(0.12)
        case .highlight(let color): BayaanHighlightPalette.resolveCanvasColor(hexOrKey: color, isDark: theme.isDark)
        case .bookmark, .zebra, nil: .clear
        }

        VStack(alignment: .leading, spacing: 0) {
            // 1. Minimal header row (`VerseItem.tsx:716-757`): [1:1 pill] [optional bookmark/note] ... [bare ...]
            HStack(spacing: BayaanScale.ms(4)) {
                if let badge = row.displayVerseLabel {
                    Text(localizedDigits(badge))
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: activeLanguage))
                        .foregroundStyle(theme.text)
                        .padding(.horizontal, BayaanScale.ms(4))
                        .padding(.vertical, BayaanScale.ms(3))
                        .background(
                            theme.text.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
                        )
                        .accessibilityIdentifier("reading_list_badge_\(badge)")
                }

                if isBookmarked {
                    BayaanExtendedIconView(
                        .featherBookmark,
                        size: BayaanScale.ms(12),
                        color: theme.text.opacity(0.70)
                    )
                }

                if hasNote {
                    BayaanExtendedIconView(
                        .featherFileText,
                        size: BayaanScale.ms(12),
                        color: theme.text.opacity(0.70)
                    )
                }

                Spacer(minLength: 8)

                // Exact `VerseItem.tsx:746-755, 936-939`: single bare Feather `more-horizontal` @ms(18) @ 0.50 alpha + padding @ms(4)
                Button {
                    openVerseActions(for: row)
                } label: {
                    BayaanExtendedIconView(
                        .featherMoreHorizontal,
                        size: BayaanScale.ms(18),
                        color: theme.text.opacity(0.50)
                    )
                    .padding(BayaanScale.ms(4))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(moreOptionsLabel)
                .accessibilityIdentifier("reading_list_options_\(row.rowKey)")
            }
            .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
            .padding(.bottom, BayaanScale.vs(6))

            // 2. The verse: word by word, or the continuous Arabic line
            if showsWordGrid {
                wordByWord(
                    row: row,
                    wordsAreCut: wordsAreCut,
                    timedVerse: timedVerse,
                    mushafTexts: mushafTexts,
                    tajweedSpans: wordTajweedSpans
                ) { tapped in
                    openWordStudy(verseKey: tapped.verseKey, wordPosition: tapped.position, in: row)
                }
            } else {
                verseLine(
                    row: row,
                    availableWidth: availableWidth,
                    timedVerse: timedVerse,
                    rewayahMarks: rewayahMarks
                )
            }

            // 3. Hafs-only transliteration, with word by word or without (`VerseItem.tsx`)
            if store.rewayah == .hafs && store.showTransliterationInVerseMode && !row.transliteration.isEmpty {
                transliterationText(of: row)
            }

            // 4. Translations
            translationStack(of: row, ownedKeys: translationKeys)
        }
        .padding(.horizontal, BayaanScale.ms(8))
        .padding(.vertical, BayaanScale.vs(12))
        .background(
            rowTint,
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
        )
        // The theme stripe stays under the row's tint (`ReadingPageView.tsx` wraps the row in it).
        .background(
            isThemeZebra ? theme.themeZebraFill : .clear,
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
        )
        .overlay(alignment: .bottom) {
            ReadingListRowRule(color: theme.edgeBorderColor)
        }
        .contentShape(Rectangle())
        .bayaanTapAndLongPress(
            minimumDuration: 0.40,
            onTap: { store.toggleImmersive() },
            onLongPress: { longPressVerse(row) }
        )
    }

    var moreOptionsLabel: String {
        t("player:a11y.moreOptions", fallbackEn: "More options", fallbackAr: "خيارات إضافية")
    }

    private func openVerseActions(for row: VerseByVerseRowItem) {
        store.openVerseActionsHub(
            verseKey: row.verseKey,
            rewayahUnitKeys: row.unitKey.map { [$0] } ?? [],
            hafsKeys: row.hafsKeys,
            rangeLabel: row.displayVerseLabel
        )
    }

    func longPressVerse(_ row: VerseByVerseRowItem) {
        // The unnumbered basmala is no verse: it has no actions.
        guard !row.isUnnumberedBasmala else { return }
        #if os(iOS)
        BayaanHaptics.impact(.medium)
        #endif
        openVerseActions(for: row)
    }

    /// The continuous RTL Digital Khatt line of a verse row (`SkiaVerseText` 1:1 natural spacing +
    /// DisableAll metrics).
    private func verseLine(
        row: VerseByVerseRowItem,
        availableWidth: CGFloat,
        timedVerse: VerseKey?,
        rewayahMarks: [UInt32: ReadingListRewayahMark]
    ) -> some View {
        let theme = store.themeSpec
        let arabicSize = BayaanScale.ms(store.arabicFontSizePt)
        let fontFilename = BayaanSurahHeaderGlyphs.fontFilename(for: store.renderer, rewayah: store.rewayah)
        let medallionAyah = Int(row.rewayahAyah ?? row.verseKey.ayah)
        let medallionText = "\u{06DD}\(MushafMetadata.toEasternArabicDigits(medallionAyah))"
        let words = interactiveWordTokens(for: row, rewayahMarks: rewayahMarks).map { token in
            ReadingListArabicWord(
                text: token.text,
                isKaraoke: token.verseKey == timedVerse && store.activeWordPosition == token.position,
                tajweedSpans: token.tajweedSpans,
                allahSpans: token.allahSpans,
                rewayahMark: token.rewayahMark
            )
        }

        return ReadingListArabicTextView(
            words: words,
            ayahMedallionText: medallionText,
            fontFilename: fontFilename,
            fontSize: arabicSize,
            availableWidth: availableWidth,
            isCentered: false,
            textColor: theme.text,
            karaokeFillColor: theme.activeWordFill,
            divineNameColor: store.allahNamePalette.color(isDark: theme.isDark),
            isDark: theme.isDark,
            tajweedEnabled: store.effectiveTajweedEnabled,
            highlightDivineNames: store.allahNameHighlightEnabled,
            arabicTextWeight: store.arabicTextWeight,
            accessibilityActionName: moreOptionsLabel,
            onTap: {
                store.toggleImmersive()
            },
            // The verse's actions, as on the rest of the row. Word study is the word grid's.
            onLongPress: {
                longPressVerse(row)
            }
        )
        .frame(maxWidth: .infinity)
    }

    private struct WordToken: Identifiable {
        let id: String
        let verseKey: VerseKey
        let position: UInt16
        let text: String
        let tajweedSpans: [LineTajweedSpanModel]
        let allahSpans: [AllahNameSpanModel]
        var rewayahMark: ReadingListRewayahMark? = nil
    }

    /// Projects structured Rust `ReadingWordProjectionModel` entries (preserving Rust `qulPosition`
    /// so `2:2` stop marks never corrupt word positions — NEVER splits `arabicText` by whitespace).
    private func interactiveWordTokens(
        for row: VerseByVerseRowItem,
        rewayahMarks: [UInt32: ReadingListRewayahMark]
    ) -> [WordToken] {
        if !row.readingWords.isEmpty {
            return row.readingWords.compactMap { rw in
                guard !rw.isAyahEnd else { return nil }
                let slicedTajweed = TajweedSpanRenderer.sliceTajweedSpans(
                    row.tajweedSpans,
                    startChar: rw.startChar,
                    endChar: rw.endChar
                )
                let spans = slicedTajweed.isEmpty ? rw.tajweedSpans : slicedTajweed
                let allahSpans = TajweedSpanRenderer.sliceAllahSpans(
                    row.allahNameSpans,
                    startChar: rw.startChar,
                    endChar: rw.endChar
                )
                return WordToken(
                    id: "\(row.id):\(rw.wordId):\(rw.dkPosition)",
                    verseKey: rw.verseKey,
                    position: rw.effectiveWordPosition,
                    text: rw.text,
                    tajweedSpans: spans,
                    allahSpans: allahSpans,
                    rewayahMark: rewayahMarks[rw.wordId]
                )
            }
        }
        return row.wbwWords.map { w in
            WordToken(
                id: "\(row.id):\(w.position)",
                verseKey: w.verseKey,
                position: w.position,
                text: w.textUthmani,
                tajweedSpans: [],
                allahSpans: []
            )
        }
    }
}

/// The line under a verse: one pixel, ending where the row's rounded corners begin to rise (the bottom
/// border of `VerseItem.tsx`).
private struct ReadingListRowRule: View {
    @Environment(\.displayScale) private var displayScale
    let color: Color

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(height: 1 / max(displayScale, 1))
            .padding(.horizontal, BayaanScale.ms(6))
    }
}
