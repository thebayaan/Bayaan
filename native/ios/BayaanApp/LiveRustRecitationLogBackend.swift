import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import Foundation

// MARK: - Live Rust RecitationLog v4 Backend (`BayaanEngine` `user_db`)

/// Live production `RecitationLog` v4 adapter wrapping `UniFfiBayaanEngine.rawEngine`.
/// Supports exact `PRIMARY KEY (take_id, surah, ayah, word, added)` dismissal, takes,
/// mistakes, word results, analytics summaries, and history clearing directly in Rust `UserDb`.
public final class LiveRustRecitationLogBackend: RecitationLogDataSource, @unchecked Sendable {
    private let rustEngine: UniFfiBayaanEngine

    public init(rustEngine: UniFfiBayaanEngine) {
        self.rustEngine = rustEngine
    }

    @discardableResult
    public func logRecitationTakeV4(_ take: RecitationTakeRecordModel) throws -> Bool {
        try rustEngine.rawEngine.logRecitationTakeV4(take: Self.toFfiTakeRecord(take))
    }

    public func listRecitationTakes(limit: UInt32, offset: UInt32) throws -> [RecitationTakeSummaryModel] {
        try rustEngine.rawEngine.listRecitationTakes(limit: limit, offset: offset).map(Self.mapTakeSummary)
    }

    public func getRecitationTake(takeId: String) throws -> RecitationTakeRecordModel? {
        try rustEngine.rawEngine.getRecitationTake(takeId: takeId).map(Self.mapTakeRecord)
    }

    public func recitationTakesSince(sinceUnixMs: Int64) throws -> [RecitationTakeRecordModel] {
        try rustEngine.rawEngine.recitationTakesSince(sinceUnixMs: sinceUnixMs).map(Self.mapTakeRecord)
    }

    public func getAyahHistory(surah: UInt16, ayah: UInt16, limit: UInt32) throws -> [RecitationAyahHistoryRowModel] {
        try rustEngine.rawEngine.getAyahHistory(surah: surah, ayah: ayah, limit: limit).map { row in
            RecitationAyahHistoryRowModel(
                takeId: row.takeId,
                recitedAtMs: row.recitedAtMs,
                recited: row.recited,
                hidden: row.hidden,
                flags: row.flags,
                peeks: row.peeks,
                stalls: row.stalls
            )
        }
    }

    public func listRecitationMistakes(includeCorrected: Bool, limit: UInt32?) throws -> [RecitationWordResultModel] {
        try rustEngine.rawEngine.listRecitationMistakes(includeCorrected: includeCorrected, limit: limit)
            .map(Self.mapWordResult)
    }

    public func getWordResults(surah: UInt16, ayah: UInt16) throws -> [RecitationWordResultModel] {
        try rustEngine.rawEngine.getWordResults(surah: surah, ayah: ayah).map(Self.mapWordResult)
    }

    @discardableResult
    public func dismissRecitationWord(takeId: String, surah: UInt16, ayah: UInt16, word: UInt16, added: Bool) throws -> Bool {
        try rustEngine.rawEngine.dismissRecitationWord(
            takeId: takeId,
            surah: surah,
            ayah: ayah,
            word: word,
            added: added
        )
    }

    public func dismissRecitationFlag(_ flag: RecitationShownFlagModel) throws {
        try rustEngine.rawEngine.dismissRecitationFlag(
            flag: BayaanFFI.RecitationShownFlag(
                key: flag.key,
                kind: flag.kind,
                surah: flag.surah,
                ayah: flag.ayah,
                word: flag.word,
                totalWords: flag.totalWords
            )
        )
    }

    public func listDismissedRecitationFlags() throws -> [String] {
        try rustEngine.rawEngine.listDismissedRecitationFlags()
    }

    public func getRecitationAnalyticsSummary(sinceUnixMs: Int64?) throws -> RecitationAnalyticsSummaryModel {
        let s = try rustEngine.rawEngine.getRecitationAnalyticsSummary(sinceUnixMs: sinceUnixMs)
        return RecitationAnalyticsSummaryModel(
            totalTakes: s.totalTakes,
            followTakes: s.followTakes,
            identifyTakes: s.identifyTakes,
            practiceTakes: s.practiceTakes,
            totalDurationMs: s.totalDurationMs,
            totalAyatRecited: s.totalAyatRecited,
            uniqueAyatRecited: s.uniqueAyatRecited,
            totalWordsJudged: s.totalWordsJudged,
            correctWords: s.correctWords,
            mistakeWords: s.mistakeWords,
            correctedWords: s.correctedWords,
            dismissedWords: s.dismissedWords,
            addedWordMistakes: s.addedWordMistakes,
            accuracyPercent: s.accuracyPercent,
            totalPeeks: s.totalPeeks,
            totalStalls: s.totalStalls,
            dismissedFlagsCount: s.dismissedFlagsCount
        )
    }

    public func clearRecitationHistory() throws {
        try rustEngine.rawEngine.clearRecitationHistory()
    }

    // MARK: - Private Mappers

    private static func toFfiPurpose(_ p: RecitationPurposeKind) -> BayaanFFI.RecitationPurpose {
        switch p {
        case .follow: return .follow
        case .identify: return .identify
        case .practice: return .practice
        }
    }

