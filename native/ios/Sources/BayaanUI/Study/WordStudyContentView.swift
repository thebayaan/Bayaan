import BayaanCoreModels
import SwiftUI

// MARK: - Complete `origin/develop` Word Study View (`WordStudyContent.tsx` 1:1)

/// Complete `origin/develop` Word Study (`دراسة الكلمات`) experience:
/// - **BOTH internal tabs**: `'words'` (Words) AND `'books'` (I'rab Books, lazily loaded on first open)
/// - Multi-verse selection chips when studying a dragged range
/// - Interactive `HafsWordGridView` (`selectOnTap = true`) + `"Whole Verse"` / `"Single Word"` toggle
/// - Complete `WordCard`:
///   - Header calligraphy (Tajweed Hafs-only) + Hafs chip for non-Hafs + transliteration (Hafs-only) & meaning + 1-based word audio Play pill
///   - **Readings Section**: how all 8 bundled rewayat read the word, drawn for every word (from Rust `WordReadingSlotModel`, marking Current, diff bar `rgba(255,107,53,0.30)`, Silah `#8A4FFF`)
///   - **Collapsible I'rab** + Agreed badge
///   - **Collapsible Morphology** (tappable Root chip -> Root Search, Lemma, expandable Show more)
///   - **Inline Gharib al-Quran** (Arabic lexicon for focused word + classical source attribution)
///   - **Inline Rasm al-Uthmani** (Mushaf vs standard orthography for focused word + explanation)
/// - **Fixed RTL Word Stepper Footer** (`Next` on physical Left, `Prev` on physical Right, VoiceOver announcements).
public struct WordStudyContentView: View {
    @Bindable public var store: VerseStudyStore
    public let language: LanguageCode
    public let tajweedEnabled: Bool
    public let themeSpec: MushafReadingThemeSpec
    public let onPlayWordAudio: (WbwWord) -> Void

    @State var irabExpanded: Bool = true
    @State var morphExpanded: Bool = true
    @State var morphShowMore: Bool = false
    @State var expandedGharibIds: Set<String> = []
    @State var expandedPassageKeys: Set<String> = []
    @State var readingsAttempt: Int = 0
    @State var bookGroupsCache = IrabBookGroupsCache()
    @State var cardTop = WordCardTop()
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    public init(
        store: VerseStudyStore,
        language: LanguageCode,
        tajweedEnabled: Bool,
        themeSpec: MushafReadingThemeSpec,
        onPlayWordAudio: @escaping (WbwWord) -> Void
    ) {
        self.store = store
        self.language = language
        self.tajweedEnabled = tajweedEnabled
        self.themeSpec = themeSpec
        self.onPlayWordAudio = onPlayWordAudio
    }

    var activeWords: [WbwWord] {
        store.wbwWords
    }

    var activeIrabWords: [IrabWordModel] {
        store.wordStudyWordsTab?.irabWords ?? store.wordStudy?.irabWords ?? []
    }

    var irabLoadFailed: Bool {
        store.wordStudyWordsTab?.irabLoadFailed == true
    }

    /// The i'rab failed to load, with Try again (`WordStudyContent.tsx`, `irab.loadFailed`).
    func irabLoadFailure(onRetry: @escaping () -> Void) -> StudyLoadFailedView {
        StudyLoadFailedView(
            message: tr("sheets:irab.loadFailed", en: "Couldn't load the i'rab.", ar: "تعذّر تحميل الإعراب."),
            themeSpec: themeSpec,
            engine: store.engine,
            language: language,
            onRetry: onRetry
        )
    }

    var activeGharibEntries: [GharibEntryModel] {
        store.wordStudyWordsTab?.gharibEntries ?? store.wordStudy?.gharibEntries ?? []
    }

    var activeRasmNotes: [RasmNoteModel] {
        (store.wordStudyWordsTab?.rasmNotes ?? store.wordStudy?.rasmNotes ?? []).filter { $0.basis.isShown }
    }

    var orderedPositions: [UInt16] {
        let positions = store.orderedWordPositions
        return positions.isEmpty ? [1] : positions
    }

    var currentPosition: UInt16 {
        store.selectedWordPosition ?? orderedPositions.first ?? 1
    }

    var annotatedPositions: Set<UInt16> {
        var set = Set<UInt16>()
        activeGharibEntries.forEach { if let f = $0.wordFrom { set.insert(f) } }
        activeRasmNotes.forEach { set.insert($0.wordFrom) }
        return set
    }

    var effectiveTajweed: Bool {
        tajweedEnabled && store.rewayah == .hafs
    }

