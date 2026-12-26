import Foundation

/// The repeat counts last chosen in Playback Settings (`savedVerseRepeatCount` / `savedRangeRepeatCount`,
/// `mushafPlayerStore.ts`). Only that sheet's Play writes them: the counts of the running playback differ
/// after a verse's one-off Repeat.
struct SavedRepeatCounts: Equatable {
    /// 1, 2, 3, or 0 for Loop.
    var verse: Int
    var range: Int

    static let verseKey = "ui.mushafSavedVerseRepeatCount"
    static let rangeKey = "ui.mushafSavedRangeRepeatCount"
    /// The React Native player store, as the upgrade keeps it: `{"state": {...}, "version": 1}`.
    static let upgradedStoreKey = "mushaf-player-store"

    init(verse: Int = 1, range: Int = 1) {
        self.verse = verse
        self.range = range
    }

    /// - Parameter read: the stored preference of a key.
    init(read: (String) -> String?) {
        let upgraded = read(Self.upgradedStoreKey)
            .flatMap { try? JSONDecoder().decode(UpgradedStore.self, from: Data($0.utf8)) }
        verse = Self.valid(read(Self.verseKey).flatMap { Int($0) } ?? upgraded?.state.savedVerseRepeatCount)
        range = Self.valid(read(Self.rangeKey).flatMap { Int($0) } ?? upgraded?.state.savedRangeRepeatCount)
    }

    /// - Parameter write: stores a preference.
    func save(write: (String, String) -> Void) {
        write(Self.verseKey, String(verse))
        write(Self.rangeKey, String(range))
    }

    private static func valid(_ count: Int?) -> Int {
        guard let count, (0...3).contains(count) else { return 1 }
        return count
    }

    private struct UpgradedStore: Decodable {
        struct State: Decodable {
            let savedVerseRepeatCount: Int?
            let savedRangeRepeatCount: Int?
        }

        let state: State
    }
}
