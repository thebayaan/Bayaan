import BayaanCoreModels
import Foundation

// MARK: - Study Tabs

public enum StudyTab: String, CaseIterable, Sendable, Identifiable {
    case translation = "Translation"
    case tafseer = "Tafseer"
    case wordByWord = "Word by Word"
    case irab = "I'rab"
    case gharib = "Gharib"
    case rasm = "Rasm"
    case matchingAyahs = "Matching"
    case mutashabihat = "Mutashabihat"
    case ayahThemes = "Themes"

    public var id: String { rawValue }
    public var title: String { rawValue }

    public func localizedTitle(
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        switch self {
        case .translation:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.translation", engine: engine, language: language, en: "Translation", ar: "الترجمة")
        case .tafseer:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.tafseer", engine: engine, language: language, en: "Tafseer", ar: "التفسير")
        case .wordByWord:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.wordByWord", engine: engine, language: language, en: "Word by Word", ar: "كلمة بكلمة")
        case .irab:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.irab", engine: engine, language: language, en: "I'rab", ar: "الإعراب")
        case .gharib:
            return BayaanPlayerStudyL10n.t("sheets:wordStudy.gharib.title", engine: engine, language: language, en: "Arabic meaning", ar: "معنى الكلمة")
        case .rasm:
            return BayaanPlayerStudyL10n.t("sheets:wordStudy.rasm.title", engine: engine, language: language, en: "Rasm", ar: "الرسم")
        case .matchingAyahs:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.similarVerses", engine: engine, language: language, en: "Similar Verses", ar: "آيات متشابهة")
        case .mutashabihat:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.sharedPhrases", engine: engine, language: language, en: "Shared Phrases", ar: "عبارات مشتركة")
        case .ayahThemes:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.theme", engine: engine, language: language, en: "Theme", ar: "الموضوع")
        }
    }
}

// MARK: - Word Study Domain Mirrors (Rust bayaan-content <-> BayaanUI)

public struct TranslationEditionModel: Identifiable, Hashable, Sendable {
    public let identifier: String
    public let name: String
    public let englishName: String
    public let language: String
    public let direction: TextDirection

    public var id: String { identifier }

    public init(
        identifier: String,
        name: String,
        englishName: String,
        language: String,
        direction: TextDirection = .ltr
    ) {
        self.identifier = identifier
        self.name = name
        self.englishName = englishName
        self.language = language
        self.direction = direction
    }

    public init(
        id: String,
        name: String,
        authorName: String? = nil,
        language: String,
        direction: TextDirection = .ltr,
        isBundled: Bool = false
    ) {
        _ = authorName
        _ = isBundled
        self.identifier = id
        self.name = name
        self.englishName = name
        self.language = language
        self.direction = direction
    }
}

public struct TafseerEditionModel: Identifiable, Hashable, Sendable {
    public let identifier: String
    public let name: String
    public let englishName: String
    public let authorName: String?
    public let language: String
    public let direction: TextDirection

    public var id: String { identifier }

    public init(
        identifier: String,
        name: String,
        englishName: String,
        authorName: String? = nil,
        language: String,
        direction: TextDirection
    ) {
        self.identifier = identifier
        self.name = name
        self.englishName = englishName
        self.authorName = authorName
        self.language = language
        self.direction = direction
    }

    public init(
        id: String,
        name: String,
        authorName: String? = nil,
        language: String,
        direction: TextDirection = .ltr,
        isBundled: Bool = false
    ) {
        _ = isBundled
        self.identifier = id
        self.name = name
        self.englishName = name
        self.authorName = authorName
        self.language = language
        self.direction = direction
    }
}

public struct VerseTranslationModel: Identifiable, Hashable, Sendable {
    public var id: String { "\(editionId):\(verseKey.keyString)" }
    public let editionId: String
    public let editionName: String
    public let language: String
    public let direction: TextDirection
    public let verseKey: VerseKey
    public let text: String
    public let footnotes: [String: String]

