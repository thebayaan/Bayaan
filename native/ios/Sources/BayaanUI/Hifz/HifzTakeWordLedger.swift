import BayaanCoreModels
import Foundation

/// Word results of one whole follow-along take, kept across lost locks and passage changes.
///
/// `HifzUiState.words` holds only the passage that is locked now, so a saved take is built from here,
/// as `takeWords()` in `services/recitation/RecitationTrackingService.ts` builds it from `judged`.
struct HifzTakeWordLedger: Sendable {
    struct Key: Hashable, Comparable, Sendable {
        let surah: UInt16
        let ayah: UInt16
        /// 1-based word position, as in `RecitationWordResultModel.word`.
        let word: UInt16

        static func < (lhs: Key, rhs: Key) -> Bool {
            (lhs.surah, lhs.ayah, lhs.word) < (rhs.surah, rhs.ayah, rhs.word)
        }
    }

    struct Entry: Hashable, Sendable {
        var status: HifzWordStatus
        /// Whether the text was hidden when the word was judged.
        var hidden: Bool
        var atMs: Int64
        /// The reader went back before this word, so its next result is a new one.
        var isReopened = false
    }

    private(set) var entries: [Key: Entry] = [:]
    var isTextHidden: Bool

    init(isTextHidden: Bool = false) {
        self.isTextHidden = isTextHidden
    }

    /// Records every judged word in `words`. A word that is waiting again keeps its last result.
    mutating func note(_ words: [HifzWordState], atMs: Int64) {
        for word in words {
            let key = Key(surah: word.surah, ayah: word.ayah, word: word.wordPosition1Based)
            switch word.status {
            case .pending, .current:
                entries[key]?.isReopened = true
            case .revealed, .mistake, .skipped:
                if let known = entries[key], known.status == word.status, !known.isReopened { continue }
                entries[key] = Entry(status: word.status, hidden: isTextHidden, atMs: atMs)
            }
        }
    }

    /// One row per judged or marked word, in reading order. Extra-word (`.added`) marks are not included,
    /// and the missed words of `skippedAyat` are not either, because one flag stands for them.
    ///
    /// A take that does not check has no rows: the engine then reveals wrong and left-out words like
    /// correct ones.
    func wordRows(
        takeId: String,
        marks: [HifzWordMark],
        checkMistakes: Bool,
        skippedAyat: Set<VerseKey> = [],
        endedAtMs: Int64
    ) -> [RecitationWordResultModel] {
        guard checkMistakes else { return [] }
        var markByKey: [Key: HifzWordMark] = [:]
        for mark in marks where mark.kind != .added && (mark.status == .mistake || mark.status == .corrected) {
            let key = Key(surah: mark.surah, ayah: mark.ayah, word: mark.wordPosition1Based)
            if markByKey[key]?.status == .mistake { continue }
            markByKey[key] = mark
        }
        let keys = Set(entries.keys).union(markByKey.keys).sorted()
        return keys.compactMap { key in
            let entry = entries[key]
            let result: RecitationWordResultKindModel
            let kind: RecitationMarkKind?
            if let mark = markByKey[key] {
                result = mark.status == .corrected ? .corrected : .mistake
                kind = mark.kind
            } else {
                switch entry?.status {
                case .revealed:
                    result = .correct
                    kind = nil
                case .mistake:
                    result = .mistake
                    kind = .wrong
                case .skipped where !skippedAyat.contains(VerseKey(surah: key.surah, ayah: key.ayah)):
                    result = .mistake
                    kind = .missed
                default:
                    return nil
                }
            }
            return RecitationWordResultModel(
                takeId: takeId,
                surah: key.surah,
                ayah: key.ayah,
                word: key.word,
                result: result,
                kind: kind,
                hidden: entry?.hidden ?? isTextHidden,
                atMs: entry?.atMs ?? endedAtMs,
                added: false
            )
        }
    }
}

/// The running take's ledger. The pipeline and judge queues write to it straight from the engine's
/// answers, so a result is kept even when the UI update for it is dropped at the end of the take.
final class HifzTakeWordRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var ledger = HifzTakeWordLedger()

    func reset(isTextHidden: Bool) {
        lock.withLock { ledger = HifzTakeWordLedger(isTextHidden: isTextHidden) }
    }

    func setTextHidden(_ hidden: Bool) {
        lock.withLock { ledger.isTextHidden = hidden }
    }

    func note(_ words: [HifzWordState]) {
        guard !words.isEmpty else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        lock.withLock { ledger.note(words, atMs: nowMs) }
    }

    func current() -> HifzTakeWordLedger {
        lock.withLock { ledger }
    }
}
