// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

/// Which reciter, recording and speed the reader plays, beside the main player.
final class ReaderReciterChoiceRegressionTests: ReaderStoreTestCase {
    // MARK: - C076: start once the timings are known

    @MainActor
    func testReopeningTheReaderKeepsTheReciterHeard() throws {
        let reader = try makeReader(reciterId: "reader-warsh")
        try cache(try warshFixture(2), surah: 2, rewayatId: "rw-warsh", in: reader)
        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 1))
        // Nothing was chosen in the settings: the recitation heard decides.
        _ = try reader.engine.deletePreference(key: MushafReaderStore.reciterPrefKey)
        reader.store.syncPreferredReciter()
        XCTAssertEqual(reader.store.activeReciterId, "reader-warsh")
        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 3))
        XCTAssertEqual(reader.player.mushafState.reciterId, "reader-warsh")
    }

    // MARK: - C081: the reader's own speed

    @MainActor
    func testTheReaderSpeedIsItsOwn() throws {
        let reader = try makeReader()
        reader.store.setPlaybackRate(1.5)
        XCTAssertEqual(reader.store.playbackRate, 1.5)
        XCTAssertEqual(try reader.engine.getAppSettings().playbackSpeed, 1.0, "The main player keeps its speed")

        try cache(timingsJson(surah: 1, ayahs: 7), surah: 1, in: reader)
        reader.store.playMushafFromVerse(Key(surah: 1, ayah: 1))
        XCTAssertEqual(reader.backend.rates, [1.5])

        let reopened = MushafReaderStore(engine: reader.engine, player: reader.player, deferInitialLoad: true)
        reader.store.stopPlayback()
        XCTAssertEqual(reopened.playbackRate, 1.5)
    }

    func testTheSpeedKeptByTheOldAppIsRead() {
        typealias Rules = MushafReaderPlaybackRules
        let old = #"{"state":{"rate":0.75,"rewayatId":"x"},"version":1}"#
        XCTAssertEqual(Rules.savedRate(preference: nil, migratedStore: nil), 1.0)
        XCTAssertEqual(Rules.savedRate(preference: nil, migratedStore: old), 0.75)
        XCTAssertEqual(Rules.savedRate(preference: "1.25", migratedStore: old), 1.25)
        XCTAssertEqual(Rules.savedRate(preference: "9", migratedStore: nil), 2.0)
    }

    // MARK: - C082: one row per recording with verse timings

    @MainActor
    func testEveryTimedRecordingCanBeChosen() throws {
        let reader = try makeReader()
        let rows = reader.store.availableReciters
        XCTAssertEqual(rows.filter { $0.reciterId == "reader-two" }.map(\.id), ["rw-two-hafs", "rw-two-warsh"])
        XCTAssertEqual(rows.first { $0.reciterId == "reader-hafs" }?.id, "reader-hafs")
        XCTAssertFalse(rows.contains { $0.reciterId == "reader-silent" })

        reader.store.selectReciter("rw-two-warsh")
        XCTAssertEqual(reader.store.activeReciterId, "reader-two")
        XCTAssertEqual(reader.store.selectedReciterOptionId, "rw-two-warsh")
        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 1))
        XCTAssertEqual(reader.player.mushafState.rewayatId, "rw-two-warsh")

        let reopened = MushafReaderStore(engine: reader.engine, player: reader.player, deferInitialLoad: true)
        XCTAssertEqual(reopened.selectedReciterOptionId, "rw-two-warsh")
        XCTAssertEqual(reopened.availableReciters.count, rows.count, "A saved choice does not shorten the list")
    }

    @MainActor
    func testTheDefaultRecordingCountsOnlyWhenItHasTimings() throws {
        let reader = try makeReader()
        let two = try XCTUnwrap(try reader.engine.reciter(id: "reader-two"))
        func recording(chosen: String? = nil, defaultId: String?) -> String? {
            MushafReaderPlaybackRules.stream(of: two, chosen: chosen, defaultId: defaultId, surah: 2)?.id
        }
        XCTAssertEqual(recording(defaultId: "rw-two-old"), "rw-two-hafs")
        XCTAssertEqual(recording(defaultId: "rw-two-warsh"), "rw-two-warsh")
        XCTAssertEqual(recording(chosen: "rw-two-old", defaultId: "rw-two-warsh"), "rw-two-old")
    }

    @MainActor
    func testChoosingAReciterDoesNotRestartWhatPlays() throws {
        let reader = try makeReader()
        try cache(timingsJson(surah: 1, ayahs: 7), surah: 1, in: reader)
        reader.store.playMushafSelection(startVerse: Key(surah: 1, ayah: 2), endVerse: Key(surah: 1, ayah: 3))
        reader.store.selectReciter("reader-warsh")
        XCTAssertEqual(reader.backend.loads.count, 1)
        XCTAssertEqual(reader.store.repeatRangeStart, Key(surah: 1, ayah: 2))
        XCTAssertEqual(reader.store.repeatRangeEnd, Key(surah: 1, ayah: 3))
    }

    // MARK: - C085: the main player keeps its repeat mode

    @MainActor
    func testTheReaderLeavesTheMainPlayersRepeatAlone() throws {
        let reader = try makeReader()
        try cache(timingsJson(surah: 1, ayahs: 7), surah: 1, in: reader)
        reader.player.playSurah(
            try reader.engine.surah(number: 67),
            reciterId: "reader-hafs",
            reciterName: "R",
            rewayahId: "rw-hafs"
        )
        reader.player.dispatch(.setRepeatMode(mode: .all))

        reader.store.clearAbRepeat()
        reader.store.playMushafSelection(startVerse: Key(surah: 1, ayah: 1), endVerse: Key(surah: 1, ayah: 3))
        reader.store.clearAbRepeat()
        reader.store.stopPlayback()

        XCTAssertEqual(try reader.engine.getPreference(key: BayaanAudioPlayer.repeatModePrefKey), "all")
        XCTAssertEqual(reader.player.playbackState.repeatMode, .all)
    }

    // MARK: - C087, C088: a paused reader beside the main player

    @MainActor
    func testAPausedReaderResumesAfterTheMainPlayer() throws {
        let reader = try makeReader()
        try cache(timingsJson(surah: 2, ayahs: 286), surah: 2, in: reader)
        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 255))
        reader.player.playSurah(
            try reader.engine.surah(number: 67),
            reciterId: "reader-hafs",
            reciterName: "R",
            rewayahId: "rw-hafs"
        )
        XCTAssertTrue(reader.store.isAudioActive)
        XCTAssertFalse(reader.store.isAudioPlaying)

        reader.backend.effects.removeAll()
        reader.store.togglePlayPause()
        XCTAssertTrue(reader.store.isAudioPlaying)
        XCTAssertEqual(reader.store.activePlayingVerse, Key(surah: 2, ayah: 255))
        XCTAssertEqual(reader.backend.loads.map { $0.hasPrefix("2@") }, [true], "The reader's own audio is loaded again")
    }

    @MainActor
    func testTheMainPlayersTimingsDoNotLightTheReadersPage() throws {
        let reader = try makeReader()
        try cache(timingsJson(surah: 2, ayahs: 286), surah: 2, in: reader)
        try cache(try warshFixture(2), surah: 2, rewayatId: "rw-warsh", in: reader)
        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 255))
        let readersVerse = MushafVerseBand(verseKeys: [Key(surah: 2, ayah: 255)])
        XCTAssertEqual(reader.store.verseBands.playing, readersVerse)

        // Another count: entry 255 is a later verse here.
        reader.player.playSurah(
            try reader.engine.surah(number: 2),
            reciterId: "reader-warsh",
            reciterName: "R",
            rewayahId: "rw-warsh"
        )
        XCTAssertNotNil(reader.player.currentSurahMapping)
        XCTAssertEqual(reader.store.verseBands.playing, readersVerse)
    }

    // MARK: - C089, C090: which reciter the reader starts with

    @MainActor
    func testAReciterWithoutTimingsIsNotTakenUnasked() throws {
        let reader = try makeReader()
        func reciter(withDefault id: String) throws -> String {
            _ = try reader.engine.deletePreference(key: MushafReaderStore.reciterPrefKey)
            _ = try reader.engine.updateAppSettings(
                AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: id)
            )
            reader.store.syncPreferredReciter()
            return reader.store.activeReciterId
        }
        XCTAssertEqual(try reciter(withDefault: "reader-warsh"), "reader-warsh")
        XCTAssertNotEqual(try reciter(withDefault: "reader-silent"), "reader-silent")

        reader.store.selectReciter("reader-silent")
        reader.store.syncPreferredReciter()
        XCTAssertEqual(reader.store.activeReciterId, "reader-silent", "A choice made in the reader stands")
    }

    @MainActor
    func testTheRecordingOfTheOldAppIsTakenOver() throws {
        let reader = try makeReader()
        let old = #"{"state":{"rewayatId":"rw-two-warsh","reciterName":"reader-two"},"version":1}"#
        _ = try reader.engine.deletePreference(key: MushafReaderStore.reciterPrefKey)
        _ = try reader.engine.deletePreference(key: MushafReaderStore.rewayatPrefKey)
        try reader.engine.setPreference(key: "mushaf-player-store", value: old, updatedAtMs: 1)
        reader.store.syncPreferredReciter()
        XCTAssertEqual(reader.store.activeReciterId, "reader-two")
        XCTAssertEqual(reader.store.selectedReciterOptionId, "rw-two-warsh")

        // The upgrade keeps the reciter by itself: the recording is still to be taken.
        _ = try reader.engine.deletePreference(key: MushafReaderStore.rewayatPrefKey)
        reader.store.syncPreferredReciter()
        XCTAssertEqual(try reader.engine.getPreference(key: MushafReaderStore.rewayatPrefKey), "rw-two-warsh")

        // Another reciter chosen since stays.
        reader.store.selectReciter("reader-hafs")
        _ = try reader.engine.deletePreference(key: MushafReaderStore.rewayatPrefKey)
        reader.store.syncPreferredReciter()
        XCTAssertEqual(reader.store.activeReciterId, "reader-hafs")
        XCTAssertNil(try reader.engine.getPreference(key: MushafReaderStore.rewayatPrefKey))
    }

    @MainActor
    func testAPickedRecordingAndANewCatalogueAreTakenIn() throws {
        let reader = try makeReader()
        reader.store.selectReciter("reader-two", rewayatId: "rw-two-warsh")
        XCTAssertEqual(reader.store.selectedReciterOptionId, "rw-two-warsh")
        reader.store.playMushafFromVerse(Key(surah: 2, ayah: 1))
        XCTAssertEqual(reader.player.mushafState.rewayatId, "rw-two-warsh")

        let newer = """
        [{"id":"reader-new","name":"reader-new","slug":"reader-new","rewayat":[{"id":"rw-new",\
        "name":"Hafs A'n Assem","style":"Murattal","server":"https://example.com/rw-new",\
        "surah_list":[1],"surah_total":1,"has_timestamps":true}]}]
        """
        _ = try reader.engine.loadRecitersJson(newer)
        reader.store.reloadReciterCatalogIfLoaded()
        XCTAssertTrue(reader.store.availableReciters.contains { $0.reciterId == "reader-new" })
    }

    // MARK: - C079: a verse that is only a part of a Hafs verse

    @MainActor
    func testTheVerseActionsKeepTheSelectedVerseWhileAReciterIsChosen() throws {
        let (store, engine) = try makeDataStore(rewayah: .warsh, backend: ReaderStoreRecordingBackend())
        _ = try engine.loadRecitersJson(Self.recitersJson())
        let seven = Key(surah: 1, ayah: 7)
        // The sixth word of Hafs 1:7 is in Warsh 1:7.
        store.openWordStudyFromReadingList(verseKey: seven, wordPosition: 6)
        XCTAssertTrue(store.keepsSheetSelectionForReciterChoice(from: seven))
        XCTAssertEqual(store.pendingPlaybackStart?.verseKey, seven)
        XCTAssertEqual(store.pendingPlaybackStart?.unit?.ayah, 7)

        store.pendingPlaybackStart = nil
        store.selectReciter("reader-warsh")
        XCTAssertFalse(store.keepsSheetSelectionForReciterChoice(from: seven))
        XCTAssertNil(store.pendingPlaybackStart)
    }

    // MARK: - C278: Repeat on a verse in the full player opens the playback options

    func testALinkAsksForThePlaybackOptionsOnlyWhenToldTo() {
        XCTAssertNil(MushafDeepLinkTarget(verseKey: Key(surah: 2, ayah: 5)).playerOptions)
        let request = MushafPlayerOptionsRequest(reciterId: "reader-warsh", rewayahId: "rw-warsh")
        XCTAssertNil(request.unitKey)
        let target = MushafDeepLinkTarget(verseKey: Key(surah: 2, ayah: 5), playerOptions: request)
        XCTAssertEqual(target.playerOptions, request)
    }

    @MainActor
    func testThePlaybackOptionsStartAtThePickedVerseAndEndNoEarlier() {
        /// Both parts of Hafs 1:7, numbered from `first`.
        func parts(_ rewayah: BayaanCoreModels.RewayahId, from first: Int) -> [VerseUnitModel] {
            ["1:7:1", "1:7:5"].enumerated().map { offset, anchor in
                VerseUnitModel(
                    rewayah: rewayah, surah: 1, ayah: UInt16(first + offset), key: "1:\(first + offset)",
                    index: UInt32(first + offset), firstWordId: 0, lastWordId: 0, hafsKeys: ["1:7"],
                    anchorKey: anchor
                )
            }
        }
        let seven = Key(surah: 1, ayah: 7)
        // The player's numbers need not be those of the mushaf on screen.
        let track = parts(.warsh, from: 6)
        let shown = parts(.qalun, from: 7)
        func start(_ unitKey: String?, _ rewayah: BayaanCoreModels.RewayahId = .qalun) -> UInt16? {
            let word = MushafReaderStore.firstWord(ofUnit: unitKey, in: track, of: seven)
            return MushafReaderStore.startUnit(of: seven, word: word, rewayah: rewayah, units: shown)?.ayah
        }
        XCTAssertEqual(start(nil), 7)
        XCTAssertEqual(start("1:6"), 7)
        XCTAssertEqual(start("1:7"), 8)
        XCTAssertNil(start("1:7", .hafs))
        XCTAssertNil(MushafReaderStore.firstWord(ofUnit: "1:7", in: track, of: Key(surah: 1, ayah: 6)))

        let end = Key(surah: 2, ayah: 5)
        func ending(after start: Key) -> Key {
            MushafAudioOptionsSheetView.endingVerse(end, notBefore: start)
        }
        XCTAssertEqual(ending(after: Key(surah: 2, ayah: 1)), end)
        XCTAssertEqual(ending(after: Key(surah: 2, ayah: 9)), Key(surah: 2, ayah: 9))
        XCTAssertEqual(ending(after: Key(surah: 3, ayah: 1)), Key(surah: 3, ayah: 1))
    }

    @MainActor
    func testTheTracksReciterAndRecordingStayChosenForThePlaybackOptions() throws {
        let reader = try makeReader()
        XCTAssertFalse(reader.store.preparePlayerOptions(MushafDeepLinkTarget(verseKey: Key(surah: 2, ayah: 5))))
        let target = MushafDeepLinkTarget(
            verseKey: Key(surah: 2, ayah: 5),
            playerOptions: MushafPlayerOptionsRequest(reciterId: "reader-two", rewayahId: "rw-two-warsh")
        )
        XCTAssertTrue(reader.store.preparePlayerOptions(target))
        XCTAssertEqual(reader.store.pendingPlaybackStart, PendingPlaybackStart(verseKey: Key(surah: 2, ayah: 5), unit: nil))

        // As the sheet does on appearing, and on Play without another pick.
        reader.store.ensureReciterCatalogLoaded()
        reader.store.syncPreferredReciter()
        reader.store.selectReciter(reader.store.activeReciterId)
        XCTAssertEqual(reader.store.activeReciterId, "reader-two")
        XCTAssertEqual(reader.store.selectedReciterOptionId, "rw-two-warsh")

        // The reader opens its link again when it reappears.
        XCTAssertFalse(reader.store.preparePlayerOptions(target))
    }
}
