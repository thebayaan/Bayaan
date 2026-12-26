import BayaanCoreModels
import Foundation

/// A theme's passage as the shown rewayah numbers it (`rewayahThemePassage` in `verseUnitScreens.ts`).
struct ThemePassage: Hashable, Sendable {
    let rangeLabel: String
    let verseCount: Int

    /// The verses of `units` (one surah of the rewayah) that hold words of the Hafs verses
    /// `ayahFrom...ayahTo`; `nil` when there is none.
    static func inRewayah(
        surah: UInt16,
        ayahFrom: UInt16,
        ayahTo: UInt16,
        units: [VerseUnitModel]
    ) -> ThemePassage? {
        guard ayahFrom <= ayahTo else { return nil }
        let hafsKeys = Set((ayahFrom...ayahTo).map { "\(surah):\($0)" })
        let holding = units
            .filter { unit in unit.hafsKeys.contains { hafsKeys.contains($0) } }
            .sorted { $0.index < $1.index }
        guard let first = holding.first, let last = holding.last else { return nil }
        return ThemePassage(
            rangeLabel: "\(first.surah):\(first.ayah) – \(last.surah):\(last.ayah)",
            verseCount: holding.count
        )
    }
}
