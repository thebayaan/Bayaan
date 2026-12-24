import BayaanCoreModels

/// One page of the Translation and Tafseer screens (`verseUnitScreens.ts`, `VersePagerPage`).
struct VersePagerPage: Hashable, Sendable {
    /// A Hafs verse whose words the shown rewayah divides between several of its own verses.
    struct DividedVerse: Hashable, Sendable {
        let hafsKey: VerseKey
        let unitKeys: [String]
    }

    /// The verse in the numbering of the shown rewayah.
    let label: String
    /// `nil` for a Hafs verse.
    let unit: VerseUnitModel?
    /// The Hafs verses whose translations or tafsir the page shows, in order.
    let hafsKeys: [VerseKey]
    let dividedVerses: [DividedVerse]
    let hasPrevious: Bool
    let hasNext: Bool
}

/// Pages through the verses of the shown rewayah in its own numbering, across surahs.
struct VersePager {
    /// The verses of a surah in the shown rewayah. Not read for pages of Hafs verses.
    let unitsOfSurah: (UInt16) -> [VerseUnitModel]

    func page(ofHafsVerse key: VerseKey) -> VersePagerPage {
        VersePagerPage(
            label: key.keyString,
            unit: nil,
            hafsKeys: [key],
            dividedVerses: [],
            hasPrevious: VerseStudyStore.adjacentVerseKey(current: key, delta: -1) != nil,
            hasNext: VerseStudyStore.adjacentVerseKey(current: key, delta: 1) != nil
        )
    }

    func page(of unit: VerseUnitModel) -> VersePagerPage {
        let surahUnits = unitsOfSurah(unit.surah)
        let hafsKeys = unit.hafsKeys.compactMap { VerseAnnotationAnchors.Position($0)?.verseKey }
        let divided = hafsKeys.compactMap { key -> VersePagerPage.DividedVerse? in
            let holders = surahUnits.filter { $0.hafsKeys.contains(key.keyString) }.map(\.key)
            return holders.count > 1 ? VersePagerPage.DividedVerse(hafsKey: key, unitKeys: holders) : nil
        }
        return VersePagerPage(
            label: unit.key,
            unit: unit,
            hafsKeys: hafsKeys,
            dividedVerses: divided,
            hasPrevious: neighbour(of: unit, delta: -1) != nil,
            hasNext: neighbour(of: unit, delta: 1) != nil
        )
    }

    /// The page after (`delta > 0`) or before (`delta < 0`) another one; `nil` at the ends of the Quran.
    func page(from page: VersePagerPage, delta: Int) -> VersePagerPage? {
        if let unit = page.unit {
            return neighbour(of: unit, delta: delta).map { self.page(of: $0) }
        }
        return page.hafsKeys.first
            .flatMap { VerseStudyStore.adjacentVerseKey(current: $0, delta: delta) }
            .map { self.page(ofHafsVerse: $0) }
    }

    private func neighbour(of unit: VerseUnitModel, delta: Int) -> VerseUnitModel? {
        let units = unitsOfSurah(unit.surah)
        guard delta != 0, let position = units.firstIndex(where: { $0.key == unit.key }) else { return nil }
        let target = position + delta.signum()
        if units.indices.contains(target) { return units[target] }
        if delta > 0 {
            return unit.surah < 114 ? unitsOfSurah(unit.surah + 1).first : nil
        }
        return unit.surah > 1 ? unitsOfSurah(unit.surah - 1).last : nil
    }
}
