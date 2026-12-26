/// The verses one tafseer passage covers (`tafseerBadge` in `verseUnitScreens.ts`).
enum TafseerPassageRange {
    /// "112:1 – 112:4", or `nil` when the passage is on a single verse: that needs no label.
    static func label(surah: UInt16, fromAyah: UInt16, toAyah: UInt16) -> String? {
        guard fromAyah != toAyah else { return nil }
        return "\(surah):\(fromAyah) – \(surah):\(toAyah)"
    }
}
