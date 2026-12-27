import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// Full 1:1 Production Bayaan Audio Player (`PlayerContent/index.tsx` + `TabletPlayerLayout.tsx` +
/// `audio_contract_reference.json:766-855`):
///
/// - **Phone**:
///   - Edge-to-edge follow-along `PlayerQuranView` (or `PlayerUploadPlaceholderView` or inline `PlayerQueueListView`)
///     with word-level & verse-level active sync + word long-press opening Word Study (`initialScreen: .words`,
///     and `wordStudyOnly: true` for unnumbered Fatiha Basmala `1:0` in Medinan/Basran rewayat).
///   - Tapping any verse card background toggles **300ms Immersive Mode** hiding Top Header & Bottom Controls.
///   - Floating `38pt` continuous frosted Top Header (`44pt` close | Surah calligraphy | `44pt` options).
///   - Floating `38pt` continuous frosted Bottom Controls: `TrackInfo` (50pt reciter avatar, title, reciter,
///     tappable rewayah switcher chip, 50pt Love button), forced-LTR Scrubber, forced-LTR 5-button Transport
///     (`-15s | Prev | Play/Pause | Next | +15s`), and exact **7 `ControlButtons`** using native `PlaybackSpeedMenu`
///     & `SleepTimerMenu` (`ListeningMenus.swift`).
/// - **iPad, or a short side of 600pt (`useResponsive.ts` `isTablet`)**:
///   - Adaptive `TabletPlayerLayout` (`< 900pt` stacked + floating `TransportCard`; `>= 900pt` split
///     `NowPlayingColumn` + switchable `Text | Queue | Reciters` panes with single-tree preservation).
/// - **Notices & Toasts**:
///   - Mounted `PlayerNoticesOverlayHost` rendering `PlaybackFailureNotice` (with Retry CTA), rewayah fallback,
///     playing-rewayah switch toasts, and untracked-surah notices.
@MainActor
enum FullPlayerSessionCache {
    struct Entry {
        var displayOptions: FullPlayerView.DisplayOptionsSnapshot?
        var mushafScript: MushafScript?
        var activeTranslationIds: [String]?
        var tajweedEnabled: Bool?
    }

    private static var entries: [ObjectIdentifier: Entry] = [:]

    private static func key(for engine: any BayaanEngineProtocol) -> ObjectIdentifier {
        ObjectIdentifier(engine as AnyObject)
    }

    static func entry(for engine: any BayaanEngineProtocol) -> Entry? {
        entries[key(for: engine)]
    }

    static func storeDisplayOptions(_ options: FullPlayerView.DisplayOptionsSnapshot, for engine: any BayaanEngineProtocol) {
        let k = key(for: engine)
        var e = entries[k] ?? Entry()
        e.displayOptions = options
        entries[k] = e
    }

    static func storeSettings(
        script: MushafScript,
        translationIds: [String],
        tajweedEnabled: Bool,
        for engine: any BayaanEngineProtocol
    ) {
        let k = key(for: engine)
        var e = entries[k] ?? Entry()
        e.mushafScript = script
        e.activeTranslationIds = translationIds
        e.tajweedEnabled = tajweedEnabled
        entries[k] = e
    }
}

public struct FullPlayerView: View {
    @Environment(\.bayaanTheme) var theme
    @Environment(\.bayaanLanguage) var language
    @Environment(\.bayaanSheetCoordinator) var sheetCoordinator
    @State var viewActions = BayaanViewActions()
    @Environment(\.bayaanPlayerIsParked) var isParked
    @Environment(\.playerUploads) var uploadStore

    public struct DisplayOptionsSnapshot: Equatable, Sendable {
        /// The ten sizes of the mushaf's verse list, 4 pt apart.
        static let arabicFontSizeRange: ClosedRange<CGFloat> = 10...46
        static let arabicFontSizeStep: CGFloat = 4

        public var showTranslation: Bool
        public var showWordByWord: Bool
        public var arabicFontSize: CGFloat
        public var translationFontSize: CGFloat

        public init(
            showTranslation: Bool = true,
            showWordByWord: Bool = false,
            arabicFontSize: CGFloat = 26,
            translationFontSize: CGFloat = 18
        ) {
            self.showTranslation = showTranslation
            self.showWordByWord = showWordByWord
            let range = Self.arabicFontSizeRange
            self.arabicFontSize = min(range.upperBound, max(range.lowerBound, arabicFontSize))
            self.translationFontSize = translationFontSize
        }
    }

