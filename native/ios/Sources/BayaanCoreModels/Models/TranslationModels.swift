import Foundation

public enum EditionInstallStateKind: String, Hashable, Codable, Sendable {
    case bundled
    case installed
    case available
}

public struct TranslationCatalogEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { identifier }
    public let identifier: String
    public let language: String
    public let name: String
    public let englishName: String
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
        self.direction = direction
        self.installState = installState
        self.isRecommended = isRecommended
        self.verseCount = verseCount
        self.downloadedAtMs = downloadedAtMs
    }
}

public struct VerseTranslationEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(editionId):\(verseKey.keyString)" }
    public let editionId: String
    public let editionName: String
    public let language: String
    public let direction: TextDirection
    public let verseKey: VerseKey
    public let text: String
    public let rawText: String
    public let footnotes: [String: String]

    public init(
        editionId: String,
        editionName: String,
        language: String,
        direction: TextDirection,
        verseKey: VerseKey,
        text: String,
        rawText: String,
        footnotes: [String: String] = [:]
    ) {
        self.editionId = editionId
        self.editionName = editionName
        self.language = language
        self.direction = direction
        self.verseKey = verseKey
        self.text = text
        self.rawText = rawText
        self.footnotes = footnotes
    }
}

public struct TranslationSearchHitModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(editionId):\(verseKey.keyString)" }
    public let editionId: String
    public let editionName: String
    public let language: String
    public let direction: TextDirection
    public let verseKey: VerseKey
    public let text: String
    public let snippet: String

    public init(
        editionId: String,
        editionName: String,
        language: String,
        direction: TextDirection,
        verseKey: VerseKey,
        text: String,
        snippet: String
    ) {
        self.editionId = editionId
        self.editionName = editionName
        self.language = language
        self.direction = direction
        self.verseKey = verseKey
        self.text = text
        self.snippet = snippet
    }
}
