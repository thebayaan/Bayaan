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
        let reciters = [
            ("reader-hafs", "rw-hafs", "Hafs A'n Assem"),
            ("reader-warsh", "rw-warsh", "Warsh A'n Nafi'"),
            ("reader-duri", "rw-duri", "Aldori A'n Abi Amr"),
        ].map { id, rewayatId, rewayahName in
            """
            {"id":"\(id)","name":"\(id)","slug":"\(id)","rewayat":[{"id":"\(rewayatId)","name":"\(rewayahName)",\
            "style":"Murattal","server":"https://example.com/\(rewayatId)","surah_list":[\(surahs)],"surah_total":114}]}
            """
        }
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
        XCTAssertEqual(reader.player.activeNotice?.kind, .playbackFailure)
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
}
