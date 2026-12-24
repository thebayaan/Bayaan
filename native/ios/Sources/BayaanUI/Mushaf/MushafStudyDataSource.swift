import BayaanCoreModels
import Foundation

// MARK: - Rust bayaan-mushaf Wave 1 Pure Swift Mirrors

public struct LineTajweedSpanModel: Hashable, Sendable {
    public let ruleKey: String
    public let colorHex: String
    public let colorArgb: UInt32
    public let startChar: UInt32
    public let endChar: UInt32

    public init(ruleKey: String, colorHex: String, colorArgb: UInt32, startChar: UInt32, endChar: UInt32) {
        self.ruleKey = ruleKey
        self.colorHex = colorHex
        self.colorArgb = colorArgb
        self.startChar = startChar
        self.endChar = endChar
    }
}

public struct LineTajweedSpansModel: Hashable, Sendable {
    public let lineNumber: UInt8
    public let spans: [LineTajweedSpanModel]

    public init(lineNumber: UInt8, spans: [LineTajweedSpanModel]) {
        self.lineNumber = lineNumber
        self.spans = spans
    }
}

public struct ShapedWordRunModel: Identifiable, Hashable, Sendable {
    public var id: UInt32 { wordId }
    public let wordId: UInt32
    public let verseKey: VerseKey
    public let position: UInt16
    public let text: String
    public let isAyahEnd: Bool
    public let x: Float
    public let width: Float
    public let glyphStart: UInt32
    public let glyphLen: UInt16

    public init(
        wordId: UInt32,
        verseKey: VerseKey,
        position: UInt16,
        text: String,
        isAyahEnd: Bool,
        x: Float,
        width: Float,
        glyphStart: UInt32 = 0,
        glyphLen: UInt16 = 0
    ) {
        self.wordId = wordId
        self.verseKey = verseKey
        self.position = position
        self.text = text
        self.isAyahEnd = isAyahEnd
        self.x = x
        self.width = width
        self.glyphStart = glyphStart
        self.glyphLen = glyphLen
    }
}

public struct PositionedGlyphModel: Hashable, Sendable {
    public let glyphId: UInt16
    public let cluster: UInt32
    public let xAdvance: Float
    public let yAdvance: Float
    public let xOffset: Float
    public let yOffset: Float
    public let x: Float
    public let y: Float
    public let wordId: UInt32?

    public init(
        glyphId: UInt16,
        cluster: UInt32,
        xAdvance: Float,
        yAdvance: Float,
        xOffset: Float,
        yOffset: Float,
        x: Float,
        y: Float,
        wordId: UInt32? = nil
    ) {
        self.glyphId = glyphId
        self.cluster = cluster
        self.xAdvance = xAdvance
        self.yAdvance = yAdvance
        self.xOffset = xOffset
        self.yOffset = yOffset
        self.x = x
        self.y = y
        self.wordId = wordId
    }
}

public struct ShapedLineModel: Identifiable, Hashable, Sendable {
    public var id: UInt8 { lineNumber }
    public let lineNumber: UInt8
    public let lineType: MushafLineType
    public let alignment: LineAlignment
    public let surahNumber: UInt16?
    public let isShaped: Bool
    public let text: String
    public let fontFamily: String?
    public let fontSize: Float
    public let effectiveFontSize: Float
    public let ascent: Float
    public let descent: Float
    public let xOffset: Float
    public let y: Float
    public let width: Float
    public let height: Float
    public let basmFeatureEnabled: Bool
    public let words: [ShapedWordRunModel]
    public let glyphs: [PositionedGlyphModel]
    public let tajweedSpans: [LineTajweedSpanModel]
    /// Marks that `fontFamily` has no glyph for, positioned like `glyphs`. Their ids belong to
    /// `fallbackFontFamily`, and they are drawn after `glyphs` at `effectiveFontSize`.
    public let fallbackGlyphs: [PositionedGlyphModel]
    public let fallbackFontFamily: String?

