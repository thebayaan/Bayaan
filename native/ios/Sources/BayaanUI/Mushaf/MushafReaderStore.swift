import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// Authoritative `@Observable` state controller for the Bayaan Native Mushaf Reader
/// (Classic Page, iPad Dual-Page RTL Spread, and Reading List / Verse-by-Verse).
///
/// 100% Rust-backed via `BayaanEngineProtocol` + `MushafStudyDataSource` + `BayaanDownloadExecutor`
/// (zero dead Swift `dataSource == nil` fallback helpers).
@MainActor
@Observable
public final class MushafReaderStore {
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    public let dataSource: (any MushafStudyDataSource)?
    public let downloadExecutor: BayaanDownloadExecutor

    // MARK: - Navigation, 4 Canonical Renderers & Rewayah State

    public var currentPage: UInt16
    public var renderer: MushafRenderer
    public var scriptOption: MushafScriptOption
    public var rewayah: RewayahId
    public var readingMode: MushafReadingMode = .classicPage {
        didSet {
            guard !isHydratingSettings, oldValue != readingMode else { return }
            let wireViewMode = readingMode == .verseByVerse ? "list" : "mushaf"
            _ = try? engine.updateAppSettings(
                AppSettingsPatchModel(viewMode: wireViewMode)
            )
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            try? engine.setPreference(
                key: "ui.mushafReadingMode",
                value: readingMode.rawValue,
                updatedAtMs: nowMs
            )
        }
    }
    public var pageDesign: MushafPageDesign = .book {
        didSet {
            guard !isHydratingSettings, oldValue != pageDesign else { return }
            _ = try? engine.updateAppSettings(
                AppSettingsPatchModel(pageDesign: pageDesign == .fullscreen ? "fullscreen" : "book")
            )
        }
    }
    public internal(set) var rendererResolution: RendererResolutionModel
    public internal(set) var rewayahTaxonomy: [RewayahTaxonomyEntryModel] = []
    /// Non-nil when a saved non-Hafs rewayah failed to load and fell back to Hafs (`rewayahFallbackNotice.ts`).
    public var rewayahFallbackFrom: RewayahId? = nil
    /// The shown rewayah, when its page words cannot be read. The host records the fallback with
    /// `recordRewayahStartupFallback` and must not save the Hafs it then shows.
    public internal(set) var missingTextRewayah: RewayahId?

    // MARK: - Visual, Tajweed, Rewayah Diffs & Recitation Settings

    public var readingThemeId: ReadingThemeId
    public var tajweedEnabled: Bool = false
    public var showRewayahDiffs: Bool = true
    public var showThemes: Bool = false
    public var allahNameHighlightEnabled: Bool = false
    public var allahNamePalette: AllahNameHighlightPalette = .gold
    public var wbwInlineEnabled: Bool = false
    public var wbwShowTranslation: Bool = true {
        didSet {
            guard !isHydratingSettings, oldValue != wbwShowTranslation else { return }
            _ = try? engine.updateReadingAidsForLanguage(
                language,
                patch: ReadingAidsPatchModel(wbwShowTranslation: wbwShowTranslation)
            )
        }
    }
    public var wbwShowTransliteration: Bool = false {
        didSet {
            if !isHydratingSettings && oldValue != wbwShowTransliteration {
                _ = try? engine.updateReadingAidsForLanguage(
                    language,
                    patch: ReadingAidsPatchModel(wbwShowTransliteration: wbwShowTransliteration)
                )
            }
            if oldValue != wbwShowTransliteration && readingMode == .verseByVerse && rewayah == .hafs {
                refreshVerseByVerseItems(for: currentPage)
            }
        }
    }
    public var showTranslationsInVerseMode: Bool = true {
        didSet {
            guard !isHydratingSettings, oldValue != showTranslationsInVerseMode else { return }
            _ = try? engine.updateReadingAidsForLanguage(
                language,
                patch: ReadingAidsPatchModel(showTranslation: showTranslationsInVerseMode)
            )
        }
    }
    public var showTransliterationInVerseMode: Bool = false {
        didSet {
            if !isHydratingSettings && oldValue != showTransliterationInVerseMode {
                _ = try? engine.updateReadingAidsForLanguage(
                    language,
                    patch: ReadingAidsPatchModel(showTransliteration: showTransliterationInVerseMode)
                )
            }
            if oldValue != showTransliterationInVerseMode && readingMode == .verseByVerse && rewayah == .hafs {
                refreshVerseByVerseItems(for: currentPage)
            }
        }
    }
    public var fontScale: Float = 1.0
    public var arabicTextWeight: MushafTextWeight = .normal {
        didSet {
            guard !isHydratingSettings, oldValue != arabicTextWeight else { return }
            let wireValue: String
            switch arabicTextWeight {
            case .normal: wireValue = "normal"
            case .medium: wireValue = "medium"
            case .bold: wireValue = "bold"
            }
            _ = try? engine.updateAppSettings(
                AppSettingsPatchModel(arabicTextWeight: wireValue)
            )
        }
    }
    public var scrollDirection: String = "horizontal"
    public var isVerticalScroll: Bool { scrollDirection == "vertical" }
    public var appearanceMode: BayaanAppearanceSegment = .system
    public var translationFontSizeLevel: Int = 3
    public var transliterationFontSizeLevel: Int = 3
    public var translationFontSizePt: CGFloat { Self.actualFontSize(forDisplayLevel: translationFontSizeLevel) }
    public var translationFontScale: Float { Float(translationFontSizePt) / 18.0 }
    public var transliterationFontSizePt: CGFloat { Self.actualFontSize(forDisplayLevel: transliterationFontSizeLevel) }
    public var isEffectiveDualSpread: Bool = false

