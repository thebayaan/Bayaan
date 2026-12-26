import BayaanCoreModels

/// The verses one highlight layer covers (`components/mushaf/skia/verseHighlightLayers.ts`).
///
/// A Hafs page is matched by Hafs verse. The words of every other rewayah sit in the same Hafs slots, but
/// its own verses split and merge them, so there a word is matched by the word-id range of the verse.
public struct MushafVerseBand: Equatable, Sendable {
    public static let empty = MushafVerseBand(verseKeys: [])

    /// Hafs verses, on a Hafs page.
    public let verseKeys: Set<VerseKey>
    /// Verses in the numbering of the shown rewayah, on every other page.
    public let unitKeys: Set<String>
    /// Word ids of `unitKeys`, ascending. Verses never share a word.
    private let wordRanges: [ClosedRange<UInt32>]

    public init(verseKeys: Set<VerseKey>) {
        self.verseKeys = verseKeys
        unitKeys = []
        wordRanges = []
    }

    public init(units: [VerseUnitModel]) {
        verseKeys = []
        unitKeys = Set(units.map(\.key))
        wordRanges = units
            .filter { $0.firstWordId <= $0.lastWordId }
            .map { $0.firstWordId...$0.lastWordId }
            .sorted { $0.lowerBound < $1.lowerBound }
    }

    public var isEmpty: Bool { verseKeys.isEmpty && unitKeys.isEmpty }