    public init(
        lineNumber: UInt8,
        lineType: MushafLineType,
        alignment: LineAlignment,
        surahNumber: UInt16? = nil,
        isShaped: Bool,
        text: String,
        fontFamily: String? = nil,
        fontSize: Float = 22,
        effectiveFontSize: Float? = nil,
        ascent: Float? = nil,
        descent: Float? = nil,
        xOffset: Float = 0,
        y: Float = 0,
        width: Float = 0,
        height: Float = 0,
        basmFeatureEnabled: Bool = false,
        words: [ShapedWordRunModel],
        glyphs: [PositionedGlyphModel] = [],
        tajweedSpans: [LineTajweedSpanModel] = [],
        fallbackGlyphs: [PositionedGlyphModel] = [],
        fallbackFontFamily: String? = nil
    ) {
        self.lineNumber = lineNumber
        self.lineType = lineType
        self.alignment = alignment
        self.surahNumber = surahNumber
        self.isShaped = isShaped
        self.text = text
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        let eff = effectiveFontSize ?? fontSize
        self.effectiveFontSize = eff
        self.ascent = ascent ?? (eff * 0.8)
        self.descent = descent ?? (eff * 0.2)
        self.xOffset = xOffset
        self.y = y
        self.width = width
        self.height = height
        self.basmFeatureEnabled = basmFeatureEnabled
        self.words = words
        self.glyphs = glyphs
        self.tajweedSpans = tajweedSpans
        self.fallbackGlyphs = fallbackGlyphs
        self.fallbackFontFamily = fallbackFontFamily
    }
}

public struct ShapedPageModel: Hashable, Sendable {
    public let pageNumber: UInt16
    public let script: MushafScript
    public let rewayah: RewayahId
    public let isShaped: Bool
    public let viewportWidth: Float
    public let viewportHeight: Float
    public let lines: [ShapedLineModel]

    public init(
        pageNumber: UInt16,
        script: MushafScript,
        rewayah: RewayahId,
        isShaped: Bool,
        viewportWidth: Float = 390,
        viewportHeight: Float = 620,
        lines: [ShapedLineModel]
    ) {
        self.pageNumber = pageNumber
        self.script = script
        self.rewayah = rewayah
        self.isShaped = isShaped
        self.viewportWidth = viewportWidth
        self.viewportHeight = viewportHeight
        self.lines = lines
    }
}

public struct SurahBannerDescriptorModel: Hashable, Sendable {
    public let surahNumber: UInt16
    public let lineNumber: UInt8
    public let nameArabic: String
    public let nameArabicPrefixed: String
    public let nameEnglish: String
    public let revelationPlace: RevelationPlace
    public let revelationLabelAr: String
    public let ayahCount: UInt16
    public let ayahCountLocalized: String
    public let bismillahPre: Bool
    public let v4IconLigature: String
    public let v4NameLigature: String

    public init(
        surahNumber: UInt16,
        lineNumber: UInt8,
        nameArabic: String,
        nameArabicPrefixed: String,
        nameEnglish: String,
        revelationPlace: RevelationPlace,
        revelationLabelAr: String,
        ayahCount: UInt16,
        ayahCountLocalized: String,
        bismillahPre: Bool,
        v4IconLigature: String = "",
        v4NameLigature: String = ""
    ) {
        self.surahNumber = surahNumber
        self.lineNumber = lineNumber
        self.nameArabic = nameArabic
        self.nameArabicPrefixed = nameArabicPrefixed
        self.nameEnglish = nameEnglish
        self.revelationPlace = revelationPlace
        self.revelationLabelAr = revelationLabelAr
        self.ayahCount = ayahCount
        self.ayahCountLocalized = ayahCountLocalized
        self.bismillahPre = bismillahPre
        self.v4IconLigature = v4IconLigature
        self.v4NameLigature = v4NameLigature
    }
}

public struct BasmalaMarkerModel: Hashable, Sendable {
    public let lineNumber: UInt8
    public let surahNumber: UInt16?
    public let text: String
    public let useBasmOpentypeFeature: Bool

    public init(
        lineNumber: UInt8,
        surahNumber: UInt16?,
        text: String,
        useBasmOpentypeFeature: Bool = true
    ) {
        self.lineNumber = lineNumber
        self.surahNumber = surahNumber
        self.text = text
        self.useBasmOpentypeFeature = useBasmOpentypeFeature
    }
}

