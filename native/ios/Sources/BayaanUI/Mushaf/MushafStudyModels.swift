import BayaanCoreModels
import Foundation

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
    /// The words, or their i'rab, could not be read; a verse that has none is not a failure.
    public let wordsLoadFailed: Bool
    public let irabLoadFailed: Bool

    public init(
        verseKey: VerseKey,
        wbwWords: [WbwWord] = [],
        irabWords: [IrabWordModel] = [],
        gharibEntries: [GharibEntryModel] = [],
        rasmNotes: [RasmNoteModel] = [],
        rewayahReadings: [WordReadingSlotModel] = [],
        transliteration: String = "",
        wordsLoadFailed: Bool = false,
        irabLoadFailed: Bool = false
    ) {
        self.verseKey = verseKey
        self.wbwWords = wbwWords
        self.irabWords = irabWords
        self.gharibEntries = gharibEntries
        self.rasmNotes = rasmNotes
        self.rewayahReadings = rewayahReadings
        self.transliteration = transliteration
        self.wordsLoadFailed = wordsLoadFailed
        self.irabLoadFailed = irabLoadFailed
    }
}

/// Complete Word Study `'books'` tab payload across one or more selected verses.
public struct WordStudyBooksTabModel: Hashable, Sendable {
    public let verseKeys: [VerseKey]
    public let books: [IrabBookPassagesModel]
    /// The books could not be read; verses that no book discusses are not a failure.
    public let loadFailed: Bool

    public init(verseKeys: [VerseKey] = [], books: [IrabBookPassagesModel] = [], loadFailed: Bool = false) {
        self.verseKeys = verseKeys
        self.books = books
        self.loadFailed = loadFailed
    }
}
