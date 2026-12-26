import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Word-by-Word Study View (`origin/develop` WBWContent.tsx)

/// Interactive Word-by-Word drill-in screen:
/// - Shows `"Word-by-word shown in Hafs"` disclosure badge on non-Hafs rewayat
/// - Hides transliteration whenever `rewayah != .hafs` (`mushaf_contract_reference.json:479`)
/// - RTL `HafsWordGridView` playing 1-based word-only audio (`https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3`)
/// - Focused word card with morphology pills and `"Word Study →"` button (Back returns to WBW).
public struct WordByWordStudyView: View {
    public let verseKey: VerseKey
    public let rewayah: RewayahId
    public let words: [WbwWord]
    public let wordStudy: WordStudyBundleModel?
    public let language: LanguageCode
    public let tajweedEnabled: Bool
    public let tajweedSpansByPosition: [UInt16: [LineTajweedSpanModel]]
    public let fontScale: Float
    public let themeSpec: MushafReadingThemeSpec
    public let initialSelectedPosition: UInt16?
    /// The words that open Word Study; the others are only highlighted and played (RN `WBWContent.tsx`).
    public let studyPositions: Set<UInt16>
    public let engine: (any BayaanEngineProtocol)?
    /// The mushaf's own words, their tajweed and the names of Allah. Without it the words are the
    /// word-by-word ones and no name is coloured.
    public let dataSource: (any MushafStudyDataSource)?
    public let onPlayWordAudio: (WbwWord) -> Void
    public let onOpenWordDetail: (UInt16) -> Void

    @State private var selectedPosition: UInt16?