    /// Whether the band covers a word of the page.
    public func contains(wordId: UInt32, verseKey: VerseKey) -> Bool {
        if verseKeys.contains(verseKey) { return true }
        var low = 0
        var high = wordRanges.count
        while low < high {
            let middle = (low + high) / 2
            let range = wordRanges[middle]
            if range.contains(wordId) { return true }
            if wordId < range.lowerBound {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return false
    }

    /// Whether the band covers a verse row of the reading list.
    public func contains(unitKey: String?, verseKey: VerseKey) -> Bool {
        if verseKeys.contains(verseKey) { return true }
        guard let unitKey else { return false }
        return unitKeys.contains(unitKey)
    }
}

/// The one translucent tint behind a verse. The tints replace each other: a verse shows only the highest it
/// has (`computePageHighlightLayers` in `verseHighlightLayers.ts`).
///
/// Recitation marks, ayah flags, the word highlight, the rewayah difference tint and the matched search words
/// are not verse tints: they are drawn whatever the tint is.
enum MushafVerseTint: Equatable, Sendable {
    case selected
    case playing
    case highlight(String)
    case bookmark
    case zebra

    static func top(
        selected: Bool, playing: Bool, highlight: String?, bookmarked: Bool = false, zebra: Bool = false
    ) -> MushafVerseTint? {
        if selected { return .selected }
        if playing { return .playing }
        if let highlight { return .highlight(highlight) }
        if bookmarked { return .bookmark }
        return zebra ? .zebra : nil
    }

    /// Words next to each other with the same key share one band.
    var mergeKey: String {
        switch self {
        case .selected: "selected"
        case .playing: "play"
        case .highlight(let color): "hl:\(color.lowercased())"
        case .bookmark: "bookmark"
        case .zebra: "zebra"
        }
    }
}

/// Every verse layer of a page: what is selected, recited, bookmarked and highlighted.
public struct MushafVerseBands: Equatable, Sendable {
    public var selected: MushafVerseBand
    public var playing: MushafVerseBand
    public var bookmarked: MushafVerseBand
    /// Highlight colour (key or hex) -> the verses that have it.
    public var highlighted: [String: MushafVerseBand]

    public init(
        selected: MushafVerseBand = .empty,
        playing: MushafVerseBand = .empty,
        bookmarked: MushafVerseBand = .empty,
        highlighted: [String: MushafVerseBand] = [:]
    ) {
        self.selected = selected
        self.playing = playing
        self.bookmarked = bookmarked
        self.highlighted = highlighted
    }

    /// Bands given as Hafs verses.
    init(
        activePlayingVerse: VerseKey?,
        selectedVerse: VerseKey?,
        selectedVerseKeys: Set<VerseKey>,
        highlightsByVerse: [VerseKey: VerseHighlight],
        bookmarkedVerses: Set<VerseKey>
    ) {
        selected = MushafVerseBand(verseKeys: selectedVerse.map { selectedVerseKeys.union([$0]) } ?? selectedVerseKeys)
        playing = MushafVerseBand(verseKeys: activePlayingVerse.map { [$0] } ?? [])
        bookmarked = MushafVerseBand(verseKeys: bookmarkedVerses)
        var verses: [String: Set<VerseKey>] = [:]
        for (verseKey, highlight) in highlightsByVerse where !highlight.colorHex.isEmpty {
            verses[highlight.colorHex, default: []].insert(verseKey)
        }
        highlighted = verses.mapValues { MushafVerseBand(verseKeys: $0) }
    }

    public func highlightColor(wordId: UInt32, verseKey: VerseKey) -> String? {
        highlighted.first { $0.value.contains(wordId: wordId, verseKey: verseKey) }?.key
    }

    /// The tint of one word of a mushaf page, decided per word since a rewayah can divide a Hafs verse.
    /// A flashed verse counts as selected: RN flashes a verse by selecting it (`main.tsx` `flashSelection`).
    func tint(wordId: UInt32, verseKey: VerseKey, flashed: Bool, zebra: Bool) -> MushafVerseTint? {
        MushafVerseTint.top(
            selected: flashed || selected.contains(wordId: wordId, verseKey: verseKey),
            playing: playing.contains(wordId: wordId, verseKey: verseKey),
            highlight: highlightColor(wordId: wordId, verseKey: verseKey),
            bookmarked: bookmarked.contains(wordId: wordId, verseKey: verseKey),
            zebra: zebra
        )
    }

    public func highlightColor(unitKey: String?, verseKey: VerseKey) -> String? {
        highlighted.first { $0.value.contains(unitKey: unitKey, verseKey: verseKey) }?.key
    }
}

/// Turns the selection, the recited timing entry and saved rows into bands of the shown rewayah
/// (`unitKeyedVerseLayers` and `playbackBandUnitKeys` in `verseHighlightLayers.ts`).
public struct MushafShownVerses: Sendable {
    public let rewayah: RewayahId
    private let unitsByHafsVerse: [VerseKey: [VerseUnitModel]]

    /// - Parameter units: the verses of the surahs on screen, in reading order. Not needed for Hafs. When
    ///   those of another rewayah cannot be read, its pages show no bands rather than wrong ones.
    public init(rewayah: RewayahId, units: [VerseUnitModel] = []) {
        self.rewayah = rewayah
        var byVerse: [VerseKey: [VerseUnitModel]] = [:]
        if rewayah != .hafs {
            for unit in units {
                for key in unit.hafsKeys {
                    guard let position = VerseAnnotationAnchors.Position(key) else { continue }
                    byVerse[position.verseKey, default: []].append(unit)
                }
            }
        }
        unitsByHafsVerse = byVerse
    }

    // MARK: - Selection

    /// The verses a drag covers right now.
    public func selected(_ selection: VerseUnitSelectionModel) -> MushafVerseBand {
        rewayah == .hafs
            ? MushafVerseBand(verseKeys: Set(selection.parsedHafsVerseKeys))
            : MushafVerseBand(units: selection.units)
    }

    /// The verses the open actions sheet acts on. `unitKeys` are verses of the shown rewayah or
    /// `"S:A:W"` anchors; when none of them holds a word of `hafsKeys`, every verse that does is selected.
    public func selected(unitKeys: [String], hafsKeys: [VerseKey]) -> MushafVerseBand {
        guard rewayah != .hafs else { return MushafVerseBand(verseKeys: Set(hafsKeys)) }
        let holding = units(holding: hafsKeys)
        let named = holding.filter { unitKeys.contains($0.key) || unitKeys.contains($0.anchorKey) }
        return MushafVerseBand(units: named.isEmpty ? holding : named)
    }

    // MARK: - Playback

    /// Every verse being recited. One verse of the reciter can hold several Hafs verses (Warsh 2:1 is
    /// Hafs 2:1 and 2:2), and a reciter who counts as the page does recites exactly one of its verses.
    /// - Parameters:
    ///   - verse: the first Hafs verse being recited, `nil` when idle or in the basmala before verse 1.
    ///   - entry: the timing entry of `mapping` being recited; ignored when it is not about `verse`.
    ///   - sessionVerseKeys: the Hafs verses the playback session reports, used without an entry.
    public func playing(
        _ verse: VerseKey?,
        entry: MappedAyahTimingModel?,
        mapping: SurahTimingMappingModel?,
        sessionVerseKeys: [String] = []
    ) -> MushafVerseBand {
        guard let verse else { return .empty }
        let entry = entry.flatMap { $0.surah == verse.surah && $0.primaryHafsAyah == verse.ayah ? $0 : nil }
        let recited = (entry?.hafsKeys ?? sessionVerseKeys).compactMap { VerseAnnotationAnchors.Position($0)?.verseKey }
        let hafsKeys = recited.contains(verse) ? recited : [verse]
        guard rewayah != .hafs else { return MushafVerseBand(verseKeys: Set(hafsKeys)) }

        let holding = units(holding: hafsKeys)
        if let entry, let mapping, mapping.mode == .riwayah, mapping.reciterRewayahSlug == Self.slug(of: rewayah),
           let unit = holding.first(where: { $0.key == entry.reciterVerseKey }) {
            return MushafVerseBand(units: [unit])
        }
        return MushafVerseBand(units: holding)
    }

    /// The timing entry the reader's player is on. The player's own `currentMappedAyah` lags behind it
    /// while paused.
    public static func recitedEntry(
        in state: MushafPlaybackSnapshotModel,
        mapping: SurahTimingMappingModel?
    ) -> MappedAyahTimingModel? {
        guard state.active, let mapping, mapping.surah == state.currentSurah, mapping.mode != .disabled
        else { return nil }
        return mapping.entries.first { $0.entryAyah == state.currentAyah }
    }

    // MARK: - Saved marks

    public func bookmarked(_ rows: [FlatBookmarkModel]) -> MushafVerseBand {
        band(of: Set(rows.flatMap { verses(markedBy: $0.verseKey, savedIn: $0.rewayahId) }))
    }

    /// When several rows colour one verse, the row saved for exactly that verse wins, then another row
    /// of the shown rewayah, then a Hafs row.
    public func highlighted(_ rows: [AnnotatedHighlightModel]) -> [String: MushafVerseBand] {
        var picks: [Verse: (rank: Int, row: AnnotatedHighlightModel)] = [:]
        for row in rows {
            for verse in verses(markedBy: row.verseKey, savedIn: row.rewayahId) {
                let rank = rank(of: row, for: verse)
                if let current = picks[verse], !Self.isPreferred(row, rank, over: current.row, current.rank) {
                    continue
                }
                picks[verse] = (rank, row)
            }
        }
        var verses: [String: Set<Verse>] = [:]
        for (verse, pick) in picks {
            verses[pick.row.color.rawValue, default: []].insert(verse)
        }
        return verses.mapValues { band(of: $0) }
    }

    /// A verse of the shown text.
    private enum Verse: Hashable {
        case hafs(VerseKey)
        case unit(VerseUnitModel)

        var anchorKey: String {
            switch self {
            case .hafs(let verseKey): verseKey.keyString
            case .unit(let unit): unit.anchorKey
            }
        }
    }

    private func band(of verses: Set<Verse>) -> MushafVerseBand {
        guard rewayah != .hafs else {
            return MushafVerseBand(verseKeys: Set(verses.compactMap { verse in
                if case .hafs(let verseKey) = verse { verseKey } else { nil }
            }))
        }
        return MushafVerseBand(units: verses.compactMap { verse in
            if case .unit(let unit) = verse { unit } else { nil }
        })
    }

    /// The verses a saved row marks. A bare `"S:A"` marks every verse holding words of that Hafs verse.
    /// `"S:A:W"` marks the verse holding that word, and from there on when it was saved in another rewayah.
    /// A Hafs page has no verse for `"S:A:W"`: the sheet could neither show nor remove such a mark.
    private func verses(markedBy key: String, savedIn savedRewayah: RewayahId) -> [Verse] {
        guard let position = VerseAnnotationAnchors.Position(key) else { return [] }
        guard rewayah != .hafs else {
            return position.word == nil ? [.hafs(position.verseKey)] : []
        }
        let holding = unitsByHafsVerse[position.verseKey] ?? []
        guard let word = position.word, savedRewayah != .hafs else { return holding.map(Verse.unit) }
        let index = holding.lastIndex { unit in
            guard let start = VerseAnnotationAnchors.Position(unit.anchorKey), start.verseKey == position.verseKey
            else { return true }
            return (start.word ?? 1) <= word
        }
        guard word > 0, let index else { return [] }
        return (savedRewayah == rewayah ? holding[index...index] : holding[index...]).map(Verse.unit)
    }

    private func rank(of row: AnnotatedHighlightModel, for verse: Verse) -> Int {
        if row.rewayahId == rewayah { return row.verseKey == verse.anchorKey ? 3 : 2 }
        return row.rewayahId == .hafs ? 1 : 0
    }

    private static func isPreferred(
        _ row: AnnotatedHighlightModel, _ rank: Int,
        over other: AnnotatedHighlightModel, _ otherRank: Int
    ) -> Bool {
        if rank != otherRank { return rank > otherRank }
        let order = anchorOrder(row.verseKey)
        let otherOrder = anchorOrder(other.verseKey)
        return order == otherOrder ? row.verseKey < other.verseKey : order < otherOrder
    }

    private static func anchorOrder(_ key: String) -> UInt64 {
        guard let position = VerseAnnotationAnchors.Position(key) else { return .max }
        let verse = UInt64(position.verseKey.surah) << 32 | UInt64(position.verseKey.ayah) << 16
        return verse | UInt64(position.word ?? 1)
    }

    /// The verses holding words of `hafsKeys`, each once.
    private func units(holding hafsKeys: [VerseKey]) -> [VerseUnitModel] {
        var seen = Set<String>()
        return hafsKeys.flatMap { unitsByHafsVerse[$0] ?? [] }.filter { seen.insert($0.key).inserted }
    }

    /// Slug the timing mapping names a reciter's rewayah with (Rust `RewayahId::canonical_slug`).
    private static func slug(of rewayah: RewayahId) -> String {
        switch rewayah {
        case .hafs: "hafs"
        case .warsh: "warsh"
        case .qalun: "qalun"
        case .shubah: "shubah"
        case .duri: "al-duri-abi-amr"
        case .susi: "al-susi"
        case .bazzi: "al-bazzi"
        case .qunbul: "qunbul"
        }
    }
}
