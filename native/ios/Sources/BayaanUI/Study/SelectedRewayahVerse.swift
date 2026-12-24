import BayaanCoreModels

/// One selected verse of a rewayah that counts verses differently from Hafs, in its own numbering
/// (`components/share/rewayahVerseSelection.ts`, `readUnitTexts`).
struct SelectedRewayahVerse: Hashable, Sendable {
    let unit: VerseUnitModel
    /// The verse exactly as the mushaf shows it, ending with its own marker.
    let text: String

    /// The verses the storage anchors of a selection name, in reading order.
    static func units(
        named anchors: [String],
        in unitsOfSurah: (UInt16) -> [VerseUnitModel]
    ) -> [VerseUnitModel] {
        var seenSurahs = Set<UInt16>()
        let surahs = anchors
            .compactMap { VerseAnnotationAnchors.Position($0)?.verseKey.surah }
            .filter { seenSurahs.insert($0).inserted }
        let names = Set(anchors)
        return surahs.flatMap(unitsOfSurah).filter { names.contains($0.anchorKey) }
    }

    /// Text of a verse, cut from the marked texts of the Hafs verses that hold its words. A verse of a
    /// rewayah runs from the marker before it to its own marker, so a verse that is part of a Hafs verse
    /// gets only its own words and a verse that spans several Hafs verses gets one marker.
    static func text(of unit: VerseUnitModel, markedHafsText: (VerseKey) -> String?) -> String? {
        var words: [Substring.UnicodeScalarView] = []
        for hafsKey in unit.hafsKeys {
            guard let verseKey = VerseAnnotationAnchors.Position(hafsKey)?.verseKey,
                  let hafsText = markedHafsText(verseKey)
            else { return nil }
            for word in Substring(hafsText).unicodeScalars.split(separator: " ") {
                words.append(word)
                guard let number = markerNumber(word) else { continue }
                if number == unit.ayah {
                    return words.map { String($0) }.joined(separator: " ")
                }
                words.removeAll()
            }
        }
        return nil
    }

    /// "2:253", "2:253-254" or "2:285 - 3:2" (`formatUnitRangeLabel`).
    static func rangeLabel(of units: [VerseUnitModel]) -> String? {
        guard let first = units.first, let last = units.last else { return nil }
        if first.surah != last.surah {
            return "\(first.surah):\(first.ayah) - \(last.surah):\(last.ayah)"
        }
        guard first.ayah != last.ayah else { return "\(first.surah):\(first.ayah)" }
        return "\(first.surah):\(first.ayah)-\(last.ayah)"
    }

    /// The number of a verse marker. U+06DD joins the digits after it into one `Character`, so markers
    /// are read by Unicode scalars.
    private static func markerNumber(_ word: Substring.UnicodeScalarView) -> UInt16? {
        guard word.first == "\u{06DD}", word.count > 1 else { return nil }
        var number: UInt16 = 0
        for scalar in word.dropFirst() {
            guard scalar.properties.numericType == .decimal,
                  let digit = scalar.properties.numericValue,
                  number < 1000
            else { return nil }
            number = number * 10 + UInt16(digit)
        }
        return number
    }
}