    public init(
        verseKey: VerseKey,
        rewayah: RewayahId = .hafs,
        words: [WbwWord],
        wordStudy: WordStudyBundleModel?,
        language: LanguageCode,
        tajweedEnabled: Bool,
        tajweedSpansByPosition: [UInt16: [LineTajweedSpanModel]] = [:],
        fontScale: Float,
        themeSpec: MushafReadingThemeSpec,
        initialSelectedPosition: UInt16? = nil,
        studyPositions: Set<UInt16>,
        engine: (any BayaanEngineProtocol)? = nil,
        dataSource: (any MushafStudyDataSource)? = nil,
        onPlayWordAudio: @escaping (WbwWord) -> Void,
        onOpenWordDetail: @escaping (UInt16) -> Void
    ) {
        self.verseKey = verseKey
        self.rewayah = rewayah
        self.words = words
        self.wordStudy = wordStudy
        self.language = language
        self.tajweedEnabled = tajweedEnabled
        self.tajweedSpansByPosition = tajweedSpansByPosition
        self.fontScale = fontScale
        self.themeSpec = themeSpec
        self.initialSelectedPosition = initialSelectedPosition
        self.studyPositions = studyPositions
        self.engine = engine
        self.dataSource = dataSource
        self.onPlayWordAudio = onPlayWordAudio
        self.onOpenWordDetail = onOpenWordDetail
        self._selectedPosition = State(
            initialValue: initialSelectedPosition
                ?? (words.first { studyPositions.contains($0.position) } ?? words.first)?.position
        )
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    private var annotatedPositions: Set<UInt16> {
        var set = Set<UInt16>()
        wordStudy?.gharibEntries.forEach { if let from = $0.wordFrom { set.insert(from) } }
        wordStudy?.rasmNotes.filter { $0.basis.isShown }.forEach { set.insert($0.wordFrom) }
        return set
    }

    private var effectiveTajweed: Bool {
        tajweedEnabled && rewayah == .hafs
    }

    public var body: some View {
        // The reader's Word by Word options; the transliteration is Hafs's alone.
        let aids = WordReadingAids.of(language, engine: engine)
        let showTranslation = aids.wbwShowTranslation
        let showTransliteration = aids.wbwShowTransliteration && rewayah == .hafs
        let activePos = selectedPosition ?? words.first?.position
        let selectedWord = words.first { $0.position == activePos }
        let selectedIrab = wordStudy?.irabWords.first { $0.position == activePos }
        let style = StudyArabicStyle(engine: engine)
        let divineNames = style.divineNamePositions(in: words, source: dataSource as? any VerseTextAllahNameSource)
        let mushafTexts = MushafWordText.texts(of: words, source: dataSource)
        let drawnSpans = tajweedSpans(of: mushafTexts)

        if words.isEmpty {
            EmptyStudyStateCard(
                title: tr("sheets:verseActions.wordByWord", en: "Word by Word", ar: "كلمة بكلمة"),
                message: tr("sheets:wordView.noWords", en: "Word data isn't available for this verse.", ar: "لا تتوفر بيانات الكلمات لهذه الآية."),
                themeSpec: themeSpec
            )
        } else {
            let localizedVerseKey = ListeningFormatting.localizeDigits(verseKey.keyString, language: language)
            VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
                if rewayah != .hafs {
                    HStack(spacing: BayaanScale.ms(6)) {
                        Image(systemName: "info.circle")
                            .font(.system(size: BayaanScale.ms(12), weight: .semibold))
                        Text("\(tr("player:verse.wbwHafsNotice", en: "Word-by-word shown in Hafs", ar: "يُعرض كلمة بكلمة وفق رواية حفص")) · \(localizedVerseKey)")
                            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                    }
                    .foregroundStyle(themeSpec.text)
                    .padding(.horizontal, BayaanScale.ms(12))
                    .padding(.vertical, BayaanScale.ms(6))
                    .background(themeSpec.text.opacity(0.08), in: Capsule())
                    .accessibilityIdentifier("wbw_hafs_disclosure")
                }

                HafsWordGridView(
                    words: words,
                    selectedWordPosition: activePos,
                    themeSpec: themeSpec,
                    language: language,
                    showTranslation: showTranslation,
                    showTransliteration: showTransliteration,
                    tajweedEnabled: effectiveTajweed,
                    tajweedSpansByPosition: drawnSpans,
                    fontScale: fontScale,
                    annotatedPositions: annotatedPositions,
                    arabicStyle: style,
                    divineNamePositions: divineNames,
                    mushafTexts: mushafTexts,
                    onWordLongPress: { held in
                        if studyPositions.contains(held.position) {
                            onOpenWordDetail(held.position)
                        } else {
                            selectedPosition = held.position
                        }
                    },
                    onWordPress: { tapped in
                        selectedPosition = tapped.position
                        onPlayWordAudio(tapped)
                    }
                )
                .padding(.horizontal, BayaanScale.ms(10))
            .padding(.vertical, BayaanScale.vs(8))
                .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                        .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                )

                if let selectedWord {
                    let wordOfLabel = BayaanPlayerStudyL10n.tWith(
                        "sheets:irab.wordOf",
                        params: [
                            TranslationParam(key: "n", value: ListeningFormatting.localizeDigits("\(selectedWord.position)", language: language)),
                            TranslationParam(key: "total", value: ListeningFormatting.localizeDigits("\(words.count)", language: language)),
                        ],
                        engine: engine,
                        language: language,
                        en: "Word {{n}} of {{total}}",
                        ar: "الكلمة {{n}} من {{total}}"
                    )
                    VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                        HStack {
                            VStack(alignment: .leading, spacing: BayaanScale.ms(3)) {
                                Text(language == .ar ? wordOfLabel : wordOfLabel.uppercased())
                                    .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .semibold, language: language))
                                    .tracking(BayaanTypographyRegistry.safeTracking(1.1, for: language))
                                    .foregroundStyle(themeSpec.textSecondary.opacity(0.70))
                                if showTranslation && !selectedWord.translation.trimmingCharacters(in: .whitespaces).isEmpty {
                                    Text(selectedWord.translation.trimmingCharacters(in: .whitespaces))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                                        .foregroundStyle(themeSpec.text)
                                }
                                if showTransliteration && !selectedWord.transliteration.trimmingCharacters(in: .whitespaces).isEmpty {
                                    Text(selectedWord.transliteration.trimmingCharacters(in: .whitespaces))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .regular, language: language))
                                        .foregroundStyle(themeSpec.textSecondary)
                                }
                            }
                            Spacer()
                            focusedArabic(
                                selectedWord,
                                mushafText: mushafTexts[selectedWord.position],
                                spans: drawnSpans[selectedWord.position] ?? [],
                                style: style,
                                isDivineName: divineNames.contains(selectedWord.position)
                            )
                        }

                        if let morph = selectedIrab?.morph, !morph.isEmpty {
                            RtlFlowLayout(horizontalSpacing: BayaanScale.ms(6), verticalSpacing: BayaanScale.ms(6)) {
                                ForEach(morph) { fact in
                                    let resolvedValue = WordStudyTextFormatter.resolveWordRefPlaceholders(
                                        fact.value,
                                        verseKey: verseKey,
                                        verseWords: words,
                                        engine: engine,
                                        language: language,
                                        rewayah: rewayah
                                    )
                                    let isArabicChip = WordStudyTextFormatter.containsArabicScript(fact.label)
                                        || WordStudyTextFormatter.containsArabicScript(resolvedValue)
                                    let chipText = WordStudyTextFormatter.formatMorphChipText(
                                        label: fact.label,
                                        value: resolvedValue
                                    )
                                    Text(chipText)
                                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: isArabicChip ? .ar : language))
                                        .foregroundStyle(themeSpec.text)
                                        .environment(\.layoutDirection, isArabicChip ? .rightToLeft : (language.isRTL ? .rightToLeft : .leftToRight))
                                        .padding(.horizontal, BayaanScale.ms(9))
                                        .padding(.vertical, BayaanScale.ms(4))
                                        .background(themeSpec.text.opacity(0.06), in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous))
                                }
                            }
                        }

                        HStack(spacing: BayaanScale.ms(8)) {
                            playButton(for: selectedWord)

                            if studyPositions.contains(selectedWord.position) {
                                Button {
                                    onOpenWordDetail(selectedWord.position)
                                } label: {
                                    HStack(spacing: BayaanScale.ms(5)) {
                                        Text(tr("sheets:verseActions.wordStudy", en: "Word Study", ar: "دراسة الكلمات"))
                                        Image(systemName: "arrow.forward")
                                            .font(.system(size: BayaanScale.ms(11.5), weight: .semibold))
                                    }
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                                    .foregroundStyle(themeSpec.text)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, BayaanScale.ms(9))
                                    .background(themeSpec.text.opacity(0.06), in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))
                                    .bayaanPointerHover(cornerRadius: BayaanScale.ms(10))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(BayaanScale.ms(14))
                    .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                    )
                }
            }
            .onDisappear {
                WordPronunciationPlayer.shared.leaveWord(engine: engine)
            }
        }
    }

    /// The caller's spans are of the word-by-word text; a mushaf text takes its own.
    private func tajweedSpans(of mushafTexts: [UInt16: String]) -> [UInt16: [LineTajweedSpanModel]] {
        guard effectiveTajweed, let dataSource else { return tajweedSpansByPosition }
        var spans = tajweedSpansByPosition
        for word in words {
            guard let text = mushafTexts[word.position] else { continue }
            spans[word.position] = dataSource.getWordTajweedSpans(
                verseKey: word.verseKey,
                wordPosition: word.position,
                text: text,
                darkMode: themeSpec.isDark
            )
        }
        return spans
    }

    private func focusedArabic(
        _ word: WbwWord,
        mushafText: String?,
        spans: [LineTajweedSpanModel],
        style: StudyArabicStyle,
        isDivineName: Bool
    ) -> some View {
        let size = style.size(.grid)
        let text = style.attributedWord(
            mushafText ?? word.textUthmani,
            isDivineName: isDivineName,
            tajweedSpans: spans,
            tajweedEnabled: effectiveTajweed,
            theme: themeSpec
        )
        return Text(text)
            .font(style.font(size: size, isMushafText: mushafText != nil))
            .studyArabicWeight(style.weight, size: size)
            .environment(\.layoutDirection, .rightToLeft)
    }

    private func playButton(for word: WbwWord) -> some View {
        let phase = WordPronunciationPlayer.shared.state.phase(verseKey: word.verseKey, position: word.position)
        let playTheWord = tr("sheets:wordView.playWord", en: "Play the word", ar: "تشغيل الكلمة")
        let label = WordPlayLabel(
            phase: phase,
            idleTitle: playTheWord,
            idleIcon: "speaker.wave.2.fill",
            engine: engine,
            language: language
        )
        return Button {
            if phase.isActive {
                WordPronunciationPlayer.shared.stop(engine: engine)
            } else {
                onPlayWordAudio(word)
            }
        } label: {
            label
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(9))
                .background(themeSpec.text.opacity(0.10), in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))
                .bayaanPointerHover(cornerRadius: BayaanScale.ms(10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(playTheWord)
        .accessibilityValue(label.title)
    }
}