    public var keepScreenOn: Bool = true {
        didSet {
            guard !isHydratingSettings else { return }
            if oldValue != keepScreenOn {
                _ = try? engine.updateAppSettings(
                    AppSettingsPatchModel(keepScreenAwake: keepScreenOn)
                )
            }
            applyKeepScreenOn()
        }
    }
    public var orientationLock: MushafOrientationLock = .auto

    /// Chrome / Immersive mode (`isImmersive == !isChromeVisible`, matching `origin/develop`).
    public var isChromeVisible: Bool = true
    public var isImmersive: Bool {
        get { !isChromeVisible }
        set { isChromeVisible = !newValue }
    }
    /// `true` while the active single-page Mushaf canvas is pinch-zoomed (`zoomScale > 1.02`).
    public var isPageZoomed: Bool = false
    public var isSearchMode: Bool = false

    @ObservationIgnored var isHydratingSettings: Bool = false
    @ObservationIgnored private var hasHydratedCatalogAndSettings: Bool = false
    @ObservationIgnored var hasLoadedReciterCatalog: Bool = false
    @ObservationIgnored private var hasRegisteredZoomBridge: Bool = false
    @ObservationIgnored private var shouldLoadReciterCatalogOnHydrate: Bool = true
    @ObservationIgnored private let initExplicitTajweed: Bool?
    @ObservationIgnored private let initExplicitReadingMode: MushafReadingMode?
    @ObservationIgnored var chromeWasVisibleBeforeZoom: Bool = false

    /// Single `origin/develop` recitation masking toggle (`store/mushafSettingsStore.ts:140`).
    public var recitationHideText: Bool = false
    /// Recitation mistake checking toggle (`store/mushafSettingsStore.ts:recitationCheckMistakes`).
    public var recitationCheckMistakes: Bool = true {
        didSet {
            guard !isHydratingSettings, oldValue != recitationCheckMistakes else { return }
            _ = try? engine.updateAppSettings(
                AppSettingsPatchModel(recitationCheckMistakes: recitationCheckMistakes)
            )
        }
    }
    /// Mistake warning haptic preference (`store/mushafSettingsStore.ts:141`).
    public var recitationMistakeHaptics: Bool = true {
        didSet {
            guard !isHydratingSettings, oldValue != recitationMistakeHaptics else { return }
            _ = try? engine.updateAppSettings(
                AppSettingsPatchModel(recitationMistakeHaptics: recitationMistakeHaptics)
            )
        }
    }

    // MARK: - Bounded Sliding Page & Overlay Caches (Populated Off-Main via Rust)

    public internal(set) var loadedPages: [UInt16: PageLayout] = [:]
    /// Pages of the window whose text could not be read.
    public internal(set) var failedPages: Set<UInt16> = []
    public internal(set) var shapedPages: [UInt16: ShapedPageModel] = [:]
    public internal(set) var pageDecorations: [UInt16: PageDecorationsModel] = [:]
    public internal(set) var pageTajweedSpans: [UInt16: [LineTajweedSpansModel]] = [:]
    public internal(set) var pageRewayahDiffs: [UInt16: PageRewayahDiffsModel] = [:]
    public internal(set) var pageAllahNameSpans: [UInt16: [LineAllahNameSpansModel]] = [:]
    public internal(set) var pageAllahNameWordKeys: [UInt16: Set<String>] = [:]
    public internal(set) var pageThemeZebraVerseKeys: [UInt16: Set<VerseKey>] = [:]
    public internal(set) var pageBasmalaTexts: [UInt16: String] = [:]
    public internal(set) var qcfPages: [UInt16: QcfPageModel] = [:]
    public internal(set) var currentSpread: PageSpreadModel
    public private(set) var surahs: [SurahMeta] = []
    public private(set) var readingThemeDefinitions: [ReadingThemeDefinition] = []

    // MARK: - Exact Gesture Selection, Mistake Tap, Search Flash & User Annotations

