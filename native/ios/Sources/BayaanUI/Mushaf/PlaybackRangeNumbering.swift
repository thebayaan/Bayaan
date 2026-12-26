import BayaanCoreModels

/// Verse numbering of the playback range pickers (`utils/playbackRangePicker.ts`): the reader picks among
/// the verses of the mushaf on screen, in that mushaf's own numbers. While the verses of another rewayah
/// cannot be read the numbers are Hafs, and `isHafsFallback` says that they must be labelled so.
@MainActor
final class PlaybackRangeNumbering {
    private let rewayah: RewayahId
    private let loadUnits: (UInt16) -> [VerseUnitModel]
    private var unitsBySurah: [UInt16: [VerseUnitModel]] = [:]

    init(rewayah: RewayahId, loadUnits: @escaping (UInt16) -> [VerseUnitModel]) {
        self.rewayah = rewayah
        self.loadUnits = loadUnits
    }

    convenience init(rewayah: RewayahId, engine: any BayaanEngineProtocol) {
        self.init(rewayah: rewayah) { surah in
            (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
        }
    }

    private lazy var usesUnits: Bool = rewayah != .hafs && !units(of: 1).isEmpty

    var isHafsFallback: Bool { rewayah != .hafs && !usesUnits }

    /// Verses of `surah` in the picker's numbering.
    func verseCount(of surah: UInt16) -> Int {
        usesUnits ? units(of: surah).count : Int(QuranCatalog.verseCount(forSurah: surah))
    }

    /// The first verse holding words of a Hafs verse, or the next verse for the unnumbered Fatiha basmala.
    func firstVerse(holding hafs: VerseKey) -> VerseKey {
        guard usesUnits else { return hafs }
        let verses = units(of: hafs.surah)
        let holder = verses.first { Self.lastHafsVerse(of: $0).ayah >= hafs.ayah } ?? verses.last
        return holder.map(Self.key) ?? hafs
    }

    /// The last verse holding words of a Hafs verse.
    func lastVerse(holding hafs: VerseKey) -> VerseKey {
        guard usesUnits else { return hafs }
        let verses = units(of: hafs.surah)
        let holder = verses.last { Self.firstHafsVerse(of: $0).ayah <= hafs.ayah } ?? verses.first
        return holder.map(Self.key) ?? hafs
    }

    /// The Hafs verses to play for a picked range; nil when a key names no verse of this mushaf.
    func hafsRange(from start: VerseKey, to end: VerseKey) -> (start: VerseKey, end: VerseKey)? {
        guard usesUnits else { return (start, end) }
        guard let first = unit(start), let last = unit(end) else { return nil }
        return (Self.firstHafsVerse(of: first), Self.lastHafsVerse(of: last))
    }

    /// The picked verses of this mushaf, for the player; nil where the numbers are Hafs.
    func targets(from start: VerseKey, to end: VerseKey) -> (first: AudioUnitTargetModel, last: AudioUnitTargetModel)? {
        guard usesUnits,
              let first = unit(start).flatMap(AudioUnitTargetModel.init(unit:)),
              let last = unit(end).flatMap(AudioUnitTargetModel.init(unit:))
        else { return nil }
        return (first, last)
    }

    /// The number of a stored verse in this picker; nil when there is none or it is of another mushaf.
    func verse(of target: AudioUnitTargetModel?) -> VerseKey? {
        guard usesUnits, let target, target.rewayah == rewayah else { return nil }
        return VerseKey(surah: target.surah, ayah: target.ayah)
    }

    private func units(of surah: UInt16) -> [VerseUnitModel] {
        if let cached = unitsBySurah[surah] { return cached }
        let loaded = loadUnits(surah)
        unitsBySurah[surah] = loaded
        return loaded
    }

    private func unit(_ key: VerseKey) -> VerseUnitModel? {
        units(of: key.surah).first { $0.ayah == key.ayah }
    }

    private static func key(_ unit: VerseUnitModel) -> VerseKey {
        VerseKey(surah: unit.surah, ayah: unit.ayah)
    }

    private static func firstHafsVerse(of unit: VerseUnitModel) -> VerseKey {
        unit.hafsKeys.first.flatMap { try? VerseKey.parse($0) } ?? key(unit)
    }

    private static func lastHafsVerse(of unit: VerseUnitModel) -> VerseKey {
        unit.hafsKeys.last.flatMap { try? VerseKey.parse($0) } ?? key(unit)
    }
}
