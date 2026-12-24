import BayaanCoreModels
import Foundation

/// The mistakes a take had shown when leaving the app, or a sound that started, ended it.
///
/// Ending the engine's session settles the half-said last word too. No second look can answer for it
/// any more, so it is not a mistake: `beforeStop` in `services/recitation/RecitationTrackingService.ts`
/// settles only the takes that get a summary.
struct HifzShownMistakes: Sendable {
    private struct Place: Hashable, Sendable {
        let surah: UInt16
        let ayah: UInt16
        let wordInAyah: UInt16
        let isAdded: Bool
    }

    private let places: Set<Place>

    init(marks: [HifzWordMark]) {
        places = Set(marks.map {
            Place(surah: $0.surah, ayah: $0.ayah, wordInAyah: $0.word, isAdded: $0.kind == .added)
        })
    }

    func marks(_ marks: [HifzWordMark]) -> [HifzWordMark] {
        marks.filter { isShown($0.surah, $0.ayah, $0.word, isAdded: $0.kind == .added) }
    }

    /// Word updates without the ones that call a word wrong for the first time.
    func words(_ words: [HifzWordState]) -> [HifzWordState] {
        words.filter { word in
            guard word.status == .mistake || word.status == .skipped else { return true }
            return isShown(word.surah, word.ayah, word.wordInAyah, isAdded: false)
        }
    }

    func diff(_ diff: HifzStepDiffLe) -> HifzStepDiffLe {
        HifzStepDiffLe(
            wordUpdates: words(diff.wordUpdates),
            newMistakes: mistakes(diff.newMistakes),
            judgeRequests: [],
            restartedAt: diff.restartedAt,
            summary: summary(diff.summary)
        )
    }

    private func summary(_ summary: HifzSessionSummary) -> HifzSessionSummary {
        let shownAyat = Set(places.map { VerseKey(surah: $0.surah, ayah: $0.ayah) })
        return HifzSessionSummary(
            totalWords: summary.totalWords,
            attempted: summary.attempted,
            correct: summary.correct,
            wrong: summary.wrong,
            skipped: summary.skipped,
            peeks: summary.peeks,
            accuracyPercent: summary.accuracyPercent,
            progress: summary.progress,
            ayahs: summary.ayahs.filter { ayah in
                ayah.correct > 0 || ayah.peeked > 0
                    || shownAyat.contains(VerseKey(surah: ayah.surah, ayah: ayah.ayah))
            },
            mistakeLog: mistakes(summary.mistakeLog)
        )
    }

    private func mistakes(_ entries: [HifzMistakeEntry]) -> [HifzMistakeEntry] {
        entries.filter {
            $0.dismissed || isShown($0.surah, $0.ayah, $0.wordInAyah, isAdded: $0.kind == .added)
        }
    }

    private func isShown(_ surah: UInt16, _ ayah: UInt16, _ wordInAyah: UInt16, isAdded: Bool) -> Bool {
        places.contains(Place(surah: surah, ayah: ayah, wordInAyah: wordInAyah, isAdded: isAdded))
    }
}
