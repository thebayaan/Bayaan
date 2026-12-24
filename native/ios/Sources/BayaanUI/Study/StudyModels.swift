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

public enum RasmKindModel: String, Hashable, Sendable {
    case hadhf
    case ziyada
    case badal
    case hamz
    case wasl
    case fasl

    public var displayLabel: String {
        switch self {
        case .hadhf: return "حذف · Omission (Hadhf)"
        case .ziyada: return "زيادة · Addition (Ziyada)"
        case .badal: return "بدل · Substitution (Badal)"
        case .hamz: return "همز · Hamza Spelling"
        case .wasl: return "وصل · Joined (Wasl)"
        case .fasl: return "فصل · Separated (Fasl)"
        }
    }

    public func localizedLabel(
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        switch self {
        case .hadhf:
            return BayaanPlayerStudyL10n.t("sheets:wordStudy.rasm.kind.hadhf", engine: engine, language: language, en: "Omitted (ḥadhf)", ar: "الحذف")
        case .ziyada:
            return BayaanPlayerStudyL10n.t("sheets:wordStudy.rasm.kind.ziyada", engine: engine, language: language, en: "Added (ziyādah)", ar: "الزيادة")
        case .badal:
            return BayaanPlayerStudyL10n.t("sheets:wordStudy.rasm.kind.badal", engine: engine, language: language, en: "Substituted (badal)", ar: "البدل")
        case .hamz:
            return BayaanPlayerStudyL10n.t("sheets:wordStudy.rasm.kind.hamz", engine: engine, language: language, en: "Hamza (hamz)", ar: "الهمز")
        case .wasl:
            return BayaanPlayerStudyL10n.t("sheets:wordStudy.rasm.kind.wasl", engine: engine, language: language, en: "Joined (waṣl)", ar: "الوصل")
        case .fasl:
            return BayaanPlayerStudyL10n.t("sheets:wordStudy.rasm.kind.fasl", engine: engine, language: language, en: "Separated (faṣl)", ar: "الفصل")
        }
    }
}

public enum RasmBasisModel: String, CaseIterable, Hashable, Sendable {
    case sign
    case rule
    case reviewed
    case unconfirmed

    public var isShown: Bool {
        self == .sign || self == .rule || self == .reviewed
    }
}

public struct RasmNoteModel: Identifiable, Hashable, Sendable {
    public var id: String { "\(verseKey.keyString):\(wordFrom)-\(wordTo):\(kind.rawValue)" }
    public let verseKey: VerseKey
    public let wordFrom: UInt16
    public let wordTo: UInt16
    public let imlaei: String
    public let kind: RasmKindModel
    public let standard: String
    public let mushaf: String
    public let markFrom: UInt32?
    public let markTo: UInt32?
    public let basis: RasmBasisModel
    public let reviewed: Bool

    public init(
        verseKey: VerseKey,
        wordFrom: UInt16,
        wordTo: UInt16,
        imlaei: String,
        kind: RasmKindModel,
        standard: String,
        mushaf: String,
        markFrom: UInt32? = nil,
        markTo: UInt32? = nil,
        basis: RasmBasisModel = .reviewed,
        reviewed: Bool = true
    ) {
        self.verseKey = verseKey
        self.wordFrom = wordFrom
        self.wordTo = wordTo
        self.imlaei = imlaei
        self.kind = kind
        self.standard = standard
        self.mushaf = mushaf
        self.markFrom = markFrom
        self.markTo = markTo
        self.basis = basis
        self.reviewed = reviewed
    }

    public var explanation: String {
        switch kind {
        case .hadhf: return "Omitted letter in Uthmani script compared to standard spelling «\(standard)»."
        case .ziyada: return "Additional orthographic letter retained in Uthmani Mushaf «\(mushaf)»."
        case .badal: return "Letter substituted between standard «\(standard)» and Mushaf «\(mushaf)»."
        case .hamz: return "Classical Hamza seat orthography in «\(mushaf)» vs «\(standard)»."
        case .wasl: return "Two words written joined together in Uthmani Mushaf script."
        case .fasl: return "Words written separated in Uthmani Mushaf script."
        }
    }