    /// The player follows the mushaf's reading settings (`PlayerContent/index.tsx:86`).
    @MainActor
    public static func loadPersistedDisplayOptions(from engine: any BayaanEngineProtocol) -> DisplayOptionsSnapshot {
        let language = engine.currentLanguage()
        let aids = (try? engine.getReadingAidsForLanguage(language))
            ?? engine.defaultReadingAidsForLanguage(language)
        guard let settings = try? engine.getAppSettings() else {
            return DisplayOptionsSnapshot(showTranslation: aids.showTranslation)
        }
        let savedLevel = (try? engine.getPreference(key: MushafReaderStore.translationFontSizePrefKey))
            .flatMap { Int($0) }
        let level = savedLevel
            ?? MushafReaderStore.displayLevel(forTranslationFontScale: settings.translationFontScale)
        return DisplayOptionsSnapshot(
            showTranslation: aids.showTranslation,
            showWordByWord: settings.showWbw,
            arabicFontSize: MushafReaderStore.arabicFontSize(forScale: settings.arabicFontScale),
            translationFontSize: MushafReaderStore.actualFontSize(forDisplayLevel: level)
        )
    }

    @MainActor
    public static func savePersistedDisplayOptions(
        _ options: DisplayOptionsSnapshot,
        to engine: any BayaanEngineProtocol
    ) {
        let saved = loadPersistedDisplayOptions(from: engine)
        if options.showTranslation != saved.showTranslation {
            _ = try? engine.updateReadingAidsForLanguage(
                engine.currentLanguage(),
                patch: ReadingAidsPatchModel(showTranslation: options.showTranslation)
            )
        }
        if options.showWordByWord != saved.showWordByWord {
            _ = try? engine.updateAppSettings(AppSettingsPatchModel(showWbw: options.showWordByWord))
        }
        if abs(options.arabicFontSize - saved.arabicFontSize) > 0.05 {
            let step = Int(((options.arabicFontSize - DisplayOptionsSnapshot.arabicFontSizeRange.lowerBound)
                    / DisplayOptionsSnapshot.arabicFontSizeStep).rounded()) + 1
            let scale = MushafReaderStore.arabicFontScale(forDisplayLevel: step)
            _ = try? engine.updateAppSettings(AppSettingsPatchModel(arabicFontScale: scale))
        }
        var current = options
        current.translationFontSize = saved.translationFontSize
        FullPlayerSessionCache.storeDisplayOptions(current, for: engine)
    }

    public let player: BayaanAudioPlayer
    public let engine: any BayaanEngineProtocol
    public let mushafScript: MushafScript?
    public let studyService: (any MushafStudyDataSource)?
    /// Counts the presses of the Follow Along key command; each runs the button's action.
    public let followAlongKeyPresses: Int
    /// Repeat on a verse, as RN does it: the host opens the Mushaf at the verse with the playback
    /// options. `unitKey` names the verse of a non-Hafs rewayah. Without it the player shows its own.
    let onOpenMushafPlayerOptions: ((_ start: VerseKey, _ end: VerseKey, _ unitKey: String?) -> Void)?
    public let onJumpToVerse: (VerseKey) -> Void
    /// A verse opened with some of its words marked, as from a root search in the verse sheet.
    public let onJumpToVerseWords: ((VerseKey, [UInt32]) -> Void)?
    public let onOpenMushafLayout: (() -> Void)?
    public let onGoToReciter: ((String) -> Void)?
    public let onDownloadTrack: ((AudioTrack) -> Void)?
    public let onAddToCollection: ((AudioTrack) -> Void)?
    public let onEditUploadTrack: ((AudioTrack) -> Void)?
    public let onDismiss: (() -> Void)?
    public let safeAreaTopInset: CGFloat?
    public let onInteractiveDragChanged: ((CGFloat) -> Void)?
    public let onInteractiveDragEnded: ((CGFloat, CGFloat) -> Void)?

    @State var isImmersive: Bool = false
    @State var showQueueInline: Bool = false
    @State var showTranslation: Bool
    @State var showWordByWord: Bool
    @State var arabicFontSize: CGFloat
    @State var translationFontSize: CGFloat
    @State var isHydratingDisplayOptions: Bool = false
    @State var followAlongUserScrolled: Bool = false
    @State var didLongPressRepeat = false
    @State var catalogueFollowAlong = false

