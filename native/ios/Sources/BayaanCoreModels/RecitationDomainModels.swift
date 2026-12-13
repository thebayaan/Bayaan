import Foundation

// MARK: - RecitationLog v4 Domain Models (`FFI_SPEC.md` §3.4 / `RecitationLogDatabase` v4)

/// Session purpose persisted in `RecitationLog` v4 (`takes.purpose`).
public enum RecitationPurposeKind: String, CaseIterable, Hashable, Codable, Sendable {
    case follow
    case identify
    case practice
}

/// Judgment state of a single word row in `RecitationLog` v4 (`word_results.result`).
public enum RecitationWordResultKindModel: String, CaseIterable, Hashable, Codable, Sendable {
    case correct
    case unclear
    case mistake
    case corrected
    case dismissed
}

/// Lifecycle status of a live recitation word mark (`wordMarks.ts::MarkStatus`).
public enum RecitationWordMarkStatusKind: String, CaseIterable, Hashable, Codable, Sendable {
    case suspect
    case checking
    case mistake
    case corrected
    case noted
}

/// Structural or word flag kind shown in `RecitationSummarySheet` and `RecitationPracticeSheet`
/// (`flags.ts::FlagKind`).
public enum RecitationShownFlagKind: String, CaseIterable, Hashable, Codable, Sendable {
    case skippedAyah
    case skippedWord
    case similarAyah
    case differentWord

    public var messageEnglish: String {
        switch self {
        case .skippedAyah: return "You may have skipped this ayah."
        case .skippedWord: return "A word here may have been skipped."
        case .similarAyah: return "This may have turned into a similar ayah."
        case .differentWord: return "A word here may have been different."
        }
    }
}

public struct RecitationTakeAyahModel: Hashable, Codable, Sendable {
    public let surah: UInt16
    public let ayah: UInt16
    public let confidence: Double?

    public init(surah: UInt16, ayah: UInt16, confidence: Double? = nil) {
        self.surah = surah
        self.ayah = ayah
        self.confidence = confidence
    }
}

public struct RecitationTakeFlagModel: Hashable, Codable, Sendable {
    public let kind: String
    public let surah: UInt16
    public let ayah: UInt16
    public let word: UInt16
    public let source: String

    public init(kind: String, surah: UInt16, ayah: UInt16, word: UInt16, source: String) {
        self.kind = kind
        self.surah = surah
        self.ayah = ayah
        self.word = word
        self.source = source
    }
}

public struct RecitationTakePeekModel: Hashable, Codable, Sendable {
    public let surah: UInt16
    public let ayah: UInt16
    public let kind: String
    public let atMs: Int64

    public init(surah: UInt16, ayah: UInt16, kind: String, atMs: Int64) {
        self.surah = surah
        self.ayah = ayah
        self.kind = kind
        self.atMs = atMs
    }
}

public struct RecitationTakeStallModel: Hashable, Codable, Sendable {
    public let surah: UInt16
    public let ayah: UInt16
    public let wordIndex: UInt16
    public let durationMs: UInt64
    public let atMs: Int64

    public init(surah: UInt16, ayah: UInt16, wordIndex: UInt16, durationMs: UInt64, atMs: Int64) {
        self.surah = surah
        self.ayah = ayah
        self.wordIndex = wordIndex
        self.durationMs = durationMs
        self.atMs = atMs
    }
}

/// Persisted `word_results` v4 row with exact `PRIMARY KEY (take_id, surah, ayah, word, added)`.
public struct RecitationWordResultModel: Identifiable, Hashable, Codable, Sendable {
    public var id: String { "\(takeId):\(surah):\(ayah):\(word):\(added ? 1 : 0)" }
    public let takeId: String
    public let surah: UInt16
    public let ayah: UInt16
    /// 1-based Hafs word position within the ayah.
    public let word: UInt16
    public let result: RecitationWordResultKindModel
    public let kind: RecitationMarkKind?
    public let hidden: Bool
    public let atMs: Int64
    /// Primary-key discriminator (`true` iff this row represents an `'added'` mark before `word`).
    public let added: Bool

