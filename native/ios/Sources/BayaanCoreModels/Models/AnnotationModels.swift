import Foundation

public struct Bookmark: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let verseKey: VerseKey
    public let pageNumber: UInt16?
    public let label: String?
    public let createdAtMs: Int64
    /// Stored Hafs anchor: `"S:A"`, or `"S:A:W"` on a verse of `rewayahId` that is part of Hafs `S:A`.
    public let anchor: String
    /// The rewayah it was saved in.
    public let rewayahId: RewayahId

    public init(
        id: String,
        verseKey: VerseKey,
        pageNumber: UInt16?,
        label: String?,
        createdAtMs: Int64,
        anchor: String? = nil,
        rewayahId: RewayahId = .hafs
    ) {
        self.id = id
        self.verseKey = verseKey
        self.pageNumber = pageNumber
        self.label = label
        self.createdAtMs = createdAtMs
        self.anchor = anchor ?? verseKey.keyString
        self.rewayahId = rewayahId
    }
}

public struct VerseNote: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let verseKey: VerseKey
    public let body: String
    public let tags: [String]
    public let updatedAtMs: Int64

    public init(id: String, verseKey: VerseKey, body: String, tags: [String], updatedAtMs: Int64) {
        self.id = id
        self.verseKey = verseKey
        self.body = body
        self.tags = tags
        self.updatedAtMs = updatedAtMs
    }
}

public struct VerseHighlight: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let verseKey: VerseKey
    public let colorHex: String
    public let updatedAtMs: Int64
    /// Stored Hafs anchor: `"S:A"`, or `"S:A:W"` on a verse of `rewayahId` that is part of Hafs `S:A`.
    public let anchor: String
    /// The rewayah it was saved in.
    public let rewayahId: RewayahId

    public init(
        id: String,
        verseKey: VerseKey,
        colorHex: String,
        updatedAtMs: Int64,
        anchor: String? = nil,
        rewayahId: RewayahId = .hafs
    ) {
        self.id = id
        self.verseKey = verseKey
        self.colorHex = colorHex
        self.updatedAtMs = updatedAtMs
        self.anchor = anchor ?? verseKey.keyString
        self.rewayahId = rewayahId
    }
}

public enum HighlightColorKind: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case yellow
    case green
    case blue
    case orange
    case purple

    public var id: String { rawValue }
}

/// Strictly flat bookmark anchored by Hafs `"S:A"` or `"S:A:W"` (zero folders).
public struct FlatBookmarkModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let verseKey: String
    public let surahNumber: UInt16
    public let ayahNumber: UInt16
    public let pageNumber: UInt16?
    public let label: String?
    public let rewayahId: RewayahId
    public let createdAtMs: Int64
    public let updatedAtMs: Int64

    public init(
        id: String,
        verseKey: String,
        surahNumber: UInt16,
        ayahNumber: UInt16,
        pageNumber: UInt16? = nil,
        label: String? = nil,
        rewayahId: RewayahId = .hafs,
        createdAtMs: Int64,
        updatedAtMs: Int64
    ) {
        self.id = id
        self.verseKey = verseKey
        self.surahNumber = surahNumber
        self.ayahNumber = ayahNumber
        self.pageNumber = pageNumber
        self.label = label
        self.rewayahId = rewayahId
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
    }
}

public struct MultiVerseNoteModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let verseKey: String
    public let surahNumber: UInt16
    public let ayahNumber: UInt16
    public var content: String
    public let verseKeys: [String]
    public let tags: [String]
    public let rewayahId: RewayahId
    public let createdAtMs: Int64
    public var updatedAtMs: Int64

    public init(
        id: String,
        verseKey: String,
        surahNumber: UInt16,
        ayahNumber: UInt16,
        content: String,
        verseKeys: [String] = [],
        tags: [String] = [],
        rewayahId: RewayahId = .hafs,
        createdAtMs: Int64,
        updatedAtMs: Int64
    ) {
        self.id = id
        self.verseKey = verseKey
        self.surahNumber = surahNumber
        self.ayahNumber = ayahNumber
        self.content = content
        self.verseKeys = verseKeys
        self.tags = tags
        self.rewayahId = rewayahId
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
    }
}

