import BayaanCoreModels
import SwiftUI

extension WordStudyContentView {
    // MARK: - Tab 1: 'words'

    @ViewBuilder
    var wordsTabContent: some View {
        // Multi-verse range chips (`WordStudyContent.tsx:428-442`)
        if store.hafsKeys.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.hafsKeys) { vk in
                        let selected = vk == store.verseKey
                        let chipLabel = localizedVerseRef(vk.keyString)
                        Button {
                            store.selectStudyVerse(vk)
                        } label: {
                            Text(chipLabel)
                                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                                .foregroundStyle(selected ? themeSpec.text : themeSpec.textSecondary)
                                .padding(.horizontal, BayaanScale.ms(12))
                                .padding(.vertical, BayaanScale.ms(6))
                                .background(
                                    selected ? themeSpec.text.opacity(0.15) : themeSpec.text.opacity(0.06),
                                    in: Capsule()
                                )
                                .bayaanPointerHover(cornerRadius: BayaanScale.ms(16))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            .environment(\.layoutDirection, .rightToLeft)
        } else if store.rewayah != .hafs {
            Text(verseCaption)
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
                .padding(.horizontal, BayaanScale.ms(10))
                .padding(.vertical, BayaanScale.ms(4))
                .background(themeSpec.text.opacity(0.08), in: Capsule())
        }

        if activeWords.isEmpty && store.wordStudyWordsTab?.wordsLoadFailed == true {
            StudyLoadFailedView(
                message: tr("sheets:wordView.loadFailed", en: "Couldn't load the words.", ar: "تعذّر تحميل الكلمات."),
                themeSpec: themeSpec,
                engine: store.engine,
                language: language,
                onRetry: { store.retryWordStudyLoad() }
            )
        } else if activeWords.isEmpty {
            EmptyStudyStateCard(
                title: tr("sheets:verseActions.wordStudy", en: "Word Study", ar: "دراسة الكلمات"),
                message: tr("sheets:wordView.noWords", en: "Word data isn't available for this verse.", ar: "لا تتوفر بيانات الكلمات لهذه الآية."),
                themeSpec: themeSpec
            )
        } else {
            let style = arabicStyle
            let mushafTexts = MushafWordText.texts(of: activeWords, source: store.dataSource)
            // Interactive RTL Hafs word grid (`selectOnTap = true`)
            HafsWordGridView(
                words: activeWords,
                selectedWordPosition: store.wordStudyShowAll ? nil : currentPosition,
                themeSpec: themeSpec,
                language: language,
                showTranslation: false,
                showTransliteration: false,
                tajweedEnabled: effectiveTajweed,
                tajweedSpansByPosition: gridTajweedSpans(mushafTexts),
                fontScale: store.fontScale,
                annotatedPositions: annotatedPositions,
                arabicStyle: style,
                divineNamePositions: divineNamePositions(style, in: activeWords),
                mushafTexts: mushafTexts,
                onWordPress: { tapped in
                    store.selectWord(position: tapped.position)
                }
            )
            .padding(.horizontal, BayaanScale.ms(10))
            .padding(.vertical, BayaanScale.ms(8))
            .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                    .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
            )

            // Mode toggle row: hint + Whole Verse / Single Word pill
            HStack {
                Text(
                    store.wordStudyShowAll
                        ? "\(tr("sheets:irab.showAll", en: "Whole verse", ar: "الآية كاملة")) · \(verseCaption)"
                        : tr("sheets:wordView.tapWord", en: "Tap a word to study it", ar: "اضغط على كلمة لدراستها")
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                Spacer()
                Button {
                    store.wordStudyShowAll.toggle()
                } label: {
                    Text(
                        store.wordStudyShowAll
                            ? tr("sheets:irab.showWord", en: "One word", ar: "كلمة واحدة")
                            : tr("sheets:irab.showAll", en: "Whole verse", ar: "الآية كاملة")
                    )
                    .font(BayaanFont.ui(size: StudyTypeScale.callout, weight: .semibold, language: language))
                    .foregroundStyle(themeSpec.text)
                    .padding(.horizontal, BayaanScale.ms(12))
                    .padding(.vertical, BayaanScale.ms(5))
                    .background(themeSpec.text.opacity(0.06), in: Capsule())
                    .bayaanPointerHover(cornerRadius: BayaanScale.ms(14))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("word_study_whole_verse_toggle")
            }

            if store.wordStudyShowAll {
                if irabLoadFailed {
                    irabLoadFailure {
                        store.retryWordStudyLoad()
                    }
                }
                wholeVerseCompactCards
            } else {
                trackedWordCard
            }

            Text(
                tr(
                    "sheets:irab.sources",
                    en: "Word i'rab generated from The Quranic Treebank (built on the Quranic Arabic Corpus, University of Leeds) and cross-checked word by word against MASAQ (University of Jordan). Where the two read a word differently, the other reading is shown as «وجه آخر». Morphology (root, pattern, verb form, number and gender) is from the same corpus; occurrence counts are over the whole Quran. Shown for the Hafs text.",
                    ar: "إعراب الكلمات مولَّد من «شجرة الإعراب القرآنية» المبنية على المدونة القرآنية العربية بجامعة ليدز، ومُقابَل كلمةً كلمةً بمدونة «مسق» بالجامعة الأردنية. وحيث اختلف التحليلان في كلمة عُرض القول الآخر بعنوان «وجه آخر». والصرف (الجذر والوزن والبناء والعدد والجنس) من المدونة نفسها، وأعداد الورود محسوبة على القرآن كله. الإعراب على رواية حفص."
                )
            )
            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
            .foregroundStyle(themeSpec.text.opacity(0.80))
            .padding(.top, BayaanScale.ms(4))
        }
    }

    @ViewBuilder
    private var wholeVerseCompactCards: some View {
        let irabByPos = Dictionary(activeIrabWords.map { ($0.position, $0) }, uniquingKeysWith: { first, _ in first })
        let showTranslation = readingAids.wbwShowTranslation
        let style = arabicStyle
        // The compact card takes the mushaf face and size only (`WordCard.tsx`, `compactWord`).
        let mushafTexts = MushafWordText.texts(of: activeWords, source: store.dataSource)
        let size = style.size(.compact)
        let mushafFont = style.font(size: size, isMushafText: true)
        let plainFont = style.font(size: size, isMushafText: false)
        ForEach(orderedPositions, id: \.self) { pos in
            compactCard(
                pos,
                irab: irabByPos[pos],
                showTranslation: showTranslation,
                mushafText: mushafTexts[pos],
                wordFont: mushafTexts[pos] == nil ? plainFont : mushafFont
            )
        }
    }

    /// One word of the whole-verse list; a tap studies it.
    private func compactCard(
        _ pos: UInt16,
        irab: IrabWordModel?,
        showTranslation: Bool,
        mushafText: String?,
        wordFont: Font
    ) -> some View {
        let word = mushafText
            ?? activeWords.first { $0.position == pos }?.textUthmani
            ?? "الكلمة \(MushafMetadata.toEasternArabicDigits(Int(pos)))"
        let hint = BayaanPlayerStudyL10n.tWith(
            "sheets:wordView.studyWord",
            params: [TranslationParam(key: "word", value: word)],
            engine: store.engine,
            language: language,
            en: "Study {{word}}",
            ar: "دراسة {{word}}"
        )
        return compactCardContent(pos, irab: irab, showTranslation: showTranslation, word: word, wordFont: wordFont)
            .padding(BayaanScale.ms(12))
            .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                    .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
            )
            .bayaanPointerHover(cornerRadius: BayaanScale.ms(14))
            // Not a Button: the links in the i'rab lines would take no taps inside its label.
            .contentShape(Rectangle())
            .onTapGesture { store.selectWord(position: pos) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(hint)
            .accessibilityAction { store.selectWord(position: pos) }
    }

    private func compactCardContent(
        _ pos: UInt16,
        irab: IrabWordModel?,
        showTranslation: Bool,
        word: String,
        wordFont: Font
    ) -> some View {
        let wbw = activeWords.first { $0.position == pos }
        let numberLabel = WordStudyTextFormatter.wordNumberLabel(position: pos, engine: store.engine, language: language)
        let meaning = showTranslation ? (wbw?.translation.trimmingCharacters(in: .whitespaces) ?? "") : ""

        return VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
            HStack {
                Text(numberLabel)
                    .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .semibold, language: language))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.70))
                Spacer()
                Text(word)
                    .font(wordFont)
                    .foregroundStyle(themeSpec.text)
                    .environment(\.layoutDirection, .rightToLeft)
            }
            if !meaning.isEmpty {
                Text(meaning)
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let irab {
                VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                    ForEach(Array(irab.entries.enumerated()), id: \.offset) { _, entry in
                        irabEntryRow(entry)
                    }
                    if irab.agreed {
                        irabAgreedRow
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .rightToLeft)
            }
        }
    }
}