    public var isVerseUnitsPending: Bool = false
    public var activeDragSelection: VerseUnitSelectionModel?
    public var selectedHit: SelectedVerseHit? {
        didSet {
            if let hit = selectedHit {
                activeSelectionPayload = VerseSelectionPayload(
                    verseKey: hit.verseKey,
                    wordPosition: hit.wordPosition,
                    rewayah: rewayah,
                    unitKeys: hit.unitKeys,
                    hafsKeys: hit.hafsKeys,
                    rangeLabel: hit.rangeLabel,
                    initialScreen: hit.initialScreen,
                    wordStudyOnly: hit.wordStudyOnly
                )
            } else {
                activeSelectionPayload = nil
            }
        }
    }
    public var activeSelectionPayload: VerseSelectionPayload?
    public var activeRecitationMistake: RecitationMistakeSelection?
    public var activePracticeTarget: PracticeTargetModel?
    public var showWhichAyahSheet: Bool = false
    public var showRecitationSummarySheet: Bool = false
    public var recitationSummaryInitialTab: RecitationSummarySheetView.SectionTab = .currentTake
    public private(set) var activeWordPosition: UInt16?
    public private(set) var searchHighlightedVerse: VerseKey?
    public private(set) var searchHighlightedWordPosition: UInt16?
    /// Every word position of the flashed Hafs verse to mark: the words a search matched, or the one named.
    public private(set) var searchHighlightedWords: Set<UInt16> = []
    /// The words (`MushafWord.id`) of the flashed verse of a non-Hafs rewayah, which `searchHighlightedVerse`
    /// (its Hafs verse) cannot tell apart from its neighbours.
    public private(set) var searchHighlightedWordIds: ClosedRange<UInt32>?
    /// The flashed verse in the numbering of a non-Hafs rewayah, for the rows of the reading list.
    public private(set) var searchHighlightedUnitKey: String?
    public private(set) var searchHighlightNonce: UInt64 = 0
    /// Grows with every jump, so that the vertical scroll also goes back to the top of the current page.
    public private(set) var jumpNonce: UInt64 = 0
    /// The last page change was a turn that no pager has shown yet (`turnToPage`, `takePageTurn`).
    @ObservationIgnored var isPageTurnPending = false
    /// The surah last picked in "Go to surah"; the continuous list scrolls to its heading.
    public private(set) var listSurahJump: ReadingListSurahJump?
    @ObservationIgnored private var listSurahJumpNonce: UInt64 = 0
    public private(set) var bookmarks: [Bookmark] = []
    public private(set) var bookmarkedVerses: Set<VerseKey> = []
    public private(set) var highlightsByVerse: [VerseKey: VerseHighlight] = [:]
    public private(set) var notedVerses: Set<VerseKey> = []
    /// The verses of the shown rewayah on the loaded pages, and what is saved on them.
    var verseUnits = MushafShownVerses(rewayah: .hafs)
    @ObservationIgnored private var verseUnitSurahs: Set<UInt16> = []
    var bookmarkedBand: MushafVerseBand = .empty
    var highlightedBands: [String: MushafVerseBand] = [:]
    /// The verses `verseUnits` was built from.
    @ObservationIgnored private var shownUnits: [VerseUnitModel] = []

    // MARK: - Surah Asked For

    public private(set) var askedSurah: MushafAskedSurah?
    @ObservationIgnored private var savedShownSurah: MushafAskedSurah?

    // MARK: - Recent Reads

    /// The places to return to, the one being read first. Rust keeps the list, as `store/mushafSettingsStore.ts`
    /// does: turning pages moves the first place, a jump starts a new one that leaves the old place behind it.
    public private(set) var recentReads: [MushafRecentRead] = []
    /// The reader opening is a jump of its own; the pages after it move that place.
    @ObservationIgnored private var hasOpenedRecentRead = false

    // MARK: - Toasts & Playback Notice State

    public private(set) var activeToast: MushafToastNotice?
    /// The Mushaf settings lie over the page and show the toast themselves.
    var isToastInSettingsSheet = false

    /// What the last start of the reader asked for, until the reader stops it.
    struct ReaderStart: Equatable {
        let reciterId: String
        let rewayatId: String
        let surah: UInt16
    }

    var readerStart: ReaderStart?
    @ObservationIgnored var isWatchingSession = false
    /// Grows with every start, so that the same refusal twice in a row is reported twice.
    public internal(set) var audioStartSerial: UInt64 = 0

    @ObservationIgnored private let cancellationBag = PendingWorkCancellationBag()
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>? {
        didSet { cancellationBag.setToastDismiss(task: toastDismissTask) }
    }
    @ObservationIgnored private var searchFlashTask: Task<Void, Never>? {
        didSet { cancellationBag.setSearchFlash(task: searchFlashTask) }
    }
    @ObservationIgnored var lastAnnouncedPlayingRewayahKey: String?
    @ObservationIgnored var dragStartWordId: UInt32?
    @ObservationIgnored var lastDragUnitKeys: [String] = []

    // MARK: - Multi-Translation & Audio Strip State

    public nonisolated static let reciterPrefKey = "ui.mushafPlayerReciterId"
    public static let rewayatPrefKey = "ui.mushafPlayerRewayatId"
    public static let playbackRatePrefKey = "ui.mushafPlaybackRate"
    public static let scrollDirectionPrefKey = "ui.mushafScrollDirection"
    public static let transliterationFontSizePrefKey = "ui.mushafTransliterationFontSize"
    public static let translationFontSizePrefKey = "ui.mushafTranslationFontSize"
    public static let appearanceModePrefKey = "ui.themeAppearanceMode"

    public nonisolated static func actualFontSize(forDisplayLevel level: Int) -> CGFloat {
        CGFloat(10 + (max(1, min(10, level)) - 1) * 4)
    }

