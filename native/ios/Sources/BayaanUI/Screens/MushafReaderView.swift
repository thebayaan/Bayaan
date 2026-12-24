import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// In-place deep-link navigation target delivered to the single mounted `MushafReaderView`
/// instance (`M9-M4`: honors `rewayahHint`, `anchor`, and `focusWord` without dismissing Mushaf).
public struct MushafDeepLinkTarget: Equatable, Sendable {
    public let id: UUID
    public let page: UInt16?
    public let verseKey: VerseKey?
    public let anchor: String?
    public let focusWord: UInt16?
    public let rewayahHint: RewayahId?
    /// Words of `verseKey` a search matched (1-based Hafs positions); they flash with the verse.
    public let flashWords: [UInt16]
    /// The surah asked for by name, when the target flashes no verse of it.
    public let surahId: UInt16?

    public init(
        id: UUID = UUID(),
        page: UInt16? = nil,
        verseKey: VerseKey? = nil,
        anchor: String? = nil,
        focusWord: UInt16? = nil,
        rewayahHint: RewayahId? = nil,
        flashWords: [UInt16] = [],
        surahId: UInt16? = nil
    ) {
        self.id = id
        self.page = page
        self.verseKey = verseKey
        self.anchor = anchor
        self.focusWord = focusWord
        self.rewayahHint = rewayahHint
        self.flashWords = flashWords
        self.surahId = surahId
    }
}