    public func localizedExplanation(
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        switch kind {
        case .hadhf:
            let letter = standard.isEmpty ? imlaei : standard
            return BayaanPlayerStudyL10n.tWith(
                "sheets:wordStudy.rasm.note.hadhf",
                params: [TranslationParam(key: "letter", value: letter)],
                engine: engine,
                language: language,
                en: "{{letter}} is not written in the mushaf.",
                ar: "حُذفت {{letter}} في رسم المصحف."
            )
        case .ziyada:
            return BayaanPlayerStudyL10n.tWith(
                "sheets:wordStudy.rasm.note.ziyada",
                params: [TranslationParam(key: "letter", value: mushaf)],
                engine: engine,
                language: language,
                en: "The mushaf writes an extra {{letter}}.",
                ar: "زِيدت {{letter}} في رسم المصحف."
            )
        case .badal:
            let std = standard.isEmpty ? imlaei : standard
            return BayaanPlayerStudyL10n.tWith(
                "sheets:wordStudy.rasm.note.badal",
                params: [
                    TranslationParam(key: "standard", value: std),
                    TranslationParam(key: "mushaf", value: mushaf),
                ],
                engine: engine,
                language: language,
                en: "{{standard}} is written as {{mushaf}} in the mushaf.",
                ar: "رُسمت {{standard}} في المصحف على صورة {{mushaf}}."
            )
        case .hamz:
            let std = standard.isEmpty ? imlaei : standard
            return BayaanPlayerStudyL10n.tWith(
                "sheets:wordStudy.rasm.note.hamz",
                params: [
                    TranslationParam(key: "mushaf", value: mushaf),
                    TranslationParam(key: "standard", value: std),
                ],
                engine: engine,
                language: language,
                en: "The hamza is written {{mushaf}} in the mushaf and {{standard}} in the standard spelling.",
                ar: "رُسمت الهمزة في المصحف {{mushaf}}، وفي الإملاء {{standard}}."
            )
        case .wasl:
            return BayaanPlayerStudyL10n.t(
                "sheets:wordStudy.rasm.note.wasl",
                engine: engine,
                language: language,
                en: "Written as one word in the mushaf; the standard spelling separates it.",
                ar: "كُتبت في المصحف كلمةً واحدة، وتُفصل في الإملاء."
            )
        case .fasl:
            return BayaanPlayerStudyL10n.t(
                "sheets:wordStudy.rasm.note.fasl",
                engine: engine,
                language: language,
                en: "Written apart in the mushaf; the standard spelling joins the words.",
                ar: "كُتبت في المصحف مفصولة، وتُوصل في الإملاء."
            )
        }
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

// MARK: - Clipboard & Tafseer Text Formatting

public enum CopyFormatPreset: String, CaseIterable, Sendable, Identifiable {
    case arabicOnly = "Arabic Only"
    case translationOnly = "Translation Only"
    case bothWithCitation = "Arabic + Translation + Citation"

    public var id: String { rawValue }
    public var label: String { rawValue }

    public func localizedLabel(
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        switch self {
        case .arabicOnly:
            return BayaanPlayerStudyL10n.t("sheets:copy.arabic", engine: engine, language: language, en: "Arabic", ar: "النص العربي")
        case .translationOnly:
            return BayaanPlayerStudyL10n.t("common:terms.translation", engine: engine, language: language, en: "Translation", ar: "الترجمة")
        case .bothWithCitation:
            if language == .ar {
                let ar = BayaanPlayerStudyL10n.t("sheets:copy.arabic", engine: engine, language: .ar, en: "Arabic", ar: "النص العربي")
                let tr = BayaanPlayerStudyL10n.t("common:terms.translation", engine: engine, language: .ar, en: "Translation", ar: "الترجمة")
                let ref = BayaanPlayerStudyL10n.t("sheets:copy.verseReference", engine: engine, language: .ar, en: "Verse Reference", ar: "مرجع الآية")
                return "\(ar) + \(tr) + \(ref)"
            }
            return label
        }
    }
}

/// The words of one Hafs verse on the Word by Word screen of a verse that spans several.
struct WordByWordPart: Identifiable, Sendable {
    var id: VerseKey { verseKey }
    let verseKey: VerseKey
    let words: [WbwWord]
    let wordStudy: WordStudyBundleModel?
}

/// Aggregates Hafs-aligned parallel translations across multi-verse drag selections (`2:1–3`)
/// and merged non-Hafs verse units (e.g. Warsh `2:1` = Hafs `2:1` + `2:2`), deduplicating
/// constituent Hafs keys in reading order and joining non-empty edition texts with `separator`.
public enum VerseTranslationAggregator {
    public static func aggregate(
        verseKeys: [VerseKey],
        editionIds: [String],
        separator: String = " ",
        fetch: (_ verseKey: VerseKey, _ editionIds: [String]) -> [VerseTranslationModel]
    ) -> [VerseTranslationModel] {
        var uniqueKeys: [VerseKey] = []
        var seenKeys: Set<VerseKey> = []
        for vk in verseKeys where seenKeys.insert(vk).inserted {
            uniqueKeys.append(vk)
        }
        guard let firstKey = uniqueKeys.first else { return [] }
        if uniqueKeys.count == 1 {
            return fetch(firstKey, editionIds)
        }

        let perVerseResults: [[VerseTranslationModel]] = uniqueKeys.map { vk in
            fetch(vk, editionIds)
        }

        var orderedEditionIds: [String] = []
        var seenEditions: Set<String> = []
        for id in editionIds where seenEditions.insert(id).inserted {
            orderedEditionIds.append(id)
        }
        for list in perVerseResults {
            for item in list where seenEditions.insert(item.editionId).inserted {
                orderedEditionIds.append(item.editionId)
            }
        }

        var aggregated: [VerseTranslationModel] = []
        aggregated.reserveCapacity(orderedEditionIds.count)

        for editionId in orderedEditionIds {
            var template: VerseTranslationModel?
            var joinedParts: [String] = []
            var mergedFootnotes: [String: String] = [:]

            for (idx, list) in perVerseResults.enumerated() {
                guard let match = list.first(where: { $0.editionId == editionId }) else { continue }
                if template == nil { template = match }
                let trimmed = match.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    joinedParts.append(trimmed)
                }
                for (fnKey, fnVal) in match.footnotes {
                    if mergedFootnotes[fnKey] == nil {
                        mergedFootnotes[fnKey] = fnVal
                    } else {
                        mergedFootnotes["\(uniqueKeys[idx].keyString):\(fnKey)"] = fnVal
                    }
                }
            }

            if let meta = template {
                aggregated.append(
                    VerseTranslationModel(
                        editionId: meta.editionId,
                        editionName: meta.editionName,
                        language: meta.language,
                        direction: meta.direction,
                        verseKey: firstKey,
                        text: joinedParts.joined(separator: separator),
                        footnotes: mergedFootnotes
                    )
                )
            }
        }
        return aggregated
    }
}

/// The parts of the text that Copy puts on the clipboard (`rewayahVerseText.ts`, `joinVerseTexts`;
/// `rewayahVerseSelection.ts`, `joinTranslationParts`).
enum VerseCopyText {
    /// A verse that ends with its number gets a line of its own. A Hafs verse without one is the first
    /// part of a longer verse of the rewayah, so the text runs on.
    static func joined(_ verseTexts: [String]) -> String {
        verseTexts.reduce(into: "") { out, text in
            guard !text.isEmpty else { return }
            if let last = out.unicodeScalars.last {
                out += (0x0660...0x0669).contains(last.value) ? "\n" : " "
            }
            out += text
        }
    }

