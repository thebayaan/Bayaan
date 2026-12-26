import BayaanCoreModels

extension MushafReaderStore {
    /// Keeps what the player cannot tell of the range going on for the next opening of the reader.
    func rememberSessionRange() {
        let state = player.mushafState
        guard state.active, let range = MushafSessionRange.range(of: state) else {
            forgetSessionRange()
            return
        }
        MushafSessionRange.kept = MushafSessionRange(
            start: range.start,
            end: range.end,
            startUnit: repeatRangeStartUnit,
            endUnit: repeatRangeEndUnit,
            verseRepeat: verseRepeatCount,
            rangeRepeat: rangeRepeatCount,
            isAbRepeat: isAbRepeatActive,
            player: player
        )
    }

    func forgetSessionRange() {
        if MushafSessionRange.kept?.player === player {
            MushafSessionRange.kept = nil
        }
    }

    /// Takes up the range of the loop still playing, which an earlier reader or the repeat studio set.
    func restoreRepeatStateFromPlayer() {
        let state = player.mushafState
        guard state.active else { return }
        let studio = player.repeatStudio
        // A studio left over from Main, after the reader took playback back, has counts of its own.
        let studioLoopsReader = studio.isActive && player.readerOwnsPlayback
            && Int(state.verseRepeatCount) == studio.verseRepeatCount
            && Int(state.rangeRepeatCount) == studio.rangeRepeatCount
        if studioLoopsReader {
            repeatRangeStart = VerseKey(surah: studio.surahNumber, ayah: studio.fromAyah)
            repeatRangeEnd = VerseKey(surah: studio.surahNumber, ayah: studio.toAyah)
            repeatRangeStartUnit = nil
            repeatRangeEndUnit = nil
            verseRepeatCount = studio.verseRepeatCount
            rangeRepeatCount = studio.rangeRepeatCount
            isAbRepeatActive = verseRepeatCount != 1 || rangeRepeatCount != 1
        } else if let range = MushafSessionRange.range(of: state) {
            let kept = MushafSessionRange.kept.flatMap { $0.player === player && $0.describes(state) ? $0 : nil }
            repeatRangeStart = range.start
            repeatRangeEnd = range.end
            repeatRangeStartUnit = kept?.startUnit
            repeatRangeEndUnit = kept?.endUnit
            verseRepeatCount = Int(state.verseRepeatCount)
            rangeRepeatCount = Int(state.rangeRepeatCount)
            isAbRepeatActive = kept?.isAbRepeat ?? (verseRepeatCount != 1 || rangeRepeatCount != 1)
        } else {
            return
        }
        forgetRangeWhenSessionEnds()
    }
}