    @State var activeSheet: ActivePlayerSheet?
    /// What the options sheet was opened for (`SheetManager.show` keeps its payload). The queue may go on.
    @State var optionsSubject: (track: AudioTrack, surah: SurahMeta?)?
    /// The verses the repeat options open on; nil starts at the verse being recited.
    @State var repeatStudioVerses: (start: VerseKey, end: VerseKey)?
    @State var selectedVerseStudyPayload: VerseSelectionPayload?
    @State var studiedWord: VerseSelectionPayload?
    @State var shareActivityURL: URL?
    @State var cachedMushafScript: MushafScript
    @State var cachedActiveTranslationIds: [String]
    @State var cachedTajweedEnabled: Bool
    @State var cachedSurahMeta: SurahMeta?
    @State var cachedResolvedRewayah: ResolvedTrackRewayahModel?

    public enum ActivePlayerSheet: String, Identifiable {
        case speed
        case sleepTimer
        case repeatStudio
        case ambient
        case queue
        case options
        case surahInfo
        case reciterSwitcher
        case displayOptions
        case followAlongExplainer

        public var id: String { rawValue }
    }

    public init(
        player: BayaanAudioPlayer,
        engine: any BayaanEngineProtocol,
        mushafScript: MushafScript? = nil,
        studyService: (any MushafStudyDataSource)? = nil,
        startWithQueue: Bool = false,
        followAlongKeyPresses: Int = 0,
        onOpenMushafLayout: (() -> Void)? = nil,
        onGoToReciter: ((String) -> Void)? = nil,
        onDownloadTrack: ((AudioTrack) -> Void)? = nil,
        onAddToCollection: ((AudioTrack) -> Void)? = nil,
        onDismiss: (() -> Void)? = nil,
        safeAreaTopInset: CGFloat? = nil,
        onInteractiveDragChanged: ((CGFloat) -> Void)? = nil,
        onInteractiveDragEnded: ((CGFloat, CGFloat) -> Void)? = nil,
        onEditUploadTrack: ((AudioTrack) -> Void)? = nil,
        onOpenMushafPlayerOptions: ((_ start: VerseKey, _ end: VerseKey, _ unitKey: String?) -> Void)? = nil,
        onJumpToVerseWords: ((VerseKey, [UInt32]) -> Void)? = nil,
        onJumpToVerse: @escaping (VerseKey) -> Void
    ) {
        self.player = player
        self.engine = engine
        self.mushafScript = mushafScript
        self.studyService = studyService
        self.followAlongKeyPresses = followAlongKeyPresses
        self._showQueueInline = State(initialValue: startWithQueue)
        self.onOpenMushafLayout = onOpenMushafLayout
        self.onGoToReciter = onGoToReciter
        self.onDownloadTrack = onDownloadTrack
        self.onAddToCollection = onAddToCollection
        self.onEditUploadTrack = onEditUploadTrack
        self.onDismiss = onDismiss
        self.safeAreaTopInset = safeAreaTopInset
        self.onInteractiveDragChanged = onInteractiveDragChanged
        self.onInteractiveDragEnded = onInteractiveDragEnded
        self.onOpenMushafPlayerOptions = onOpenMushafPlayerOptions
        self.onJumpToVerseWords = onJumpToVerseWords
        self.onJumpToVerse = onJumpToVerse

        let cached = MainActor.assumeIsolated { FullPlayerSessionCache.entry(for: engine) }
        let initialDisplay = cached?.displayOptions
            ?? MainActor.assumeIsolated { Self.loadPersistedDisplayOptions(from: engine) }
        self._showTranslation = State(initialValue: initialDisplay.showTranslation)
        self._showWordByWord = State(initialValue: initialDisplay.showWordByWord)
        self._arabicFontSize = State(initialValue: initialDisplay.arabicFontSize)
        self._translationFontSize = State(initialValue: initialDisplay.translationFontSize)

        let initialScript = mushafScript ?? cached?.mushafScript ?? .madani1405
        let initialTranslations = cached?.activeTranslationIds ?? [BayaanTranslationDefaults.editionId]
        self._cachedMushafScript = State(initialValue: initialScript)
        self._cachedActiveTranslationIds = State(initialValue: initialTranslations.isEmpty ? [BayaanTranslationDefaults.editionId] : initialTranslations)
        self._cachedTajweedEnabled = State(initialValue: cached?.tajweedEnabled ?? false)
        self._cachedSurahMeta = State(initialValue: nil)
        self._cachedResolvedRewayah = State(initialValue: nil)
    }