    public init(
        takeId: String,
        surah: UInt16,
        ayah: UInt16,
        word: UInt16,
        result: RecitationWordResultKindModel,
        kind: RecitationMarkKind?,
        hidden: Bool,
        atMs: Int64,
        added: Bool
    ) {
        self.takeId = takeId
        self.surah = surah
        self.ayah = ayah
        self.word = word
        self.result = result
        self.kind = kind
        self.hidden = hidden
        self.atMs = atMs
        self.added = added
    }
}

/// Complete persisted `RecitationLog` v4 take record (events only — NEVER user audio).
public struct RecitationTakeRecordModel: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let purpose: RecitationPurposeKind
    public let startedAtMs: Int64
    public let endedAtMs: Int64
    public let hidden: Bool
    public let stopReason: String
    public let expectedJson: String?
    public let ayat: [RecitationTakeAyahModel]
    public let flags: [RecitationTakeFlagModel]
    public let peeks: [RecitationTakePeekModel]
    public let stalls: [RecitationTakeStallModel]
    public let words: [RecitationWordResultModel]

    public init(
        id: String,
        purpose: RecitationPurposeKind,
        startedAtMs: Int64,
        endedAtMs: Int64,
        hidden: Bool,
        stopReason: String,
        expectedJson: String? = nil,
        ayat: [RecitationTakeAyahModel] = [],
        flags: [RecitationTakeFlagModel] = [],
        peeks: [RecitationTakePeekModel] = [],
        stalls: [RecitationTakeStallModel] = [],
        words: [RecitationWordResultModel] = []
    ) {
        self.id = id
        self.purpose = purpose
        self.startedAtMs = startedAtMs
        self.endedAtMs = endedAtMs
        self.hidden = hidden
        self.stopReason = stopReason
        self.expectedJson = expectedJson
        self.ayat = ayat
        self.flags = flags
        self.peeks = peeks
        self.stalls = stalls
        self.words = words
    }
}

public struct RecitationTakeSummaryModel: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let purpose: RecitationPurposeKind
    public let startedAtMs: Int64
    public let endedAtMs: Int64
    public let hidden: Bool
    public let ayatCount: UInt32
    public let flagCount: UInt32
    public let peekCount: UInt32
    public let stallCount: UInt32

    public init(
        id: String,
        purpose: RecitationPurposeKind,
        startedAtMs: Int64,
        endedAtMs: Int64,
        hidden: Bool,
        ayatCount: UInt32,
        flagCount: UInt32,
        peekCount: UInt32,
        stallCount: UInt32
    ) {
        self.id = id
        self.purpose = purpose
        self.startedAtMs = startedAtMs
        self.endedAtMs = endedAtMs
        self.hidden = hidden
        self.ayatCount = ayatCount
        self.flagCount = flagCount
        self.peekCount = peekCount
        self.stallCount = stallCount
    }
}

public struct RecitationAyahHistoryRowModel: Identifiable, Hashable, Codable, Sendable {
    public var id: String { "\(takeId):\(recitedAtMs)" }
    public let takeId: String
    public let recitedAtMs: Int64
    public let recited: Bool
    public let hidden: Bool
    public let flags: UInt32
    public let peeks: UInt32
    public let stalls: UInt32

    public init(
        takeId: String,
        recitedAtMs: Int64,
        recited: Bool,
        hidden: Bool,
        flags: UInt32,
        peeks: UInt32,
        stalls: UInt32
    ) {
        self.takeId = takeId
        self.recitedAtMs = recitedAtMs
        self.recited = recited
        self.hidden = hidden
        self.flags = flags
        self.peeks = peeks
        self.stalls = stalls
    }
}

public struct RecitationShownFlagModel: Identifiable, Hashable, Codable, Sendable {
    public var id: String { key }
    public let key: String
    public let kind: String
    public let surah: UInt16
    public let ayah: UInt16
    public let word: UInt16
    public let totalWords: UInt16?

    public var parsedKind: RecitationShownFlagKind? {
        RecitationShownFlagKind(rawValue: kind)
    }

