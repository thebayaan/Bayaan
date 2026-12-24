import BayaanCoreModels

/// The range and counts of the reader's Mushaf playback. Every opening of the reader builds a new store while
/// the loop goes on in the player, so they are kept here (RN keeps them in its global `mushafPlayerStore`).
@MainActor
struct MushafSessionRange {
    let start: VerseKey
    let end: VerseKey
    let verseRepeat: Int
    let rangeRepeat: Int
    let isAbRepeat: Bool
    /// The player it plays in.
    weak var player: AnyObject?

    static var kept: MushafSessionRange?

    /// Whether `state` can still be the playback started with this range: another screen can replace it.
    func describes(_ state: MushafPlaybackSnapshotModel) -> Bool {
        guard state.active,
              state.verseRepeatCount == UInt32(verseRepeat),
              state.rangeRepeatCount == UInt32(rangeRepeat),
              (start.surah...max(start.surah, end.surah)).contains(state.currentSurah)
        else { return false }
        // Only Hafs numbering compares with the ayahs of the range.
        guard state.numberingMode == .hafs else { return true }
        let heard = (state.currentSurah, max(1, state.currentAyah))
        return (start.surah, start.ayah) <= heard && heard <= (end.surah, end.ayah)
    }
}
