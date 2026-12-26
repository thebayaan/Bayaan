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
    /// The ayah of the word the recogniser expects next, where the reader is. A second look that changes
    /// an earlier word's result arrives later and does not move it.
    private(set) var readerAyah: VerseKey?
    /// Whether the text was hidden when the take started (`TakeRecord.hidden` in `take.ts`).
    let startedHidden: Bool
    var isTextHidden: Bool

    init(isTextHidden: Bool = false) {
        startedHidden = isTextHidden
        self.isTextHidden = isTextHidden
    }

    /// The hide-text setting for a saved extra or dismissed word (`takeWords()` in
    /// `RecitationTrackingService.ts`): that of its judgement. Without one an extra word counts as read
    /// from the page, and any other word takes the setting of now.
    func hidden(surah: UInt16, ayah: UInt16, word: UInt16, added: Bool) -> Bool {
        entries[Key(surah: surah, ayah: ayah, word: word)]?.hidden ?? (added ? false : isTextHidden)
    }

    /// Whether the take stores the ayah as recited. A word of it was heard: one the reader left out was
    /// not. And the ayah the reader is still in counts only once its last word was judged, as
    /// `endSession` in `services/recitation/v1/engine.ts`.
    func countsAsRecited(_ ayah: HifzAyahSummary) -> Bool {
        let own = entries.filter { $0.key.surah == ayah.surah && $0.key.ayah == ayah.ayah }
        let wasHeard = ayah.correct > 0 || ayah.peeked > 0 || own.values.contains { $0.status == .mistake }
        guard wasHeard else { return false }
        guard readerAyah == VerseKey(surah: ayah.surah, ayah: ayah.ayah) else { return true }
        let lastWord = HifzWordText.mushafPosition(
            surah: ayah.surah, ayah: ayah.ayah, word: UInt16(max(ayah.words, 1) - 1)
        )
        return own.keys.contains { $0.word >= lastWord }
    }

    /// Records every judged word in `words`. A word that is waiting again keeps its last result.
    mutating func note(_ words: [HifzWordState], atMs: Int64) {
        for word in words {
            let key = Key(surah: word.surah, ayah: word.ayah, word: word.wordPosition1Based)
            switch word.status {
            case .pending:
                entries[key]?.isReopened = true
            case .current:
                entries[key]?.isReopened = true
                // A held suspect stays `.current` behind the reader; the words come in reading order.
                readerAyah = VerseKey(surah: word.surah, ayah: word.ayah)
            case .revealed, .mistake, .skipped:
                if let known = entries[key], known.status == word.status, !known.isReopened { continue }
                entries[key] = Entry(status: word.status, hidden: isTextHidden, atMs: atMs)
            }
        }
    }

    /// Takes the outcomes of the whole take that the engine gives at its end. They do not say whether
    /// the text was hidden, so a word that was recorded keeps its setting and time. A recorded word that
    /// they do not list was only shown for a moment and never judged, so it goes. Without any outcomes
    /// (mistakes are not checked, or the engine could not answer) the recorded words stay.
    mutating func settle(_ words: [HifzWordState], atMs: Int64) {
        guard !words.isEmpty else { return }
        let judged = Set(words.filter { $0.status != .pending && $0.status != .current }.map {
            Key(surah: $0.surah, ayah: $0.ayah, word: $0.wordPosition1Based)
        })
        entries = entries.filter { judged.contains($0.key) }
        for word in words where word.status != .pending && word.status != .current {
            let key = Key(surah: word.surah, ayah: word.ayah, word: word.wordPosition1Based)
            if entries[key] == nil {
                entries[key] = Entry(status: word.status, hidden: isTextHidden, atMs: atMs)
            } else {
                entries[key]?.status = word.status
                entries[key]?.isReopened = false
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

    func settle(_ words: [HifzWordState]) {
        guard !words.isEmpty else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        lock.withLock { ledger.settle(words, atMs: nowMs) }
    }

    func current() -> HifzTakeWordLedger {
        lock.withLock { ledger }
    }
}
