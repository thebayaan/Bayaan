// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class AudioBackendLaneRecordingBackend: AudioExecutionBackend {
    var recordedEffects: [AudioEffect] = []

    func execute(effect: AudioEffect) {
        recordedEffects.append(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 { 0 }

    var lockScreens: [BayaanCoreModels.LockScreenMetadata] {
        recordedEffects.compactMap { effect in
            if case let .updateLockScreen(metadata, _) = effect { return metadata }
            return nil
        }
    }
}

final class ListeningAudioBackendTests: XCTestCase {
    private static let recitersJson = """
    [
        {
            "id": "abdul-basit",
            "name": "Abdul Basit Abdul Samad",
            "name_arabic": "عبد الباسط عبد الصمد",
            "slug": "abdul-basit",
            "rewayat": [
                {
                    "id": "rw-warsh",
                    "name": "Warsh A'n Nafi'",
                    "style": "Murattal",
                    "server": "https://server7.mp3quran.net/basit/warsh",
                    "surah_list": [1, 2],
                    "surah_total": 2
                },
                {
                    "id": "rw-hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://server7.mp3quran.net/basit",
                    "surah_list": [1, 2],
                    "surah_total": 2
                }
            ]
        },
        {
            "id": "hasan-saleh",
            "name": "Hasan Saleh",
            "name_arabic": "حسن صالح",
            "slug": "hasan-saleh",
            "rewayat": [
                {
                    "id": "65962996-0864-4ef9-9001-932fdc87c8f8",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://server.example.com/saleh",
                    "surah_list": [1, 2],
                    "surah_total": 2
                }
            ]
        }
    ]
    """

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("listening_backend_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeEngine() throws -> UniFfiBayaanEngine {
        var config = BayaanFFI.defaultEngineConfig()
        config.userDbPath = try makeTempDir().appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: config)
        _ = try engine.loadRecitersJson(Self.recitersJson)
        return engine
    }

    @MainActor
    private func makePlayer(
        engine: UniFfiBayaanEngine,
        bundledDataRoots: [URL] = []
    ) throws -> (BayaanAudioPlayer, AudioBackendLaneRecordingBackend, BayaanAudioSessionCoordinator) {
        let suiteName = "com.bayaan.tests.listeningBackend.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = AudioBackendLaneRecordingBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
            audioSessionCoordinator: coordinator,
            documentsDirectory: try makeTempDir(),
            bundledDataRoots: bundledDataRoots,
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.listeningBackend"
        )
        return (player, backend, coordinator)
    }

    private func track(
        id: String = "backend-main",
        url: String = "https://example.com/002.mp3",
        localPath: String? = nil,
        rewayahId: String = "rw-hafs"
    ) -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: id,
            source: .main,
            title: "Al-Baqarah",
            subtitle: "Hafs",
            artist: "Abdul Basit Abdul Samad",
            url: url,
            durationMs: 600_000,
            surah: 2,
            ayah: 1,
            localPath: localPath,
            reciterId: "abdul-basit",
            rewayahId: rewayahId
        )
    }

    // MARK: - Start position of a new item

    func testASeekBeforeTheStartLandedReplacesIt() {
        var seek = PrimaryStartSeek(startMs: 600_000)
        seek.userSeek(toMs: 120_000)
        XCTAssertEqual(seek.pendingMs, 120_000)
        XCTAssertEqual(seek.position(playerMs: 0), 120_000, "A tick of the unsought item is not the position")
        seek.userSeek(toMs: 0)
        XCTAssertNil(seek.pendingMs)

        var landed = PrimaryStartSeek(startMs: 600_000)
        landed.landed()
        landed.userSeek(toMs: 5_000)
        XCTAssertNil(landed.pendingMs, "A seek in a loaded item leaves nothing to wait for")
        XCTAssertEqual(landed.position(playerMs: 5_000), 5_000)
    }

    func testABrokenStreamReloadsWhereItWasLeft() {
        var playing = PrimaryStartSeek(startMs: 720_000)
        playing.landed()
        XCTAssertEqual(playing.reloadMs(lastKnownMs: 2_400_000), 2_400_000)
        XCTAssertEqual(PrimaryStartSeek(startMs: 720_000).reloadMs(lastKnownMs: 720_000), 720_000)
        XCTAssertEqual(PrimaryStartSeek().reloadMs(lastKnownMs: 0), 0)
    }

    // MARK: - Player decisions

    func testAPlayThatLeftThePlayerPausedIsReportedUnlessSomethingIsPending() {
        func refused(active: Bool = true, awaiting: Bool = false, paused: Bool = true, notReady: Bool = false,
                     atEnd: Bool = false, mic: Bool = false) -> Bool {
            AudioPlaybackDecisions.isPlayRefused(
                isPlaybackActive: active, isAwaitingStartSeek: awaiting, isPlayerPaused: paused,
                isItemNotReady: notReady, isAtEnd: atEnd, isMicCapture: mic
            )
        }
        XCTAssertTrue(refused())
        XCTAssertFalse(refused(active: false))
        XCTAssertFalse(refused(awaiting: true))
        XCTAssertFalse(refused(paused: false))
        XCTAssertFalse(refused(notReady: true))
        XCTAssertFalse(refused(atEnd: true))
        XCTAssertFalse(refused(mic: true))
    }

    func testAnItemIsFinishedOnlyWhenTheListenerIsAtItsEndToo() {
        func finished(_ lastKnownMs: UInt64, _ playerSeconds: Double, _ duration: Double) -> Bool {
            AudioPlaybackDecisions.isItemFinished(
                lastKnownMs: lastKnownMs, playerSeconds: playerSeconds, durationSeconds: duration
            )
        }
        XCTAssertTrue(finished(599_800, 599.8, 600))
        XCTAssertFalse(finished(1_000, 599.8, 600), "A seek back in the same batch has not moved the player yet")
        XCTAssertFalse(finished(599_800, 10, 600))
        XCTAssertFalse(finished(0, 0, .nan))
    }

    func testTheSessionIsReleasedOnlyWhenNothingPlays() {
        func release(_ mode: BayaanCoreModels.AudioSessionModeKind, interrupted: Bool, busy: Bool) -> Bool {
            AudioPlaybackDecisions.shouldReleaseSession(mode: mode, isInterrupted: interrupted, isPlayerBusy: busy)
        }
        XCTAssertTrue(release(.playback, interrupted: false, busy: false))
        XCTAssertFalse(release(.playback, interrupted: false, busy: true))
        XCTAssertFalse(release(.playback, interrupted: true, busy: false))
        XCTAssertFalse(release(.micCapture, interrupted: false, busy: false))
    }

    @MainActor
    func testPausingReleasesTheSessionAndASeekDoesNotTakeItBack() async throws {
        let engine = try makeEngine()
        let (player, _, coordinator) = try makePlayer(engine: engine)
        coordinator.idleReleaseDelayNs = 1_000_000

        player.loadQueue(source: .main, tracks: [track()], autoPlay: true)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(coordinator.currentMode, .playback)

        player.dispatch(.pause)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(coordinator.currentMode, .inactive)

        player.dispatch(.seekTo(positionMs: 30_000))
        XCTAssertEqual(coordinator.currentMode, .inactive)

        player.dispatch(.play)
        XCTAssertEqual(coordinator.currentMode, .playback)
    }

    /// A pause silences the ambient sound too, though Rust goes on calling it playing.
    @MainActor
    func testAPausedAmbientSoundDoesNotKeepTheSession() async throws {
        let engine = try makeEngine()
        let (player, _, coordinator) = try makePlayer(engine: engine)
        coordinator.idleReleaseDelayNs = 1_000_000
        player.ambientMixer.toggleTrack(.rain)
        player.loadQueue(source: .main, tracks: [track()], autoPlay: true)

        player.dispatch(.pause)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(coordinator.currentMode, .inactive)

        // Turned on by itself it is heard, and takes the session back.
        player.ambientMixer.toggleTrack(.rain)
        player.ambientMixer.toggleTrack(.ocean)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(coordinator.currentMode, .playback)

        // Its sheet closes with nothing else playing: the sound is only paused, and no command says so.
        player.ambientMixer.stopSamplingIfMainIdle(isMainActivelyPlaying: false)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(coordinator.currentMode, .inactive)

        let preset = try XCTUnwrap(AmbientPreset.allPresets.first)
        player.ambientMixer.applyPreset(preset)
        XCTAssertEqual(coordinator.currentMode, .playback)
        player.ambientMixer.stopAll()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(coordinator.currentMode, .inactive)
    }

    @MainActor
    func testAmbientSoundsFollowOnlyARealChangeOfTheRecitation() throws {
        let engine = try makeEngine()
        let (player, _, _) = try makePlayer(engine: engine)
        let mixer = player.ambientMixer
        player.loadQueue(source: .main, tracks: [track()], autoPlay: true)
        player.audioBackendDidBecomeReady(durationMs: 60_000)
        player.dispatch(.pause)

        mixer.toggleTrack(.rain)
        player.setSleepTimer(minutes: 30)
        player.addToQueue([track(id: "backend-next")])
        XCTAssertTrue(mixer.isAudible, "Turned on by itself, it is not part of the paused recitation")

        // Chosen while the recitation plays, it pauses with it.
        player.dispatch(.play)
        mixer.toggleTrack(.rain)
        mixer.toggleTrack(.ocean)
        XCTAssertTrue(mixer.isAudible)
        player.dispatch(.pause)
        XCTAssertTrue(mixer.isPausedWithMain)
        player.dispatch(.play)
        XCTAssertTrue(mixer.isAudible)
    }

    // MARK: - What to load

    func testARemovedDownloadPlaysItsStream() throws {
        let engine = try makeEngine()
        let docs = try makeTempDir()
        let file = docs.appendingPathComponent("002_abdul-basit_rw-hafs.mp3")
        let queued = track(id: "dl-1", url: file.absoluteString, localPath: file.path)
        func resolve() -> URL? {
            BayaanAudioURLResolver.resolvePlayableURL(
                for: queued,
                catalogueStream: { BayaanAudioURLResolver.catalogueStreamURL(for: queued, engine: engine) },
                documentsDirectory: docs,
                bundledDataRoots: []
            )
        }
        XCTAssertEqual(resolve()?.absoluteString, "https://server7.mp3quran.net/basit/002.mp3")

        try Data([1]).write(to: file)
        XCTAssertEqual(resolve()?.lastPathComponent, file.lastPathComponent)
        XCTAssertEqual(resolve()?.isFileURL, true)
    }

    func testADownloadAddressNeverPlaysAnotherRewayah() throws {
        let engine = try makeEngine()
        let docs = try makeTempDir()
        // Saved without a rewayah, so it holds the first one, Warsh.
        let file = docs.appendingPathComponent("002_abdul-basit.mp3")
        try Data([1]).write(to: file)
        let queued = track(id: "dl-2", url: file.absoluteString, localPath: file.path)
        let resolved = BayaanAudioURLResolver.resolvePlayableURL(
            for: queued,
            unkeyedRewayatId: "rw-warsh",
            catalogueStream: { BayaanAudioURLResolver.catalogueStreamURL(for: queued, engine: engine) },
            documentsDirectory: docs,
            bundledDataRoots: []
        )
        XCTAssertEqual(resolved?.absoluteString, "https://server7.mp3quran.net/basit/002.mp3")
    }

    func testASavedQueueTakesTheNewVersionOfAReplacedFileOnly() throws {
        let engine = try makeEngine()
        let docs = try makeTempDir()
        let rewayah = "65962996-0864-4ef9-9001-932fdc87c8f8"
        func resolve(_ saved: String) -> String? {
            let queued = BayaanCoreModels.AudioTrack(
                id: "saved-1", source: .main, title: "", subtitle: "", artist: "", url: saved, surah: 2,
                reciterId: "hasan-saleh", rewayahId: rewayah
            )
            return BayaanAudioURLResolver.resolvePlayableURL(
                for: queued,
                catalogueStream: { BayaanAudioURLResolver.catalogueStreamURL(for: queued, engine: engine) },
                documentsDirectory: docs,
                bundledDataRoots: []
            )?.absoluteString
        }
        let current = "https://server.example.com/saleh/002.mp3?v=2"
        XCTAssertEqual(resolve("https://server.example.com/saleh/002.mp3"), current)
        XCTAssertEqual(resolve("https://server.example.com/saleh/002.mp3?v=1"), current)
        let elsewhere = "https://server.example.com/other/002.mp3"
        XCTAssertEqual(resolve(elsewhere), elsewhere, "Another path is another recording")

        // A finished download plays, also offline, whichever version its file holds.
        let download = docs.appendingPathComponent("002_hasan-saleh_\(rewayah).mp3")
        try Data([1]).write(to: download)
        XCTAssertEqual(resolve("https://server.example.com/saleh/002.mp3"), download.absoluteString)
        XCTAssertEqual(resolve(current), download.absoluteString)
    }

    // MARK: - Ambient sounds

    func testAmbientSoundsFollowTheQuranOnly() {
        func followed(_ channel: AudioChannelKind, _ status: BayaanCoreModels.PlaybackStatus)
            -> BayaanCoreModels.PlaybackStatus {
            AudioPlaybackDecisions.ambientPrimaryStatus(channel: channel, status: status)
        }
        XCTAssertEqual(followed(.main, .playing), .playing)
        XCTAssertEqual(followed(.main, .ended), .ended)
        XCTAssertEqual(followed(.main, .error), .paused)
        XCTAssertEqual(followed(.adhkar, .playing), .paused)
        XCTAssertEqual(followed(.adhkar, .ended), .paused)
    }

    // MARK: - Other sources

    @MainActor
    func testAddToQueueDoesNotReplaceTheAudioOfAnotherSource() throws {
        func cuedMain(_ effects: [AudioEffect]) -> Bool {
            effects.contains { effect in
                if case .loadPaused(source: .main, _, _, _) = effect { return true }
                return false
            }
        }

        let engine = try makeEngine()
        let (player, backend, _) = try makePlayer(engine: engine)
        try startAdhkar(player, listId: "morning-adhkar")
        backend.recordedEffects = []
        player.addToQueue([track()])
        XCTAssertFalse(cuedMain(backend.recordedEffects))
        XCTAssertEqual(player.queueTracks.count, 1)

        let mushafEngine = try makeEngine()
        let (reader, readerBackend, _) = try makePlayer(engine: mushafEngine)
        let timings = (1...7).map { ayah in
            #"{"surah_number":1,"ayah_number":\#(ayah),"timestamp_from":\#((ayah - 1) * 4000),"#
                + #""timestamp_to":\#(ayah * 4000),"duration":4000}"#
        }
        _ = try mushafEngine.timestampsCacheSurahJson(
            rewayatId: "rw-mushaf", surah: 1, json: "[\(timings.joined(separator: ","))]", source: "r2"
        )
        _ = try reader.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "rw-mushaf", reciterName: "Mushaf Reciter", serverUrl: "https://example.com/mushaf",
            surah: 1, startAyah: 3, reciterRewayahName: "Hafs", mushafRewayah: .hafs
        ))
        readerBackend.recordedEffects = []
        reader.addToQueue([track()])
        XCTAssertFalse(cuedMain(readerBackend.recordedEffects))
        XCTAssertEqual(reader.activeChannel, .mushaf)
        XCTAssertEqual(reader.mushafState.paused, false)
    }

    // MARK: - Lock screen text

    @MainActor
    func testTheLockScreenNamesTheSurahAndReciterInArabic() throws {
        let engine = try makeEngine()
        engine.setLanguage(.ar)
        let (player, backend, _) = try makePlayer(engine: engine)

        player.loadQueue(source: .main, tracks: [track()], autoPlay: true)

        let shown = try XCTUnwrap(backend.lockScreens.last)
        XCTAssertEqual(shown.title, try engine.surah(number: 2).nameArabic)
        XCTAssertNotEqual(shown.artist, "Abdul Basit Abdul Samad")
        XCTAssertEqual(shown.artist, try engine.reciterDisplayName(reciterId: "abdul-basit", arabic: true))
    }

    @MainActor
    private func startAdhkar(_ player: BayaanAudioPlayer, listId: String) throws {
        let items = (1...2).map { index in
            AdhkarItemSpecModel(
                track: BayaanCoreModels.AudioTrack(
                    id: "backend-adhkar-\(index)",
                    source: .adhkar,
                    title: "Dhikr \(index)",
                    subtitle: "Morning",
                    artist: "Hisnul Muslim",
                    url: "https://example.com/adhkar_\(index).mp3",
                    durationMs: 10_000
                ),
                repeatCount: 1
            )
        }
        _ = try player.startAdhkarSession(categoryId: listId, categoryTitle: "أذكار الصباح", items: items)
    }

    @MainActor
    func testTheAdhkarPositionAndIllustrationAreShown() throws {
        let engine = try makeEngine()
        engine.setLanguage(.ar)
        let root = try makeTempDir()
        let images = root.appendingPathComponent("adhkar-images", isDirectory: true)
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        try Data([1]).write(to: images.appendingPathComponent("morning-adhkar-dark.png"))
        let (player, backend, _) = try makePlayer(engine: engine, bundledDataRoots: [root])

        try startAdhkar(player, listId: "morning-adhkar")

        let shown = try XCTUnwrap(backend.lockScreens.last)
        XCTAssertEqual(shown.title, "أذكار الصباح · ١ من ٢")
        XCTAssertEqual(shown.artworkUrl?.hasSuffix("adhkar-images/morning-adhkar-dark.png"), true)

        try startAdhkar(player, listId: "saved")
        XCTAssertNil(backend.lockScreens.last?.artworkUrl)
    }
}