public struct PageDecorationsModel: Hashable, Sendable {
    public let pageNumber: UInt16
    public let script: MushafScript
    public let pageNumberLocalized: String
    public let juzNumber: UInt8
    public let hizbNumber: UInt8
    public let rubNumber: UInt8
    public let juzLabelEn: String
    public let hizbLabelEn: String
    public let primarySurahNumber: UInt16?
    public let primarySurahNameAr: String?
    public let primarySurahNameEn: String?
    public let surahBanners: [SurahBannerDescriptorModel]
    public let basmalaMarkers: [BasmalaMarkerModel]
    public let isHizbBoundary: Bool

    public init(
        pageNumber: UInt16,
        script: MushafScript,
        pageNumberLocalized: String,
        juzNumber: UInt8,
        hizbNumber: UInt8,
        rubNumber: UInt8,
        juzLabelEn: String,
        hizbLabelEn: String,
        primarySurahNumber: UInt16?,
        primarySurahNameAr: String?,
        primarySurahNameEn: String?,
        surahBanners: [SurahBannerDescriptorModel],
        basmalaMarkers: [BasmalaMarkerModel] = [],
        isHizbBoundary: Bool
    ) {
        self.pageNumber = pageNumber
        self.script = script
        self.pageNumberLocalized = pageNumberLocalized
        self.juzNumber = juzNumber
        self.hizbNumber = hizbNumber
        self.rubNumber = rubNumber
        self.juzLabelEn = juzLabelEn
        self.hizbLabelEn = hizbLabelEn
        self.primarySurahNumber = primarySurahNumber
        self.primarySurahNameAr = primarySurahNameAr
        self.primarySurahNameEn = primarySurahNameEn
        self.surahBanners = surahBanners
        self.basmalaMarkers = basmalaMarkers
        self.isHizbBoundary = isHizbBoundary
    }
}

public struct PageSpreadModel: Hashable, Sendable {
    public let script: MushafScript
    public let spreadIndex: UInt16
    public let totalSpreads: UInt16
    public let rightPage: UInt16
    public let leftPage: UInt16?
    public let activePage: UInt16
    public let facingGap: Float

    public init(
        script: MushafScript,
        spreadIndex: UInt16,
        totalSpreads: UInt16,
        rightPage: UInt16,
        leftPage: UInt16?,
        activePage: UInt16,
        facingGap: Float = 12
    ) {
        self.script = script
        self.spreadIndex = spreadIndex
        self.totalSpreads = totalSpreads
        self.rightPage = rightPage
        self.leftPage = leftPage
        self.activePage = activePage
        self.facingGap = facingGap
    }
}

public struct PageThemeZebraEntryModel: Hashable, Sendable {
    public let verseKey: VerseKey
    public let themeIndex: UInt32
    public let isEvenTheme: Bool
    public let theme: String
    public let ayahFrom: UInt16
    public let ayahTo: UInt16

    public init(
        verseKey: VerseKey,
        themeIndex: UInt32,
        isEvenTheme: Bool,
        theme: String,
        ayahFrom: UInt16,
        ayahTo: UInt16
    ) {
        self.verseKey = verseKey
        self.themeIndex = themeIndex
        self.isEvenTheme = isEvenTheme
        self.theme = theme
        self.ayahFrom = ayahFrom
        self.ayahTo = ayahTo
    }
}

public struct RootSearchHitsModel: Hashable, Sendable {
    public let root: QuranRootModel
    public let lemmas: [QuranRootLemmaModel]
    public let hits: [SearchHit]

    public init(root: QuranRootModel, lemmas: [QuranRootLemmaModel], hits: [SearchHit]) {
        self.root = root
        self.lemmas = lemmas
        self.hits = hits
    }
}

public struct ReadingWordProjectionModel: Identifiable, Hashable, Sendable {
    public var id: String { "\(wordId):\(dkPosition):\(isAyahEnd ? "end" : "w")" }
    public let wordId: UInt32
    public let verseKey: VerseKey
    public let dkPosition: UInt16
    public let qulPosition: UInt16
    public let text: String
    public let isAyahEnd: Bool
    public let startChar: UInt32
    public let endChar: UInt32
    public let tajweedSpans: [LineTajweedSpanModel]

