import Foundation

public enum TafseerSpanKindModel: String, Hashable, Codable, Sendable {
    case text
    case narrator
    case hadith
    case quranQuote
    case reference
}

public struct TafseerInlineSpanModel: Hashable, Codable, Sendable {
    public let kind: TafseerSpanKindModel
    public let text: String

    public init(kind: TafseerSpanKindModel, text: String) {
        self.kind = kind
        self.text = text
    }
}

public enum TafseerSectionBlockModel: Hashable, Codable, Sendable {
    case heading(level: UInt8, text: String)
    case paragraph(spans: [TafseerInlineSpanModel])
}

public struct TafseerCatalogEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { identifier }
    public let identifier: String
    public let language: String
    public let name: String
    public let englishName: String
    public let authorName: String?
    public let direction: TextDirection
    public let installState: EditionInstallStateKind
    public let isRecommended: Bool
    public let verseCount: UInt32
    public let downloadedAtMs: Int64?

    public init(
        identifier: String,
        language: String,
        name: String,
        englishName: String,
        authorName: String?,
        direction: TextDirection,
        installState: EditionInstallStateKind,
        isRecommended: Bool,
        verseCount: UInt32 = 0,
        downloadedAtMs: Int64? = nil
    ) {
        self.identifier = identifier
        self.language = language
        self.name = name
        self.englishName = englishName
        self.authorName = authorName
        self.direction = direction
        self.installState = installState
        self.isRecommended = isRecommended
        self.verseCount = verseCount
        self.downloadedAtMs = downloadedAtMs
    }
}

public struct VerseTafseerEntryModel: Hashable, Codable, Sendable, Identifiable {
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
    public let sections: [TafseerSectionBlockModel]

    public init(
        editionId: String,
        editionName: String,
        authorName: String?,
        language: String,
        direction: TextDirection,
        surahNumber: UInt16,
        fromAyah: UInt16,
        toAyah: UInt16,
        groupVerseKey: String,
        rawHtml: String,
        plainText: String,
        sections: [TafseerSectionBlockModel]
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

public struct BundledIbnKathirMetaModel: Hashable, Codable, Sendable {
    public let identifier: String
    public let name: String
    public let authorName: String
    public let language: String
    public let compactAssetPath: String
    public let compactGroupCount: UInt32
    public let compactBytes: UInt64
    public let compactSha256: String

    public init(
        identifier: String,
        name: String,
        authorName: String,
        language: String,
        compactAssetPath: String,
        compactGroupCount: UInt32,
        compactBytes: UInt64,
        compactSha256: String
    ) {
        self.identifier = identifier
        self.name = name
        self.authorName = authorName
        self.language = language
        self.compactAssetPath = compactAssetPath
        self.compactGroupCount = compactGroupCount
        self.compactBytes = compactBytes
        self.compactSha256 = compactSha256
    }
}
