import BayaanCoreModels
import Foundation

/// Whole ayat that were left out, told apart from single missed words.
///
/// As `shownV1` in `services/recitation/v1/marks.ts`: an ayah left out whole is one flag on the ayah,
/// not a mark on each of its words. The flag stays when the reader goes back and recites the ayah.
struct HifzSkippedAyat: Equatable, Sendable {
    /// The marks that remain on single words.
    let marks: [HifzWordMark]
    /// One flag per ayah left out, in mushaf order.
    let flags: [RecitationShownFlagModel]

    init(splitting marks: [HifzWordMark]) {
        var missed: [VerseKey: Set<UInt16>] = [:]
        var totals: [VerseKey: UInt16] = [:]
        for mark in marks where Self.isMissedWord(mark) {
            let verse = VerseKey(surah: mark.surah, ayah: mark.ayah)
            missed[verse, default: []].insert(mark.word)
            totals[verse] = mark.totalWords
        }
        // The one word of a one-word ayah is marked like any other missed word.
        let whole = totals.filter { verse, total in
            total > 1 && missed[verse]?.count == Int(total)
        }
        self.marks = marks.filter { mark in
            !Self.isMissedWord(mark) || whole[VerseKey(surah: mark.surah, ayah: mark.ayah)] == nil
        }
        flags = whole
            .sorted { ($0.key.surah, $0.key.ayah) < ($1.key.surah, $1.key.ayah) }
            .map { Self.flag(for: $0.key, totalWords: $0.value) }
    }

    var ayat: Set<VerseKey> {
        Set(flags.map { VerseKey(surah: $0.surah, ayah: $0.ayah) })
    }

    /// The flag with the key that a dismissal is remembered by (`flagKey` in `services/recitation/flags.ts`).
    static func flag(for verse: VerseKey, totalWords: UInt16) -> RecitationShownFlagModel {
        let kind = RecitationShownFlagKind.skippedAyah.rawValue
        return RecitationShownFlagModel(
            key: "\(kind):\(verse.surah):\(verse.ayah):0",
            kind: kind,
            surah: verse.surah,
            ayah: verse.ayah,
            word: 0,
            totalWords: totalWords
        )
    }

    /// The saved form of a shown flag (`services/recitation/flags.ts::kindOf`).
    static func takeFlag(_ flag: RecitationShownFlagModel) -> RecitationTakeFlagModel {
        RecitationTakeFlagModel(
            kind: "possible_skipped_ayah",
            surah: flag.surah,
            ayah: flag.ayah,
            word: flag.word,
            source: "ayah_order"
        )
    }

    private static func isMissedWord(_ mark: HifzWordMark) -> Bool {
        mark.kind == .missed && (mark.status == .mistake || mark.status == .corrected)
    }
}
