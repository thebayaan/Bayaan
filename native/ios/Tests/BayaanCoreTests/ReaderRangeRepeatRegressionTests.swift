// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

/// Ranges, repeats and steps of the reader's playback, down to a part of a Hafs verse.
final class ReaderRangeRepeatRegressionTests: ReaderStoreTestCase {
    // MARK: - C077: Next and Previous keep the range, the repeat and a pause

    @MainActor
    func testNextKeepsTheRepeatAndThePause() throws {
        let reader = try makeReader()
        try cache(timingsJson(surah: 2, ayahs: 286), surah: 2, in: reader)
        reader.store.configureAbRepeat(
            startVerse: Key(surah: 2, ayah: 255),
            endVerse: Key(surah: 2, ayah: 257),
            verseRepeatCount: 3,
            rangeRepeatCount: 0
        )
        reader.store.togglePlayPause()
        XCTAssertTrue(reader.player.mushafState.paused)
        reader.backend.effects.removeAll()

        reader.store.skipNextAyah()
        XCTAssertEqual(reader.store.activePlayingVerse, Key(surah: 2, ayah: 256))
        reader.store.skipNextAyah()
        XCTAssertEqual(reader.store.activePlayingVerse, Key(surah: 2, ayah: 257))
        reader.store.skipNextAyah()
        XCTAssertEqual(
            reader.store.activePlayingVerse,
            Key(surah: 2, ayah: 255),
            "Next on the last verse returns to the first"
        )

        XCTAssertTrue(reader.player.mushafState.paused)
        XCTAssertFalse(reader.store.isAudioPlaying)
        XCTAssertEqual(reader.backend.seeks, [1_020_000, 1_024_000, 1_016_000])
        XCTAssertEqual(reader.backend.loads, [], "The surah is loaded already")
        XCTAssertEqual(reader.backend.resumes, 0)
        XCTAssertEqual(reader.player.mushafState.verseRepeatCount, 3)
        XCTAssertEqual(reader.player.mushafState.rangeRepeatCount, 0)
        XCTAssertTrue(reader.store.hasActiveAbRepeat)

        reader.store.togglePlayPause()
        XCTAssertTrue(reader.store.isAudioPlaying)
        XCTAssertEqual(reader.backend.resumes, 1)
    }

    @MainActor
    func testAPlayedRangeStopsAfterItsLastVerse() throws {
        let reader = try makeReader()
        try cache(timingsJson(surah: 1, ayahs: 7), surah: 1, in: reader)
        // The two ends may come in either order.
        reader.store.playMushafSelection(startVerse: Key(surah: 1, ayah: 3), endVerse: Key(surah: 1, ayah: 1))
        XCTAssertFalse(reader.store.hasActiveAbRepeat)
        for ms: UInt64 in [100, 4_100, 8_100] {
            reader.player.syncPositionMs(ms)
        }
        XCTAssertEqual(reader.store.activePlayingVerse, Key(surah: 1, ayah: 3))
        reader.player.syncPositionMs(11_950)
        XCTAssertFalse(reader.player.mushafState.active)
        XCTAssertEqual(reader.backend.loads, ["1@0"])
    }

    @MainActor
    func testPlayingFromAVerseEndsTheRepeatChosenBefore() throws {
        let reader = try makeReader()
        try cache(timingsJson(surah: 1, ayahs: 7), surah: 1, in: reader)
        reader.store.configureAbRepeat(startVerse: Key(surah: 1, ayah: 1), endVerse: Key(surah: 1, ayah: 2))
        XCTAssertTrue(reader.store.hasActiveAbRepeat)

        reader.store.playMushafFromVerse(Key(surah: 1, ayah: 2))
        XCTAssertFalse(reader.store.hasActiveAbRepeat)
        XCTAssertNil(reader.store.repeatRangeEnd)
        XCTAssertEqual(reader.player.mushafState.rangeRepeatCount, 1)
        reader.store.skipNextAyah()
        XCTAssertEqual(reader.store.activePlayingVerse, Key(surah: 1, ayah: 3))
    }

    // MARK: - C078: one step is one verse of the reciter