    func dismiss() {
        viewActions.dismiss()
    }

    public var body: some View {
        viewBody.readsViewActions(into: viewActions)
    }

    @ViewBuilder private var viewBody: some View {
        playerSurface
            .environment(\.playerStudyService, studyService)
            .environment(\.playerStudiedWord, studiedWord)
            .environment(\.playerTranslationFontSize, translationFontSize)
            .environment(\.playerVerseTrackingUnavailable, Self.isVerseTrackingUnavailable(player: player))
            .onChange(of: sheetCoordinator?.activeSheet == nil) { _, isNil in
                if isNil {
                    studiedWord = nil
                    refreshCachedMushafScript()
                    refreshPersistedDisplayOptions()
                }
            }
            .onChange(of: selectedVerseStudyPayload == nil) { _, isNil in
                if isNil { studiedWord = nil }
            }
            .onChange(of: followAlongKeyPresses) { _, _ in
                handleFollowAlongTap()
            }
    }

    private var playerSurface: some View {
        ZStack {
            GeometryReader { proxy in
                let insets = proxy.safeAreaInsets
                // `proxy.size` leaves out the safe area, which includes the keyboard.
                let isTabletLayout = BayaanTabletSidebarMetrics.isTabletShell(
                    windowSize: CGSize(
                        width: proxy.size.width + insets.leading + insets.trailing,
                        height: proxy.size.height + insets.top + insets.bottom
                    )
                )

                Group {
                    if isTabletLayout {
                        ZStack {
                            theme.readingSurface.background
                                .ignoresSafeArea()
                            TabletPlayerLayout(
                                player: player,
                                engine: engine,
                                windowSize: proxy.size,
                                startWithQueue: showQueueInline,
                                showTranslation: $showTranslation,
                                showWordByWord: $showWordByWord,
                                arabicFontSize: $arabicFontSize,
                                followAlongUserScrolled: $followAlongUserScrolled,
                                optionsPayload: playerOptionsPayload,
                                onOpenSpeedSheet: { presentPlayerSheet(.speed) },
                                onOpenSleepTimerSheet: { presentPlayerSheet(.sleepTimer) },
                                onOpenRepeatStudio: { presentPlayerSheet(.repeatStudio) },
                                onOpenAmbientSheet: { presentPlayerSheet(.ambient) },
                                onOpenReciterSwitcher: { presentPlayerSheet(.reciterSwitcher) },
                                onOpenFollowAlongExplainer: { presentPlayerSheet(.followAlongExplainer) },
                                onOpenMushafLayout: openMushafLayoutAction,
                                onOpenVerseStudy: { payload in
                                    presentVerseStudy(payload)
                                },
                                onGoToReciter: onGoToReciter.map { cb in
                                    { rid in
                                        closePlayer()
                                        cb(rid)
                                    }
                                },
                                onDismiss: { closePlayer() },
                                onInteractiveDragChanged: onInteractiveDragChanged,
                                onInteractiveDragEnded: onInteractiveDragEnded,
                                activeTranslationIds: activeTranslationIdsForDisplay,
                                tajweedEnabled: cachedTajweedEnabled
                            )
                            .padding(.top, safeAreaTopInset ?? 0)
                        }
                    } else {
                        phonePlayerBody(
                            containerWidth: proxy.size.width,
                            topSafeInset: safeAreaTopInset ?? proxy.safeAreaInsets.top
                        )
                    }
                }
            }
            .accessibilityHidden(isPhoneIdiom && activeSheet != nil)

            // iPhone in-hierarchy flush bottom sheet overlay (`AdaptiveActionSheet.tsx` 1:1):
            // Renders edge-to-edge full width & flush bottom with `isInHierarchy: true`
            // (via `PlayerFlushActionSheet` + `playerSheetDismissAction`). `BayaanActionSheetContainer`
            // owns the smooth spring slide-in/out & scrim animation directly — use `.transition(.identity)`
            // so there is ZERO raw `.transition(.opacity)` double-fade, jump, or flicker.
            if isPhoneIdiom, let sheet = activeSheet {
                sheetContent(for: sheet)
                    .id(sheet)
                    .environment(\.playerSheetDismissAction, {
                        dismissActiveSheet()
                    })
                    .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                    .environment(\.bayaanLanguage, language)
                    .ignoresSafeArea()
                    .accessibilityElement(children: .contain)
                    .accessibilityAction(.escape) { dismissActiveSheet() }
                    .transition(.identity)
                    .zIndex(100)
            }
        }
        // Hardware keyboard shortcuts are routed strictly through `BayaanKeyCommandRegistry`
        // Layer 4 (`PlayerKeyCommands` in `BayaanRootView.swift`) so Layer 5/6 suppression and
        // global `Escape` hierarchy stay authoritative (`[M9-M1]`).
        .onAppear {
            refreshCachedMushafScript()
            refreshPersistedDisplayOptions()
            refreshCachedSurahMeta()
            refreshCachedResolvedRewayah()
        }
        .onChange(of: showTranslation) { _, _ in
            persistCurrentDisplayOptions()
        }
        .onChange(of: showWordByWord) { _, _ in
            persistCurrentDisplayOptions()
        }
        .onChange(of: arabicFontSize) { _, _ in
            persistCurrentDisplayOptions()
        }
        .onDisappear {
            sheetCoordinator?.clearInlineOverlay()
        }
        .onChange(of: currentTrack?.surah) { _, _ in
            refreshCachedSurahMeta()
            followAlongUserScrolled = false
        }
        .onChange(of: currentTrack?.source) { _, _ in
            refreshCachedSurahMeta()
        }
        .onChange(of: currentTrack) { _, _ in
            refreshCachedResolvedRewayah()
        }
        .onChange(of: player.currentSurahMapping) { _, _ in
            refreshCachedResolvedRewayah()
        }
        .onChange(of: language) { _, _ in
            refreshCachedMushafScript()
            refreshPersistedDisplayOptions()
            refreshCachedSurahMeta()
            refreshCachedResolvedRewayah()
        }
        .onChange(of: mushafScript) { _, _ in
            refreshCachedMushafScript()
        }
        .onChange(of: activeSheet == nil) { _, isNil in
            if isNil {
                sheetCoordinator?.clearInlineOverlay()
                refreshCachedMushafScript()
                // The sheet can take the touch from the Repeat button, so its action never ran.
                didLongPressRepeat = false
            }
        }
        .sheet(
            item: Binding(
                get: {
                    (!isPhoneIdiom
                        && (sheetCoordinator == nil
                            || activeSheet == .queue
                            || activeSheet == .displayOptions
                            || activeSheet == .followAlongExplainer))
                        ? activeSheet
                        : nil
                },
                set: { if !isPhoneIdiom { activeSheet = $0 } }
            )
        ) { sheet in
            sheetContent(for: sheet)
                .presentationDetents(detents(for: sheet))
                .presentationDragIndicator(.hidden)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        .sheet(
            item: Binding(
                get: { sheetCoordinator == nil ? selectedVerseStudyPayload : nil },
                set: { if sheetCoordinator == nil { selectedVerseStudyPayload = $0 } }
            )
        ) { payload in
            let themeSpec = MushafReadingThemeSpec.spec(
                for: ReadingThemeId(rawValue: theme.readingThemeID.rawValue) ?? .cream
            )
            VerseActionsSheetView(
                payload: payload,
                engine: engine,
                player: player,
                studyService: studyService,
                themeSpec: themeSpec,
                selectedTranslationIds: activeTranslationIdsForDisplay,
                tajweedEnabled: cachedTajweedEnabled,
                mushafScript: activeMushafScript,
                onJumpToVerse: { key in
                    selectedVerseStudyPayload = nil
                    closePlayer()
                    onJumpToVerse(key)
                },
                onPlaySelection: { start, _ in
                    playFromVerseSheet(start, payload: payload)
                },
                onRepeatRange: { start, end in
                    openRepeatOptions(from: start, to: end, payload: payload)
                },
                onToggleTranslationEdition: { toggleTranslation($0) },
                onReorderTranslationEdition: { moveTranslation(from: $0, to: $1) },
                onOpenVerseWords: openVerseWordsAction { selectedVerseStudyPayload = nil }
            )
            .presentationDetents([.medium, .large])
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        #if os(iOS)
        .sheet(
            isPresented: Binding(
                get: { shareActivityURL != nil },
                set: { if !$0 { shareActivityURL = nil } }
            )
        ) {
            if let url = shareActivityURL {
                PlayerActivityShareSheet(items: [url])
                    .presentationDetents([.medium, .large])
            }
        }
        #endif
        .modifier(BayaanFullPlayerSheetSizingModifier())
    }
}

#if os(iOS)
private struct PlayerActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif
