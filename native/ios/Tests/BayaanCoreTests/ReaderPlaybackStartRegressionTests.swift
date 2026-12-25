// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

/// Playback started from the reader: every start goes through Rust's `MushafPlaybackController`.
final class ReaderPlaybackStartRegressionTests: ReaderStoreTestCase {
    // MARK: - C076: start once the timings are known

    @MainActor
    func testPlayFromAVerseWaitsForItsTimings() throws {
        let reader = try makeReader()
        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 255))
        XCTAssertEqual(reader.backend.loads, [], "The surah must not be heard from 0:00")
        XCTAssertTrue(reader.store.isAudioLoading)
        XCTAssertNil(reader.store.activePlayingVerse)

        reader.player.applyCdnTimestampsJson(
            rewayahId: "rw-hafs",
            surah: 2,
            json: timingsJson(surah: 2, ayahs: 286)
        )
        XCTAssertEqual(reader.backend.loads, ["2@1016000"])
        XCTAssertEqual(reader.store.activePlayingVerse, Key(surah: 2, ayah: 255))
        XCTAssertFalse(reader.store.isAudioLoading)
    }

    @MainActor
    func testNothingPlaysWhenTheTimingsCannotBeLoaded() async throws {
        let reader = try makeReader()
        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 255))
        XCTAssertTrue(reader.player.mushafState.active)
        try await waitUntil { !reader.player.mushafState.active }

        XCTAssertFalse(reader.player.mushafState.active)
        XCTAssertFalse(reader.store.isAudioActive)
        XCTAssertEqual(reader.backend.loads, [])
        // The reader says why itself, so the player adds no general notice.
        XCTAssertNotNil(reader.store.audioTimestampError)
        XCTAssertNil(reader.player.activeNotice)
    }

    @MainActor
    func testTheReaderSaysWhyNothingPlaysWithTheToolbarHidden() async throws {
        let reader = try makeReader()
        reader.store.configureAbRepeat(startVerse: Key(surah: 2, ayah: 255))
        try await waitUntil { !reader.player.mushafState.active }

        reader.store.showPlaybackNoticeIfNeeded(toolbarShown: false, liquidGlass: false, language: .en)
        XCTAssertEqual(reader.store.activeToast?.preset, .error)
        XCTAssertNil(reader.player.activeNotice, "No second, general notice beside the reader's")
        XCTAssertNil(reader.player.playbackFailureMessage)
    }

    /// The reader can be mounted behind the screen that asked: the player's notice is the one seen there.
    @MainActor
    func testTheReaderLeavesTheFailureOfAnotherScreensStartAlone() async throws {
        let reader = try makeReader()
        try cache(timingsJson(surah: 2, ayahs: 286), surah: 2, in: reader)
        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 1))
        reader.player.playVerse(Key(surah: 3, ayah: 1), surahName: "Ali 'Imran", reciterId: "reader-hafs")
        try await waitUntil { !reader.player.mushafState.active }

        reader.store.showPlaybackNoticeIfNeeded(toolbarShown: false, liquidGlass: false, language: .en)
        XCTAssertNil(reader.store.audioTimestampError)
        XCTAssertNil(reader.store.activeToast)
        XCTAssertNotNil(reader.player.activeNotice)
    }

    @MainActor
    func testRepeatWaitsForItsTimings() throws {
        let reader = try makeReader()
        reader.store.configureAbRepeat(startVerse: Key(surah: 2, ayah: 255))
        XCTAssertEqual(reader.backend.loads, [])
        reader.player.applyCdnTimestampsJson(
            rewayahId: "rw-hafs",
            surah: 2,
            json: timingsJson(surah: 2, ayahs: 286)
        )
        XCTAssertEqual(reader.backend.loads, ["2@1016000"])
        XCTAssertEqual(reader.player.mushafState.verseRepeatCount, 0)
        XCTAssertTrue(reader.store.hasActiveAbRepeat)
    }

    @MainActor
    func testTheNextSurahIsFollowedWithoutAReaderOnScreen() throws {
        let reader = try makeReader()
        try cache(timingsJson(surah: 112, ayahs: 4), surah: 112, in: reader)
        try cache(timingsJson(surah: 113, ayahs: 5), surah: 113, in: reader)
        reader.store.playMushafFromVerse(Key(surah: 112, ayah: 1))
        reader.player.audioBackendDidFinishCurrentItem()

        XCTAssertEqual(reader.backend.loads, ["112@0", "113@0"])
        XCTAssertEqual(reader.store.activePlayingVerse, Key(surah: 113, ayah: 1))
        XCTAssertEqual(reader.player.currentSurahTimestamps.first?.surahNumber, 113)
        reader.store.skipNextAyah()
        XCTAssertEqual(reader.store.activePlayingVerse, Key(surah: 113, ayah: 2))
    }

    @MainActor
    func testWarshStartWaitsForTheNumberingOfTheSet() async throws {
        let reader = try makeReader(reciterId: "reader-warsh")
        // Al-Fatihah has 7 verses in both counts, so only other surahs tell how the set is numbered.
        var samples: [UInt16: String] = [:]
        for surah: UInt16 in [96, 99, 101, 106, 107] {
            samples[surah] = try warshFixture(surah)
        }
        let served = samples
        reader.player.timingVoteSampleFetcher = { _, surah in
            guard let json = served[surah] else { throw URLError(.fileDoesNotExist) }
            return json
        }
        try cache(try warshFixture(1), surah: 1, rewayatId: "rw-warsh", in: reader)

        reader.store.playMushafFromVerse(Key(surah: 1, ayah: 4))
        XCTAssertEqual(reader.backend.loads, [])
        try await waitUntil { !reader.backend.loads.isEmpty }

        // Hafs 1:4 is the reciter's third verse; 25440 would be his fourth.
        XCTAssertEqual(reader.backend.loads, ["1@21620"])
        XCTAssertEqual(reader.backend.seeks, [])
        XCTAssertEqual(reader.store.activePlayingVerse, Key(surah: 1, ayah: 4))
    }

    @MainActor
    func testTheRewayahReachesRustUnderAKnownName() throws {
        let reader = try makeReader(reciterId: "reader-duri")
        // 285 verses is al-Duri's own count of al-Baqarah; an unknown rewayah would switch tracking off.
        try cache(timingsJson(surah: 2, ayahs: 285), surah: 2, rewayatId: "rw-duri", in: reader)
        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 10))
        XCTAssertEqual(reader.player.mushafState.numberingMode, .riwayah)
    }

    @MainActor
    func testAPlayingSurahDoesNotLightUpAsTheReadersVerse() throws {
        let reader = try makeReader()
        try cache(timingsJson(surah: 67, ayahs: 30), surah: 67, in: reader)
        reader.player.playSurah(
            try reader.engine.surah(number: 67),
            reciterId: "reader-hafs",
            reciterName: "R",
            rewayahId: "rw-hafs"
        )
        reader.player.syncPositionMs(9_000)
        XCTAssertEqual(reader.player.activeVerseKey, Key(surah: 67, ayah: 3))

        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 255))
        XCTAssertNil(reader.store.activePlayingVerse)
    }

    @MainActor
    func testAPausedReaderDoesNotShowTheMainPlayerLoading() throws {
        let reader = try makeReader()
        try cache(timingsJson(surah: 2, ayahs: 286), surah: 2, in: reader)
        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 255))
        reader.player.playSurah(
            try reader.engine.surah(number: 67),
            reciterId: "reader-hafs",
            reciterName: "R",
            rewayahId: "rw-hafs"
        )
        XCTAssertEqual(reader.player.playbackState.activeSource, .main)
        XCTAssertEqual(reader.player.playbackState.status, .loading)
        XCTAssertFalse(reader.store.isAudioLoading)
        XCTAssertFalse(reader.store.isAudioPlaying)
        XCTAssertEqual(reader.store.activePlayingVerse, Key(surah: 2, ayah: 255), "The reader stays on its verse")
    }

    // MARK: - The verse the reader lights up

    func testRecitedVerseIsTheFirstHafsVerseOfTheEntry() {
        func state(hasTimestamps: Bool = true, keys: [String]) -> MushafPlaybackSnapshotModel {
            MushafPlaybackSnapshotModel(
                active: true,
                paused: true,
                rewayatId: "rw",
                reciterName: "R",
                currentSurah: 2,
                currentAyah: 1,
                rate: 1,
                inBasmalaIntro: false,
                hasTimestamps: hasTimestamps,
                currentVerseKeys: keys
            )
        }
        func verse(_ state: MushafPlaybackSnapshotModel, intro: Bool = false) -> Key? {
            MushafReaderStore.recitedVerse(in: state, isInBasmalaIntro: intro)
        }
        XCTAssertEqual(verse(state(keys: ["2:1", "2:2"])), Key(surah: 2, ayah: 1))
        XCTAssertNil(verse(state(keys: ["2:1"]), intro: true))
        XCTAssertNil(verse(state(hasTimestamps: false, keys: ["2:1"])))
        XCTAssertNil(verse(state(keys: [])), "Verses that cannot be tracked are never lit")
        XCTAssertNil(verse(.idle))
    }

    // MARK: - C080: what the reader reports

    @MainActor
    func testAStartWithoutTimingsSaysWhy() async throws {
        for (reciterId, expected) in [
            ("reader-hafs", MushafPlaybackErrorCode.timestampsLoadFailed),
            ("reader-silent", MushafPlaybackErrorCode.timestampsUnavailable),
        ] {
            let reader = try makeReader(reciterId: reciterId)
            reader.store.playMushafFromVerse(Key(surah: 2, ayah: 255))
            XCTAssertNil(reader.store.audioTimestampError, "Still loading")
            try await waitUntil { !reader.player.mushafState.active }
            XCTAssertEqual(reader.store.audioTimestampError, expected.rawValue)
            reader.store.stopPlayback()
            XCTAssertNil(reader.store.audioTimestampError)
        }
    }

    @MainActor
    func testAnUntrackedSurahIsReportedAndItsRepeatRefused() async throws {
        let reader = try makeReader(reciterId: "reader-warsh")
        // Entries 1, 2 and 5 number no verses of either count.
        let entries = [1, 2, 5].map { (ayah: Int) -> String in
            #"{"surah_number":67,"ayah_number":\#(ayah),"timestamp_from":\#(ayah * 4000),"timestamp_to":\#(ayah * 4000 + 4000),"duration":4000}"#
        }
        try cache("[\(entries.joined(separator: ","))]", surah: 67, rewayatId: "rw-warsh", in: reader)

        reader.store.playMushafFromVerse(Key(surah: 67, ayah: 20))
        try await waitUntil { !reader.backend.loads.isEmpty }
        XCTAssertEqual(reader.backend.loads, ["67@0"])
        XCTAssertEqual(reader.store.audioNumberingMode, .disabled)
        XCTAssertEqual(reader.store.audioIgnoredStartVerseKey, "67:20")
        XCTAssertNil(reader.store.audioTimestampError)

        let refusal = MushafPlaybackErrorCode.verseTimingUnavailable.rawValue
        reader.store.configureAbRepeat(startVerse: Key(surah: 67, ayah: 5))
        XCTAssertFalse(reader.player.mushafState.active)
        XCTAssertEqual(reader.store.audioTimestampError, refusal)
        XCTAssertEqual(reader.store.audioNumberingMode, .tracked)
        XCTAssertNil(reader.store.audioIgnoredStartVerseKey)
        let serial = reader.store.audioStartSerial
        reader.store.configureAbRepeat(startVerse: Key(surah: 67, ayah: 5))
        XCTAssertEqual(reader.store.audioStartSerial, serial + 1, "The same refusal is told again")
        XCTAssertEqual(reader.store.audioTimestampError, refusal)
        reader.store.clearAudioTimestampError()
        XCTAssertNil(reader.store.audioTimestampError)
    }

    func testWhyAStartFailed() {
        typealias Rules = MushafReaderPlaybackRules
        XCTAssertEqual(
            Rules.startError(reported: nil, timingsOnDevice: false, reciterHasTimings: true),
            .timestampsLoadFailed
        )
        XCTAssertEqual(
            Rules.startError(
                reported: MushafPlaybackErrorCode.verseTimingUnavailable.message,
                timingsOnDevice: false,
                reciterHasTimings: false
            ),
            .timestampsUnavailable,
            "A refusal left from an earlier start does not explain this one"
        )
        XCTAssertEqual(
            Rules.startError(reported: "AUDIO_LOAD_FAILED_ERROR", timingsOnDevice: true, reciterHasTimings: true),
            .audioLoadFailed
        )
        XCTAssertNil(Rules.startError(reported: nil, timingsOnDevice: true, reciterHasTimings: true))
    }

    // MARK: - Play from Here ends with its surah

    @MainActor
    func testAVerseActionStopsAtTheEndOfItsSurah() throws {
        let reader = try makeReader()
        try cache(timingsJson(surah: 112, ayahs: 4), surah: 112, in: reader)
        try cache(timingsJson(surah: 113, ayahs: 5), surah: 113, in: reader)
        reader.store.playMushafSelection(startVerse: Key(surah: 112, ayah: 2))
        XCTAssertEqual(reader.store.repeatRangeEnd, Key(surah: 112, ayah: 4))
        XCTAssertFalse(reader.store.hasActiveAbRepeat)
        reader.player.audioBackendDidFinishCurrentItem()
        XCTAssertFalse(reader.player.mushafState.active)
        XCTAssertEqual(reader.backend.loads, ["112@4000"])
    }

    // MARK: - A saved rewayah that does not load

    func testTheRecitedBasmalaIsTheSurahsOwnLine() {
        func state(mode: TimingNumberingModeKind = .hafs, active: Bool = true) -> MushafPlaybackSnapshotModel {
            MushafPlaybackSnapshotModel(
                active: active,
                paused: false,
                rewayatId: "rw",
                reciterName: "R",
                currentSurah: 67,
                currentAyah: 1,
                rate: 1,
                inBasmalaIntro: true,
                hasTimestamps: true,
                numberingMode: mode
            )
        }
        XCTAssertEqual(MushafReaderStore.recitedBasmalaSurah(in: state(), isInBasmalaIntro: true), 67)
        XCTAssertNil(MushafReaderStore.recitedBasmalaSurah(in: state(), isInBasmalaIntro: false))
        XCTAssertNil(MushafReaderStore.recitedBasmalaSurah(in: state(mode: .disabled), isInBasmalaIntro: true))
        XCTAssertNil(MushafReaderStore.recitedBasmalaSurah(in: state(active: false), isInBasmalaIntro: true))
    }
}