    private static func mapPurpose(_ p: BayaanFFI.RecitationPurpose) -> RecitationPurposeKind {
        switch p {
        case .follow: return .follow
        case .identify: return .identify
        case .practice: return .practice
        }
    }

    private static func toFfiWordResultKind(_ k: RecitationWordResultKindModel) -> BayaanFFI.RecitationWordResultKind {
        switch k {
        case .correct: return .correct
        case .unclear: return .unclear
        case .mistake: return .mistake
        case .corrected: return .corrected
        case .dismissed: return .dismissed
        }
    }

    private static func mapWordResultKind(_ k: BayaanFFI.RecitationWordResultKind) -> RecitationWordResultKindModel {
        switch k {
        case .correct: return .correct
        case .unclear: return .unclear
        case .mistake: return .mistake
        case .corrected: return .corrected
        case .dismissed: return .dismissed
        }
    }

    private static func toFfiMistakeKind(_ k: RecitationMarkKind) -> BayaanFFI.RecitationMistakeKind {
        switch k {
        case .missed: return .missed
        case .wrong: return .wrong
        case .added: return .added
        }
    }

    private static func mapMistakeKind(_ k: BayaanFFI.RecitationMistakeKind) -> RecitationMarkKind {
        switch k {
        case .missed: return .missed
        case .wrong: return .wrong
        case .added: return .added
        }
    }

    private static func toFfiTakeRecord(_ t: RecitationTakeRecordModel) -> BayaanFFI.RecitationTakeRecord {
        BayaanFFI.RecitationTakeRecord(
            id: t.id,
            purpose: toFfiPurpose(t.purpose),
            startedAtMs: t.startedAtMs,
            endedAtMs: t.endedAtMs,
            hidden: t.hidden,
            stopReason: t.stopReason,
            expectedJson: t.expectedJson,
            ayat: t.ayat.map {
                BayaanFFI.RecitationTakeAyah(surah: $0.surah, ayah: $0.ayah, confidence: $0.confidence)
            },
            flags: t.flags.map {
                BayaanFFI.RecitationTakeFlag(
                    kind: $0.kind,
                    surah: $0.surah,
                    ayah: $0.ayah,
                    word: $0.word,
                    source: $0.source
                )
            },
            peeks: t.peeks.map {
                BayaanFFI.RecitationTakePeek(surah: $0.surah, ayah: $0.ayah, kind: $0.kind, atMs: $0.atMs)
            },
            stalls: t.stalls.map {
                BayaanFFI.RecitationTakeStall(
                    surah: $0.surah,
                    ayah: $0.ayah,
                    wordIndex: $0.wordIndex,
                    durationMs: $0.durationMs,
                    atMs: $0.atMs
                )
            },
            words: t.words.map { w in
                BayaanFFI.RecitationWordResult(
                    takeId: w.takeId,
                    surah: w.surah,
                    ayah: w.ayah,
                    word: w.word,
                    result: toFfiWordResultKind(w.result),
                    kind: w.kind.map(toFfiMistakeKind),
                    hidden: w.hidden,
                    atMs: w.atMs,
                    added: w.added
                )
            }
        )
    }

    private static func mapTakeRecord(_ t: BayaanFFI.RecitationTakeRecord) -> RecitationTakeRecordModel {
        RecitationTakeRecordModel(
            id: t.id,
            purpose: mapPurpose(t.purpose),
            startedAtMs: t.startedAtMs,
            endedAtMs: t.endedAtMs,
            hidden: t.hidden,
            stopReason: t.stopReason,
            expectedJson: t.expectedJson,
            ayat: t.ayat.map {
                RecitationTakeAyahModel(surah: $0.surah, ayah: $0.ayah, confidence: $0.confidence)
            },
            flags: t.flags.map {
                RecitationTakeFlagModel(
                    kind: $0.kind,
                    surah: $0.surah,
                    ayah: $0.ayah,
                    word: $0.word,
                    source: $0.source
                )
            },
            peeks: t.peeks.map {
                RecitationTakePeekModel(surah: $0.surah, ayah: $0.ayah, kind: $0.kind, atMs: $0.atMs)
            },
            stalls: t.stalls.map {
                RecitationTakeStallModel(
                    surah: $0.surah,
                    ayah: $0.ayah,
                    wordIndex: $0.wordIndex,
                    durationMs: $0.durationMs,
                    atMs: $0.atMs
                )
            },
            words: t.words.map(mapWordResult)
        )
    }

    private static func mapTakeSummary(_ s: BayaanFFI.RecitationTakeSummary) -> RecitationTakeSummaryModel {
        RecitationTakeSummaryModel(
            id: s.id,
            purpose: mapPurpose(s.purpose),
            startedAtMs: s.startedAtMs,
            endedAtMs: s.endedAtMs,
            hidden: s.hidden,
            ayatCount: s.ayatCount,
            flagCount: s.flagCount,
            peekCount: s.peekCount,
            stallCount: s.stallCount
        )
    }

    private static func mapWordResult(_ w: BayaanFFI.RecitationWordResult) -> RecitationWordResultModel {
        RecitationWordResultModel(
            takeId: w.takeId,
            surah: w.surah,
            ayah: w.ayah,
            word: w.word,
            result: mapWordResultKind(w.result),
            kind: w.kind.map(mapMistakeKind),
            hidden: w.hidden,
            atMs: w.atMs,
            added: w.added
        )
    }
}
