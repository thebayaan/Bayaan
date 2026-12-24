import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// 1:1 Production `origin/develop` `VerseActionsSheetView` (`components/sheets/VerseActionsSheet.tsx`).
///
/// - Opens on **Actions Hub** (4 stacked grouped cards: `LISTEN`, `STUDY`, `EXPLORE`, `SHARE`)
///   from Mushaf long-press+drag, OR directly on **Word Study** (`initialScreen: .words`, with
///   `wordStudyOnly: true` for unnumbered Fatiha Basmala `1:0` from Reading List / Player QuranView).
/// - Hosts ALL `origin/develop` sub-screens backed 100% by Rust `VerseStudyStore`:
///   - `Translation` & `Tafseer` (edition switching, reordering & offline handling)
///   - `Theme` (Ayah Themes from Rust)
///   - `Word by Word` (Hafs grid + non-Hafs disclosure + 1-based word-only audio)
///   - `Word Study` with **BOTH internal tabs** (`'words'` & lazily-loaded `'books'` classical I'rab)
///     + cross-rewayah 8-rewayat `Readings`, `Gharib`, `Rasm`, and `Root Search` drill-in
///   - **TWO DISTINCT similarity screens:** `'similar'` (Similar Verses / `matching-ayah.db`)
///     AND `'phrases'` (Shared Phrases / `mutashabihat.db`)
///   - `Highlight` (5 pastel colors), 1-tap `Bookmark`, `Add Note`, `Copy`, and
///     `Share` via M1's `ShareCardPresenter` seam (`MILESTONE_PLANS.md` M-6).
/// - Suppresses underlying reader keyboard shortcuts (`Space`, `Shift+Space`, `←`, `→`) while open
///   and binds RTL `←` (Next Word) / `→` (Previous Word) inside Word Study `'words'` mode.
/// - Excludes unshipped RFC-018 `Community Reflections`.
public struct VerseActionsSheetView: View {
    @Environment(\.bayaanPalette) private var palette
    @Environment(\.bayaanLanguage) private var envLanguage
    @Environment(\.dismiss) private var dismiss

    public let verseKey: VerseKey
    public let tappedWordPosition: UInt16?
    public let rewayah: RewayahId
    public let mushafScript: MushafScript?
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    public let pageNumber: UInt16
    public let themeSpec: MushafReadingThemeSpec
    public let tajweedEnabled: Bool
    public let sharePresenter: any ShareCardPresenter
    public let onJumpToVerse: ((VerseKey) -> Void)?
    public let onPlaySelection: ((_ start: VerseKey, _ end: VerseKey?) -> Void)?
    public let onRepeatVerse: ((VerseKey) -> Void)?
    public let onRepeatRange: ((_ start: VerseKey, _ end: VerseKey) -> Void)?
    public let onToggleTranslationEdition: ((String) -> Void)?
    public let onReorderTranslationEdition: ((Int, Int) -> Void)?
    public let onShareVerseCard: ((VerseKey) -> Void)?

    @State private var store: VerseStudyStore
    @State private var cachedPreviewAttributed: AttributedString = AttributedString()
    @State private var cachedPreviewKey: String = ""
    @State private var cachedWordTajweedByPosition: [UInt16: [LineTajweedSpanModel]] = [:]
    @State private var cachedWordTajweedKey: String = ""

    public init(
        verseKey: VerseKey,
        tappedWordPosition: UInt16? = nil,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        pageNumber: UInt16? = nil,
        studyService: (any MushafStudyDataSource)? = nil,
        themeSpec: MushafReadingThemeSpec? = nil,
        selectedTranslationIds: [String] = ["saheeh"],
        tajweedEnabled: Bool = true,
        rewayah: RewayahId = .hafs,
        mushafScript: MushafScript? = nil,
        initialScreen: VerseActionsInitialScreen? = nil,
        wordStudyOnly: Bool = false,
        unitKeys: [String] = [],
        hafsKeys: [VerseKey] = [],
        rangeLabel: String? = nil,
        sharePresenter: (any ShareCardPresenter)? = nil,
        onJumpToVerse: ((VerseKey) -> Void)? = nil,
        onPlaySelection: ((_ start: VerseKey, _ end: VerseKey?) -> Void)? = nil,
        onRepeatVerse: ((VerseKey) -> Void)? = nil,
        onRepeatRange: ((_ start: VerseKey, _ end: VerseKey) -> Void)? = nil,
        onToggleTranslationEdition: ((String) -> Void)? = nil,
        onReorderTranslationEdition: ((Int, Int) -> Void)? = nil,
        onShareVerseCard: ((VerseKey) -> Void)? = nil
    ) {
        self.verseKey = verseKey
        self.tappedWordPosition = tappedWordPosition
        self.rewayah = rewayah
        self.mushafScript = mushafScript
        self.engine = engine
        self.player = player
        self.pageNumber = pageNumber ?? (try? engine.pageForVerse(script: .madani1421, verseKey: verseKey)) ?? 1
        self.themeSpec = themeSpec ?? .spec(for: .cream)
        self.tajweedEnabled = tajweedEnabled && rewayah == .hafs
        self.sharePresenter = sharePresenter ?? SystemTextShareCardPresenter()
        self.onJumpToVerse = onJumpToVerse
        self.onPlaySelection = onPlaySelection
        self.onRepeatVerse = onRepeatVerse
        self.onRepeatRange = onRepeatRange
        self.onToggleTranslationEdition = onToggleTranslationEdition
        self.onReorderTranslationEdition = onReorderTranslationEdition
        self.onShareVerseCard = onShareVerseCard
        self._store = State(
            initialValue: VerseStudyStore(
                initialVerseKey: verseKey,
                initialWordPosition: tappedWordPosition,
                initialSelectedTranslationIds: selectedTranslationIds,
                rewayah: rewayah,
                initialScreen: initialScreen,
                wordStudyOnly: wordStudyOnly,
                unitKeys: unitKeys,
                hafsKeys: hafsKeys,
                rangeLabel: rangeLabel,
                engine: engine,
                dataSource: studyService
            )
        )
    }