    @MainActor
    func testNextStepsOverMergedAndDividedVerses() throws {
        let reader = try makeReader(reciterId: "reader-warsh")
        try cache(try warshFixture(2), surah: 2, rewayatId: "rw-warsh", in: reader)

        // Warsh 2:1 holds Hafs 2:1 and 2:2.
        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 1))
        XCTAssertEqual(reader.player.mushafState.currentVerseKeys, ["2:1", "2:2"])
        reader.backend.effects.removeAll()
        reader.store.skipNextAyah()
        XCTAssertEqual(reader.backend.seeks, [22_180])
        XCTAssertEqual(reader.store.activePlayingVerse, Key(surah: 2, ayah: 3))

        // Hafs 2:255 is Warsh 2:253 and 2:254.
        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 255))
        XCTAssertEqual(reader.player.mushafState.currentAyah, 253)
        reader.backend.effects.removeAll()
        reader.store.skipNextAyah()
        XCTAssertEqual(reader.player.mushafState.currentAyah, 254)
        XCTAssertEqual(reader.store.activePlayingVerse, Key(surah: 2, ayah: 255))
        reader.store.skipNextAyah()
        XCTAssertEqual(reader.store.activePlayingVerse, Key(surah: 2, ayah: 256))
        reader.store.skipPreviousAyah()
        reader.store.skipPreviousAyah()
        XCTAssertEqual(reader.player.mushafState.currentAyah, 253)
        XCTAssertEqual(reader.backend.seeks, [6_543_960, 6_589_780, 6_543_960, 6_535_340])
        XCTAssertEqual(reader.backend.loads, [])
    }

    // MARK: - C086: nothing is left of a range that ended

    @MainActor
    func testAFinishedRangeIsForgotten() async throws {
        let reader = try makeReader()
        try cache(timingsJson(surah: 1, ayahs: 7), surah: 1, in: reader)
        reader.store.configureAbRepeat(
            startVerse: Key(surah: 1, ayah: 1),
            endVerse: Key(surah: 1, ayah: 3),
            rangeRepeatCount: 1
        )
        XCTAssertTrue(reader.store.hasActiveAbRepeat)
        for ms: UInt64 in [100, 4_100, 8_100, 11_950] {
            reader.player.syncPositionMs(ms)
        }
        try await waitUntil { reader.store.repeatRangeStart == nil }

        XCTAssertFalse(reader.store.isAudioActive)
        XCTAssertNil(reader.store.activePlayingVerse)
        XCTAssertNil(reader.store.repeatRangeStart)
        XCTAssertNil(reader.store.repeatRangeEnd)
        XCTAssertFalse(reader.store.hasActiveAbRepeat)
        // Play starts the page on screen instead of going on behind the range.
        reader.store.togglePlayPause()
        XCTAssertEqual(reader.backend.loads, ["1@0", "1@0"])
    }

    // MARK: - A repeat still playing when the reader is opened again

    @MainActor
    func testAReopenedReaderShowsTheLoopStillPlaying() throws {
        let reader = try makeReader()
        reader.store.configureAbRepeat(
            startVerse: Key(surah: 112, ayah: 3),
            endVerse: Key(surah: 113, ayah: 2),
            verseRepeatCount: 1,
            rangeRepeatCount: 0
        )
        let second = reopen(reader)
        XCTAssertTrue(second.hasActiveAbRepeat)
        XCTAssertEqual(second.repeatRangeStart, Key(surah: 112, ayah: 3))
        XCTAssertEqual(second.repeatRangeEnd, Key(surah: 113, ayah: 2))
        XCTAssertEqual(second.verseRepeatCount, 1)
        XCTAssertEqual(second.rangeRepeatCount, 0)

        // The range is the player's: it does not take a copy the reader kept.
        MushafSessionRange.kept = nil
        XCTAssertEqual(reopen(reader).repeatRangeStart, Key(surah: 112, ayah: 3))
        XCTAssertEqual(reopen(reader).repeatRangeEnd, Key(surah: 113, ayah: 2))

        second.clearAbRepeat()
        XCTAssertNil(reopen(reader).repeatRangeStart)
    }

    @MainActor
    func testAReopenedReaderShowsTheRepeatStudiosLoopOverTheReader() throws {
        let reader = try makeReader()
        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 1))
        reader.player.startVerseRepeatStudio(
            VerseRepeatStudioConfig(
                surahNumber: 2,
                fromAyah: 2,
                toAyah: 4,
                verseRepeatCount: 3,
                rangeRepeatCount: 0
            )
        )
        let second = reopen(reader)
        XCTAssertTrue(second.hasActiveAbRepeat)
        XCTAssertEqual(second.repeatRangeStart, Key(surah: 2, ayah: 2))
        XCTAssertEqual(second.repeatRangeEnd, Key(surah: 2, ayah: 4))
        XCTAssertEqual(second.verseRepeatCount, 3)
        XCTAssertEqual(second.rangeRepeatCount, 0)
    }

    @MainActor
    func testAReopenedReaderShowsTheRangeOfTheReplacingPlayback() throws {
        let reader = try makeReader()
        reader.store.configureAbRepeat(startVerse: Key(surah: 2, ayah: 1), endVerse: Key(surah: 2, ayah: 5))
        reader.player.playVerse(Key(surah: 2, ayah: 10), surahName: "Al-Baqarah", reciterId: "reader-hafs")
        let second = reopen(reader)
        XCTAssertEqual(second.repeatRangeStart, Key(surah: 2, ayah: 10))
        XCTAssertEqual(second.repeatRangeEnd, Key(surah: 2, ayah: 286))
        XCTAssertFalse(second.hasActiveAbRepeat)
    }

    // MARK: - C079: a verse that is only a part of a Hafs verse

    @MainActor
    func testPlayAndRepeatStartAtTheWarshVerseInsideAHafsVerse() async throws {
        let reader = try makeReader(reciterId: "reader-warsh")
        try serveWarshSet(to: reader.player)
        try cache(try warshFixture(1), surah: 1, rewayatId: "rw-warsh", in: reader)
        reader.store.setRewayah(.warsh)
        // Warsh divides Hafs 1:7 into its 1:6 (from 33.2 s) and 1:7 (from 37.64 s).
        let seven = Key(surah: 1, ayah: 7)
        let unit = AudioUnitTargetModel(rewayah: .warsh, surah: 1, ayah: 7, hafsFirstAyah: 7, hafsLastAyah: 7)

        reader.store.playMushafFromVerse(seven, unit: unit)
        try await waitUntil { !reader.backend.loads.isEmpty }
        XCTAssertEqual(reader.backend.loads, ["1@37640"])

        reader.backend.effects.removeAll()
        reader.store.configureAbRepeat(startVerse: seven, startUnit: unit, endUnit: unit)
        try await waitUntil { !reader.backend.loads.isEmpty }
        XCTAssertEqual(reader.backend.loads, ["1@37640"])
        XCTAssertEqual(reader.store.verseRepeatCount, 0)
        assertWarshSevenLoopsAlone(reader.player, reader.backend)
    }

    @MainActor
    func testARangeSetWhilePlayingKeepsTheWarshVerse() async throws {
        let reader = try makeReader(reciterId: "reader-warsh")
        try serveWarshSet(to: reader.player)
        try cache(try warshFixture(1), surah: 1, rewayatId: "rw-warsh", in: reader)
        reader.store.setRewayah(.warsh)
        let seven = Key(surah: 1, ayah: 7)
        let unit = AudioUnitTargetModel(rewayah: .warsh, surah: 1, ayah: 7, hafsFirstAyah: 7, hafsLastAyah: 7)
        reader.store.playMushafFromVerse(seven, unit: unit)
        try await waitUntil { !reader.backend.loads.isEmpty }
        reader.backend.effects.removeAll()

        reader.store.configureAbRepeat(
            startVerse: seven, startPlaybackNow: false, startUnit: unit, endUnit: unit
        )
        XCTAssertEqual(reader.store.repeatRangeStartUnit, unit)
        XCTAssertEqual(reader.backend.loads, [])
        assertWarshSevenLoopsAlone(reader.player, reader.backend)
    }

    @MainActor
    func testTheVerseActionsActOnTheSelectedWarshVerse() async throws {
        let backend = ReaderStoreRecordingBackend()
        let (store, engine) = try makeDataStore(rewayah: .warsh, backend: backend)
        _ = try engine.loadRecitersJson(Self.recitersJson())
        store.autoPageTurnEnabled = false
        store.selectReciter("reader-warsh")
        try serveWarshSet(to: store.player)
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: "rw-warsh",
            surah: 1,
            json: try warshFixture(1),
            source: "r2"
        )
        let seven = Key(surah: 1, ayah: 7)

        // The sixth word of Hafs 1:7 is in Warsh 1:7.
        store.openWordStudyFromReadingList(verseKey: seven, wordPosition: 6)
        XCTAssertEqual(store.selectedHit?.unitKeys, ["1:7"])
        store.playSheetSelection(from: seven)
        try await waitUntil { !backend.loads.isEmpty }
        XCTAssertEqual(backend.loads, ["1@37640"])

        backend.effects.removeAll()
        store.repeatSheetSelection(from: seven, to: seven)
        try await waitUntil { !backend.loads.isEmpty }
        XCTAssertEqual(backend.loads, ["1@37640"])
        assertWarshSevenLoopsAlone(store.player, backend)
        let shown = MushafPlaybackNoticeEvaluator.repeatRange(
            fromHafs: seven,
            to: seven,
            startUnit: store.repeatRangeStartUnit,
            endUnit: store.repeatRangeEndUnit,
            numbering: PlaybackRangeNumbering(rewayah: .warsh, engine: engine)
        )
        XCTAssertEqual(shown?.start, seven)
        XCTAssertEqual(shown?.end, seven)

        // Both halves selected loop as a range from the first.
        backend.effects.removeAll()
        store.openVerseActionsHub(verseKey: seven)
        store.repeatSheetSelection(from: seven, to: seven)
        try await waitUntil { !backend.loads.isEmpty }
        XCTAssertEqual(backend.loads, ["1@33200"])
        XCTAssertEqual(store.verseRepeatCount, 1)
    }
}