    /// One translation per line, each with the note about its Hafs verse on the line after it. A missing
    /// translation is left out, and its note with it.
    static func translation(
        of keys: [VerseKey],
        text: (VerseKey) -> String,
        note: (VerseKey) -> String?
    ) -> String {
        var seen = Set<VerseKey>()
        var lines: [String] = []
        for key in keys where seen.insert(key).inserted {
            let line = text(key)
            guard !line.isEmpty else { continue }
            lines.append(line)
            if let note = note(key) {
                lines.append(note)
            }
        }
        return lines.joined(separator: "\n")
    }
}

public enum VerseClipboardFormatter {
    public static func format(
        verseKey: VerseKey,
        arabicText: String,
        translationText: String?,
        transliterationText: String? = nil,
        includeArabic: Bool = true,
        includeTransliteration: Bool = false,
        includeTranslation: Bool = true,
        includeCitation: Bool = true,
        rewayah: RewayahId = .hafs,
        rangeLabel: String? = nil,
        language: LanguageCode = .en,
        engine: (any BayaanEngineProtocol)? = nil
    ) -> String {
        var parts: [String] = []
        let trimmedArabic = arabicText.trimmingCharacters(in: .whitespacesAndNewlines)
        if includeArabic && !trimmedArabic.isEmpty {
            parts.append(trimmedArabic)
        }
        if includeTransliteration, let translit = transliterationText {
            let cleaned = stripHtmlTags(translit)
            if !cleaned.isEmpty { parts.append(cleaned) }
        }
        if includeTranslation, let trans = translationText {
            let cleaned = stripHtmlTags(trans)
            if !cleaned.isEmpty { parts.append(cleaned) }
        }
        if includeCitation {
            // "Quran 2:1 · Warsh" (`formatQuranCitation`), in the numbering of the copied rewayah.
            let trimmedRange = rangeLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawRef = (trimmedRange?.isEmpty == false) ? trimmedRange! : verseKey.keyString
            let citation = BayaanPlayerStudyL10n.tWith(
                "sheets:copy.quranReference",
                params: [TranslationParam(key: "ref", value: ListeningFormatting.localizeDigits(rawRef, language: language))],
                engine: engine,
                language: language,
                en: "Quran {{ref}}",
                ar: "القرآن الكريم {{ref}}"
            )
            if rewayah == .hafs {
                parts.append(citation)
            } else {
                let label = BayaanPlayerStudyL10n.shortRewayah(rewayah, engine: engine, language: language)
                parts.append("\(citation) · \(label)")
            }
        }
        return parts.joined(separator: "\n\n")
    }

