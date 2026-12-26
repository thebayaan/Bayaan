import BayaanCoreModels

/// The label of a run of Hafs verses (`components/share/rewayahVerseText.ts`, `formatVerseRange`).
enum HafsVerseRange {
    /// "2:6", "2:1-2" or "2:286 - 3:1"; empty when there are no verses.
    static func label(of verseKeys: [VerseKey]) -> String {
        guard let first = verseKeys.first, let last = verseKeys.last else { return "" }
        if first == last { return first.keyString }
        if first.surah == last.surah { return "\(first.keyString)-\(last.ayah)" }
        return "\(first.keyString) - \(last.keyString)"
    }
}