    /// The saved `arabicFontScale` stands for an Arabic Font Size step, not a multiple of a point size:
    /// steps 1...5 are 0.75...1.0 and 5...10 are 1.0...1.8, as the RN import writes them.
    public nonisolated static func arabicFontScale(forDisplayLevel level: Int) -> Float {
        let clamped = max(1, min(10, level))
        let scale = clamped <= 5
            ? 0.75 + Double(clamped - 1) / 4.0 * 0.25
            : 1.0 + Double(clamped - 5) / 5.0 * 0.80
        return Float(scale)
    }

    /// The inverse of `arabicFontScale(forDisplayLevel:)`. A scale between two steps reads as the nearest.
    public nonisolated static func displayLevel(forArabicFontScale scale: Float) -> Int {
        let clamped = min(max(0.75, Double(scale)), 1.8)
        let step = clamped <= 1.0
            ? (clamped - 0.75) / 0.25 * 4.0 + 1
            : (clamped - 1.0) / 0.80 * 5.0 + 5
        return Int(step.rounded())
    }

    /// The point size RN draws the Arabic at, before `BayaanScale.ms`.
    public nonisolated static func arabicFontSize(forScale scale: Float) -> CGFloat {
        actualFontSize(forDisplayLevel: displayLevel(forArabicFontScale: scale))
    }

    public var arabicFontSizePt: CGFloat { Self.arabicFontSize(forScale: fontScale) }

    public static func displayLevel(forTranslationFontScale scale: Float) -> Int {
        let targetPt = Double(scale) * 18.0
        let rawLevel = Int(((targetPt - 10.0) / 4.0).rounded()) + 1
        return max(1, min(10, rawLevel))
    }

    public var selectedTranslationIds: [String] = [BayaanTranslationDefaults.editionId]
    public private(set) var availableTranslations: [TranslationEditionModel] = []
    public private(set) var availableTafaseer: [TafseerEditionModel] = []
    public internal(set) var availableReciters: [ReciterOptionModel] = []
    public var activeReciterId: String = BayaanAudioPlayer.defaultReciterId
    public var autoPageTurnEnabled: Bool = true
    public var repeatRangeStart: VerseKey?
    public var repeatRangeEnd: VerseKey?
    /// The verses of the shown rewayah the stored range was chosen as; `nil` for Hafs.
    var repeatRangeStartUnit: AudioUnitTargetModel?
    var repeatRangeEndUnit: AudioUnitTargetModel?
    /// The start a link asked the playback options for, until they open and take it.
    var pendingPlaybackStart: PendingPlaybackStart?
    /// The last such link: the reader opens its link again each time it reappears.
    var playerOptionsTargetId: UUID?
    public var verseRepeatCount: Int = 1
    public var rangeRepeatCount: Int = 1
    public internal(set) var isAbRepeatActive: Bool = false
    /// The reader's own speed, saved apart from the main player's.
    public internal(set) var savedPlaybackRate: Float = 1.0

    // MARK: - Verse-by-Verse Projected Items