    public static func formatPreset(
        _ preset: CopyFormatPreset,
        verseKey: VerseKey,
        arabicText: String,
        translationText: String?,
        rewayah: RewayahId = .hafs,
        rangeLabel: String? = nil,
        language: LanguageCode = .en,
        engine: (any BayaanEngineProtocol)? = nil
    ) -> String {
        switch preset {
        case .arabicOnly:
            return format(
                verseKey: verseKey,
                arabicText: arabicText,
                translationText: nil,
                includeArabic: true,
                includeTranslation: false,
                includeCitation: true,
                rewayah: rewayah,
                rangeLabel: rangeLabel,
                language: language,
                engine: engine
            )
        case .translationOnly:
            return format(
                verseKey: verseKey,
                arabicText: "",
                translationText: translationText,
                includeArabic: false,
                includeTranslation: true,
                includeCitation: true,
                rewayah: rewayah,
                rangeLabel: rangeLabel,
                language: language,
                engine: engine
            )
        case .bothWithCitation:
            return format(
                verseKey: verseKey,
                arabicText: arabicText,
                translationText: translationText,
                includeArabic: true,
                includeTranslation: true,
                includeCitation: true,
                rewayah: rewayah,
                rangeLabel: rangeLabel,
                language: language,
                engine: engine
            )
        }
    }

