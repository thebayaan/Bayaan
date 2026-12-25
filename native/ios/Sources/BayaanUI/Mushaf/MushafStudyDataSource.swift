import BayaanCoreModels
import Foundation

// MARK: - Cooperative FFI Operation Cancellation Handle

/// Thread-safe cooperative cancellation handle bridging Swift `Task` cancellation directly
/// into Rust `BayaanFFI.FfiCancellationToken` without coupling `BayaanUI` to `BayaanFFI`.
public final class MushafOperationCanceller: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var onCancelHandler: (@Sendable () -> Void)?

    public init() {}

    public var isCancelled: Bool {
        lock.withLock { cancelled }
    }

    public func cancel() {
        let handler: (@Sendable () -> Void)? = lock.withLock {
            guard !cancelled else { return nil }
            cancelled = true
            let current = onCancelHandler
            onCancelHandler = nil
            return current
        }
        handler?()
    }

    public func registerOnCancel(_ handler: @escaping @Sendable () -> Void) {
        let alreadyCancelled: Bool = lock.withLock {
            if cancelled {
                return true
            }
            let previous = onCancelHandler
            onCancelHandler = {
                previous?()
                handler()
            }
            return false
        }
        if alreadyCancelled {
            handler()
        }
    }
}

// MARK: - Failed Reads

/// The engine's Word Study tabs answer a part that could not be read with an empty list, as they answer
/// a part that has nothing; reading that part by itself tells the two apart.
public enum StudyRead {
    public static func fails<Value>(_ read: () throws -> Value) -> Bool {
        do {
            _ = try read()
            return false
        } catch {
            return !(error is CancellationError)
        }
    }
}

// MARK: - Unified Mushaf & Word Study Data Source Protocol

