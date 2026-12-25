// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
#if os(iOS)
import UIKit
#endif
import XCTest

@MainActor
private final class WidgetLaneAudioBackend: LockScreenContextAwareAudioBackend {
    var effects: [BayaanCoreModels.AudioEffect] = []

    func execute(effect: BayaanCoreModels.AudioEffect) {
        effects.append(effect)
    }

    func configureRemoteCommands(handler _: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 { 0 }

    func updateLockScreenContext(
        carMode _: Bool,
        adhkarTrackControls _: BayaanCoreModels.TrackControlsModel?,
        repeatMode _: BayaanCoreModels.RepeatMode
    ) {}
}

@MainActor
private final class AdhkarActivityDriverDouble: BayaanLiveActivityDriver {
    /// Calls with the position they show, in order.
    var calls: [String] = []
    var lastTotal: UInt32?
    var dismissAt: Date?
    var startResult: BayaanLiveActivityStartResult = .started
    /// `false` after the user swiped the activity away.
    var isOnScreen = false

    var nowPlaying: BayaanNowPlayingLiveActivityPayload?

    func updateNowPlaying(_ payload: BayaanNowPlayingLiveActivityPayload?) {
        nowPlaying = payload
    }

    func startAdhkarSession(
        _ payload: BayaanAdhkarSessionLiveActivityPayload,
        staleDate _: Date
    ) async -> BayaanLiveActivityStartResult {
        calls.append("start \(payload.position)")
        lastTotal = payload.total
        isOnScreen = startResult == .started
        return startResult
    }

    func updateAdhkarSession(
        _ payload: BayaanAdhkarSessionLiveActivityPayload,
        staleDate _: Date
    ) async -> Bool {
        calls.append("update \(payload.position)")
        lastTotal = payload.total
        return isOnScreen
    }

    func endAdhkarSession(dismissAt: Date?) async {
        calls.append("end")
        self.dismissAt = dismissAt
        isOnScreen = false
    }
}

final class ListeningWidgetTests: XCTestCase {
    private static let misharyId = "b3bca7d8-b004-4511-b46e-f3527f6b1f67"
    private static let misharyKisai = "88109f4e-81e8-40fe-9b1e-662f7fc82663"
    private static let misharyHafs = "5af2e1f8-8da2-47b1-adb4-ac0f2e33c246"
    private static let abdulbasitId = "2821b3d7-ef99-49b2-9f45-bac57f8c3235"
    private static let abdulbasitWarsh = "ced5500e-c3c6-4082-8e47-52190b45e711"
    private static let abdulbasitHafs = "bb419980-eb6d-4c83-bf30-21303d417e9b"

    /// Two reciters with the ids, order and surah lists of `data/reciters-fallback.json`.
    private static let recitersJson: String = {
        let all = (1...114).map(String.init).joined(separator: ",")
        func rewayah(_ id: String, _ name: String, _ total: Int, _ list: String) -> String {
            #"{"id":"\#(id)","name":"\#(name)","style":"murattal","server":"https://server8.mp3quran.net/\#(id)/","surah_total":\#(total),"surah_list":[\#(list)]}"#
        }
        let mishary = [
            rewayah(misharyKisai, "AlDorai A'n Al-Kisa'ai", 6, "12,14,25,87,97,99"),
            rewayah(misharyHafs, "Hafs A'n Assem", 114, all),
        ].joined(separator: ",")
        let abdulbasit = [
            rewayah(abdulbasitWarsh, "Warsh A'n Nafi'", 114, all),
            rewayah(abdulbasitHafs, "Hafs A'n Assem", 114, all),
        ].joined(separator: ",")
        let noFatihah = rewayah("rw-no-fatihah", "Hafs A'n Assem", 2, "36,67")
        return """
        [{"id":"\(misharyId)","name":"Mishary Alafasi","slug":"mishary-alafasi","rewayat":[\(mishary)]},
         {"id":"\(abdulbasitId)","name":"Abdulbasit Abdulsamad","slug":"abdulbasit","rewayat":[\(abdulbasit)]},
         {"id":"rec-no-fatihah","name":"Partial Reciter","slug":"partial","rewayat":[\(noFatihah)]}]
        """
    }()

    @MainActor
    private struct Fixture {
        let engine: UniFfiBayaanEngine
        let player: BayaanAudioPlayer
        let backend: WidgetLaneAudioBackend
        let bridge: BayaanWidgetSyncBridge
        let defaults: UserDefaults
        let suiteName: String
        let tempDir: URL

        func tearDown() {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    @MainActor
    private func makePlayer(
        engine: UniFfiBayaanEngine,
        backend: WidgetLaneAudioBackend,
        defaults: UserDefaults
    ) -> BayaanAudioPlayer {
        BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.widgetLane.mainSession"
        )
    }

    @MainActor
    private func makeFixture(_ makeEngine: (URL) throws -> UniFfiBayaanEngine) throws -> Fixture {
        let suiteName = "com.bayaan.tests.widgetLane.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_widget_lane_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let engine = try makeEngine(tempDir.appendingPathComponent("user.db"))
        let backend = WidgetLaneAudioBackend()
        let player = makePlayer(engine: engine, backend: backend, defaults: defaults)
        let bridge = BayaanWidgetSyncBridge(
            engine: engine,
            player: player,
            appGroupSuiteName: suiteName,
            overrideContainerURL: tempDir.appendingPathComponent("group", isDirectory: true)
        )
        return Fixture(
            engine: engine,
            player: player,
            backend: backend,
            bridge: bridge,
            defaults: defaults,
            suiteName: suiteName,
            tempDir: tempDir
        )
    }

    @MainActor
    private func makeReciterFixture() throws -> Fixture {
        try makeFixture { userDb in
            var config = BayaanFFI.defaultEngineConfig()
            config.userDbPath = userDb.path
            let engine = try UniFfiBayaanEngine(config: config)
            _ = try engine.loadRecitersJson(Self.recitersJson)
            return engine
        }
    }

    /// With the bundled adhkar.
    @MainActor
    private func makeAdhkarFixture() throws -> Fixture {
        var repoRoot = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 {
            repoRoot.deleteLastPathComponent()
        }
        let adhkarJson = try String(
            contentsOf: repoRoot.appendingPathComponent("data/adhkar.json"),
            encoding: .utf8
        )
        return try makeFixture { userDb in
            var config = BayaanFFI.defaultEngineConfig()
            config.userDbPath = userDb.path
            let engine = try UniFfiBayaanEngine(config: config)
            _ = try engine.loadAdhkarJson(adhkarJson)
            return engine
        }
    }

    // MARK: - Reciter and rewayah of a command

    @MainActor
    func testCommandWithoutReciterPlaysTheUsersDefaultReciter() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        _ = try fixture.engine.updateAppSettings(
            AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: Self.abdulbasitId)
        )

        fixture.bridge.execute(command: .playTrack(surahId: 18, reciterId: nil, rewayatId: nil, ayah: nil))
        XCTAssertEqual(fixture.player.currentTrackSummary?.reciterId, Self.abdulbasitId)
        XCTAssertEqual(fixture.player.currentTrackSummary?.surah, 18)
        XCTAssertEqual(
            fixture.player.currentTrackSummary?.rewayahId, Self.abdulbasitHafs,
            "The catalogue lists Warsh first; the default reciter plays Hafs"
        )

        fixture.bridge.execute(
            command: .startBedtime(surahId: 67, reciterId: nil, sleepMinutes: 0, ambient: nil)
        )
        XCTAssertEqual(fixture.player.currentTrackSummary?.reciterId, Self.abdulbasitId)
        XCTAssertEqual(fixture.player.currentTrackSummary?.surah, 67)
        XCTAssertEqual(fixture.player.currentTrackSummary?.rewayahId, Self.abdulbasitHafs)