/// The text and icon of a word's Play button: a spinner while its clip loads, Pause while it plays and
/// "Couldn't play" after a failure (`WordCard.tsx`, `PlayPill`).
struct WordPlayLabel: View {
    let phase: WordAudioPhase
    let idleTitle: String
    let idleIcon: String
    let engine: (any BayaanEngineProtocol)?
    let language: LanguageCode

    var title: String {
        switch phase {
        case .idle:
            return idleTitle
        case .loading:
            return BayaanPlayerStudyL10n.t("common:status.loading", engine: engine, language: language, en: "Loading…", ar: "جارٍ التحميل…")
        case .playing:
            return BayaanPlayerStudyL10n.t("common:actions.pause", engine: engine, language: language, en: "Pause", ar: "إيقاف مؤقت")
        case .failed:
            return BayaanPlayerStudyL10n.t("sheets:wordView.audioFailed", engine: engine, language: language, en: "Couldn't play", ar: "تعذّر التشغيل")
        }
    }

    var body: some View {
        HStack(spacing: BayaanScale.ms(6)) {
            if phase == .loading {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: phase == .playing ? "pause.fill" : idleIcon)
            }
            Text(title)
        }
    }
}

/// What could not be loaded, and a button that loads it again.
struct StudyLoadFailedView: View {
    let message: String
    let themeSpec: MushafReadingThemeSpec
    let engine: (any BayaanEngineProtocol)?
    let language: LanguageCode
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: BayaanScale.ms(4)) {
            Text(message)
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                .foregroundStyle(themeSpec.textSecondary)
                .multilineTextAlignment(.center)
            Button(action: onRetry) {
                Text(BayaanPlayerStudyL10n.t("common:actions.tryAgain", engine: engine, language: language, en: "Try again", ar: "حاول مجددًا"))
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                    .foregroundStyle(themeSpec.text)
                    .padding(.horizontal, BayaanScale.ms(12))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .bayaanPointerHover(cornerRadius: BayaanScale.ms(8))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, BayaanScale.ms(8))
        .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
    }
}