    public init(
        editionId: String,
        editionName: String,
        language: String,
        direction: TextDirection,
        verseKey: VerseKey,
        text: String,
        footnotes: [String: String] = [:]
    ) {
        self.editionId = editionId
        self.editionName = editionName
        self.language = language
        self.direction = direction
        self.verseKey = verseKey
        self.text = text
        self.footnotes = footnotes
    }
}

public enum TafseerSectionNodeModel: Hashable, Sendable {
    case heading(text: String)
    /// The text of a paragraph, each run with its kind (narrator, hadith, Quran quote, reference).
    case paragraph(spans: [TafseerInlineSpanModel])
    case quote(text: String)

    /// A paragraph of plain text.
    public static func paragraph(text: String) -> Self {
        .paragraph(spans: [TafseerInlineSpanModel(kind: .text, text: text)])
    }
}

public struct VerseTafseerModel: Identifiable, Hashable, Sendable {
    public var id: String { "\(editionId):\(groupVerseKey)" }
    public let editionId: String
    public let editionName: String
    public let authorName: String?
    public let language: String
    public let direction: TextDirection
    public let surahNumber: UInt16
    public let fromAyah: UInt16
    public let toAyah: UInt16
    public let groupVerseKey: String
    public let rawHtml: String
    public let plainText: String
    public let sections: [TafseerSectionNodeModel]

    public init(
        editionId: String,
        editionName: String,
        authorName: String? = nil,
        language: String,
        direction: TextDirection,
        surahNumber: UInt16,
        fromAyah: UInt16,
        toAyah: UInt16,
        groupVerseKey: String,
        rawHtml: String,
        plainText: String,
        sections: [TafseerSectionNodeModel] = []
    ) {
        self.editionId = editionId
        self.editionName = editionName
        self.authorName = authorName
        self.language = language
        self.direction = direction
        self.surahNumber = surahNumber
        self.fromAyah = fromAyah
        self.toAyah = toAyah
        self.groupVerseKey = groupVerseKey
        self.rawHtml = rawHtml
        self.plainText = plainText
        self.sections = sections
    }
}

public enum IrabEntryKindModel: String, Hashable, Sendable {
    case prefix
    case stem
    case suffix
    case implied
    case phrase
    case alt
}

public struct IrabEntryModel: Identifiable, Hashable, Sendable {
    public var id: String { "\(kind.rawValue):\(label):\(text.prefix(16))" }
    public let kind: IrabEntryKindModel
    public let label: String
    public let text: String
    public let spanFrom: String?
    public let spanTo: String?

    public init(
        kind: IrabEntryKindModel,
        label: String,
        text: String,
        spanFrom: String? = nil,
        spanTo: String? = nil
    ) {
        self.kind = kind
        self.label = label
        self.text = text
        self.spanFrom = spanFrom
        self.spanTo = spanTo
    }
}

public struct MorphFactModel: Identifiable, Hashable, Sendable {
    public var id: String { "\(label):\(value)" }
    public let label: String
    public let value: String

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

public struct IrabWordModel: Identifiable, Hashable, Sendable {
    public var id: String { "\(verseKey.keyString):\(position)" }
    public let verseKey: VerseKey
    public let position: UInt16
    public let entries: [IrabEntryModel]
    public let agreed: Bool
    public let morph: [MorphFactModel]

    public init(
        verseKey: VerseKey,
        position: UInt16,
        entries: [IrabEntryModel],
        agreed: Bool,
        morph: [MorphFactModel]
    ) {
        self.verseKey = verseKey
        self.position = position
        self.entries = entries
        self.agreed = agreed
        self.morph = morph
    }
}

public struct IrabPassageModel: Identifiable, Hashable, Sendable {
    public let id: UInt32
    public let bookId: UInt32
    public let bookNameAr: String
    public let authorAr: String
    public let part: String?
    public let page: String?
    public let text: String