    public init(
        payload: VerseSelectionPayload,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        pageNumber: UInt16? = nil,
        studyService: (any MushafStudyDataSource)? = nil,
        themeSpec: MushafReadingThemeSpec? = nil,
        selectedTranslationIds: [String] = ["saheeh"],
        tajweedEnabled: Bool = true,
        mushafScript: MushafScript? = nil,
        sharePresenter: (any ShareCardPresenter)? = nil,
        onJumpToVerse: ((VerseKey) -> Void)? = nil,
        onPlaySelection: ((_ start: VerseKey, _ end: VerseKey?) -> Void)? = nil,
        onRepeatVerse: ((VerseKey) -> Void)? = nil,
        onRepeatRange: ((_ start: VerseKey, _ end: VerseKey) -> Void)? = nil,
        onToggleTranslationEdition: ((String) -> Void)? = nil,
        onReorderTranslationEdition: ((Int, Int) -> Void)? = nil,
        onShareVerseCard: ((VerseKey) -> Void)? = nil
    ) {
        self.init(
            verseKey: payload.verseKey,
            tappedWordPosition: payload.wordPosition,
            engine: engine,
            player: player,
            pageNumber: pageNumber,
            studyService: studyService,
            themeSpec: themeSpec,
            selectedTranslationIds: selectedTranslationIds,
            tajweedEnabled: tajweedEnabled,
            rewayah: payload.rewayah,
            mushafScript: mushafScript,
            initialScreen: payload.initialScreen,
            wordStudyOnly: payload.wordStudyOnly,
            unitKeys: payload.unitKeys,
            hafsKeys: payload.hafsKeys,
            rangeLabel: payload.rangeLabel,
            sharePresenter: sharePresenter,
            onJumpToVerse: onJumpToVerse,
            onPlaySelection: onPlaySelection,
            onRepeatVerse: onRepeatVerse,
            onRepeatRange: onRepeatRange,
            onToggleTranslationEdition: onToggleTranslationEdition,
            onReorderTranslationEdition: onReorderTranslationEdition,
            onShareVerseCard: onShareVerseCard
        )
    }

    internal var effectiveMushafScript: MushafScript {
        if let mushafScript {
            return mushafScript
        }
        if let settings = try? engine.getAppSettings() {
            if settings.updatedAtMs == 0 && settings.mushafScript == .madani1421 {
                return .madani1405
            }
            return settings.mushafScript
        }
        return .madani1405
    }

    internal var resolvedShareCardFontFilename: String {
        engine.studioFontFilenameForRewayah(
            rewayah: store.rewayah,
            script: effectiveMushafScript
        )
    }