    /// A translation without its footnote markers, as copied text shows it.
    public static func plainTranslation(_ input: String) -> String {
        stripHtmlTags(
            input.replacingOccurrences(
                of: "<sup[^>]*>.*?</sup>",
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
        )
    }

    public static func stripHtmlTags(_ input: String) -> String {
        var s = input
        s = s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "</p\\s*>", with: "\n\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "&nbsp;", with: " ")
        s = s.replacingOccurrences(of: "&amp;", with: "&")
        s = s.replacingOccurrences(of: "&quot;", with: "\"")
        s = s.replacingOccurrences(of: "&#39;", with: "'")
        s = s.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum TafseerTextBlock: Hashable, Sendable {
    case heading(String)
    case paragraph(String)
    case quranQuote(String)
}

public enum TafseerTextFormatter {
    public static func parseBlocks(_ rawText: String) -> [TafseerTextBlock] {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var normalized = trimmed
        if let headingRegex = try? NSRegularExpression(
            pattern: "<h[1-6][^>]*>(.*?)</h[1-6]>",
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) {
            let range = NSRange(normalized.startIndex..., in: normalized)
            var out = normalized
            for match in headingRegex.matches(in: normalized, range: range).reversed() {
                if let full = Range(match.range, in: out),
                   let inner = Range(match.range(at: 1), in: out) {
                    let clean = VerseClipboardFormatter.stripHtmlTags(String(out[inner]))
                    out.replaceSubrange(full, with: "\n##HEADING##\(clean)\n")
                }
            }
            normalized = out
        }

        if let quoteRegex = try? NSRegularExpression(
            pattern: "<(?:blockquote|q)[^>]*>(.*?)</(?:blockquote|q)>",
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) {
            let range = NSRange(normalized.startIndex..., in: normalized)
            var out = normalized
            for match in quoteRegex.matches(in: normalized, range: range).reversed() {
                if let full = Range(match.range, in: out),
                   let inner = Range(match.range(at: 1), in: out) {
                    let clean = VerseClipboardFormatter.stripHtmlTags(String(out[inner]))
                    out.replaceSubrange(full, with: "\n##QUOTE##\(clean)\n")
                }
            }
            normalized = out
        }

        let cleaned = VerseClipboardFormatter.stripHtmlTags(normalized)
        return cleaned
            .components(separatedBy: CharacterSet.newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { line in
                if line.hasPrefix("##HEADING##") {
                    return .heading(String(line.dropFirst("##HEADING##".count)).trimmingCharacters(in: .whitespaces))
                } else if line.hasPrefix("##QUOTE##") {
                    return .quranQuote(String(line.dropFirst("##QUOTE##".count)).trimmingCharacters(in: .whitespaces))
                } else {
                    return .paragraph(line)
                }
            }
    }
}

public enum MutashabihatDiffHelper {
    public static func normalizeArabicToken(_ token: String) -> String {
        token.unicodeScalars.filter { scalar in
            let v = scalar.value
            return !((0x064B...0x065F).contains(v) || v == 0x0670 || (0x06D6...0x06ED).contains(v) || v == 0x0640)
        }.map { scalar -> Character in
            let ch = Character(scalar)
            return ch == "\u{0671}" ? "ا" : ch
        }.reduce(into: "") { $0.append($1) }
    }

    public static func sharedNormalizedTokens(source: String, target: String) -> Set<String> {
        let a = Set(source.split(separator: " ").map { normalizeArabicToken(String($0)) }.filter { !$0.isEmpty })
        let b = Set(target.split(separator: " ").map { normalizeArabicToken(String($0)) }.filter { !$0.isEmpty })
        return a.intersection(b)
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