    func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: store.engine, language: language, en: en, ar: ar)
    }

    func localizedVerseRef(_ rawKey: String) -> String {
        let digits = ListeningFormatting.localizeDigits(rawKey, language: language)
        return WordStudyTextFormatter.hafsVerseLabel(digits, rewayah: store.rewayah, engine: store.engine, language: language)
    }

    var verseCaption: String {
        localizedVerseRef(store.verseKey.keyString)
    }

    var readingAids: ReadingAidsSettingsModel {
        WordReadingAids.of(language, engine: store.engine)
    }

    // MARK: - Words quoted in i'rab and morphology lines

    /// The line with its quoted words of the selection as links, which `wordLinkAction` opens.
    func linkedText(_ text: String) -> AttributedString {
        let shownVerse = store.verseKey
        let positions = orderedPositions
        let selection = store.hafsKeys
        return WordStudyTextFormatter.resolveWordRefs(
            text,
            verseKey: shownVerse,
            verseWords: activeWords,
            engine: store.engine,
            language: language,
            rewayah: store.rewayah,
            linkColor: themeSpec.accent,
            canOpen: { $0.canOpen(shownVerse: shownVerse, positions: positions, selection: selection) }
        )
    }

    private func openWord(_ ref: StudyWordRef) {
        if ref.verseKey != store.verseKey {
            store.selectStudyVerse(ref.verseKey)
        }
        store.selectWord(position: ref.position)
    }

    private var wordLinkAction: OpenURLAction {
        OpenURLAction { url in
            guard let ref = StudyWordRef(url: url) else { return .systemAction }
            openWord(ref)
            return .handled
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            cardRevealing(contentScroll)

            // Fixed RTL Word Stepper Footer (`WordStudyContent.tsx:612-639`)
            if store.wordStudyTab == .words && !store.wordStudyShowAll && !activeWords.isEmpty {
                rtlWordStepperFooter
            }
        }
        .environment(\.openURL, wordLinkAction)
        .onAppear {
            syncWordStudyKeyboardLayer()
        }
        .onChange(of: store.wordStudyTab) { _, _ in
            leaveWordAudio()
            syncWordStudyKeyboardLayer()
        }
        .onChange(of: store.wordStudyShowAll) { _, _ in
            leaveWordAudio()
            syncWordStudyKeyboardLayer()
        }
        .onChange(of: store.selectedWordPosition) { _, _ in
            leaveWordAudio()
            syncWordStudyKeyboardLayer()
        }
        .onChange(of: store.wbwWords.count) { _, _ in
            syncWordStudyKeyboardLayer()
        }
        .onChange(of: store.verseKey) { _, _ in
            leaveWordAudio()
            syncWordStudyKeyboardLayer()
        }
        .onDisappear {
            leaveWordAudio()
            BayaanKeyCommandRegistry.shared.removeLayer(.wordStudy)
        }
    }

    private var contentScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
                // Internal tabs: 'words' vs 'books' (exact `WordStudyContent.tsx:599-609`)
                HStack(spacing: BayaanScale.ms(4)) {
                    ForEach(WordStudyInternalTab.allCases) { tab in
                        let selected = store.wordStudyTab == tab
                        Button {
                            store.selectWordStudyTab(tab)
                        } label: {
                            Text(tab.localizedTitle(engine: store.engine, language: language))
                                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                                .foregroundStyle(selected ? themeSpec.text : themeSpec.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, BayaanScale.ms(8))
                                .background(
                                    selected ? themeSpec.text.opacity(0.14) : .clear,
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                                )
                                .bayaanPointerHover(cornerRadius: BayaanScale.ms(8))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("word_study_tab_\(tab == .words ? "words" : "books")")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(3)
                .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                        .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                )

                if store.wordStudyTab == .words {
                    wordsTabContent
                } else {
                    booksTabContent
                }
            }
            .padding(.horizontal, BayaanScale.ms(20))
            .padding(.bottom, BayaanScale.ms(16))
        }
    }

    /// A word's clip stops when its card is left.
    private func leaveWordAudio() {
        WordPronunciationPlayer.shared.leaveWord(engine: store.engine)
    }

    /// Tajweed of the grid's words as they are drawn.
    func gridTajweedSpans(_ mushafTexts: [UInt16: String]) -> [UInt16: [LineTajweedSpanModel]] {
        guard effectiveTajweed else { return [:] }
        var spans: [UInt16: [LineTajweedSpanModel]] = [:]
        for word in activeWords {
            spans[word.position] = store.rustWordTajweedSpans(
                forText: mushafTexts[word.position] ?? word.textUthmani,
                verseKey: word.verseKey,
                wordPosition: word.position,
                darkMode: themeSpec.isDark
            )
        }
        return spans
    }

    var arabicStyle: StudyArabicStyle {
        StudyArabicStyle(engine: store.engine)
    }

    func divineNamePositions(_ style: StudyArabicStyle, in words: [WbwWord]) -> Set<UInt16> {
        style.divineNamePositions(in: words, source: store.dataSource as? any VerseTextAllahNameSource)
    }

    private func syncWordStudyKeyboardLayer() {
        // Layer 6 (`WordStudyContent.tsx:341-366`): bind RTL ← (Next Word) / → (Previous Word).
        // Keep layer installed with `enabled: false` on Books tab or Whole Verse mode so arrow keys
        // remain captured and never leak through to underlying Mushaf page turns or FullPlayer seek.
        let isStepperActive = store.wordStudyTab == .words
            && !store.wordStudyShowAll
            && !activeWords.isEmpty
        let step = store.wordStepPosition
        let canNext = isStepperActive && step.canNext
        let canPrevious = isStepperActive && step.canPrevious
        BayaanKeyCommandRegistry.shared.setWordStudyLayer(
            active: true,
            canNext: canNext,
            canPrevious: canPrevious
        ) { delta in
            if let steppedWord = store.stepWord(delta: delta) {
                let after = store.wordStepPosition
                announceWordStep(steppedWord, index: after.number, total: after.total)
            }
            syncWordStudyKeyboardLayer()
        }
    }
}