        // The rewayah last chosen for the reciter in the app does not count, as in RN.
        try fixture.engine.setPreference(
            key: "reciterPreferences:\(Self.abdulbasitId)", value: Self.abdulbasitWarsh, updatedAtMs: 1
        )
        fixture.bridge.execute(command: .playTrack(surahId: 19, reciterId: nil, rewayatId: nil, ayah: nil))
        XCTAssertEqual(fixture.player.currentTrackSummary?.rewayahId, Self.abdulbasitHafs)
        // A verse number is a Hafs one, so it needs the Hafs recording all the same.
        fixture.bridge.execute(command: .playTrack(surahId: 18, reciterId: nil, rewayatId: nil, ayah: 10))
        XCTAssertEqual(fixture.player.currentTrackSummary?.rewayahId, Self.abdulbasitHafs)
    }

    @MainActor
    func testCommandWithoutRewayahTakesTheFullestAndPrefersHafsForAnAyah() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }

        // Yusuf: Mishary's first rewayah has it too, in the Al-Kisa'i reading.
        fixture.bridge.execute(command: .playTrack(surahId: 12, reciterId: nil, rewayatId: nil, ayah: nil))
        XCTAssertEqual(fixture.player.currentTrackSummary?.reciterId, Self.misharyId)
        XCTAssertEqual(fixture.player.currentTrackSummary?.rewayahId, Self.misharyHafs)

        fixture.bridge.execute(
            command: .playTrack(surahId: 12, reciterId: Self.misharyId, rewayatId: Self.misharyKisai, ayah: nil)
        )
        XCTAssertEqual(fixture.player.currentTrackSummary?.rewayahId, Self.misharyKisai)

        let abdulbasit = try XCTUnwrap(fixture.engine.reciter(id: Self.abdulbasitId))
        let plain = BayaanWidgetSyncBridge.rewayahForCommand(abdulbasit, surah: 18, rewayatId: nil, hasAyah: false)
        XCTAssertEqual(plain?.id, Self.abdulbasitWarsh, "A named reciter keeps the catalogue order on a tie, as in RN")
        let asDefault = BayaanWidgetSyncBridge.rewayahForCommand(
            abdulbasit, surah: 18, rewayatId: nil, hasAyah: false, hafsFirst: true
        )
        XCTAssertEqual(asDefault?.id, Self.abdulbasitHafs)
        // Mishary lists six surahs of Al-Kisa'i first.
        let mishary = try XCTUnwrap(fixture.engine.reciter(id: Self.misharyId))
        let fullest = BayaanWidgetSyncBridge.rewayahForCommand(
            mishary, surah: 12, rewayatId: nil, hasAyah: false, hafsFirst: true
        )
        XCTAssertEqual(fullest?.id, Self.misharyHafs)
        let withAyah = BayaanWidgetSyncBridge.rewayahForCommand(abdulbasit, surah: 18, rewayatId: nil, hasAyah: true)
        XCTAssertEqual(withAyah?.id, Self.abdulbasitHafs)
    }

    @MainActor
    func testCommandForAnUnknownReciterPlaysNothing() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }

        fixture.bridge.execute(
            command: .playTrack(surahId: 18, reciterId: "not-a-reciter", rewayatId: nil, ayah: nil)
        )
        fixture.bridge.execute(command: .playReciter(reciterId: "not-a-reciter"))
        XCTAssertNil(fixture.player.currentTrackSummary)

        // Bedtime still starts, with the user's default reciter.
        _ = try fixture.engine.updateAppSettings(
            AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: Self.abdulbasitId)
        )
        fixture.bridge.execute(
            command: .startBedtime(surahId: 67, reciterId: "not-a-reciter", sleepMinutes: 0, ambient: nil)
        )
        XCTAssertEqual(fixture.player.currentTrackSummary?.reciterId, Self.abdulbasitId)
        XCTAssertEqual(fixture.player.currentTrackSummary?.surah, 67)
    }

    @MainActor
    func testPlayReciterPlaysTheRecitersLastSurahElseAlFatihah() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }

        fixture.bridge.execute(command: .playReciter(reciterId: Self.misharyId))
        XCTAssertEqual(fixture.player.currentTrackSummary?.surah, 1)
        XCTAssertEqual(fixture.player.currentTrackSummary?.rewayahId, Self.misharyHafs)

        try fixture.engine.recordListeningHistory(ListeningHistoryRecord(
            id: "\(Self.abdulbasitId)-\(Self.abdulbasitWarsh)-67",
            reciterId: Self.abdulbasitId,
            rewayatId: Self.abdulbasitWarsh,
            surahNumber: 67,
            positionMs: 60_000,
            durationMs: 600_000,
            updatedAtMs: 1_000
        ), incrementPlays: false)
        fixture.bridge.execute(command: .playReciter(reciterId: Self.abdulbasitId))
        XCTAssertEqual(fixture.player.currentTrackSummary?.reciterId, Self.abdulbasitId)
        XCTAssertEqual(fixture.player.currentTrackSummary?.surah, 67)
        XCTAssertEqual(fixture.player.timeClock.positionMs, 0, "RN plays the surah from the start")

        fixture.bridge.execute(command: .playReciter(reciterId: "rec-no-fatihah"))
        XCTAssertEqual(fixture.player.currentTrackSummary?.surah, 36)
    }

    @MainActor
    func testOnlyACommandWithTheRecentsRewayahResumesIt() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        try fixture.engine.recordListeningHistory(ListeningHistoryRecord(
            id: "\(Self.abdulbasitId)-\(Self.abdulbasitWarsh)-36",
            reciterId: Self.abdulbasitId,
            rewayatId: Self.abdulbasitWarsh,
            surahNumber: 36,
            positionMs: 60_000,
            durationMs: 600_000,
            updatedAtMs: 1_000
        ), incrementPlays: false)

        fixture.bridge.execute(command: .playTrack(
            surahId: 36,
            reciterId: Self.abdulbasitId,
            rewayatId: Self.abdulbasitWarsh,
            ayah: nil
        ))
        XCTAssertEqual(fixture.player.timeClock.positionMs, 60_000)

        // Quick Surah and Siri name no rewayah. RN starts the surah over, also in the same recording.
        fixture.bridge.execute(
            command: .playTrack(surahId: 36, reciterId: Self.abdulbasitId, rewayatId: nil, ayah: nil)
        )
        XCTAssertEqual(fixture.player.currentTrackSummary?.rewayahId, Self.abdulbasitWarsh)
        XCTAssertEqual(fixture.player.timeClock.positionMs, 0)
    }

    // MARK: - Up next

    @MainActor
    func testAnUpNextRowPlaysThatItemAndKeepsTheQueue() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        func record(surah: UInt16, updatedAtMs: Int64) throws {
            try fixture.engine.recordListeningHistory(ListeningHistoryRecord(
                id: "\(Self.misharyId)-\(Self.misharyHafs)-\(surah)",
                reciterId: Self.misharyId,
                rewayatId: Self.misharyHafs,
                surahNumber: surah,
                positionMs: 30_000,
                durationMs: 60_000,
                updatedAtMs: updatedAtMs
            ), incrementPlays: false)
        }
        func loadFourSurahs() {
            fixture.player.loadQueue(
                source: .main,
                tracks: [18, 19, 20, 21].map(Self.misharyTrack),
                startIndex: 0,
                autoPlay: true
            )
            fixture.player.flushListeningProgress(synchronous: true)
        }
        func tapSurah20() {
            fixture.bridge.execute(command: .playTrack(
                surahId: 20,
                reciterId: Self.misharyId,
                rewayatId: Self.misharyHafs,
                ayah: nil
            ))
        }

        // The card is on Al-Kahf, so Ta-Ha's older position is not a recent one.
        try record(surah: 20, updatedAtMs: 1_000)
        loadFourSurahs()
        tapSurah20()
        var queue = try fixture.engine.audioQueueSnapshot(source: .main)
        XCTAssertEqual(queue.tracks.count, 4)
        XCTAssertEqual(queue.currentIndex, 2)
        XCTAssertEqual(fixture.player.currentTrackSummary?.surah, 20)
        XCTAssertEqual(fixture.player.timeClock.positionMs, 0)

        // With the card on Ta-Ha the queue is kept and it goes on from there.
        loadFourSurahs()
        try record(surah: 20, updatedAtMs: Int64.max / 2)
        tapSurah20()
        queue = try fixture.engine.audioQueueSnapshot(source: .main)
        XCTAssertEqual(queue.tracks.count, 4)
        XCTAssertEqual(queue.currentIndex, 2)
        XCTAssertEqual(fixture.player.timeClock.positionMs, 30_000)

        // Behind the current item, so it is not in "Up next" and starts its own queue.
        fixture.bridge.execute(command: .playTrack(
            surahId: 19,
            reciterId: Self.misharyId,
            rewayatId: Self.misharyHafs,
            ayah: nil
        ))
        queue = try fixture.engine.audioQueueSnapshot(source: .main)
        XCTAssertEqual(queue.tracks.count, 1)
        XCTAssertEqual(queue.tracks.first?.surah, 19)
    }

    // MARK: - Recents

    @MainActor
    func testARecentSurahGoesOnWithTheRestOfItsRewayah() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        for (surah, updatedAtMs) in [(18, 1_000), (36, 2_000)] as [(UInt16, Int64)] {
            try fixture.engine.recordListeningHistory(ListeningHistoryRecord(
                id: "\(Self.misharyId)-\(Self.misharyHafs)-\(surah)",
                reciterId: Self.misharyId,
                rewayatId: Self.misharyHafs,
                surahNumber: surah,
                positionMs: 60_000,
                durationMs: 600_000,
                updatedAtMs: updatedAtMs
            ), incrementPlays: false)
        }

        fixture.bridge.execute(command: .playTrack(
            surahId: 36,
            reciterId: Self.misharyId,
            rewayatId: Self.misharyHafs,
            ayah: nil
        ))
        var queue = try fixture.engine.audioQueueSnapshot(source: .main)
        XCTAssertEqual(queue.tracks.count, 114)
        XCTAssertEqual(queue.tracks.prefix(2).map(\.surah), [36, 37])
        XCTAssertEqual(queue.tracks.last?.surah, 35)
        XCTAssertEqual(queue.currentIndex, 0)
        XCTAssertEqual(fixture.player.timeClock.positionMs, 60_000)

        // Al-Kahf is older than the reciter's card, so it is not a recent: it starts over, alone.
        fixture.player.loadQueue(source: .main, tracks: [Self.misharyTrack(67)], startIndex: 0, autoPlay: true)
        fixture.bridge.execute(command: .playTrack(
            surahId: 18,
            reciterId: Self.misharyId,
            rewayatId: Self.misharyHafs,
            ayah: nil
        ))
        queue = try fixture.engine.audioQueueSnapshot(source: .main)
        XCTAssertEqual(queue.tracks.map(\.surah), [18])
        XCTAssertEqual(fixture.player.timeClock.positionMs, 0)
    }

    // MARK: - Bedtime

    /// Mishary's only row, then 228 later ones that share another reciter's card.
    private func recordMisharyBehindManyRows(_ engine: UniFfiBayaanEngine) throws {
        try engine.recordListeningHistory(ListeningHistoryRecord(
            id: "\(Self.misharyId)-\(Self.misharyHafs)-36",
            reciterId: Self.misharyId,
            rewayatId: Self.misharyHafs,
            surahNumber: 36,
            positionMs: 60_000,
            durationMs: 600_000,
            updatedAtMs: 1_000
        ), incrementPlays: false)
        for (index, rewayatId) in [Self.abdulbasitWarsh, Self.abdulbasitHafs].enumerated() {
            for surah in UInt16(1) ... 114 {
                try engine.recordListeningHistory(ListeningHistoryRecord(
                    id: "\(Self.abdulbasitId)-\(rewayatId)-\(surah)",
                    reciterId: Self.abdulbasitId,
                    rewayatId: rewayatId,
                    surahNumber: surah,
                    positionMs: 0,
                    durationMs: 600_000,
                    updatedAtMs: Int64(2_000 + index * 200) + Int64(surah)
                ), incrementPlays: false)
            }
        }
    }

    @MainActor
    func testARecentCardOlderThanTheNewestHistoryRowsStillResumes() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        try recordMisharyBehindManyRows(fixture.engine)

        fixture.bridge.execute(command: .playTrack(
            surahId: 36,
            reciterId: Self.misharyId,
            rewayatId: Self.misharyHafs,
            ayah: nil
        ))

        XCTAssertEqual(try fixture.engine.audioQueueSnapshot(source: .main).tracks.count, 114)
        XCTAssertEqual(fixture.player.timeClock.positionMs, 60_000)
    }

    @MainActor
    func testPlayReciterFindsALastSurahOlderThanTheNewestHistoryRows() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        try recordMisharyBehindManyRows(fixture.engine)

        fixture.bridge.execute(command: .playReciter(reciterId: Self.misharyId))

        XCTAssertEqual(fixture.player.currentTrackSummary?.surah, 36)
    }

    @MainActor
    func testBedtimeStartsTheSurahFromItsBeginningWithItsSoundAtFullMix() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        try fixture.engine.recordListeningHistory(ListeningHistoryRecord(
            id: "\(Self.misharyId)-\(Self.misharyHafs)-67",
            reciterId: Self.misharyId,
            rewayatId: Self.misharyHafs,
            surahNumber: 67,
            positionMs: 298_000,
            durationMs: 600_000,
            updatedAtMs: 1_000
        ), incrementPlays: false)

        fixture.bridge.execute(
            command: .startBedtime(surahId: 67, reciterId: nil, sleepMinutes: 0, ambient: .thunder)
        )

        XCTAssertEqual(fixture.player.currentTrackSummary?.surah, 67)
        XCTAssertEqual(fixture.player.timeClock.positionMs, 0)
        XCTAssertEqual(fixture.player.ambientMixer.activeTracks, [.thunder])
        XCTAssertEqual(fixture.player.ambientMixer.channel(for: .thunder).volume, 1)
    }

    // MARK: - Play and pause

    @MainActor
    func testWidgetPlayAndPauseActOnTheMainPlayerNotOnAdhkar() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        let player = fixture.player
        let adhkar = BayaanCoreModels.AudioTrack(
            id: "adhkar:91",
            source: .adhkar,
            title: "Morning Adhkar",
            subtitle: "",
            artist: "",
            url: "https://example.com/91.mp3",
            durationMs: 10_000,
            surah: nil,
            ayah: nil,
            localPath: nil,
            reciterId: nil,
            rewayahId: nil
        )

        // With nothing in the Main queue, the adhkar stay paused.
        _ = try player.startAdhkarSession(
            categoryId: "morning-adhkar",
            categoryTitle: "Morning Adhkar",
            items: [AdhkarItemSpecModel(track: adhkar)]
        )
        player.dispatch(.pause)
        fixture.backend.effects = []
        fixture.bridge.execute(command: .setPlayback(playing: true))
        XCTAssertEqual(player.activeChannel, .adhkar)
        XCTAssertTrue(fixture.backend.effects.isEmpty)

        player.loadQueue(source: .main, tracks: [Self.misharyTrack(18)], startIndex: 0, autoPlay: true)
        player.dispatch(.seekTo(positionMs: 18_500))
        player.dispatch(.pause)
        _ = try player.startAdhkarSession(
            categoryId: "morning-adhkar",
            categoryTitle: "Morning Adhkar",
            items: [AdhkarItemSpecModel(track: adhkar)]
        )

        // Pause while the adhkar play: the widget shows the surah, which is not playing.
        fixture.backend.effects = []
        fixture.bridge.execute(command: .setPlayback(playing: false))
        XCTAssertEqual(player.activeChannel, .adhkar)
        XCTAssertTrue(fixture.backend.effects.isEmpty)

        fixture.bridge.execute(command: .setPlayback(playing: true))
        XCTAssertEqual(player.activeChannel, .main)
        XCTAssertEqual(player.currentTrackSummary?.id, Self.misharyTrack(18).id)
        let reloadedSurah = fixture.backend.effects.contains { effect in
            guard case let .loadAndPlay(source, track, startPositionMs, _) = effect else { return false }
            return source == .main && track.surah == 18 && startPositionMs == 18_500
        }
        XCTAssertTrue(reloadedSurah, "got \(fixture.backend.effects)")

        fixture.bridge.execute(command: .setPlayback(playing: false))
        XCTAssertEqual(player.currentPlaybackStatus, .paused)
    }

    @MainActor
    func testWidgetPlayWithAnEmptyMainQueueLeavesTheReaderPlaying() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        _ = try fixture.engine.timestampsCacheSurahJson(
            rewayatId: "rw-mushaf",
            surah: 1,
            json: #"[{"surah_number":1,"ayah_number":1,"timestamp_from":0,"timestamp_to":4000,"duration":4000}]"#,
            source: "r2"
        )
        _ = try fixture.player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "rw-mushaf",
            reciterName: "Mushaf Reciter",
            serverUrl: "https://example.com/mushaf",
            surah: 1,
            startAyah: 1,
            reciterRewayahName: "Hafs",
            mushafRewayah: .hafs
        ))
        XCTAssertEqual(fixture.player.activeChannel, .mushaf)
        fixture.backend.effects = []

        fixture.bridge.execute(command: .setPlayback(playing: true))

        XCTAssertFalse(fixture.player.mushafState.paused)
        XCTAssertTrue(fixture.backend.effects.isEmpty, "got \(fixture.backend.effects)")
    }

    private static func misharyTrack(_ surah: UInt16) -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: "\(misharyId)-\(misharyHafs)-\(surah)",
            source: .main,
            title: "Surah \(surah)",
            subtitle: "",
            artist: "Mishary Alafasi",
            url: "https://example.com/\(surah).mp3",
            durationMs: 60_000,
            surah: surah,
            ayah: 1,
            localPath: nil,
            reciterId: misharyId,
            rewayahId: misharyHafs
        )
    }

    // MARK: - Playlists

    @MainActor
    func testPlaylistPlaysUploadsAndSkipsItemsThatCannotBeResolved() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        let engine = fixture.engine
        let file = fixture.tempDir.appendingPathComponent("mine.mp3")
        try Data([0]).write(to: file)
        try engine.upsertUserUpload(UserUploadRecord(
            id: "mine",
            localPath: file.path,
            originalFilename: "mine.mp3",
            title: "My Al-Mulk",
            reciterId: Self.abdulbasitId,
            surahNumber: 67,
            rewayah: "Hafs A'n Assem",
            uploadType: .surah,
            createdAtMs: 1,
            updatedAtMs: 1
        ))
        try engine.createPlaylist(
            UserPlaylistRecord(id: "playlist", name: "Playlist", createdAtMs: 1, updatedAtMs: 1)
        )
        func add(
            _ id: String,
            _ surah: UInt16,
            reciter: String,
            rewayah: String? = nil,
            upload: String? = nil,
            at index: UInt32
        ) throws {
            try engine.addPlaylistTrack(PlaylistTrackRecord(
                id: id,
                playlistId: "playlist",
                surahNumber: surah,
                reciterId: reciter,
                rewayatId: rewayah,
                userRecitationId: upload,
                orderIndex: index,
                addedAtMs: 1
            ))
        }
        // Mishary's first rewayah has no surah 36, so a rewayah that is gone must not fall back to it.
        try add("catalog", 36, reciter: Self.misharyId, rewayah: "gone", at: 0)
        try add("no-reciter", 18, reciter: "not-a-reciter", at: 1)
        try add("upload", 67, reciter: Self.abdulbasitId, upload: "mine", at: 2)
        try add("no-upload", 55, reciter: Self.misharyId, upload: "deleted", at: 3)
        let catalogTrackId = "\(Self.misharyId)-\(Self.misharyHafs)-36"
        try engine.recordListeningHistory(ListeningHistoryRecord(
            id: catalogTrackId,
            reciterId: Self.misharyId,
            rewayatId: Self.misharyHafs,
            surahNumber: 36,
            positionMs: 60_000,
            durationMs: 600_000,
            updatedAtMs: 1_000
        ), incrementPlays: false)

        fixture.bridge.execute(command: .playPlaylist(playlistId: "playlist", itemId: "upload"))
        XCTAssertEqual(fixture.player.queueTracks.map(\.id), ["upload-mine", catalogTrackId])
        let upload = try XCTUnwrap(fixture.player.currentTrackSummary)
        XCTAssertEqual(upload.id, "upload-mine")
        XCTAssertEqual(upload.title, "Al-Mulk", "A surah upload is named after its surah, not its own title")
        XCTAssertEqual(upload.reciterId, Self.abdulbasitId)
        XCTAssertEqual(upload.rewayahId, Self.abdulbasitHafs, "Timings are found by the stream, not by its name")
        XCTAssertEqual(upload.artist, "Abdulbasit Abdulsamad")
        XCTAssertEqual(upload.subtitle, upload.artist, "The stored rewayah is a raw slug, not a label")
        XCTAssertEqual(upload.localPath, file.path)
        XCTAssertEqual(upload.surah, 67)

        fixture.bridge.execute(command: .playPlaylist(playlistId: "playlist", itemId: "catalog"))
        XCTAssertEqual(fixture.player.queueTracks.map(\.id), [catalogTrackId, "upload-mine"])
        XCTAssertEqual(fixture.player.timeClock.positionMs, 0, "RN starts a playlist track from the beginning")
    }

    @MainActor
    func testPlaylistPlaysInTheOrderTheWidgetShows() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        let engine = fixture.engine
        try engine.createPlaylist(
            UserPlaylistRecord(id: "playlist", name: "Playlist", createdAtMs: 1, updatedAtMs: 1)
        )
        for (index, surah) in [UInt16(18), 36, 67].enumerated() {
            try engine.addPlaylistTrack(PlaylistTrackRecord(
                id: "item-\(surah)",
                playlistId: "playlist",
                surahNumber: surah,
                reciterId: Self.misharyId,
                rewayatId: Self.misharyHafs,
                orderIndex: UInt32(index),
                addedAtMs: Int64(index + 1)
            ))
        }
        XCTAssertEqual(
            try engine.listPlaylistTracks(playlistId: "playlist").map(\.surahNumber),
            [67, 36, 18],
            "The database lists newest first"
        )

        fixture.bridge.execute(command: .playPlaylist(playlistId: "playlist", itemId: nil))
        XCTAssertEqual(fixture.player.queueTracks.map(\.surah), [18, 36, 67])

        fixture.bridge.execute(command: .playPlaylist(playlistId: "playlist", itemId: "item-36"))
        XCTAssertEqual(fixture.player.queueTracks.map(\.surah), [36, 67, 18])
        XCTAssertEqual(fixture.player.currentTrackSummary?.surah, 36)
    }

    @MainActor
    func testSurahsStartedFromAWidgetAreNamedInTheAppLanguage() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        let engine = fixture.engine
        let yasin = try engine.surah(number: 36)
        let mulk = try engine.surah(number: 67)
        let reciter = try XCTUnwrap(engine.reciterDisplayName(reciterId: Self.misharyId, arabic: true))
        XCTAssertNotEqual(yasin.nameArabic, yasin.name)
        XCTAssertNotEqual(reciter, try XCTUnwrap(engine.reciter(id: Self.misharyId)).name)
        engine.setLanguage(.ar)

        fixture.bridge.execute(
            command: .playTrack(surahId: 36, reciterId: Self.misharyId, rewayatId: nil, ayah: nil)
        )
        XCTAssertEqual(fixture.player.currentTrackSummary?.title, yasin.nameArabic)
        XCTAssertEqual(fixture.player.currentTrackSummary?.artist, reciter)

        let file = fixture.tempDir.appendingPathComponent("mine.mp3")
        try Data([0]).write(to: file)
        try engine.upsertUserUpload(UserUploadRecord(
            id: "mine",
            localPath: file.path,
            originalFilename: "mine.mp3",
            surahNumber: 67,
            uploadType: .surah,
            createdAtMs: 1,
            updatedAtMs: 1
        ))
        try engine.createPlaylist(
            UserPlaylistRecord(id: "playlist", name: "Playlist", createdAtMs: 1, updatedAtMs: 1)
        )
        try engine.addPlaylistTrack(PlaylistTrackRecord(
            id: "catalog",
            playlistId: "playlist",
            surahNumber: 36,
            reciterId: Self.misharyId,
            orderIndex: 0,
            addedAtMs: 1
        ))
        try engine.addPlaylistTrack(PlaylistTrackRecord(
            id: "upload",
            playlistId: "playlist",
            surahNumber: 67,
            reciterId: Self.misharyId,
            userRecitationId: "mine",
            orderIndex: 1,
            addedAtMs: 2
        ))
        fixture.bridge.execute(command: .playPlaylist(playlistId: "playlist", itemId: nil))
        XCTAssertEqual(fixture.player.queueTracks.map(\.title), [yasin.nameArabic, mulk.nameArabic])
        XCTAssertEqual(fixture.player.queueTracks.first?.artist, reciter)
    }

    @MainActor
    func testWidgetsHaveADefaultReciterBeforeOneIsPicked() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        XCTAssertNil(try fixture.engine.getAppSettings().defaultReciterId)

        let snapshot = try XCTUnwrap(fixture.bridge.syncSnapshots())
        XCTAssertEqual(snapshot.bundle?.snapshot.defaultReciter?.id, Self.misharyId)
    }

    // MARK: - The app ends while it plays

    @MainActor
    private func writtenNowPlaying(_ fixture: Fixture) throws -> [String: Any] {
        let file = fixture.tempDir.appendingPathComponent("group", isDirectory: true)
            .appendingPathComponent(BayaanWidgetAppGroup.widgetsSubdirectory, isDirectory: true)
            .appendingPathComponent(BayaanWidgetAppGroup.snapshotFilename)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        return try XCTUnwrap(root["nowPlaying"] as? [String: Any])
    }

    @MainActor
    func testWidgetsShowPlayAtTheReachedPositionAfterTheAppWasSwipedAway() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        let surah = try fixture.engine.surah(number: 18)
        fixture.player.playSurah(surah, reciterId: Self.misharyId, rewayahId: Self.misharyHafs)
        fixture.player.audioBackendDidBecomeReady(durationMs: 1_800_000)
        fixture.player.audioBackendDidUpdatePosition(ms: 1_000, durationMs: 1_800_000)
        fixture.bridge.syncSnapshots()
        XCTAssertEqual(try writtenNowPlaying(fixture)["isPlaying"] as? Bool, true)

        fixture.player.audioBackendDidUpdatePosition(ms: 190_000, durationMs: 1_800_000)
        #if os(iOS)
        fixture.bridge.startObserving()
        defer { fixture.bridge.stopObserving() }
        NotificationCenter.default.post(name: UIApplication.willTerminateNotification, object: nil)
        #else
        fixture.bridge.handleAppWillTerminate()
        #endif

        let written = try writtenNowPlaying(fixture)
        XCTAssertEqual(written["isPlaying"] as? Bool, false)
        XCTAssertEqual(try XCTUnwrap((written["positionSec"] as? NSNumber)?.doubleValue), 190, accuracy: 1)
        XCTAssertEqual(fixture.player.currentPlaybackStatus, .paused)
        let recent = try XCTUnwrap(fixture.engine.listListeningHistory(limit: 1).first)
        XCTAssertEqual(Double(recent.positionMs), 190_000, accuracy: 1_000)
    }

    // MARK: - Commands queued before the observers exist

    @MainActor
    func testCommandQueuedBeforeObservingIsHandledOnStart() async throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        let surah = try fixture.engine.surah(number: 18)
        fixture.player.playSurah(surah, reciterId: Self.misharyId, rewayahId: Self.misharyHafs)
        fixture.player.dispatch(.pause)
        fixture.player.flushListeningProgress(synchronous: true)
        let savedTrackId = try XCTUnwrap(fixture.player.currentTrackSummary?.id)

        // A cold launch: a new engine and a player that has not restored its session.
        var config = BayaanFFI.defaultEngineConfig()
        config.userDbPath = fixture.tempDir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: config)
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let backend = WidgetLaneAudioBackend()
        let player = makePlayer(engine: engine, backend: backend, defaults: fixture.defaults)
        let bridge = BayaanWidgetSyncBridge(
            engine: engine,
            player: player,
            appGroupSuiteName: fixture.suiteName,
            overrideContainerURL: fixture.tempDir.appendingPathComponent("group", isDirectory: true)
        )
        let enqueuedAt = (Date().timeIntervalSince1970 * 1000).rounded(.down)
        let queued = #"[{"command":{"type":"setPlayback","playing":true},"enqueuedAt":\#(Int64(enqueuedAt))}]"#
        fixture.defaults.set(queued, forKey: BayaanWidgetAppGroup.commandQueueKey)

        bridge.startObserving()
        defer { bridge.stopObserving() }
        let handledKey = BayaanWidgetAppGroup.commandsHandledThroughKey
        for _ in 0..<60 where fixture.defaults.double(forKey: handledKey) < enqueuedAt {
            try await Task.sleep(nanoseconds: 50_000_000)
        }

        XCTAssertGreaterThanOrEqual(fixture.defaults.double(forKey: handledKey), enqueuedAt)
        XCTAssertNil(fixture.defaults.string(forKey: BayaanWidgetAppGroup.commandQueueKey))
        XCTAssertEqual(bridge.lastCommandsExecutedCount, 1)
        XCTAssertEqual(player.currentTrackSummary?.id, savedTrackId)
        XCTAssertNotEqual(player.currentPlaybackStatus, .paused)
    }

    // MARK: - Adhkar widget play button

    @MainActor
    func testAdhkarWidgetPlaysTheWholeListFromItsDhikrAndNeverPauses() throws {
        let fixture = try makeAdhkarFixture()
        defer { fixture.tearDown() }
        let store = AdhkarPlaybackCoordinator.shared
        store.resetAndRehydrate(engine: fixture.engine)
        defer { store.stop(engine: fixture.engine, player: fixture.player) }

        let listId = "morning-adhkar"
        let items = try fixture.engine.adhkarBuildPlayAllQueueForSuperCategory(listId).items
        let playable = items.filter(\.playable)
        XCTAssertGreaterThan(playable.count, 4)
        let requested = playable[3]

        fixture.bridge.execute(command: .playAdhkar(superId: listId, dhikrId: requested.dhikrId))
        XCTAssertEqual(store.session?.mode, .all)
        XCTAssertEqual(store.currentItem?.dhikrId, requested.dhikrId)
        XCTAssertEqual(fixture.player.currentTrackSummary?.id, "adhkar:\(requested.dhikrId)")

        // A stale widget still shows play for the dhikr that is already playing.
        fixture.bridge.execute(command: .playAdhkar(superId: listId, dhikrId: requested.dhikrId))
        XCTAssertNotEqual(store.session?.status, .paused)

        // A paused session resumes and moves to the dhikr on the widget.
        fixture.bridge.execute(command: .setAdhkarPlayback(playing: false))
        XCTAssertEqual(store.session?.status, .paused)
        fixture.bridge.execute(command: .playAdhkar(superId: listId, dhikrId: playable[1].dhikrId))
        XCTAssertNotEqual(store.session?.status, .paused)
        XCTAssertEqual(store.currentItem?.dhikrId, playable[1].dhikrId)

        // A dhikr without audio starts from the next one that has it.
        if let silent = items.firstIndex(where: { !$0.playable }),
           let next = items[silent...].first(where: \.playable)
        {
            fixture.bridge.execute(command: .playAdhkar(superId: listId, dhikrId: items[silent].dhikrId))
            XCTAssertEqual(store.currentItem?.dhikrId, next.dhikrId)
        }
    }

    @MainActor
    func testAdhkarPlayAndPauseNeedASessionAndCountALoadingOneAsPlaying() throws {
        let fixture = try makeAdhkarFixture()
        defer { fixture.tearDown() }
        let store = AdhkarPlaybackCoordinator.shared
        store.resetAndRehydrate(engine: fixture.engine)
        defer { store.stop(engine: fixture.engine, player: fixture.player) }

        fixture.bridge.execute(command: .setAdhkarPlayback(playing: true))
        XCTAssertNil(store.session)
        XCTAssertNil(fixture.player.currentTrackSummary)

        store.pressPlayAll(listId: "morning-adhkar", engine: fixture.engine, player: fixture.player)
        XCTAssertEqual(store.session?.status, .loading)
        fixture.bridge.execute(command: .setAdhkarPlayback(playing: true))
        XCTAssertEqual(store.session?.status, .loading)
        fixture.bridge.execute(command: .setAdhkarPlayback(playing: false))
        XCTAssertEqual(store.session?.status, .paused)
    }

    // MARK: - Now playing Live Activity

    @MainActor
    func testTheLiveActivityNamesAQueueBuiltInArabicInTheLanguageOfNow() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        let driver = AdhkarActivityDriverDouble()
        fixture.bridge.liveActivityDriver = driver
        func play(id: String) {
            fixture.player.loadQueue(source: .main, tracks: [BayaanCoreModels.AudioTrack(
                id: id, source: .main, title: "الفاتحة", subtitle: "", artist: "مشاري العفاسي",
                url: "https://example.com/001.mp3", surah: 1, reciterId: Self.misharyId, rewayahId: Self.misharyHafs
            )], autoPlay: true)
            fixture.bridge.syncLiveActivitiesFromLiveStores()
        }

        play(id: "built-in-arabic")
        XCTAssertEqual(driver.nowPlaying?.reciterName, "Mishary Alafasi")
        XCTAssertEqual(driver.nowPlaying?.surahName, try fixture.engine.surah(number: 1).name)
        // What the user typed for an upload is kept.
        play(id: "upload-mine")
        XCTAssertEqual(driver.nowPlaying?.reciterName, "مشاري العفاسي")
        XCTAssertEqual(driver.nowPlaying?.surahName, "الفاتحة")
    }

    // MARK: - Adhkar Live Activity

    @MainActor
    func testTheLiveActivityOfOneDhikrShowsItsPlaceInTheList() async throws {
        let fixture = try makeAdhkarFixture()
        defer { fixture.tearDown() }
        let driver = AdhkarActivityDriverDouble()
        fixture.bridge.liveActivityDriver = driver
        let store = AdhkarPlaybackCoordinator.shared
        store.resetAndRehydrate(engine: fixture.engine)
        defer { store.stop(engine: fixture.engine, player: fixture.player) }
        let items = try fixture.engine.adhkarBuildPlayAllQueueForSuperCategory("morning-adhkar").items
        XCTAssertGreaterThan(items.count, 4)

        store.pressCard(
            listId: "morning-adhkar",
            dhikrId: items[3].dhikrId,
            engine: fixture.engine,
            player: fixture.player
        )
        fixture.player.audioBackendDidBecomeReady(durationMs: 60_000)
        store.syncFromPlayer(player: fixture.player, engine: fixture.engine)
        XCTAssertEqual(store.session?.mode, .single)
        await fixture.bridge.syncAdhkarLiveActivity().value

        XCTAssertEqual(driver.calls, ["start 4"])
        XCTAssertEqual(driver.lastTotal, UInt32(items.count))
    }

    @MainActor
    func testStoppingPlayAllEndsItsLiveActivity() async throws {
        let fixture = try makeAdhkarFixture()
        defer { fixture.tearDown() }
        let driver = AdhkarActivityDriverDouble()
        fixture.bridge.liveActivityDriver = driver
        let store = AdhkarPlaybackCoordinator.shared
        store.resetAndRehydrate(engine: fixture.engine)
        defer { store.stop(engine: fixture.engine, player: fixture.player) }

        // Through the snapshot, as after an audio transition.
        func sync() async throws {
            fixture.bridge.syncLiveActivities(from: try fixture.engine.buildWidgetSnapshot(time: .now()))
            await fixture.bridge.syncAdhkarLiveActivity().value
        }

        store.pressPlayAll(listId: "morning-adhkar", engine: fixture.engine, player: fixture.player)
        // An activity starts only once the clip plays.
        fixture.player.audioBackendDidBecomeReady(durationMs: 60_000)
        store.syncFromPlayer(player: fixture.player, engine: fixture.engine)
        XCTAssertEqual(store.session?.status, .playing)
        try await sync()
        XCTAssertEqual(driver.calls.count, 1)
        XCTAssertEqual(driver.calls.first?.hasPrefix("start "), true)

        store.stop(engine: fixture.engine, player: fixture.player)
        try await sync()
        XCTAssertEqual(driver.calls.last, "end")
    }

    private func adhkarSession(
        status: AdhkarPlaybackStatusModel,
        lastActiveAtMs: Int64,
        listId: String = "morning-adhkar",
        index: UInt32 = 1,
        mode: AdhkarPlaybackModeModel = .all
    ) -> AdhkarPlaybackSessionModel {
        let items = (0..<3).map { index in
            AdhkarPlayAllItemModel(
                index: UInt32(index),
                dhikrId: "dhikr-\(index)",
                categoryId: "category",
                audioFile: "\(index).mp3",
                remoteUrl: nil,
                playable: true,
                repeatCount: 1,
                preview: "preview \(index)"
            )
        }
        return AdhkarPlaybackSessionModel(
            listId: listId,
            listTitle: "Morning Adhkar",
            items: items,
            index: index,
            mode: mode,
            loopSingle: false,
            status: status,
            error: false,
            trackToken: 1,
            positionSec: 0,
            durationSec: nil,
            lastActiveAtMs: lastActiveAtMs
        )
    }

    /// A planner whose activity shows `session`, sent at `nowMs`.
    private func livePlanner(
        _ session: AdhkarPlaybackSessionModel,
        nowMs: Int64
    ) -> AdhkarActivityPlanner {
        var planner = AdhkarActivityPlanner()
        let plan = planner.plan(session: session, otherSourceActive: false, nowMs: nowMs)
        guard case let .start(key, payload) = plan else {
            XCTFail("A playing session must plan a start, got \(plan)")
            return planner
        }
        planner.didStart(key, payload, result: .started, nowMs: nowMs)
        return planner
    }

    func testAdhkarLiveActivityEndsWithTheSessionAndAfterALongPause() {
        let nowMs: Int64 = 1_766_500_000_000
        let playing = adhkarSession(status: .playing, lastActiveAtMs: nowMs)
        let loading = adhkarSession(status: .loading, lastActiveAtMs: nowMs)
        let paused = adhkarSession(status: .paused, lastActiveAtMs: nowMs - 60_000)
        let longPaused = adhkarSession(status: .paused, lastActiveAtMs: nowMs - 15 * 60_000)

        var idle = AdhkarActivityPlanner()
        guard case let .start(_, started) = idle.plan(session: playing, otherSourceActive: false, nowMs: nowMs) else {
            return XCTFail("A playing session starts an activity")
        }
        XCTAssertEqual(started.preview, "preview 1")
        XCTAssertEqual(started.position, 2)
        XCTAssertEqual(started.total, 3)
        XCTAssertTrue(started.isPlaying)
        XCTAssertEqual(idle.plan(session: loading, otherSourceActive: false, nowMs: nowMs), .nothing)
        XCTAssertEqual(
            idle.plan(session: paused, otherSourceActive: false, nowMs: nowMs),
            .nothing,
            "A restored paused session starts no activity"
        )

        var live = livePlanner(playing, nowMs: nowMs)
        XCTAssertEqual(
            live.plan(session: nil, otherSourceActive: false, nowMs: nowMs),
            .end,
            "Stop and the end of the list clear the session"
        )
        XCTAssertEqual(
            live.plan(session: loading, otherSourceActive: false, nowMs: nowMs),
            .nothing,
            "Loading reads as playing"
        )
        guard case let .update(_, pausedPayload) = live.plan(session: paused, otherSourceActive: false, nowMs: nowMs)
        else { return XCTFail("A pause updates the activity") }
        XCTAssertFalse(pausedPayload.isPlaying)
        XCTAssertEqual(live.plan(session: paused, otherSourceActive: true, nowMs: nowMs), .end)
        XCTAssertEqual(live.plan(session: longPaused, otherSourceActive: false, nowMs: nowMs), .end)
        XCTAssertEqual(live.nextCheckAtMs(session: paused), paused.lastActiveAtMs + 15 * 60_000)
    }

    func testLoopedDhikrRefreshesItsLiveActivityBeforeItGoesStale() {
        let nowMs: Int64 = 1_766_500_000_000
        let looped = adhkarSession(status: .playing, lastActiveAtMs: nowMs, mode: .single)
        var planner = livePlanner(looped, nowMs: nowMs)
        let dueAtMs = nowMs + 8 * 60_000
        XCTAssertEqual(planner.nextCheckAtMs(session: looped), dueAtMs)
        XCTAssertGreaterThan(AdhkarActivityPlanner.staleAtMs(session: looped, nowMs: nowMs), dueAtMs)
        XCTAssertEqual(planner.plan(session: looped, otherSourceActive: false, nowMs: dueAtMs - 1), .nothing)
        guard case let .update(key, payload) = planner.plan(session: looped, otherSourceActive: false, nowMs: dueAtMs)
        else { return XCTFail("An unchanged playing activity is sent again before it goes stale") }
        planner.didUpdate(key, payload, succeeded: true, nowMs: dueAtMs)
        XCTAssertEqual(planner.nextCheckAtMs(session: looped), dueAtMs + 8 * 60_000)
    }

    @MainActor
    func testDismissedAdhkarLiveActivityStaysAwayUntilTheSessionChanges() async throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        let driver = AdhkarActivityDriverDouble()
        fixture.bridge.liveActivityDriver = driver
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        func reconcile(_ session: AdhkarPlaybackSessionModel?) async {
            await fixture.bridge.reconcileAdhkarActivity(session: session, nowMs: nowMs)
        }

        await reconcile(adhkarSession(status: .playing, lastActiveAtMs: nowMs, index: 0))
        XCTAssertEqual(driver.calls, ["start 1"])

        driver.isOnScreen = false
        await reconcile(adhkarSession(status: .playing, lastActiveAtMs: nowMs, index: 1))
        await reconcile(adhkarSession(status: .paused, lastActiveAtMs: nowMs, index: 1))
        await reconcile(adhkarSession(status: .playing, lastActiveAtMs: nowMs, index: 2))
        XCTAssertEqual(driver.calls, ["start 1", "update 2"])

        await reconcile(adhkarSession(status: .playing, lastActiveAtMs: nowMs, listId: "evening-adhkar", index: 0))
        XCTAssertEqual(driver.calls, ["start 1", "update 2", "start 1"])

        driver.isOnScreen = false
        await reconcile(adhkarSession(status: .playing, lastActiveAtMs: nowMs, listId: "evening-adhkar", index: 1))
        await reconcile(nil)
        await reconcile(adhkarSession(status: .playing, lastActiveAtMs: nowMs, listId: "evening-adhkar", index: 0))
        XCTAssertEqual(driver.calls.suffix(2), ["update 2", "start 1"], "The end of the session lifts the suppression")
        await reconcile(nil)
        XCTAssertEqual(driver.calls.last, "end")
    }

    @MainActor
    func testAdhkarLiveActivityRefusedInTheBackgroundIsRetried() async throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        let driver = AdhkarActivityDriverDouble()
        fixture.bridge.liveActivityDriver = driver
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let playing = adhkarSession(status: .playing, lastActiveAtMs: nowMs, mode: .single)

        driver.startResult = .deferred
        await fixture.bridge.reconcileAdhkarActivity(session: playing, nowMs: nowMs)
        driver.startResult = .started
        await fixture.bridge.reconcileAdhkarActivity(session: playing, nowMs: nowMs)
        await fixture.bridge.reconcileAdhkarActivity(session: playing, nowMs: nowMs)
        XCTAssertEqual(driver.calls, ["start 2", "start 2"])

        let paused = adhkarSession(status: .paused, lastActiveAtMs: nowMs, mode: .single)
        await fixture.bridge.endPausedAdhkarActivity(session: paused)
        XCTAssertEqual(driver.calls.last, "end")
        let dismissAt = try XCTUnwrap(driver.dismissAt)
        XCTAssertEqual(dismissAt.timeIntervalSince1970, Double(nowMs) / 1000 + 15 * 60, accuracy: 0.01)

        await fixture.bridge.reconcileAdhkarActivity(session: playing, nowMs: nowMs)
        XCTAssertEqual(driver.calls.last, "start 2", "Play after the background end starts a new activity")
        await fixture.bridge.reconcileAdhkarActivity(session: nil, nowMs: nowMs)
    }

    // MARK: - Widget reloads

    private func widgetTrack(surah: UInt16) -> WidgetTrackModel {
        WidgetTrackModel(
            surahId: surah,
            surahName: "Surah \(surah)",
            reciterId: "reciter",
            reciterName: "Reciter",
            rewayatId: nil,
            artworkFile: nil,
            isUserUpload: false
        )
    }

    private func playingDocument(
        surah: UInt16 = 18,
        atSec: Int64,
        positionSec: Double,
        isPlaying: Bool = true,
        rate: Double = 1,
        adhkar: WidgetAdhkarPlaybackModel? = nil
    ) -> WidgetSnapshotDocumentModel {
        WidgetSnapshotDocumentModel(
            generatedAt: 1_766_500_000_000 + atSec * 1000,
            nowPlaying: WidgetNowPlayingModel(
                track: widgetTrack(surah: surah),
                isPlaying: isPlaying,
                positionSec: positionSec,
                durationSec: 1_800,
                rate: rate
            ),
            adhkar: adhkar
        )
    }

    func testOnlyWidgetsWithNewContentReload() {
        let start = playingDocument(atSec: 0, positionSec: 100)
        func changed(_ next: WidgetSnapshotDocumentModel) -> Set<WidgetKindModel> {
            WidgetChangeDetector.changedKinds(from: start, to: next)
        }
        let listening: Set<WidgetKindModel> = [.continueListening, .bayaanNow]
        let playButtons: Set<WidgetKindModel> = [
            .continueListening, .bayaanNow, .ayahOfTheDay, .libraryShelf, .reciterSpotlight,
            .quickSurah, .pinnedReciter, .bedtime, .recentlyPlayed,
        ]

        XCTAssertEqual(changed(playingDocument(atSec: 5, positionSec: 105)), [], "A playback tick changes nothing")
        XCTAssertEqual(changed(playingDocument(atSec: 5, positionSec: 135)), listening, "A seek")
        XCTAssertEqual(changed(playingDocument(atSec: 5, positionSec: 105, isPlaying: false)), playButtons)
        XCTAssertEqual(changed(playingDocument(surah: 19, atSec: 5, positionSec: 0)), playButtons)
        let adhkar = WidgetAdhkarPlaybackModel(superId: "morning-adhkar", dhikrId: "1", isPlaying: true)
        XCTAssertEqual(
            changed(playingDocument(atSec: 5, positionSec: 105, adhkar: adhkar)),
            [.adhkar, .bayaanNow]
        )

        let fast = playingDocument(atSec: 0, positionSec: 100, rate: 2)
        XCTAssertEqual(
            WidgetChangeDetector.changedKinds(from: fast, to: playingDocument(atSec: 10, positionSec: 120, rate: 2)),
            []
        )
        XCTAssertEqual(
            WidgetChangeDetector.changedKinds(from: nil, to: start),
            Set(WidgetKindModel.allCases),
            "Nothing is known about the files of an earlier process"
        )

        let timer = WidgetContentDocumentModel(sleepTimerEndsAt: 1_766_500_900_000)
        func changed(_ next: WidgetContentDocumentModel) -> Set<WidgetKindModel> {
            WidgetChangeDetector.changedKinds(from: timer, to: next)
        }
        XCTAssertEqual(changed(WidgetContentDocumentModel(generatedAt: 5, sleepTimerEndsAt: 1_766_500_900_700)), [])
        XCTAssertEqual(
            changed(WidgetContentDocumentModel(sleepTimerEndsAt: 1_766_501_800_000)),
            [.bedtime, .bayaanNow]
        )
        XCTAssertEqual(
            changed(WidgetContentDocumentModel(downloadCount: 1, sleepTimerEndsAt: 1_766_500_900_000)),
            [.libraryShelf]
        )
    }

    /// `generatedAt` of the `snapshot.json` in the fixture's App Group folder.
    @MainActor
    private func writtenSnapshotTime(_ fixture: Fixture) throws -> Int64 {
        let url = fixture.tempDir.appendingPathComponent("group/widgets/snapshot.json")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        return try XCTUnwrap(json?["generatedAt"] as? NSNumber).int64Value
    }

    @MainActor
    func testUnchangedSnapshotIsNotWrittenAgain() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        let start = Date()
        func sync(afterSec seconds: TimeInterval, kinds: [WidgetKindModel]? = nil) -> Int64? {
            let time = BayaanCoreModels.LocalTimeContext.now(date: start.addingTimeInterval(seconds))
            return fixture.bridge.syncSnapshots(changedKinds: kinds, time: time)?.generatedAtMs
        }

        let first = try XCTUnwrap(sync(afterSec: 0))
        XCTAssertEqual(try writtenSnapshotTime(fixture), first)
        let second = try XCTUnwrap(sync(afterSec: 1))
        XCTAssertGreaterThan(second, first)
        XCTAssertEqual(try writtenSnapshotTime(fixture), first, "Only the time is new")

        // After a command that changed nothing, the widget still needs a newer file.
        let forced = try XCTUnwrap(sync(afterSec: 2, kinds: [.continueListening]))
        XCTAssertEqual(try writtenSnapshotTime(fixture), forced)

        let surah = try fixture.engine.surah(number: 18)
        fixture.player.playSurah(surah, reciterId: Self.misharyId, rewayahId: Self.misharyHafs)
        let playing = try XCTUnwrap(sync(afterSec: 3))
        XCTAssertEqual(try writtenSnapshotTime(fixture), playing)
    }

    @MainActor
    func testALaterSyncKeepsTheReloadsOfTheOneItReplaces() async throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        _ = await fixture.bridge.syncSnapshotsAsync()
        let first = try writtenSnapshotTime(fixture)
        try await Task.sleep(nanoseconds: 5_000_000)

        // Nothing changed, so only the kind asked for by the first call makes this write.
        fixture.bridge.scheduleSync(changedKinds: [.libraryShelf], delayMilliseconds: 60_000)
        _ = await fixture.bridge.syncSnapshotsAsync()
        let merged = try writtenSnapshotTime(fixture)
        XCTAssertGreaterThan(merged, first)
        fixture.bridge.stopObserving()
    }

    @MainActor
    func testArtworkIsFetchedForEverythingTheWidgetsList() throws {
        let fixture = try makeReciterFixture()
        defer { fixture.tearDown() }
        let engine = fixture.engine
        try engine.recordListeningHistory(ListeningHistoryRecord(
            id: "\(Self.abdulbasitId)-\(Self.abdulbasitWarsh)-67",
            reciterId: Self.abdulbasitId,
            rewayatId: Self.abdulbasitWarsh,
            surahNumber: 67,
            positionMs: 1_000,
            durationMs: 600_000,
            updatedAtMs: 1_000
        ), incrementPlays: false)
        try engine.createPlaylist(
            UserPlaylistRecord(id: "playlist", name: "Playlist", createdAtMs: 1, updatedAtMs: 1)
        )
        try engine.addPlaylistTrack(PlaylistTrackRecord(
            id: "item",
            playlistId: "playlist",
            surahNumber: 55,
            reciterId: Self.misharyId,
            rewayatId: nil,
            userRecitationId: nil,
            orderIndex: 0,
            addedAtMs: 1
        ))
        fixture.player.loadQueue(
            source: .main,
            tracks: [19, 20].map { surah in
                BayaanCoreModels.AudioTrack(
                    id: "\(Self.misharyId)-\(Self.misharyHafs)-\(surah)",
                    source: .main,
                    title: "Surah \(surah)",
                    subtitle: "",
                    artist: "Mishary Alafasi",
                    url: "https://example.com/\(surah).mp3",
                    durationMs: 60_000,
                    surah: surah,
                    ayah: 1,
                    localPath: nil,
                    reciterId: Self.misharyId,
                    rewayahId: Self.misharyHafs
                )
            },
            startIndex: 0,
            autoPlay: true
        )

        let bundle = try XCTUnwrap(engine.buildWidgetSnapshot(time: .now()).bundle)
        let targets = BayaanWidgetSyncBridge.artworkTargets(in: bundle)
        XCTAssertTrue(
            targets.surahIds.isSuperset(of: [19, 20, 67, 55]),
            "Now playing, up next, recent and playlist surahs, got \(targets.surahIds)"
        )
        XCTAssertTrue(targets.reciterIds.isSuperset(of: [Self.misharyId, Self.abdulbasitId]))
        XCTAssertTrue(targets.reciterIds.isSuperset(of: bundle.content.spotlight.map(\.id)))
    }

    // @ai-start
    @MainActor
    func testAFailedTasbeehDrainKeepsOldAndNewTaps() throws {
        let fixture = try makeReciterFixture()
        defer { try? FileManager.default.removeItem(at: fixture.tempDir) }
        let key = "widgets.pendingTasbeeh"
        func queued() throws -> [String] {
            let json = try XCTUnwrap(fixture.defaults.string(forKey: key))
            let list = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
            return list.compactMap { $0["dhikrId"] as? String }
        }
        let taken = #"[{"dhikrId":"a","count":3,"day":"2026-12-25","reset":false}]"#

        BayaanWidgetSyncBridge.restorePendingTasbeeh(taken, in: fixture.defaults)
        XCTAssertEqual(try queued(), ["a"])

        // Tapped again while the drain was running.
        fixture.defaults.set(#"[{"dhikrId":"b","count":1,"day":"2026-12-25","reset":false}]"#, forKey: key)
        BayaanWidgetSyncBridge.restorePendingTasbeeh(taken, in: fixture.defaults)
        XCTAssertEqual(try queued(), ["a", "b"])
    }
    // @ai-end
}