public struct AnnotatedHighlightModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let verseKey: String
    public let surahNumber: UInt16
    public let ayahNumber: UInt16
    public let color: HighlightColorKind
    public let pageNumber: UInt16?
    public let rewayahId: RewayahId
    public let createdAtMs: Int64
    public let updatedAtMs: Int64

    public init(
        id: String,
        verseKey: String,
        surahNumber: UInt16,
        ayahNumber: UInt16,
        color: HighlightColorKind,
        pageNumber: UInt16? = nil,
        rewayahId: RewayahId = .hafs,
        createdAtMs: Int64,
        updatedAtMs: Int64
    ) {
        self.id = id
        self.verseKey = verseKey
        self.surahNumber = surahNumber
        self.ayahNumber = ayahNumber
        self.color = color
        self.pageNumber = pageNumber
        self.rewayahId = rewayahId
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
    }
}

public struct AnnotationBatchBookmarkModel: Hashable, Codable, Sendable {
    public let verseKey: String
    public let pageNumber: UInt16?
    public let label: String?
    public let rewayahId: RewayahId

    public init(
        verseKey: String,
        pageNumber: UInt16? = nil,
        label: String? = nil,
        rewayahId: RewayahId = .hafs
    ) {
        self.verseKey = verseKey
        self.pageNumber = pageNumber
        self.label = label
        self.rewayahId = rewayahId
    }
}

public struct AnnotationBatchHighlightModel: Hashable, Codable, Sendable {
    public let verseKey: String
    public let color: HighlightColorKind
    public let pageNumber: UInt16?
    public let rewayahId: RewayahId
    public let createdAtOf: String?

    public init(
        verseKey: String,
        color: HighlightColorKind,
        pageNumber: UInt16? = nil,
        rewayahId: RewayahId = .hafs,
        createdAtOf: String? = nil
    ) {
        self.verseKey = verseKey
        self.color = color
        self.pageNumber = pageNumber
        self.rewayahId = rewayahId
        self.createdAtOf = createdAtOf
    }
}

public struct AnnotationBatchChangesModel: Hashable, Codable, Sendable {
    public var removeBookmarks: [String]
    public var addBookmarks: [AnnotationBatchBookmarkModel]
    public var removeHighlights: [String]
    public var upsertHighlights: [AnnotationBatchHighlightModel]

    public init(
        removeBookmarks: [String] = [],
        addBookmarks: [AnnotationBatchBookmarkModel] = [],
        removeHighlights: [String] = [],
        upsertHighlights: [AnnotationBatchHighlightModel] = []
    ) {
        self.removeBookmarks = removeBookmarks
        self.addBookmarks = addBookmarks
        self.removeHighlights = removeHighlights
        self.upsertHighlights = upsertHighlights
    }
}

public struct SurahAnnotationsBundleModel: Hashable, Codable, Sendable {
    public let bookmarks: [FlatBookmarkModel]
    public let notes: [MultiVerseNoteModel]
    public let highlights: [AnnotatedHighlightModel]

    public init(
        bookmarks: [FlatBookmarkModel] = [],
        notes: [MultiVerseNoteModel] = [],
        highlights: [AnnotatedHighlightModel] = []
    ) {
        self.bookmarks = bookmarks
        self.notes = notes
        self.highlights = highlights
    }
}

/// A saved verse row as the rewayah it was saved in names and writes it.
public struct SavedVerseDescription: Hashable, Sendable {
    /// Its verses in that rewayah's own numbering (`"2:5"`), in reading order. Empty when no
    /// verse of the rewayah names it.
    public let unitKeys: [String]
    /// `"2:5"`, `"2:5-7"` or `"2:286 - 3:2"`, or a Hafs reference when `unitKeys` is empty.
    public let label: String
    /// The verses' own text with their verse markers. Empty when `unitKeys` is empty.
    public let text: String

    public init(unitKeys: [String], label: String, text: String) {
        self.unitKeys = unitKeys
        self.label = label
        self.text = text
    }
}

/// Annotations marking one verse of the shown rewayah. Removing a mark from the verse takes every
/// key of its list in `AnnotationBatchChangesModel`.
public struct UnitAnnotationMarksModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { unitKey }
    /// `"S:A"` in the shown rewayah's own numbering.
    public let unitKey: String
    public let bookmarkRowKeys: [String]
    public let highlightRowKeys: [String]
    /// The colour to show.
    public let highlightColor: HighlightColorKind?
    public let noteIds: [String]

    public init(
        unitKey: String,
        bookmarkRowKeys: [String] = [],
        highlightRowKeys: [String] = [],
        highlightColor: HighlightColorKind? = nil,
        noteIds: [String] = []
    ) {
        self.unitKey = unitKey
        self.bookmarkRowKeys = bookmarkRowKeys
        self.highlightRowKeys = highlightRowKeys
        self.highlightColor = highlightColor
        self.noteIds = noteIds
    }
}