// MARK: - Source-Compatible Standalone `IrabStudyView`

public struct IrabStudyView: View {
    public let verseKey: VerseKey
    public let rewayah: RewayahId
    public let words: [WbwWord]
    public let wordStudy: WordStudyBundleModel?
    public let language: LanguageCode
    public let tajweedEnabled: Bool
    public let fontScale: Float
    public let themeSpec: MushafReadingThemeSpec
    public let initialWordPosition: UInt16?
    public let engine: (any BayaanEngineProtocol)?
    public let onPlayWordAudio: (WbwWord) -> Void
    public let onOpenGharibTab: (() -> Void)?
    public let onOpenRasmTab: (() -> Void)?

    @State private var subTab: WordStudyInternalTab = .words
    @State private var selectedPosition: UInt16

    public init(
        verseKey: VerseKey,
        rewayah: RewayahId,
        words: [WbwWord],
        wordStudy: WordStudyBundleModel?,
        language: LanguageCode,
        tajweedEnabled: Bool,
        fontScale: Float,
        themeSpec: MushafReadingThemeSpec,
        initialWordPosition: UInt16? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        onPlayWordAudio: @escaping (WbwWord) -> Void,
        onOpenGharibTab: (() -> Void)? = nil,
        onOpenRasmTab: (() -> Void)? = nil
    ) {
        self.verseKey = verseKey
        self.rewayah = rewayah
        self.words = words
        self.wordStudy = wordStudy
        self.language = language
        self.tajweedEnabled = tajweedEnabled
        self.fontScale = fontScale
        self.themeSpec = themeSpec
        self.initialWordPosition = initialWordPosition
        self.engine = engine
        self.onPlayWordAudio = onPlayWordAudio
        self.onOpenGharibTab = onOpenGharibTab
        self.onOpenRasmTab = onOpenRasmTab
        self._selectedPosition = State(initialValue: initialWordPosition ?? words.first?.position ?? 1)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
            HStack(spacing: BayaanScale.ms(4)) {
                ForEach(WordStudyInternalTab.allCases) { tab in
                    let active = subTab == tab
                    Button {
                        subTab = tab
                    } label: {
                        Text(tab.localizedTitle(engine: engine, language: language))
                            .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: language))
                            .foregroundStyle(active ? themeSpec.text : themeSpec.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, BayaanScale.ms(8))
                            .background(active ? themeSpec.text.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: BayaanScale.ms(9), style: .continuous))
                            .bayaanPointerHover(cornerRadius: BayaanScale.ms(9))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(BayaanScale.ms(4))
            .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))

            if subTab == .books {
                let passages = wordStudy?.irabPassages ?? []
                if passages.isEmpty {
                    EmptyStudyStateCard(
                        title: BayaanPlayerStudyL10n.t("sheets:irab.tabBooks", engine: engine, language: language, en: "I'rab books", ar: "كتب الإعراب"),
                        message: BayaanPlayerStudyL10n.t("sheets:irab.noBooks", engine: engine, language: language, en: "These books have no passage for this verse.", ar: "لا يوجد في هذه الكتب مقطع لهذه الآية."),
                        themeSpec: themeSpec
                    )
                } else {
                    ForEach(passages) { passage in
                        VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                            Text(passage.bookNameAr)
                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .bold, language: .ar))
                                .foregroundStyle(themeSpec.text)
                            Text(passage.text)
                                .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .regular, language: .ar))
                                .foregroundStyle(themeSpec.text)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(passage.authorAr)
                                .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: .ar))
                                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(BayaanScale.ms(14))
                        .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                        )
                        .environment(\.layoutDirection, .rightToLeft)
                    }
                }
            } else {
                HafsWordGridView(
                    words: words,
                    selectedWordPosition: selectedPosition,
                    themeSpec: themeSpec,
                    language: language,
                    tajweedEnabled: tajweedEnabled && rewayah == .hafs,
                    fontScale: fontScale,
                    onWordPress: { tapped in
                        selectedPosition = tapped.position
                        onPlayWordAudio(tapped)
                    }
                )
            }
        }
    }
}
