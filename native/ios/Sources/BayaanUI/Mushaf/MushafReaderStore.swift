import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Reader Mode, Page Design, Text Weight & Toasts Models

public enum MushafReadingMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case classicPage = "Mushaf"
    case dualSpread = "Spread"
    case verseByVerse = "Verse by Verse"

    public var id: String { rawValue }
    public var displayName: String { rawValue }
}

public enum MushafPageDesign: String, CaseIterable, Codable, Sendable, Identifiable {
    case book = "Book"
    case fullscreen = "Fullscreen"

    public var id: String { rawValue }
    public var displayName: String { rawValue }
}

public enum MushafTextWeight: String, CaseIterable, Codable, Sendable, Identifiable {
    case normal = "Normal"
    case medium = "Medium"
    case bold = "Bold"

    public var id: String { rawValue }
    public var displayName: String { rawValue }

    public var subtitle: String {
        switch self {
        case .normal: return "Original mushaf weight"
        case .medium: return "Slightly more prominent"
        case .bold: return "Maximum prominence"
        }
    }

    public var swiftUIWeight: Font.Weight {
        switch self {
        case .normal: return .regular
        case .medium: return .medium
        case .bold: return .semibold
        }
    }
}

public enum MushafOrientationLock: String, CaseIterable, Codable, Sendable, Identifiable {
    case auto = "Auto"
    case portrait = "Portrait"
    case landscape = "Landscape"

    public var id: String { rawValue }
    public var displayName: String { rawValue }
}

public enum MushafToastPreset: String, Equatable, Sendable {
    case none
    case info
    case error
}

public struct MushafToastNotice: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let message: String?
    public let preset: MushafToastPreset

    public init(id: UUID = UUID(), title: String, message: String? = nil, preset: MushafToastPreset = .none) {
        self.id = id
        self.title = title
        self.message = message
        self.preset = preset
    }
}

public enum MushafPlaybackNumberingMode: String, Equatable, Sendable {
    case tracked
    case disabled
}

public struct VerseByVerseRowItem: Identifiable, Hashable, Sendable {
    public var id: String { rowKey }
    public let rowKey: String
    public let verseKey: VerseKey
    public let unitKey: String?
    public let displayVerseLabel: String?
    public let rewayahAyah: UInt16?
    public let hafsKeys: [VerseKey]
    public let arabicText: String
    public let tajweedSpans: [LineTajweedSpanModel]
    public let allahNameSpans: [AllahNameSpanModel]
    public let readingWords: [ReadingWordProjectionModel]
    public let basmalaText: String?
    public let translations: [VerseTranslationModel]
    public let wbwWords: [WbwWord]
    public let transliteration: String
    public let isSurahStart: Bool
    public let showBismillah: Bool
    /// True for unnumbered Fatiha Basmala (`1:0`) in Medinan/Basran counts (Warsh/Qalun/Duri/Susi).
    public let isUnnumberedBasmala: Bool
    /// Hafs verses of the row that the rewayah divides; each takes a note under the translations.
    public let sharedTranslations: [SharedHafsVerse]

    public init(
        rowKey: String? = nil,
        verseKey: VerseKey,
        unitKey: String? = nil,
        displayVerseLabel: String? = nil,
        rewayahAyah: UInt16? = nil,
        hafsKeys: [VerseKey] = [],
        arabicText: String,
        tajweedSpans: [LineTajweedSpanModel] = [],
        allahNameSpans: [AllahNameSpanModel] = [],
        readingWords: [ReadingWordProjectionModel] = [],
        basmalaText: String? = nil,
        translations: [VerseTranslationModel],
        wbwWords: [WbwWord],
        transliteration: String = "",
        isSurahStart: Bool,
        showBismillah: Bool,
        isUnnumberedBasmala: Bool = false,
        sharedTranslations: [SharedHafsVerse] = []
    ) {
        self.rowKey = rowKey ?? (isUnnumberedBasmala ? "basmala-\(verseKey.surah)" : verseKey.keyString)
        self.verseKey = verseKey
        self.unitKey = unitKey ?? (isUnnumberedBasmala ? nil : verseKey.keyString)
        self.displayVerseLabel = displayVerseLabel ?? (isUnnumberedBasmala ? nil : verseKey.keyString)
        self.rewayahAyah = rewayahAyah ?? (isUnnumberedBasmala ? nil : verseKey.ayah)
        self.hafsKeys = hafsKeys.isEmpty ? [verseKey] : hafsKeys
        self.arabicText = arabicText
        self.tajweedSpans = tajweedSpans
        self.allahNameSpans = allahNameSpans
        self.readingWords = readingWords
        self.basmalaText = basmalaText
        self.translations = translations
        self.wbwWords = wbwWords
        self.transliteration = transliteration
        self.isSurahStart = isSurahStart
        self.showBismillah = showBismillah
        self.isUnnumberedBasmala = isUnnumberedBasmala
        self.sharedTranslations = sharedTranslations
    }
}

public struct SelectedVerseHit: Identifiable, Hashable, Sendable {
    public var id: String { "\(verseKey.keyString):\(wordPosition ?? 0):\(initialScreen.rawValue):\(wordStudyOnly)" }
    public let verseKey: VerseKey
    public let wordPosition: UInt16?
    public let initialScreen: VerseActionsInitialScreen
    public let wordStudyOnly: Bool
    public let unitKeys: [String]
    public let hafsKeys: [VerseKey]
    public let rangeLabel: String

    public init(
        verseKey: VerseKey,
        wordPosition: UInt16? = nil,
        initialScreen: VerseActionsInitialScreen = .hub,
        wordStudyOnly: Bool = false,
        unitKeys: [String] = [],
        hafsKeys: [VerseKey] = [],
        rangeLabel: String? = nil
    ) {
        self.verseKey = verseKey
        self.wordPosition = wordPosition
        self.initialScreen = initialScreen
        self.wordStudyOnly = wordStudyOnly
        // Kept empty when not given: only Hafs counts verses by the Hafs key (`VerseSelectionPayload`).
        self.unitKeys = unitKeys
        self.hafsKeys = hafsKeys.isEmpty ? [verseKey] : hafsKeys
        self.rangeLabel = rangeLabel ?? verseKey.keyString
    }

    public var payload: VerseSelectionPayload {
        VerseSelectionPayload(
            verseKey: verseKey,
            wordPosition: wordPosition,
            unitKeys: unitKeys,
            hafsKeys: hafsKeys,
            rangeLabel: rangeLabel,
            initialScreen: initialScreen,
            wordStudyOnly: wordStudyOnly
        )
    }
}

/// Main-actor bridge allowing zoomed `MushafPageFrameView` / `MushafPageCanvasView` surfaces to
/// keep floating Mushaf chrome cleanly hidden while zoomed (`zoomScale > 1.02`) without tight
/// coupling to external pager wrappers.
@MainActor
internal final class MushafZoomChromeBridge {
    static let shared = MushafZoomChromeBridge()

    private var listeners: [ObjectIdentifier: @MainActor (Bool, UInt16) -> Void] = [:]

    private init() {}

    func register(owner: AnyObject, handler: @escaping @MainActor (Bool, UInt16) -> Void) -> ObjectIdentifier {
        let id = ObjectIdentifier(owner)
        listeners[id] = handler
        return id
    }

    func unregister(id: ObjectIdentifier) {
        listeners.removeValue(forKey: id)
    }