/// Complete 3-Mode Production Bayaan Mushaf Reader View backed 100% by Rust `BayaanEngineProtocol`
/// & `MushafStudyDataSource`:
///
/// 1. **Classic Page Mushaf (604p):** All 4 `origin/develop` renderers (`dk_v1`, `dk_v2`, `dk_indopak`
///    strictly Hafs-only gated, `qcf_v2` off-main-thread 120 Hz COLR/CPAL with non-Hafs DK fallback)
///    wrapped in `MushafPageFrameView` (Book `PageEdgeDecoration` / Fullscreen, phone portrait & landscape).
/// 2. **iPad Dual-Page Spread:** `MushafSpreadView` (`[ Even Left | 12pt spine gutter | Odd Right ]`).
/// 3. **Reading List / Verse-by-Verse Mode:** `VerseByVerseView` with unnumbered Fatiha Basmala `1:0`
///    handling, word-tap Word Study opening, parallel multi-translations, and inline WBW.
///
/// Enforces exact `origin/develop` gestures, 3-state `MushafToolbarView`, floating toasts,
/// VoiceOver recitation mark announcements, and native iPad `AmbientPopover` (380pt) &
/// `ReadingSettingsPopover` (400pt × 70% height).
public struct MushafReaderView: View {
    @Environment(\.bayaanTheme) private var bayaanTheme
    @Environment(\.bayaanPalette) private var palette
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.bayaanCatalogRevision) private var catalogRevision

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    public let studyService: (any MushafStudyDataSource)?
    public let hifzController: IosRecitationController?
    public let ambientMixer: AmbientSoundsMixer
    @Binding public var currentPage: UInt16
    @Binding public var script: MushafScript
    @Binding public var rewayah: RewayahId
    @Binding public var themeMode: BayaanThemeMode
    public let initialReadingThemeId: ReadingThemeId?
    public let initialTajweedEnabled: Bool?
    public let initialReadingMode: MushafReadingMode?
    public let initialHighlightVerse: VerseKey?
    public let initialFocusWord: UInt16?
    public let deepLinkTarget: MushafDeepLinkTarget?
    public let isFullPlayerPresented: Bool
    public let onReadingModeChanged: ((MushafReadingMode) -> Void)?
    public let onNavigateBack: (() -> Void)?
    public let onShareVerseCard: ((VerseKey) -> Void)?
    public let onSyncReadingTheme: ((BayaanReadingTheme) -> Void)?
    /// The surah the header names on the shown page, for Continue Reading.
    public let onShownSurahChange: ((_ page: UInt16, _ surahId: UInt16) -> Void)?

    @State private var store: MushafReaderStore
    @State private var recitationAnnouncer = RecitationMarkAnnouncer()
    @State private var keyboardLayerOwner = UUID()
    @State private var showQuickJump: Bool = false
    /// Opens tall: the places to return to leave the browse lists no room at half height.
    @State private var quickJumpDetent: PresentationDetent = .large
    @State private var showSettings: Bool = false
    @State private var showAudioOptions: Bool = false
    @State private var showAmbientSheet: Bool = false
    @State private var showTilawaDownloadSheet: Bool = false
    @State private var pendingStartAfterDownload: Bool = false
    @State private var pendingJumpVerseTarget: VerseKey? = nil
    /// The root result to show once the verse sheet has closed.
    @State private var pendingWordTarget: (verseKey: VerseKey, words: [UInt16])? = nil
    @State private var isDualSpreadVisible: Bool = false
    @State private var micOffMessage: String?
    @Environment(\.openURL) private var openURL

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        currentPage: Binding<UInt16>,
        script: Binding<MushafScript>,
        rewayah: Binding<RewayahId>,
        themeMode: Binding<BayaanThemeMode>,
        studyService: (any MushafStudyDataSource)? = nil,
        hifzController: IosRecitationController? = nil,
        ambientMixer: AmbientSoundsMixer? = nil,
        downloadExecutor: BayaanDownloadExecutor? = nil,
        initialReadingThemeId: ReadingThemeId? = nil,
        initialTajweedEnabled: Bool? = nil,
        initialReadingMode: MushafReadingMode? = nil,
        initialHighlightVerse: VerseKey? = nil,
        initialFocusWord: UInt16? = nil,
        deepLinkTarget: MushafDeepLinkTarget? = nil,
        isFullPlayerPresented: Bool = false,
        onReadingModeChanged: ((MushafReadingMode) -> Void)? = nil,
        onNavigateBack: (() -> Void)? = nil,
        onShareVerseCard: ((VerseKey) -> Void)? = nil,
        onSyncReadingTheme: ((BayaanReadingTheme) -> Void)? = nil,
        onShownSurahChange: ((_ page: UInt16, _ surahId: UInt16) -> Void)? = nil
    ) {
        self.engine = engine
        self.player = player
        self._currentPage = currentPage
        self._script = script
        self._rewayah = rewayah
        self._themeMode = themeMode
        self.studyService = studyService
        self.hifzController = hifzController
        self.ambientMixer = ambientMixer ?? player.ambientMixer
        self.initialReadingThemeId = initialReadingThemeId
        self.initialTajweedEnabled = initialTajweedEnabled
        self.initialReadingMode = initialReadingMode
        self.initialHighlightVerse = initialHighlightVerse
        self.initialFocusWord = initialFocusWord
        self.deepLinkTarget = deepLinkTarget
        self.isFullPlayerPresented = isFullPlayerPresented
        self.onReadingModeChanged = onReadingModeChanged
        self.onNavigateBack = onNavigateBack
        self.onShareVerseCard = onShareVerseCard
        self.onSyncReadingTheme = onSyncReadingTheme
        self.onShownSurahChange = onShownSurahChange

        let initialStore = MushafReaderStore(
            engine: engine,
            player: player,
            dataSource: studyService,
            downloadExecutor: downloadExecutor,
            initialPage: currentPage.wrappedValue,
            initialScript: script.wrappedValue,
            initialRewayah: rewayah.wrappedValue,
            initialThemeMode: themeMode.wrappedValue,
            initialReadingThemeId: initialReadingThemeId,
            initialTajweedEnabled: initialTajweedEnabled,
            initialReadingMode: initialReadingMode,
            deferInitialLoad: true,
            deferCatalogAndSettingsHydration: true
        )
        self._store = State(initialValue: initialStore)
    }

    /// Shared classic-page sliding-window radius (`±1` = `[p-1, p, p+1]`) used by both
    /// `MushafReaderView.visiblePageWindow` and `MushafReaderStore.activeWindowPages` so mounted
    /// `TabView` pages are never evicted and never stranded on loading spinners.
    nonisolated public static let classicPageWindowRadius: UInt16 = 1

    /// Bounded live SwiftUI view window (`<= 3` pages centered on `currentPage`) preventing OOM
    /// and staying a strict subset of `MushafReaderStore.activeWindowPages`.
    public var visiblePageWindow: [UInt16] {
        Self.classicVisiblePageWindow(currentPage: store.currentPage, totalPages: store.totalPages)
    }

    nonisolated public static func classicVisiblePageWindow(
        currentPage: UInt16,
        totalPages: UInt16
    ) -> [UInt16] {
        boundedPageWindow(currentPage: currentPage, totalPages: totalPages, radius: classicPageWindowRadius)
    }

    nonisolated public static func boundedPageWindow(
        currentPage: UInt16,
        totalPages: UInt16,
        radius: UInt16 = 2
    ) -> [UInt16] {
        guard totalPages > 0 else { return [] }
        let clamped = min(max(1, currentPage), totalPages)
        let low = clamped > radius ? clamped - radius : 1
        let high = min(totalPages, clamped + radius)
        return Array(low...high)
    }

    private var surahTitle: String {
        let page = store.currentPage
        if let layout = store.loadedPages[page],
           let surahId = layout.lines.compactMap(\.surahNumber).first,
           let meta = store.surahs.first(where: { $0.id == surahId }) {
            return (language == .ar && !meta.nameArabic.isEmpty) ? meta.nameArabic : meta.name
        }
        if language == .ar {
            if let fallbackMeta = MushafMetadata.surahOnPageFallback(page, surahs: store.surahs, script: store.script),
               !fallbackMeta.nameArabic.isEmpty {
                return fallbackMeta.nameArabic
            }
            if let ar = store.pageDecorations[page]?.primarySurahNameAr, !ar.isEmpty {
                return ar
            }
            return store.pageDecorations[page]?.primarySurahNameEn ?? "القرآن الكريم"
        }
        return store.pageDecorations[page]?.primarySurahNameEn
            ?? MushafMetadata.surahOnPageFallback(page, surahs: store.surahs, script: store.script)?.name
            ?? "Al-Quran"
    }

    /// By the juz start pages (`getJuzForPage`): the page's own juz number is that of its first verse.
    private var juzNumber: UInt8 {
        MushafMetadata.juzForPage(store.currentPage, script: store.script)
    }

    private var isContinuousScroll: Bool {
        store.readingMode == .classicPage && store.isVerticalScroll
    }

    /// The Mushaf scrolls down one page wide, also where the pager would show a spread (`main.tsx`).
    nonisolated static func showsSpread(
        readingMode: MushafReadingMode,
        isTabletLandscape: Bool,
        isVerticalScroll: Bool
    ) -> Bool {
        readingMode == .dualSpread || (readingMode == .classicPage && isTabletLandscape && !isVerticalScroll)
    }

    private var isRegularWidth: Bool {
        #if os(iOS)
        return horizontalSizeClass == .regular
        #else
        return false
        #endif
    }

    private var isCompactLandscape: Bool {
        #if os(iOS)
        return verticalSizeClass == .compact && horizontalSizeClass != .regular
        #else
        return false
        #endif
    }

    public var body: some View {
        let theme = store.themeSpec
        let marks = activeRecitationMarks
        // The vertical scroll has no book frame: its text lies on the reading background.
        let isBookBackdrop = store.pageDesign == .book && !isContinuousScroll
        let rootBackdrop = isBookBackdrop ? theme.edgeBackground : theme.background
        let core = readerCoreSurface(theme: theme, marks: marks, rootBackdrop: rootBackdrop)
        let withLifecycle = applyLifecycleAndSyncModifiers(core, marks: marks)
        return applyFallbackSheetModifiers(applyStoreReportModifiers(withLifecycle))
    }

    private func readerCoreSurface(
        theme: MushafReadingThemeSpec,
        marks: [RecitationMistakeSelection],
        rootBackdrop: Color
    ) -> some View {
        ZStack {
            rootBackdrop.ignoresSafeArea()

            // 1. Main 3-Mode Reader Surface (full-bleed edge-to-edge + automatic iPad landscape dual spread)
            GeometryReader { proxy in
                let isTabletLandscape = BayaanScale.isTablet && proxy.size.width >= proxy.size.height
                let showDualSpread = Self.showsSpread(
                    readingMode: store.readingMode,
                    isTabletLandscape: isTabletLandscape,
                    isVerticalScroll: store.isVerticalScroll
                )

                ZStack {
                    if store.readingMode == .verseByVerse {
                        VerseByVerseView(store: store, recitedVerse: recitedVerse, surahJump: store.listSurahJump)
                    } else if showDualSpread {
                        MushafSpreadView(
                            store: store,
                            isRecitationActive: canHideRecitationText,
                            recitationWordStatuses: recitationWordStatuses,
                            recitationMarks: marks,
                            recitationRevealedWords: recitationRevealedWords,
                            recitationRevealedThrough: recitationRevealedThrough,
                            recitationFlaggedAyahs: recitationFlaggedAyahs,
                            recitedVerse: recitedVerse
                        )
                    } else {
                        classicPageReader
                    }

                    // Subtle iOS 26 scroll-edge backdrop veil confined strictly inside the book card
                    // (softens top/bottom metadata labels without touching outer safe-area strips or Line 1..15).
                    if store.readingMode == .classicPage && !isTabletLandscape && !isContinuousScroll {
                        classicScrollEdgeVeil(theme: theme)
                            .opacity(store.isChromeVisible && !store.isSearchMode ? 1 : 0)
                            .animation(.easeInOut(duration: 0.30), value: store.isChromeVisible)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .onChange(of: showDualSpread) { _, nextSpread in
                    if isDualSpreadVisible != nextSpread {
                        isDualSpreadVisible = nextSpread
                    }
                    store.setEffectiveDualSpread(nextSpread)
                }
                .onAppear {
                    if isDualSpreadVisible != showDualSpread {
                        isDualSpreadVisible = showDualSpread
                    }
                    store.setEffectiveDualSpread(showDualSpread)
                }
            }
            .ignoresSafeArea()

            // 2. Auto-Hiding Top & Bottom Floating Chrome + Non-Blocking Toasts
            //    Exact `origin/develop` parity (`int_02`): pure in-place `0.30s` opacity fade
            //    (zero `.move` slide transition, zero translucent bottom-band flash).
            VStack(spacing: 0) {
                if store.isChromeVisible && !store.isSearchMode {
                    MushafFloatingHeaderView(
                        surahTitle: surahTitle,
                        currentPage: store.currentPage,
                        juzNumber: juzNumber,
                        rewayahLabel: MushafMetadata.shortRewayahLabel(store.rewayah),
                        readingMode: store.readingMode,
                        themeSpec: theme,
                        store: store,
                        ambientMixer: ambientMixer,
                        isMainAudioPlaying: store.isAudioPlaying,
                        onSyncThemeMode: { mappedMode in
                            themeMode = mappedMode
                        },
                        onOpenAmbientSheet: {
                            presentAmbientSheet()
                        },
                        onNavigateBack: onNavigateBack,
                        onOpenQuickJump: { showQuickJump = true },
                        onCycleReadingMode: { store.cycleReadingMode() },
                        onOpenSettings: { presentMushafSettingsSheet() },
                        hifzController: hifzController,
                        onOpenRecitationModels: hifzController != nil ? {
                            pendingStartAfterDownload = false
                            presentRecitationIntroSheet()
                        } : nil,
                        onSyncReadingTheme: onSyncReadingTheme
                    )
                    .transition(.opacity)
                }

                if let toast = store.activeToast {
                    MushafToastBannerView(
                        notice: toast,
                        themeSpec: theme,
                        onDismiss: { store.dismissToast() }
                    )
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                Spacer(minLength: 0)

                // Exact `origin/develop` parity: Toolbar fades in-place when `isImmersive` toggles.
                if store.isChromeVisible && !store.isImmersive && !store.isSearchMode {
                    MushafToolbarView(
                        store: store,
                        isRecitationActive: isRecitationListening,
                        isRecitationLoading: hifzController?.uiState.phase == .loadingEngine,
                        recitationStatusText: recitationStatusBanner,
                        onOpenSearch: { showQuickJump = true },
                        onOpenOptions: { presentMushafAudioOptionsSheet() },
                        onToggleRecitation: hifzController != nil ? { handleToggleRecitation() } : nil,
                        onStopRecitation: hifzController != nil ? { handleStopRecitation() } : nil,
                        onPeekNextWord: hifzController != nil ? { hifzController?.peekNextWord() } : nil,
                        onPeekNextAyah: hifzController != nil ? { hifzController?.peekNextAyah() } : nil,
                        onOpenWhichAyah: hifzController != nil ? { store.openWhichAyah() } : nil,
                        onOpenRecitationHistory: hifzController != nil ? { store.openRecitationSummary(initialTab: .history) } : nil,
                        onOpenRecitationModels: hifzController != nil ? {
                            pendingStartAfterDownload = false
                            presentRecitationIntroSheet()
                        } : nil
                    )
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.30), value: store.isChromeVisible)
            .animation(.easeInOut(duration: 0.30), value: store.isImmersive)
            .animation(.easeInOut(duration: 0.20), value: store.activeToast?.id)
        }
        #if os(iOS)
        // Exact `develop-ref/components/mushaf/main.tsx:1663` (`<StatusBar hidden={isImmersive && !isSearchMode} animated />`)
        .statusBarHidden(!store.isChromeVisible && !store.isSearchMode)
        #endif
    }

    private func applyLifecycleAndSyncModifiers<V: View>(
        _ content: V,
        marks: [RecitationMistakeSelection]
    ) -> some View {
        let withLifecycle = content
            .onAppear {
                handleReaderAppear()
            }
            .onDisappear {
                handleReaderDisappear()
            }
            .onChange(of: deepLinkTarget?.id) { _, _ in
                if let target = deepLinkTarget {
                    store.openLink(target)
                }
            }
            .onChange(of: store.orientationLock) { _, nextLock in
                BayaanOrientationPolicy.shared.setMushafOrientationLock(nextLock)
            }
        let withKeyboardSync = withLifecycle
            .onChange(of: isDualSpreadVisible) { _, _ in
                syncReaderKeyboardLayer()
            }
            .onChange(of: showQuickJump) { _, _ in
                syncReaderKeyboardLayer()
            }
            .onChange(of: store.isSearchMode) { _, _ in
                syncReaderKeyboardLayer()
            }
            .onChange(of: store.isImmersive) { _, _ in
                syncReaderKeyboardLayer()
            }
            .onChange(of: sheetCoordinator?.hasActiveSheet ?? false) { _, _ in
                syncReaderKeyboardLayer()
            }
        let base = withKeyboardSync
            .onChange(of: store.selectedHit?.id) { _, _ in
                if let hit = store.selectedHit, let coordinator = sheetCoordinator {
                    presentVerseActionsThroughCoordinator(hit: hit, coordinator: coordinator)
                }
                syncReaderKeyboardLayer()
            }
            .onChange(of: store.activeRecitationMistake?.id) { _, _ in
                if let mistake = store.activeRecitationMistake, let coordinator = sheetCoordinator {
                    presentRecitationMistakeThroughCoordinator(mistake: mistake, coordinator: coordinator)
                }
            }
            .onChange(of: store.showRecitationSummarySheet) { _, isShown in
                if isShown, let coordinator = sheetCoordinator {
                    presentRecitationSummaryThroughCoordinator(coordinator: coordinator)
                }
            }
            .onChange(of: store.activePracticeTarget?.id) { _, _ in
                if let target = store.activePracticeTarget, let coordinator = sheetCoordinator {
                    presentRecitationPracticeThroughCoordinator(target: target, coordinator: coordinator)
                }
            }
            .onChange(of: store.showWhichAyahSheet) { _, isShown in
                if isShown, let coordinator = sheetCoordinator {
                    presentWhichAyahThroughCoordinator(coordinator: coordinator)
                }
            }

        let withPageSync = base
            .onChange(of: currentPage) { _, externalPage in
                // A page set from outside is a jump: the place being read stays in Recent reads.
                if store.currentPage != externalPage {
                    store.jumpToPage(externalPage)
                }
            }
            .onChange(of: store.currentPage) { _, internalPage in
                if currentPage != internalPage {
                    currentPage = internalPage
                }
                hifzController?.setCurrentMushafPage(internalPage)
                syncReaderKeyboardLayer()
            }
            .onChange(of: script) { _, nextScript in
                let nextRenderer = MushafRenderer.from(script: nextScript)
                if store.renderer != nextRenderer {
                    _ = store.setRenderer(nextRenderer)
                }
            }
            .onChange(of: store.renderer) { _, nextRenderer in
                let activeScript = nextRenderer.settingsScript
                if script != activeScript {
                    script = activeScript
                }
            }
        let withSettingsSync = withPageSync
            .onChange(of: rewayah) { _, nextRewayah in
                if store.rewayah != nextRewayah {
                    store.setRewayah(nextRewayah)
                }
            }
            .onChange(of: store.rewayah) { _, internalRewayah in
                if rewayah != internalRewayah && store.rewayahFallbackFrom == nil {
                    rewayah = internalRewayah
                }
                if internalRewayah != .hafs && isRecitationListening {
                    handleStopRecitation()
                }
            }
            .onChange(of: themeMode) { _, nextMode in
                // Preserve explicit 14-theme choices (e.g. `.sage`, `.rose`, `.darkSepia`, `.charcoal`, `.trueBlackOled`)
                // whenever `store.readingThemeId` already matches `nextMode` or its light/dark polarity.
                guard store.readingThemeId.mappedThemeMode != nextMode else { return }
                let targetIsDark = (nextMode == .dark)
                guard store.readingThemeId.isDark != targetIsDark else { return }
                let persistedId: String? = (try? engine.getAppSettings()).map {
                    targetIsDark ? $0.darkReadingThemeId : $0.readingThemeId
                }
                if let persistedId,
                   let candidate = ReadingThemeId.fromId(persistedId),
                   candidate.isDark == targetIsDark {
                    store.setReadingTheme(candidate)
                } else {
                    store.setReadingTheme(ReadingThemeId.defaultFor(nextMode))
                }
            }
            .onChange(of: initialReadingMode) { _, nextMode in
                if let nextMode, store.readingMode != nextMode {
                    store.setReadingMode(nextMode)
                }
            }
            .onChange(of: store.readingMode) { _, nextMode in
                onReadingModeChanged?(nextMode)
            }
        let withRecitationSettings = withSettingsSync
            .onChange(of: isFullPlayerPresented) { _, _ in
                syncReaderKeyboardLayer()
            }
            .onChange(of: store.recitationHideText) { _, hideText in
                if isRecitationListening {
                    hifzController?.setHideText(hideText)
                }
            }
            .onChange(of: store.recitationCheckMistakes) { _, enabled in
                hifzController?.setCheckMistakesEnabled(enabled)
            }
            .onChange(of: store.recitationMistakeHaptics) { _, enabled in
                hifzController?.setMistakeHapticsEnabled(enabled)
            }
        let withRecitationEvents = withRecitationSettings
            .onChange(of: hifzController?.uiState.showSummarySheet ?? false) { _, shouldShow in
                if shouldShow {
                    store.openRecitationSummary(initialTab: .currentTake)
                }
            }
            .onChange(of: hifzController?.uiState.errorMessage) { _, errorMessage in
                showRecitationError(errorMessage)
            }
            .onChange(of: marks) { _, latestMarks in
                recitationAnnouncer.announceNewMarks(
                    latestMarks,
                    isTakeActive: isRecitationListening,
                    engine: engine,
                    language: language
                )
            }
            .onChange(of: isRecitationListening) { wasListening, nowListening in
                if wasListening && !nowListening {
                    recitationAnnouncer.reset()
                }
            }
        return withRecitationEvents
            .onChange(of: playingRecitationId, initial: true) { _, _ in
                observeActiveTrackRewayahChange()
            }
            .onChange(of: store.activePlayingVerse) { _, nextVerse in
                store.followActivePlayingVersePageIfNeeded(nextVerse)
            }
    }

    /// Microphone access that is off asks for Settings; every other failure is a notice.
    private func showRecitationError(_ errorMessage: String?) {
        guard let errorMessage, !errorMessage.isEmpty else { return }
        if hifzController?.uiState.isPermissionError == true {
            micOffMessage = errorMessage
            return
        }
        let title = RecitationL10n.tr(
            "reader:recitation.stoppedTitle",
            engine: engine,
            language: language,
            en: "Recitation stopped",
            ar: "توقفت المتابعة"
        )
        store.showToast(title: title, message: errorMessage, preset: .error)
    }

    private var micOffAlert: MicOffAlert {
        MicOffAlert(message: $micOffMessage, engine: engine, language: language) {
            SettingsExternalLinkOpener.openSystemAppSettings(openURL: openURL)
        }
    }

    /// What the reader tells its host and the user about the store's state.
    private func applyStoreReportModifiers<V: View>(_ content: V) -> some View {
        content
            // A rewayah whose words are missing is shown as Hafs and stays the saved one.
            .onChange(of: store.missingTextRewayah, initial: true) { _, failed in
                if let failed {
                    store.recordRewayahStartupFallback(from: failed)
                }
            }
            // Keep Hafs ends the fallback: the host takes over what the reader shows.
            .onChange(of: store.rewayahFallbackFrom) { _, failed in
                if failed == nil && rewayah != store.rewayah {
                    rewayah = store.rewayah
                }
            }
            .onChange(of: store.headerSurahId, initial: true) { _, _ in
                reportShownSurah()
            }
            .onChange(of: store.currentPage) { _, _ in
                reportShownSurah()
            }
            .onChange(of: catalogRevision) { _, _ in
                store.reloadReciterCatalogIfLoaded()
            }
            .modifier(micOffAlert)
    }

    private func reportShownSurah() {
        if let surahId = store.headerSurahId {
            onShownSurahChange?(store.currentPage, surahId)
        }
    }

    private func handleReaderDisappear() {
        store.cancelPendingWork()
        BayaanKeyCommandRegistry.shared.removeLayer(.reader, owner: keyboardLayerOwner)
        BayaanKeyCommandRegistry.shared.setVerseActionsSuppression(active: false)
        BayaanKeyCommandRegistry.shared.removeLayer(.wordStudy)
        guard MushafReaderOwnership.release(keyboardLayerOwner) else { return }
        store.releaseKeepScreenOn()
        BayaanOrientationPolicy.shared.setMushafOrientationLock(.auto)
        hifzController?.handleDidLeaveMushaf()
    }

    private func handleReaderAppear() {
        store.hydrateCatalogAndSettingsIfNeeded()
        store.applyKeepScreenOn()
        store.refreshAnnotations()
        store.syncPreferredReciter()
        store.onPageSettled(currentPage)
        hifzController?.setCurrentMushafPage(store.currentPage)
        if let deepLinkTarget {
            store.openLink(deepLinkTarget)
        } else if let highlightVerse = initialHighlightVerse {
            store.openLink(MushafDeepLinkTarget(verseKey: highlightVerse, focusWord: initialFocusWord))
        }
        MushafReaderOwnership.take(keyboardLayerOwner)
        BayaanOrientationPolicy.shared.setMushafOrientationLock(store.orientationLock)
        hifzController?.setCheckMistakesEnabled(store.recitationCheckMistakes)
        hifzController?.setMistakeHapticsEnabled(store.recitationMistakeHaptics)
        hifzController?.handleDidEnterMushaf()
        // A take outlives a reader rebuilt by a link, which may show a rewayah it cannot follow.
        if !store.isRecitationAvailable && isRecitationListening {
            handleStopRecitation()
        }
        wireRecitationAutoPageTurn()
        syncReaderKeyboardLayer()
        #if DEBUG
        applyDebugRecitationSheetLaunchArgIfPresent()
        #endif
    }

    private func applyFallbackSheetModifiers<V: View>(_ content: V) -> some View {
        let resolvedLang: LanguageCode = language == .en ? store.language : language
        let resolvedReadingThemeID = BayaanReadingThemeID(rawValue: store.readingThemeId.rawValue) ?? .default
        let resolvedLayoutDirection: LayoutDirection = engine.isLanguageRTL(resolvedLang) ? .rightToLeft : .leftToRight
        let primary = content
            .sheet(isPresented: $showQuickJump) {
                QuickJumpSheetView(store: store)
                    .bayaanTheme(
                        readingTheme: resolvedReadingThemeID,
                        accent: bayaanTheme.primaryAccent,
                        language: resolvedLang,
                        appearanceMode: store.appearanceMode
                    )
                    .environment(\.bayaanLanguage, resolvedLang)
                    .environment(\.layoutDirection, resolvedLayoutDirection)
                    .preferredColorScheme(store.themeSpec.isDark ? .dark : .light)
                    .presentationDetents([.medium, .large], selection: $quickJumpDetent)
            }
            .sheet(isPresented: sheetCoordinator == nil ? $showSettings : Binding<Bool>.constant(false)) {
                MushafSettingsSheetView(
                    store: store,
                    hifzController: hifzController,
                    onOpenRecitationModels: hifzController != nil ? {
                        showSettings = false
                        pendingStartAfterDownload = false
                        presentRecitationIntroSheet()
                    } : nil,
                    onSyncThemeMode: { mappedMode in
                        themeMode = mappedMode
                    },
                    onSyncReadingTheme: onSyncReadingTheme
                )
                .presentationDetents([.large])
            }
            .sheet(isPresented: sheetCoordinator == nil ? $showAudioOptions : Binding<Bool>.constant(false)) {
                MushafAudioOptionsSheetView(store: store)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: sheetCoordinator == nil ? $showAmbientSheet : Binding<Bool>.constant(false), onDismiss: {
                ambientMixer.stopSamplingIfMainIdle(isMainActivelyPlaying: store.isAudioPlaying)
            }) {
                NavigationStack {
                    AmbientSoundsPopoverContentView(
                        mixer: ambientMixer,
                        themeSpec: store.themeSpec,
                        onClose: { showAmbientSheet = false }
                    )
                    .background(store.themeSpec.background)
                    .navigationTitle(
                        RecitationL10n.tr(
                            "sheets:ambient.title",
                            engine: engine,
                            language: language,
                            en: "Ambient Sounds",
                            ar: "الأصوات المحيطة"
                        )
                    )
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(
                                RecitationL10n.tr(
                                    "common:actions.done",
                                    engine: engine,
                                    language: language,
                                    en: "Done",
                                    ar: "تم"
                                )
                            ) { showAmbientSheet = false }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
            }

        return primary
            // Sheet 1 of 5: Recitation Setup / Intro & Offline Model Manager (`recitation-intro`)
            .sheet(isPresented: sheetCoordinator == nil ? $showTilawaDownloadSheet : Binding<Bool>.constant(false), onDismiss: {
                pendingStartAfterDownload = false
            }) {
                if let ctrl = hifzController {
                    RecitationIntroSheetView(
                        controller: ctrl,
                        onConfirmDownloadAndStart: {
                            handleConfirmRecitationModelDownload(ctrl: ctrl, dismissHandler: { showTilawaDownloadSheet = false })
                        },
                        onNotNow: {
                            pendingStartAfterDownload = false
                            showTilawaDownloadSheet = false
                        },
                        engine: engine
                    )
                    .presentationDetents([.medium, .large])
                }
            }
            // Sheet 2 of 5: Recitation Mistake Sheet (`recitation-mistake`, single-tap `markAtChar`)
            .sheet(item: sheetCoordinator == nil ? $store.activeRecitationMistake : Binding<RecitationMistakeSelection?>.constant(nil)) { mistake in
                RecitationMistakeSheetView(
                    mark: mistake,
                    controller: hifzController,
                    engine: engine,
                    studyService: store.dataSource,
                    onListenToAyah: { vk in
                        store.playMushafSelection(startVerse: vk, endVerse: vk)
                    },
                    onDismissMark: { mark in
                        hifzController?.dismissRecitationMark(mark)
                    }
                )
                .presentationDetents([.medium, .large])
            }
            // Sheet 3 of 5: Recitation Summary & History (`recitation-summary` + `RecitationLog` v4)
            .sheet(isPresented: sheetCoordinator == nil ? $store.showRecitationSummarySheet : Binding<Bool>.constant(false), onDismiss: {
                hifzController?.dismissSummarySheet()
            }) {
                if let ctrl = hifzController {
                    RecitationSummarySheetView(
                        controller: ctrl,
                        engine: engine,
                        initialTab: store.recitationSummaryInitialTab,
                        onShowVerse: { vk in
                            store.highlightSearchResult(verseKey: vk)
                        },
                        onRetryTarget: { target in
                            store.openPracticeTarget(target)
                        }
                    )
                    .presentationDetents([.medium, .large])
                }
            }
            // Sheet 4 of 5: Ayah Practice Sheet (`recitation-practice`)
            .sheet(item: sheetCoordinator == nil ? $store.activePracticeTarget : Binding<PracticeTargetModel?>.constant(nil)) { target in
                if let ctrl = hifzController {
                    RecitationPracticeSheetView(
                        controller: ctrl,
                        target: target,
                        engine: engine,
                        studyService: store.dataSource
                    )
                    .presentationDetents([.medium, .large])
                }
            }
            // Sheet 5 of 5: Which Ayah? Voice Identification Sheet (`which-ayah`)
            .sheet(isPresented: sheetCoordinator == nil ? $store.showWhichAyahSheet : Binding<Bool>.constant(false)) {
                if let ctrl = hifzController {
                    WhichAyahSheetView(
                        controller: ctrl,
                        engine: engine,
                        studyService: store.dataSource,
                        isHafsMushaf: store.rewayah == .hafs,
                        onOpenInMushaf: { vk, playFromHere in
                            store.highlightSearchResult(verseKey: vk)
                            if playFromHere && store.rewayah == .hafs {
                                let lastAyah = QuranCatalog.verseCount(forSurah: vk.surah)
                                store.playMushafSelection(
                                    startVerse: vk,
                                    endVerse: VerseKey(surah: vk.surah, ayah: lastAyah)
                                )
                            }
                        }
                    )
                    .presentationDetents([.medium, .large])
                }
            }
            .sheet(
                item: sheetCoordinator == nil ? $store.selectedHit : Binding<SelectedVerseHit?>.constant(nil),
                onDismiss: handleSelectedHitDismiss
            ) { hit in
                makeVerseActionsSheet(for: hit)
            }
    }

    private func handleSelectedHitDismiss() {
        BayaanKeyCommandRegistry.shared.setVerseActionsSuppression(active: false)
        BayaanKeyCommandRegistry.shared.removeLayer(.wordStudy)
        store.refreshAnnotations()
        showVerseAskedFromSheet()
    }

    /// A verse or word picked in the verse sheet is lit on its page; the sheet stays closed, as in RN.
    private func showVerseAskedFromSheet() {
        if let target = pendingJumpVerseTarget {
            pendingJumpVerseTarget = nil
            Task { @MainActor in
                store.highlightSearchResult(verseKey: target)
            }
        }
        if let target = pendingWordTarget {
            pendingWordTarget = nil
            Task { @MainActor in
                // As a link does: in another rewayah, the verse holding the first of the words.
                store.openLink(MushafDeepLinkTarget(verseKey: target.verseKey, flashWords: target.words))
            }
        }
    }

    private func makeVerseActionsSheet(for hit: SelectedVerseHit) -> some View {
        let payload = VerseSelectionPayload(
            verseKey: hit.verseKey,
            wordPosition: hit.wordPosition,
            rewayah: store.rewayah,
            unitKeys: hit.unitKeys,
            hafsKeys: hit.hafsKeys,
            rangeLabel: hit.rangeLabel,
            initialScreen: hit.initialScreen,
            wordStudyOnly: hit.wordStudyOnly
        )
        return VerseActionsSheetView(
            payload: payload,
            engine: engine,
            player: player,
            pageNumber: store.currentPage,
            studyService: store.dataSource,
            themeSpec: store.themeSpec,
            selectedTranslationIds: store.selectedTranslationIds,
            tajweedEnabled: store.effectiveTajweedEnabled,
            mushafScript: store.renderer.settingsScript,
            onJumpToVerse: { target in
                pendingJumpVerseTarget = target
                store.selectedHit = nil
            },
            // Play goes on to the end of the surah (RN `startPlaybackForSelection`); Repeat keeps the end.
            onPlaySelection: { start, _ in
                store.playMushafSelection(startVerse: start)
            },
            onRepeatVerse: { vk in
                store.configureAbRepeat(startVerse: vk, endVerse: vk, verseRepeatCount: 0)
            },
            onRepeatRange: { start, end in
                store.configureAbRepeat(
                    startVerse: start,
                    endVerse: end,
                    verseRepeatCount: start == end ? 0 : 1
                )
            },
            onToggleTranslationEdition: { id in
                store.toggleTranslationEdition(id)
            },
            onReorderTranslationEdition: { from, to in
                store.reorderTranslationEdition(fromIndex: from, toIndex: to)
            },
            onShareVerseCard: onShareVerseCard,
            onTranslationsChanged: { ids in
                store.applySavedTranslationIds(ids)
            },
            onOpenVerseWords: { target, positions in
                pendingWordTarget = (target, positions.compactMap { UInt16(exactly: $0) })
                store.selectedHit = nil
            }
        )
        .presentationDetents([.fraction(0.85), .large])
    }

    // MARK: - Layer 3 Keyboard Shortcuts (`ReaderKeyCommands.tsx` 1:1) & Sheet Coordinator Wiring (`M9-M1`, `M9-M6`)

    private var hasAnyLocalModalSheetOpen: Bool {
        showSettings
            || showAudioOptions
            || showAmbientSheet
            || showTilawaDownloadSheet
            || store.selectedHit != nil
            || store.activeRecitationMistake != nil
            || store.showRecitationSummarySheet
            || store.activePracticeTarget != nil
            || store.showWhichAyahSheet
            || (sheetCoordinator?.hasActiveSheet ?? false)
    }

    private func syncReaderKeyboardLayer() {
        let registry = BayaanKeyCommandRegistry.shared
        // Layer 3 `.reader` must yield cleanly whenever `FullPlayer` overlays Mushaf (`[M9-M1]`).
        if isFullPlayerPresented {
            registry.removeLayer(.reader)
            return
        }
        registry.bindEngine(engine)
        let pageStep: Int = isDualSpreadVisible ? 2 : 1
        let canTurnPage = !showQuickJump && !store.isSearchMode && !hasAnyLocalModalSheetOpen
        let nextTitle = registry.localizedKeyTitle("common:keyboard.nextPage", fallback: "Next Page")
        let prevTitle = registry.localizedKeyTitle("common:keyboard.previousPage", fallback: "Previous Page")
        let playPauseTitle = registry.localizedKeyTitle("common:keyboard.playPauseRecitation", fallback: "Play / Pause Recitation")
        let searchTitle = registry.localizedKeyTitle("common:keyboard.search", fallback: "Search")
        let closeTitle = registry.localizedKeyTitle("common:keyboard.close", fallback: "Close")

        let bindings: [BayaanKeyBinding] = [
            BayaanKeyBinding(key: .space, title: nextTitle, menu: .reader, enabled: canTurnPage) {
                turnPage(delta: pageStep)
            },
            BayaanKeyBinding(key: .shiftSpace, title: prevTitle, menu: .reader, enabled: canTurnPage) {
                turnPage(delta: -pageStep)
            },
            BayaanKeyBinding(key: .optionSpace, title: playPauseTitle, menu: .reader, enabled: true) {
                toggleReaderRecitation()
            },
            BayaanKeyBinding(key: .left, title: nextTitle, menu: .reader, enabled: canTurnPage) {
                turnPage(delta: pageStep)
            },
            BayaanKeyBinding(key: .right, title: prevTitle, menu: .reader, enabled: canTurnPage) {
                turnPage(delta: -pageStep)
            },
            BayaanKeyBinding(key: .cmdF, title: searchTitle, menu: .reader, enabled: true) {
                showQuickJump = true
            },
            BayaanKeyBinding(key: .escape, title: closeTitle, menu: .reader, enabled: true) {
                handleReaderEscape()
            },
        ]
        registry.setLayer(.reader, bindings: bindings, owner: keyboardLayerOwner)
    }

    private func turnPage(delta: Int) {
        let total = max(1, Int(store.totalPages))
        let next = min(total, max(1, Int(store.currentPage) + delta))
        guard UInt16(next) != store.currentPage else { return }
        store.onPageSettled(UInt16(next))
    }

    /// Exact `keyActions.ts:71-89` `toggleRecitation(currentPage)`:
    /// pauses if playing, resumes if paused, opens `mushaf-player-options` when idle, no-ops while loading.
    private func toggleReaderRecitation() {
        switch player.playbackState.status {
        case .playing:
            player.dispatch(.pause)
        case .paused:
            player.dispatch(.play)
        case .loading, .buffering:
            break
        case .idle, .ended, .error:
            presentMushafAudioOptionsSheet()
        }
    }

    /// Layered `Escape` matching `ReaderKeyCommands.tsx:20`:
    /// topmost sheet overlay -> search/quick jump -> exit immersive mode -> exit Mushaf.
    private func handleReaderEscape() {
        if sheetCoordinator?.dismissTopSheet() == true {
            return
        }
        if store.selectedHit != nil {
            store.selectedHit = nil
            return
        }
        if showSettings {
            showSettings = false
            return
        }
        if showAudioOptions {
            showAudioOptions = false
            return
        }
        if showAmbientSheet {
            showAmbientSheet = false
            return
        }
        if showTilawaDownloadSheet {
            showTilawaDownloadSheet = false
            return
        }
        if showQuickJump || store.isSearchMode {
            showQuickJump = false
            store.isSearchMode = false
            return
        }
        if store.isImmersive {
            withAnimation(.easeInOut(duration: 0.30)) {
                store.isImmersive = false
            }
            return
        }
        onNavigateBack?()
    }

    /// Parses a Mushaf deep-link anchor in either 2-part `"S:A"` or 3-part `"S:A:W"` form.
    public nonisolated static func parseAnchor(_ raw: String) -> (verseKey: VerseKey, wordPosition: UInt16?)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              let verseKey = try? VerseKey.parse("\(parts[0]):\(parts[1])")
        else {
            return nil
        }
        if parts.count == 3 {
            guard let wordPos = UInt16(parts[2]), wordPos >= 1 else {
                return nil
            }
            return (verseKey, wordPos)
        }
        return (verseKey, nil)
    }

    private func presentMushafSettingsSheet() {
        if let coordinator = sheetCoordinator {
            coordinator.present(
                .mushafLayout(
                    store: store,
                    hifzController: hifzController,
                    onOpenRecitationModels: hifzController != nil ? {
                        pendingStartAfterDownload = false
                        presentRecitationIntroSheet()
                    } : nil,
                    onSyncThemeMode: { mappedMode in
                        themeMode = mappedMode
                    },
                    onSyncReadingTheme: onSyncReadingTheme
                )
            )
        } else {
            showSettings = true
        }
    }

    private func presentMushafAudioOptionsSheet() {
        if let coordinator = sheetCoordinator {
            coordinator.present(.mushafPlayerOptions(store: store))
        } else {
            showAudioOptions = true
        }
    }

    private func presentAmbientSheet() {
        if let coordinator = sheetCoordinator {
            coordinator.present(
                .ambientSounds(
                    mixer: ambientMixer,
                    isMainActivelyPlaying: { store.isAudioPlaying }
                ),
                onDismiss: {
                    ambientMixer.stopSamplingIfMainIdle(isMainActivelyPlaying: store.isAudioPlaying)
                }
            )
        } else {
            showAmbientSheet = true
        }
    }

    private func presentRecitationIntroSheet() {
        guard let ctrl = hifzController else { return }
        if let coordinator = sheetCoordinator {
            coordinator.present(
                .recitationIntro(
                    controller: ctrl,
                    onConfirmDownloadAndStart: {
                        handleConfirmRecitationModelDownload(ctrl: ctrl, dismissHandler: {
                            // Another sheet may be open by the time the download ends.
                            if coordinator.activeSheetId == .recitationIntro {
                                coordinator.dismissActive()
                            }
                        })
                    },
                    onNotNow: {
                        pendingStartAfterDownload = false
                        coordinator.dismissActive()
                    }
                ),
                replaceActive: coordinator.activeSheet != nil,
                onDismiss: {
                    pendingStartAfterDownload = false
                }
            )
        } else {
            showTilawaDownloadSheet = true
        }
    }

    private func handleConfirmRecitationModelDownload(
        ctrl: IosRecitationController,
        dismissHandler: @escaping @MainActor () -> Void
    ) {
        if ctrl.modelManager.refresh().isV1BundleReady {
            pendingStartAfterDownload = false
            dismissHandler()
            startPreparedFollowAlongOnCurrentPage(ctrl: ctrl)
        } else {
            let shouldAutoStart = pendingStartAfterDownload
            ctrl.startModelDownload(includeJudge: true, autoStartAfter: shouldAutoStart) {
                // The microphone was tapped again meanwhile: its sheet now offers to start reciting.
                if !shouldAutoStart && pendingStartAfterDownload { return }
                pendingStartAfterDownload = false
                dismissHandler()
                if shouldAutoStart {
                    startPreparedFollowAlongOnCurrentPage(ctrl: ctrl)
                }
            }
        }
    }

    private func presentVerseActionsThroughCoordinator(
        hit: SelectedVerseHit,
        coordinator: BayaanSheetCoordinator
    ) {
        coordinator.present(
            .verseActions(
                verseKey: hit.verseKey,
                tappedWordPosition: hit.wordPosition,
                pageNumber: store.currentPage,
                studyService: store.dataSource,
                themeSpec: store.themeSpec,
                selectedTranslationIds: store.selectedTranslationIds,
                tajweedEnabled: store.effectiveTajweedEnabled,
                rewayah: store.rewayah,
                mushafScript: store.renderer.settingsScript,
                initialScreen: hit.initialScreen,
                wordStudyOnly: hit.wordStudyOnly,
                unitKeys: hit.unitKeys,
                hafsKeys: hit.hafsKeys,
                rangeLabel: hit.rangeLabel,
                onJumpToVerse: { target in
                    pendingJumpVerseTarget = target
                    coordinator.dismissActive()
                },
                onPlaySelection: { start, _ in
                    store.playMushafSelection(startVerse: start)
                },
                onRepeatVerse: { vk in
                    store.configureAbRepeat(startVerse: vk, endVerse: vk, verseRepeatCount: 0)
                },
                onRepeatRange: { start, end in
                    store.configureAbRepeat(
                        startVerse: start,
                        endVerse: end,
                        verseRepeatCount: start == end ? 0 : 1
                    )
                },
                onToggleTranslationEdition: { id in
                    store.toggleTranslationEdition(id)
                },
                onReorderTranslationEdition: { from, to in
                    store.reorderTranslationEdition(fromIndex: from, toIndex: to)
                },
                onShareVerseCard: onShareVerseCard
            ),
            replaceActive: coordinator.activeSheet != nil,
            onDismiss: {
                store.selectedHit = nil
                store.refreshAnnotations()
                showVerseAskedFromSheet()
            }
        )
    }

    private func presentRecitationMistakeThroughCoordinator(
        mistake: RecitationMistakeSelection,
        coordinator: BayaanSheetCoordinator
    ) {
        coordinator.present(
            .recitationMistake(
                mark: mistake,
                controller: hifzController,
                studyService: store.dataSource,
                onListenToAyah: { vk in
                    store.playMushafSelection(startVerse: vk, endVerse: vk)
                },
                onDismissMark: { mark in
                    hifzController?.dismissRecitationMark(mark)
                }
            ),
            replaceActive: coordinator.activeSheet != nil,
            onDismiss: {
                store.activeRecitationMistake = nil
            }
        )
    }

    private func presentRecitationSummaryThroughCoordinator(
        coordinator: BayaanSheetCoordinator
    ) {
        guard let ctrl = hifzController else { return }
        coordinator.present(
            .recitationSummary(
                controller: ctrl,
                initialSummary: nil,
                initialTab: store.recitationSummaryInitialTab,
                onShowVerse: { vk in
                    coordinator.dismissActive()
                    store.highlightSearchResult(verseKey: vk)
                },
                onRetryTarget: { target in
                    coordinator.dismissActive()
                    store.openPracticeTarget(target)
                }
            ),
            replaceActive: coordinator.activeSheet != nil,
            onDismiss: {
                store.showRecitationSummarySheet = false
                hifzController?.dismissSummarySheet()
            }
        )
    }

    private func presentRecitationPracticeThroughCoordinator(
        target: PracticeTargetModel,
        coordinator: BayaanSheetCoordinator
    ) {
        guard let ctrl = hifzController else { return }
        coordinator.present(
            .recitationPractice(
                controller: ctrl,
                target: target,
                studyService: store.dataSource,
                autoStart: true
            ),
            replaceActive: coordinator.activeSheet != nil,
            onDismiss: {
                store.activePracticeTarget = nil
            }
        )
    }

    private func presentWhichAyahThroughCoordinator(
        coordinator: BayaanSheetCoordinator
    ) {
        guard let ctrl = hifzController else { return }
        coordinator.present(
            .whichAyah(
                controller: ctrl,
                studyService: store.dataSource,
                isHafsMushaf: store.rewayah == .hafs,
                onOpenInMushaf: { vk, playFromHere in
                    coordinator.dismissActive()
                    store.highlightSearchResult(verseKey: vk)
                    if playFromHere && store.rewayah == .hafs {
                        let lastAyah = QuranCatalog.verseCount(forSurah: vk.surah)
                        store.playMushafSelection(
                            startVerse: vk,
                            endVerse: VerseKey(surah: vk.surah, ayah: lastAyah)
                        )
                    }
                }
            ),
            replaceActive: coordinator.activeSheet != nil,
            onDismiss: {
                store.showWhichAyahSheet = false
            }
        )
    }

    private func resolvedWindowSafeTop() -> CGFloat {
        #if os(iOS)
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        return (scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first)?.safeAreaInsets.top ?? 0
        #else
        return 0
        #endif
    }

    @ViewBuilder
    private func classicScrollEdgeVeil(theme: MushafReadingThemeSpec) -> some View {
        let isBook = store.pageDesign == .book
        let cardColor = theme.pageSurface(isBookLayout: isBook)
        let topVeilColor = isBook ? theme.edgeBackground : cardColor
        let veilAlpha: Double = theme.isDark ? 0.22 : 0.17
        let safeTop = resolvedWindowSafeTop()
        let verticalAnchor = isBook ? max(safeTop, BayaanScale.isTablet ? 12 : 0) : 0
        let isRightPage = store.currentPage % 2 == 1
        let leadingInset: CGFloat = isBook ? (isRightPage ? 2 : 14) : 0
        let trailingInset: CGFloat = isBook ? (isRightPage ? 14 : 2) : 0
        let sideInset: CGFloat = isBook ? 14 : 0
        let topH: CGFloat = BayaanScale.isTablet ? 98 : 72
        let bottomH: CGFloat = BayaanScale.isTablet ? 44 : 36

        VStack(spacing: 0) {
            // Smooth iOS 26 UINavigationBar top scroll-edge fade blending `theme.edgeBackground`
            // (`#dcdeda` Light / `#000000` Dark) over the top card header and softening `Al-Fatihah` / `Juz 1`
            // without touching Line 1..15 (`[R4-04]` / `[M3-CTRL-02-R4]`).
            LinearGradient(
                stops: isBook
                    ? [
                        .init(color: topVeilColor.opacity(theme.isDark ? 0.80 : 0.95), location: 0.0),
                        .init(color: topVeilColor.opacity(theme.isDark ? 0.65 : 0.80), location: 0.22),
                        .init(color: topVeilColor.opacity(theme.isDark ? 0.38 : 0.48), location: 0.50),
                        .init(color: topVeilColor.opacity(theme.isDark ? 0.20 : 0.20), location: 0.78),
                        .init(color: topVeilColor.opacity(0.0), location: 1.0),
                    ]
                    : [
                        .init(color: cardColor.opacity(veilAlpha), location: 0.0),
                        .init(color: cardColor.opacity(veilAlpha), location: 0.78),
                        .init(color: cardColor.opacity(0.0), location: 1.0),
                    ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: topH)
            .padding(.top, verticalAnchor)
            .padding(.leading, leadingInset)
            .padding(.trailing, trailingInset)

            Spacer(minLength: 0)

            LinearGradient(
                stops: [
                    .init(color: cardColor.opacity(0.0), location: 0.0),
                    .init(color: cardColor.opacity(veilAlpha), location: 0.35),
                    .init(color: cardColor.opacity(veilAlpha), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: bottomH)
            .padding(.bottom, verticalAnchor)
            .padding(.horizontal, sideInset)
        }
        .environment(\.layoutDirection, .leftToRight)
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var classicPageReader: some View {
        #if os(iOS)
        let resolvedLanguage: LanguageCode = language == .en ? store.language : language
        MushafPagedCollectionHost(
            store: store,
            language: resolvedLanguage,
            currentPage: store.currentPage,
            jumpNonce: store.jumpNonce,
            totalPages: store.totalPages,
            isScrollEnabled: store.activeDragSelection == nil,
            isVerticalScroll: store.isVerticalScroll,
            isRegularWidth: isRegularWidth,
            isCompactLandscape: isCompactLandscape,
            isRecitationListening: canHideRecitationText,
            recitationWordStatuses: recitationWordStatuses,
            recitationMarks: activeRecitationMarks,
            recitationFlaggedAyahs: recitationFlaggedAyahs,
            recitationRevealedWords: recitationRevealedWords,
            recitationRevealedThrough: recitationRevealedThrough,
            recitedVerse: recitedVerse
        )
        .ignoresSafeArea()
        #else
        pageFrame(for: store.currentPage)
            .environment(\.layoutDirection, .rightToLeft)
        #endif
    }

    // MARK: - Live Recitation Tracking, Cross-Surah Passages, Auto-Turn & VoiceOver Marks

    /// Resolved Mushaf canvas text-hiding state shared by `MushafReaderView` and `MushafSpreadView`.
    public struct CanvasRecitationMask: Equatable, Sendable {
        public let hideText: Bool
        public let revealedWords: Set<String>
        public let revealedThrough: HifzRevealedThrough?

        public init(
            hideText: Bool,
            revealedWords: Set<String>,
            revealedThrough: HifzRevealedThrough?
        ) {
            self.hideText = hideText
            self.revealedWords = revealedWords
            self.revealedThrough = revealedThrough
        }
    }

    /// Resolves effective Mushaf canvas hidden-text state for any mounted page (`[p-1, p, p+1]` or dual spread).
    ///
    /// Strictly mirrors `origin/develop` `useRecitationHiddenText.ts:30-36`:
    /// - Text hiding is ONLY enabled during an active Hafs recitation take (`isRecitationActive && isRecitationAvailable && hideTextSetting`).
    /// - Idle Mushaf, post-stop, app relaunch with persisted `recitationHideText == true`, and all non-Hafs
    ///   rewayat NEVER blank out Mushaf pages.
    /// - During an active hidden-text take, `revealedWords` and `revealedThrough` stay intact across ALL
    ///   mounted pages so already-recited adjacent pages NEVER blank out after page turns or inside spreads.
    public nonisolated static func resolveCanvasRecitationMask(
        hideTextSetting: Bool,
        isRecitationActive: Bool,
        isRecitationAvailable: Bool,
        revealedWords: Set<String>,
        revealedThrough: HifzRevealedThrough?
    ) -> CanvasRecitationMask {
        let effectiveHide = hideTextSetting && isRecitationActive && isRecitationAvailable
        guard effectiveHide else {
            return CanvasRecitationMask(hideText: false, revealedWords: [], revealedThrough: nil)
        }
        return CanvasRecitationMask(
            hideText: true,
            revealedWords: revealedWords,
            revealedThrough: revealedThrough
        )
    }

    public nonisolated static func resolveCanvasRecitationMask(
        hideTextSetting: Bool,
        phase: HifzRecitationPhase?,
        isRecitationAvailable: Bool,
        revealedWords: Set<String>,
        revealedThrough: HifzRevealedThrough?
    ) -> CanvasRecitationMask {
        resolveCanvasRecitationMask(
            hideTextSetting: hideTextSetting,
            isRecitationActive: phase.map(isHearingRecitation) ?? false,
            isRecitationAvailable: isRecitationAvailable,
            revealedWords: revealedWords,
            revealedThrough: revealedThrough
        )
    }

    /// While the model loads nothing is heard yet, so the text stays readable (`isTakeActive` in RN's
    /// `recitationTrackingStore.ts`); the toolbar already counts that phase as an active take.
    nonisolated static func isHearingRecitation(_ phase: HifzRecitationPhase) -> Bool {
        phase == .listening || phase == .paused
    }

    /// For the hidden-text mask only.
    private var canHideRecitationText: Bool {
        (hifzController?.uiState.phase).map(Self.isHearingRecitation) ?? false
    }

    private var isRecitationListening: Bool {
        hifzController?.uiState.phase.isTakeActive ?? false
    }

    private var recitationRevealedThrough: HifzRevealedThrough? {
        guard isRecitationListening else { return nil }
        return hifzController?.uiState.revealedThrough
    }

    /// The verse the take is on: banded on the pages and followed by the list, in the player's place.
    private var recitedVerse: VerseKey? {
        guard let ui = hifzController?.uiState else { return nil }
        return RecitationFollow.recitedVerse(
            words: ui.words,
            revealedThrough: ui.revealedThrough,
            attempted: ui.summary.attempted,
            isLocked: ui.isLocked,
            isTakeActive: isRecitationListening
        )
    }

    /// The verse the toolbar names: the recited one, or the one expected before anything is heard.
    private func recitationPlace(_ ui: HifzUiState) -> VerseKey? {
        if let recitedVerse { return recitedVerse }
        let word = ui.words.first { $0.status == .current } ?? ui.words.first
        return word.map { VerseKey(surah: $0.surah, ayah: $0.ayah) }
    }

    private var recitationStatusBanner: String? {
        guard let ctrl = hifzController, isRecitationListening else { return nil }
        let ui = ctrl.uiState
        if ui.phase == .loadingEngine {
            return RecitationL10n.tr(
                "reader:recitation.gettingReady",
                engine: engine,
                language: language,
                en: "Getting ready…",
                ar: "جارٍ التجهيز…"
            )
        }
        if ui.phase == .paused {
            if ui.isHeld {
                return language == .ar ? "تم إيقاف التلاوة مؤقتًا" : "Recitation held"
            }
            return RecitationL10n.tr(
                "reader:recitation.paused",
                engine: engine,
                language: language,
                en: "Paused until the call or audio ends…",
                ar: "متوقف مؤقتًا حتى ينتهي الاتصال أو الصوت…"
            )
        }
        if ui.phase == .listening && !ui.isLocked {
            return RecitationL10n.tr(
                "reader:recitation.findingPlace",
                engine: engine,
                language: language,
                en: "Finding your place…",
                ar: "جارٍ تحديد موضعك…"
            )
        }
        let place = recitationPlace(ui)
        let positionLabel: String = {
            if let w = place {
                let surahMeta = store.surahs.first { $0.id == w.surah }
                let surahName: String = {
                    if let meta = surahMeta {
                        let candidate = language == .ar ? meta.nameArabic : meta.name
                        if !candidate.isEmpty { return candidate }
                    }
                    let num = RecitationL10n.formatNumber(Int(w.surah), engine: engine, language: language)
                    return language == .ar ? "سورة \(num)" : "Surah \(num)"
                }()
                let surahStr = RecitationL10n.formatNumber(Int(w.surah), engine: engine, language: language)
                let ayahStr = RecitationL10n.formatNumber(Int(w.ayah), engine: engine, language: language)
                return "\(surahName) \(surahStr):\(ayahStr)"
            }
            return RecitationL10n.tr(
                "sheets:whichAyah.following",
                engine: engine,
                language: language,
                en: "Following the recitation",
                ar: "يتابع التلاوة"
            )
        }()
        let markCount = activeRecitationMarks.count
        if markCount > 0 {
            let countStr = RecitationL10n.formatNumber(markCount, engine: engine, language: language)
            return language == .ar
                ? "\(positionLabel) · \(countStr) للمراجعة"
                : "\(positionLabel) · \(countStr) to check"
        }
        return positionLabel
    }

    private func wireRecitationAutoPageTurn() {
        hifzController?.onAutoPageTurn = { [store, weak controller = hifzController] turn in
            guard store.currentPage != turn.toPage else { return }
            // Match RN `useMushafAutoPageTurn.ts:82-112`: live recitation always follows the
            // reader across pages, unless the recited ayah is already visible on the open page.
            if let layout = store.loadedPages[store.currentPage],
               layout.lines.contains(where: { line in
                   line.words.contains { $0.verseKey.surah == turn.surah && $0.verseKey.ayah == turn.ayah }
               }) {
                // The engine takes a turn it reports as done: name the page still open, so that it
                // reports the turn again once the recited ayah changes (`lastNavigatedPage`).
                controller?.setCurrentMushafPage(store.currentPage)
                return
            }
            store.onPageSettled(turn.toPage)
        }
    }

    #if DEBUG
    private func applyDebugRecitationSheetLaunchArgIfPresent() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-BayaanResetRecitationModels") {
            hifzController?.modelManager.deleteDownloadedModels()
        }
        guard let idx = args.firstIndex(of: "-BayaanOpenRecitationSheet"),
              idx + 1 < args.count
        else {
            return
        }
        switch args[idx + 1].lowercased() {
        case "intro":
            presentRecitationIntroSheet()
        case "mistake":
            store.openRecitationMistake(
                RecitationMistakeSelection(
                    surah: 1,
                    ayah: 1,
                    wordPosition: 2,
                    arabicText: "ٱللَّهِ",
                    kind: .wrong,
                    status: .mistake
                )
            )
        case "mistake-added":
            store.openRecitationMistake(
                RecitationMistakeSelection(
                    surah: 1,
                    ayah: 1,
                    wordPosition: 3,
                    arabicText: "",
                    kind: .added,
                    status: .mistake
                )
            )
        case "summary":
            store.openRecitationSummary(initialTab: .currentTake)
        case "history":
            store.openRecitationSummary(initialTab: .history)
        case "practice":
            store.openPracticeTarget(.singleAyah(VerseKey(surah: 1, ayah: 1), mode: .correction))
        case "which-ayah", "whichayah":
            store.openWhichAyah()
        default:
            break
        }
    }
    #endif

    private func handleToggleRecitation() {
        guard let ctrl = hifzController, store.isRecitationAvailable else { return }
        if isRecitationListening {
            handleStopRecitation()
            return
        }
        let modelState = ctrl.modelManager.refresh()
        if !modelState.isV1BundleReady {
            pendingStartAfterDownload = true
            presentRecitationIntroSheet()
            return
        }
        startPreparedFollowAlongOnCurrentPage(ctrl: ctrl)
    }

    /// Returns `true` iff `token` contains at least one Arabic base letter (filtering out standalone
    /// Uthmani waqf/pause marks like `ۖ`, `ۗ`, `ۘ`, `ۙ`, `ۚ`, `ۛ`, `ۜ`, `۞`, `۩`, and ayah-end medallions).
    public nonisolated static func containsArabicBaseLetter(_ token: Substring) -> Bool {
        token.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (v >= 0x0621 && v <= 0x063A)
                || (v >= 0x0641 && v <= 0x064A)
                || (v >= 0x066E && v <= 0x066F)
                || (v >= 0x0671 && v <= 0x06D3)
                || (v >= 0x06FA && v <= 0x06FF)
        }
    }

    /// Splits a Hafs verse string into canonical Quran words, excluding standalone Uthmani pause marks.
    public nonisolated static func tokenizeQuranWords(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace)
            .filter(containsArabicBaseLetter)
            .map(String.init)
    }

    /// Builds a cross-surah follow-along passage anchored at the current Mushaf page:
    /// - Prepends leading words of a split top-of-page ayah (`firstWord.position > 1`) so word indices align with Rust.
    /// - Extends by `extensionAyat` (default `PASSAGE_AYAT = 10`) ayahs **beyond** the last ayah on the page,
    ///   even on pages that already contain `>= 10` ayahs (e.g. Juz 29–30).
    /// - Excludes standalone Uthmani pause marks (`ۖ`..`ۜ`) so word counts stay synchronized with `ref-v3.json`.
    public nonisolated static func buildFollowAlongPassage(
        pageWords: [(verseKey: VerseKey, position: UInt16, text: String)],
        extensionAyat: Int = 10,
        fetchAyahWords: (_ verseKey: VerseKey) -> [String]
    ) -> [HifzPassageWord] {
        let filteredPageWords = pageWords.filter { containsArabicBaseLetter(Substring($0.text)) }
        guard let firstWord = filteredPageWords.first else { return [] }

        var passage: [HifzPassageWord] = []
        var seenCoords: Set<String> = []
        passage.reserveCapacity(filteredPageWords.count + extensionAyat * 8)

        // If the page begins mid-ayah (split ayah at top of page), prepend positions `1 ..< firstWord.position`
        // so `passage` matches Rust's `startFollowSessionV1(fromSurah, fromAyah)` starting at word 0.
        if firstWord.position > 1 {
            let leadingWords = fetchAyahWords(firstWord.verseKey)
            let needed = Int(firstWord.position - 1)
            for idx in 0..<min(needed, leadingWords.count) {
                let wInAyah = UInt16(idx)
                let coord = "\(firstWord.verseKey.surah):\(firstWord.verseKey.ayah):\(wInAyah)"
                if seenCoords.insert(coord).inserted {
                    passage.append(
                        HifzPassageWord(
                            surah: firstWord.verseKey.surah,
                            ayah: firstWord.verseKey.ayah,
                            wordInAyah: wInAyah,
                            arabicText: leadingWords[idx]
                        )
                    )
                }
            }
        }

        for w in filteredPageWords {
            let wInAyah = w.position > 0 ? w.position - 1 : 0
            let coord = "\(w.verseKey.surah):\(w.verseKey.ayah):\(wInAyah)"
            if seenCoords.insert(coord).inserted {
                passage.append(
                    HifzPassageWord(
                        surah: w.verseKey.surah,
                        ayah: w.verseKey.ayah,
                        wordInAyah: wInAyah,
                        arabicText: w.text
                    )
                )
            }
        }

        // Extend seamlessly by `extensionAyat` ayahs BEYOND the last ayah on the current page
        // (supporting cross-page auto-turn and cross-surah continuation on >= 10-ayah pages!).
        let lastKey = filteredPageWords.last?.verseKey ?? firstWord.verseKey
        var seenAyat = Set(filteredPageWords.map(\.verseKey))
        var cursorSurah = lastKey.surah
        var cursorAyah = lastKey.ayah
        var addedExtensionCount = 0

        while addedExtensionCount < extensionAyat {
            let maxAyahInSurah = QuranCatalog.verseCount(forSurah: cursorSurah)
            if cursorAyah < maxAyahInSurah {
                cursorAyah += 1
            } else if cursorSurah < 114 {
                cursorSurah += 1
                cursorAyah = 1
            } else {
                break
            }
            let nextKey = VerseKey(surah: cursorSurah, ayah: cursorAyah)
            if seenAyat.insert(nextKey).inserted {
                let words = fetchAyahWords(nextKey)
                if !words.isEmpty {
                    for (wIdx, tok) in words.enumerated() {
                        let wInAyah = UInt16(wIdx)
                        let coord = "\(nextKey.surah):\(nextKey.ayah):\(wInAyah)"
                        if seenCoords.insert(coord).inserted {
                            passage.append(
                                HifzPassageWord(
                                    surah: nextKey.surah,
                                    ayah: nextKey.ayah,
                                    wordInAyah: wInAyah,
                                    arabicText: tok
                                )
                            )
                        }
                    }
                } else {
                    let coord = "\(nextKey.surah):\(nextKey.ayah):0"
                    if seenCoords.insert(coord).inserted {
                        passage.append(
                            HifzPassageWord(
                                surah: nextKey.surah,
                                ayah: nextKey.ayah,
                                wordInAyah: 0,
                                arabicText: ""
                            )
                        )
                    }
                }
                addedExtensionCount += 1
            }
        }

        return passage
    }

    /// Builds a cross-surah follow-along passage (extending `PASSAGE_AYAT = 10` ayahs beyond the
    /// current Mushaf page across surah and page boundaries per `origin/develop`).
    ///
    /// Handles QCF V4 pages cleanly even before DK `loadedPages` finishes hydrating by falling back
    /// through `engine.loadPage(...)` and `store.qcfPages[page]` (hydrated with real Hafs Arabic text
    /// rather than QCF Private-Use-Area glyph codepoints).
    private func startPreparedFollowAlongOnCurrentPage(ctrl: IosRecitationController) {
        let page = store.currentPage
        let fetchAyahWords: (VerseKey) -> [String] = { nextKey in
            let text = (try? engine.verseArabicText(rewayah: .hafs, verseKey: nextKey)) ?? ""
            if !text.isEmpty {
                return HifzWordText.words(of: nextKey, in: text)
            }
            return engine.wbwForVerse(verseKey: nextKey, language: .en)
                .map(\.textUthmani)
                .filter { Self.containsArabicBaseLetter(Substring($0)) }
        }

        var currentPageWords = (store.loadedPages[page]?.lines ?? [])
            .flatMap(\.words)
            .filter { !$0.isAyahEnd }
            .map { (verseKey: $0.verseKey, position: $0.position, text: $0.text) }

        if currentPageWords.isEmpty,
           let fallbackLayout = try? engine.loadPage(script: store.script, rewayah: .hafs, pageNumber: page) {
            currentPageWords = fallbackLayout.lines
                .flatMap(\.words)
                .filter { !$0.isAyahEnd }
                .map { (verseKey: $0.verseKey, position: $0.position, text: $0.text) }
        }

        if currentPageWords.isEmpty,
           let qcfPage = store.qcfPages[page] ?? store.dataSource?.qcfGetPage(pageNumber: page) {
            var ayahWordsCache: [VerseKey: [String]] = [:]
            currentPageWords = qcfPage.lines
                .flatMap(\.words)
                .filter { !$0.isAyahEnd }
                .compactMap { word -> (verseKey: VerseKey, position: UInt16, text: String)? in
                    let vk = word.verseKey
                    let tokens: [String]
                    if let cached = ayahWordsCache[vk] {
                        tokens = cached
                    } else {
                        let fetched = fetchAyahWords(vk)
                        ayahWordsCache[vk] = fetched
                        tokens = fetched
                    }
                    let idx = Int(word.position > 0 ? word.position - 1 : 0)
                    guard tokens.indices.contains(idx) else { return nil }
                    return (verseKey: vk, position: word.position, text: tokens[idx])
                }
        }

        let passage = Self.buildFollowAlongPassage(
            pageWords: currentPageWords,
            extensionAyat: 10,
            fetchAyahWords: fetchAyahWords
        )
        guard !passage.isEmpty else {
            store.showToast(
                title: RecitationL10n.tr(
                    "reader:recitation.stoppedTitle",
                    engine: engine,
                    language: language,
                    en: "Recitation stopped",
                    ar: "توقفت المتابعة"
                ),
                message: RecitationL10n.tr(
                    "reader:mushaf.pageLoadFailed",
                    engine: engine,
                    language: language,
                    en: "Unable to load this page.",
                    ar: "تعذّر تحميل هذه الصفحة."
                ),
                preset: .error
            )
            return
        }

        let pageStr = RecitationL10n.formatNumber(Int(page), engine: engine, language: language)
        let passageTitle = RecitationL10n.tr(
            "reader:search.pageWithSurah",
            params: [
                TranslationParam(key: "page", value: pageStr),
                TranslationParam(key: "surah", value: surahTitle),
            ],
            engine: engine,
            language: language,
            en: "Page {{page}} · {{surah}}",
            ar: "صفحة {{page}} · {{surah}}"
        )

        var seenPageAyat: Set<VerseKey> = []
        var pageAyat: [VerseKey] = []
        for word in currentPageWords {
            if seenPageAyat.insert(word.verseKey).inserted {
                pageAyat.append(word.verseKey)
            }
        }

        ctrl.setCheckMistakesEnabled(store.recitationCheckMistakes)
        ctrl.setMistakeHapticsEnabled(store.recitationMistakeHaptics)
        ctrl.prepareFreeRecitation(
            title: passageTitle,
            hint: pageAyat.first,
            pageAyat: pageAyat,
            fallbackPassageWords: passage,
            hideText: store.recitationHideText,
            currentPage: page,
            script: store.script
        )
        ctrl.startRecitation()
    }

    private func handleStopRecitation() {
        hifzController?.stopRecitation(reason: .user)
    }

    private var recitationWordStatuses: [String: HifzWordStatus] {
        guard let ui = hifzController?.uiState else { return [:] }
        return RecitationFollow.wordStatuses(
            words: ui.words,
            recitedVerse: recitedVerse,
            isLocked: ui.isLocked,
            isTakeActive: isRecitationListening,
            checksMistakes: ui.activeTakeChecksMistakes
        )
    }

    /// Pure visibility resolver strictly mirroring Rust `HifzSession::visibility_of` (`session.rs:284-296`):
    /// NEVER reveals unrecited `.current` or `.pending` words when `recitationHideText` is active!
    public nonisolated static func computeRecitationRevealedWords(
        words: [HifzWordState],
        revealedThrough: HifzRevealedThrough?
    ) -> Set<String> {
        var set: Set<String> = []
        for w in words {
            let pos1 = w.wordPosition1Based
            let revealedByCursor: Bool = {
                guard let t = revealedThrough else { return false }
                if w.surah != t.surah { return w.surah < t.surah }
                if w.ayah != t.ayah { return w.ayah < t.ayah }
                return pos1 <= t.position
            }()
            if revealedByCursor || w.peeked || w.visibility == .visible || w.status == .revealed || w.status == .mistake || w.status == .skipped {
                set.insert("\(w.surah):\(w.ayah):\(pos1)")
            }
        }
        return set
    }

    private var recitationRevealedWords: Set<String> {
        guard let ctrl = hifzController else { return [] }
        let ui = ctrl.uiState
        return Self.computeRecitationRevealedWords(words: ui.words, revealedThrough: ui.revealedThrough)
    }

    private var activeRecitationMarks: [RecitationMistakeSelection] {
        guard let ctrl = hifzController else { return [] }
        let ui = ctrl.uiState
        guard ui.activeTakeChecksMistakes else { return [] }
        guard isRecitationListening || ui.summary.attempted > 0 || !ui.activeMarks.isEmpty else { return [] }
        var marks: [RecitationMistakeSelection] = []

        // Prefer canonical Rust `active_marks()` (supports Missed, Wrong, AND Added marks with lifecycle status)
        for m in ui.activeMarks {
            let pos1 = m.wordPosition1Based
            let wordState = ui.words.first {
                $0.surah == m.surah && $0.ayah == m.ayah && $0.wordPosition1Based == pos1
            }
            marks.append(
                RecitationMistakeSelection(
                    surah: m.surah,
                    ayah: m.ayah,
                    wordPosition: pos1,
                    arabicText: m.kind == .added ? "" : (wordState?.arabicText ?? ""),
                    kind: m.kind,
                    status: m.status,
                    wordIndex: wordState?.index,
                    totalWords: m.totalWords,
                    takeId: ui.lastTakeId
                )
            )
        }

        // Supplement with word-level mistake/skipped statuses if not already present in `activeMarks`
        for w in ui.words where w.status == .mistake || w.status == .skipped {
            let kind: RecitationMarkKind = w.status == .skipped ? .missed : .wrong
            let pos1 = w.wordPosition1Based
            let sel = RecitationMistakeSelection(
                surah: w.surah,
                ayah: w.ayah,
                wordPosition: pos1,
                arabicText: w.arabicText,
                kind: kind,
                status: .mistake,
                wordIndex: w.index,
                takeId: ui.lastTakeId
            )
            if !marks.contains(where: { $0.id == sel.id }) {
                marks.append(sel)
            }
        }

        return marks
    }

    /// Whole-ayah recitation flags (`skippedAyah` / `similarAyah`, `useRecitationLineHighlights.ts:44-55`).
    private var recitationFlaggedAyahs: Set<VerseKey> {
        guard let ctrl = hifzController, isRecitationListening else { return [] }
        let ui = ctrl.uiState
        guard ui.activeTakeChecksMistakes else { return [] }
        return Set(ui.skippedAyahFlags.map { VerseKey(surah: $0.surah, ayah: $0.ayah) })
    }

    private func observeActiveTrackRewayahChange() {
        guard store.isAudioActive else {
            store.observePlayingTrackRewayah(resolvedRewayah: nil, isFallbackToHafs: false)
            return
        }
        let playing = playingRewayah
        store.observePlayingTrackRewayah(resolvedRewayah: playing.rewayah, isFallbackToHafs: playing.isFallback)
    }

    /// The reader's own player has no `currentTrack`: it names its catalogue stream instead.
    private var playingRecitationId: String? {
        player.mushafState.active ? player.mushafState.rewayatId : player.playbackState.currentTrack?.id
    }

    /// `rewayatId` and a track's `rewayahId` are the id of a catalogue stream, not a rewayah name.
    private var playingRewayah: (rewayah: RewayahId, isFallback: Bool) {
        let mushaf = player.mushafState
        let track = mushaf.active ? nil : player.playbackState.currentTrack
        let reciterId = mushaf.active ? (mushaf.reciterId ?? store.activeReciterId) : track?.reciterId
        let streamId = mushaf.active ? mushaf.rewayatId : track?.rewayahId
        if let reciterId, let streamId,
           let reciter = try? engine.reciter(id: reciterId),
           let stream = reciter.rewayat.first(where: { $0.id == streamId }) {
            return Self.shownRewayah(of: stream)
        }
        let resolved = player.resolvedRewayah(for: track)
        return (resolved.rewayah, resolved.isFallback)
    }

    /// The mushaf text a recitation is read with: Hafs when its own rewayah has none.
    nonisolated static func shownRewayah(of stream: CatalogRewayatStream) -> (rewayah: RewayahId, isFallback: Bool) {
        (stream.mushafRewayah ?? .hafs, stream.mushafRewayah == nil)
    }

    private func pageFrame(for pageNum: UInt16) -> some View {
        let isRecitationPage = pageNum == store.currentPage
        let mask = Self.resolveCanvasRecitationMask(
            hideTextSetting: store.recitationHideText,
            isRecitationActive: canHideRecitationText,
            isRecitationAvailable: store.isRecitationAvailable,
            revealedWords: recitationRevealedWords,
            revealedThrough: recitationRevealedThrough
        )
        return MushafPageFrameView(
            pageNumber: pageNum,
            pageLayout: store.loadedPages[pageNum],
            shapedPage: store.shapedPages[pageNum],
            decorations: store.pageDecorations[pageNum],
            rustTajweedSpans: store.pageTajweedSpans[pageNum] ?? [],
            rewayahDiffs: store.pageRewayahDiffs[pageNum],
            allahNameSpans: store.pageAllahNameSpans[pageNum] ?? [],
            allahNameWordKeys: store.allahNameHighlightEnabled ? (store.pageAllahNameWordKeys[pageNum] ?? []) : [],
            themeZebraVerses: store.showThemes ? (store.pageThemeZebraVerseKeys[pageNum] ?? []) : [],
            basmalaText: store.pageBasmalaTexts[pageNum],
            surahs: store.surahs,
            renderer: store.renderer,
            rewayah: store.rewayah,
            scriptOption: store.scriptOption,
            pageDesign: store.pageDesign,
            themeSpec: store.themeSpec,
            activePlayingVerse: store.activePlayingVerse,
            activeWordPosition: store.activeWordPosition,
            selectedVerse: store.selectedVerseForHighlight,
            selectedVerseKeys: store.selectedVerseKeysOnCanvas,
            searchHighlightedVerse: store.searchHighlightedVerse,
            searchHighlightedWordPosition: store.searchHighlightedWordPosition,
            searchHighlightedWords: store.searchHighlightedWords,
            searchHighlightedWordIds: store.searchHighlightedWordIds,
            highlightsByVerse: store.highlightsByVerse,
            bookmarkedVerses: store.bookmarkedVerses,
            verseBands: store.verseBands.reciting(recitedVerse),
            playingBasmalaSurah: store.playingBasmalaSurah,
            tajweedEnabled: store.effectiveTajweedEnabled,
            showRewayahDiffs: store.effectiveRewayahDiffsEnabled,
            allahNameHighlightEnabled: store.allahNameHighlightEnabled,
            allahNamePalette: store.allahNamePalette,
            arabicTextWeight: store.arabicTextWeight,
            symmetricEdges: isRegularWidth,
            enablePinchZoom: true,
            isCompactLandscape: isCompactLandscape,
            isCurrentPage: isRecitationPage,
            isChromeVisible: store.isChromeVisible && !store.isSearchMode,
            recitationWordStatuses: recitationWordStatuses,
            recitationMarks: activeRecitationMarks,
            recitationFlaggedAyahs: recitationFlaggedAyahs,
            recitationHideText: mask.hideText,
            recitationRevealedWords: mask.revealedWords,
            recitationRevealedThrough: mask.revealedThrough,
            dataSource: store.dataSource,
            downloadExecutor: store.downloadExecutor,
            onToggleChrome: {
                withAnimation(.easeInOut(duration: 0.30)) {
                    store.toggleImmersive()
                }
            },
            onTapRecitationMark: { mark in
                store.openRecitationMistake(mark)
            },
            onDragSelectStart: { wordId, vk in
                store.handleDragSelectStart(pageNumber: pageNum, wordId: wordId, fallbackVerseKey: vk)
            },
            onDragSelectUpdate: { wordId, _ in
                store.handleDragSelectUpdate(pageNumber: pageNum, currentWordId: wordId)
            },
            onDragSelectEnd: {
                store.handleDragSelectEnd()
            },
            onDragSelectCancel: {
                store.handleDragSelectCancel()
            },
            onViewportMeasured: { widthPx, fontSizePx in
                store.updateViewportMetrics(widthPx: widthPx, fontSizePx: fontSizePx)
            }
        )
        .environment(\.bayaanLanguage, language == .en ? store.language : language)
    }
}

/// "Microphone is off", with the way to Settings (`components/mushaf/RecitationMicButton.tsx`).
private struct MicOffAlert: ViewModifier {
    @Binding var message: String?
    let engine: any BayaanEngineProtocol
    let language: LanguageCode
    let openSettings: () -> Void

    func body(content: Content) -> some View {
        content.alert(title, isPresented: isPresented) {
            Button(notNow, role: .cancel) {}
            Button(open) { openSettings() }
        } message: {
            Text(message ?? "")
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    }

    private var title: String {
        tr("reader:recitation.micOffTitle", en: "Microphone is off", ar: "الميكروفون غير مفعّل")
    }

    private var notNow: String {
        tr("reader:recitation.notNow", en: "Not now", ar: "ليس الآن")
    }

    private var open: String {
        tr("reader:recitation.openSettings", en: "Open Settings", ar: "فتح الإعدادات")
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        RecitationL10n.tr(key, engine: engine, language: language, en: en, ar: ar)
    }
}

#if os(iOS)
// MARK: - Fixed-604-Page Lazy RTL `UICollectionView` Paging Host (`int_01_mushaf_page_turn`)

/// Observable container for non-store inputs shared across live Mushaf pager cells without
/// triggering `UICollectionView.reloadData()` or recreating `UIHostingController` instances.
@MainActor
@Observable
private final class MushafPagerRenderState {
    var language: LanguageCode
    var isRegularWidth: Bool
    var isCompactLandscape: Bool
    var isRecitationListening: Bool
    var recitationWordStatuses: [String: HifzWordStatus]
    var recitationMarks: [RecitationMistakeSelection]
    var recitationFlaggedAyahs: Set<VerseKey>
    var recitationRevealedWords: Set<String>
    var recitationRevealedThrough: HifzRevealedThrough?
    var recitedVerse: VerseKey?
    /// Set by the pager in the vertical scroll, `nil` for the paged pages.
    var continuousGeometry: ContinuousMushafGeometry?

    init(
        language: LanguageCode,
        isRegularWidth: Bool,
        isCompactLandscape: Bool,
        isRecitationListening: Bool,
        recitationWordStatuses: [String: HifzWordStatus],
        recitationMarks: [RecitationMistakeSelection],
        recitationFlaggedAyahs: Set<VerseKey>,
        recitationRevealedWords: Set<String>,
        recitationRevealedThrough: HifzRevealedThrough?,
        recitedVerse: VerseKey?
    ) {
        self.language = language
        self.isRegularWidth = isRegularWidth
        self.isCompactLandscape = isCompactLandscape
        self.isRecitationListening = isRecitationListening
        self.recitationWordStatuses = recitationWordStatuses
        self.recitationMarks = recitationMarks
        self.recitationFlaggedAyahs = recitationFlaggedAyahs
        self.recitationRevealedWords = recitationRevealedWords
        self.recitationRevealedThrough = recitationRevealedThrough
        self.recitedVerse = recitedVerse
    }
}

@MainActor
@Observable
private final class MushafPagerCellState {
    var pageNumber: UInt16

    init(pageNumber: UInt16) {
        self.pageNumber = pageNumber
    }
}

private struct MushafPagedCellContentView: View {
    let store: MushafReaderStore
    let renderState: MushafPagerRenderState
    let cellState: MushafPagerCellState

    private var recitationMask: MushafReaderView.CanvasRecitationMask {
        MushafReaderView.resolveCanvasRecitationMask(
            hideTextSetting: store.recitationHideText,
            isRecitationActive: renderState.isRecitationListening,
            isRecitationAvailable: store.isRecitationAvailable,
            revealedWords: renderState.recitationRevealedWords,
            revealedThrough: renderState.recitationRevealedThrough
        )
    }

    var body: some View {
        Group {
            if let geometry = renderState.continuousGeometry {
                continuousPage(geometry)
            } else {
                framedPage
            }
        }
        .environment(\.bayaanLanguage, renderState.language)
    }

    private func continuousPage(_ geometry: ContinuousMushafGeometry) -> some View {
        MushafContinuousPageView(
            store: store,
            pageNumber: cellState.pageNumber,
            geometry: geometry,
            recitationWordStatuses: renderState.recitationWordStatuses,
            recitationMarks: renderState.recitationMarks,
            recitationFlaggedAyahs: renderState.recitationFlaggedAyahs,
            recitedVerse: renderState.recitedVerse,
            mask: recitationMask
        )
    }

    private var framedPage: some View {
        let pageNum = cellState.pageNumber
        let isRecitationPage = pageNum == store.currentPage
        let mask = recitationMask
        return MushafPageFrameView(
            pageNumber: pageNum,
            pageLayout: store.loadedPages[pageNum],
            shapedPage: store.shapedPages[pageNum],
            decorations: store.pageDecorations[pageNum],
            rustTajweedSpans: store.pageTajweedSpans[pageNum] ?? [],
            rewayahDiffs: store.pageRewayahDiffs[pageNum],
            allahNameSpans: store.pageAllahNameSpans[pageNum] ?? [],
            allahNameWordKeys: store.allahNameHighlightEnabled ? (store.pageAllahNameWordKeys[pageNum] ?? []) : [],
            themeZebraVerses: store.showThemes ? (store.pageThemeZebraVerseKeys[pageNum] ?? []) : [],
            basmalaText: store.pageBasmalaTexts[pageNum],
            surahs: store.surahs,
            renderer: store.renderer,
            rewayah: store.rewayah,
            scriptOption: store.scriptOption,
            pageDesign: store.pageDesign,
            themeSpec: store.themeSpec,
            activePlayingVerse: store.activePlayingVerse,
            activeWordPosition: store.activeWordPosition,
            selectedVerse: store.selectedVerseForHighlight,
            selectedVerseKeys: store.selectedVerseKeysOnCanvas,
            searchHighlightedVerse: store.searchHighlightedVerse,
            searchHighlightedWordPosition: store.searchHighlightedWordPosition,
            searchHighlightedWords: store.searchHighlightedWords,
            searchHighlightedWordIds: store.searchHighlightedWordIds,
            highlightsByVerse: store.highlightsByVerse,
            bookmarkedVerses: store.bookmarkedVerses,
            verseBands: store.verseBands.reciting(renderState.recitedVerse),
            playingBasmalaSurah: store.playingBasmalaSurah,
            tajweedEnabled: store.effectiveTajweedEnabled,
            showRewayahDiffs: store.effectiveRewayahDiffsEnabled,
            allahNameHighlightEnabled: store.allahNameHighlightEnabled,
            allahNamePalette: store.allahNamePalette,
            arabicTextWeight: store.arabicTextWeight,
            symmetricEdges: renderState.isRegularWidth,
            enablePinchZoom: true,
            isCompactLandscape: renderState.isCompactLandscape,
            isCurrentPage: isRecitationPage,
            isChromeVisible: store.isChromeVisible && !store.isSearchMode,
            recitationWordStatuses: renderState.recitationWordStatuses,
            recitationMarks: renderState.recitationMarks,
            recitationFlaggedAyahs: renderState.recitationFlaggedAyahs,
            recitationHideText: mask.hideText,
            recitationRevealedWords: mask.revealedWords,
            recitationRevealedThrough: mask.revealedThrough,
            dataSource: store.dataSource,
            downloadExecutor: store.downloadExecutor,
            onToggleChrome: {
                withAnimation(.easeInOut(duration: 0.30)) {
                    store.toggleImmersive()
                }
            },
            onTapRecitationMark: { mark in
                store.openRecitationMistake(mark)
            },
            onDragSelectStart: { wordId, vk in
                store.handleDragSelectStart(pageNumber: pageNum, wordId: wordId, fallbackVerseKey: vk)
            },
            onDragSelectUpdate: { wordId, _ in
                store.handleDragSelectUpdate(pageNumber: pageNum, currentWordId: wordId)
            },
            onDragSelectEnd: {
                store.handleDragSelectEnd()
            },
            onDragSelectCancel: {
                store.handleDragSelectCancel()
            },
            onViewportMeasured: { widthPx, fontSizePx in
                store.updateViewportMetrics(widthPx: widthPx, fontSizePx: fontSizePx)
            }
        )
    }
}

private final class MushafPagedPageCell: UICollectionViewCell {
    static let reuseIdentifier = "MushafPagedPageCell"
    private var cellState: MushafPagerCellState?
    private var hostingController: UIHostingController<MushafPagedCellContentView>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        contentView.insetsLayoutMarginsFromSafeArea = false
        insetsLayoutMarginsFromSafeArea = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        pageNumber: UInt16,
        store: MushafReaderStore,
        renderState: MushafPagerRenderState,
        parent: UIViewController
    ) {
        if let cellState {
            if cellState.pageNumber != pageNumber {
                cellState.pageNumber = pageNumber
            }
            return
        }
        let state = MushafPagerCellState(pageNumber: pageNumber)
        let rootView = MushafPagedCellContentView(
            store: store,
            renderState: renderState,
            cellState: state
        )
        let host = UIHostingController(rootView: rootView)
        if #available(iOS 16.4, *) {
            host.safeAreaRegions = []
        }
        host.view.backgroundColor = .clear
        host.view.insetsLayoutMarginsFromSafeArea = false
        host.view.translatesAutoresizingMaskIntoConstraints = false

        parent.addChild(host)
        contentView.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: contentView.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
        host.didMove(toParent: parent)

        self.cellState = state
        self.hostingController = host
    }
}

private final class MushafPagedReaderController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let store: MushafReaderStore
    private let renderState: MushafPagerRenderState
    private var totalPages: Int
    private var currentPage: UInt16
    private var isVerticalScroll: Bool
    private var jumpNonce: UInt64
    private var isUserInteracting: Bool = false
    private var isReconfiguringLayout: Bool = false
    private var hasAppliedInitialOffset: Bool = false
    private var lastLayoutSize: CGSize = .zero
    private var flowLayout: UICollectionViewFlowLayout!
    private var collectionView: UICollectionView!

    init(
        store: MushafReaderStore,
        renderState: MushafPagerRenderState,
        totalPages: UInt16,
        initialPage: UInt16,
        isVerticalScroll: Bool = false
    ) {
        self.store = store
        self.renderState = renderState
        let clampedTotal = max(1, Int(totalPages))
        self.totalPages = clampedTotal
        self.currentPage = min(max(1, initialPage), UInt16(clampedTotal))
        self.isVerticalScroll = isVerticalScroll
        self.jumpNonce = store.jumpNonce
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.insetsLayoutMarginsFromSafeArea = false

        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = isVerticalScroll ? .vertical : .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        layout.sectionInset = .zero
        layout.estimatedItemSize = .zero
        self.flowLayout = layout

        let cv = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        cv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cv.backgroundColor = .clear
        // Fixed physical LTR index space:
        // - Horizontal mode uses reversed RTL page mapping (`index = totalPages - page`), so Page 1 sits
        //   rightmost (`index 603`) and swiping left-to-right advances deterministically to Page 2.
        // - Vertical mode uses ascending page mapping (`index = page - 1`), so scrolling downward advances
        //   naturally from Page 1 -> Page 2 -> ... -> Page 604.
        cv.semanticContentAttribute = .forceLeftToRight
        // The vertical scroll runs on and rests anywhere; only the horizontal pager snaps.
        cv.isPagingEnabled = !isVerticalScroll
        cv.isPrefetchingEnabled = false
        cv.isDirectionalLockEnabled = true
        cv.alwaysBounceVertical = isVerticalScroll
        cv.alwaysBounceHorizontal = !isVerticalScroll
        cv.showsHorizontalScrollIndicator = false
        cv.showsVerticalScrollIndicator = false
        cv.contentInsetAdjustmentBehavior = .never
        cv.insetsLayoutMarginsFromSafeArea = false
        cv.dataSource = self
        cv.delegate = self
        cv.register(MushafPagedPageCell.self, forCellWithReuseIdentifier: MushafPagedPageCell.reuseIdentifier)
        view.addSubview(cv)
        self.collectionView = cv
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let boundsSize = view.bounds.size
        guard boundsSize.width > 0, boundsSize.height > 0 else { return }
        if boundsSize != lastLayoutSize || !hasAppliedInitialOffset {
            isReconfiguringLayout = true
            defer { isReconfiguringLayout = false }
            lastLayoutSize = boundsSize
            updateContinuousGeometry()
            flowLayout.invalidateLayout()
            collectionView.frame = view.bounds
            collectionView.layoutIfNeeded()
            applyPageOffset(currentPage)
            hasAppliedInitialOffset = true
        }
    }

    private func indexForPage(_ page: UInt16) -> Int {
        let clamped = min(max(1, Int(page)), totalPages)
        return isVerticalScroll ? (clamped - 1) : (totalPages - clamped)
    }

    private func pageForIndex(_ index: Int) -> UInt16 {
        let clamped = min(max(0, index), totalPages - 1)
        return isVerticalScroll ? UInt16(clamped + 1) : UInt16(totalPages - clamped)
    }

    /// Sizes the vertical scroll's pages for the view as it is now. The safe area is read here only:
    /// hiding the status bar must not move the text.
    private func updateContinuousGeometry() {
        guard isVerticalScroll, view.bounds.width > 0, view.bounds.height > 0 else {
            renderState.continuousGeometry = nil
            return
        }
        let insets = view.window?.safeAreaInsets ?? view.safeAreaInsets
        renderState.continuousGeometry = ContinuousMushafGeometry(
            viewport: view.bounds.size,
            safeTop: insets.top,
            safeBottom: insets.bottom,
            safeLeft: insets.left,
            safeRight: insets.right,
            isTablet: BayaanScale.isTablet,
            topGap: BayaanScale.vs(60),
            bottomGap: BayaanScale.vs(80)
        )
    }

    /// The page the vertical scroll shows now.
    private func visibleContinuousPage() -> UInt16? {
        let viewport = collectionView.bounds
        let pages = (flowLayout.layoutAttributesForElements(in: viewport) ?? []).map { item in
            (page: pageForIndex(item.indexPath.item), top: item.frame.minY, bottom: item.frame.maxY)
        }
        return ContinuousMushafGeometry.currentPage(
            among: pages,
            viewportTop: viewport.minY,
            viewportHeight: viewport.height
        )
    }

    private func applyPageOffset(_ page: UInt16) {
        if isVerticalScroll {
            let indexPath = IndexPath(item: indexForPage(page), section: 0)
            guard let item = flowLayout.layoutAttributesForItem(at: indexPath) else { return }
            let targetY = ContinuousMushafGeometry.scrollOffset(
                toPage: page,
                pageTop: item.frame.minY,
                contentHeight: flowLayout.collectionViewContentSize.height,
                viewportHeight: collectionView.bounds.height
            )
            if abs(collectionView.contentOffset.y - targetY) > 0.5 || abs(collectionView.contentOffset.x) > 0.5 {
                collectionView.setContentOffset(CGPoint(x: 0, y: targetY), animated: false)
            }
        } else {
            let w = collectionView.bounds.width
            guard w > 0 else { return }
            let targetX = CGFloat(indexForPage(page)) * w
            if abs(collectionView.contentOffset.x - targetX) > 0.5 || abs(collectionView.contentOffset.y) > 0.5 {
                collectionView.setContentOffset(CGPoint(x: targetX, y: 0), animated: false)
            }
        }
    }

    func sync(
        language: LanguageCode,
        totalPages: UInt16,
        targetPage: UInt16,
        jumpNonce: UInt64,
        isScrollEnabled: Bool,
        isVerticalScroll: Bool,
        isRegularWidth: Bool,
        isCompactLandscape: Bool,
        isRecitationListening: Bool,
        recitationWordStatuses: [String: HifzWordStatus],
        recitationMarks: [RecitationMistakeSelection],
        recitationFlaggedAyahs: Set<VerseKey>,
        recitationRevealedWords: Set<String>,
        recitationRevealedThrough: HifzRevealedThrough?,
        recitedVerse: VerseKey?
    ) {
        if renderState.language != language { renderState.language = language }
        if renderState.isRegularWidth != isRegularWidth { renderState.isRegularWidth = isRegularWidth }
        if renderState.isCompactLandscape != isCompactLandscape { renderState.isCompactLandscape = isCompactLandscape }
        if renderState.isRecitationListening != isRecitationListening { renderState.isRecitationListening = isRecitationListening }
        if renderState.recitationWordStatuses != recitationWordStatuses { renderState.recitationWordStatuses = recitationWordStatuses }
        if renderState.recitationMarks != recitationMarks { renderState.recitationMarks = recitationMarks }
        if renderState.recitationFlaggedAyahs != recitationFlaggedAyahs { renderState.recitationFlaggedAyahs = recitationFlaggedAyahs }
        if renderState.recitationRevealedWords != recitationRevealedWords { renderState.recitationRevealedWords = recitationRevealedWords }
        if renderState.recitationRevealedThrough != recitationRevealedThrough { renderState.recitationRevealedThrough = recitationRevealedThrough }
        if renderState.recitedVerse != recitedVerse { renderState.recitedVerse = recitedVerse }

        if let cv = collectionView, cv.isScrollEnabled != isScrollEnabled {
            cv.isScrollEnabled = isScrollEnabled
        }

        let nextTotal = max(1, Int(totalPages))
        let clampedTarget = min(max(1, targetPage), UInt16(nextTotal))
        let directionChanged = self.isVerticalScroll != isVerticalScroll
        let totalChanged = nextTotal != self.totalPages
        let jumped = jumpNonce != self.jumpNonce
        self.jumpNonce = jumpNonce

        if directionChanged || totalChanged {
            isReconfiguringLayout = true
            defer { isReconfiguringLayout = false }
            self.isVerticalScroll = isVerticalScroll
            self.totalPages = nextTotal
            self.isUserInteracting = false
            self.currentPage = clampedTarget
            if let layout = flowLayout, let cv = collectionView {
                layout.scrollDirection = isVerticalScroll ? .vertical : .horizontal
                cv.alwaysBounceVertical = isVerticalScroll
                cv.alwaysBounceHorizontal = !isVerticalScroll
                cv.isPagingEnabled = !isVerticalScroll
                updateContinuousGeometry()
                layout.invalidateLayout()
                cv.reloadData()
                if hasAppliedInitialOffset {
                    cv.layoutIfNeeded()
                    applyPageOffset(clampedTarget)
                }
            }
            return
        }

        let activelyDragging = isUserInteracting
            && (collectionView?.isDragging == true || collectionView?.isDecelerating == true)
        // In the vertical scroll a jump also lands on the page already current, at its first line
        // (RN `scrollToPage`), and stops a scroll still running.
        let turned = !activelyDragging && clampedTarget != currentPage
        if turned || (jumped && isVerticalScroll) {
            isUserInteracting = false
            currentPage = clampedTarget
            if hasAppliedInitialOffset {
                applyPageOffset(clampedTarget)
            }
        }
    }

    // MARK: - UICollectionViewDataSource

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        totalPages
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: MushafPagedPageCell.reuseIdentifier,
            for: indexPath
        ) as! MushafPagedPageCell
        let page = pageForIndex(indexPath.item)
        cell.configure(pageNumber: page, store: store, renderState: renderState, parent: self)
        return cell
    }

    // MARK: - UICollectionViewDelegateFlowLayout

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        guard let geometry = renderState.continuousGeometry else { return collectionView.bounds.size }
        let height = geometry.height(ofPage: pageForIndex(indexPath.item))
        return CGSize(width: collectionView.bounds.width, height: height)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        insetForSectionAt section: Int
    ) -> UIEdgeInsets {
        guard let geometry = renderState.continuousGeometry else { return .zero }
        return UIEdgeInsets(top: geometry.topInset, left: 0, bottom: geometry.bottomInset, right: 0)
    }

    // MARK: - UIScrollViewDelegate

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        isUserInteracting = true
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isReconfiguringLayout,
              hasAppliedInitialOffset,
              isUserInteracting || scrollView.isDragging || scrollView.isDecelerating
        else {
            return
        }
        guard let midpointPage = pageUnderScroll(scrollView) else { return }
        if midpointPage != currentPage {
            currentPage = midpointPage
            store.onPageSettled(midpointPage)
        }
    }

    private func pageUnderScroll(_ scrollView: UIScrollView) -> UInt16? {
        if isVerticalScroll { return visibleContinuousPage() }
        let width = scrollView.bounds.width
        guard width > 0 else { return nil }
        return pageForIndex(Int((scrollView.contentOffset.x / width).rounded()))
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            finishPageSettle(scrollView)
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        finishPageSettle(scrollView)
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        finishPageSettle(scrollView)
    }

    /// A tap on the status bar scrolls the vertical Mushaf to its top.
    func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
        finishPageSettle(scrollView)
    }

    /// Reports the page the scroll came to rest on; the offset stays where the reader left it.
    private func finishPageSettle(_ scrollView: UIScrollView) {
        guard !isReconfiguringLayout else { return }
        isUserInteracting = false
        guard let settledPage = pageUnderScroll(scrollView) else { return }
        if settledPage != currentPage || store.currentPage != settledPage {
            currentPage = settledPage
            store.onPageSettled(settledPage)
        }
    }
}

