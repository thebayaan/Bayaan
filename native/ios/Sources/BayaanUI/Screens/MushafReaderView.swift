import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Asks the opened reader for its playback options, with the target's verse as the start: Repeat on a
/// verse of the full player (`handlePlayerRepeat`, `VerseActionsSheet.tsx`).
public struct MushafPlayerOptionsRequest: Equatable, Sendable {
    /// Reciter and recording (`AudioTrack.rewayahId`) of the player's track.
    public let reciterId: String?
    public let rewayahId: String?
    /// The verse picked in the player as its rewayah numbers it ("S:A"); `nil` for Hafs.
    public let unitKey: String?

    public init(reciterId: String?, rewayahId: String?, unitKey: String? = nil) {
        self.reciterId = reciterId
        self.rewayahId = rewayahId
        self.unitKey = unitKey
    }
}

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
    public let playerOptions: MushafPlayerOptionsRequest?

    public init(
        id: UUID = UUID(),
        page: UInt16? = nil,
        verseKey: VerseKey? = nil,
        anchor: String? = nil,
        focusWord: UInt16? = nil,
        rewayahHint: RewayahId? = nil,
        flashWords: [UInt16] = [],
        surahId: UInt16? = nil,
        playerOptions: MushafPlayerOptionsRequest? = nil
    ) {
        self.id = id
        self.page = page
        self.verseKey = verseKey
        self.anchor = anchor
        self.focusWord = focusWord
        self.rewayahHint = rewayahHint
        self.flashWords = flashWords
        self.surahId = surahId
        self.playerOptions = playerOptions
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
    @Environment(\.bayaanTheme) var bayaanTheme
    @Environment(\.bayaanPalette) private var palette
    @Environment(\.bayaanLanguage) var language
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.bayaanSheetCoordinator) var sheetCoordinator
    @Environment(\.bayaanCatalogRevision) var catalogRevision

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

    @State var store: MushafReaderStore
    @State var recitationAnnouncer = RecitationMarkAnnouncer()
    @State var keyboardLayerOwner = UUID()
    @State var showQuickJump: Bool = false
    @State var quickJumpFocusesSearch: Bool = false
    /// Opens tall: the places to return to leave the browse lists no room at half height.
    @State var quickJumpDetent: PresentationDetent = .large
    @State var showSettings: Bool = false
    @State var showAudioOptions: Bool = false
    @State var showAmbientSheet: Bool = false
    @State var showTilawaDownloadSheet: Bool = false
    @State var pendingStartAfterDownload: Bool = false
    @State var pendingJumpVerseTarget: VerseKey? = nil
    /// The verse sheet asked to play with no reciter chosen: the playback options open once it has closed.
    @State var opensPlaybackOptionsNext = false
    /// The root result to show once the verse sheet has closed.
    @State var pendingWordTarget: (verseKey: VerseKey, words: [UInt16])? = nil
    @State var isDualSpreadVisible: Bool = false
    @State var micOffMessage: String?
    @Environment(\.openURL) var openURL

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

    var surahTitle: String {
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

    var isCompactLandscape: Bool {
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
                    // A phone's paged verse list has the top one too; its vertical list lies on plain paper.
                    if (store.readingMode == .classicPage && !isContinuousScroll && (showDualSpread || !isTabletLandscape))
                        || (store.readingMode == .verseByVerse && !store.isVerticalScroll && !BayaanScale.isTablet) {
                        classicScrollEdgeVeil(theme: theme, isSpread: showDualSpread)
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
                        isMainAudioPlaying: store.isAnyRecitationPlaying,
                        onSyncThemeMode: { mappedMode in
                            themeMode = mappedMode
                        },
                        onOpenAmbientSheet: {
                            presentAmbientSheet()
                        },
                        onNavigateBack: onNavigateBack,
                        onOpenQuickJump: { openQuickJump(focusingSearch: false) },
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

                if let toast = store.activeToast, !store.isToastInSettingsSheet {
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
                        onOpenSearch: { openQuickJump(focusingSearch: true) },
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

    private func resolvedWindowSafeTop() -> CGFloat {
        BayaanWindowInsets.shared.top
    }

    /// An iPad book page fades into the backdrop at its bottom edge too; other pages only soften.
    private func bottomVeilStops(
        backdrop: Color?,
        cardColor: Color,
        cardAlpha: Double,
        isDark: Bool
    ) -> [Gradient.Stop] {
        guard let backdrop else {
            return [
                .init(color: cardColor.opacity(0.0), location: 0.0),
                .init(color: cardColor.opacity(cardAlpha), location: 0.35),
                .init(color: cardColor.opacity(cardAlpha), location: 1.0),
            ]
        }
        let alphas: [Double] = isDark ? [0.0, 0.10, 0.28, 0.50, 0.65] : [0.0, 0.12, 0.35, 0.60, 0.75]
        let locations: [CGFloat] = [0.0, 0.22, 0.50, 0.78, 1.0]
        return zip(alphas, locations).map { Gradient.Stop(color: backdrop.opacity($0), location: $1) }
    }

    @ViewBuilder
    private func classicScrollEdgeVeil(theme: MushafReadingThemeSpec, isSpread: Bool) -> some View {
        let isBook = store.pageDesign == .book
        let cardColor = theme.pageSurface(isBookLayout: isBook)
        let topVeilColor = isBook ? theme.edgeBackground : cardColor
        let veilAlpha: Double = theme.isDark ? 0.22 : 0.17
        let safeTop = resolvedWindowSafeTop()
        let verticalAnchor = isBook ? max(safeTop, BayaanScale.isTablet ? 12 : 0) : 0
        let isRightPage = store.currentPage % 2 == 1
        // The top fade of a book page has the backdrop's own colour and runs the full width. The bottom
        // one has the card's colour, so on a single page it keeps to the card and its rounded corner.
        let hasSideInsets = isBook && !isSpread
        let sideInset: CGFloat = hasSideInsets ? 14 : 0
        let isPad = MushafReaderLayout.isPad
        let heights = MushafReaderLayout.veilHeights(isPad: isPad, isTabletWindow: BayaanScale.isTablet)
        let bottomStops = bottomVeilStops(
            backdrop: isPad && isBook ? topVeilColor : nil,
            cardColor: cardColor,
            cardAlpha: veilAlpha,
            isDark: theme.isDark
        )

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
            .frame(height: heights.top)
            .padding(.top, verticalAnchor)

            Spacer(minLength: 0)

            // The verse list has its own bottom fade inside its card.
            if store.readingMode != .verseByVerse {
                LinearGradient(
                    stops: bottomStops,
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: heights.bottom)
                // The clip needs more than the fade's height to keep the card's 40pt corner.
                .frame(height: 128, alignment: .bottom)
                .clipShape(UnevenRoundedRectangle(
                    bottomLeadingRadius: hasSideInsets && !isPad && !isRightPage ? 40 : 0,
                    bottomTrailingRadius: hasSideInsets && !isPad && isRightPage ? 40 : 0,
                    style: .continuous
                ))
                .padding(.bottom, verticalAnchor)
                .padding(.leading, isPad || !hasSideInsets ? sideInset : (isRightPage ? 0 : 4))
                .padding(.trailing, isPad || !hasSideInsets ? sideInset : (isRightPage ? 4 : 0))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .ignoresSafeArea()
    }
}
