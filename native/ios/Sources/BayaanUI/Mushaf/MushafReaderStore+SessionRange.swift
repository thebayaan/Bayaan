import BayaanCoreModels

extension MushafReaderStore {
    /// Keeps the range of the playback going on for the next opening of the reader.
    func rememberSessionRange() {
        guard player.mushafState.active, let start = repeatRangeStart, let end = repeatRangeEnd else {
            forgetSessionRange()
            return
        }
        MushafSessionRange.kept = MushafSessionRange(
            start: start,
            end: end,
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
            verseRepeatCount = studio.verseRepeatCount
            rangeRepeatCount = studio.rangeRepeatCount
            isAbRepeatActive = verseRepeatCount != 1 || rangeRepeatCount != 1
        } else if let kept = MushafSessionRange.kept, kept.player === player, kept.describes(state) {
            repeatRangeStart = kept.start
            repeatRangeEnd = kept.end
            verseRepeatCount = kept.verseRepeat
            rangeRepeatCount = kept.rangeRepeat
            isAbRepeatActive = kept.isAbRepeat
        } else {
            return
        }
        forgetRangeWhenSessionEnds()
    }
}