    public var effectiveWordPosition: UInt16 {
        qulPosition > 0 ? qulPosition : dkPosition
    }

    public init(
        wordId: UInt32,
        verseKey: VerseKey,
        dkPosition: UInt16,
        qulPosition: UInt16,
        text: String,
        isAyahEnd: Bool = false,
        startChar: UInt32 = 0,
        endChar: UInt32 = 0,
        tajweedSpans: [LineTajweedSpanModel] = []
    ) {
        self.wordId = wordId
        self.verseKey = verseKey
        self.dkPosition = dkPosition
        self.qulPosition = qulPosition
        self.text = text
        self.isAyahEnd = isAyahEnd
        self.startChar = startChar
        self.endChar = endChar
        self.tajweedSpans = tajweedSpans
    }
}

public struct ReadingVerseProjectionModel: Hashable, Sendable {
    public let verseKey: VerseKey
    public let rowKey: String
    public let unitKey: String?
    public let displayLabel: String?
    public let rewayahAyah: UInt16?
    public let isUnnumberedBasmala: Bool
    public let hafsKeys: [String]
    public let hafsAnchor: String?
    public let arabicText: String
    public let tajweedSpans: [LineTajweedSpanModel]
    public let allahNameSpans: [AllahNameSpanModel]
    public let readingWords: [ReadingWordProjectionModel]
    public let words: [WbwWord]

    public init(
        verseKey: VerseKey,
        rowKey: String? = nil,
        unitKey: String? = nil,
        displayLabel: String? = nil,
        rewayahAyah: UInt16? = nil,
        isUnnumberedBasmala: Bool = false,
        hafsKeys: [String] = [],
        hafsAnchor: String? = nil,
        arabicText: String,
        tajweedSpans: [LineTajweedSpanModel] = [],
        allahNameSpans: [AllahNameSpanModel] = [],
        readingWords: [ReadingWordProjectionModel] = [],
        words: [WbwWord] = []
    ) {
        self.verseKey = verseKey
        self.rowKey = rowKey ?? (isUnnumberedBasmala ? "basmala" : verseKey.keyString)
        self.unitKey = unitKey ?? (isUnnumberedBasmala ? nil : verseKey.keyString)
        self.displayLabel = displayLabel ?? (isUnnumberedBasmala ? nil : verseKey.keyString)
        self.rewayahAyah = rewayahAyah ?? (isUnnumberedBasmala ? nil : verseKey.ayah)
        self.isUnnumberedBasmala = isUnnumberedBasmala
        self.hafsKeys = hafsKeys.isEmpty ? [verseKey.keyString] : hafsKeys
        self.hafsAnchor = hafsAnchor ?? (isUnnumberedBasmala ? nil : verseKey.keyString)
        self.arabicText = arabicText
        self.tajweedSpans = tajweedSpans
        self.allahNameSpans = allahNameSpans
        self.readingWords = readingWords
        self.words = words
    }
}

public struct ReadingPageProjectionModel: Hashable, Sendable {
    public let pageNumber: UInt16
    public let script: MushafScript
    public let rewayah: RewayahId
    public let juzNumber: UInt8
    public let hizbNumber: UInt8
    public let surahBasmalas: [UInt16: String]
    public let verses: [ReadingVerseProjectionModel]

    public init(
        pageNumber: UInt16,
        script: MushafScript,
        rewayah: RewayahId,
        juzNumber: UInt8,
        hizbNumber: UInt8,
        surahBasmalas: [UInt16: String] = [:],
        verses: [ReadingVerseProjectionModel]
    ) {
        self.pageNumber = pageNumber
        self.script = script
        self.rewayah = rewayah
        self.juzNumber = juzNumber
        self.hizbNumber = hizbNumber
        self.surahBasmalas = surahBasmalas
        self.verses = verses
    }
}

public struct ReciterOptionModel: Identifiable, Hashable, Sendable {
    /// The row's identity: the reciter's id, or the recording's when the reciter has several rows.
    public let id: String
    public let reciterId: String
    public let name: String
    public let style: String
    public let rewayahId: String
    public let audioServerUrl: String
    public let hasTimestamps: Bool

