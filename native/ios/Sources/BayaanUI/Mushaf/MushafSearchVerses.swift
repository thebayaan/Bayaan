import BayaanCoreModels

/// One verse in the numbering of the rewayah on screen, and where to find it
/// (`components/mushaf/mushafSearchVerses.ts` `VerseTarget`).
struct MushafVerseTarget: Hashable, Sendable {
    /// `"S:A"` as the shown mushaf numbers it.
    let displayKey: String
    let ayah: UInt16
    let rewayah: RewayahId
    /// Hafs verse that holds the verse's first word: its page is the verse's page.
    let pageVerseKey: VerseKey
    /// Storage anchor, `"S:A"` or `"S:A:W"` in Hafs numbers.
    let anchor: String
    /// The verse's words (`MushafWord.id`); `nil` for Hafs, where `pageVerseKey` is the whole verse.
    let wordIds: ClosedRange<UInt32>?
}

/// The verses of a non-Hafs rewayah that a search surface has loaded so far.
struct SearchVerseUnits: Sendable {
    private(set) var rewayah: RewayahId = .hafs
    private var bySurah: [UInt16: [VerseUnitModel]] = [:]

    init() {}

    /// Empty while they load, when they cannot be read, and for Hafs.
    func units(forSurah surah: UInt16, rewayah: RewayahId) -> [VerseUnitModel] {
        guard rewayah != .hafs, rewayah == self.rewayah else { return [] }
        return bySurah[surah] ?? []
    }

    func missing(from request: Request) -> [UInt16] {
        guard request.rewayah == rewayah else { return request.surahs }
        return request.surahs.filter { bySurah[$0] == nil }
    }

    mutating func add(_ loaded: [UInt16: [VerseUnitModel]], rewayah: RewayahId) {
        if rewayah != self.rewayah {
            self.rewayah = rewayah
            bySurah = [:]
        }
        bySurah.merge(loaded) { _, new in new }
    }

    /// The surahs whose verses a surface needs now; none for Hafs.
    struct Request: Hashable, Sendable {
        let rewayah: RewayahId
        let surahs: [UInt16]

        init(rewayah: RewayahId, surahs: [UInt16]) {
            self.rewayah = rewayah
            self.surahs = rewayah == .hafs
                ? []
                : Set(surahs).filter { (1...114).contains($0) }.sorted()
        }
    }
}

/// Verse numbers of the mushaf search in the numbering of the rewayah on screen. "2:254" typed in a
/// Warsh mushaf is the verse that page marks 254, never Hafs 2:254.
enum MushafSearchVerses {
    /// The verse a query names in a rewayah other than Hafs ("2:254", "2-254", "البقرة ٢٥٤", a
    /// nickname), by that rewayah's own numbers; `nil` for Hafs and when the rewayah has no such verse.
    static func typedVerse(
        in query: String,
        script: MushafScript,
        rewayah: RewayahId,
        engine: any BayaanEngineProtocol
    ) -> (surah: UInt16, ayah: Int)? {
        guard rewayah != .hafs, !query.isEmpty,
              let parsed = engine.parseNavigationCommandForRewayah(
                  input: QuickJumpParser.coordinateSpelling(query),
                  script: script,
                  rewayah: rewayah
              ),
              case .navigate(.verse(_)) = parsed.command,
              let shown = parsed.rewayahVerse
        else { return nil }
        return (shown.surah, Int(shown.ayah))
    }

    /// Verse `surah`:`ayah` of the rewayah on screen; `nil` when that rewayah has no such verse, and
    /// while its verses are not ready: never a Hafs verse under the rewayah's number.
    static func queryTarget(
        surah: UInt16,
        ayah: Int,
        rewayah: RewayahId,
        units: [VerseUnitModel]
    ) -> MushafVerseTarget? {
        guard let ayah = UInt16(exactly: ayah), ayah >= 1 else { return nil }
        guard rewayah != .hafs else {
            guard ayah <= QuranCatalog.verseCount(forSurah: surah) else { return nil }
            return hafsTarget(VerseKey(surah: surah, ayah: ayah))
        }
        return units.first { $0.surah == surah && $0.ayah == ayah }.flatMap(unitTarget)
    }

    /// The verse of the rewayah on screen that holds word `position` of Hafs verse `verseKey`; `nil`
    /// while its verses are not ready, and for the Fatiha basmala where the rewayah does not number it.
    static func hitTarget(
        verseKey: VerseKey,
        position: UInt32,
        rewayah: RewayahId,
        units: [VerseUnitModel]
    ) -> MushafVerseTarget? {
        guard rewayah != .hafs else { return hafsTarget(verseKey) }
        // Verses follow each other without gaps, so the word is in the last one that starts at or before it.
        let holder = units
            .filter { $0.hafsKeys.contains(verseKey.keyString) }
            .sorted { $0.index < $1.index }
            .last { unit in
                guard let start = VerseAnnotationAnchors.Position(unit.anchorKey) else { return false }
                if start.verseKey.ayah != verseKey.ayah { return start.verseKey.ayah < verseKey.ayah }
                return UInt32(start.word ?? 1) <= max(1, position)
            }
        return holder.flatMap(unitTarget)
    }

    /// The number to show for a search hit, and the rewayah to name beside it: none in a Hafs mushaf,
    /// and Hafs itself when no verse of the rewayah on screen can be named.
    static func hitReference(
        verseKey: VerseKey,
        position: UInt32,
        rewayah: RewayahId,
        units: [VerseUnitModel]
    ) -> (key: String, rewayah: RewayahId?) {
        guard rewayah != .hafs else { return (verseKey.keyString, nil) }
        let target = hitTarget(verseKey: verseKey, position: position, rewayah: rewayah, units: units)
        return (target?.displayKey ?? verseKey.keyString, target?.rewayah ?? .hafs)
    }

    /// Number of the last verse of `surah`; `nil` while the rewayah's verses are not ready.
    static func lastAyah(ofSurah surah: UInt16, rewayah: RewayahId, units: [VerseUnitModel]) -> UInt16? {
        guard rewayah != .hafs else { return QuranCatalog.verseCount(forSurah: surah) }
        return units.filter { $0.surah == surah }.map(\.ayah).max()
    }

    private static func hafsTarget(_ verseKey: VerseKey) -> MushafVerseTarget {
        MushafVerseTarget(
            displayKey: verseKey.keyString,
            ayah: verseKey.ayah,
            rewayah: .hafs,
            pageVerseKey: verseKey,
            anchor: verseKey.keyString,
            wordIds: nil
        )
    }

    private static func unitTarget(_ unit: VerseUnitModel) -> MushafVerseTarget? {
        guard let start = VerseAnnotationAnchors.Position(unit.anchorKey) else { return nil }
        return MushafVerseTarget(
            displayKey: unit.key,
            ayah: unit.ayah,
            rewayah: unit.rewayah,
            pageVerseKey: start.verseKey,
            anchor: unit.anchorKey,
            wordIds: unit.firstWordId <= unit.lastWordId ? unit.firstWordId...unit.lastWordId : nil
        )
    }
}