    public internal(set) var verseByVerseItems: [VerseByVerseRowItem] = []

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        dataSource: (any MushafStudyDataSource)? = nil,
        downloadExecutor: BayaanDownloadExecutor? = nil,
        initialPage: UInt16 = 1,
        initialScript: MushafScript = .madani1405,
        initialRewayah: RewayahId = .hafs,
        initialThemeMode: BayaanThemeMode = .parchment,
        initialReadingThemeId: ReadingThemeId? = nil,
        initialTajweedEnabled: Bool? = nil,
        initialReadingMode: MushafReadingMode? = nil,
        deferInitialLoad: Bool = false,
        loadReciterCatalog: Bool = true,
        deferCatalogAndSettingsHydration: Bool = false
    ) {
        self.engine = engine
        self.player = player
        self.dataSource = dataSource
        self.downloadExecutor = downloadExecutor ?? BayaanDownloadExecutor(engine: engine)
        self.initExplicitTajweed = initialTajweedEnabled
        self.initExplicitReadingMode = initialReadingMode
        self.shouldLoadReciterCatalogOnHydrate = loadReciterCatalog

        let initialRenderer = MushafRenderer.from(script: initialScript)
        let resolution: RendererResolutionModel = deferCatalogAndSettingsHydration
            ? Self.localRendererResolution(renderer: initialRenderer, rewayah: initialRewayah)
            : (dataSource?.resolveMushafRenderer(renderer: initialRenderer, rewayah: initialRewayah)
                ?? engine.resolveMushafRenderer(renderer: initialRenderer, rewayah: initialRewayah))
        self.renderer = resolution.effectiveRenderer
        self.rendererResolution = resolution
        self.scriptOption = MushafScriptOption.from(renderer: resolution.effectiveRenderer)
        self.rewayah = initialRewayah

        let clampedInitialPage = min(max(1, initialPage), resolution.totalPages)
        self.currentPage = clampedInitialPage
        self.readingThemeId = initialReadingThemeId ?? ReadingThemeId.defaultFor(initialThemeMode)
        self.currentSpread = Self.computeLocalSpread(
            script: resolution.layoutScript,
            page: clampedInitialPage,
            totalPages: resolution.totalPages
        )

        if deferCatalogAndSettingsHydration {
            self.isHydratingSettings = true
            if let initialTajweedEnabled {
                self.tajweedEnabled = initialTajweedEnabled
            }
            if let initialReadingMode {
                self.readingMode = initialReadingMode
            }
            self.isHydratingSettings = false
            return
        }

        hydrateCatalogAndSettingsIfNeeded(
            initialTajweedOverride: initialTajweedEnabled,
            initialReadingModeOverride: initialReadingMode,
            loadRecitersSynchronously: loadReciterCatalog
        )

        if !deferInitialLoad {
            refreshAnnotations()
            loadWindowAround(clampedInitialPage)
            if readingMode == .verseByVerse {
                refreshVerseByVerseItems(for: clampedInitialPage)
            }
        }
    }

    private static func localRendererResolution(
        renderer: MushafRenderer,
        rewayah: RewayahId
    ) -> RendererResolutionModel {
        let compatible = renderer.isCompatible(with: rewayah)
        let effective = renderer.effective(for: rewayah)
        let countsBasmala: Bool = switch rewayah {
        case .hafs, .shubah, .bazzi, .qunbul: true
        case .warsh, .qalun, .duri, .susi: false
        }
        return RendererResolutionModel(
            requestedRenderer: renderer,
            effectiveRenderer: effective,
            rewayah: rewayah,
            totalPages: effective.totalPages,
            isCompatible: compatible,
            hafsOnlyGated: !compatible,
            usesQcfGlyphs: effective.usesQcfGlyphs(for: rewayah),
            usesDkFallback: effective.usesDkFallback(for: rewayah),
            dkFontFamily: effective.dkFontFamily(for: rewayah),
            layoutScript: effective.layoutScript(for: rewayah),
            tajweedAllowed: rewayah == .hafs,
            countsFatihahBasmala: countsBasmala
        )
    }

    /// Reads the edition lists again, which are short until the bundled editions are installed.
    func reloadEditions() {
        guard hasHydratedCatalogAndSettings else { return }
        availableTranslations = dataSource?.getAvailableTranslations() ?? []
        availableTafaseer = dataSource?.getAvailableTafaseer() ?? []
    }

    /// Runs one-time settings, metadata, taxonomy, and zoom-bridge hydration for stores created
    /// with `deferCatalogAndSettingsHydration: true` (preventing throwaway SwiftUI `init` FFI storms).
    public func hydrateCatalogAndSettingsIfNeeded(
        initialTajweedOverride: Bool? = nil,
        initialReadingModeOverride: MushafReadingMode? = nil,
        loadRecitersSynchronously: Bool = false
    ) {
        if !hasHydratedCatalogAndSettings {
            hasHydratedCatalogAndSettings = true

            let resolved = dataSource?.resolveMushafRenderer(renderer: renderer, rewayah: rewayah)
                ?? engine.resolveMushafRenderer(renderer: renderer, rewayah: rewayah)
            self.renderer = resolved.effectiveRenderer
            self.rendererResolution = resolved
            self.scriptOption = MushafScriptOption.from(renderer: resolved.effectiveRenderer)
            self.currentPage = min(max(1, currentPage), resolved.totalPages)
            self.readingThemeDefinitions = engine.readingThemeDefinitions()

            hydrateSettingsSnapshotFromEngine(
                tajweedOverride: initialTajweedOverride ?? initExplicitTajweed,
                readingModeOverride: initialReadingModeOverride ?? initExplicitReadingMode
            )

            self.rewayahTaxonomy = dataSource?.rewayahTaxonomy() ?? []
            self.currentSpread = Self.computeLocalSpread(
                script: resolved.layoutScript,
                page: currentPage,
                totalPages: resolved.totalPages
            )
            self.surahs = engine.surahs()
            self.restoreAskedSurah()
            self.availableTranslations = dataSource?.getAvailableTranslations() ?? []
            self.availableTafaseer = dataSource?.getAvailableTafaseer() ?? []
            self.syncPreferredReciter()
        } else {
            syncPersistedSettingsFromEngine()
        }

        followShownRewayah()
        restoreRepeatStateFromPlayer()
        showRecentReads(try? engine.listRecentReads())

        if !hasRegisteredZoomBridge {
            hasRegisteredZoomBridge = true
            let ownerId = MushafZoomChromeBridge.shared.register(owner: self) { [weak self] isZoomed, pageNumber in
                guard let self else { return }
                if !isZoomed || pageNumber == self.currentPage {
                    self.setPageZoomed(isZoomed)
                }
            }
            cancellationBag.setZoomBridgeOwnerId(ownerId)
        }

        if shouldLoadReciterCatalogOnHydrate && !hasLoadedReciterCatalog {
            if loadRecitersSynchronously {
                ensureReciterCatalogLoaded()
            } else {
                loadReciterCatalogInBackground()
            }
        }
    }

    /// Explicitly cancels all pending off-main-thread layout, HarfBuzz shaping, and reading-list tasks (`[R3-B1]`).
    public func cancelPendingWork() {
        cancellationBag.cancelAll()
        windowHydrationCanceller = nil
        windowHydrationTask = nil
        activeHydrationKey = nil
        shapingCanceller = nil
        shapingTask = nil
        readingListCanceller = nil
        readingListTask = nil
        toastDismissTask = nil
        searchFlashTask = nil
    }

    // MARK: - Windowed Page Loading & Rust Sync

    public func onPageSettled(_ page: UInt16) {
        let clamped = min(max(1, page), totalPages)
        let isTurn = currentPage != clamped
        if isTurn {
            currentPage = clamped
            isPageTurnPending = false
            if isPageZoomed {
                setPageZoomed(false)
            }
        }
        // Turning the page makes the question moot.
        if let askedSurah, askedSurah.page != clamped {
            self.askedSurah = nil
        }
        // Coming back to the page later must not jump to the heading again.
        if let listSurahJump, listSurahJump.page != clamped {
            self.listSurahJump = nil
        }
        saveShownSurah()
        // `showPage` / `startChainAt(initialPage)`, `components/mushaf/main.tsx`.
        if !hasOpenedRecentRead {
            startRecentRead(page: clamped)
        } else if isTurn {
            moveRecentRead(to: clamped)
        }
        currentSpread = Self.computeLocalSpread(script: script, page: clamped, totalPages: totalPages)
        loadWindowAround(clamped)
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: clamped)
        }
    }

    /// Names `surahId` in the header for as long as `page` is shown.
    public func askSurah(_ surahId: UInt16, page: UInt16) {
        askedSurah = MushafAskedSurah(surahId: surahId, page: page)
        saveShownSurah()
    }

    /// Saved with its page, so that Continue Reading and a reopened reader name the same surah
    /// (`mushafSessionStore.setLastRead`).
    private func saveShownSurah() {
        guard let surahId = headerSurahId else { return }
        let shown = MushafAskedSurah(surahId: surahId, page: currentPage)
        guard shown != savedShownSurah else { return }
        savedShownSurah = shown
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: "lastReadSurahId", value: String(shown.surahId), updatedAtMs: nowMs)
        try? engine.setPreference(key: "lastReadSurahPage", value: String(shown.page), updatedAtMs: nowMs)
    }

    /// Reopened at the page that was left, the header names the surah it named there.
    func restoreAskedSurah() {
        guard let surahId = savedNumber("lastReadSurahId"),
              let page = savedNumber("lastReadSurahPage") ?? savedNumber("mushaf_session.lastReadSurahPage"),
              page == currentPage,
              (try? engine.pageForVerse(script: script, verseKey: VerseKey(surah: surahId, ayah: 1))) == page
        else { return }
        askedSurah = MushafAskedSurah(surahId: surahId, page: page)
    }

    /// A number saved as text, or imported from the RN app as JSON (`"36"`, `293.0`).
    private func savedNumber(_ key: String) -> UInt16? {
        let text = (try? engine.getPreference(key: key)) ?? nil
        let number = text.flatMap { Double($0.trimmingCharacters(in: CharacterSet(charactersIn: "\" \n"))) }
        return number.flatMap { UInt16(exactly: $0) }
    }

    static func computeLocalSpread(script: MushafScript, page: UInt16, totalPages: UInt16) -> PageSpreadModel {
        let spread = MushafMetadata.spreadForPage(page, totalPages: totalPages)
        return PageSpreadModel(
            script: script,
            spreadIndex: UInt16(spread.spreadIndex),
            totalSpreads: UInt16(MushafMetadata.spreadCount(totalPages: totalPages)),
            rightPage: spread.rightPage,
            leftPage: spread.leftPage,
            activePage: page
        )
    }

    struct MeasuredViewport {
        let widthPx: Float
        let fontSizePx: Float
        let heightPx: Float?
    }

    /// The last size reported by the pages of the two-page view (`true`) and of the single page (`false`).
    @ObservationIgnored var measuredViewports: [Bool: MeasuredViewport] = [:]
    var lastMeasuredWidth: Float = 360
    var lastMeasuredHeight: Float = 620
    var lastMeasuredFontSize: Float = 20.0
    @ObservationIgnored var hydratedBasmalaPages: Set<UInt16> = []
    @ObservationIgnored var windowHydrationTask: Task<Void, Never>? {
        didSet { cancellationBag.setWindowHydration(task: windowHydrationTask, canceller: windowHydrationCanceller) }
    }
    @ObservationIgnored var windowHydrationCanceller: MushafOperationCanceller? {
        didSet { cancellationBag.setWindowHydration(task: windowHydrationTask, canceller: windowHydrationCanceller) }
    }
    @ObservationIgnored var windowHydrationGeneration: UInt64 = 0
    @ObservationIgnored var activeHydrationKey: String?
    @ObservationIgnored var shapingTask: Task<Void, Never>? {
        didSet { cancellationBag.setShaping(task: shapingTask, canceller: shapingCanceller) }
    }
    @ObservationIgnored var shapingCanceller: MushafOperationCanceller? {
        didSet { cancellationBag.setShaping(task: shapingTask, canceller: shapingCanceller) }
    }
    @ObservationIgnored var shapeGeneration: UInt64 = 0
    @ObservationIgnored var readingListTask: Task<Void, Never>? {
        didSet { cancellationBag.setReadingList(task: readingListTask, canceller: readingListCanceller) }
    }
    @ObservationIgnored var readingListCanceller: MushafOperationCanceller? {
        didSet { cancellationBag.setReadingList(task: readingListTask, canceller: readingListCanceller) }
    }
    @ObservationIgnored var readingListGeneration: UInt64 = 0

    public func refreshAnnotations() {
        bookmarks = engine.listBookmarks()
        // "S:A:W" is part of a verse in another rewayah; Hafs has no verse for it (`HAFS_SHOWN_UNITS`).
        let isHafs = rewayah == .hafs
        bookmarkedVerses = Set(bookmarks.filter { !isHafs || $0.anchor == $0.verseKey.keyString }.map(\.verseKey))
        var hlMap: [VerseKey: VerseHighlight] = [:]
        var noteSet = Set<VerseKey>()

        let visibleVerses = Set(loadedPages.values.flatMap(\.lines).flatMap(\.words).map(\.verseKey))
        let surahsOnScreen = Set(visibleVerses.map(\.surah))
        for surahId in surahsOnScreen {
            for hl in engine.highlights(forSurah: surahId)
                where !hl.colorHex.isEmpty && (!isHafs || hl.anchor == hl.verseKey.keyString) {
                hlMap[hl.verseKey] = hl
            }
        }
        // Single bulk note query instead of an N+1 per-verse SQLite loop across visibleVerses (`D6-06`).
        if !visibleVerses.isEmpty, let allNotes = try? engine.listMultiVerseNotes() {
            for note in allNotes where !note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                for anchor in [note.verseKey] + note.verseKeys {
                    let parts = anchor.split(separator: ":")
                    guard parts.count == 2 || (parts.count > 2 && !isHafs),
                          let surah = UInt16(parts[0]), let ayah = UInt16(parts[1])
                    else { continue }
                    let verseKey = VerseKey(surah: surah, ayah: ayah)
                    if visibleVerses.contains(verseKey) {
                        noteSet.insert(verseKey)
                    }
                }
            }
        }
        highlightsByVerse = hlMap
        notedVerses = noteSet
        refreshVerseMarks(surahs: surahsOnScreen)
    }

    private func refreshVerseMarks(surahs: Set<UInt16>) {
        if verseUnits.rewayah != rewayah || verseUnitSurahs != surahs {
            var units: [VerseUnitModel] = []
            var read = surahs
            if rewayah != .hafs {
                for surah in surahs.sorted() {
                    let surahUnits = (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
                    // A surah that could not be read is asked for again next time.
                    if surahUnits.isEmpty { read.remove(surah) }
                    units += surahUnits
                }
            }
            verseUnits = MushafShownVerses(rewayah: rewayah, units: units)
            verseUnitSurahs = read
            shownUnits = units
        }
        // Rust decides which verses a stored row marks and which colour each shows.
        let marks = surahs.flatMap { (try? engine.unitAnnotationsForSurah(rewayah: rewayah, surah: $0)) ?? [] }
        bookmarkedBand = savedBand(marks.filter { !$0.bookmarkRowKeys.isEmpty })
        let coloured = marks.compactMap { mark in mark.highlightColor.map { (color: $0.rawValue, mark: mark) } }
        highlightedBands = Dictionary(grouping: coloured, by: \.color).mapValues { savedBand($0.map(\.mark)) }
    }

    private func savedBand(_ marks: [UnitAnnotationMarksModel]) -> MushafVerseBand {
        guard rewayah != .hafs else {
            return MushafVerseBand(verseKeys: Set(marks.compactMap { try? VerseKey.parse($0.unitKey) }))
        }
        let keys = Set(marks.map(\.unitKey))
        return MushafVerseBand(units: shownUnits.filter { keys.contains($0.key) })
    }

    // MARK: - Recent Reads (`store/mushafSettingsStore.ts`)

    /// Turns back to a place of `recentReads` and makes it the one being read.
    public func resumeRecentRead(at index: Int) {
        guard recentReads.indices.contains(index) else { return }
        let page = recentReads[index].page
        guard (1...totalPages).contains(page) else { return }
        showRecentReads(try? engine.resumeRecentRead(index: UInt32(index), nowMs: Self.nowMs()))
        jumpNonce &+= 1
        listSurahJump = nil
        onPageSettled(page)
    }

    public func clearRecentReads() {
        try? engine.clearRecentReads()
        showRecentReads(try? engine.listRecentReads())
    }

    /// A jump leaves the place being read behind as its own entry.
    private func startRecentRead(page: UInt16) {
        guard let place = recentPlace(page: page) else { return }
        hasOpenedRecentRead = true
        showRecentReads(try? engine.startRecentRead(surahId: place.surahId, page: place.page, nowMs: Self.nowMs()))
    }

    private func moveRecentRead(to page: UInt16) {
        guard let place = recentPlace(page: page) else { return }
        showRecentReads(try? engine.updateActiveRead(surahId: place.surahId, page: place.page, nowMs: Self.nowMs()))
    }

    /// `nil` until the surahs are loaded.
    private func recentPlace(page: UInt16) -> (surahId: UInt16, page: UInt16)? {
        let clamped = min(max(1, page), totalPages)
        guard let surah = MushafMetadata.primarySurahForPage(clamped, surahs: surahs, script: script) else {
            return nil
        }
        return (surah.id, clamped)
    }

    /// `nil`, a failed read or write, keeps what is shown.
    private func showRecentReads(_ reads: [RecentReadModel]?) {
        if let reads, recentReads != reads {
            recentReads = reads
        }
    }

    private static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    // MARK: - Navigation & Search Result Highlight Flash

    public func jumpToPage(_ page: UInt16) {
        jumpNonce &+= 1
        listSurahJump = nil
        startRecentRead(page: page)
        onPageSettled(page)
    }

    public func jumpToSurah(_ surahId: UInt16) {
        if let target = try? engine.pageForVerse(script: script, verseKey: VerseKey(surah: surahId, ayah: 1)) {
            jumpNonce &+= 1
            listSurahJumpNonce &+= 1
            listSurahJump = ReadingListSurahJump(surah: surahId, page: target, nonce: listSurahJumpNonce)
            startRecentRead(page: target)
            onPageSettled(target)
            askSurah(surahId, page: target)
        }
    }

    public func jumpToJuz(_ juz: UInt8) {
        if let target = try? engine.pageForJuz(juz: juz, script: script) {
            jumpNonce &+= 1
            listSurahJump = nil
            startRecentRead(page: target)
            onPageSettled(target)
        }
    }

    public func jumpToHizb(_ hizb: UInt8) {
        let target = MushafMetadata.startPageForHizb(hizb, script: script)
        jumpNonce &+= 1
        listSurahJump = nil
        startRecentRead(page: target)
        onPageSettled(target)
    }

    public func jumpToVerse(_ verseKey: VerseKey, openActionsSheet: Bool = false) {
        if let target = try? engine.pageForVerse(script: script, verseKey: verseKey) {
            jumpNonce &+= 1
            startRecentRead(page: target)
            onPageSettled(target)
            // The surah lists, search, links and saved verses all name what they open (`initialSurahId`).
            askSurah(verseKey.surah, page: target)
        }
        if openActionsSheet {
            openVerseActionsHub(verseKey: verseKey)
        }
    }

    /// Deep-links to `verseKey`, turns to its page, and flashes the verse for 3 s (RN `WORD_FLASH_MS`).
    /// `flashWords` are the words a search matched; they flash with the verse.
    public func highlightSearchResult(verseKey: VerseKey, wordPosition: UInt16? = nil, flashWords: [UInt16] = []) {
        listSurahJump = nil
        jumpToVerse(verseKey, openActionsSheet: false)
        searchHighlightedVerse = verseKey
        searchHighlightedWordPosition = wordPosition
        searchHighlightedWords = Set(flashWords).union(wordPosition.map { [$0] } ?? [])
        searchHighlightedWordIds = nil
        searchHighlightedUnitKey = nil
        searchHighlightNonce &+= 1
        searchFlashTask?.cancel()
        // The 3 s start once the page has content, so that a slow first load does not use them up unseen.
        let pageLoad = windowHydrationTask
        let listLoad = readingListTask
        searchFlashTask = Task { @MainActor [weak self] in
            await pageLoad?.value
            await listLoad?.value
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.searchHighlightedVerse = nil
            self.searchHighlightedWordPosition = nil
            self.searchHighlightedWords = []
            self.searchHighlightedWordIds = nil
            self.searchHighlightedUnitKey = nil
        }
    }

    /// Opens and flashes one verse in the numbering of the rewayah on screen.
    func openSearchTarget(_ target: MushafVerseTarget, flashWords: [UInt16] = []) {
        highlightSearchResult(verseKey: target.pageVerseKey, flashWords: flashWords)
        searchHighlightedWordIds = target.wordIds
        searchHighlightedUnitKey = target.rewayah == .hafs ? nil : target.displayKey
    }

    // MARK: - Toasts

    public func showToast(title: String, message: String? = nil, preset: MushafToastPreset = .none) {
        let notice = MushafToastNotice(title: title, message: message, preset: preset)
        activeToast = notice
        toastDismissTask?.cancel()
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled, let self, self.activeToast?.id == notice.id else { return }
            self.activeToast = nil
        }
    }

    public func dismissToast() {
        toastDismissTask?.cancel()
        toastDismissTask = nil
        activeToast = nil
    }

    // MARK: - Private Helpers

    func translatedOrFallback(_ key: String, params: [TranslationParam] = [], fallback: String) -> String {
        let val = params.isEmpty
            ? engine.translateLocalized(key, localizeDigits: true)
            : engine.translateWithLocalized(key: key, params: params, localizeDigits: true)
        return (val.isEmpty || val == key) ? fallback : val
    }

    public func applyKeepScreenOn() {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = keepScreenOn
        #endif
    }

    public func releaseKeepScreenOn() {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
    }
}