    public init(
        key: String,
        kind: String,
        surah: UInt16,
        ayah: UInt16,
        word: UInt16,
        totalWords: UInt16? = nil
    ) {
        self.key = key
        self.kind = kind
        self.surah = surah
        self.ayah = ayah
        self.word = word
        self.totalWords = totalWords
    }
}

public struct RecitationAnalyticsSummaryModel: Hashable, Codable, Sendable {
    public let totalTakes: UInt32
    public let followTakes: UInt32
    public let identifyTakes: UInt32
    public let practiceTakes: UInt32
    public let totalDurationMs: UInt64
    public let totalAyatRecited: UInt32
    public let uniqueAyatRecited: UInt32
    public let totalWordsJudged: UInt32
    public let correctWords: UInt32
    public let mistakeWords: UInt32
    public let correctedWords: UInt32
    public let dismissedWords: UInt32
    public let addedWordMistakes: UInt32
    public let accuracyPercent: Float
    public let totalPeeks: UInt32
    public let totalStalls: UInt32
    public let dismissedFlagsCount: UInt32

    public init(
        totalTakes: UInt32 = 0,
        followTakes: UInt32 = 0,
        identifyTakes: UInt32 = 0,
        practiceTakes: UInt32 = 0,
        totalDurationMs: UInt64 = 0,
        totalAyatRecited: UInt32 = 0,
        uniqueAyatRecited: UInt32 = 0,
        totalWordsJudged: UInt32 = 0,
        correctWords: UInt32 = 0,
        mistakeWords: UInt32 = 0,
        correctedWords: UInt32 = 0,
        dismissedWords: UInt32 = 0,
        addedWordMistakes: UInt32 = 0,
        accuracyPercent: Float = 0,
        totalPeeks: UInt32 = 0,
        totalStalls: UInt32 = 0,
        dismissedFlagsCount: UInt32 = 0
    ) {
        self.totalTakes = totalTakes
        self.followTakes = followTakes
        self.identifyTakes = identifyTakes
        self.practiceTakes = practiceTakes
        self.totalDurationMs = totalDurationMs
        self.totalAyatRecited = totalAyatRecited
        self.uniqueAyatRecited = uniqueAyatRecited
        self.totalWordsJudged = totalWordsJudged
        self.correctWords = correctWords
        self.mistakeWords = mistakeWords
        self.correctedWords = correctedWords
        self.dismissedWords = dismissedWords
        self.addedWordMistakes = addedWordMistakes
        self.accuracyPercent = accuracyPercent
        self.totalPeeks = totalPeeks
        self.totalStalls = totalStalls
        self.dismissedFlagsCount = dismissedFlagsCount
    }
}

/// Rust-backed `RecitationLog` v4 persistence data source (`BayaanEngine` in `bayaan-ffi`).
/// Strictly zero SQLite or `UserDefaults` persistence in Swift.
public protocol RecitationLogDataSource: AnyObject, Sendable {
    @discardableResult
    func logRecitationTakeV4(_ take: RecitationTakeRecordModel) throws -> Bool
    func listRecitationTakes(limit: UInt32, offset: UInt32) throws -> [RecitationTakeSummaryModel]
    func getRecitationTake(takeId: String) throws -> RecitationTakeRecordModel?
    func recitationTakesSince(sinceUnixMs: Int64) throws -> [RecitationTakeRecordModel]
    func getAyahHistory(surah: UInt16, ayah: UInt16, limit: UInt32) throws -> [RecitationAyahHistoryRowModel]
    func listRecitationMistakes(includeCorrected: Bool, limit: UInt32?) throws -> [RecitationWordResultModel]
    func getWordResults(surah: UInt16, ayah: UInt16) throws -> [RecitationWordResultModel]
    @discardableResult
    func dismissRecitationWord(takeId: String, surah: UInt16, ayah: UInt16, word: UInt16, added: Bool) throws -> Bool
    func dismissRecitationFlag(_ flag: RecitationShownFlagModel) throws
    func listDismissedRecitationFlags() throws -> [String]
    func getRecitationAnalyticsSummary(sinceUnixMs: Int64?) throws -> RecitationAnalyticsSummaryModel
    func clearRecitationHistory() throws
}
