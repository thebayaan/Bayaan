// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class ListeningPanesRecordingBackend: AudioExecutionBackend {
    var recordedEffects: [AudioEffect] = []

    func execute(effect: AudioEffect) {
        recordedEffects.append(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 { 0 }
}

final class ListeningPanesTests: XCTestCase {
    @MainActor
    private func makePlayer(
        backend: ListeningPanesRecordingBackend? = nil
    ) throws -> (player: BayaanAudioPlayer, mixer: AmbientSoundsMixer) {
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator)
        let player = BayaanAudioPlayer(
            engine: try UniFfiBayaanEngine.inMemory(),
            backend: backend ?? ListeningPanesRecordingBackend(),
            ambientMixer: mixer,
            audioSessionCoordinator: coordinator
        )
        return (player, mixer)
    }

    private func mainTrack(surah: UInt16) -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: "panes-\(surah)",
            source: .main,
            title: "Surah \(surah)",
            subtitle: "Hafs",
            artist: "Reciter",
            url: "https://example.com/\(surah).mp3",
            durationMs: 90_000,
            surah: surah,
            ayah: 1,
            reciterId: "panes-reciter",
            rewayahId: "panes-hafs"
        )
    }

    // MARK: - Ambient sound

    @MainActor
    func testAmbientReturnsWithTheNextSurahAfterTheQueueEnds() throws {
        let (player, mixer) = try makePlayer()
        player.loadQueue(source: .main, tracks: [mainTrack(surah: 1)], startIndex: 0, autoPlay: true)
        mixer.selectSingleTrack(.rain)
        XCTAssertTrue(mixer.isAudible)

        player.audioBackendDidFinishCurrentItem()
        XCTAssertFalse(player.isActivelyPlaying)
        XCTAssertFalse(mixer.isAudible)
        XCTAssertTrue(mixer.isPausedWithMain)
        XCTAssertTrue(mixer.isMasterEnabled, "The sound stays selected, as RN keeps isEnabled")
        XCTAssertEqual(mixer.fadeOutCount, 1)

        player.loadQueue(source: .main, tracks: [mainTrack(surah: 112)], startIndex: 0, autoPlay: true)
        XCTAssertTrue(mixer.isAudible)
        XCTAssertGreaterThan(mixer.effectiveGain(for: .rain), 0)
    }

    @MainActor
    func testAmbientReturnsWithPlayAfterTheSleepTimerExpires() throws {
        let (player, mixer) = try makePlayer()
        player.loadQueue(source: .main, tracks: [mainTrack(surah: 2)], startIndex: 0, autoPlay: true)
        mixer.selectSingleTrack(.rain)

        player.setSleepTimer(minutes: 1)
        for _ in 0..<60 {
            player.tickSleepTimerOneSecond()
        }
        XCTAssertFalse(player.isActivelyPlaying)
        XCTAssertFalse(mixer.isAudible)
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0)

        player.dispatch(.play)
        XCTAssertTrue(mixer.isAudible)
        XCTAssertGreaterThan(mixer.effectiveGain(for: .rain), 0)
    }

    @MainActor
    func testPausedAmbientLoopIsNotRestartedByTheCrossfadeTicker() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("panes-silence-\(UUID().uuidString).wav")
        try silentWav(seconds: 10).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let loop = try XCTUnwrap(SeamlessAmbientLoopPlayer(url: url))
        loop.update(targetGain: 0.3)
        XCTAssertEqual(loop.targetGain, 0.3, accuracy: 0.0001)

        loop.pause()
        loop.tickCrossfade()
        XCTAssertEqual(loop.targetGain, 0)
        XCTAssertFalse(loop.isPlaying)

        loop.update(targetGain: 0.3)
        loop.stop()
        loop.tickCrossfade()
        XCTAssertEqual(loop.targetGain, 0)
        XCTAssertFalse(loop.isPlaying)
    }

    /// 8 kHz, 16-bit mono PCM; longer than 8 s so the loop player uses its crossfade path.
    private func silentWav(seconds: Int) -> Data {
        let sampleRate: UInt32 = 8_000
        let byteCount = UInt32(seconds) * sampleRate * 2
        var data = Data()
        func append32(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        func append16(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(Data("RIFF".utf8))
        append32(36 + byteCount)
        data.append(Data("WAVEfmt ".utf8))
        append32(16)
        append16(1)
        append16(1)
        append32(sampleRate)
        append32(sampleRate * 2)
        append16(2)
        append16(16)
        data.append(Data("data".utf8))
        append32(byteCount)
        data.append(Data(count: Int(byteCount)))
        return data
    }

    // MARK: - iPad Reciters pane

    private func makeReciter(surahList: [UInt16]) -> CatalogReciter {
        CatalogReciter(
            id: "panes-reciter",
            name: "Reciter",
            slug: "reciter",
            rewayat: [
                CatalogRewayatStream(
                    id: "panes-hafs",
                    reciterId: "panes-reciter",
                    rawName: "Hafs A'n Assem",
                    slug: "hafs",
                    displayName: "Hafs",
                    serverUrl: "https://example.com/reciter",
                    surahList: surahList
                ),
            ]
        )
    }

    @MainActor
    func testReciterPaneQueuesTheRestOfTheRecitationFromTheTappedSurah() throws {
        let (player, _) = try makePlayer()
        let engine = player.engine
        let reciter = makeReciter(surahList: [])
        let stream = reciter.rewayat[0]
        let surahs = TabletReciterPaneQueue.availableSurahs(engine.surahs(), in: stream)
        XCTAssertEqual(surahs.count, 114)

        let mulk = try XCTUnwrap(surahs.first(where: { $0.id == 67 }))
        let tracks = TabletReciterPaneQueue.tracks(
            startingAt: mulk,
            in: surahs,
            reciter: reciter,
            stream: stream,
            engine: engine,
            language: .en
        )
        let expected: [UInt16] = Array(67...114) + Array(1...66)
        XCTAssertEqual(tracks.compactMap(\.surah), expected)

        player.playPlaylist(tracks: tracks, startIndex: 0, autoPlay: true)
        XCTAssertEqual(player.playbackState.currentTrack?.surah, 67)
        player.audioBackendDidFinishCurrentItem()
        XCTAssertEqual(player.playbackState.currentTrack?.surah, 68)
    }

    @MainActor
    func testReciterPaneOffersOnlySurahsTheRecitationHas() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let reciter = makeReciter(surahList: [1, 36, 67])
        let stream = reciter.rewayat[0]
        let surahs = TabletReciterPaneQueue.availableSurahs(engine.surahs(), in: stream)
        XCTAssertEqual(surahs.map(\.id), [1, 36, 67])

        let tracks = TabletReciterPaneQueue.tracks(
            startingAt: surahs[1],
            in: surahs,
            reciter: reciter,
            stream: stream,
            engine: engine,
            language: .en
        )
        XCTAssertEqual(tracks.compactMap(\.surah), [36, 67, 1])
    }

    // MARK: - Repeat settings

    @MainActor
    func testRepeatSheetOpensOnTheRunningRangeNotOnTheVerseBeingRecited() {
        var studio = VerseRepeatStudioConfig(surahNumber: 2, fromAyah: 5, toAyah: 10, isActive: true)
        func range(surah: UInt16 = 2, from: UInt16? = nil, verse: VerseKey?) -> [UInt16] {
            let result = VerseRepeatStudioSheet.initialRange(
                surah: surah,
                fromAyah: from,
                toAyah: nil,
                activeVerse: verse,
                studio: studio
            )
            return [result.from, result.to]
        }
        XCTAssertEqual(range(verse: VerseKey(surah: 2, ayah: 8)), [5, 10])
        XCTAssertEqual(range(from: 20, verse: VerseKey(surah: 2, ayah: 8)), [20, 20])
        XCTAssertEqual(range(surah: 3, verse: VerseKey(surah: 3, ayah: 4)), [4, 4])

        studio.isActive = false
        XCTAssertEqual(range(verse: VerseKey(surah: 2, ayah: 3)), [3, 3], "A finished range is not offered again")
        XCTAssertEqual(range(verse: nil), [1, 1])
    }

    @MainActor
    func testVerseRangeModeAlsoWorksOnTheLastVerse() {
        func widened(_ from: UInt16, _ to: UInt16) -> [UInt16] {
            let result = VerseRepeatStudioSheet.widenedRange(from: from, to: to, totalVerses: 4)
            return [result.from, result.to]
        }
        XCTAssertEqual(widened(4, 4), [3, 4])
        XCTAssertEqual(widened(2, 2), [2, 3])
        XCTAssertEqual(widened(1, 3), [1, 3])
    }

    // MARK: - Speed options

    @MainActor
    func testSpeedOptionsUseTheTranslatedMultiplicationSign() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let previous = engine.currentLanguage()
        defer { engine.setLanguage(previous) }

        engine.setLanguage(.ar)
        XCTAssertEqual(ListeningFormatting.formattedSpeedOption(1.25, engine: engine, language: .ar), "١٫٢٥×")
        engine.setLanguage(.en)
        XCTAssertEqual(ListeningFormatting.formattedSpeedOption(1.25, engine: engine, language: .en), "1.25x")
        XCTAssertEqual(ListeningFormatting.formattedSpeedOption(1, engine: engine, language: .en), "1x")
    }

    // MARK: - Notices

    @MainActor
    func testNoticeLabelIncludesItsMessage() {
        func label(_ message: String?, _ language: LanguageCode) -> String {
            AudioNoticeToastBanner.accessibilityText(
                for: AudioNoticeModel(
                    kind: .playingRewayahSwitch,
                    preset: .done,
                    title: "Now reading",
                    message: message,
                    dedupeKey: "panes"
                ),
                language: language
            )
        }
        XCTAssertEqual(label("Warsh", .en), "Now reading, Warsh")
        XCTAssertEqual(label("Warsh", .ar), "Now reading، Warsh")
        XCTAssertEqual(label(nil, .en), "Now reading")
        XCTAssertEqual(label("", .en), "Now reading")
    }

    @MainActor
    func testRetryContinuesWhereTheSurahFailed() throws {
        let backend = ListeningPanesRecordingBackend()
        let (player, _) = try makePlayer(backend: backend)
        player.loadQueue(source: .main, tracks: [mainTrack(surah: 1), mainTrack(surah: 2)], startIndex: 1, autoPlay: true)
        player.audioBackendDidUpdatePosition(ms: 45_000, durationMs: 90_000)
        player.audioBackendDidEncounterError("offline")
        XCTAssertEqual(player.playbackState.status, .error)

        let notices = PlayerNoticesOverlayHost(player: player, engine: player.engine)
        XCTAssertTrue(notices.canRetryPlayback)
        backend.recordedEffects.removeAll()
        notices.retryPlayback()

        XCTAssertNil(player.activeNotice)
        XCTAssertEqual(loads(in: backend), ["main panes-2 45000"])
        XCTAssertEqual(player.playbackState.currentTrack?.surah, 2)
        XCTAssertEqual(player.playbackState.positionMs, 45_000)
    }

    @MainActor
    func testRetryAfterAFailedMushafLoadDoesNotStartTheMainQueue() throws {
        let backend = ListeningPanesRecordingBackend()
        let (player, _) = try makePlayer(backend: backend)
        player.loadQueue(source: .main, tracks: [mainTrack(surah: 2)], startIndex: 0, autoPlay: true)
        player.dispatch(.pause)
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "hafs-1",
            reciterName: "Reciter",
            serverUrl: "https://example.com/hafs-1",
            surah: 112,
            startAyah: 1,
            reciterRewayahName: "Hafs",
            mushafRewayah: .hafs
        ))
        player.audioBackendDidEncounterError("offline")
        XCTAssertEqual(player.activeNotice?.kind, .playbackFailure)

        let notices = PlayerNoticesOverlayHost(player: player, engine: player.engine)
        XCTAssertFalse(notices.canRetryPlayback)
        backend.recordedEffects.removeAll()
        notices.retryPlayback()

        XCTAssertNil(player.activeNotice)
        XCTAssertEqual(loads(in: backend), [])
        XCTAssertFalse(player.isActivelyPlaying)
    }

    @MainActor
    func testRetryAfterAFailedDhikrReloadsTheDhikr() throws {
        let backend = ListeningPanesRecordingBackend()
        let (player, _) = try makePlayer(backend: backend)
        player.loadQueue(source: .main, tracks: [mainTrack(surah: 2)], startIndex: 0, autoPlay: true)
        let dhikr = BayaanCoreModels.AudioTrack(
            id: "panes-dhikr",
            source: .adhkar,
            title: "Dhikr",
            subtitle: "Morning",
            artist: "Hisnul Muslim",
            url: "https://example.com/dhikr.mp3",
            durationMs: 10_000
        )
        _ = try player.startAdhkarSession(
            categoryId: "morning-adhkar",
            categoryTitle: "Morning Adhkar",
            items: [AdhkarItemSpecModel(track: dhikr, repeatCount: 1)],
            startIndex: 0,
            autoPlay: true
        )
        player.audioBackendDidEncounterError("offline")
        backend.recordedEffects.removeAll()
        PlayerNoticesOverlayHost(player: player, engine: player.engine).retryPlayback()

        XCTAssertEqual(loads(in: backend), ["adhkar panes-dhikr 0"])
        XCTAssertEqual(player.playbackState.activeSource, .adhkar)
    }

    @MainActor
    private func loads(in backend: ListeningPanesRecordingBackend) -> [String] {
        backend.recordedEffects.compactMap { effect in
            guard case let .loadAndPlay(source, track, startPositionMs, _) = effect else { return nil }
            return "\(source.rawValue) \(track.id) \(startPositionMs)"
        }
    }
}