    public init(
        id: UInt32,
        bookId: UInt32,
        bookNameAr: String,
        authorAr: String,
        part: String? = nil,
        page: String? = nil,
        text: String
    ) {
        self.id = id
        self.bookId = bookId
        self.bookNameAr = bookNameAr
        self.authorAr = authorAr
        self.part = part
        self.page = page
        self.text = text
    }
}

public struct GharibEntryModel: Identifiable, Hashable, Sendable {
    public var id: String { "\(sourceId):\(ord)" }
    public let verseKey: VerseKey
    public let sourceId: UInt32
    public let ord: UInt32
    public let wordFrom: UInt16?
    public let wordTo: UInt16?
    public let tier: UInt8
    public let headword: String
    public let gloss: String
    public let note: String
    public let part: String
    public let page: String

    public init(
        verseKey: VerseKey,
        sourceId: UInt32,
        ord: UInt32,
        wordFrom: UInt16? = nil,
        wordTo: UInt16? = nil,
        tier: UInt8 = 1,
        headword: String,
        gloss: String,
        note: String = "",
        part: String = "",
        page: String = ""
    ) {
        self.verseKey = verseKey
        self.sourceId = sourceId
        self.ord = ord
        self.wordFrom = wordFrom
        self.wordTo = wordTo
        self.tier = tier
        self.headword = headword
        self.gloss = gloss
        self.note = note
        self.part = part
        self.page = page
    }
}

public struct WordStudySourceModel: Identifiable, Hashable, Sendable {
    public let id: UInt32
    public let ord: UInt32
    public let nameAr: String
    public let nameEn: String
    public let authorAr: String
    public let authorEn: String
    /// The publisher the data came through, which the citation names.
    public let viaAr: String
    public let viaEn: String

    public init(
        id: UInt32,
        ord: UInt32 = 0,
        nameAr: String,
        nameEn: String,
        authorAr: String,
        authorEn: String,
        viaAr: String = "",
        viaEn: String = ""
    ) {
        self.id = id
        self.ord = ord
        self.nameAr = nameAr
        self.nameEn = nameEn
        self.authorAr = authorAr
        self.authorEn = authorEn
        self.viaAr = viaAr
        self.viaEn = viaEn
    }
}

public struct WordStudyBundleModel: Hashable, Sendable {
    public let verseKey: VerseKey
    public let irabWords: [IrabWordModel]
    public let irabPassages: [IrabPassageModel]
    public let gharibEntries: [GharibEntryModel]
    public let rasmNotes: [RasmNoteModel]
    public let sources: [WordStudySourceModel]

    public init(
        verseKey: VerseKey,
        irabWords: [IrabWordModel] = [],
        irabPassages: [IrabPassageModel] = [],
        gharibEntries: [GharibEntryModel] = [],
        rasmNotes: [RasmNoteModel] = [],
        sources: [WordStudySourceModel] = []
    ) {
        self.verseKey = verseKey
        self.irabWords = irabWords
        self.irabPassages = irabPassages
        self.gharibEntries = gharibEntries
        self.rasmNotes = rasmNotes
        self.sources = sources
    }

    public init(
        verseKey: VerseKey,
        words: [IrabWordModel],
        irabText: String?,
        grammarNotes: [String]
    ) {
        _ = irabText
        _ = grammarNotes
        self.verseKey = verseKey
        self.irabWords = words
        self.irabPassages = []
        self.gharibEntries = []
        self.rasmNotes = []
        self.sources = []
    }
}

public struct WordRangeModel: Hashable, Sendable {
    public let fromWord: UInt16
    public let toWord: UInt16

    public init(fromWord: UInt16, toWord: UInt16) {
        self.fromWord = fromWord
        self.toWord = toWord
    }
}

public struct SimilarVerseMatchModel: Identifiable, Hashable, Sendable {
    public var id: String { matchedVerseKey.keyString }
    public let matchedVerseKey: VerseKey
    public let matchedWordsCount: UInt16
    public let coverage: UInt16
    public let score: UInt16
    public let wordRanges: [WordRangeModel]