    public init(
        id: String,
        name: String,
        style: String = "Murattal",
        rewayahId: String = "hafs",
        audioServerUrl: String = "",
        hasTimestamps: Bool = false,
        reciterId: String? = nil
    ) {
        self.id = id
        self.reciterId = reciterId ?? id
        self.name = name
        self.style = style
        self.rewayahId = rewayahId
        self.audioServerUrl = audioServerUrl
        self.hasTimestamps = hasTimestamps
    }

    public init(
        id: String,
        name: String,
        rewayatName: String,
        hasTimestamps: Bool = false,
        audioServerUrl: String = ""
    ) {
        self.id = id
        self.reciterId = id
        self.name = name
        self.style = rewayatName
        self.rewayahId = rewayatName
        self.audioServerUrl = audioServerUrl
        self.hasTimestamps = hasTimestamps
    }
}

// MARK: - M2 Composite Study Payloads (Shared With Worker C `VerseActionsSheetView` & `Study/`)

/// Shared phrase group for the `'phrases'` (`mutashabihat`) screen, distinct from `'similar'` (`matching-ayah`).
public struct SharedPhraseGroupModel: Identifiable, Hashable, Sendable {
    public var id: UInt32 { phraseId }
    public let phraseId: UInt32
    public let sourceVerseKey: VerseKey
    public let sourceFrom: UInt16
    public let sourceTo: UInt16
    public let surahsCount: UInt16
    public let ayahsCount: UInt16
    public let totalOccurrences: UInt16
    public let matches: [SimilarVerseMatchModel]

    public init(
        phraseId: UInt32,
        sourceVerseKey: VerseKey,
        sourceFrom: UInt16,
        sourceTo: UInt16,
        surahsCount: UInt16,
        ayahsCount: UInt16,
        totalOccurrences: UInt16,
        matches: [SimilarVerseMatchModel]
    ) {
        self.phraseId = phraseId
        self.sourceVerseKey = sourceVerseKey
        self.sourceFrom = sourceFrom
        self.sourceTo = sourceTo
        self.surahsCount = surahsCount
        self.ayahsCount = ayahsCount
        self.totalOccurrences = totalOccurrences
        self.matches = matches
    }
}

/// Classical I'rab commentary passages grouped under one book for Word Study `'books'` tab.
public struct IrabBookPassagesModel: Identifiable, Hashable, Sendable {
    public var id: UInt32 { bookId }
    public let bookId: UInt32
    public let bookNameAr: String
    public let authorAr: String
    public let passages: [IrabPassageModel]

    public init(bookId: UInt32, bookNameAr: String, authorAr: String, passages: [IrabPassageModel]) {
        self.bookId = bookId
        self.bookNameAr = bookNameAr
        self.authorAr = authorAr
        self.passages = passages
    }
}

/// Complete Word Study `'words'` tab payload (`useWordStudyData.ts` 1:1 parity).
public struct WordStudyWordsTabModel: Hashable, Sendable {
    public let verseKey: VerseKey
    public let wbwWords: [WbwWord]
    public let irabWords: [IrabWordModel]
    public let gharibEntries: [GharibEntryModel]
    public let rasmNotes: [RasmNoteModel]
    public let rewayahReadings: [WordReadingSlotModel]
    public let transliteration: String

    public init(
        verseKey: VerseKey,
        wbwWords: [WbwWord] = [],
        irabWords: [IrabWordModel] = [],
        gharibEntries: [GharibEntryModel] = [],
        rasmNotes: [RasmNoteModel] = [],
        rewayahReadings: [WordReadingSlotModel] = [],
        transliteration: String = ""
    ) {
        self.verseKey = verseKey
        self.wbwWords = wbwWords
        self.irabWords = irabWords
        self.gharibEntries = gharibEntries
        self.rasmNotes = rasmNotes
        self.rewayahReadings = rewayahReadings
        self.transliteration = transliteration
    }
}

/// Complete Word Study `'books'` tab payload across one or more selected verses.
public struct WordStudyBooksTabModel: Hashable, Sendable {
    public let verseKeys: [VerseKey]
    public let books: [IrabBookPassagesModel]

    public init(verseKeys: [VerseKey] = [], books: [IrabBookPassagesModel] = []) {
        self.verseKeys = verseKeys
        self.books = books
    }
}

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
