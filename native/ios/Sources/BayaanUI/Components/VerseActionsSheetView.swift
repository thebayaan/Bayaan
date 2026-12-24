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
    @Environment(\.bayaanTheme) private var theme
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
    /// The active translations after the Translations & Tafaseer page closes.
    public let onTranslationsChanged: (([String]) -> Void)?
    /// Opens a root result on its matched words (Hafs verse, 1-based word positions).
    public let onOpenVerseWords: ((VerseKey, [UInt32]) -> Void)?

    @State private var store: VerseStudyStore
    /// The reader's mushaf font for the verse preview; read once, because it asks the engine.
    @State private var previewRenderer: MushafRenderer = .dkV1
    /// The reader's divine-name colour; `nil` when the highlight is off.
    @State private var divineNameStyle: AllahNameHighlightPalette?
    @State private var contentSettings: AppSettingsStore?
    @State private var showsContentSettings = false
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
        onShareVerseCard: ((VerseKey) -> Void)? = nil,
        onTranslationsChanged: (([String]) -> Void)? = nil,
        onOpenVerseWords: ((VerseKey, [UInt32]) -> Void)? = nil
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
        self.onTranslationsChanged = onTranslationsChanged
        self.onOpenVerseWords = onOpenVerseWords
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
        onShareVerseCard: ((VerseKey) -> Void)? = nil,
        onTranslationsChanged: (([String]) -> Void)? = nil,
        onOpenVerseWords: ((VerseKey, [UInt32]) -> Void)? = nil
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
            onShareVerseCard: onShareVerseCard,
            onTranslationsChanged: onTranslationsChanged,
            onOpenVerseWords: onOpenVerseWords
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

    /// Page saved with a mark. `pageNumber` belongs to the verse the sheet was opened on.
    private var selectionPageNumber: UInt16 {
        guard store.verseKey != verseKey else { return pageNumber }
        return (try? engine.pageForVerse(script: .madani1421, verseKey: store.verseKey)) ?? pageNumber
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
        sheetContent
            .sheet(isPresented: $showsContentSettings, onDismiss: { applyContentSettings() }) {
                contentSettingsPage
            }
    }

    private var sheetContent: some View {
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
            stepWordFromKey(delta: 1)
        }
        .onKeyPress(.rightArrow) {
            stepWordFromKey(delta: -1)
        }
        .onKeyPress(.escape) {
            handleBackAction()
            return .handled
        }
        .onAppear {
            previewRenderer = MushafRenderer.from(script: effectiveMushafScript)
            divineNameStyle = savedDivineNameStyle
            store.loadForVerse()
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

    /// The sheet takes the arrows only for Word Study's stepper. A handled press never reaches text input,
    /// so elsewhere (the note editor) they are ignored, as Space is everywhere; the registry layers keep
    /// these keys from the reader and player behind the sheet.
    private func stepWordFromKey(delta: Int) -> KeyPress.Result {
        guard isWordStudySteppingActive else { return .ignored }
        _ = store.stepWord(delta: delta)
        return .handled
    }

    // MARK: - Translations & Tafaseer Page

    private var showsPagerScreen: Bool {
        store.activeScreen == .translation || store.activeScreen == .tafseer
    }

    /// `nil` where nothing can be downloaded.
    private var openContentSettingsAction: (() -> Void)? {
        guard player.downloadExecutor != nil else { return nil }
        return { openContentSettings() }
    }

    private func openContentSettings() {
        #if os(iOS)
        BayaanHaptics.impact(.light)
        #endif
        contentSettings = AppSettingsStore(engine: engine)
        showsContentSettings = true
    }

    private func applyContentSettings() {
        contentSettings = nil
        store.reloadContentEditions()
        onTranslationsChanged?(store.selectedTranslationIds)
    }

    @ViewBuilder
    private var contentSettingsPage: some View {
        if let contentSettings, let downloadExecutor = player.downloadExecutor {
            TranslationsSettingsView(
                settingsStore: contentSettings,
                downloadExecutor: downloadExecutor,
                onClose: { showsContentSettings = false }
            )
            .environment(\.bayaanTheme, theme)
            .environment(\.bayaanPalette, palette)
            .environment(\.bayaanLanguage, uiLanguage)
            .environment(\.layoutDirection, uiLanguage.isRTL ? .rightToLeft : .leftToRight)
            #if os(macOS)
            .frame(minWidth: 480, minHeight: 560)
            #endif
        }
    }

    private func contentSettingsButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            BayaanIconView(.settings, size: BayaanScale.ms(16), color: themeSpec.text.opacity(0.5))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The 44 pt target must not make the header row taller.
        .padding(.vertical, -10)
        .padding(.trailing, -14)
        .accessibilityLabel(
            tr(
                "sheets:verseActions.contentSettings",
                en: "Translation and tafseer settings",
                ar: "إعدادات الترجمة والتفسير"
            )
        )
        .accessibilityIdentifier("verse_content_settings")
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
                    store.toggleBookmark(pageNumber: selectionPageNumber)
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
                    copyAndClose()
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
                    Text(ListeningFormatting.localizeDigits(store.shownLabel, language: uiLanguage))
                        .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .semibold, language: uiLanguage))
                        .foregroundStyle(secondaryInkColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(themeSpec.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                if showsPagerScreen, let openContentSettingsAction {
                    contentSettingsButton(action: openContentSettingsAction)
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
                        if showsPagerScreen {
                            dividedVerseNotes
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.bottom, BayaanScale.ms(16))
                }
                // A turned page starts at its top.
                .id(store.pagerPage?.label)

                if showsPagerScreen {
                    verseStepperFooter
                        .padding(.horizontal, BayaanScale.ms(20))
                        .padding(.bottom, BayaanScale.ms(14))
                }
            }
        }
    }

    private var shouldShowArabicPreviewBox: Bool {
        guard !store.shownArabicText.isEmpty else { return false }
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

        case .share:
            shareVerseSubScreen

        case .translation:
            TranslationStudyView(
                translations: store.shownTranslations,
                availableEditions: store.availableTranslations,
                selectedEditionIds: store.selectedTranslationIds,
                otherTranslations: store.shownOtherTranslations,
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
                onFontScaleChange: { store.setFontScale($0) },
                onOpenSettings: openContentSettingsAction
            )

        case .theme:
            AyahThemesStudyView(
                themeInfo: store.ayahTheme,
                rewayah: store.rewayah,
                surahs: store.surahs,
                themeSpec: themeSpec,
                engine: engine,
                onJumpToVerse: { target in
                    jumpToRelatedVerse(target)
                }
            )

        case .wordByWord:
            wordByWordSubScreen

        case .rootSearch:
            RootSearchStudyView(
                store: store,
                searchState: store.rootSearchState,
                themeSpec: themeSpec,
                onJumpToVerse: { target in
                    jumpToRelatedVerse(target)
                },
                onOpenHit: { target, positions in
                    openRootResult(target, positions: positions)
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

    // MARK: - Sub-Screens (Word by Word, Highlight, Note, Share)

    /// One verse that spans several Hafs verses shows the words of each of them.
    @ViewBuilder
    private var wordByWordSubScreen: some View {
        if store.wordByWordParts.isEmpty {
            wordByWordGrid(
                verseKey: store.verseKey,
                words: store.verseWbwWords,
                wordStudy: store.wordStudy,
                selected: store.selectedWordPosition
            )
        } else {
            ForEach(store.wordByWordParts) { part in
                wordByWordGrid(
                    verseKey: part.verseKey,
                    words: part.words,
                    wordStudy: part.wordStudy,
                    selected: part.verseKey == store.verseKey ? store.selectedWordPosition : nil
                )
            }
        }
    }

    private func wordByWordGrid(
        verseKey key: VerseKey,
        words: [WbwWord],
        wordStudy: WordStudyBundleModel?,
        selected: UInt16?
    ) -> some View {
        let showsTajweed = tajweedEnabled && store.rewayah == .hafs && cachedWordTajweedKey == wordTajweedCacheKey
        return WordByWordStudyView(
            verseKey: key,
            rewayah: store.rewayah,
            words: words,
            wordStudy: wordStudy,
            language: uiLanguage,
            tajweedEnabled: tajweedEnabled,
            tajweedSpansByPosition: showsTajweed ? cachedWordTajweedByPosition : [:],
            fontScale: store.fontScale,
            themeSpec: themeSpec,
            initialSelectedPosition: selected,
            engine: engine,
            dataSource: store.dataSource,
            onPlayWordAudio: { word in
                playWordClip(word)
            },
            onOpenWordDetail: { position in
                store.openWordStudy(fromWordByWord: position, of: key)
            }
        )
    }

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
                        store.setHighlightColor(swatch.hex, pageNumber: selectionPageNumber)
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
                    if store.saveNote(createNew: !isEditingExisting) != nil {
                        dismiss()
                    }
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

    private var shareVerseSubScreen: some View {
        let input = store.makeStudioShareCardInput(
            language: uiLanguage,
            digitalKhattFontFilename: resolvedShareCardFontFilename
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
        let divineName = divineNameStyle?.rawValue ?? ""
        return "\(store.shownLabel)|\(store.rewayah.rawValue)|\(tajweedEnabled)|\(themeSpec.isDark)|\(divineName)|\(store.shownArabicText)"
    }

    private var savedDivineNameStyle: AllahNameHighlightPalette? {
        guard let style = (try? engine.getAppSettings())?.allahNameHighlightColor else { return nil }
        return AllahNameHighlightPalette(rawValue: style.rawValue)
    }

    private var wordTajweedCacheKey: String {
        "\(store.verseKey.keyString)|\(store.rewayah.rawValue)|\(tajweedEnabled)|\(themeSpec.isDark)|\(store.verseWbwWords.count)|\(store.activeScreen == .wordByWord)"
    }

    private func refreshArabicPreviewCache() {
        let key = arabicPreviewCacheKey
        guard cachedPreviewKey != key else { return }
        guard !store.shownArabicText.isEmpty else {
            cachedPreviewAttributed = AttributedString()
            cachedPreviewKey = key
            return
        }
        let showTajweed = tajweedEnabled && store.rewayah == .hafs
        let spans = showTajweed
            ? store.rustSelectionArabicTajweedSpans(darkMode: themeSpec.isDark)
            : []
        let divineNames = divineNameStyle.map { _ in store.shownAllahNameSpans() } ?? []
        cachedPreviewAttributed = TajweedSpanRenderer.attributedString(
            text: store.shownArabicText,
            tajweedSpans: spans,
            allahNameSpans: divineNames,
            defaultColor: themeSpec.text,
            isDarkMode: themeSpec.isDark,
            tajweedEnabled: showTajweed,
            highlightDivineNames: !divineNames.isEmpty,
            divineNameColor: (divineNameStyle ?? .gold).color(isDark: themeSpec.isDark)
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
            return Text(store.shownArabicText).foregroundColor(themeSpec.text)
        }()
        // The text comes from the mushaf's word database, so it needs the font that has all its marks.
        let previewFont = MushafFontLoader.shared.digitalKhattReadingFont(
            for: previewRenderer,
            rewayah: store.rewayah,
            size: 21
        )
        return previewText
            .font(previewFont)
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

    /// Notes under a translation or tafsir of a Hafs verse that the rewayah divides.
    private var dividedVerseNotes: some View {
        ForEach(store.pagerNotes(language: uiLanguage), id: \.self) { note in
            Text(note)
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: uiLanguage))
                .foregroundStyle(verseRefColor)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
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
            .disabled(store.pagerPage?.hasPrevious != true)

            Spacer()

            Text(ListeningFormatting.localizeDigits(store.shownLabel, language: uiLanguage))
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
            .disabled(store.pagerPage?.hasNext != true)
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

    private func openRootResult(_ target: VerseKey, positions: [UInt32]) {
        guard let onOpenVerseWords else {
            jumpToRelatedVerse(target)
            return
        }
        dismiss()
        onOpenVerseWords(target, positions)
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

    /// Copy puts the verses, their translation and the reference on the clipboard and closes the sheet.
    private func copyAndClose() {
        #if os(iOS)
        BayaanHaptics.impact(.light)
        #endif
        copyToClipboard(store.formatForClipboard(preset: .bothWithCitation, language: uiLanguage))
        dismiss()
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