    public init(
        matchedVerseKey: VerseKey,
        matchedWordsCount: UInt16,
        coverage: UInt16,
        score: UInt16,
        wordRanges: [WordRangeModel] = []
    ) {
        self.matchedVerseKey = matchedVerseKey
        self.matchedWordsCount = matchedWordsCount
        self.coverage = coverage
        self.score = score
        self.wordRanges = wordRanges
    }
}

public struct SimilarVerseGroupModel: Identifiable, Hashable, Sendable {
    public var id: String { "\(sourceVerseKey.keyString):\(phraseId ?? 0):\(sourceFrom ?? 0)-\(sourceTo ?? 0)" }
    public let sourceVerseKey: VerseKey
    public let phraseId: UInt32?
    public let sourceFrom: UInt16?
    public let sourceTo: UInt16?
    public let surahsCount: UInt16
    public let ayahsCount: UInt16
    public let matches: [SimilarVerseMatchModel]

    public init(
        sourceVerseKey: VerseKey,
        phraseId: UInt32? = nil,
        sourceFrom: UInt16? = nil,
        sourceTo: UInt16? = nil,
        surahsCount: UInt16,
        ayahsCount: UInt16,
        matches: [SimilarVerseMatchModel]
    ) {
        self.sourceVerseKey = sourceVerseKey
        self.phraseId = phraseId
        self.sourceFrom = sourceFrom
        self.sourceTo = sourceTo
        self.surahsCount = surahsCount
        self.ayahsCount = ayahsCount
        self.matches = matches
    }
}

public struct AyahThemeInfo: Hashable, Sendable {
    public let verseKey: VerseKey
    public let themeTitle: String
    public let summary: String
    public let surahId: UInt16
    public let ayahFrom: UInt16
    public let ayahTo: UInt16
    public let tags: [String]
    public let relatedVerses: [VerseKey]

    public var passageRangeLabel: String { "\(surahId):\(ayahFrom) – \(surahId):\(ayahTo)" }
    public var verseCount: Int { max(1, Int(ayahTo) - Int(ayahFrom) + 1) }

    public init(
        verseKey: VerseKey,
        themeTitle: String,
        summary: String,
        surahId: UInt16,
        ayahFrom: UInt16,
        ayahTo: UInt16,
        tags: [String],
        relatedVerses: [VerseKey]
    ) {
        self.verseKey = verseKey
        self.themeTitle = themeTitle
        self.summary = summary
        self.surahId = surahId
        self.ayahFrom = ayahFrom
        self.ayahTo = ayahTo
        self.tags = tags
        self.relatedVerses = relatedVerses
    }
}

// MARK: - Word Study Internal Tabs & Root Search Navigation (`origin/develop` WordStudyContent.tsx)

/// The two internal tabs inside `WordStudyContent`:
/// - `.words`: interactive WBW grid + focused `WordCard` (Readings, I'rab, Morphology, Gharib, Rasm) + RTL word stepper
/// - `.books`: classical I'rab commentary books across the selected verse(s), loaded lazily on first open.
public enum WordStudyInternalTab: String, CaseIterable, Hashable, Sendable, Identifiable {
    case words = "Words"
    case books = "I'rab Books"

    public var id: String { rawValue }
    public var title: String { rawValue }

    public func localizedTitle(
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        switch self {
        case .words:
            return BayaanPlayerStudyL10n.t("sheets:wordView.tabWords", engine: engine, language: language, en: "Words", ar: "الكلمات")
        case .books:
            return BayaanPlayerStudyL10n.t("sheets:irab.tabBooks", engine: engine, language: language, en: "I'rab books", ar: "كتب الإعراب")
        }
    }
}

/// Target payload when opening Root Search from a word's Morphology root chip in Word Study.
public struct RootSearchTarget: Hashable, Sendable {
    public let root: String
    public let initialLemma: String?
    public let returnVerseKey: VerseKey
    public let returnWordPosition: UInt16?

    public init(
        root: String,
        initialLemma: String? = nil,
        returnVerseKey: VerseKey,
        returnWordPosition: UInt16? = nil
    ) {
        self.root = root
        self.initialLemma = initialLemma
        self.returnVerseKey = returnVerseKey
        self.returnWordPosition = returnWordPosition
    }
}
