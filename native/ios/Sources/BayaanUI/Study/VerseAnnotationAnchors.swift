import BayaanCoreModels

/// Storage keys of the bookmarks, highlights and notes of one verse selection
/// (`services/verse-annotations/unitAnnotations.ts`).
///
/// Annotations are always stored under Hafs anchors: `"S:A"`, or `"S:A:W"` for a verse that is only a
/// part of a Hafs verse (Warsh 1:6 is `"1:7:1"`). A rewayah's own verse number is never a storage key.
struct VerseAnnotationAnchors: Equatable {
    /// A saved position, `"S:A"` (`word == nil`) or `"S:A:W"`.
    struct Position: Equatable {
        let verseKey: VerseKey
        let word: UInt16?

        init?(_ key: String) {
            let parts = key.split(separator: ":")
            guard parts.count == 2 || parts.count == 3,
                  let surah = UInt16(parts[0]), let ayah = UInt16(parts[1])
            else { return nil }
            if parts.count == 3 {
                guard let word = UInt16(parts[2]) else { return nil }
                self.word = word
            } else {
                word = nil
            }
            verseKey = VerseKey(surah: surah, ayah: ayah)
        }
    }

    /// What a new row stores, one key per selected verse.
    let anchors: [String]
    private let rewayah: RewayahId
    private let hafsKeys: Set<VerseKey>
    /// First word of the next, unselected verse inside a Hafs verse the selection holds.
    private let nextUnitStarts: [VerseKey: UInt16]

    /// - Parameters:
    ///   - unitKeys: the selected verses in the numbering of `rewayah`, or ready `"S:A:W"` anchors.
    ///   - hafsKeys: the Hafs verses the selection holds words of.
    ///   - units: the verses of a surah in `rewayah`; empty when they cannot be read.
    init(
        unitKeys: [String],
        hafsKeys: [VerseKey],
        rewayah: RewayahId,
        units: (UInt16) -> [VerseUnitModel]
    ) {
        self.rewayah = rewayah
        let hafsAnchors = hafsKeys.map(\.keyString)

        if unitKeys.contains(where: { Self.isSplitAnchor($0) }) {
            anchors = unitKeys
            self.hafsKeys = Set(hafsKeys + unitKeys.compactMap { Position($0)?.verseKey })
            nextUnitStarts = [:]
            return
        }
        guard rewayah != .hafs else {
            anchors = hafsAnchors.isEmpty ? unitKeys : hafsAnchors
            self.hafsKeys = Set(anchors.compactMap { Position($0)?.verseKey })
            nextUnitStarts = [:]
            return
        }

        var seenSurahs = Set<UInt16>()
        let surahs = hafsKeys.map(\.surah).filter { seenSurahs.insert($0).inserted }
        let candidates = surahs.flatMap(units)
        let holding = candidates.filter { !Set($0.hafsKeys).isDisjoint(with: hafsAnchors) }
        let named = holding.filter { unitKeys.contains($0.key) }
        let selected = named.isEmpty ? holding : named
        guard !selected.isEmpty else {
            // The rewayah's verses are not readable: the Hafs verse is right, its part is not known.
            anchors = hafsAnchors
            self.hafsKeys = Set(hafsKeys)
            nextUnitStarts = [:]
            return
        }

        anchors = selected.map(\.anchorKey)
        self.hafsKeys = Set(selected.flatMap(\.hafsKeys).compactMap { Position($0)?.verseKey })
        let selectedKeys = Set(selected.map(\.key))
        var starts: [VerseKey: UInt16] = [:]
        for unit in candidates where !selectedKeys.contains(unit.key) {
            guard let start = Position(unit.anchorKey), let word = start.word,
                  selected.contains(where: { $0.index < unit.index && $0.hafsKeys.contains(start.verseKey.keyString) })
            else { continue }
            starts[start.verseKey] = min(starts[start.verseKey] ?? word, word)
        }
        nextUnitStarts = starts
    }

    /// Whether a saved row marks the selection. A bare `"S:A"` marks every verse holding words of that
    /// Hafs verse, `"S:A:W"` the one verse holding that word, and a row of another rewayah the verses
    /// from that word on. Hafs has no verse for a part of `S:A`, so there `"S:A:W"` marks nothing: the
    /// sheet must neither show nor remove what the Hafs page does not paint.
    func isMarked(byRow key: String, savedIn savedRewayah: RewayahId) -> Bool {
        if anchors.contains(key) { return true }
        guard let position = Position(key), hafsKeys.contains(position.verseKey) else { return false }
        guard let word = position.word else { return true }
        guard rewayah != .hafs, savedRewayah != rewayah else { return false }
        return nextUnitStarts[position.verseKey].map { word < $0 } ?? true
    }

    /// Keys under which notes on the selection may be stored.
    var noteLookupKeys: [String] {
        let hafs = hafsKeys.map(\.keyString).filter { !anchors.contains($0) }
        return anchors + hafs.sorted()
    }

    static func isSplitAnchor(_ key: String) -> Bool {
        key.split(separator: ":").count == 3
    }
}
