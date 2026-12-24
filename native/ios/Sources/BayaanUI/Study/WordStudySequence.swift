import BayaanCoreModels

/// A word that Word Study steps through: its Hafs verse and word-by-word position.
struct StudyWordPosition: Hashable, Sendable {
    let verseKey: VerseKey
    let position: UInt16
}

/// Where the shown word stands among the words of every selected verse, for the stepper and its counter.
struct WordStepPosition: Equatable, Sendable {
    /// 1-based.
    let number: Int
    let total: Int

    var canPrevious: Bool { number > 1 }
    var canNext: Bool { number < total }
}

/// The words of a selection that Word Study shows (`wordStudy.ts`, `buildWordSequence`;
/// `verseUnitScreens.ts`, `selectionWordParts`).
enum WordStudySequence {
    /// The mushaf slots of a Hafs verse that the selected verses of a rewayah hold; `nil` when they hold
    /// all of it.
    ///
    /// - Parameters:
    ///   - selected: the selected verses, in reading order; empty for Hafs.
    ///   - surahUnits: every verse of the surah in the rewayah, in reading order.
    static func heldSlots(
        of key: VerseKey,
        selected: [VerseUnitModel],
        surahUnits: [VerseUnitModel]
    ) -> ClosedRange<UInt16>? {
        let holders = selected.filter { $0.hafsKeys.contains(key.keyString) }
        guard let first = holders.first, let last = holders.last else { return nil }
        let start = startWord(of: first, in: key) ?? 1
        var end = UInt16.max
        // The verse after the last selected one may start inside this Hafs verse.
        if let at = surahUnits.firstIndex(where: { $0.key == last.key }),
           surahUnits.indices.contains(at + 1),
           let next = startWord(of: surahUnits[at + 1], in: key),
           next > start
        {
            end = next - 1
        }
        return start == 1 && end == .max ? nil : start...end
    }

    /// `words` of a Hafs verse without those outside `slots`. A word that the mushaf writes over two slots
    /// goes with the first of them.
    static func words(_ words: [WbwWord], of key: VerseKey, in slots: ClosedRange<UInt16>?) -> [WbwWord] {
        guard let slots else { return words }
        return words.filter { word in
            WordReadings.mushafPositions(verseKey: key, position: word.position)
                .first
                .map(slots.contains) ?? false
        }
    }

    /// The word of `key` at which `unit` starts, when its anchor is inside that verse.
    private static func startWord(of unit: VerseUnitModel, in key: VerseKey) -> UInt16? {
        guard let anchor = VerseAnnotationAnchors.Position(unit.anchorKey), anchor.verseKey == key else {
            return nil
        }
        return anchor.word
    }
}
