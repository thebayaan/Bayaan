import BayaanCoreModels

/// What the reader knows of its playback's range beyond what the player reports: the verses of the shown
/// rewayah it was chosen as, and whether it was chosen as a repeat. Every opening of the reader builds a new
/// store while the loop goes on in the player, so they are kept here (RN keeps them in its global
/// `mushafPlayerStore`).
@MainActor
struct MushafSessionRange {
    let start: VerseKey
    let end: VerseKey
    let startUnit: AudioUnitTargetModel?
    let endUnit: AudioUnitTargetModel?
    let verseRepeat: Int
    let rangeRepeat: Int
    let isAbRepeat: Bool
    /// The player it plays in.
    weak var player: AnyObject?

    static var kept: MushafSessionRange?

    /// The Hafs range `state` plays, or `nil` when it has none.
    static func range(of state: MushafPlaybackSnapshotModel) -> (start: VerseKey, end: VerseKey)? {
        guard let startSurah = state.rangeStartSurah, let startAyah = state.rangeStartAyah,
              let endSurah = state.rangeEndSurah, let endAyah = state.rangeEndAyah
        else { return nil }
        return (VerseKey(surah: startSurah, ayah: startAyah), VerseKey(surah: endSurah, ayah: endAyah))
    }

    /// Whether `state` still plays this range: another screen can replace it.
    func describes(_ state: MushafPlaybackSnapshotModel) -> Bool {
        guard let range = Self.range(of: state) else { return false }
        return range.start == start && range.end == end
            && state.verseRepeatCount == UInt32(verseRepeat)
            && state.rangeRepeatCount == UInt32(rangeRepeat)
    }
}