    private var uiLanguage: LanguageCode {
        envLanguage != .en ? envLanguage : engine.currentLanguage()
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: uiLanguage, en: en, ar: ar)
    }

    /// Exact `styles/colorSchemes.ts` `textTertiary` (`#48646b` light / `#888888` dark).
    private var verseRefColor: Color {
        themeSpec.isDark ? Color(bayaanHex: "#888888") : Color(bayaanHex: "#48646b")
    }

    /// Exact `styles/colorSchemes.ts` `textSecondary` (`#052c39` light / `#B0B0B0` dark).
    private var secondaryInkColor: Color {
        themeSpec.isDark ? Color(bayaanHex: "#B0B0B0") : Color(bayaanHex: "#052c39")
    }

    private var isOnActionsHub: Bool {
        store.activeScreen == .menu && !store.wordStudyOnly
    }

    private var isWordStudySteppingActive: Bool {
        store.activeScreen == .wordStudy
            && store.wordStudyTab == .words
            && !store.wordStudyShowAll
            && !store.wbwWords.isEmpty
    }

    public var body: some View {
        BayaanActionSheetContainer(
            backgroundColor: themeSpec.background,
            textColor: themeSpec.text,
            showDragIndicator: isOnActionsHub,
            showHairlineBorder: true,
            fixedHeightFraction: isOnActionsHub ? nil : 0.85
        ) {
            VStack(spacing: 0) {
                if isOnActionsHub {
                    fourCardMenu
                        .transition(.opacity)
                } else {
                    drillInContainer
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.25), value: store.activeScreen)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("verse_actions_sheet")
        // Suppress underlying reader keyboard shortcuts while sheet is open (`VerseActionsSheet.tsx:908-918`)
        // and handle RTL ← (Next Word) / → (Prev Word) inside Word Study `'words'` tab (`WordStudyContent.tsx:341-366`).
        .onKeyPress(.leftArrow) {
            if isWordStudySteppingActive {
                _ = store.stepWord(delta: 1)
            }
            return .handled
        }
        .onKeyPress(.rightArrow) {
            if isWordStudySteppingActive {
                _ = store.stepWord(delta: -1)
            }
            return .handled
        }
        .onKeyPress(.space) {
            return .handled
        }
        .onKeyPress(.escape) {
            handleBackAction()
            return .handled
        }
        .onAppear {
            store.loadForVerse(verseKey, rewayah: rewayah)
            refreshArabicPreviewCache()
            refreshWordTajweedCache()
            syncVerseActionsKeyboardLayer()
        }
        .task(id: arabicPreviewCacheKey) {
            refreshArabicPreviewCache()
        }
        .task(id: wordTajweedCacheKey) {
            refreshWordTajweedCache()
        }
        .onChange(of: store.activeScreen) { _, _ in
            refreshArabicPreviewCache()
            refreshWordTajweedCache()
            syncVerseActionsKeyboardLayer()
        }
        .onChange(of: store.isLoading) { _, _ in
            syncVerseActionsKeyboardLayer()
        }
        .onDisappear {
            BayaanKeyCommandRegistry.shared.setVerseActionsSuppression(active: false)
            BayaanKeyCommandRegistry.shared.removeLayer(.wordStudy)
        }
    }

    private func syncVerseActionsKeyboardLayer() {
        // Layer 5 (`VerseActionsSheet.tsx:908-918`): suppress underlying reader/player shortcuts
        // (`space`, `shift-space`, `left`, `right`), leaving `left`/`right` free while Word Study is shown.
        let wordStudyShown = store.activeScreen == .wordStudy && !store.isLoading
        BayaanKeyCommandRegistry.shared.setVerseActionsSuppression(
            active: true,
            wordStudyShown: wordStudyShown
        )
        if !wordStudyShown {
            BayaanKeyCommandRegistry.shared.removeLayer(.wordStudy)
        }
    }

    // MARK: - 4 Stacked Grouped Cards Actions Hub (`origin/develop` VerseActionsSheet.tsx)

    private var fourCardMenu: some View {
        VStack(spacing: 0) {
            // Header: Centered Surah Name (`Manrope-Bold @ms(18)`) + Verse Ref (`Manrope-Medium @ms(13) textTertiary`)
            VStack(spacing: BayaanScale.ms(2)) {
                Text(store.localizedSurahTitle(language: uiLanguage))
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: uiLanguage))
                    .foregroundStyle(themeSpec.text)
                    .multilineTextAlignment(.center)
                HStack(spacing: 6) {
                    Text(ListeningFormatting.localizeDigits(store.rangeLabel, language: uiLanguage))
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: uiLanguage))
                        .foregroundStyle(verseRefColor)
                    if store.rewayah != .hafs {
                        Text("· \(BayaanPlayerStudyL10n.shortRewayah(store.rewayah, engine: engine, language: uiLanguage))")
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: uiLanguage))
                            .foregroundStyle(secondaryInkColor)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, BayaanScale.ms(4))
            .padding(.bottom, BayaanScale.ms(14))

            ViewThatFits(in: .vertical) {
                fourCardsStack
                ScrollView(showsIndicators: false) {
                    fourCardsStack
                }
                .accessibilityIdentifier("verse_actions_hub")
            }
        }
        .padding(.horizontal, BayaanScale.ms(20))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("verse_actions_hub")
    }

    private var fourCardsStack: some View {
        VStack(spacing: BayaanScale.ms(8)) {
            // Card 1: LISTEN
            groupedCard {
                menuRow(
                    label: store.isRange
                        ? tr("sheets:verseActions.playSelection", en: "Play Selection", ar: "تشغيل التحديد")
                        : tr("sheets:verseActions.playFromHere", en: "Play from Here", ar: "التشغيل من هنا"),
                    identifier: "verse_action_play",
                    iconView: {
                        BayaanIconView(.play, size: BayaanScale.ms(18), color: themeSpec.text)
                    }
                ) {
                    let start = store.selectionStartVerse
                    let end: VerseKey? = store.isRange && store.selectionEndVerse != start
                        ? store.selectionEndVerse
                        : nil
                    if let onPlaySelection {
                        onPlaySelection(start, end)
                    } else {
                        player.playVerse(start, surahName: store.localizedSurahTitle(language: uiLanguage))
                    }
                    dismiss()
                }
                cardDivider
                menuRow(
                    label: tr("sheets:verseActions.repeat", en: "Repeat", ar: "تكرار"),
                    identifier: "verse_action_repeat",
                    iconView: {
                        BayaanIconView(.repeat, size: BayaanScale.ms(24), color: themeSpec.text)
                    }
                ) {
                    let start = store.selectionStartVerse
                    let end = store.selectionEndVerse
                    if let onRepeatRange {
                        onRepeatRange(start, end)
                    } else if let onRepeatVerse {
                        onRepeatVerse(start)
                    } else if let onPlaySelection {
                        onPlaySelection(start, end != start ? end : nil)
                    } else {
                        player.playVerse(start, surahName: store.localizedSurahTitle(language: uiLanguage))
                    }
                    dismiss()
                }
            }

            // Card 2: STUDY (Annotations — flat 1-tap bookmark matching origin/develop, strictly monochrome icons)
            groupedCard {
                menuRow(
                    label: store.isBookmarked
                        ? tr("sheets:verseActions.removeBookmark", en: "Remove Bookmark", ar: "إزالة العلامة المرجعية")
                        : tr("sheets:verseActions.bookmark", en: "Bookmark", ar: "إضافة علامة مرجعية"),
                    identifier: "verse_action_bookmark",
                    iconView: {
                        BayaanSheetVectorIcon(
                            store.isBookmarked ? .featherMinusCircle : .featherBookmark,
                            size: BayaanScale.ms(18),
                            color: themeSpec.text
                        )
                    }
                ) {
                    store.toggleBookmark(pageNumber: pageNumber)
                    dismiss()
                }
                cardDivider
                menuRow(
                    label: tr("sheets:verseActions.highlight", en: "Highlight", ar: "تظليل"),
                    identifier: "verse_action_highlight",
                    iconView: {
                        BayaanIconView(.highlight, size: BayaanScale.ms(18), color: themeSpec.text)
                    },
                    trailingView: {
                        if let active = store.activeHighlight {
                            Circle()
                                .fill(activeHighlightSwatchColor(for: active.colorHex))
                                .frame(width: BayaanScale.ms(14), height: BayaanScale.ms(14))
                                .overlay(
                                    Circle().strokeBorder(
                                        themeSpec.text.opacity(themeSpec.isDark ? 0.35 : 0.28),
                                        lineWidth: 1.25
                                    )
                                )
                                .accessibilityHidden(true)
                        }
                    }
                ) {
                    store.openScreen(.highlight)
                }
                cardDivider
                menuRow(
                    label: tr("sheets:verseActions.addNote", en: "Add Note", ar: "إضافة ملاحظة"),
                    identifier: "verse_action_note",
                    iconView: {
                        BayaanSheetVectorIcon(.pageQuill, size: BayaanScale.ms(18), color: themeSpec.text)
                    }
                ) {
                    store.openScreen(.note)
                }
            }

            // Card 3: EXPLORE (Exact `origin/develop` gating — NO RFC-018 Community Reflections!)
            groupedCard {
                menuRow(
                    label: tr("sheets:verseActions.translation", en: "Translation", ar: "الترجمة"),
                    identifier: "verse_action_translation",
                    iconView: {
                        BayaanSheetVectorIcon(.mciTranslate, size: BayaanScale.ms(19), color: themeSpec.text)
                    }
                ) {
                    store.openScreen(.translation)
                }

                if !store.isRange {
                    cardDivider
                    menuRow(
                        label: tr("sheets:verseActions.tafseer", en: "Tafseer", ar: "التفسير"),
                        identifier: "verse_action_tafseer",
                        iconView: {
                            BayaanSheetVectorIcon(.stackedVolumes, size: BayaanScale.ms(18), color: themeSpec.text)
                        }
                    ) {
                        store.openScreen(.tafseer)
                    }
                    cardDivider
                    menuRow(
                        label: tr("sheets:verseActions.theme", en: "Theme", ar: "الموضوع"),
                        identifier: "verse_action_theme",
                        iconView: {
                            BayaanSheetVectorIcon(.groupedLines, size: BayaanScale.ms(18), color: themeSpec.text)
                        }
                    ) {
                        store.openScreen(.theme)
                    }
                    cardDivider
                    menuRow(
                        label: tr("sheets:verseActions.wordByWord", en: "Word by Word", ar: "كلمة بكلمة"),
                        identifier: "verse_action_wbw",
                        iconView: {
                            BayaanSheetVectorIcon(.breakdown, size: BayaanScale.ms(18), color: themeSpec.text)
                        }
                    ) {
                        store.openScreen(.wordByWord)
                    }
                }

                // Word Study (allowed for BOTH single verse AND multi-verse range; NO trailing Arabic hint)
                cardDivider
                menuRow(
                    label: tr("sheets:verseActions.wordStudy", en: "Word Study", ar: "دراسة الكلمات"),
                    identifier: "verse_action_word_study",
                    iconView: {
                        BayaanSheetVectorIcon(.mciFileTreeOutline, size: BayaanScale.ms(18), color: themeSpec.text)
                    }
                ) {
                    store.openScreen(.wordStudy, fromWbw: false)
                }

                // TWO DISTINCT similarity screens gated on single whole Hafs verse & QUL availability
                if store.hasSimilarVerses && !store.isRange {
                    cardDivider
                    menuRow(
                        label: tr("sheets:verseActions.similarVerses", en: "Similar Verses", ar: "آيات متشابهة"),
                        identifier: "verse_action_similar",
                        iconView: {
                            BayaanSheetVectorIcon(.mirrorWaves, size: BayaanScale.ms(18), color: themeSpec.text)
                        }
                    ) {
                        store.openScreen(.similarVerses)
                    }
                }

                if store.hasSharedPhrases && !store.isRange {
                    cardDivider
                    menuRow(
                        label: tr("sheets:verseActions.sharedPhrases", en: "Shared Phrases", ar: "عبارات مشتركة"),
                        identifier: "verse_action_phrases",
                        iconView: {
                            BayaanSheetVectorIcon(.chainLinks, size: BayaanScale.ms(18), color: themeSpec.text)
                        }
                    ) {
                        store.openScreen(.sharedPhrases)
                    }
                }
            }

            // Card 4: SHARE
            groupedCard {
                menuRow(
                    label: tr("common:actions.copy", en: "Copy", ar: "نسخ"),
                    identifier: "verse_action_copy",
                    iconView: {
                        BayaanIconView(.copy, size: BayaanScale.ms(18), color: themeSpec.text)
                    }
                ) {
                    store.openScreen(.copy)
                }
                cardDivider
                menuRow(
                    label: tr("common:actions.share", en: "Share", ar: "مشاركة"),
                    identifier: "verse_action_share",
                    iconView: {
                        BayaanIconView(.share, size: BayaanScale.ms(18), color: themeSpec.text)
                    }
                ) {
                    store.openScreen(.share)
                }
            }
        }
        .padding(.bottom, BayaanScale.ms(30))
    }

    // MARK: - Drill-In Sub-Screen Container (< Back Header)

    private var drillInContainer: some View {
        VStack(spacing: BayaanScale.ms(10)) {
            // Top < Back header row (`VerseActionsSheet.tsx:1018-1076`)
            HStack {
                Button {
                    handleBackAction()
                } label: {
                    HStack(spacing: BayaanScale.ms(2)) {
                        BayaanSheetVectorIcon(
                            .featherChevronLeft,
                            size: BayaanScale.ms(16),
                            color: themeSpec.text
                        )
                        Text(store.activeScreen.localizedTitle(engine: engine, language: uiLanguage))
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: uiLanguage))
                    }
                    .foregroundStyle(themeSpec.text)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .bayaanPointerHover(cornerRadius: 8)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("verse_actions_back")

                Spacer()

                if !store.wordStudyOnly && store.activeScreen != .share {
                    Text(ListeningFormatting.localizeDigits(store.rangeLabel, language: uiLanguage))
                        .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .semibold, language: uiLanguage))
                        .foregroundStyle(secondaryInkColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(themeSpec.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            .padding(.horizontal, BayaanScale.ms(20))
            .padding(.top, store.activeScreen == .share ? BayaanScale.ms(19.3) : BayaanScale.ms(16))

            if store.isLoading {
                Spacer()
                ProgressView().tint(themeSpec.text)
                Spacer()
            } else if store.activeScreen == .wordStudy {
                // Word Study manages its own ScrollView + fixed RTL Word Stepper Footer!
                WordStudyContentView(
                    store: store,
                    language: uiLanguage,
                    tajweedEnabled: tajweedEnabled,
                    themeSpec: themeSpec,
                    onPlayWordAudio: { word in
                        playWordClip(word)
                    }
                )
            } else if store.activeScreen == .share {
                // Inline 2-Theme Dynamic-Height Share Card Studio (`ShareContent.tsx` 1:1) manages its own ScrollView!
                shareVerseSubScreen
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
                        if shouldShowArabicPreviewBox {
                            arabicPreviewBox
                        }
                        drillInBody
                    }
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.bottom, BayaanScale.ms(16))
                }

                if store.activeScreen == .translation || store.activeScreen == .tafseer {
                    verseStepperFooter
                        .padding(.horizontal, BayaanScale.ms(20))
                        .padding(.bottom, BayaanScale.ms(14))
                }
            }
        }
    }

    private var shouldShowArabicPreviewBox: Bool {
        guard !store.arabicText.isEmpty else { return false }
        switch store.activeScreen {
        case .wordByWord, .wordStudy, .rootSearch, .share:
            return false
        default:
            return true
        }
    }

    @ViewBuilder
    private var drillInBody: some View {
        switch store.activeScreen {
        case .menu, .wordStudy:
            EmptyView()

        case .highlight:
            highlightSubScreen

        case .note:
            personalNoteSubScreen

        case .copy:
            copyVerseSubScreen

        case .share:
            shareVerseSubScreen

        case .translation:
            TranslationStudyView(
                translations: store.translations,
                availableEditions: store.availableTranslations,
                selectedEditionIds: store.selectedTranslationIds,
                fontScale: store.fontScale,
                themeSpec: themeSpec,
                engine: engine,
                onFontScaleChange: { store.setFontScale($0) },
                onToggleEdition: { id in
                    onToggleTranslationEdition?(id)
                    store.toggleTranslationEdition(id)
                },
                onReorderEdition: { from, to in
                    onReorderTranslationEdition?(from, to)
                    store.reorderTranslationEdition(fromIndex: from, toIndex: to)
                }
            )

        case .tafseer:
            TafseerStudyView(
                tafseer: store.tafseer,
                availableTafaseer: store.availableTafaseer,
                selectedTafseerId: store.selectedTafseerId,
                fontScale: store.fontScale,
                themeSpec: themeSpec,
                engine: engine,
                onSelectTafseer: { store.selectTafseerEdition($0) },
                onFontScaleChange: { store.setFontScale($0) }
            )

        case .theme:
            AyahThemesStudyView(
                themeInfo: store.ayahTheme,
                surahs: store.surahs,
                themeSpec: themeSpec,
                engine: engine,
                onJumpToVerse: { target in
                    jumpToRelatedVerse(target)
                }
            )

        case .wordByWord:
            WordByWordStudyView(
                verseKey: store.verseKey,
                rewayah: store.rewayah,
                words: store.wbwWords,
                wordStudy: store.wordStudy,
                language: uiLanguage,
                tajweedEnabled: tajweedEnabled,
                tajweedSpansByPosition: (tajweedEnabled && store.rewayah == .hafs && cachedWordTajweedKey == wordTajweedCacheKey)
                    ? cachedWordTajweedByPosition
                    : [:],
                fontScale: store.fontScale,
                themeSpec: themeSpec,
                initialSelectedPosition: store.selectedWordPosition,
                engine: engine,
                onPlayWordAudio: { word in
                    playWordClip(word)
                },
                onOpenWordDetail: { pos in
                    store.openScreen(.wordStudy, wordPosition: pos, fromWbw: true)
                }
            )

        case .rootSearch:
            RootSearchStudyView(
                store: store,
                themeSpec: themeSpec,
                onJumpToVerse: { target in
                    jumpToRelatedVerse(target)
                }
            )

        case .similarVerses:
            SimilarVersesStudyView(
                sourceVerseKey: store.verseKey,
                rewayah: store.rewayah,
                matches: store.similarVerseMatches,
                verseArabicPreviews: store.similarArabicPreviews,
                surahs: store.surahs,
                themeSpec: themeSpec,
                engine: engine,
                onJumpToVerse: { target in
                    jumpToRelatedVerse(target)
                }
            )

        case .sharedPhrases:
            SharedPhrasesStudyView(
                sourceVerseKey: store.verseKey,
                rewayah: store.rewayah,
                phraseTexts: store.sharedPhraseTexts,
                phraseGroups: store.sharedPhraseGroups,
                verseArabicPreviews: store.similarArabicPreviews,
                surahs: store.surahs,
                themeSpec: themeSpec,
                engine: engine,
                onResolvePreview: { target in
                    store.arabicPreview(for: target)
                },
                onJumpToVerse: { target in
                    jumpToRelatedVerse(target)
                }
            )
        }
    }

    // MARK: - Sub-Screens (Highlight, Note, Copy, Share)

    private var highlightSubScreen: some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
            Text(tr("sheets:highlight.chooseColor", en: "CHOOSE COLOR", ar: "اختر اللون"))
                .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .semibold, language: uiLanguage))
                .tracking(BayaanTypographyRegistry.safeTracking(1.2, for: uiLanguage))
                .foregroundStyle(verseRefColor)
                .padding(.leading, BayaanScale.ms(2))

            HStack(spacing: BayaanScale.ms(14)) {
                ForEach(BayaanHighlightPalette.swatches) { swatch in
                    let isSelected = store.activeHighlight?.colorHex.caseInsensitiveCompare(swatch.hex) == .orderedSame
                        || store.activeHighlight?.colorHex.caseInsensitiveCompare(swatch.key) == .orderedSame
                    Button {
                        store.setHighlightColor(swatch.hex, pageNumber: pageNumber)
                        dismiss()
                    } label: {
                        Circle()
                            .fill(swatch.swatchColor)
                            .frame(width: BayaanScale.ms(44), height: BayaanScale.ms(44))
                            .overlay(
                                Circle().strokeBorder(
                                    isSelected
                                        ? themeSpec.text.opacity(0.55)
                                        : themeSpec.text.opacity(themeSpec.isDark ? 0.18 : 0.22),
                                    lineWidth: isSelected ? 2.5 : 1.5
                                )
                            )
                            .overlay {
                                if isSelected {
                                    BayaanIconView(.check, size: BayaanScale.ms(20), color: Color(bayaanHex: "#333333"))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .bayaanPointerHover(cornerRadius: BayaanScale.ms(22))
                    .accessibilityLabel(
                        BayaanPlayerStudyL10n.highlightColorName(
                            forKey: swatch.key,
                            fallback: swatch.displayName,
                            language: uiLanguage
                        )
                    )
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    .accessibilityIdentifier("verse_highlight_swatch_\(swatch.key)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(BayaanScale.ms(16))
            .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    .strokeBorder(themeSpec.text.opacity(0.06), lineWidth: 1)
            )

            if store.activeHighlight != nil {
                Button {
                    store.clearHighlight()
                    dismiss()
                } label: {
                    HStack(spacing: BayaanScale.ms(8)) {
                        BayaanSheetVectorIcon(.featherXCircle, size: BayaanScale.ms(16), color: Color(bayaanHex: "#ff4444"))
                        Text(tr("sheets:highlight.remove", en: "Remove Highlight", ar: "إزالة التظليل"))
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: uiLanguage))
                            .foregroundStyle(Color(bayaanHex: "#ff4444"))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.vs(13))
                    .background(Color(bayaanHex: "#ff4444", alpha: 0.08), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                    .bayaanPointerHover(cornerRadius: BayaanScale.ms(12))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("verse_highlight_remove")
            }
        }
    }

    /// Matches `NoteContent.tsx:45-121` & `VerseNoteSheet.tsx`:
    /// - Default opens a fresh blank draft so users can create unlimited independent notes per verse/range (`createNew: true`).
    /// - Existing notes on the verse are listed cleanly below for optional inline editing or deletion.
    private var personalNoteSubScreen: some View {
        let canSave = !store.noteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isEditingExisting = store.activeNoteId != nil
        let noteHeading = isEditingExisting
            ? BayaanPlayerStudyL10n.sectionTitle(
                tr("sheets:note.editTitleWithoutRef", en: "Edit Note", ar: "تعديل الملاحظة"),
                language: uiLanguage
            )
            : BayaanPlayerStudyL10n.sectionTitle(
                tr("sheets:note.titleWithoutRef", en: "Note", ar: "ملاحظة"),
                language: uiLanguage
            )
        let savedNotesHeading = "\(BayaanPlayerStudyL10n.sectionTitle(tr("collection:collectionScreen.notes", en: "Notes", ar: "الملاحظات"), language: uiLanguage)) (\(ListeningFormatting.localizeDigits("\(store.verseNotes.count)", language: uiLanguage)))"

        return VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
            HStack {
                Text(noteHeading)
                    .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: uiLanguage))
                    .tracking(BayaanTypographyRegistry.safeTracking(1.2, for: uiLanguage))
                    .foregroundStyle(secondaryInkColor.opacity(0.70))

                Spacer()

                if isEditingExisting {
                    Button {
                        store.startNewNoteDraft()
                    } label: {
                        Text(tr("sheets:verseActions.addNote", en: "Add Note", ar: "إضافة ملاحظة"))
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: uiLanguage))
                            .foregroundStyle(secondaryInkColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("verse_note_add_new_button")
                }
            }

            ZStack(alignment: .topLeading) {
                if store.noteDraft.isEmpty {
                    Text(tr("sheets:note.placeholder", en: "Write your note here...", ar: "اكتب ملاحظتك هنا…"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .regular, language: uiLanguage))
                        .foregroundStyle(secondaryInkColor.opacity(0.50))
                        .padding(.horizontal, BayaanScale.ms(19))
                        .padding(.vertical, BayaanScale.ms(22))
                        .allowsHitTesting(false)
                }

                TextEditor(text: $store.noteDraft)
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .regular, language: uiLanguage))
                    .foregroundStyle(themeSpec.text)
                    .frame(minHeight: BayaanScale.vs(120))
                    .padding(BayaanScale.ms(14))
                    .scrollContentBackground(.hidden)
                    .accessibilityIdentifier("verse_note_draft_editor")
            }
            .background(
                themeSpec.card,
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
            )

            VStack(spacing: BayaanScale.vs(10)) {
                Button {
                    _ = store.saveNote(createNew: !isEditingExisting)
                    dismiss()
                } label: {
                    HStack(spacing: BayaanScale.ms(8)) {
                        BayaanSheetVectorIcon(
                            .featherSave,
                            size: BayaanScale.ms(18),
                            color: canSave ? themeSpec.text : secondaryInkColor
                        )
                        Text(
                            isEditingExisting
                                ? tr("sheets:note.update", en: "Update Note", ar: "تحديث الملاحظة")
                                : tr("sheets:note.save", en: "Save Note", ar: "حفظ الملاحظة")
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: uiLanguage))
                            .foregroundStyle(canSave ? themeSpec.text : secondaryInkColor)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.vs(12))
                    .background(
                        canSave ? themeSpec.text.opacity(0.10) : secondaryInkColor.opacity(0.20),
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    )
                    .bayaanPointerHover(cornerRadius: BayaanScale.ms(12))
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
                .accessibilityIdentifier("verse_note_save_cta")

                if let editId = store.activeNoteId {
                    Button {
                        store.deleteNote(id: editId)
                        dismiss()
                    } label: {
                        HStack(spacing: BayaanScale.ms(8)) {
                            BayaanSheetVectorIcon(
                                .featherMinusCircle,
                                size: BayaanScale.ms(18),
                                color: Color(bayaanHex: "#ff4444")
                            )
                            Text(tr("common:actions.delete", en: "Delete", ar: "حذف"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: uiLanguage))
                                .foregroundStyle(Color(bayaanHex: "#ff4444"))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, BayaanScale.vs(14))
                        .background(
                            Color(bayaanHex: "#ff4444", alpha: 0.10),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("verse_note_delete_cta")
                }
            }

            if !store.verseNotes.isEmpty {
                VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
                    Text(savedNotesHeading)
                        .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: uiLanguage))
                        .tracking(BayaanTypographyRegistry.safeTracking(1.2, for: uiLanguage))
                        .foregroundStyle(secondaryInkColor.opacity(0.70))
                        .padding(.top, BayaanScale.ms(6))

                    ForEach(store.verseNotes) { note in
                        let isSelected = store.activeNoteId == note.id
                        Button {
                            store.selectNoteForEditing(note)
                        } label: {
                            HStack(spacing: BayaanScale.ms(10)) {
                                Text(note.content)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: uiLanguage))
                                    .foregroundStyle(themeSpec.text)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                Text(
                                    isSelected
                                        ? (uiLanguage == .ar ? "قيد التعديل" : "Editing")
                                        : tr("common:actions.edit", en: "Edit", ar: "تعديل")
                                )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: uiLanguage))
                                    .foregroundStyle(secondaryInkColor)
                            }
                            .padding(.horizontal, BayaanScale.ms(12))
                            .padding(.vertical, BayaanScale.ms(10))
                            .background(
                                isSelected ? themeSpec.text.opacity(0.10) : themeSpec.text.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                            )
                            .bayaanPointerHover(cornerRadius: BayaanScale.ms(10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("verse_existing_note_\(note.id)")
                    }
                }
            }
        }
    }

    private var copyVerseSubScreen: some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
            Text(tr("sheets:copy.selectContent", en: "SELECT CONTENT", ar: "اختر المحتوى"))
                .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: uiLanguage))
                .tracking(BayaanTypographyRegistry.safeTracking(1.2, for: uiLanguage))
                .foregroundStyle(secondaryInkColor.opacity(0.70))

            groupedCard {
                ForEach(Array(CopyFormatPreset.allCases.enumerated()), id: \.element.id) { idx, preset in
                    if idx > 0 { cardDivider }
                    let previewText = store.formatForClipboard(preset: preset, language: uiLanguage)
                    Button {
                        copyToClipboard(previewText)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(preset.localizedLabel(engine: engine, language: uiLanguage))
                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: uiLanguage))
                                .foregroundStyle(themeSpec.text)
                            Text(previewText)
                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: uiLanguage))
                                .foregroundStyle(secondaryInkColor.opacity(0.78))
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, BayaanScale.ms(14))
                        .padding(.vertical, BayaanScale.ms(12))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(VerseActionRowButtonStyle(highlightColor: themeSpec.text.opacity(0.06)))
                }
            }
        }
    }

    private var shareVerseSubScreen: some View {
        let request = store.makeShareCardRequest(readingThemeId: themeSpec.id.rawValue)
        let selectedKeys: [VerseKey] = store.hafsKeys.isEmpty ? [store.verseKey] : store.hafsKeys
        let firstKey = selectedKeys.first ?? store.verseKey
        let displaySurahName = store.localizedSurahTitle(language: uiLanguage)
        let verses: [StudioVerseEntryModel] = selectedKeys.map { vk in
            // Use `verseShareText` so rewayah-accurate `is_ayah_end` rosettes (`۝`) are preserved!
            let shareText = (try? engine.verseShareText(rewayah: store.rewayah, verseKey: vk))
                ?? (try? engine.verseArabicText(rewayah: store.rewayah, verseKey: vk))
                ?? (vk == store.verseKey ? request.arabicText : "")
            let trimmed = shareText.trimmingCharacters(in: .whitespacesAndNewlines)
            let localizedKey = ListeningFormatting.localizeDigits(vk.keyString, language: uiLanguage)
            return StudioVerseEntryModel(
                surahNumber: vk.surah,
                verseKey: vk.keyString,
                text: trimmed.isEmpty ? "\(displaySurahName) (\(localizedKey))" : trimmed,
                // Pass `nil` so Rust `plan_studio_share_card_for_rewayah` applies the rewayah-accurate Basmala!
                basmallahText: nil
            )
        }
        let localizedFirstRef = ListeningFormatting.localizeDigits(
            "\(firstKey.surah):\(firstKey.ayah)",
            language: uiLanguage
        )
        let localizedRangeRef = ListeningFormatting.localizeDigits(
            store.rangeLabel,
            language: uiLanguage
        )
        let singleRef = "\(displaySurahName) \(localizedFirstRef)"
        let verseRef = "\(displaySurahName) \(localizedRangeRef)"
        let fontFilename = resolvedShareCardFontFilename
        let input = StudioShareCardInput(
            verses: verses,
            rewayah: store.rewayah,
            translation: request.translationText,
            verseRefText: verseRef,
            linkRefText: singleRef,
            anchorKey: firstKey.keyString,
            linkSurah: firstKey.surah,
            linkAyah: firstKey.ayah,
            digitalKhattFontFilename: fontFilename
        )
        return InlineShareCardStudioView(
            input: input,
            engine: engine,
            overrideIsDarkMode: themeSpec.isDark,
            onDone: {
                dismiss()
            }
        )
    }

    // MARK: - Helpers

    private func handleBackAction() {
        if !store.navigateBack() {
            dismiss()
        }
    }

    private var arabicPreviewCacheKey: String {
        "\(store.verseKey.keyString)|\(store.rewayah.rawValue)|\(tajweedEnabled)|\(themeSpec.isDark)|\(store.arabicText)"
    }

    private var wordTajweedCacheKey: String {
        "\(store.verseKey.keyString)|\(store.rewayah.rawValue)|\(tajweedEnabled)|\(themeSpec.isDark)|\(store.wbwWords.count)|\(store.activeScreen == .wordByWord)"
    }

    private func refreshArabicPreviewCache() {
        let key = arabicPreviewCacheKey
        guard cachedPreviewKey != key else { return }
        guard !store.arabicText.isEmpty else {
            cachedPreviewAttributed = AttributedString()
            cachedPreviewKey = key
            return
        }
        let showTajweed = tajweedEnabled && store.rewayah == .hafs
        let spans = showTajweed
            ? store.rustSelectionArabicTajweedSpans(darkMode: themeSpec.isDark)
            : []
        cachedPreviewAttributed = TajweedSpanRenderer.attributedString(
            text: store.arabicText,
            tajweedSpans: spans,
            defaultColor: themeSpec.text,
            isDarkMode: themeSpec.isDark,
            tajweedEnabled: showTajweed
        )
        cachedPreviewKey = key
    }

    private func refreshWordTajweedCache() {
        guard store.activeScreen == .wordByWord else { return }
        let key = wordTajweedCacheKey
        guard cachedWordTajweedKey != key else { return }
        if tajweedEnabled && store.rewayah == .hafs {
            cachedWordTajweedByPosition = store.rustWordTajweedSpansByPosition(darkMode: themeSpec.isDark)
        } else {
            cachedWordTajweedByPosition = [:]
        }
        cachedWordTajweedKey = key
    }

    /// Borderless `Color(text).alpha(0.04)` preview box (`VerseNoteSheet.tsx:385-390`).
    /// Renders pre-computed Tajweed `AttributedString` from `@State` so typing in the Note `TextEditor`
    /// never triggers synchronous Rust FFI or attributed-string rebuilds per keystroke.
    private var arabicPreviewBox: some View {
        let previewText: Text = {
            if cachedPreviewKey == arabicPreviewCacheKey {
                return Text(cachedPreviewAttributed)
            }
            return Text(store.arabicText).foregroundColor(themeSpec.text)
        }()
        return previewText
            .font(MushafFontLoader.shared.arabicReadingFont(size: 21))
            .lineSpacing(8)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(BayaanScale.ms(16))
            .background(
                themeSpec.text.opacity(0.04),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
            )
            .environment(\.layoutDirection, .rightToLeft)
    }

    private var verseStepperFooter: some View {
        HStack {
            Button {
                _ = store.stepToAdjacentVerse(delta: -1)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: BayaanScale.ms(12), weight: .semibold))
                    Text(tr("reader:playerBar.previousAyah", en: "Previous ayah", ar: "الآية السابقة"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: uiLanguage))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .bayaanPointerHover(cornerRadius: 8)
            }
            .disabled(VerseStudyStore.adjacentVerseKey(current: store.verseKey, delta: -1) == nil)

            Spacer()

            Text(ListeningFormatting.localizeDigits(store.verseKey.keyString, language: uiLanguage))
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: uiLanguage))
                .foregroundStyle(secondaryInkColor)

            Spacer()

            Button {
                _ = store.stepToAdjacentVerse(delta: 1)
            } label: {
                HStack(spacing: 4) {
                    Text(tr("reader:playerBar.nextAyah", en: "Next ayah", ar: "الآية التالية"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: uiLanguage))
                    Image(systemName: "chevron.forward")
                        .font(.system(size: BayaanScale.ms(12), weight: .semibold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .bayaanPointerHover(cornerRadius: 8)
            }
            .disabled(VerseStudyStore.adjacentVerseKey(current: store.verseKey, delta: 1) == nil)
        }
        .tint(themeSpec.text)
    }

    private func groupedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        BayaanSheetGroupedCard(
            textColor: themeSpec.text,
            cornerRadius: BayaanScale.ms(12),
            content: content
        )
    }

    private var cardDivider: some View {
        BayaanSheetCardDivider(
            textColor: themeSpec.text,
            horizontalInset: BayaanScale.ms(14)
        )
    }

    private func activeHighlightSwatchColor(for colorHex: String) -> Color {
        let cleaned = colorHex.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = BayaanHighlightPalette.swatches.first(where: {
            $0.hex.caseInsensitiveCompare(cleaned) == .orderedSame
                || $0.key.caseInsensitiveCompare(cleaned) == .orderedSame
        }) {
            return match.swatchColor
        }
        return Color(hexString: cleaned) ?? BayaanHighlightPalette.swatches[0].swatchColor
    }

    private func menuRow<IconView: View>(
        label: String,
        identifier: String? = nil,
        @ViewBuilder iconView: () -> IconView,
        action: @escaping () -> Void
    ) -> some View {
        menuRow(
            label: label,
            identifier: identifier,
            iconView: iconView,
            trailingView: { EmptyView() },
            action: action
        )
    }

    private func menuRow<IconView: View, TrailingView: View>(
        label: String,
        identifier: String? = nil,
        @ViewBuilder iconView: () -> IconView,
        @ViewBuilder trailingView: () -> TrailingView,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: BayaanScale.ms(10)) {
                iconView()
                Text(label)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: uiLanguage))
                    .foregroundStyle(themeSpec.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                trailingView()
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(11))
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(VerseActionRowButtonStyle(highlightColor: themeSpec.text.opacity(0.06)))
        .accessibilityIdentifier(identifier ?? label)
    }

    private func playWordClip(_ word: WbwWord) {
        // Strictly uses Rust 1-based word-only URL (`https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3`)
        // played through the isolated `.word` channel so active `.mushaf` recitation queue is never clobbered.
        let url = store.wbwAudioUrl(for: word)
        guard !url.isEmpty else { return }
        WordPronunciationPlayer.shared.playWord(
            verseKey: word.verseKey,
            position: word.position,
            url: url,
            engine: engine
        )
    }

    private func jumpToRelatedVerse(_ target: VerseKey) {
        if let onJumpToVerse {
            dismiss()
            onJumpToVerse(target)
        } else {
            store.loadForVerse(target, rewayah: store.rewayah)
            store.openScreen(.menu)
        }
    }

    private func copyToClipboard(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

private struct VerseActionRowButtonStyle: ButtonStyle {
    let highlightColor: Color
    @State private var isHovered: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                configuration.isPressed
                    ? highlightColor
                    : (isHovered ? highlightColor.opacity(0.67) : Color.clear)
            )
            .onHover { hovering in
                isHovered = hovering
            }
    }
}