private struct MushafPagedCollectionHost: UIViewControllerRepresentable {
    let store: MushafReaderStore
    let language: LanguageCode
    let currentPage: UInt16
    let jumpNonce: UInt64
    let totalPages: UInt16
    let isScrollEnabled: Bool
    let isVerticalScroll: Bool
    let isRegularWidth: Bool
    let isCompactLandscape: Bool
    let isRecitationListening: Bool
    let recitationWordStatuses: [String: HifzWordStatus]
    let recitationMarks: [RecitationMistakeSelection]
    let recitationFlaggedAyahs: Set<VerseKey>
    let recitationRevealedWords: Set<String>
    let recitationRevealedThrough: HifzRevealedThrough?
    let recitedVerse: VerseKey?

    func makeUIViewController(context: Context) -> MushafPagedReaderController {
        let state = MushafPagerRenderState(
            language: language,
            isRegularWidth: isRegularWidth,
            isCompactLandscape: isCompactLandscape,
            isRecitationListening: isRecitationListening,
            recitationWordStatuses: recitationWordStatuses,
            recitationMarks: recitationMarks,
            recitationFlaggedAyahs: recitationFlaggedAyahs,
            recitationRevealedWords: recitationRevealedWords,
            recitationRevealedThrough: recitationRevealedThrough,
            recitedVerse: recitedVerse
        )
        return MushafPagedReaderController(
            store: store,
            renderState: state,
            totalPages: totalPages,
            initialPage: currentPage,
            isVerticalScroll: isVerticalScroll
        )
    }

    func updateUIViewController(_ uiViewController: MushafPagedReaderController, context: Context) {
        uiViewController.sync(
            language: language,
            totalPages: totalPages,
            targetPage: currentPage,
            jumpNonce: jumpNonce,
            isScrollEnabled: isScrollEnabled,
            isVerticalScroll: isVerticalScroll,
            isRegularWidth: isRegularWidth,
            isCompactLandscape: isCompactLandscape,
            isRecitationListening: isRecitationListening,
            recitationWordStatuses: recitationWordStatuses,
            recitationMarks: recitationMarks,
            recitationFlaggedAyahs: recitationFlaggedAyahs,
            recitationRevealedWords: recitationRevealedWords,
            recitationRevealedThrough: recitationRevealedThrough,
            recitedVerse: recitedVerse
        )
    }
}
#endif