    func notify(isZoomed: Bool, pageNumber: UInt16) {
        for handler in listeners.values {
            handler(isZoomed, pageNumber)
        }
    }
}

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
    public private(set) var rendererResolution: RendererResolutionModel
    public private(set) var rewayahTaxonomy: [RewayahTaxonomyEntryModel] = []
    /// Non-nil when a saved non-Hafs rewayah failed to load and fell back to Hafs (`rewayahFallbackNotice.ts`).
    public var rewayahFallbackFrom: RewayahId? = nil
    /// The shown rewayah, when its page words cannot be read. The host records the fallback with
    /// `recordRewayahStartupFallback` and must not save the Hafs it then shows.
    public private(set) var missingTextRewayah: RewayahId?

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

    @ObservationIgnored private var isHydratingSettings: Bool = false
    @ObservationIgnored private var hasHydratedCatalogAndSettings: Bool = false
    @ObservationIgnored private var hasLoadedReciterCatalog: Bool = false
    @ObservationIgnored private var hasRegisteredZoomBridge: Bool = false
    @ObservationIgnored private var shouldLoadReciterCatalogOnHydrate: Bool = true
    @ObservationIgnored private let initExplicitTajweed: Bool?
    @ObservationIgnored private let initExplicitReadingMode: MushafReadingMode?
    @ObservationIgnored private var chromeWasVisibleBeforeZoom: Bool = false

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

    public private(set) var loadedPages: [UInt16: PageLayout] = [:]
    public private(set) var shapedPages: [UInt16: ShapedPageModel] = [:]
    public private(set) var pageDecorations: [UInt16: PageDecorationsModel] = [:]
    public private(set) var pageTajweedSpans: [UInt16: [LineTajweedSpansModel]] = [:]
    public private(set) var pageRewayahDiffs: [UInt16: PageRewayahDiffsModel] = [:]
    public private(set) var pageAllahNameSpans: [UInt16: [LineAllahNameSpansModel]] = [:]
    public private(set) var pageAllahNameWordKeys: [UInt16: Set<String>] = [:]
    public private(set) var pageThemeZebraVerseKeys: [UInt16: Set<VerseKey>] = [:]
    public private(set) var pageBasmalaTexts: [UInt16: String] = [:]
    public private(set) var qcfPages: [UInt16: QcfPageModel] = [:]
    public private(set) var currentSpread: PageSpreadModel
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
    public private(set) var searchHighlightNonce: UInt64 = 0
    /// Grows with every jump, so that the vertical scroll also goes back to the top of the current page.
    public private(set) var jumpNonce: UInt64 = 0
    /// The surah last picked in "Go to surah"; the continuous list scrolls to its heading.
    public private(set) var listSurahJump: ReadingListSurahJump?
    @ObservationIgnored private var listSurahJumpNonce: UInt64 = 0
    public private(set) var bookmarks: [Bookmark] = []
    public private(set) var bookmarkedVerses: Set<VerseKey> = []
    public private(set) var highlightsByVerse: [VerseKey: VerseHighlight] = [:]
    public private(set) var notedVerses: Set<VerseKey> = []
    /// The verses of the shown rewayah on the loaded pages, and what is saved on them.
    private var verseUnits = MushafShownVerses(rewayah: .hafs)
    @ObservationIgnored private var verseUnitSurahs: Set<UInt16> = []
    private var bookmarkedBand: MushafVerseBand = .empty
    private var highlightedBands: [String: MushafVerseBand] = [:]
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

    /// What the last start of the reader asked for, until the reader stops it.
    private struct ReaderStart: Equatable {
        let reciterId: String
        let rewayatId: String
        let surah: UInt16
    }

    private var readerStart: ReaderStart?
    @ObservationIgnored private var isWatchingSession = false
    /// Grows with every start, so that the same refusal twice in a row is reported twice.
    public private(set) var audioStartSerial: UInt64 = 0

    /// Lock-protected cancellation bag automatically cancelling all active background shaping,
    /// hydration, and reading-list tasks when `MushafReaderStore` deinitializes (`[R3-B1]`).
    private final class PendingWorkCancellationBag: @unchecked Sendable {
        private let lock = NSLock()
        private var windowHydrationTask: Task<Void, Never>?
        private var windowHydrationCanceller: MushafOperationCanceller?
        private var shapingTask: Task<Void, Never>?
        private var shapingCanceller: MushafOperationCanceller?
        private var readingListTask: Task<Void, Never>?
        private var readingListCanceller: MushafOperationCanceller?
        private var toastDismissTask: Task<Void, Never>?
        private var searchFlashTask: Task<Void, Never>?
        private var zoomBridgeOwnerId: ObjectIdentifier?

        func setZoomBridgeOwnerId(_ id: ObjectIdentifier?) {
            lock.lock()
            zoomBridgeOwnerId = id
            lock.unlock()
        }

        func setWindowHydration(task: Task<Void, Never>?, canceller: MushafOperationCanceller?) {
            lock.lock()
            windowHydrationTask = task
            windowHydrationCanceller = canceller
            lock.unlock()
        }

        func setShaping(task: Task<Void, Never>?, canceller: MushafOperationCanceller?) {
            lock.lock()
            shapingTask = task
            shapingCanceller = canceller
            lock.unlock()
        }

        func setReadingList(task: Task<Void, Never>?, canceller: MushafOperationCanceller?) {
            lock.lock()
            readingListTask = task
            readingListCanceller = canceller
            lock.unlock()
        }

        func setToastDismiss(task: Task<Void, Never>?) {
            lock.lock()
            toastDismissTask = task
            lock.unlock()
        }

        func setSearchFlash(task: Task<Void, Never>?) {
            lock.lock()
            searchFlashTask = task
            lock.unlock()
        }

        func cancelAll() {
            lock.lock()
            let wt = windowHydrationTask
            let wc = windowHydrationCanceller
            let st = shapingTask
            let sc = shapingCanceller
            let rt = readingListTask
            let rc = readingListCanceller
            let tt = toastDismissTask
            let ft = searchFlashTask
            let zId = zoomBridgeOwnerId
            windowHydrationTask = nil
            windowHydrationCanceller = nil
            shapingTask = nil
            shapingCanceller = nil
            readingListTask = nil
            readingListCanceller = nil
            toastDismissTask = nil
            searchFlashTask = nil
            zoomBridgeOwnerId = nil
            lock.unlock()

            wc?.cancel()
            wt?.cancel()
            sc?.cancel()
            st?.cancel()
            rc?.cancel()
            rt?.cancel()
            tt?.cancel()
            ft?.cancel()
            if let zId {
                Task { @MainActor in
                    MushafZoomChromeBridge.shared.unregister(id: zId)
                }
            }
        }

        deinit {
            cancelAll()
        }
    }

    @ObservationIgnored private let cancellationBag = PendingWorkCancellationBag()
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>? {
        didSet { cancellationBag.setToastDismiss(task: toastDismissTask) }
    }
    @ObservationIgnored private var searchFlashTask: Task<Void, Never>? {
        didSet { cancellationBag.setSearchFlash(task: searchFlashTask) }
    }
    @ObservationIgnored private var lastAnnouncedPlayingRewayahKey: String?
    @ObservationIgnored private var dragStartWordId: UInt32?
    @ObservationIgnored private var lastDragUnitKeys: [String] = []

    // MARK: - Multi-Translation & Audio Strip State

    public static let reciterPrefKey = "ui.mushafPlayerReciterId"
    public static let rewayatPrefKey = "ui.mushafPlayerRewayatId"
    public static let playbackRatePrefKey = "ui.mushafPlaybackRate"
    public static let scrollDirectionPrefKey = "ui.mushafScrollDirection"
    public static let transliterationFontSizePrefKey = "ui.mushafTransliterationFontSize"
    public static let translationFontSizePrefKey = "ui.mushafTranslationFontSize"
    public static let appearanceModePrefKey = "ui.themeAppearanceMode"

    public static func actualFontSize(forDisplayLevel level: Int) -> CGFloat {
        CGFloat(10 + (max(1, min(10, level)) - 1) * 4)
    }

    public static func displayLevel(forTranslationFontScale scale: Float) -> Int {
        let targetPt = Double(scale) * 18.0
        let rawLevel = Int(((targetPt - 10.0) / 4.0).rounded()) + 1
        return max(1, min(10, rawLevel))
    }

    public var selectedTranslationIds: [String] = ["saheeh"]
    public private(set) var availableTranslations: [TranslationEditionModel] = []
    public private(set) var availableTafaseer: [TafseerEditionModel] = []
    public private(set) var availableReciters: [ReciterOptionModel] = []
    public var activeReciterId: String = BayaanAudioPlayer.defaultReciterId
    public var autoPageTurnEnabled: Bool = true
    public var repeatRangeStart: VerseKey?
    public var repeatRangeEnd: VerseKey?
    public var verseRepeatCount: Int = 1
    public var rangeRepeatCount: Int = 1
    public private(set) var isAbRepeatActive: Bool = false
    /// The reader's own speed, saved apart from the main player's.
    public private(set) var savedPlaybackRate: Float = 1.0

    // MARK: - Verse-by-Verse Projected Items

    public private(set) var verseByVerseItems: [VerseByVerseRowItem] = []

    // MARK: - Derived Contract Properties

    public var script: MushafScript { rendererResolution.layoutScript }
    /// Canonical active script preserving all 4 renderers (`.madani1405`, `.madani1421`, `.indoPak`, `.qcfV2`)
    /// for settings persistence and Share Studio font resolution.
    public var activeSettingsScript: MushafScript { renderer.settingsScript }
    public var totalPages: UInt16 { rendererResolution.totalPages }
    public var drawsQcf: Bool { rendererResolution.usesQcfGlyphs }
    public var effectiveTajweedEnabled: Bool { tajweedEnabled && rendererResolution.tajweedAllowed }
    public var effectiveRewayahDiffsEnabled: Bool { showRewayahDiffs && rewayah != .hafs }
    public var isRecitationAvailable: Bool {
        #if os(iOS)
        return rewayah == .hafs
        #else
        return false
        #endif
    }

    /// Returns `true` iff hidden-text masking should actively hide unrevealed words on Mushaf pages:
    /// strictly gated on `recitationHideText`, an active Hafs recitation take (`isRecitationActive`),
    /// and Hafs recitation availability (`useRecitationHiddenText.ts:30-36`).
    public func effectiveRecitationHideText(isRecitationActive: Bool) -> Bool {
        recitationHideText && isRecitationActive && isRecitationAvailable
    }

    public var themeSpec: MushafReadingThemeSpec {
        if let def = readingThemeDefinitions.first(where: { $0.id == readingThemeId.rawValue }) {
            return MushafReadingThemeSpec.from(definition: def)
        }
        return MushafReadingThemeSpec.spec(for: readingThemeId)
    }

    public var language: LanguageCode { engine.currentLanguage() }

    /// Strictly true ONLY when the Mushaf audio channel owns active playback — never
    /// hijacked by outside `.main` Quran playback or `.adhkar` playback (`develop-ref` parity).
    public var isMushafAudioChannel: Bool {
        player.playbackState.activeSource == .mushaf
            || player.activeChannel == .mushaf
            || player.mushafState.active
    }

    public var activePlayingVerse: VerseKey? {
        guard isAudioActive else { return nil }
        guard player.mushafState.active else { return player.activeVerseKey }
        return Self.recitedVerse(
            in: player.mushafState,
            isInBasmalaIntro: player.isInBasmalaIntro && player.activeChannel == .mushaf
        )
    }

    /// First Hafs verse of the timing entry the reader's player is on. The player's own `activeVerseKey`
    /// lags behind it while paused, and still names the previous recitation while a surah loads.
    nonisolated static func recitedVerse(
        in state: MushafPlaybackSnapshotModel,
        isInBasmalaIntro: Bool
    ) -> VerseKey? {
        guard state.active, state.hasTimestamps, !isInBasmalaIntro,
              let first = state.currentVerseKeys.first
        else { return nil }
        return try? VerseKey.parse(first)
    }

    public var isAudioActive: Bool {
        (isMushafAudioChannel && player.playbackState.status != .idle)
            || player.mushafState.active
    }
    public var isAudioPlaying: Bool {
        guard isMushafAudioChannel else { return false }
        if player.mushafState.active {
            return !player.mushafState.paused
        }
        return player.playbackState.status == .playing
    }
    public var isAudioLoading: Bool {
        guard isMushafAudioChannel else { return false }
        // The state is the main player's while it has taken over from a paused reader.
        if player.mushafState.active, player.activeChannel != .mushaf { return false }
        return player.playbackState.status == .loading || player.playbackState.status == .buffering
    }
    public var playbackRate: Float {
        player.mushafState.active ? player.mushafState.rate : savedPlaybackRate
    }

    public var audioNumberingMode: MushafPlaybackNumberingMode {
        let session = player.mushafState
        return session.active && session.numberingMode == .disabled ? .disabled : .tracked
    }

    /// The verse asked for, when the surah plays from its beginning instead.
    public var audioIgnoredStartVerseKey: String? {
        let session = player.mushafState
        return session.active ? session.ignoredStartVerseKey : nil
    }

    /// Why the reader's last start plays nothing (a `MushafPlaybackErrorCode`).
    public var audioTimestampError: String? {
        guard !player.mushafState.active, let start = readerStart else { return nil }
        let onDevice = engine.timestampsLocalSurahStatus(rewayatId: start.rewayatId, surah: start.surah).isCached
        // The catalogue is only asked when the timings are not here, not on every redraw after a playback.
        return MushafReaderPlaybackRules.startError(
            reported: player.lastMushafErrorMessage,
            timingsOnDevice: onDevice,
            reciterHasTimings: !onDevice && recordingHasTimings(start)
        )?.rawValue
    }

    private func recordingHasTimings(_ start: ReaderStart) -> Bool {
        let reciter = try? engine.reciter(id: start.reciterId)
        guard let stream = reciter?.rewayat.first(where: { $0.id == start.rewayatId }), stream.hasTimestamps
        else { return false }
        return stream.timestampsSurahList.isEmpty || stream.timestampsSurahList.contains(start.surah)
    }

    public func clearAudioTimestampError() {
        readerStart = nil
    }
    public var activeReciterName: String {
        activeReciterName(for: language)
    }

    /// Resolves the localized display name for any Mushaf reciter dynamically for `language`
    /// so toolbar pills, playback options sheets, and player metadata update immediately on language switch.
    public func reciterDisplayName(
        for reciterId: String,
        fallbackName: String? = nil,
        language: LanguageCode? = nil
    ) -> String {
        let resolvedLang = language ?? self.language
        let isArabic = resolvedLang == .ar || engine.isLanguageRTL(resolvedLang)
        if !reciterId.isEmpty,
           let localized = try? engine.reciterDisplayName(reciterId: reciterId, arabic: isArabic) {
            let trimmed = localized.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        if let fallbackName {
            let trimmed = fallbackName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        if !reciterId.isEmpty,
           let cached = availableReciters.first(where: { $0.reciterId == reciterId })?.name {
            let trimmed = cached.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return translatedOrFallback(
            "settings:credits.items.alafasyTitle",
            fallback: isArabic ? "مشاري راشد العفاسي" : "Mishary Rashid Alafasy"
        )
    }

    public func reciterDisplayName(
        _ reciter: ReciterOptionModel,
        language: LanguageCode? = nil
    ) -> String {
        reciterDisplayName(for: reciter.reciterId, fallbackName: reciter.name, language: language)
    }

    public func activeReciterName(for language: LanguageCode) -> String {
        let cached = availableReciters.first(where: { $0.reciterId == activeReciterId })?.name
        return reciterDisplayName(for: activeReciterId, fallbackName: cached, language: language)
    }

    /// The note under a translation of a Hafs verse that the shown rewayah divides.
    public func sharedTranslationNote(_ verse: SharedHafsVerse) -> String {
        BayaanPlayerStudyL10n.tWith(
            "native:verseUnits.sharedTranslation",
            params: [
                TranslationParam(key: "hafs", value: verse.hafsKey.keyString),
                TranslationParam(key: "rewayah", value: localizedShortRewayahLabel(rewayah)),
                TranslationParam(key: "verses", value: SharedHafsVerse.list(verse.unitKeys, language: language)),
            ],
            engine: engine,
            language: language,
            en: "Translation of all of Hafs {{hafs}}, which {{rewayah}} divides between verses {{verses}}.",
            ar: "ترجمة الآية {{hafs}} برواية حفص كاملةً، وهي في رواية {{rewayah}} مقسومة بين {{verses}}."
        )
    }

    /// Resolves the localized short label for a bundled rewayah using bundled `content:rewayah.short.*` keys.
    public func localizedShortRewayahLabel(_ id: RewayahId) -> String {
        let keySlug: String
        switch id {
        case .hafs: keySlug = "hafs"
        case .warsh: keySlug = "warsh"
        case .qalun: keySlug = "qalun"
        case .shubah: keySlug = "shubah"
        case .duri: keySlug = "al-duri-abi-amr"
        case .susi: keySlug = "al-susi"
        case .bazzi: keySlug = "al-bazzi"
        case .qunbul: keySlug = "qunbul"
        }
        let key = "content:rewayah.short.\(keySlug)"
        let translated = engine.translateLocalized(key, localizeDigits: true)
        if !translated.isEmpty && translated != key {
            return translated
        }
        if engine.isLanguageRTL(language) {
            if let entry = rewayahTaxonomy.first(where: { $0.bundledId == id }), !entry.shortNameArabic.isEmpty {
                return entry.shortNameArabic
            }
            switch id {
            case .hafs: return "حفص"
            case .warsh: return "ورش"
            case .qalun: return "قالون"
            case .shubah: return "شعبة"
            case .duri: return "الدوري (أبو عمرو)"
            case .susi: return "السوسي"
            case .bazzi: return "البزي"
            case .qunbul: return "قنبل"
            }
        }
        return MushafMetadata.shortRewayahLabel(id)
    }
    public var hasActiveAbRepeat: Bool {
        isAbRepeatActive && repeatRangeStart != nil && repeatRangeEnd != nil
    }

    /// Anchor verse highlighted on canvas / Reading List; strictly `nil` when opened in
    /// `wordStudyOnly` mode (e.g. Warsh unnumbered Fatiha Basmala `1:0`).
    public var selectedVerseForHighlight: VerseKey? {
        guard let hit = selectedHit, !hit.wordStudyOnly else { return nil }
        return hit.verseKey
    }

    public var selectedVerseKeysOnCanvas: Set<VerseKey> {
        if let drag = activeDragSelection, !drag.isEmpty {
            return Set(drag.parsedHafsVerseKeys)
        }
        if let payload = activeSelectionPayload, !payload.wordStudyOnly {
            return Set(payload.hafsKeys)
        }
        if let hit = selectedHit, !hit.wordStudyOnly {
            return Set(hit.hafsKeys)
        }
        return []
    }

    /// Selection, playback and saved marks in the verses the shown rewayah counts.
    public var verseBands: MushafVerseBands {
        // Between a rewayah switch and its first loaded page no verse of the new text is known.
        let isCurrent = verseUnits.rewayah == rewayah
        let units = isCurrent ? verseUnits : MushafShownVerses(rewayah: rewayah)
        return MushafVerseBands(
            selected: selectedBand(units),
            playing: playingBand(units),
            bookmarked: isCurrent ? bookmarkedBand : .empty,
            highlighted: isCurrent ? highlightedBands : [:]
        )
    }

    private func selectedBand(_ units: MushafShownVerses) -> MushafVerseBand {
        if let drag = activeDragSelection, !drag.isEmpty { return units.selected(drag) }
        guard let payload = activeSelectionPayload, !payload.wordStudyOnly else { return .empty }
        return units.selected(unitKeys: payload.unitKeys, hafsKeys: payload.hafsKeys)
    }

    /// The player's verse timings while they belong to what the reader plays: they are the main player's
    /// while it has taken over from a paused reader.
    var readerTimingMapping: SurahTimingMappingModel? {
        player.mushafState.active && player.activeChannel != .mushaf ? nil : player.currentSurahMapping
    }

    private func playingBand(_ units: MushafShownVerses) -> MushafVerseBand {
        let session = player.mushafState
        let mapping = readerTimingMapping
        let entry = session.active
            ? MushafShownVerses.recitedEntry(in: session, mapping: mapping)
            : player.currentMappedAyah
        // The entry is ahead of `activePlayingVerse` when the reader skips a verse while paused.
        let recited = entry.flatMap { $0.primaryHafsAyah > 0 ? VerseKey(surah: $0.surah, ayah: $0.primaryHafsAyah) : nil }
        return units.playing(
            activePlayingVerse.map { recited ?? $0 },
            entry: entry,
            mapping: mapping,
            sessionVerseKeys: session.active ? session.currentVerseKeys : []
        )
    }

    /// The surah whose opening basmala the reader's player is reciting: its basmala line is lit instead of a verse.
    public var playingBasmalaSurah: UInt16? {
        guard isAudioActive else { return nil }
        guard player.mushafState.active else {
            return player.isInBasmalaIntro ? player.playbackState.currentTrack?.surah : nil
        }
        return Self.recitedBasmalaSurah(
            in: player.mushafState,
            isInBasmalaIntro: player.isInBasmalaIntro && player.activeChannel == .mushaf
        )
    }

    nonisolated static func recitedBasmalaSurah(
        in state: MushafPlaybackSnapshotModel,
        isInBasmalaIntro: Bool
    ) -> UInt16? {
        guard state.active, state.numberingMode != .disabled, isInBasmalaIntro, state.currentSurah > 0 else { return nil }
        return state.currentSurah
    }

    /// The surah the header names on the current page.
    public var headerSurah: SurahMeta? {
        MushafMetadata.headerSurah(page: currentPage, asked: askedSurah, surahs: surahs, script: script)
    }

    public var headerSurahId: UInt16? { headerSurah?.id }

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

    /// Synchronously refreshes lightweight persisted settings (scroll direction, appearance,
    /// font sizes, keepScreenAwake) without re-fetching heavy catalogs.
    public func syncPersistedSettingsFromEngine() {
        hydrateSettingsSnapshotFromEngine(tajweedOverride: nil, readingModeOverride: nil)
    }

    private func hydrateSettingsSnapshotFromEngine(
        tajweedOverride: Bool?,
        readingModeOverride: MushafReadingMode?
    ) {
        self.isHydratingSettings = true
        defer { self.isHydratingSettings = false }

        if let savedSettings = try? engine.getAppSettings() {
            let readingModePref = (try? engine.getPreference(key: "ui.mushafReadingMode"))
                .flatMap(MushafReadingMode.init(rawValue:))
            if savedSettings.viewMode == "list" {
                self.readingMode = .verseByVerse
            } else if let prefMode = readingModePref, prefMode != .verseByVerse {
                self.readingMode = prefMode
            } else {
                self.readingMode = .classicPage
            }
            self.pageDesign = savedSettings.pageDesign == "fullscreen" ? .fullscreen : .book
            let rawScroll = savedSettings.scrollDirection.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if rawScroll == "vertical" || rawScroll == "horizontal" {
                self.scrollDirection = rawScroll
            } else if let prefScroll = (try? engine.getPreference(key: Self.scrollDirectionPrefKey))?.lowercased(),
                      prefScroll == "vertical" || prefScroll == "horizontal" {
                self.scrollDirection = prefScroll
            } else {
                self.scrollDirection = "horizontal"
            }
            if let savedAppearance = BayaanAppearanceSegment(rawValue: savedSettings.appearanceMode) {
                self.appearanceMode = savedAppearance
            } else if let prefAppearance = (try? engine.getPreference(key: Self.appearanceModePrefKey))
                .flatMap(BayaanAppearanceSegment.init(rawValue:)) {
                self.appearanceMode = prefAppearance
            }
            switch savedSettings.arabicTextWeight.lowercased() {
            case "bold": self.arabicTextWeight = .bold
            case "medium": self.arabicTextWeight = .medium
            default: self.arabicTextWeight = .normal
            }
            self.showThemes = savedSettings.showThemes
            self.wbwInlineEnabled = savedSettings.showWbw
            self.fontScale = min(max(0.75, savedSettings.arabicFontScale), 1.8)
            if let savedTransPref = (try? engine.getPreference(key: Self.translationFontSizePrefKey))
                .flatMap(Int.init) {
                self.translationFontSizeLevel = max(1, min(10, savedTransPref))
            } else if savedSettings.translationFontScale > 0 {
                self.translationFontSizeLevel = Self.displayLevel(forTranslationFontScale: savedSettings.translationFontScale)
            }
            if let savedTranslitPref = (try? engine.getPreference(key: Self.transliterationFontSizePrefKey))
                .flatMap(Int.init) {
                self.transliterationFontSizeLevel = max(1, min(10, savedTranslitPref))
            }
            self.tajweedEnabled = savedSettings.tajweedEnabled
            self.showRewayahDiffs = savedSettings.rewayahHighlightsEnabled
            self.allahNameHighlightEnabled = savedSettings.allahNameHighlightColor != .none
            if let palette = AllahNameHighlightPalette(rawValue: savedSettings.chosenAllahNameHighlightColor.rawValue) {
                self.allahNamePalette = palette
            }
            if !savedSettings.activeTranslationIds.isEmpty {
                self.selectedTranslationIds = savedSettings.activeTranslationIds
            }
            self.keepScreenOn = savedSettings.keepScreenAwake
            self.recitationHideText = savedSettings.recitationHideText
            self.recitationCheckMistakes = savedSettings.recitationCheckMistakes
            self.recitationMistakeHaptics = savedSettings.recitationMistakeHaptics
        } else {
            if let prefScroll = (try? engine.getPreference(key: Self.scrollDirectionPrefKey))?.lowercased(),
               prefScroll == "vertical" || prefScroll == "horizontal" {
                self.scrollDirection = prefScroll
            }
            if let prefAppearance = (try? engine.getPreference(key: Self.appearanceModePrefKey))
                .flatMap(BayaanAppearanceSegment.init(rawValue:)) {
                self.appearanceMode = prefAppearance
            }
            if let savedTransPref = (try? engine.getPreference(key: Self.translationFontSizePrefKey))
                .flatMap(Int.init) {
                self.translationFontSizeLevel = max(1, min(10, savedTransPref))
            }
            if let savedTranslitPref = (try? engine.getPreference(key: Self.transliterationFontSizePrefKey))
                .flatMap(Int.init) {
                self.transliterationFontSizeLevel = max(1, min(10, savedTranslitPref))
            }
        }
        self.savedPlaybackRate = MushafReaderPlaybackRules.savedRate(
            preference: (try? engine.getPreference(key: Self.playbackRatePrefKey)) ?? nil,
            migratedStore: (try? engine.getPreference(key: "mushaf-player-store")) ?? nil
        )
        if let tajweedOverride {
            self.tajweedEnabled = tajweedOverride
        }
        if let readingModeOverride {
            self.readingMode = readingModeOverride
        }
        let activeLang = engine.currentLanguage()
        let savedAids = (try? engine.getReadingAidsForLanguage(activeLang))
            ?? engine.defaultReadingAidsForLanguage(activeLang)
        self.showTranslationsInVerseMode = savedAids.showTranslation
        self.showTransliterationInVerseMode = savedAids.showTransliteration
        self.wbwShowTranslation = savedAids.wbwShowTranslation
        self.wbwShowTransliteration = savedAids.wbwShowTransliteration
    }

    /// Populates `availableReciters` once on demand (e.g. when Playback Settings opens).
    public func ensureReciterCatalogLoaded() {
        guard !hasLoadedReciterCatalog else { return }
        let activeLang = engine.currentLanguage()
        let isArabicCatalog = activeLang == .ar || engine.isLanguageRTL(activeLang)
        applyReciterList(
            Self.reciterList(engine: engine, dataSource: dataSource, isArabicCatalog: isArabicCatalog)
        )
    }

    /// Lists the reciters again after the catalogue changed.
    public func reloadReciterCatalogIfLoaded() {
        guard hasLoadedReciterCatalog else { return }
        hasLoadedReciterCatalog = false
        ensureReciterCatalogLoaded()
    }

    private func loadReciterCatalogInBackground() {
        guard !hasLoadedReciterCatalog else { return }
        let eng = self.engine
        let ds = self.dataSource
        let activeLang = eng.currentLanguage()
        let isArabicCatalog = activeLang == .ar || eng.isLanguageRTL(activeLang)
        Task.detached(priority: .utility) { [weak self] in
            let loaded = Self.reciterList(engine: eng, dataSource: ds, isArabicCatalog: isArabicCatalog)
            await MainActor.run { [weak self] in
                self?.applyReciterList(loaded)
            }
        }
    }

    private func applyReciterList(_ loaded: [ReciterOptionModel]) {
        guard !loaded.isEmpty else { return }
        hasLoadedReciterCatalog = true
        availableReciters = loaded
        syncPreferredReciter()
    }

    /// One row per recording with verse timings; every reciter once when none is known to have them
    /// (the offline fallback catalogue).
    private nonisolated static func reciterList(
        engine: any BayaanEngineProtocol,
        dataSource: (any MushafStudyDataSource)?,
        isArabicCatalog: Bool
    ) -> [ReciterOptionModel] {
        let catalog = (try? engine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        )) ?? []
        let timed = MushafReaderPlaybackRules.timedRows(catalog).map { row in
            makeReciterOption(
                from: row.reciter,
                stream: row.stream,
                id: row.id,
                engine: engine,
                isArabicCatalog: isArabicCatalog
            )
        }
        if !timed.isEmpty { return timed }
        let listed = dataSource?.getAvailableReciters() ?? []
        if !listed.isEmpty { return listed }
        return catalog.map { rec in
            makeReciterOption(
                from: rec,
                stream: MushafReaderPlaybackRules.stream(of: rec, chosen: nil, defaultId: nil, surah: nil),
                engine: engine,
                isArabicCatalog: isArabicCatalog
            )
        }
    }

    /// The row of `availableReciters` whose recording plays.
    public var selectedReciterOptionId: String {
        let recording = (try? engine.reciter(id: activeReciterId)).flatMap { rec in
            MushafReaderPlaybackRules.stream(of: rec, chosen: chosenRewayatId(), defaultId: defaultRewayatId(), surah: nil)
        }
        let rows = availableReciters.filter { $0.reciterId == activeReciterId }
        return (rows.first { $0.rewayahId == recording?.id } ?? rows.first)?.id ?? activeReciterId
    }

    /// The recording chosen in the reader, while its choice of reciter still stands.
    private func chosenRewayatId() -> String? {
        let reciter = (try? engine.getPreference(key: Self.reciterPrefKey)) ?? nil
        guard let reciter, !reciter.isEmpty else { return nil }
        return (try? engine.getPreference(key: Self.rewayatPrefKey)) ?? nil
    }

    private func defaultRewayatId() -> String? {
        (try? engine.getAppSettings())?.defaultRewayatId?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Applies an initial settings snapshot without firing SQLite persistence side effects (`[R3-B1]`).
    public func applyInitialSettingsSnapshot(_ apply: (MushafReaderStore) -> Void) {
        isHydratingSettings = true
        defer { isHydratingSettings = false }
        apply(self)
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
    private func restoreAskedSurah() {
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

    private static func computeLocalSpread(script: MushafScript, page: UInt16, totalPages: UInt16) -> PageSpreadModel {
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

    public func setEffectiveDualSpread(_ active: Bool) {
        guard isEffectiveDualSpread != active else { return }
        isEffectiveDualSpread = active
        loadWindowAround(currentPage)
    }

    public func activeWindowPages(centerPage: UInt16) -> Set<UInt16> {
        let total = totalPages
        if readingMode == .dualSpread || isEffectiveDualSpread {
            let spreadIdx = MushafMetadata.spreadIndexForPage(centerPage, totalPages: total)
            let count = MushafMetadata.spreadCount(totalPages: total)
            var pages = Set<UInt16>()
            for idx in max(0, spreadIdx - 1)...min(count - 1, spreadIdx + 1) {
                let pair = MushafMetadata.spreadForIndex(idx, totalPages: total)
                pages.insert(pair.rightPage)
                if let left = pair.leftPage { pages.insert(left) }
            }
            return pages
        } else {
            // The vertical scroll shows the pages below the current one too (short pages, tall screens).
            let radius: UInt16 = isVerticalScroll ? 2 : MushafReaderView.classicPageWindowRadius
            let low = centerPage > radius ? centerPage - radius : 1
            let high = min(total, centerPage + radius)
            return Set(low...high)
        }
    }

    private var lastMeasuredWidth: Float = 360
    private var lastMeasuredHeight: Float = 620
    private var lastMeasuredFontSize: Float = 20.0
    @ObservationIgnored private var hydratedBasmalaPages: Set<UInt16> = []
    @ObservationIgnored private var windowHydrationTask: Task<Void, Never>? {
        didSet { cancellationBag.setWindowHydration(task: windowHydrationTask, canceller: windowHydrationCanceller) }
    }
    @ObservationIgnored private var windowHydrationCanceller: MushafOperationCanceller? {
        didSet { cancellationBag.setWindowHydration(task: windowHydrationTask, canceller: windowHydrationCanceller) }
    }
    @ObservationIgnored private var windowHydrationGeneration: UInt64 = 0
    @ObservationIgnored private var activeHydrationKey: String?
    @ObservationIgnored private var shapingTask: Task<Void, Never>? {
        didSet { cancellationBag.setShaping(task: shapingTask, canceller: shapingCanceller) }
    }
    @ObservationIgnored private var shapingCanceller: MushafOperationCanceller? {
        didSet { cancellationBag.setShaping(task: shapingTask, canceller: shapingCanceller) }
    }
    @ObservationIgnored private var shapeGeneration: UInt64 = 0
    @ObservationIgnored private var readingListTask: Task<Void, Never>? {
        didSet { cancellationBag.setReadingList(task: readingListTask, canceller: readingListCanceller) }
    }
    @ObservationIgnored private var readingListCanceller: MushafOperationCanceller? {
        didSet { cancellationBag.setReadingList(task: readingListTask, canceller: readingListCanceller) }
    }
    @ObservationIgnored private var readingListGeneration: UInt64 = 0

    /// Monotonic counter incremented each time Phase 1 window hydration actually spawns a task.
    public var windowHydrationDispatchCount: UInt64 { windowHydrationGeneration }

    /// Monotonic counter incremented each time Phase 2 HarfBuzz shaping actually spawns a task.
    public var shapingDispatchCount: UInt64 { shapeGeneration }

    /// Awaits any in-flight off-main-thread window hydration (layouts, decorations, basmalas,
    /// theme zebra, QCF metadata) and Reading List tasks without waiting on background HarfBuzz shaping.
    public func awaitPendingLoads() async {
        while true {
            let wTask = windowHydrationTask
            let rTask = readingListTask
            await wTask?.value
            await rTask?.value
            if windowHydrationTask == wTask && readingListTask == rTask {
                break
            }
        }
    }

    /// Awaits in-flight off-main-thread HarfBuzz page shaping & overlay tasks.
    public func awaitPendingShaping() async {
        while true {
            let sTask = shapingTask
            await sTask?.value
            if shapingTask == sTask {
                break
            }
        }
    }

    public func updateViewportMetrics(widthPx: Float, fontSizePx: Float, heightPx: Float? = nil) {
        let clampedW = max(120, widthPx)
        let clampedF = max(12, fontSizePx)
        let clampedH = max(240, heightPx ?? lastMeasuredHeight)
        guard abs(clampedW - lastMeasuredWidth) > 3.0
                || abs(clampedF - lastMeasuredFontSize) > 0.5
                || abs(clampedH - lastMeasuredHeight) > 6.0
        else {
            return
        }
        lastMeasuredWidth = clampedW
        lastMeasuredFontSize = clampedF
        lastMeasuredHeight = clampedH
        shapedPages.removeAll(keepingCapacity: true)
        loadWindowAround(currentPage, viewportWidth: clampedW, fontSizePx: clampedF)
    }

    public func loadWindowAround(_ centerPage: UInt16, viewportWidth: Float? = nil, fontSizePx: Float? = nil) {
        let effectiveWidth = viewportWidth ?? lastMeasuredWidth
        let effectiveHeight = lastMeasuredHeight
        let effectiveFont = fontSizePx ?? lastMeasuredFontSize
        let currentRenderer = self.renderer
        let currentScript = self.script
        let currentRewayah = self.rewayah

        let activeWindow = activeWindowPages(centerPage: centerPage)
        loadedPages = loadedPages.filter { activeWindow.contains($0.key) }
        pageDecorations = pageDecorations.filter { activeWindow.contains($0.key) }
        pageBasmalaTexts = pageBasmalaTexts.filter { activeWindow.contains($0.key) }
        hydratedBasmalaPages = hydratedBasmalaPages.intersection(activeWindow)
        currentSpread = Self.computeLocalSpread(script: currentScript, page: centerPage, totalPages: totalPages)

        // Bounded 12-page LRU for HarfBuzz-shaped glyph pages + overlays
        let minKeep = centerPage > 6 ? centerPage - 6 : 1
        let maxKeep = min(totalPages, centerPage + 6)
        let keepRange = minKeep...maxKeep
        if shapedPages.count > 12 {
            shapedPages = shapedPages.filter { keepRange.contains($0.key) }
        }
        if pageTajweedSpans.count > 12 {
            pageTajweedSpans = pageTajweedSpans.filter { keepRange.contains($0.key) }
        }
        if pageRewayahDiffs.count > 12 {
            pageRewayahDiffs = pageRewayahDiffs.filter { keepRange.contains($0.key) }
        }
        if pageAllahNameSpans.count > 12 {
            pageAllahNameSpans = pageAllahNameSpans.filter { keepRange.contains($0.key) }
        }
        if pageAllahNameWordKeys.count > 12 {
            pageAllahNameWordKeys = pageAllahNameWordKeys.filter { keepRange.contains($0.key) }
        }
        if pageThemeZebraVerseKeys.count > 12 {
            pageThemeZebraVerseKeys = pageThemeZebraVerseKeys.filter { keepRange.contains($0.key) }
        }
        if qcfPages.count > 12 {
            qcfPages = qcfPages.filter { keepRange.contains($0.key) }
        }

        // Order activeWindow with centerPage first so the visible page lands immediately.
        var windowOrder: [UInt16] = []
        if activeWindow.contains(centerPage) { windowOrder.append(centerPage) }
        for p in activeWindow.sorted() where p != centerPage { windowOrder.append(p) }

        // Phase 2 shaping strictly targets `activeWindow` (nearest first) so we never burn CPU
        // shaping pages that are unmounted or evicted from `loadedPages`.
        let orderedTargets: [UInt16] = windowOrder.sorted { lhs, rhs in
            let dl = abs(Int(lhs) - Int(centerPage))
            let dr = abs(Int(rhs) - Int(centerPage))
            if dl != dr { return dl < dr }
            return lhs > rhs
        }

        let isDark = self.themeSpec.isDark
        let wantTajweed = self.effectiveTajweedEnabled
        let wantDiffs = self.effectiveRewayahDiffsEnabled
        let wantAllah = self.allahNameHighlightEnabled
        let wantThemes = self.showThemes
        let allahKey = self.allahNamePalette.rawValue
        let wantQcf = self.drawsQcf
        // Always forward the exact measured Digital Khatt font size (`1000 * (contentWidth / 17000) * 0.9`)
        // to Rust `shape_page_with_size` so `line_width` and `font_size` match `SkiaPage.tsx:187-189` 1:1.
        let explicitFontSizePx: Float? = effectiveFont
        let eng = self.engine
        let ds = self.dataSource

        let needLayoutPages = Set(windowOrder.filter { loadedPages[$0] == nil })
        let needDecorationPages: Set<UInt16> = ds == nil
            ? []
            : Set(windowOrder.filter { pageDecorations[$0] == nil || !hydratedBasmalaPages.contains($0) })
        let existingDecorations = self.pageDecorations
        let needThemeInWindow: Set<UInt16> = (wantThemes && ds != nil)
            ? Set(windowOrder.filter { pageThemeZebraVerseKeys[$0] == nil })
            : []
        let needQcfInWindow: Set<UInt16> = (wantQcf && ds != nil)
            ? Set(windowOrder.filter { qcfPages[$0] == nil })
            : []

        let missingWindow = windowOrder.filter { p in
            needLayoutPages.contains(p)
                || needDecorationPages.contains(p)
                || needThemeInWindow.contains(p)
                || needQcfInWindow.contains(p)
        }
        let needShaping = self.readingMode != .verseByVerse && ds != nil
        let missingShaped: [UInt16] = needShaping
            ? orderedTargets.filter { p in
                (!wantQcf && shapedPages[p] == nil)
                    || (wantTajweed && pageTajweedSpans[p] == nil)
                    || (wantDiffs && pageRewayahDiffs[p] == nil)
                    || (wantAllah && (pageAllahNameSpans[p] == nil || pageAllahNameWordKeys[p] == nil))
                    || (wantThemes && pageThemeZebraVerseKeys[p] == nil && !needThemeInWindow.contains(p))
                    || (wantQcf && qcfPages[p] == nil && !needQcfInWindow.contains(p))
            }
            : []

        // Phase 1: Fast off-main-thread active-window SQLite layout, decorations, basmala & QCF hydration.
        let hydrationKey = "\(currentRenderer.rawValue)|\(currentRewayah.rawValue)|t\(wantThemes ? 1 : 0)|q\(wantQcf ? 1 : 0)|\(missingWindow.map(String.init).joined(separator: ","))"
        if !missingWindow.isEmpty && (activeHydrationKey != hydrationKey || windowHydrationTask == nil) {
            activeHydrationKey = hydrationKey
            windowHydrationGeneration &+= 1
            let wGen = windowHydrationGeneration
            windowHydrationCanceller?.cancel()
            windowHydrationTask?.cancel()
            let wCanceller = MushafOperationCanceller()
            windowHydrationCanceller = wCanceller

            windowHydrationTask = Task.detached(priority: .userInitiated) { [weak self] in
                var newLayouts: [UInt16: PageLayout] = [:]
                var newDecorations: [UInt16: PageDecorationsModel] = [:]
                var newBasmalas: [UInt16: String] = [:]
                var hydratedBasmalas: Set<UInt16> = []
                var newThemes: [UInt16: Set<VerseKey>] = [:]
                var newQcf: [UInt16: QcfPageModel] = [:]

                for target in missingWindow {
                    if Task.isCancelled || wCanceller.isCancelled { return }
                    if needLayoutPages.contains(target) {
                        if let bundle = ds?.loadPageForRenderer(renderer: currentRenderer, rewayah: currentRewayah, page: target) {
                            newLayouts[target] = bundle.layout
                        } else if let layout = try? eng.loadPage(script: currentScript, rewayah: currentRewayah, pageNumber: target) {
                            newLayouts[target] = layout
                        }
                    }
                    if needDecorationPages.contains(target) {
                        if let ds, existingDecorations[target] == nil {
                            let dec = ds.getPageDecorationsForRewayah(script: currentScript, rewayah: currentRewayah, page: target)
                            newDecorations[target] = dec
                            if let firstBasmala = dec.basmalaMarkers.first, !firstBasmala.text.isEmpty {
                                newBasmalas[target] = firstBasmala.text
                            } else if let banner = dec.surahBanners.first, banner.bismillahPre {
                                newBasmalas[target] = ds.getRewayahBasmalaText(rewayah: currentRewayah, surah: banner.surahNumber)
                            }
                            hydratedBasmalas.insert(target)
                        } else if let dec = existingDecorations[target] {
                            if let firstBasmala = dec.basmalaMarkers.first, !firstBasmala.text.isEmpty {
                                newBasmalas[target] = firstBasmala.text
                            } else if let ds, let banner = dec.surahBanners.first, banner.bismillahPre {
                                newBasmalas[target] = ds.getRewayahBasmalaText(rewayah: currentRewayah, surah: banner.surahNumber)
                            }
                            hydratedBasmalas.insert(target)
                        }
                    }
                    if needThemeInWindow.contains(target), let ds {
                        let entries = ds.getPageThemeZebraEntries(script: currentScript, rewayah: currentRewayah, page: target)
                        newThemes[target] = Set(entries.filter(\.isEvenTheme).map(\.verseKey))
                    }
                    if needQcfInWindow.contains(target), let qcfPage = ds?.qcfGetPage(pageNumber: target) {
                        newQcf[target] = qcfPage
                    }
                }
                // Hafs loads where the rewayah does not: its words are missing.
                let lacksPage = currentRewayah != .hafs
                    && needLayoutPages.contains(centerPage)
                    && newLayouts[centerPage] == nil
                let textMissing = lacksPage && Self.canLoadHafs(eng, script: currentScript, page: centerPage)
                // Read the new surahs' verses here, so that marking them does not wait on the main thread.
                if currentRewayah != .hafs {
                    let surahs = Set(newLayouts.values.flatMap(\.lines).flatMap(\.words).map(\.verseKey.surah))
                    for surah in surahs {
                        _ = try? eng.rewayahVerseUnitsForSurah(rewayah: currentRewayah, surah: surah)
                    }
                }
                let rustSpread = ds?.getPageSpread(script: currentScript, page: centerPage)

                if Task.isCancelled || wCanceller.isCancelled { return }
                let layoutsSnapshot = newLayouts
                let decorationsSnapshot = newDecorations
                let basmalasSnapshot = newBasmalas
                let hydratedBasmalasSnapshot = hydratedBasmalas
                let themesSnapshot = newThemes
                let qcfSnapshot = newQcf
                await MainActor.run { [weak self] in
                    guard let self, self.windowHydrationGeneration == wGen, !wCanceller.isCancelled else { return }
                    self.activeHydrationKey = nil
                    self.windowHydrationTask = nil
                    if textMissing {
                        self.missingTextRewayah = currentRewayah
                    }
                    for (p, layout) in layoutsSnapshot { self.loadedPages[p] = layout }
                    for (p, dec) in decorationsSnapshot { self.pageDecorations[p] = dec }
                    for (p, basmala) in basmalasSnapshot { self.pageBasmalaTexts[p] = basmala }
                    self.hydratedBasmalaPages.formUnion(hydratedBasmalasSnapshot)
                    for (p, keys) in themesSnapshot { self.pageThemeZebraVerseKeys[p] = keys }
                    for (p, qcf) in qcfSnapshot { self.qcfPages[p] = qcf }
                    if let rustSpread { self.currentSpread = rustSpread }
                    if !layoutsSnapshot.isEmpty {
                        self.refreshAnnotations()
                    }
                }
            }
        }

        // Phase 2: Independent off-main-thread HarfBuzz shaping (with cooperative FfiCancellationToken) & overlays.
        guard !missingShaped.isEmpty else {
            if !needShaping {
                shapingCanceller?.cancel()
                shapingTask?.cancel()
            }
            return
        }

        shapeGeneration &+= 1
        let gen = shapeGeneration
        shapingCanceller?.cancel()
        shapingTask?.cancel()
        let canceller = MushafOperationCanceller()
        shapingCanceller = canceller

        shapingTask = Task.detached(priority: .userInitiated) { [weak self] in
            if Task.isCancelled || canceller.isCancelled { return }
            _ = try? eng.prefetchPages(script: currentScript, rewayah: currentRewayah, currentPage: centerPage)

            for target in missingShaped {
                if Task.isCancelled || canceller.isCancelled { return }
                let shaped: ShapedPageModel?
                if !wantQcf {
                    if let bundle = ds?.shapeMushafPageForRenderer(
                        renderer: currentRenderer,
                        rewayah: currentRewayah,
                        page: target,
                        viewportWidth: effectiveWidth,
                        viewportHeight: effectiveHeight,
                        darkMode: isDark,
                        tajweedEnabled: wantTajweed,
                        fontSizePx: explicitFontSizePx,
                        canceller: canceller
                    ) {
                        shaped = bundle.page
                    } else if !canceller.isCancelled {
                        shaped = ds?.shapeMushafPage(
                            script: currentScript,
                            rewayah: currentRewayah,
                            page: target,
                            widthPx: effectiveWidth,
                            fontSizePx: effectiveFont,
                            darkMode: isDark,
                            tajweedEnabled: wantTajweed
                        )
                    } else {
                        shaped = nil
                    }
                } else {
                    shaped = nil
                }

                if Task.isCancelled || canceller.isCancelled { return }
                let tajweed: [LineTajweedSpansModel]? = wantTajweed
                    ? (ds?.getPageTajweedSpansForRewayah(script: currentScript, rewayah: currentRewayah, page: target, darkMode: isDark) ?? [])
                    : nil
                let diffs: PageRewayahDiffsModel? = wantDiffs
                    ? ds?.getPageRewayahDiffs(script: currentScript, rewayah: currentRewayah, page: target)
                    : nil
                let allahSpans: [LineAllahNameSpansModel]? = wantAllah
                    ? ds?.getPageAllahNameSpans(
                        script: currentScript,
                        rewayah: currentRewayah,
                        page: target,
                        colorKey: allahKey,
                        darkMode: isDark
                    )
                    : nil
                let allahWordKeys: Set<String>? = wantAllah
                    ? (ds?.getPageAllahNameWordKeys(script: currentScript, rewayah: currentRewayah, page: target) ?? [])
                    : nil
                let themeZebraKeys: Set<VerseKey>? = (wantThemes && !needThemeInWindow.contains(target))
                    ? Set((ds?.getPageThemeZebraEntries(script: currentScript, rewayah: currentRewayah, page: target) ?? [])
                        .filter(\.isEvenTheme)
                        .map(\.verseKey))
                    : nil
                let qcfModel: QcfPageModel? = (wantQcf && !needQcfInWindow.contains(target))
                    ? ds?.qcfGetPage(pageNumber: target)
                    : nil

                if Task.isCancelled || canceller.isCancelled { return }
                await MainActor.run { [weak self] in
                    guard let self, self.shapeGeneration == gen, !canceller.isCancelled else { return }
                    if let shaped {
                        self.shapedPages[target] = shaped
                    } else if !wantQcf, self.shapedPages[target] == nil {
                        self.shapedPages[target] = ShapedPageModel(
                            pageNumber: target,
                            script: currentScript,
                            rewayah: currentRewayah,
                            isShaped: false,
                            lines: []
                        )
                    }
                    if let tajweed { self.pageTajweedSpans[target] = tajweed }
                    if let diffs { self.pageRewayahDiffs[target] = diffs }
                    if let allahSpans { self.pageAllahNameSpans[target] = allahSpans }
                    if let allahWordKeys { self.pageAllahNameWordKeys[target] = allahWordKeys }
                    if let themeZebraKeys { self.pageThemeZebraVerseKeys[target] = themeZebraKeys }
                    if let qcfModel { self.qcfPages[target] = qcfModel }
                }
            }
        }
    }

    private nonisolated static func canLoadHafs(
        _ engine: any BayaanEngineProtocol,
        script: MushafScript,
        page: UInt16
    ) -> Bool {
        (try? engine.loadPage(script: script, rewayah: .hafs, pageNumber: page)) != nil
    }

    public func onMemoryPressure() {
        _ = engine.onMemoryPressure()
        QCFV4FontCache.shared.clearMemoryCache()
        let keep = activeWindowPages(centerPage: currentPage)
        loadedPages = loadedPages.filter { keep.contains($0.key) }
        shapedPages = shapedPages.filter { keep.contains($0.key) }
        pageDecorations = pageDecorations.filter { keep.contains($0.key) }
        pageBasmalaTexts = pageBasmalaTexts.filter { keep.contains($0.key) }
        hydratedBasmalaPages = hydratedBasmalaPages.intersection(keep)
        pageTajweedSpans = pageTajweedSpans.filter { keep.contains($0.key) }
        pageRewayahDiffs = pageRewayahDiffs.filter { keep.contains($0.key) }
        pageAllahNameSpans = pageAllahNameSpans.filter { keep.contains($0.key) }
        pageAllahNameWordKeys = pageAllahNameWordKeys.filter { keep.contains($0.key) }
        pageThemeZebraVerseKeys = pageThemeZebraVerseKeys.filter { keep.contains($0.key) }
        qcfPages = qcfPages.filter { keep.contains($0.key) }
    }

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
            startRecentRead(page: target)
            onPageSettled(target)
        }
    }

    public func jumpToHizb(_ hizb: UInt8) {
        let target = MushafMetadata.startPageForHizb(hizb, script: script)
        jumpNonce &+= 1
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
        searchHighlightNonce &+= 1
        searchFlashTask?.cancel()
        searchFlashTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.searchHighlightedVerse = nil
            self.searchHighlightedWordPosition = nil
            self.searchHighlightedWords = []
            self.searchHighlightedWordIds = nil
        }
    }

    /// Opens and flashes one verse in the numbering of the rewayah on screen.
    func openSearchTarget(_ target: MushafVerseTarget, flashWords: [UInt16] = []) {
        highlightSearchResult(verseKey: target.pageVerseKey, flashWords: flashWords)
        searchHighlightedWordIds = target.wordIds
    }

    // MARK: - Exact `origin/develop` Gesture & Selection Handlers

    /// Toggles reader immersive mode (chrome visibility). While a page is zoomed (`zoomScale > 1.02`),
    /// chrome stays cleanly hidden so floating overlays never overlap zoomed Arabic text.
    public func toggleImmersive() {
        if isPageZoomed {
            isChromeVisible = false
            return
        }
        isChromeVisible.toggle()
    }

    public func toggleChrome() {
        toggleImmersive()
    }

    /// Updates zoom state from `MushafPageCanvasView` / `MushafPageFrameView`, automatically hiding
    /// floating chrome while zoomed and restoring prior chrome visibility when zoom returns to `1.0x`.
    public func setPageZoomed(_ zoomed: Bool) {
        guard isPageZoomed != zoomed else { return }
        isPageZoomed = zoomed
        if zoomed {
            chromeWasVisibleBeforeZoom = isChromeVisible
            if isChromeVisible {
                isChromeVisible = false
            }
        } else {
            if chromeWasVisibleBeforeZoom && !isChromeVisible {
                isChromeVisible = true
            }
            chromeWasVisibleBeforeZoom = false
        }
    }

    /// Opens `VerseActionsSheetView` on the Actions Hub (invoked on Mushaf long-press+drag release
    /// or Reading List verse-card long-press / `...` tap).
    public func openVerseActionsHub(
        verseKey: VerseKey,
        rewayahUnitKeys: [String] = [],
        hafsKeys: [VerseKey] = [],
        rangeLabel: String? = nil
    ) {
        let shown = rewayahUnitKeys.isEmpty
            ? shownVerses(holding: hafsKeys.isEmpty ? [verseKey] : hafsKeys)
            : nil
        selectedHit = SelectedVerseHit(
            verseKey: verseKey,
            wordPosition: nil,
            initialScreen: .hub,
            wordStudyOnly: false,
            unitKeys: shown?.unitKeys ?? rewayahUnitKeys,
            hafsKeys: shown?.hafsKeys ?? hafsKeys,
            rangeLabel: shown?.rangeLabel ?? rangeLabel
        )
    }

    /// The verses of a non-Hafs rewayah that hold `hafsKeys`, or the one holding `wordPosition` of the first
    /// of them. A Hafs key is not the number of a verse there. `nil` for Hafs and while they cannot be read.
    private func shownVerses(
        holding hafsKeys: [VerseKey],
        wordPosition: UInt16? = nil
    ) -> (unitKeys: [String], hafsKeys: [VerseKey], rangeLabel: String)? {
        guard rewayah != .hafs else { return nil }
        let keys = Set(hafsKeys.map(\.keyString))
        var units: [VerseUnitModel] = []
        for surah in Set(hafsKeys.map(\.surah)).sorted() {
            let surahUnits = (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
            units += surahUnits.filter { !keys.isDisjoint(with: $0.hafsKeys) }
        }
        if let wordPosition, let verse = hafsKeys.first,
           let target = MushafSearchVerses.hitTarget(
               verseKey: verse,
               position: UInt32(wordPosition),
               rewayah: rewayah,
               units: units
           ) {
            units = units.filter { $0.key == target.displayKey }
        }
        guard let label = SelectedRewayahVerse.rangeLabel(of: units) else { return nil }
        var seen = Set<String>()
        let held = units.flatMap(\.hafsKeys).filter { seen.insert($0).inserted }
        return (units.map(\.key), held.compactMap { try? VerseKey.parse($0) }, label)
    }

    /// Opens `VerseActionsSheetView` directly on Word Study (invoked on Reading List word tap/long-press).
    /// Passes `wordStudyOnly: true` for unnumbered Fatiha Basmala (`1:0`) words so no verse menu is shown.
    public func openWordStudyFromReadingList(
        verseKey: VerseKey,
        wordPosition: UInt16,
        isUnnumberedBasmala: Bool = false,
        rewayahUnitKeys: [String] = []
    ) {
        let targetKey = isUnnumberedBasmala ? VerseKey(surah: 1, ayah: 1) : verseKey
        let shown = rewayahUnitKeys.isEmpty && !isUnnumberedBasmala
            ? shownVerses(holding: [targetKey], wordPosition: wordPosition)
            : nil
        selectedHit = SelectedVerseHit(
            verseKey: targetKey,
            wordPosition: wordPosition,
            initialScreen: .words,
            wordStudyOnly: isUnnumberedBasmala,
            unitKeys: isUnnumberedBasmala ? [] : (shown?.unitKeys ?? rewayahUnitKeys),
            hafsKeys: shown?.hafsKeys ?? [targetKey],
            rangeLabel: shown?.rangeLabel ?? targetKey.keyString
        )
    }

    /// Opens `recitation-mistake` sheet when single-tapping a marked recitation mistake (`markAtChar`).
    public func openRecitationMistake(_ mark: RecitationMistakeSelection) {
        activeRecitationMistake = mark
    }

    /// Legacy compatibility shim; delegates to `openVerseActionsHub`.
    public func selectVerse(_ verseKey: VerseKey, wordPosition: UInt16? = nil) {
        if let pos = wordPosition {
            openWordStudyFromReadingList(verseKey: verseKey, wordPosition: pos, isUnnumberedBasmala: false)
        } else {
            openVerseActionsHub(verseKey: verseKey)
        }
    }

    /// Normalized point tap (used only for programmatic hit-testing / tests; UI single-tap NEVER selects!).
    public func onCanvasTap(pageNumber: UInt16, normalizedX: Float, normalizedY: Float) {
        if let hit = try? engine.hitTestNormalized(
            script: script,
            rewayah: rewayah,
            pageNumber: pageNumber,
            normalizedX: normalizedX,
            normalizedY: normalizedY
        ) {
            openVerseActionsHub(verseKey: hit.verseKey)
        }
    }

    /// Mushaf Page Long-Press + Forward Drag START (`verseUnitDragSelect.ts:96-115` 1:1).
    /// Returns `true` if a valid verse unit started selection (`false` on empty space, pending, or unnumbered Fatiha 1:0).
    @discardableResult
    public func handleDragSelectStart(pageNumber: UInt16, wordId: UInt32, fallbackVerseKey: VerseKey? = nil) -> Bool {
        if isVerseUnitsPending {
            let title = translatedOrFallback("reader:verseUnits.preparing", fallback: "Preparing verses")
            let body = translatedOrFallback("reader:verseUnits.tryAgainShortly", fallback: "Try again in a moment.")
            showToast(title: title, message: body, preset: .none)
            dragStartWordId = nil
            activeDragSelection = nil
            return false
        }

        if let sel = dataSource?.selectVerseUnitsInRange(
            script: script,
            rewayah: rewayah,
            page: pageNumber,
            startWordId: wordId,
            currentWordId: nil
        ) {
            if sel.isUnnumberedFatihaBasmala || sel.isEmpty {
                // Unnumbered Fatiha Basmala (`1:0` in Warsh/Qalun/Duri/Susi) selects NOTHING.
                dragStartWordId = nil
                lastDragUnitKeys = []
                activeDragSelection = nil
                return false
            }
            dragStartWordId = wordId
            lastDragUnitKeys = sel.units.map(\.key)
            activeDragSelection = sel
            #if os(iOS)
            BayaanHaptics.impact(.medium)
            #endif
            return true
        }

        // If `dataSource` isn't attached (unit test harness), check unnumbered Fatiha basmala explicitly.
        if let vk = fallbackVerseKey {
            if vk == VerseKey(surah: 1, ayah: 1) && !rendererResolution.countsFatihahBasmala {
                return false
            }
            let unit = VerseUnitModel(
                rewayah: rewayah,
                surah: vk.surah,
                ayah: vk.ayah,
                key: vk.keyString,
                index: 0,
                firstWordId: wordId,
                lastWordId: wordId,
                hafsKeys: [vk.keyString],
                anchorKey: vk.keyString
            )
            dragStartWordId = wordId
            lastDragUnitKeys = [vk.keyString]
            activeDragSelection = VerseUnitSelectionModel(
                rewayah: rewayah,
                pageNumber: pageNumber,
                units: [unit],
                hafsKeys: [vk.keyString],
                rangeLabel: vk.keyString,
                isUnnumberedFatihaBasmala: false,
                orderedPageUnitKeys: [vk.keyString]
            )
            #if os(iOS)
            BayaanHaptics.impact(.medium)
            #endif
            return true
        }
        return false
    }

    /// Mushaf Page Long-Press + Forward Drag UPDATE (`verseUnitDragSelect.ts:118-149` 1:1).
    public func handleDragSelectUpdate(pageNumber: UInt16, currentWordId: UInt32) {
        guard let startWordId = dragStartWordId else { return }
        guard let sel = dataSource?.selectVerseUnitsInRange(
            script: script,
            rewayah: rewayah,
            page: pageNumber,
            startWordId: startWordId,
            currentWordId: currentWordId
        ), !sel.isEmpty else {
            return
        }
        let nextKeys = sel.units.map(\.key)
        if nextKeys != lastDragUnitKeys {
            lastDragUnitKeys = nextKeys
            activeDragSelection = sel
            #if os(iOS)
            BayaanHaptics.impact(.light)
            #endif
        }
    }

    /// Mushaf Page Long-Press + Forward Drag END -> opens `verse-actions` on Actions Hub!
    public func handleDragSelectEnd() {
        defer {
            dragStartWordId = nil
            lastDragUnitKeys = []
            activeDragSelection = nil
        }
        guard let sel = activeDragSelection, !sel.isEmpty, !sel.isUnnumberedFatihaBasmala else {
            return
        }
        let hafsKeys = sel.parsedHafsVerseKeys
        guard let anchor = hafsKeys.first ?? sel.units.first.flatMap({ try? VerseKey.parse($0.anchorKey) }) else {
            return
        }
        openVerseActionsHub(
            verseKey: anchor,
            rewayahUnitKeys: sel.units.map(\.key),
            hafsKeys: hafsKeys,
            rangeLabel: sel.rangeLabel.isEmpty ? anchor.keyString : sel.rangeLabel
        )
    }

    public func handleDragSelectCancel() {
        dragStartWordId = nil
        lastDragUnitKeys = []
        activeDragSelection = nil
    }

    // MARK: - Modes, Renderers, Rewayah Gating & Settings

    /// Reloads per-language reading-aid toggles (`readingAidsByLanguage.{en,ar}`) from Rust `UserDb`.
    public func reloadReadingAidsForCurrentLanguage() {
        let lang = language
        let aids = (try? engine.getReadingAidsForLanguage(lang))
            ?? engine.defaultReadingAidsForLanguage(lang)
        isHydratingSettings = true
        showTranslationsInVerseMode = aids.showTranslation
        showTransliterationInVerseMode = aids.showTransliteration
        wbwShowTranslation = aids.wbwShowTranslation
        wbwShowTransliteration = aids.wbwShowTransliteration
        isHydratingSettings = false
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        }
    }

    public func setReadingMode(_ mode: MushafReadingMode) {
        guard readingMode != mode else { return }
        readingMode = mode
        loadWindowAround(currentPage)
        if mode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        } else {
            readingListCanceller?.cancel()
            readingListTask?.cancel()
        }
    }

    public func cycleReadingMode() {
        switch readingMode {
        case .classicPage: setReadingMode(.dualSpread)
        case .dualSpread: setReadingMode(.verseByVerse)
        case .verseByVerse: setReadingMode(.classicPage)
        }
    }

    /// Sets one of the 4 canonical `origin/develop` renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`),
    /// strictly enforcing Hafs-only gating on `dk_indopak` (`mushafSettingsStore.ts:354-356`).
    @discardableResult
    public func setRenderer(_ next: MushafRenderer) -> Bool {
        let resolution = dataSource?.resolveMushafRenderer(renderer: next, rewayah: rewayah)
            ?? engine.resolveMushafRenderer(renderer: next, rewayah: rewayah)
        if !resolution.isCompatible {
            let rewayahLabel = localizedShortRewayahLabel(rewayah)
            let isRTL = engine.isLanguageRTL(language)
            let indopakName = translatedOrFallback(
                "settings:mushafSettings.fonts.indopak.label",
                fallback: isRTL ? "الهندي الباكستاني" : "IndoPak"
            )
            let title = isRTL ? "\(indopakName) لحفص فقط" : "IndoPak is Hafs only"
            let message = translatedOrFallback(
                "settings:mushafSettings.hafsOnlyFont",
                params: [TranslationParam(key: "rewayah", value: rewayahLabel)],
                fallback: isRTL
                    ? "لحفص فقط. يفتقر هذا الخط إلى علامات تُستخدم في رواية \(rewayahLabel)."
                    : "Hafs only. This font lacks marks used by \(rewayahLabel)."
            )
            showToast(
                title: title,
                message: message,
                preset: .none
            )
            return false
        }
        let changed = renderer != resolution.effectiveRenderer || rendererResolution != resolution
        renderer = resolution.effectiveRenderer
        rendererResolution = resolution
        scriptOption = MushafScriptOption.from(renderer: resolution.effectiveRenderer)
        if changed {
            _ = try? engine.updateAppSettings(
                AppSettingsPatchModel(mushafScript: renderer.settingsScript)
            )
            invalidateRenderedCaches()
            currentPage = min(max(1, currentPage), totalPages)
            loadWindowAround(currentPage)
            if readingMode == .verseByVerse {
                refreshVerseByVerseItems(for: currentPage)
            }
        }
        return true
    }

    public func setScriptOption(_ option: MushafScriptOption) {
        let nextRenderer = option.renderer
        let resolution = dataSource?.resolveMushafRenderer(renderer: nextRenderer, rewayah: rewayah)
            ?? engine.resolveMushafRenderer(renderer: nextRenderer, rewayah: rewayah)
        if !resolution.isCompatible {
            let rewayahLabel = localizedShortRewayahLabel(rewayah)
            let isRTL = engine.isLanguageRTL(language)
            let indopakName = translatedOrFallback(
                "settings:mushafSettings.fonts.indopak.label",
                fallback: isRTL ? "الهندي الباكستاني" : "IndoPak"
            )
            let title = isRTL ? "\(indopakName) لحفص فقط" : "IndoPak is Hafs only"
            let message = translatedOrFallback(
                "settings:mushafSettings.hafsOnlyFont",
                params: [TranslationParam(key: "rewayah", value: rewayahLabel)],
                fallback: isRTL
                    ? "لحفص فقط. يفتقر هذا الخط إلى علامات تُستخدم في رواية \(rewayahLabel)."
                    : "Hafs only. This font lacks marks used by \(rewayahLabel)."
            )
            showToast(
                title: title,
                message: message,
                preset: .none
            )
            return
        }
        let changed = scriptOption != option || renderer != resolution.effectiveRenderer
        renderer = resolution.effectiveRenderer
        rendererResolution = resolution
        scriptOption = option
        if changed {
            _ = try? engine.updateAppSettings(
                AppSettingsPatchModel(mushafScript: renderer.settingsScript)
            )
            invalidateRenderedCaches()
            currentPage = min(max(1, currentPage), totalPages)
            loadWindowAround(currentPage)
            if readingMode == .verseByVerse {
                refreshVerseByVerseItems(for: currentPage)
            }
        }
    }

    public func setRewayah(_ next: RewayahId) {
        guard rewayah != next else { return }
        switchRewayah(to: next, save: true)
    }

    /// A rewayah picked by the reader, with the message RN shows (`chooseMushafRewayah`,
    /// `components/sheets/rewayahSelection.ts`). `setRewayah` also follows changes made on other screens,
    /// so it says nothing by itself.
    public func chooseRewayah(_ next: RewayahId) {
        if rewayah == next {
            // Tapping the Hafs shown after a fallback keeps it.
            guard next == .hafs, rewayahFallbackFrom != nil else { return }
            clearRewayahFallback()
        } else {
            let previousToast = activeToast?.id
            setRewayah(next)
            // `setRewayah` already explained a font change.
            guard activeToast?.id == previousToast else { return }
        }
        showToast(
            title: translatedOrFallback(
                "settings:mushafSettings.rewayahNotice.nowReading",
                fallback: engine.isLanguageRTL(language) ? "الرواية الحالية" : "Now reading"
            ),
            message: localizedShortRewayahLabel(next)
        )
    }

    /// The player maps its verse labels and units to the rewayah on screen.
    private func followShownRewayah() {
        if player.displayedMushafRewayah != rewayah {
            player.displayedMushafRewayah = rewayah
        }
    }

    private func switchRewayah(to next: RewayahId, save: Bool) {
        let prevRenderer = renderer
        let resolution = dataSource?.resolveMushafRenderer(renderer: prevRenderer, rewayah: next)
            ?? engine.resolveMushafRenderer(renderer: prevRenderer, rewayah: next)

        rewayah = next
        missingTextRewayah = nil
        renderer = resolution.effectiveRenderer
        rendererResolution = resolution
        scriptOption = MushafScriptOption.from(renderer: resolution.effectiveRenderer)
        if next != .hafs {
            rewayahFallbackFrom = nil
        }
        followShownRewayah()

        if resolution.hafsOnlyGated && prevRenderer == .dkIndopak {
            _ = try? engine.updateAppSettings(
                AppSettingsPatchModel(mushafScript: renderer.settingsScript, rewayah: next)
            )
            let isRTL = engine.isLanguageRTL(language)
            let nextRewayahLabel = localizedShortRewayahLabel(next)
            let madani1421Label = translatedOrFallback(
                "settings:mushafSettings.fonts.dkV2.label",
                fallback: isRTL ? "المدني 1421" : "Madani 1421"
            )
            let title = translatedOrFallback(
                "reader:savedRewayah.opening",
                params: [TranslationParam(key: "rewayah", value: nextRewayahLabel)],
                fallback: isRTL ? "يُفتح برواية \(nextRewayahLabel)" : "Opening in \(nextRewayahLabel)"
            )
            let message = translatedOrFallback(
                "reader:savedRewayah.fontChanged",
                params: [TranslationParam(key: "font", value: madani1421Label)],
                fallback: isRTL
                    ? "الخط الهندي الباكستاني يعرض رواية حفص فقط، لذا أصبح الخط \(madani1421Label)."
                    : "IndoPak shows Hafs only, so the font is now \(madani1421Label)."
            )
            showToast(
                title: title,
                message: message,
                preset: .none
            )
        } else if save {
            _ = try? engine.updateAppSettings(AppSettingsPatchModel(rewayah: next))
        }

        invalidateRenderedCaches()
        loadWindowAround(currentPage)
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        }
    }

    /// Records a startup rewayah load failure falling back to Hafs (`rewayahFallbackNotice.ts` 1:1).
    /// Hafs is only shown: the saved rewayah is tried again the next time.
    public func recordRewayahStartupFallback(from failedRewayah: RewayahId) {
        rewayahFallbackFrom = failedRewayah
        if rewayah != .hafs {
            switchRewayah(to: .hafs, save: false)
        }
        let fromLabel = localizedShortRewayahLabel(failedRewayah)
        let hafsLabel = localizedShortRewayahLabel(.hafs)
        let isRTL = engine.isLanguageRTL(language)
        let title = translatedOrFallback(
            "settings:mushafSettings.fallback.title",
            params: [TranslationParam(key: "rewayah", value: fromLabel)],
            fallback: isRTL ? "تعذّر تحميل رواية \(fromLabel)" : "Couldn't load \(fromLabel)"
        )
        let message = translatedOrFallback(
            "settings:mushafSettings.rewayahNotice.showingInstead",
            params: [TranslationParam(key: "rewayah", value: hafsLabel)],
            fallback: isRTL ? "تُعرض رواية \(hafsLabel) بدلًا منها." : "Showing \(hafsLabel) instead."
        )
        showToast(title: title, message: message, preset: .error)
    }

    /// Ends a fallback: only now does Hafs replace the saved rewayah. Trying again saves it anew.
    public func clearRewayahFallback() {
        guard rewayahFallbackFrom != nil else { return }
        rewayahFallbackFrom = nil
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(rewayah: .hafs))
    }

    /// Observes playing track rewayah transitions (`usePlayingRewayahObserver.ts:25-49` 1:1).
    /// Suppresses cold-start first observation; announces every subsequent `(rewayah, isFallback)` change.
    public func observePlayingTrackRewayah(resolvedRewayah: RewayahId?, isFallbackToHafs: Bool) {
        guard let resolved = resolvedRewayah else {
            lastAnnouncedPlayingRewayahKey = nil
            return
        }
        let key = "\(resolved.rawValue)|\(isFallbackToHafs ? "fb" : "ok")"
        if lastAnnouncedPlayingRewayahKey == nil {
            lastAnnouncedPlayingRewayahKey = key
            return
        }
        guard lastAnnouncedPlayingRewayahKey != key else { return }
        lastAnnouncedPlayingRewayahKey = key
        let isRTL = engine.isLanguageRTL(language)
        if isFallbackToHafs {
            let title = translatedOrFallback(
                "content:toasts.showingInHafs",
                fallback: isRTL ? "العرض برواية حفص" : "Showing in Hafs"
            )
            showToast(title: title, message: nil, preset: .info)
        } else {
            let title = translatedOrFallback(
                "content:toasts.nowReading",
                fallback: isRTL ? "الرواية الحالية" : "Now reading"
            )
            showToast(title: title, message: localizedShortRewayahLabel(resolved), preset: .info)
        }
    }

    public func setReadingTheme(_ themeId: ReadingThemeId) {
        let darkChanged = readingThemeId.isDark != themeId.isDark
        readingThemeId = themeId
        var patch = AppSettingsPatchModel()
        if themeId.isDark {
            patch.darkReadingThemeId = themeId.rawValue
        } else {
            patch.readingThemeId = themeId.rawValue
        }
        _ = try? engine.updateAppSettings(patch)
        _ = try? engine.setPreference(
            key: "ui.activeReadingThemeId",
            value: themeId.rawValue,
            updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        if darkChanged {
            pageTajweedSpans.removeAll()
            pageAllahNameSpans.removeAll()
            loadWindowAround(currentPage)
            if readingMode == .verseByVerse {
                refreshVerseByVerseItems(for: currentPage)
            }
        }
    }

    public func setTajweedEnabled(_ enabled: Bool) {
        guard tajweedEnabled != enabled else { return }
        tajweedEnabled = enabled
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(tajweedEnabled: enabled))
        pageTajweedSpans.removeAll()
        loadWindowAround(currentPage)
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        }
    }

    public func setShowRewayahDiffs(_ enabled: Bool) {
        guard showRewayahDiffs != enabled else { return }
        showRewayahDiffs = enabled
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(rewayahHighlightsEnabled: enabled))
        pageRewayahDiffs.removeAll()
        loadWindowAround(currentPage)
    }

    public func setShowThemes(_ enabled: Bool) {
        guard showThemes != enabled else { return }
        showThemes = enabled
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(showThemes: enabled))
        pageThemeZebraVerseKeys.removeAll()
        if enabled {
            loadWindowAround(currentPage)
            if readingMode == .verseByVerse {
                refreshVerseByVerseItems(for: currentPage)
            }
        }
    }

    public func setAllahNameHighlight(enabled: Bool, palette: AllahNameHighlightPalette? = nil) {
        allahNameHighlightEnabled = enabled
        if let palette { allahNamePalette = palette }
        let highlightStyle: AllahHighlightStyle = enabled
            ? (AllahHighlightStyle(rawValue: allahNamePalette.rawValue) ?? .gold)
            : .none
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(setAllahNameHighlight: true, allahNameHighlightColor: highlightStyle)
        )
        pageAllahNameSpans.removeAll()
        pageAllahNameWordKeys.removeAll()
        loadWindowAround(currentPage)
    }

    public func toggleRecitationHideText() {
        recitationHideText.toggle()
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(recitationHideText: recitationHideText)
        )
    }

    public func openWhichAyah() {
        showWhichAyahSheet = true
    }

    public func openRecitationSummary(initialTab: RecitationSummarySheetView.SectionTab = .currentTake) {
        recitationSummaryInitialTab = initialTab
        showRecitationSummarySheet = true
    }

    public func openPracticeTarget(_ target: PracticeTargetModel) {
        activePracticeTarget = target
    }

    public func setWbwInlineEnabled(_ enabled: Bool) {
        wbwInlineEnabled = enabled
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(showWbw: enabled))
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        }
    }

    public func setFontScale(_ scale: Float) {
        let clamped = min(max(0.75, scale), 1.8)
        guard abs(fontScale - clamped) > 0.005 else { return }
        fontScale = clamped
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(arabicFontScale: clamped))
    }

    public func setScrollDirection(_ direction: String) {
        let normalized = direction.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "vertical"
            ? "vertical"
            : "horizontal"
        if scrollDirection != normalized {
            scrollDirection = normalized
            loadWindowAround(currentPage)
        }
        guard !isHydratingSettings else { return }
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(scrollDirection: normalized)
        )
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(
            key: Self.scrollDirectionPrefKey,
            value: normalized,
            updatedAtMs: nowMs
        )
    }

    public func setAppearanceMode(_ mode: BayaanAppearanceSegment) {
        if appearanceMode != mode {
            appearanceMode = mode
        }
        guard !isHydratingSettings else { return }
        BayaanAppearanceController.shared.appearanceMode = mode
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(appearanceMode: mode.rawValue)
        )
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(
            key: Self.appearanceModePrefKey,
            value: mode.rawValue,
            updatedAtMs: nowMs
        )
    }

    public func setTranslationFontSizeLevel(_ level: Int) {
        let clamped = max(1, min(10, level))
        if translationFontSizeLevel != clamped {
            translationFontSizeLevel = clamped
        }
        guard !isHydratingSettings else { return }
        let scale = Float(Self.actualFontSize(forDisplayLevel: clamped)) / 18.0
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(translationFontScale: scale)
        )
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(
            key: Self.translationFontSizePrefKey,
            value: String(clamped),
            updatedAtMs: nowMs
        )
    }

    public func setTransliterationFontSizeLevel(_ level: Int) {
        let clamped = max(1, min(10, level))
        if transliterationFontSizeLevel != clamped {
            transliterationFontSizeLevel = clamped
        }
        guard !isHydratingSettings else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(
            key: Self.transliterationFontSizePrefKey,
            value: String(clamped),
            updatedAtMs: nowMs
        )
    }

    /// Queries Rust for Hafs Tajweed spans for a preview string (zero Swift rule parsing).
    public func rustSampleTajweedSpans(text: String, verseKey: VerseKey = VerseKey(surah: 1, ayah: 1), darkMode: Bool) -> [LineTajweedSpanModel] {
        guard effectiveTajweedEnabled else { return [] }
        return dataSource?.getVerseTajweedSpans(verseKey: verseKey, text: text, darkMode: darkMode) ?? []
    }

    /// Queries Rust for Allah/Rabb spans on page 1 line 2 (`1:1` Bismillah) for Settings live preview.
    public func rustSampleAllahSpans(darkMode: Bool) -> [AllahNameSpanModel] {
        guard allahNameHighlightEnabled else { return [] }
        let lines = pageAllahNameSpans[1]
            ?? dataSource?.getPageAllahNameSpans(
                script: script,
                rewayah: .hafs,
                page: 1,
                colorKey: allahNamePalette.rawValue,
                darkMode: darkMode
            )
            ?? []
        return lines.first(where: { $0.lineNumber == 2 })?.spans ?? lines.first?.spans ?? []
    }

    public func toggleTranslationEdition(_ editionId: String) {
        if let idx = selectedTranslationIds.firstIndex(of: editionId) {
            if selectedTranslationIds.count > 1 {
                selectedTranslationIds.remove(at: idx)
            }
        } else {
            selectedTranslationIds.append(editionId)
        }
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(activeTranslationIds: selectedTranslationIds)
        )
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        }
    }

    public func reorderTranslationEdition(fromIndex: Int, toIndex: Int) {
        guard selectedTranslationIds.indices.contains(fromIndex),
              selectedTranslationIds.indices.contains(toIndex),
              fromIndex != toIndex else { return }
        let moved = selectedTranslationIds.remove(at: fromIndex)
        selectedTranslationIds.insert(moved, at: toIndex)
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(activeTranslationIds: selectedTranslationIds)
        )
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        }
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

    // MARK: - Verse-by-Verse / Reading List Projection (100% Rust-Backed, Off-Main-Thread)

    public func refreshVerseByVerseItems(for pageNumber: UInt16) {
        readingListGeneration &+= 1
        let gen = readingListGeneration
        readingListCanceller?.cancel()
        readingListTask?.cancel()

        guard let ds = dataSource else {
            verseByVerseItems = []
            return
        }

        let currentRewayah = self.rewayah
        let needThemeZebra = self.showThemes && pageThemeZebraVerseKeys[pageNumber] == nil
        let key = ReadingListContentKey(
            script: self.script,
            rewayah: currentRewayah,
            totalPages: self.totalPages,
            isDark: self.themeSpec.isDark,
            tajweedEnabled: self.effectiveTajweedEnabled,
            showThemes: needThemeZebra,
            translationIds: selectedTranslationIds.isEmpty ? ["saheeh"] : selectedTranslationIds,
            language: language,
            showTransliteration: currentRewayah == .hafs && (wbwShowTransliteration || showTransliterationInVerseMode),
            showInlineWords: self.wbwInlineEnabled
        )
        let canceller = MushafOperationCanceller()
        readingListCanceller = canceller
        let engine = self.engine

        readingListTask = Task.detached(priority: .userInitiated) { [weak self] in
            if Task.isCancelled || canceller.isCancelled { return }
            guard let content = ReadingListRowBuilder.content(
                page: pageNumber,
                key: key,
                dataSource: ds,
                canceller: canceller,
                verseUnits: { (try? engine.rewayahVerseUnitsForSurah(rewayah: key.rewayah, surah: $0)) ?? [] }
            ) else { return }
            if Task.isCancelled { return }
            await MainActor.run { [weak self] in
                guard let self, self.readingListGeneration == gen, !canceller.isCancelled else { return }
                if needThemeZebra {
                    self.pageThemeZebraVerseKeys[pageNumber] = content.shadedThemeVerses
                }
                self.verseByVerseItems = content.rows
            }
        }
    }

    /// Translations chosen on a page that has saved them itself.
    public func applySavedTranslationIds(_ ids: [String]) {
        selectedTranslationIds = ids.isEmpty ? ["saheeh"] : ids
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        }
    }

    // MARK: - Audio Strip & WBW Pronunciation

    /// Plays from `startVerse` through `endVerse` once (also across surahs), or to the end of its surah
    /// when `endVerse` is `nil` (the verse actions; only the bar's Play button goes on to the next surah).
    public func playMushafSelection(startVerse: VerseKey, endVerse: VerseKey? = nil) {
        let endVerse = endVerse ?? VerseKey(
            surah: startVerse.surah,
            ayah: QuranCatalog.verseCount(forSurah: startVerse.surah)
        )
        let startIsFirst = (startVerse.surah, startVerse.ayah) <= (endVerse.surah, endVerse.ayah)
        let start = startIsFirst ? startVerse : endVerse
        let end = startIsFirst ? endVerse : startVerse
        isAbRepeatActive = false
        repeatRangeStart = start
        repeatRangeEnd = end
        verseRepeatCount = 1
        rangeRepeatCount = 1
        startRustMushafPlayback(start: start, end: end, verseRepeat: 1, rangeRepeat: 1)
    }

    private nonisolated static func makeReciterOption(
        from rec: CatalogReciter,
        stream: CatalogRewayatStream?,
        id: String? = nil,
        engine: any BayaanEngineProtocol,
        isArabicCatalog: Bool
    ) -> ReciterOptionModel {
        let displayName: String = {
            if let localized = try? engine.reciterDisplayName(reciterId: rec.id, arabic: isArabicCatalog) {
                let trimmed = localized.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
            if isArabicCatalog,
               let ar = rec.nameArabic?.trimmingCharacters(in: .whitespacesAndNewlines),
               !ar.isEmpty {
                return ar
            }
            return rec.name
        }()
        return ReciterOptionModel(
            id: id ?? rec.id,
            name: displayName,
            style: stream?.rawStyle ?? "Murattal",
            rewayahId: stream?.id ?? "hafs",
            audioServerUrl: stream?.serverUrl ?? "",
            hasTimestamps: stream?.hasTimestamps ?? false,
            reciterId: rec.id
        )
    }

    /// Shows the reciter's name before the whole list is loaded.
    private func listReciterUntilLoaded(_ reciterId: String) {
        guard !hasLoadedReciterCatalog,
              !availableReciters.contains(where: { $0.reciterId == reciterId }),
              let rec = try? engine.reciter(id: reciterId)
        else { return }
        let isArabicCatalog = language == .ar || engine.isLanguageRTL(language)
        let stream = MushafReaderPlaybackRules.stream(
            of: rec,
            chosen: chosenRewayatId(),
            defaultId: defaultRewayatId(),
            surah: nil
        )
        availableReciters.insert(
            Self.makeReciterOption(from: rec, stream: stream, engine: engine, isArabicCatalog: isArabicCatalog),
            at: 0
        )
    }

    /// Synchronizes `activeReciterId` with the user's configured Mushaf reciter preference
    /// (`ui.mushafPlayerReciterId`) or app Default Reciter (`app_settings.default_reciter_id`),
    /// hydrating the reciter into `availableReciters` when needed so Mushaf playback never falls
    /// back to hardcoded Mishary when the user has selected another reciter (e.g. Al-Hussary).
    public func syncPreferredReciter() {
        adoptUpgradedRecording()
        let savedMushafPref = (try? engine.getPreference(key: Self.reciterPrefKey))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let savedDefaultId = (try? engine.getAppSettings())?.defaultReciterId?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let preferredCandidate: String? = {
            if let pref = savedMushafPref, !pref.isEmpty {
                return pref
            }
            if let defId = savedDefaultId, !defId.isEmpty, canPickUnasked(defId) {
                return defId
            }
            // The reader's own player has no `currentTrack`.
            let session = player.mushafState
            let activeTrackReciter = session.active
                ? session.reciterId
                : player.playbackState.currentTrack?.reciterId
            if let activeTrackReciter, !activeTrackReciter.isEmpty, canPickUnasked(activeTrackReciter) {
                return activeTrackReciter
            }
            return nil
        }()

        if let candidateId = preferredCandidate {
            listReciterUntilLoaded(candidateId)
            activeReciterId = candidateId
            return
        }

        if let defaultMatch = availableReciters.first(where: { $0.reciterId == BayaanAudioPlayer.defaultReciterId }) {
            activeReciterId = defaultMatch.reciterId
        } else if let first = availableReciters.first {
            activeReciterId = first.reciterId
        } else {
            activeReciterId = BayaanAudioPlayer.defaultReciterId
        }
    }

    /// Whether the reader may take this reciter without being asked to: only one it can follow verse by
    /// verse (`rewayatWithSource`), unless no reciter is known to have verse timings.
    private func canPickUnasked(_ reciterId: String) -> Bool {
        guard let reciter = try? engine.reciter(id: reciterId),
              !reciter.rewayat.contains(where: \.hasTimestamps)
        else { return true }
        return !catalogReciters().contains { $0.rewayat.contains(where: \.hasTimestamps) }
    }

    private func catalogReciters() -> [CatalogReciter] {
        (try? engine.searchReciters(query: nil, rewayahFilter: nil, styleFilter: nil, favoritesOnly: false)) ?? []
    }

    /// Takes over, once, the recording the RN reader was set to (`mushaf-player-store`). The upgrade
    /// keeps the reciter (`project_migrated_player_choices`) but not which of his recordings.
    private func adoptUpgradedRecording() {
        let savedRecording = (try? engine.getPreference(key: Self.rewayatPrefKey)) ?? nil
        guard (savedRecording ?? "").isEmpty,
              let recording = MushafReaderPlaybackRules.upgradedRewayatId(
                  (try? engine.getPreference(key: SavedRepeatCounts.upgradedStoreKey)) ?? nil
              )
        else { return }
        func holdsIt(_ reciter: CatalogReciter) -> Bool {
            reciter.rewayat.contains { $0.id == recording }
        }
        let chosen = ((try? engine.getPreference(key: Self.reciterPrefKey)) ?? nil) ?? ""
        let owner: CatalogReciter? = chosen.isEmpty
            ? catalogReciters().first(where: holdsIt)
            : (try? engine.reciter(id: chosen))
        // A reciter chosen here since the upgrade stays.
        guard let owner, holdsIt(owner) else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if chosen.isEmpty {
            try? engine.setPreference(key: Self.reciterPrefKey, value: owner.id, updatedAtMs: nowMs)
        }
        try? engine.setPreference(key: Self.rewayatPrefKey, value: recording, updatedAtMs: nowMs)
    }

    private struct ResolvedMushafReciterStream {
        let reciterId: String
        let reciterName: String
        let rewayahId: String
        let rewayahName: String?
        let audioServer: String
    }

    private func resolveMushafReciterStream(forSurah surah: UInt16) -> ResolvedMushafReciterStream {
        syncPreferredReciter()
        let isRTL = engine.isLanguageRTL(language)

        // The catalogue's own name (`rewayat.name`): Rust knows every one of them, but not all of the short
        // display names ("Al-Duri (Abu Amr)"), and picks the timing numbering by it.
        var streamRewayahName: String?
        let selected: ReciterOptionModel? = {
            if let catalogRec = try? engine.reciter(id: activeReciterId) {
                let stream = MushafReaderPlaybackRules.stream(
                    of: catalogRec,
                    chosen: chosenRewayatId(),
                    defaultId: defaultRewayatId(),
                    surah: surah
                )
                if let stream, !stream.rawName.isEmpty {
                    streamRewayahName = stream.rawName
                }
                let option = Self.makeReciterOption(
                    from: catalogRec,
                    stream: stream,
                    engine: engine,
                    isArabicCatalog: isRTL
                )
                if !option.audioServerUrl.isEmpty {
                    return option
                }
            }
            if let listed = availableReciters.first(where: { $0.reciterId == activeReciterId }),
               !listed.audioServerUrl.isEmpty {
                return listed
            }
            return nil
        }()

        let fallbackResolved = player.resolvePreferredReciter(forSurah: surah, preferTimestamps: true)
        let reciterId = selected?.reciterId ?? fallbackResolved.reciterId
        let reciterName = reciterDisplayName(
            for: reciterId,
            fallbackName: selected?.name ?? fallbackResolved.reciterName,
            language: language
        )
        let reciterRewayahId = (selected?.rewayahId.isEmpty == false)
            ? selected!.rewayahId
            : fallbackResolved.rewayahId
        let audioServer = (selected?.audioServerUrl.isEmpty == false)
            ? selected!.audioServerUrl
            : fallbackResolved.audioBaseUrl

        return ResolvedMushafReciterStream(
            reciterId: reciterId,
            reciterName: reciterName,
            rewayahId: reciterRewayahId,
            rewayahName: streamRewayahName,
            audioServer: audioServer
        )
    }

    /// Starts every reader playback. The Rust player loads the audio only once the surah's verse timings
    /// (and their numbering) are known, repeats verses and ranges, and moves on to the next surah itself.
    private func startRustMushafPlayback(
        start: VerseKey,
        end: VerseKey?,
        verseRepeat: Int,
        rangeRepeat: Int
    ) {
        let resolved = resolveMushafReciterStream(forSurah: start.surah)
        readerStart = nil
        // The verse heard now must not go on while the new start waits for its timings.
        if player.mushafState.active {
            _ = try? player.mushafStop()
        }
        player.stopVerseRepeatStudio()

        let request = MushafPlaybackRequestModel(
            rewayatId: resolved.rewayahId,
            reciterName: resolved.reciterName,
            serverUrl: resolved.audioServer,
            surah: start.surah,
            startAyah: start.ayah,
            rangeStartSurah: end != nil ? start.surah : nil,
            rangeStartAyah: end != nil ? start.ayah : nil,
            rangeEndSurah: end?.surah,
            rangeEndAyah: end?.ayah,
            verseRepeat: UInt32(max(0, verseRepeat)),
            rangeRepeat: UInt32(max(0, rangeRepeat)),
            rate: savedPlaybackRate,
            reciterRewayahName: resolved.rewayahName,
            mushafRewayah: rewayah,
            reciterId: resolved.reciterId
        )
        _ = try? player.startMushafPlayback(request)
        readerStart = ReaderStart(reciterId: resolved.reciterId, rewayatId: resolved.rewayahId, surah: start.surah)
        audioStartSerial &+= 1
        if player.mushafState.active {
            forgetRangeWhenSessionEnds()
        } else {
            forgetRange()
        }
    }

    /// The range and the counts belong to the playback that was started: when it ends by itself they go
    /// with it (`finishPlayback`, `store/mushafPlayerStore.ts`).
    private func forgetRangeWhenSessionEnds() {
        guard !isWatchingSession else { return }
        isWatchingSession = true
        withObservationTracking {
            _ = player.mushafState
        } onChange: { [weak self] in
            // Called before the change is made.
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isWatchingSession = false
                if self.player.mushafState.active {
                    self.forgetRangeWhenSessionEnds()
                } else {
                    self.forgetRange()
                }
            }
        }
    }

    private func forgetRange() {
        isAbRepeatActive = false
        repeatRangeStart = nil
        repeatRangeEnd = nil
        verseRepeatCount = 1
        rangeRepeatCount = 1
    }

    /// Plays from `verseKey` on, through the following surahs. A range or repeat chosen before ends here.
    public func playMushafFromVerse(_ verseKey: VerseKey) {
        forgetRange()
        startRustMushafPlayback(start: verseKey, end: nil, verseRepeat: 1, rangeRepeat: 1)
    }

    /// Auto-turns the Mushaf page when `autoPageTurnEnabled && isAudioPlaying` and the active playing
    /// verse moves onto a page that is not currently visible (honoring facing dual-spread pages).
    @discardableResult
    public func followActivePlayingVersePageIfNeeded(_ playingVerse: VerseKey?) -> Bool {
        guard autoPageTurnEnabled, isAudioPlaying, let verse = playingVerse, verse.ayah > 0 else {
            return false
        }
        let visiblePages: [UInt16]
        if isEffectiveDualSpread || readingMode == .dualSpread {
            let pair = MushafMetadata.spreadForPage(currentPage, totalPages: totalPages)
            visiblePages = [pair.rightPage, pair.leftPage].compactMap { $0 }
        } else {
            visiblePages = [currentPage]
        }
        for pageNum in visiblePages {
            if let layout = loadedPages[pageNum],
               layout.lines.contains(where: { line in
                   line.words.contains { $0.verseKey == verse }
               }) {
                return false
            }
        }
        guard let targetPage = try? engine.pageForVerse(script: script, verseKey: verse),
              targetPage >= 1,
              targetPage <= totalPages,
              !visiblePages.contains(targetPage)
        else {
            return false
        }
        onPageSettled(targetPage)
        return true
    }

    public func playCurrentPage() {
        let firstWord = loadedPages[currentPage]?.lines.first { !$0.words.isEmpty }?.words.first
        let vk = firstWord?.verseKey ?? VerseKey(surah: 1, ayah: 1)
        playMushafFromVerse(vk)
    }

    public func togglePlayPause() {
        if isAudioActive {
            if player.mushafState.active {
                if player.mushafState.paused {
                    _ = try? player.mushafResume()
                    // The verse may have been changed with Next or Previous while paused.
                    followActivePlayingVersePageIfNeeded(activePlayingVerse)
                } else {
                    _ = try? player.mushafPause()
                }
            } else if player.playbackState.activeSource == .mushaf {
                player.dispatch(.togglePlayPause)
            } else {
                playCurrentPage()
            }
        } else {
            playCurrentPage()
        }
    }

    public func stopPlayback() {
        forgetRange()
        player.stopVerseRepeatStudio()
        readerStart = nil
        if player.mushafState.active {
            _ = try? player.mushafStop()
        }
        player.dispatch(.releaseSource(source: .mushaf))
        if player.playbackState.activeSource == .mushaf && player.playbackState.status != .idle {
            player.dispatch(.stop)
        }
    }

    /// Steps by the reciter's own verses, keeping the range, the repeat counts and a pause.
    public func skipNextAyah() {
        guard audioNumberingMode != .disabled, player.mushafState.active else { return }
        _ = try? player.mushafNextVerse()
        followActivePlayingVersePageIfNeeded(activePlayingVerse)
    }

    public func skipPreviousAyah() {
        guard audioNumberingMode != .disabled, player.mushafState.active else { return }
        _ = try? player.mushafPreviousVerse()
        followActivePlayingVersePageIfNeeded(activePlayingVerse)
    }

    /// Saves the reader's speed and applies it to what the reader plays. The main player keeps its own.
    public func setPlaybackRate(_ rate: Float) {
        let clamped = MushafReaderPlaybackRules.clampedRate(rate)
        savedPlaybackRate = clamped
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: Self.playbackRatePrefKey, value: String(clamped), updatedAtMs: nowMs)
        if player.mushafState.active {
            _ = try? player.mushafSetRate(clamped)
        }
    }

    /// Chooses the reciter, and the recording: `rewayatId`, else the one of the row of `availableReciters`
    /// that `optionId` names.
    public func selectReciter(_ optionId: String, rewayatId: String? = nil) {
        let trimmed = optionId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let row = availableReciters.first { $0.id == trimmed }
        let reciterId = row?.reciterId ?? trimmed
        activeReciterId = reciterId
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: Self.reciterPrefKey, value: reciterId, updatedAtMs: nowMs)
        if let recording = rewayatId ?? row?.rewayahId {
            try? engine.setPreference(key: Self.rewayatPrefKey, value: recording, updatedAtMs: nowMs)
        }
        listReciterUntilLoaded(reciterId)
    }

    /// Configures A-B verse range repeat on the Mushaf audio player.
    /// - Parameters:
    ///   - startVerse: First verse of the loop range.
    ///   - endVerse: Last verse of the loop range (defaults to `startVerse`).
    ///   - verseRepeatCount: Repetitions per individual verse (`0` = infinite per-verse loop; `1, 2, 3...` = finite per-verse repetitions).
    ///     When `nil`, defaults to `0` for single-verse repeat (`start == end`) and `1` for multi-verse A-B ranges (`start != end`)
    ///     so playback advances cleanly from `start` through `end` and loops the full range.
    ///   - rangeRepeatCount: Repetitions of the entire A-B range (`0` = infinite range loop).
    ///   - startPlaybackNow: Starts playback immediately from `start`.
    public func configureAbRepeat(
        startVerse: VerseKey,
        endVerse: VerseKey? = nil,
        verseRepeatCount: Int? = nil,
        rangeRepeatCount: Int = 0,
        startPlaybackNow: Bool = true
    ) {
        let resolvedEnd = endVerse ?? startVerse
        let startIsFirst = (startVerse.surah, startVerse.ayah) <= (resolvedEnd.surah, resolvedEnd.ayah)
        let start = startIsFirst ? startVerse : resolvedEnd
        let end = startIsFirst ? resolvedEnd : startVerse
        let effectiveVerseRepeat = max(0, verseRepeatCount ?? (start == end ? 0 : 1))
        let effectiveRangeRepeat = max(0, rangeRepeatCount)

        repeatRangeStart = start
        repeatRangeEnd = end
        self.verseRepeatCount = effectiveVerseRepeat
        self.rangeRepeatCount = effectiveRangeRepeat
        isAbRepeatActive = true
        if startPlaybackNow {
            startRustMushafPlayback(
                start: start,
                end: end,
                verseRepeat: effectiveVerseRepeat,
                rangeRepeat: effectiveRangeRepeat
            )
        } else {
            _ = try? player.mushafSetRange(start: start, end: end)
            _ = try? player.mushafSetRepeatCounts(
                verseRepeat: UInt32(effectiveVerseRepeat),
                rangeRepeat: UInt32(effectiveRangeRepeat)
            )
        }
    }

    public func clearAbRepeat() {
        forgetRange()
        player.stopVerseRepeatStudio()
        if player.mushafState.active {
            _ = try? player.mushafSetRange(start: nil, end: nil)
            _ = try? player.mushafSetRepeatCounts(verseRepeat: 1, rangeRepeat: 1)
        }
    }

    public func toggleBookmark(_ verseKey: VerseKey) {
        if bookmarks.contains(where: { $0.anchor == verseKey.keyString }) {
            _ = engine.removeBookmark(verseKey: verseKey)
        } else {
            let isRTL = engine.isLanguageRTL(language)
            let surahMeta = surahs.first { $0.id == verseKey.surah }
            let surahName: String = {
                if let meta = surahMeta {
                    let candidate = isRTL ? meta.nameArabic : meta.name
                    if !candidate.isEmpty { return candidate }
                }
                return translatedOrFallback(
                    "common:labels.surahNumber",
                    params: [TranslationParam(key: "number", value: "\(verseKey.surah)")],
                    fallback: isRTL ? "سورة \(MushafMetadata.localizedDigits(Int(verseKey.surah), language: language))" : "Surah \(verseKey.surah)"
                )
            }()
            let page = try? engine.pageForVerse(script: script, verseKey: verseKey)
            engine.addBookmark(
                Bookmark(
                    id: "bm-\(verseKey.keyString)",
                    verseKey: verseKey,
                    pageNumber: page ?? currentPage,
                    label: surahName,
                    createdAtMs: Int64(Date().timeIntervalSince1970 * 1000)
                )
            )
        }
        refreshAnnotations()
    }

    /// Plays 1-based word-only Hafs WBW audio (`https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3`)
    /// on the isolated `.word` channel so active `.mushaf` playback is never clobbered.
    public func playWordAudio(verseKey: VerseKey, wordPosition: UInt16, audioUrl: String? = nil) {
        let resolvedUrl = dataSource?.buildWbwAudioUrl(
            verseKey: verseKey,
            wordPosition: wordPosition,
            explicitUrl: audioUrl
        ) ?? ((try? engine.buildWbwWordAudioUrl(surah: verseKey.surah, ayah: verseKey.ayah, position: wordPosition)) ?? "")
        guard !resolvedUrl.isEmpty else { return }
        _ = WordPronunciationPlayer.shared.playWord(
            verseKey: verseKey,
            position: wordPosition,
            url: resolvedUrl,
            engine: engine
        )
    }

    // MARK: - Private Helpers

    private func invalidateRenderedCaches() {
        loadedPages.removeAll()
        shapedPages.removeAll()
        pageDecorations.removeAll()
        pageBasmalaTexts.removeAll()
        hydratedBasmalaPages.removeAll()
        pageTajweedSpans.removeAll()
        pageRewayahDiffs.removeAll()
        pageAllahNameSpans.removeAll()
        pageAllahNameWordKeys.removeAll()
        pageThemeZebraVerseKeys.removeAll()
        qcfPages.removeAll()
    }

    private func translatedOrFallback(_ key: String, params: [TranslationParam] = [], fallback: String) -> String {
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