/// Clean service abstraction decoupling `BayaanUI`'s Mushaf + Study views from `BayaanFFI`
/// so `BayaanUI` compiles standalone against `BayaanCoreModels` while `LiveRustMushafStudyDataSource`
/// (`BayaanApp/RustAdapters.swift`) wires 100% of methods directly to Rust `bayaan-mushaf`,
/// `bayaan-content`, and `bayaan-db`.
public protocol MushafStudyDataSource: AnyObject, Sendable {
    func shapeMushafPage(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        widthPx: Float,
        fontSizePx: Float,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> ShapedPageModel?

    func getPageDecorations(script: MushafScript, page: UInt16) -> PageDecorationsModel
    func getPageDecorationsForRewayah(script: MushafScript, rewayah: RewayahId, page: UInt16) -> PageDecorationsModel
    func getPageTajweedSpans(script: MushafScript, page: UInt16, darkMode: Bool) -> [LineTajweedSpansModel]
    func getPageTajweedSpansForRewayah(script: MushafScript, rewayah: RewayahId, page: UInt16, darkMode: Bool) -> [LineTajweedSpansModel]
    func getVerseTajweedSpans(verseKey: VerseKey, text: String, darkMode: Bool) -> [LineTajweedSpanModel]
    func getWordTajweedSpans(
        verseKey: VerseKey,
        wordPosition: UInt16,
        text: String,
        darkMode: Bool
    ) -> [LineTajweedSpanModel]
    func getPageSpread(script: MushafScript, page: UInt16) -> PageSpreadModel
    func getVerseByVersePage(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> ReadingPageProjectionModel

    // MARK: - M2 4-Renderer Resolution, 20-Rewayah Taxonomy, Overlays & Drag Selection

    func resolveMushafRenderer(renderer: MushafRenderer, rewayah: RewayahId) -> RendererResolutionModel
    func rewayahTaxonomy() -> [RewayahTaxonomyEntryModel]
    func resolveRewayahSlug(_ input: String) -> RewayahTaxonomyEntryModel?
    func loadPageForRenderer(
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page: UInt16
    ) -> (layout: PageLayout, resolution: RendererResolutionModel)?
    func shapeMushafPageForRenderer(
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page: UInt16,
        viewportWidth: Float,
        viewportHeight: Float,
        darkMode: Bool,
        tajweedEnabled: Bool,
        fontSizePx: Float?
    ) -> (page: ShapedPageModel, resolution: RendererResolutionModel)?
    func shapeMushafPageForRenderer(
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page: UInt16,
        viewportWidth: Float,
        viewportHeight: Float,
        darkMode: Bool,
        tajweedEnabled: Bool,
        fontSizePx: Float?,
        canceller: MushafOperationCanceller?
    ) -> (page: ShapedPageModel, resolution: RendererResolutionModel)?

    func getPageRewayahDiffs(script: MushafScript, rewayah: RewayahId, page: UInt16) -> PageRewayahDiffsModel
    func getRewayahBasmalaText(rewayah: RewayahId, surah: UInt16?) -> String
    func getPageAllahNameSpans(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        colorKey: String,
        darkMode: Bool
    ) -> [LineAllahNameSpansModel]
    func getPageAllahNameWordKeys(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16
    ) -> Set<String>
    func getPageThemeZebraEntries(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16
    ) -> [PageThemeZebraEntryModel]
    func allahNameHighlightOptions() -> [AllahNameHighlightOptionModel]
    func verseHighlightPalette() -> [VerseHighlightColorSpecModel]

    func hitTestDetailed(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        viewportWidth: Float,
        viewportHeight: Float,
        x: Float,
        y: Float
    ) -> MushafTapHitModel?
    func selectVerseUnitsInRange(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        startWordId: UInt32,
        currentWordId: UInt32?
    ) -> VerseUnitSelectionModel?
    func selectVerseUnitsByPoints(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        viewportWidth: Float,
        viewportHeight: Float,
        startX: Float,
        startY: Float,
        currentX: Float,
        currentY: Float
    ) -> VerseUnitSelectionModel?
    func getVerseByVersePageRange(
        script: MushafScript,
        rewayah: RewayahId,
        startPage: UInt16,
        endPage: UInt16,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> [ReadingPageProjectionModel]
    func getVerseByVersePageRange(
        script: MushafScript,
        rewayah: RewayahId,
        startPage: UInt16,
        endPage: UInt16,
        darkMode: Bool,
        tajweedEnabled: Bool,
        canceller: MushafOperationCanceller?
    ) -> [ReadingPageProjectionModel]

    // MARK: - M2 QCF 1440 (`qcf_v2`) Off-Main-Thread Layout, Hit-Test & V4 Font Manager

    func qcfGetPage(pageNumber: UInt16) -> QcfPageModel?
    func qcfLineCount(pageNumber: UInt16) -> UInt8
    func patchQcfFontVariant(ttfBytes: Data, variant: QcfFontVariantKind) -> Data
    func layoutQcfPageByNumber(
        pageNumber: UInt16,
        fontTtfBytes: Data?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Bool
    ) -> [QcfPlacedLineModel]
    func layoutQcfPageFromFontFile(
        pageNumber: UInt16,
        fontPath: String?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Bool
    ) -> [QcfPlacedLineModel]
    func hitTestQcfPage(pageNumber: UInt16, x: Float, y: Float) -> QcfWordHitModel?
    func isQcfPageReady(documentsDir: String, pageNumber: UInt16) -> Bool
    func qcfFontPathForPage(documentsDir: String, pageNumber: UInt16) -> String?
    func planQcfPageDownload(documentsDir: String, pageNumber: UInt16) -> DownloadPlanModel?
    func qcfCommitStagedFont(documentsDir: String, pageNumber: UInt16) -> String?
    func qcfRecordTypefaceLoaded(
        pageNumber: UInt16,
        variant: QcfFontVariantKind,
        byteSize: UInt64
    ) -> QcfTypefaceInsertResultModel?
    func qcfCacheStats(documentsDir: String) -> QcfCacheStatsModel?
    func qcfSweepLegacyFonts(documentsDir: String) -> QcfLegacyCleanupReportModel?

    // MARK: - Word Study, Separate 'similar' & 'phrases', I'rab Books & Roots

    func getAvailableTranslations() -> [TranslationEditionModel]
    func getAvailableTafaseer() -> [TafseerEditionModel]
    func getParallelTranslations(verseKey: VerseKey, editionIds: [String]) -> [VerseTranslationModel]
    func getVerseTafseer(verseKey: VerseKey, editionId: String) -> VerseTafseerModel
    func getWbwWords(verseKey: VerseKey, language: LanguageCode) -> [WbwWord]
    func getWordStudy(verseKey: VerseKey) -> WordStudyBundleModel
    func getSimilarVerses(verseKey: VerseKey) -> [SimilarVerseGroupModel]
    func getSimilarVerseMatches(verseKey: VerseKey, minScore: UInt16) -> [SimilarVerseMatchModel]
    func getSharedPhrases(verseKey: VerseKey) -> [SharedPhraseGroupModel]
    /// Mushaf word slots of a Hafs verse as `rewayah` reads them; empty when they cannot be read.
    func getMushafWordSlots(verseKey: VerseKey, rewayah: RewayahId) -> [SharedPhraseText.Slot]
    func hasSimilarVerses(verseKey: VerseKey) -> Bool
    func hasSharedPhrases(verseKey: VerseKey) -> Bool
    func getIrabBooks() -> [IrabBookInfoModel]
    func getIrabBookPassages(verseKeys: [VerseKey]) -> [IrabBookPassagesModel]
    func getGharibSources() -> [WordStudySourceModel]
    func getRasmSources() -> [WordStudySourceModel]
    func getVerseReadings(verseKey: VerseKey) -> [WordReadingSlotModel]
    func getVerseTransliteration(verseKey: VerseKey) -> String
    /// The transliteration with its `<u>`, `<b>` and `<i>` tags, for the reading list.
    func getVerseTransliterationMarkup(verseKey: VerseKey) -> String
    func getWordStudyWordsTab(verseKey: VerseKey, language: LanguageCode?) -> WordStudyWordsTabModel
    func getWordStudyBooksTab(verseKeys: [VerseKey]) -> WordStudyBooksTabModel
    func searchAllRoots(query: String?) -> [QuranRootModel]
    func searchRootLemmas(rootId: UInt32) -> [QuranRootLemmaModel]
    func searchRootById(rootId: UInt32, lemmaId: UInt32?) throws -> RootSearchHitsModel?
    func searchRoot(rootText: String) throws -> RootSearchHitsModel?
    func getAyahTheme(verseKey: VerseKey) -> AyahThemeInfo
    func getVerseArabicText(verseKey: VerseKey, script: MushafScript, rewayah: RewayahId) -> String
    func buildWbwAudioUrl(verseKey: VerseKey, wordPosition: UInt16, explicitUrl: String?) -> String

    // MARK: - User Data & Reciters

    func setVerseHighlight(verseKey: VerseKey, swatchKeyOrHex: String, pageNumber: UInt16?)
    func removeHighlight(verseKey: VerseKey)
    func getAvailableReciters() -> [ReciterOptionModel]
}

/// Source-compatibility defaults for isolated unit-test doubles; production `LiveRustMushafStudyDataSource`
/// implements every method directly against Rust `bayaan-ffi`.
public extension MushafStudyDataSource {
    func getPageDecorationsForRewayah(script: MushafScript, rewayah: RewayahId, page: UInt16) -> PageDecorationsModel {
        _ = rewayah
        return getPageDecorations(script: script, page: page)
    }

    func getPageTajweedSpansForRewayah(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        darkMode: Bool
    ) -> [LineTajweedSpansModel] {
        guard rewayah == .hafs else { return [] }
        return getPageTajweedSpans(script: script, page: page, darkMode: darkMode)
    }

    func getVerseTajweedSpans(verseKey: VerseKey, text: String, darkMode: Bool) -> [LineTajweedSpanModel] {
        []
    }

    func getWordTajweedSpans(
        verseKey: VerseKey,
        wordPosition: UInt16,
        text: String,
        darkMode: Bool
    ) -> [LineTajweedSpanModel] {
        []
    }

    func getPageAllahNameWordKeys(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16
    ) -> Set<String> { [] }

    func getPageThemeZebraEntries(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16
    ) -> [PageThemeZebraEntryModel] { [] }

    func resolveMushafRenderer(renderer: MushafRenderer, rewayah: RewayahId) -> RendererResolutionModel {
        RendererResolutionModel.localDefault(renderer: renderer, rewayah: rewayah)
    }

    func rewayahTaxonomy() -> [RewayahTaxonomyEntryModel] { [] }
    func resolveRewayahSlug(_ input: String) -> RewayahTaxonomyEntryModel? { nil }

    func loadPageForRenderer(
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page: UInt16
    ) -> (layout: PageLayout, resolution: RendererResolutionModel)? { nil }

    func shapeMushafPageForRenderer(
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page: UInt16,
        viewportWidth: Float,
        viewportHeight: Float,
        darkMode: Bool,
        tajweedEnabled: Bool,
        fontSizePx: Float? = nil
    ) -> (page: ShapedPageModel, resolution: RendererResolutionModel)? {
        let res = resolveMushafRenderer(renderer: renderer, rewayah: rewayah)
        let resolvedFontSize = fontSizePx ?? max(14, viewportWidth / 17.0)
        guard let shaped = shapeMushafPage(
            script: res.layoutScript,
            rewayah: rewayah,
            page: page,
            widthPx: viewportWidth,
            fontSizePx: resolvedFontSize,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled && res.tajweedAllowed
        ) else {
            return nil
        }
        return (shaped, res)
    }

    func shapeMushafPageForRenderer(
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page: UInt16,
        viewportWidth: Float,
        viewportHeight: Float,
        darkMode: Bool,
        tajweedEnabled: Bool,
        fontSizePx: Float?,
        canceller: MushafOperationCanceller?
    ) -> (page: ShapedPageModel, resolution: RendererResolutionModel)? {
        if canceller?.isCancelled == true { return nil }
        return shapeMushafPageForRenderer(
            renderer: renderer,
            rewayah: rewayah,
            page: page,
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled,
            fontSizePx: fontSizePx
        )
    }

    func getPageRewayahDiffs(script: MushafScript, rewayah: RewayahId, page: UInt16) -> PageRewayahDiffsModel {
        PageRewayahDiffsModel(pageNumber: page, script: script, rewayah: rewayah)
    }

    func getRewayahBasmalaText(rewayah: RewayahId, surah: UInt16?) -> String {
        "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ"
    }

    func getPageAllahNameSpans(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        colorKey: String,
        darkMode: Bool
    ) -> [LineAllahNameSpansModel] { [] }

    func allahNameHighlightOptions() -> [AllahNameHighlightOptionModel] { [] }
    func verseHighlightPalette() -> [VerseHighlightColorSpecModel] { [] }

    func hitTestDetailed(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        viewportWidth: Float,
        viewportHeight: Float,
        x: Float,
        y: Float
    ) -> MushafTapHitModel? { nil }

    func selectVerseUnitsInRange(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        startWordId: UInt32,
        currentWordId: UInt32?
    ) -> VerseUnitSelectionModel? { nil }

    func selectVerseUnitsByPoints(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        viewportWidth: Float,
        viewportHeight: Float,
        startX: Float,
        startY: Float,
        currentX: Float,
        currentY: Float
    ) -> VerseUnitSelectionModel? { nil }

    func getVerseByVersePageRange(
        script: MushafScript,
        rewayah: RewayahId,
        startPage: UInt16,
        endPage: UInt16,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> [ReadingPageProjectionModel] {
        guard startPage <= endPage else { return [] }
        return (startPage...endPage).map { p in
            getVerseByVersePage(
                script: script,
                rewayah: rewayah,
                page: p,
                darkMode: darkMode,
                tajweedEnabled: tajweedEnabled
            )
        }
    }

    func getVerseByVersePageRange(
        script: MushafScript,
        rewayah: RewayahId,
        startPage: UInt16,
        endPage: UInt16,
        darkMode: Bool,
        tajweedEnabled: Bool,
        canceller: MushafOperationCanceller?
    ) -> [ReadingPageProjectionModel] {
        if canceller?.isCancelled == true { return [] }
        return getVerseByVersePageRange(
            script: script,
            rewayah: rewayah,
            startPage: startPage,
            endPage: endPage,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled
        )
    }

    func qcfGetPage(pageNumber: UInt16) -> QcfPageModel? { nil }
    func qcfLineCount(pageNumber: UInt16) -> UInt8 { pageNumber <= 2 ? 8 : 15 }
    func patchQcfFontVariant(ttfBytes: Data, variant: QcfFontVariantKind) -> Data { ttfBytes }
    func layoutQcfPageByNumber(
        pageNumber: UInt16,
        fontTtfBytes: Data?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Bool
    ) -> [QcfPlacedLineModel] { [] }
    func layoutQcfPageFromFontFile(
        pageNumber: UInt16,
        fontPath: String?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Bool
    ) -> [QcfPlacedLineModel] { [] }
    func hitTestQcfPage(pageNumber: UInt16, x: Float, y: Float) -> QcfWordHitModel? { nil }
    func isQcfPageReady(documentsDir: String, pageNumber: UInt16) -> Bool { false }
    func qcfFontPathForPage(documentsDir: String, pageNumber: UInt16) -> String? { nil }
    func planQcfPageDownload(documentsDir: String, pageNumber: UInt16) -> DownloadPlanModel? { nil }
    func qcfCommitStagedFont(documentsDir: String, pageNumber: UInt16) -> String? { nil }
    func qcfRecordTypefaceLoaded(
        pageNumber: UInt16,
        variant: QcfFontVariantKind,
        byteSize: UInt64
    ) -> QcfTypefaceInsertResultModel? { nil }
    func qcfCacheStats(documentsDir: String) -> QcfCacheStatsModel? { nil }
    func qcfSweepLegacyFonts(documentsDir: String) -> QcfLegacyCleanupReportModel? { nil }

    func getSimilarVerseMatches(verseKey: VerseKey, minScore: UInt16) -> [SimilarVerseMatchModel] { [] }
    func getSharedPhrases(verseKey: VerseKey) -> [SharedPhraseGroupModel] { [] }
    func getMushafWordSlots(verseKey: VerseKey, rewayah: RewayahId) -> [SharedPhraseText.Slot] { [] }
    func hasSimilarVerses(verseKey: VerseKey) -> Bool { !getSimilarVerses(verseKey: verseKey).isEmpty }
    func hasSharedPhrases(verseKey: VerseKey) -> Bool { !getSharedPhrases(verseKey: verseKey).isEmpty }
    func getIrabBooks() -> [IrabBookInfoModel] { [] }
    func getIrabBookPassages(verseKeys: [VerseKey]) -> [IrabBookPassagesModel] { [] }
    func getGharibSources() -> [WordStudySourceModel] { [] }
    func getRasmSources() -> [WordStudySourceModel] { [] }
    func getVerseReadings(verseKey: VerseKey) -> [WordReadingSlotModel] { [] }
    func getVerseTransliteration(verseKey: VerseKey) -> String { "" }
    func getVerseTransliterationMarkup(verseKey: VerseKey) -> String { getVerseTransliteration(verseKey: verseKey) }
    func getWordStudyWordsTab(verseKey: VerseKey, language: LanguageCode?) -> WordStudyWordsTabModel {
        let bundle = getWordStudy(verseKey: verseKey)
        let wbw = getWbwWords(verseKey: verseKey, language: language ?? .en)
        return WordStudyWordsTabModel(
            verseKey: verseKey,
            wbwWords: wbw,
            irabWords: bundle.irabWords,
            gharibEntries: bundle.gharibEntries,
            rasmNotes: bundle.rasmNotes,
            rewayahReadings: getVerseReadings(verseKey: verseKey),
            transliteration: getVerseTransliteration(verseKey: verseKey)
        )
    }
    func getWordStudyBooksTab(verseKeys: [VerseKey]) -> WordStudyBooksTabModel {
        WordStudyBooksTabModel(verseKeys: verseKeys, books: getIrabBookPassages(verseKeys: verseKeys))
    }
    func searchAllRoots(query: String?) -> [QuranRootModel] { [] }
    func searchRootLemmas(rootId: UInt32) -> [QuranRootLemmaModel] { [] }
    func searchRootById(rootId: UInt32, lemmaId: UInt32?) -> RootSearchHitsModel? { nil }
    func searchRoot(rootText: String) -> RootSearchHitsModel? { nil }
}
