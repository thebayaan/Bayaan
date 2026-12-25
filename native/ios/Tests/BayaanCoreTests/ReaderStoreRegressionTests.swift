// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class ReaderStoreRecordingBackend: AudioExecutionBackend {
    var effects: [BayaanCoreModels.AudioEffect] = []

    func execute(effect: BayaanCoreModels.AudioEffect) {
        effects.append(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 { 0 }

    var rates: [Float] {
        effects.compactMap { effect -> Float? in
            guard case let .loadAndPlay(source, _, _, rate) = effect, source == .mushaf else { return nil }
            return rate
        }
    }

    /// "surah@startMs" of every reader load that starts the audio.
    var loads: [String] {
        effects.compactMap { effect -> String? in
            guard case let .loadAndPlay(source, track, startMs, _) = effect, source == .mushaf else { return nil }
            return "\(track.surah ?? 0)@\(startMs)"
        }
    }

    var seeks: [UInt64] {
        effects.compactMap { effect -> UInt64? in
            guard case let .seekToMs(source, positionMs) = effect, source == .mushaf else { return nil }
            return positionMs
        }
    }

    var resumes: Int {
        effects.filter { effect in
            if case .resume(source: .mushaf) = effect { return true }
            return false
        }.count
    }
}

/// Playback started from the reader: every start goes through Rust's `MushafPlaybackController`.
final class ReaderStoreRegressionTests: XCTestCase {
    private typealias Key = BayaanCoreModels.VerseKey

    private struct Reader {
        let store: MushafReaderStore
        let player: BayaanAudioPlayer
        let backend: ReaderStoreRecordingBackend
        let engine: UniFfiBayaanEngine
    }

    private static func recitersJson() -> String {
        let surahs = (1...114).map(String.init).joined(separator: ",")
        func recording(_ id: String, _ name: String, timed: Bool = true) -> String {
            """
            {"id":"\(id)","name":"\(name)","style":"Murattal","server":"https://example.com/\(id)",\
            "surah_list":[\(surahs)],"surah_total":114,"has_timestamps":\(timed)}
            """
        }
        func reciter(_ id: String, _ recordings: [String]) -> String {
            #"{"id":"\#(id)","name":"\#(id)","slug":"\#(id)","rewayat":[\#(recordings.joined(separator: ","))]}"#
        }
        let reciters = [
            reciter("reader-hafs", [recording("rw-hafs", "Hafs A'n Assem")]),
            reciter("reader-warsh", [recording("rw-warsh", "Warsh A'n Nafi'")]),
            reciter("reader-duri", [recording("rw-duri", "Aldori A'n Abi Amr")]),
            reciter("reader-two", [
                recording("rw-two-old", "Khalaf A'n Hamzah", timed: false),
                recording("rw-two-hafs", "Hafs A'n Assem"),
                recording("rw-two-warsh", "Warsh A'n Nafi'"),
            ]),
            reciter("reader-silent", [recording("rw-silent", "Hafs A'n Assem", timed: false)]),
        ]
        return "[\(reciters.joined(separator: ","))]"
    }

    @MainActor
    private func makeReader(reciterId: String = "reader-hafs") throws -> Reader {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reader_store_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }

        // The timings cache is only open next to a user database on disk.
        var config = BayaanFFI.defaultEngineConfig()
        config.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: config)
        _ = try engine.loadRecitersJson(Self.recitersJson())

        let suiteName = "com.bayaan.tests.readerStore.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = ReaderStoreRecordingBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
            audioSessionCoordinator: coordinator,
            documentsDirectory: dir,
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.readerStore"
        )
        let store = MushafReaderStore(engine: engine, player: player, initialPage: 1, deferInitialLoad: true)
        store.autoPageTurnEnabled = false
        store.selectReciter(reciterId)
        return Reader(store: store, player: player, backend: backend, engine: engine)
    }

    /// Verse n runs from (n - 1) * 4 s to n * 4 s.
    private func timingsJson(surah: UInt16, ayahs: UInt16) -> String {
        let entries = (1...ayahs).map { ayah -> String in
            let from = UInt64(ayah - 1) * 4_000
            return #"{"surah_number":\#(surah),"ayah_number":\#(ayah),"timestamp_from":\#(from),"timestamp_to":\#(from + 4_000),"duration":4000}"#
        }
        return "[\(entries.joined(separator: ","))]"
    }

    @MainActor
    private func cache(_ json: String, surah: UInt16, rewayatId: String = "rw-hafs", in reader: Reader) throws {
        let count = try reader.engine.timestampsCacheSurahJson(
            rewayatId: rewayatId,
            surah: surah,
            json: json,
            source: "r2"
        )
        XCTAssertGreaterThan(count, 0)
    }

    private func warshFixture(_ surah: UInt16) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("crates/bayaan-audio/tests/fixtures/timings/warsh-14", isDirectory: true)
            .appendingPathComponent(String(format: "%03d.json", surah))
        return try String(contentsOf: url, encoding: .utf8)
    }

    @MainActor
    private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !condition(), Date() < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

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

    // @ai-start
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
    // @ai-end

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

    // MARK: - C083: the surah asked for names its page

    @MainActor
    func testTheAskedSurahNamesItsPage() throws {
        let reader = try makeReader()
        let store = reader.store
        store.jumpToSurah(112)
        XCTAssertEqual(store.currentPage, 604)
        XCTAssertEqual(store.headerSurahId, 112)
        store.onPageSettled(603)
        XCTAssertEqual(store.headerSurahId, 111)
        store.onPageSettled(604)
        XCTAssertEqual(store.headerSurahId, 114)
        store.jumpToSurah(86)
        XCTAssertEqual(store.currentPage, 591)
        XCTAssertEqual(store.headerSurahId, 86)

        // The surah lists, search and links open a surah at its first verse.
        store.jumpToVerse(Key(surah: 112, ayah: 1))
        XCTAssertEqual(store.headerSurahId, 112)
        XCTAssertEqual(try reader.engine.getPreference(key: "lastReadSurahId"), "112")
        XCTAssertEqual(try reader.engine.getPreference(key: "lastReadSurahPage"), "604")

        func reopen() -> MushafReaderStore {
            MushafReaderStore(engine: reader.engine, player: reader.player, initialPage: 604, deferInitialLoad: true)
        }
        XCTAssertEqual(reopen().headerSurahId, 112)
        let linked = reopen()
        linked.highlightSearchResult(verseKey: Key(surah: 114, ayah: 3))
        XCTAssertEqual(linked.headerSurahId, 114, "A verse asked for is not the place that was left")
        linked.highlightSearchResult(verseKey: Key(surah: 112, ayah: 3))
        XCTAssertEqual(linked.headerSurahId, 112, "A saved or found verse names its surah, not the page's last one")
    }

    // MARK: - Jumps the lists follow

    @MainActor
    func testJumpsAreCounted() throws {
        let store = try makeReader().store
        store.jumpToSurah(114)
        XCTAssertEqual(store.listSurahJump?.surah, 114)
        XCTAssertEqual(store.listSurahJump?.page, 604)
        let first = try XCTUnwrap(store.listSurahJump?.nonce)
        let jumps = store.jumpNonce
        store.jumpToSurah(114)
        XCTAssertEqual(store.listSurahJump?.nonce, first + 1)
        XCTAssertEqual(store.jumpNonce, jumps + 1, "A jump to the page shown scrolls to its top again")
        store.onPageSettled(603)
        XCTAssertNil(store.listSurahJump)
        XCTAssertEqual(store.jumpNonce, jumps + 1, "A scroll is no jump")
    }

    // @ai-start
    // MARK: - C084: Recent reads

    @MainActor
    func testTurnsMoveThePlaceAndJumpsKeepTheOldOne() throws {
        let reader = try makeReader()
        let store = reader.store
        var pages: [UInt16] { store.recentReads.map(\.page) }
        store.onPageSettled(1)
        store.onPageSettled(30)
        XCTAssertEqual(pages, [30])
        store.jumpToSurah(36)
        XCTAssertEqual(pages, [440, 30])
        store.onPageSettled(441)
        XCTAssertEqual(pages, [441, 30])
        XCTAssertEqual(store.recentReads.map(\.surahId), [36, 2])
        store.resumeRecentRead(at: 1)
        XCTAssertEqual(store.currentPage, 30)
        XCTAssertEqual(pages, [30, 441])
        store.jumpToPage(441)
        XCTAssertEqual(pages, [441, 30])
        for page: UInt16 in 100...110 {
            store.jumpToPage(page)
        }
        XCTAssertEqual(pages.count, 10)
        XCTAssertEqual(pages.first, 110)
        XCTAssertEqual(store.recentReads, try reader.engine.listRecentReads(), "Rust keeps the one list")

        // Opening the reader elsewhere is a jump too.
        let reopened = MushafReaderStore(
            engine: reader.engine,
            player: reader.player,
            initialPage: 440,
            deferInitialLoad: true
        )
        XCTAssertEqual(reopened.recentReads, store.recentReads)
        reopened.onPageSettled(440)
        XCTAssertEqual(Array(reopened.recentReads.map(\.page).prefix(2)), [440, 110])
        reopened.clearRecentReads()
        XCTAssertEqual(reopened.recentReads, [])
    }

    @MainActor
    func testTheRecentReadsOfTheOldAppAreKept() throws {
        let reader = try makeReader()
        let imported = #"[{"surahId":18,"page":293,"timestamp":3},{"page":42,"timestamp":2},"junk"]"#
        try reader.engine.setPreference(key: "mushaf.recentPages", value: imported, updatedAtMs: 1)
        let store = MushafReaderStore(engine: reader.engine, player: reader.player, deferInitialLoad: true)
        XCTAssertEqual(store.recentReads.map(\.page), [293, 42])
        XCTAssertEqual(store.recentReads.map(\.surahId), [18, nil])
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

    // MARK: - A rewayah picked in the reader is said

    @MainActor
    func testAPickedRewayahIsSaid() throws {
        let store = try makeReader().store
        store.chooseRewayah(.hafs)
        XCTAssertNil(store.activeToast)
        store.chooseRewayah(.warsh)
        XCTAssertEqual(store.rewayah, .warsh)
        XCTAssertEqual(store.activeToast?.message, store.localizedShortRewayahLabel(.warsh))
    }

    @MainActor
    func testAPickedRewayahIsSaidAfterAFontChangeToo() throws {
        let store = try makeReader().store
        store.setRenderer(.dkIndopak)
        store.chooseRewayah(.warsh)
        XCTAssertEqual(store.renderer, .dkV2)
        XCTAssertEqual(store.activeToast?.title, "Now reading")
        XCTAssertEqual(store.activeToast?.message, store.localizedShortRewayahLabel(.warsh))
    }
    // @ai-end

    // MARK: - A saved rewayah that does not load

    @MainActor
    func testAFallbackKeepsTheSavedRewayah() throws {
        let reader = try makeReader()
        _ = try reader.engine.updateAppSettings(AppSettingsPatchModel(rewayah: .warsh))
        let store = MushafReaderStore(
            engine: reader.engine,
            player: reader.player,
            initialRewayah: .warsh,
            deferInitialLoad: true
        )
        XCTAssertEqual(reader.player.displayedMushafRewayah, .warsh)
        store.recordRewayahStartupFallback(from: .warsh)
        XCTAssertEqual(store.rewayah, .hafs)
        XCTAssertEqual(reader.player.displayedMushafRewayah, .hafs)
        XCTAssertEqual(store.rewayahFallbackFrom, .warsh)
        XCTAssertEqual(try reader.engine.getAppSettings().rewayah, .warsh)
        store.clearRewayahFallback()
        XCTAssertNil(store.rewayahFallbackFrom)
        XCTAssertEqual(try reader.engine.getAppSettings().rewayah, .hafs)
    }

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

    // MARK: - Verses of the shown rewayah

    /// A reader over the app's bundled data, which holds the other rewayat.
    @MainActor
    private func makeDataStore(
        rewayah: BayaanCoreModels.RewayahId,
        // @ai-start
        backend: ReaderStoreRecordingBackend? = nil
        // @ai-end
    ) throws -> (MushafReaderStore, UniFfiBayaanEngine) {
        let dataDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        guard FileManager.default.fileExists(atPath: dataDir.path) else {
            throw XCTSkip("Staged bayaan_data directory not available")
        }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reader_store_data_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempDir) }
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)
        // @ai-start
        let player = BayaanAudioPlayer(engine: engine, backend: backend ?? ReaderStoreRecordingBackend())
        // @ai-end
        let store = MushafReaderStore(
            engine: engine,
            player: player,
            initialRewayah: rewayah,
            deferInitialLoad: true
        )
        return (store, engine)
    }

    @MainActor
    func testAHafsKeyIsNotTakenForAWarshVerse() throws {
        let (store, _) = try makeDataStore(rewayah: .warsh)
        // Warsh divides Hafs 1:7 into its 1:6 and 1:7.
        store.openVerseActionsHub(verseKey: Key(surah: 1, ayah: 7))
        XCTAssertEqual(store.selectedHit?.unitKeys, ["1:6", "1:7"])
        XCTAssertEqual(store.selectedHit?.rangeLabel, "1:6-7")
        store.openWordStudyFromReadingList(verseKey: Key(surah: 1, ayah: 7), wordPosition: 1)
        XCTAssertEqual(store.selectedHit?.unitKeys, ["1:6"])
        store.openWordStudyFromReadingList(verseKey: Key(surah: 1, ayah: 7), wordPosition: 6)
        XCTAssertEqual(store.selectedHit?.unitKeys, ["1:7"])

        store.selectedHit = SelectedVerseHit(verseKey: Key(surah: 1, ayah: 7))
        XCTAssertEqual(store.activeSelectionPayload?.unitKeys, [], "Not Warsh 1:7")
    }

    @MainActor
    func testSavedMarksFollowTheVersesOfTheShownRewayah() async throws {
        let (store, engine) = try makeDataStore(rewayah: .warsh)
        _ = try engine.addFlatBookmark(FlatBookmarkModel(
            id: "warsh-1-7",
            verseKey: "1:7:5",
            surahNumber: 1,
            ayahNumber: 7,
            rewayahId: .warsh,
            createdAtMs: 1,
            updatedAtMs: 1
        ))
        store.onPageSettled(1)
        await store.awaitPendingLoads()
        let words = try XCTUnwrap(store.loadedPages[1]).lines.flatMap(\.words)
        let marked = words.filter { store.verseBands.bookmarked.contains(wordId: $0.id, verseKey: $0.verseKey) }
        XCTAssertEqual(Set(marked.map(\.verseKey)), [Key(surah: 1, ayah: 7)])
        let verseSeven = words.filter { $0.verseKey == Key(surah: 1, ayah: 7) }
        XCTAssertLessThan(marked.count, verseSeven.count, "Warsh 1:6 holds the first words of Hafs 1:7")

        store.setRewayah(.hafs)
        await store.awaitPendingLoads()
        XCTAssertTrue(store.verseBands.bookmarked.isEmpty, "Hafs has no verse for a part of 1:7")
        XCTAssertFalse(store.bookmarkedVerses.contains(Key(surah: 1, ayah: 7)))
    }

    // @ai-start
    @MainActor
    func testHighlightsFollowTheVersesOfTheShownRewayah() async throws {
        let (store, engine) = try makeDataStore(rewayah: .warsh)
        // Warsh divides Hafs 1:7 into its 1:6 and 1:7, which starts at the fifth word.
        for (anchor, color, savedIn) in [
            ("1:7", HighlightColorKind.yellow, BayaanCoreModels.RewayahId.hafs),
            ("1:7:5", HighlightColorKind.green, BayaanCoreModels.RewayahId.warsh),
        ] {
            _ = try engine.upsertAnnotatedHighlight(AnnotatedHighlightModel(
                id: anchor,
                verseKey: anchor,
                surahNumber: 1,
                ayahNumber: 7,
                color: color,
                rewayahId: savedIn,
                createdAtMs: 1,
                updatedAtMs: 1
            ))
        }
        store.onPageSettled(1)
        await store.awaitPendingLoads()
        let seven = [Key(surah: 1, ayah: 7)]
        XCTAssertEqual(store.verseBands.highlighted["yellow"]?.unitKeys, ["1:6"])
        XCTAssertEqual(store.verseBands.highlighted["green"]?.unitKeys, ["1:7"], "The shown rewayah's row wins")

        store.setRewayah(.hafs)
        await store.awaitPendingLoads()
        XCTAssertEqual(store.verseBands.highlighted["yellow"]?.verseKeys, Set(seven))
        XCTAssertNil(store.verseBands.highlighted["green"])
    }

    @MainActor
    func testATypedVerseNamesTheShownRewayahsOwnVerse() throws {
        let (_, engine) = try makeDataStore(rewayah: .warsh)
        func verse(_ query: String, _ rewayah: BayaanCoreModels.RewayahId) -> (key: Key, label: String)? {
            let results = QuickJumpParser.parse(rawQuery: query, rewayah: rewayah, engine: engine)
            for case let .verse(key, name, primary, _) in results {
                return (key, String(primary.dropFirst(name.count)))
            }
            return nil
        }
        // Warsh has 285 verses in al-Baqarah; its last is Hafs 2:286.
        for query in ["2:285", "2-285", "٢:٢٨٥"] {
            XCTAssertEqual(verse(query, .warsh)?.key, Key(surah: 2, ayah: 286), query)
            XCTAssertEqual(verse(query, .warsh)?.label, " 2:285", query)
        }
        XCTAssertNil(verse("2:286", .warsh), "Never the Hafs verse under the rewayah's number")
        XCTAssertNil(verse("2-286", .warsh))
        XCTAssertEqual(verse("2-286", .hafs)?.key, Key(surah: 2, ayah: 286))
        // A nickname is a Hafs verse, shown under the number Warsh gives it.
        XCTAssertEqual(verse("kursi", .warsh)?.key, Key(surah: 2, ayah: 255))
        XCTAssertEqual(verse("kursi", .warsh)?.label, " 2:253")
    }
    // @ai-end

    // MARK: - C091: a search hit flashes its matched words

    @MainActor
    func testASearchHitKeepsEveryMatchedWordForThreeSeconds() async throws {
        let store = try makeReader().store
        let verse = Key(surah: 2, ayah: 282)
        store.highlightSearchResult(verseKey: verse, flashWords: [3, 7])
        XCTAssertEqual(store.searchHighlightedVerse, verse)
        XCTAssertEqual(store.searchHighlightedWords, [3, 7])
        XCTAssertNil(store.searchHighlightedWordPosition)
        XCTAssertNil(store.selectedHit)

        store.highlightSearchResult(verseKey: verse, wordPosition: 5)
        XCTAssertEqual(store.searchHighlightedWords, [5])
        try await waitUntil { store.searchHighlightedVerse == nil }
        XCTAssertNil(store.searchHighlightedVerse)
        XCTAssertNil(store.searchHighlightedWordPosition)
        XCTAssertEqual(store.searchHighlightedWords, [])
    }

    // MARK: - C092: hizb and quarter pages

    @MainActor
    func testHizbAndQuarterJumpsOpenThePageTheyStartOn() throws {
        let quarters = MushafMetadata.madaniRubStartPages
        XCTAssertEqual(quarters.count, 240)
        XCTAssertEqual(quarters, quarters.sorted())
        XCTAssertEqual(stride(from: 0, to: 240, by: 8).map { quarters[$0] }, MushafMetadata.madaniJuzStartPages)

        // The eleven hizbs the old table had a page off.
        let hizbs: [UInt8] = [2, 6, 16, 24, 38, 42, 44, 46, 50, 52, 54]
        XCTAssertEqual(
            hizbs.map { MushafMetadata.startPageForHizb($0) },
            [11, 51, 151, 231, 371, 413, 431, 451, 491, 513, 531]
        )
        XCTAssertEqual([2, 3, 239, 240].map { MushafMetadata.startPageForRub($0) }, [5, 7, 596, 600])

        let labels: [UInt16: String] = [
            1: "Hizb 1", 4: "Hizb 1", 5: "¼ Hizb 1", 11: "Hizb 2", 151: "Hizb 16",
            412: "¾ Hizb 41", 413: "Hizb 42", 601: "¾ Hizb 60",
        ]
        for (page, label) in labels {
            XCTAssertEqual(MushafMetadata.rubMarkerLabel(page), label, "page \(page)")
        }

        let store = try makeReader().store
        store.jumpToHizb(16)
        XCTAssertEqual(store.currentPage, 151)
    }

    // MARK: - C093: surah names in the reader search

    @MainActor
    func testTheReaderSearchFindsSurahsAsTheRankedSearchDoes() throws {
        let engine = try makeReader().engine
        func surahIds(_ query: String) -> [UInt16] {
            QuickJumpParser.parse(rawQuery: query, engine: engine).compactMap { result -> UInt16? in
                guard case let .surah(surah, _, _, _) = result else { return nil }
                return surah.id
            }
        }
        let expected: [String: UInt16] = [
            "bakarah": 2, "al baqar": 2, "yusif": 12, "ibrahem": 14, "الانعا": 6, "الاسر": 17, "iqra": 96,
        ]
        for (query, surah) in expected {
            XCTAssertEqual(surahIds(query).first, surah, query)
        }
        XCTAssertEqual(Array(surahIds("nas").prefix(2)), [114, 110])
        XCTAssertEqual(surahIds("surah 18"), [18])
        XCTAssertEqual(surahIds("xyzxyz"), [])
    }

    // MARK: - C095: a Hafs translation shared by several verses

    func testADividedVerseIsTranslatedOnceAndNotedUnderEachPart() {
        func unit(_ ayah: UInt16, holding hafs: [String]) -> VerseUnitModel {
            VerseUnitModel(
                rewayah: .duri,
                surah: 1,
                ayah: ayah,
                key: "1:\(ayah)",
                index: UInt32(ayah),
                firstWordId: 1,
                lastWordId: 1,
                hafsKeys: hafs,
                anchorKey: "1:\(ayah)"
            )
        }
        let units = [unit(1, holding: ["1:2"]), unit(6, holding: ["1:7"]), unit(7, holding: ["1:7"])]
        let seven = Key(surah: 1, ayah: 7)
        let shared = SharedHafsVerse(hafsKey: seven, unitKeys: ["1:6", "1:7"])

        let first = RowTranslationParts(unitKey: "1:6", hafsKeys: [seven], units: units)
        XCTAssertEqual(first.ownedKeys, [seven])
        XCTAssertEqual(first.sharedVerses, [shared])
        let second = RowTranslationParts(unitKey: "1:7", hafsKeys: [seven], units: units)
        XCTAssertEqual(second.ownedKeys, [])
        XCTAssertEqual(second.sharedVerses, [shared])

        // The unnumbered basmala translates the Hafs verse that no verse holds.
        let basmala = RowTranslationParts(unitKey: nil, hafsKeys: [Key(surah: 1, ayah: 1)], units: units)
        XCTAssertEqual(basmala.ownedKeys, [Key(surah: 1, ayah: 1)])
        XCTAssertEqual(basmala.sharedVerses, [])
        // Hafs rows, and verses that could not be read, keep their translations.
        let unread = RowTranslationParts(unitKey: "1:7", hafsKeys: [seven], units: [])
        XCTAssertEqual(unread.ownedKeys, [seven])
        XCTAssertEqual(unread.sharedVerses, [])

        XCTAssertEqual(SharedHafsVerse.list(["22:19", "22:20", "22:21"], language: .en), "22:19, 22:20 and 22:21")
    }

    @MainActor
    func testTheWarshFatihaSharesHafsVerseSeven() throws {
        let (store, engine) = try makeDataStore(rewayah: .warsh)
        let units = try engine.rewayahVerseUnitsForSurah(rewayah: .warsh, surah: 1)
        let sixth = try XCTUnwrap(units.first { $0.key == "1:6" })
        let parts = RowTranslationParts(
            unitKey: sixth.key,
            hafsKeys: sixth.hafsKeys.compactMap { try? Key.parse($0) },
            units: units
        )
        XCTAssertEqual(parts.ownedKeys, [Key(surah: 1, ayah: 7)])
        XCTAssertEqual(
            parts.sharedVerses.map { store.sharedTranslationNote($0) },
            ["Translation of all of Hafs 1:7, which Warsh divides between verses 1:6 and 1:7."]
        )
    }

    // @ai-start
    // MARK: - A repeat still playing when the reader is opened again

    @MainActor
    private func reopen(_ reader: Reader) -> MushafReaderStore {
        MushafReaderStore(engine: reader.engine, player: reader.player, initialPage: 1, deferInitialLoad: true)
    }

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

    // MARK: - Digits and the divine-name colour

    func testPageDigitsFollowTheLanguagesNumberingSystem() {
        XCTAssertEqual(MushafMetadata.localizedDigits(255, language: .bn), "২৫৫")
        XCTAssertEqual(MushafMetadata.localizedDigits(255, language: .hi), "२५५")
        XCTAssertEqual(MushafMetadata.localizedDigits(255, language: .fa), "۲۵۵")
        XCTAssertEqual(MushafMetadata.localizedDigits(255, language: .ar), "٢٥٥")
        XCTAssertEqual(MushafMetadata.localizedDigits(255, language: .ur), "255")
    }

    @MainActor
    func testTheDivineNameColourOutlivesTheHighlight() throws {
        let reader = try makeReader()
        reader.store.setAllahNameHighlight(enabled: true, palette: .emerald)
        reader.store.setAllahNameHighlight(enabled: false)
        let second = reopen(reader)
        XCTAssertFalse(second.allahNameHighlightEnabled)
        XCTAssertEqual(second.allahNamePalette, .emerald)
    }
    // @ai-end

    // @ai-start
    // MARK: - C079: a verse that is only a part of a Hafs verse

    /// Al-Fatihah has 7 verses in both counts, so the numbering of the Warsh set is told by other surahs.
    @MainActor
    private func serveWarshSet(to player: BayaanAudioPlayer) throws {
        var samples: [UInt16: String] = [:]
        for surah: UInt16 in [96, 99, 101, 106, 107] {
            samples[surah] = try warshFixture(surah)
        }
        let served = samples
        player.timingVoteSampleFetcher = { _, surah in
            guard let json = served[surah] else { throw URLError(.fileDoesNotExist) }
            return json
        }
    }

    /// Repeats the verse playing from 37.64 s to 45.3 s and checks that it returns to its own start.
    @MainActor
    private func assertWarshSevenLoopsAlone(_ player: BayaanAudioPlayer, _ backend: ReaderStoreRecordingBackend) {
        // The first two ticks settle the start's seek.
        for ms: UInt64 in [37_700, 37_750, 45_250] {
            player.syncPositionMs(ms)
        }
        XCTAssertEqual(backend.seeks, [37_640])
    }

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
    // @ai-end

    // @ai-start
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
    // @ai-end
}
