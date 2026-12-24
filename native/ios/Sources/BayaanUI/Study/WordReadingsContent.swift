import BayaanCoreModels
import Foundation

/// A study data source that can tell a verse whose words every rewayah reads alike from a readings
/// index that cannot be read. `getVerseReadings` answers an empty list for both.
public protocol ReadableWordReadingsSource {
    /// The readings rows of a Hafs verse by word-by-word position; `nil` when they cannot be read.
    func readableVerseReadings(verseKey: VerseKey) -> [WordReadingSlotModel]?
}

/// What the Readings section shows beside the groups of a row (`WordReadingsSection.tsx`,
/// `wordReadingsLabels.ts`).
enum WordReadings {
    /// A word that one rewayah writes over two Hafs words is read with its neighbour.
    enum Span: Equatable {
        case next
        case previous
    }

    struct VerseEnd: Equatable {
        let verse: Int
        let rewayat: [RewayahId]
    }

    struct Notes: Equatable {
        var span: Span?
        /// Rewayat that write the words of the row as fewer words than Hafs, or as more.
        var joined: [RewayahId] = []
        var apart: [RewayahId] = []
        /// Rewayat that end a verse after the word where Hafs does not, by verse number.
        var verseEnds: [VerseEnd] = []
        /// Rewayat that end no verse after the word where Hafs does, al-Fatiha's basmala aside.
        var noVerseEnd: [RewayahId] = []
        var basmalaUnnumbered: [RewayahId] = []
    }

    /// Verses whose word-by-word data writes «بعد ما» as one word over two Digital Khatt slots.
    private static let joinedWords: [VerseKey: UInt16] = [
        VerseKey(surah: 2, ayah: 181): 3,
        VerseKey(surah: 8, ayah: 6): 4,
        VerseKey(surah: 13, ayah: 37): 8,
    ]

    /// The readings rows of the verse, or `nil` when they cannot be read. A word without a row reads
    /// the same way in every rewayah.
    static func rows(loaded: [WordReadingSlotModel], source: Any?, verseKey: VerseKey) -> [WordReadingSlotModel]? {
        if !loaded.isEmpty { return loaded }
        guard let source else { return nil }
        if let readable = source as? any ReadableWordReadingsSource {
            return readable.readableVerseReadings(verseKey: verseKey)
        }
        return loaded
    }

    /// The mushaf slots of the word at a word-by-word position.
    static func mushafPositions(verseKey: VerseKey, position: UInt16) -> [UInt16] {
        guard let joined = joinedWords[verseKey], position >= joined else { return [position] }
        return position == joined ? [joined, joined + 1] : [position + 1]
    }

    /// Both words of a span have a row, with the same texts.
    static func span(of slot: WordReadingSlotModel, in rows: [WordReadingSlotModel]) -> Span? {
        guard let hafs = slot.texts.first, wordCount(hafs) > 1 else { return nil }
        func isPair(_ position: Int) -> Bool {
            rows.contains { Int($0.position) == position && $0.texts == slot.texts }
        }
        if isPair(Int(slot.position) + 1) { return .next }
        return isPair(Int(slot.position) - 1) ? .previous : nil
    }

    static func notes(of slot: WordReadingSlotModel, in rows: [WordReadingSlotModel]) -> Notes {
        var notes = Notes(span: span(of: slot, in: rows), basmalaUnnumbered: slot.unnumberedBasmalaMembers)
        let hafsWords = slot.texts.first.map(wordCount) ?? 0
        var ends: [Int: [RewayahId]] = [:]
        for member in slot.groups.flatMap(\.members) {
            guard let own = slot.memberOverrides.first(where: { $0.rewayah == member }) else { continue }
            if let words = own.wordCountOverride, hafsWords > 0 {
                if Int(words) < hafsWords { notes.joined.append(member) }
                if Int(words) > hafsWords { notes.apart.append(member) }
            }
            guard let verse = own.verseEndOverride else { continue }
            if verse > 0 {
                ends[Int(verse), default: []].append(member)
            } else if verse == 0, !slot.unnumberedBasmalaMembers.contains(member) {
                notes.noVerseEnd.append(member)
            }
        }
        notes.verseEnds = ends.keys.sorted().map { VerseEnd(verse: $0, rewayat: ends[$0] ?? []) }
        return notes
    }

    /// How the shown rewayah's mushaf writes the word, when the section does not show that spelling
    /// already (`currentOwnText`). `nil` for Hafs, whose text is its group's. `slot` is `nil` for a
    /// word without a row, which shows no text at all.
    static func currentText(
        slot: WordReadingSlotModel?,
        rows: [WordReadingSlotModel],
        verseKey: VerseKey,
        position: UInt16,
        rewayah: RewayahId,
        mushafWords: () -> [SharedPhraseText.Slot]
    ) -> String? {
        guard rewayah != .hafs else { return nil }
        var positions = mushafPositions(verseKey: verseKey, position: position)
        switch slot.flatMap({ span(of: $0, in: rows) }) {
        case .next:
            positions += positions.suffix(1).map { $0 + 1 }
        case .previous:
            positions += positions.prefix(1).filter { $0 > 1 }.map { $0 - 1 }
        case nil:
            break
        }
        let text = mushafWords()
            .filter { positions.contains($0.position) }
            .flatMap { $0.text.split(whereSeparator: \.isWhitespace) }
            // A verse number written with the word is no part of it.
            .filter { $0.unicodeScalars.first != "\u{06DD}" }
            .joined(separator: " ")
        guard !text.isEmpty else { return nil }
        guard let slot else { return text }
        guard let group = slot.groups.first(where: { $0.members.contains(rewayah) }),
              slot.memberOverrides.first(where: { $0.rewayah == rewayah })?.ownText == nil,
              text != group.text
        else { return nil }
        return text
    }

    private static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }
}
