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
    @Environment(\.bayaanCatalogRevision) private var catalogRevision
    @State var viewActions = BayaanViewActions()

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

    @State var store: VerseStudyStore
    /// Puts the cursor in the note, which raises the keyboard (`autoFocus`).
    @FocusState var isNoteFocused: Bool
    /// The reader's mushaf font for the verse preview; read once, because it asks the engine.
    @State var previewRenderer: MushafRenderer = .dkV1
    /// The reader's divine-name colour; `nil` when the highlight is off.
    @State private var divineNameStyle: AllahNameHighlightPalette?
    @State private var contentSettings: AppSettingsStore?
    @State private var showsContentSettings = false
    @State private var cachedPreviewAttributed: AttributedString = AttributedString()
    @State private var cachedPreviewKey: String = ""
    @State var cachedWordTajweedByPosition: [UInt16: [LineTajweedSpanModel]] = [:]
    @State var cachedWordTajweedKey: String = ""

    public init(
        verseKey: VerseKey,
        tappedWordPosition: UInt16? = nil,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        pageNumber: UInt16? = nil,
        studyService: (any MushafStudyDataSource)? = nil,
        themeSpec: MushafReadingThemeSpec? = nil,
        selectedTranslationIds: [String] = [BayaanTranslationDefaults.editionId],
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
        self.themeSpec = (themeSpec ?? .spec(for: .cream)).chrome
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
        selectedTranslationIds: [String] = [BayaanTranslationDefaults.editionId],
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
    var selectionPageNumber: UInt16 {
        guard store.verseKey != verseKey else { return pageNumber }
        return (try? engine.pageForVerse(script: .madani1421, verseKey: store.verseKey)) ?? pageNumber
    }

    var uiLanguage: LanguageCode {
        envLanguage != .en ? envLanguage : engine.currentLanguage()
    }

    func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: uiLanguage, en: en, ar: ar)
    }

    var verseRefColor: Color { themeSpec.textTertiary }

    /// Exact `styles/colorSchemes.ts` `textSecondary` (`#052c39` light / `#B0B0B0` dark).
    var secondaryInkColor: Color {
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

    func dismiss() {
        viewActions.dismiss()
    }

    public var body: some View {
        let _ = { if #available(iOS 17.1, *) { Self._logChanges() } }()
        viewBody.readsViewActions(into: viewActions)
    }

    @ViewBuilder private var viewBody: some View {
        sheetContent
            .unlessExperiment("nested") { view in
                if BayaanExperiment.has("leaf") {
                    view.bayaanNestedSheet(isPresented: $showsContentSettings, onDismiss: { applyContentSettings() }) {
                        contentSettingsPage
                    }
                } else {
                    view.sheet(isPresented: $showsContentSettings, onDismiss: { applyContentSettings() }) {
                        contentSettingsPage
                    }
                }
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
        .onChange(of: catalogRevision) { _, _ in
            store.reloadContentEditions()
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

    var showsPagerScreen: Bool {
        store.activeScreen == .translation || store.activeScreen == .tafseer
    }

    /// `nil` where nothing can be downloaded.
    var openContentSettingsAction: (() -> Void)? {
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

    func contentSettingsButton(action: @escaping () -> Void) -> some View {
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

    // MARK: - Helpers

    func handleBackAction() {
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

    var wordTajweedCacheKey: String {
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
    var arabicPreviewBox: some View {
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
}
