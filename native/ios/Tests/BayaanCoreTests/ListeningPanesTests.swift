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
    func testChoosingAnAmbientSoundFadesItIn() throws {
        let (_, mixer) = try makePlayer()
        mixer.selectSingleTrack(.rain)
        XCTAssertEqual(mixer.fadeInCount, 1)
        XCTAssertEqual(mixer.effectiveGain(for: .rain), mixer.masterVolume, accuracy: 0.001)
        mixer.selectSingleTrack(.ocean)
        XCTAssertEqual(mixer.fadeInCount, 2)

        mixer.setMasterEnabled(false)
        mixer.setMasterVolume(0.5)
        XCTAssertEqual(mixer.fadeInCount, 2)
        mixer.setMasterEnabled(true)
        XCTAssertEqual(mixer.fadeInCount, 3)
        XCTAssertEqual(mixer.effectiveGain(for: .ocean), 0.5, accuracy: 0.001)
    }

    /// iOS does not promise an `.interruptionEnded` for every `.interruptionBegan`.
    @MainActor
    func testAmbientReturnsWithPlayAfterAnInterruptionThatNeverEnds() throws {
        for pauseWithMain in [true, false] {
            let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
            let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator)
            mixer.pauseWithMain = pauseWithMain
            mixer.selectSingleTrack(.rain)

            coordinator.handleSystemEvent(.interruptionBegan)
            mixer.syncWithPrimaryPlayback(isPrimaryPlaying: false)
            XCTAssertFalse(mixer.isAudible)
            mixer.syncWithPrimaryPlayback(isPrimaryPlaying: true)
            XCTAssertTrue(mixer.isAudible)

            coordinator.handleSystemEvent(.interruptionBegan)
            XCTAssertFalse(mixer.isAudible)
            mixer.selectSingleTrack(.ocean)
            XCTAssertTrue(mixer.isAudible)
        }
    }

    @MainActor
    func testAmbientReturnsWithPlayAfterAnInterruptionThatDoesNotResume() throws {
        for pauseWithMain in [true, false] {
            let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
            let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator)
            mixer.pauseWithMain = pauseWithMain
            mixer.selectSingleTrack(.rain)

            coordinator.handleSystemEvent(.interruptionBegan)
            coordinator.handleSystemEvent(.interruptionEnded(shouldResume: false))
            XCTAssertFalse(mixer.isAudible, "Nothing restarts the sound yet")
            XCTAssertEqual(mixer.selectedTrack, .rain)
            mixer.syncWithPrimaryPlayback(isPrimaryPlaying: true)
            XCTAssertTrue(mixer.isAudible)
            XCTAssertEqual(mixer.fadeInCount, 2)

            // Reported late, after playback already took the audio back.
            coordinator.handleSystemEvent(.interruptionBegan)
            mixer.syncWithPrimaryPlayback(isPrimaryPlaying: true)
            coordinator.handleSystemEvent(.interruptionEnded(shouldResume: false))
            XCTAssertTrue(mixer.isAudible)
        }
    }

    @MainActor
    func testAmbientControlsShowASoundOnlyWhileItIsOn() throws {
        let (player, mixer) = try makePlayer()
        XCTAssertNil(mixer.selectedTrack)
        player.loadQueue(source: .main, tracks: [mainTrack(surah: 2)], startIndex: 0, autoPlay: true)
        mixer.selectSingleTrack(.rain)
        player.dispatch(.pause)
        XCTAssertFalse(mixer.isAudible)
        XCTAssertEqual(mixer.selectedTrack, .rain, "Play brings it back")

        mixer.setMasterEnabled(false)
        XCTAssertNil(mixer.selectedTrack, "Play does not bring it back")
    }

    @MainActor
    func testSavedAmbientSoundStaysOffAfterARelaunchUntilItIsTurnedOn() throws {
        // As React Native leaves it after Rain, then None; and as this app saves a sound that is on.
        for saved in [
            #"{"state":{"currentSound":"rain","volume":0.65},"version":0}"#,
            #"{"state":{"currentSound":"rain","pauseWithMain":true,"volume":0.65},"version":1}"#,
        ] {
            let engine = try UniFfiBayaanEngine.inMemory()
            try engine.setPreference(key: AmbientSoundsMixer.preferenceKey, value: saved, updatedAtMs: 1)
            let mixer = AmbientSoundsMixer(
                enableAudioHardware: false,
                audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
            )
            mixer.bindEngine(engine)
            mixer.syncWithPrimaryPlayback(isPrimaryPlaying: true)
            XCTAssertFalse(mixer.isAudible)
            XCTAssertNil(mixer.selectedTrack)
            XCTAssertEqual(mixer.masterVolume, 0.65, accuracy: 0.001)

            mixer.setMasterEnabled(true)
            XCTAssertEqual(mixer.selectedTrack, .rain)
            XCTAssertEqual(mixer.effectiveGain(for: .rain), 0.65, accuracy: 0.001)
        }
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

    /// Twenty looks a second are needed only while two copies of the sound overlap.
    @MainActor
    func testAnAmbientLoopWaitsForItsOverlap() {
        XCTAssertEqual(SeamlessAmbientLoopPlayer.tickDelay(remaining: 45), 1)
        XCTAssertEqual(SeamlessAmbientLoopPlayer.tickDelay(remaining: 3.4), 0.4, accuracy: 0.0001)
        XCTAssertEqual(SeamlessAmbientLoopPlayer.tickDelay(remaining: 3), 0.05)
        XCTAssertEqual(SeamlessAmbientLoopPlayer.tickDelay(remaining: 0), 0.05)

        // Every look until the overlap of a 45 s sound, which used to be 840 of them.
        var remaining = 45.0
        var looks = 0
        while remaining > SeamlessAmbientLoopPlayer.crossfadeWindowSeconds {
            remaining -= SeamlessAmbientLoopPlayer.tickDelay(remaining: remaining)
            looks += 1
        }
        XCTAssertEqual(looks, 42)
        XCTAssertGreaterThanOrEqual(remaining, SeamlessAmbientLoopPlayer.crossfadeWindowSeconds - 0.05)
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

    @MainActor
    func testReciterPaneMarksOnlyTheLovedSurahsOfTheShownRecitation() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        func toggle(_ surah: UInt16, _ rewayatId: String?, reciterId: String = "panes-reciter", upload: String? = nil) throws {
            try engine.toggleLovedRecitation(
                surahNumber: surah,
                reciterId: reciterId,
                rewayatId: rewayatId,
                userRecitationId: upload,
                nowMs: 1
            )
        }
        func loved() throws -> Set<UInt16> {
            TabletReciterPaneQueue.lovedSurahs(
                try engine.listFavoriteSurahs(),
                reciterId: "panes-reciter",
                rewayatId: "panes-hafs"
            )
        }
        try toggle(2, "panes-hafs")
        try toggle(3, "panes-warsh")
        try toggle(4, "panes-hafs", reciterId: "someone-else")
        try toggle(5, "panes-hafs", upload: "upload")
        XCTAssertEqual(try loved(), [2])
        try toggle(2, "panes-hafs")
        XCTAssertEqual(try loved(), [])
        // Loved by an older version, without a rewayah: the engine counts it for each, and removes it.
        try toggle(6, nil)
        XCTAssertEqual(try loved(), [6])
        try toggle(6, "panes-hafs")
        XCTAssertEqual(try loved(), [])
    }

    /// `sortRewayat` and `rewayatLabel` of `TabletPlayerReciterColumn.tsx`.
    @MainActor
    func testReciterPaneChipsNameTheStyleAndStartWithHafs() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson("""
        {"data": [{"id": "panes-chips", "name": "Reciter", "slug": "panes-chips", "rewayat": [
            {"id": "molim", "name": "Hafs A'n Assem", "style": "molim", "server": "https://example.com/a"},
            {"id": "warsh", "name": "Warsh A'n Nafi'", "style": "murattal", "server": "https://example.com/b"},
            {"id": "two", "name": "Hafs A'n Assem", "style": "murattal 2", "server": "https://example.com/c"},
            {"id": "mojawwad", "name": "Hafs A'n Assem", "style": "mojawwad", "server": "https://example.com/d"},
            {"id": "one", "name": "Hafs A'n Assem", "style": "murattal 1", "server": "https://example.com/e"}
        ]}]}
        """)
        let reciter = try XCTUnwrap(try engine.reciter(id: "panes-chips"))
        let streams = TabletReciterPaneQueue.profileStreams(of: reciter, engine: engine)
        XCTAssertEqual(streams.map(\.id), ["two", "one", "molim", "mojawwad", "warsh"])
        XCTAssertEqual(
            streams.map { TabletReciterPaneQueue.chipLabel(for: $0, engine: engine, language: .en) },
            ["Hafs · Murattal 2", "Hafs · Murattal 1", "Hafs · Molim", "Hafs · Mojawwad", "Warsh · Murattal"]
        )
    }

    @MainActor
    func testReciterPaneRowOptionsAreInTheOrderOfASurahRow() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        var chosen: [String] = []
        func menu(isDownloaded: Bool) throws -> OptionsMenuModel {
            TabletReciterPaneQueue.surahMenu(PlayerOptionsPayload(
                surah: try engine.surah(number: 2),
                reciterId: "panes-reciter",
                rewayatId: "panes-hafs",
                isDownloaded: isDownloaded,
                onDownload: { chosen.append("download") },
                onAddToCollection: { chosen.append("collection") },
                onToggleLove: { chosen.append("love") },
                onShare: { chosen.append("share") },
                onLearnAboutSurah: { chosen.append("info") },
                engine: engine,
                language: .en
            ))
        }
        let model = try menu(isDownloaded: false)
        let ids = model.entries.map(\.id)
        XCTAssertEqual(ids, ["love", "download", "collection", "share", "info"])
        ids.forEach(model.onSelect)
        XCTAssertEqual(chosen, ids)
        XCTAssertFalse(model.entries.contains(where: \.isDisabled))
        XCTAssertEqual(try menu(isDownloaded: true).entries.filter(\.isDisabled).map(\.id), ["download"])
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

    /// `panes-reciter` has verse timings for surahs 1 and 2 only.
    @MainActor
    private func loadTimedReciter(into engine: any BayaanEngineProtocol) throws {
        _ = try engine.loadRecitersJson("""
        {"data": [{
            "id": "panes-reciter",
            "name": "Reciter",
            "name_arabic": "قارئ",
            "slug": "panes-reciter",
            "rewayat": [{
                "id": "panes-hafs",
                "name": "Hafs A'n Assem",
                "style": "murattal",
                "server": "https://example.com/reciter",
                "surah_total": 114,
                "has_timestamps": true,
                "timestamps_surah_list": [1, 2]
            }]
        }]}
        """)
    }

    @MainActor
    func testVerseRepeatNeedsVerseTimings() throws {
        let (player, _) = try makePlayer()
        let engine = player.engine
        func canRepeat(_ surah: UInt16) -> Bool {
            VerseRepeatStudioSheet.canRepeat(surah: surah, player: player, engine: engine)
        }
        player.loadQueue(source: .main, tracks: [mainTrack(surah: 2)], startIndex: 0, autoPlay: true)
        XCTAssertFalse(canRepeat(2), "No recitation in the catalogue has timings for this track")

        try loadTimedReciter(into: engine)
        XCTAssertTrue(player.currentSurahTimestamps.isEmpty)
        XCTAssertTrue(canRepeat(2), "Timings that have not arrived yet are waited for")
        XCTAssertFalse(canRepeat(3))

        let upload = BayaanCoreModels.AudioTrack(
            id: "upload-panes",
            source: .main,
            title: "My recitation",
            subtitle: "",
            artist: "My Recitations",
            url: "file:///panes.m4a",
            durationMs: 90_000,
            surah: 2
        )
        player.loadQueue(source: .main, tracks: [upload], startIndex: 0, autoPlay: true)
        XCTAssertFalse(canRepeat(2))
    }

    /// The player's verse rows are in the reciter's rewayah, so its repeat sheet counts in that mushaf.
    @MainActor
    func testRepeatSheetCountsInTheVersesOfTheShownMushaf() throws {
        let dataDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../BayaanApp/Resources/bayaan_data")
            .standardizedFileURL
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_panes_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempDir) }
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)
        let warsh = PlaybackRangeNumbering(rewayah: .warsh, engine: engine)
        XCTAssertEqual(warsh.verseCount(of: 2), 285)
        XCTAssertEqual(warsh.verseCount(of: 106), 5)

        func started(_ surah: UInt16, _ from: UInt16, _ to: UInt16, _ numbering: PlaybackRangeNumbering) -> [UInt16] {
            let result = VerseRepeatStudioSheet.startConfig(
                VerseRepeatStudioConfig(surahNumber: surah),
                from: from,
                to: to,
                numbering: numbering
            )
            return [result.fromAyah, result.toAyah]
        }
        XCTAssertEqual(started(2, 100, 100, warsh), [101, 101])
        XCTAssertEqual(started(106, 5, 5, warsh), [4, 4])
        let half = VerseRepeatStudioSheet.startConfig(
            VerseRepeatStudioConfig(surahNumber: 106), from: 5, to: 5, numbering: warsh
        )
        XCTAssertEqual(half.startUnit?.ayah, 5, "Only the picked half of the divided verse repeats")
        XCTAssertEqual(half.endUnit, half.startUnit)
        let reopened = VerseRepeatStudioSheet.unitRange(of: half, numbering: warsh)
        XCTAssertEqual(reopened?.from, 5)
        XCTAssertEqual(reopened?.to, 5)

        func shown(_ surah: UInt16, _ from: UInt16, _ to: UInt16, recited: UInt16? = nil) -> [UInt16] {
            let result = VerseRepeatStudioSheet.pickerRange(
                surah: surah,
                hafs: (from: from, to: to),
                recitedEntry: recited,
                numbering: warsh
            )
            return [result.from, result.to]
        }
        XCTAssertEqual(shown(2, 101, 101), [100, 100])
        XCTAssertEqual(shown(106, 1, 4), [1, 5])
        XCTAssertEqual(shown(106, 4, 4), [4, 4])
        XCTAssertEqual(shown(106, 4, 4, recited: 5), [5, 5], "The second half of a divided Hafs verse")
        // Warsh 56:52 holds Hafs 56:49 and the start of 56:50, the rest of which is 56:53.
        XCTAssertEqual(shown(56, 50, 50), [53, 53], "Not the verse that also holds Hafs 56:49")
        XCTAssertEqual(started(56, 53, 53, warsh), [50, 50])

        let hafs = PlaybackRangeNumbering(rewayah: .hafs, engine: engine)
        XCTAssertEqual(hafs.verseCount(of: 2), 286)
        XCTAssertEqual(started(2, 100, 100, hafs), [100, 100])
    }

    // MARK: - Track names

    @MainActor
    func testTrackNamesFollowTheLanguageNotTheOneTheyWereQueuedIn() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        try loadTimedReciter(into: engine)
        let surah = try engine.surah(number: 2)
        func track(id: String = "panes-2", source: BayaanCoreModels.AudioSourceKind = .main, title: String) -> BayaanCoreModels.AudioTrack {
            BayaanCoreModels.AudioTrack(
                id: id,
                source: source,
                title: title,
                subtitle: "",
                artist: "قارئ",
                url: "https://example.com/2.mp3",
                durationMs: 90_000,
                surah: 2,
                ayah: 5,
                reciterId: "panes-reciter"
            )
        }
        func title(_ track: BayaanCoreModels.AudioTrack, _ language: LanguageCode) -> String {
            BayaanPlayerStudyL10n.localizedTrackTitle(track, engine: engine, language: language)
        }

        let queuedInArabic = track(title: surah.nameArabic)
        XCTAssertEqual(title(queuedInArabic, .en), surah.name)
        XCTAssertEqual(title(queuedInArabic, .ar), surah.nameArabic)
        XCTAssertEqual(BayaanPlayerStudyL10n.localizedTrackArtist(queuedInArabic, engine: engine, language: .en), "Reciter")
        XCTAssertEqual(BayaanPlayerStudyL10n.localizedTrackArtist(queuedInArabic, engine: engine, language: .ar), "قارئ")
        XCTAssertEqual(title(track(source: .mushaf, title: surah.nameArabic), .en), "\(surah.name) 2:5")
        XCTAssertEqual(title(track(id: "upload-2", title: "تسجيلي"), .en), "تسجيلي", "Uploads keep their own title")
    }

    @MainActor
    func testQueueRowsShowTheNumberAndTheRewayahOfTheRecitation() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        try loadTimedReciter(into: engine)
        let surah = try engine.surah(number: 2)
        func track(subtitle: String, rewayahId: String? = "panes-hafs", source: BayaanCoreModels.AudioSourceKind = .main) -> BayaanCoreModels.AudioTrack {
            BayaanCoreModels.AudioTrack(
                id: "panes-2",
                source: source,
                title: surah.nameArabic,
                subtitle: subtitle,
                artist: "قارئ",
                url: "https://example.com/2.mp3",
                durationMs: 90_000,
                surah: source == .adhkar ? nil : 2,
                reciterId: "panes-reciter",
                rewayahId: rewayahId
            )
        }
        func subtitle(_ track: BayaanCoreModels.AudioTrack, _ language: LanguageCode) -> String {
            BayaanPlayerStudyL10n.queueRowSubtitle(track, engine: engine, language: language)
        }
        // Playlists store the reciter's name, Home the surah's, the reciter page a rewayah in its own language.
        for stored in ["قارئ", surah.nameArabic, "قارئ · Hafs"] {
            XCTAssertEqual(subtitle(track(subtitle: stored), .en), "Reciter · Hafs")
            XCTAssertEqual(subtitle(track(subtitle: stored), .ar), "قارئ · حفص")
        }
        XCTAssertEqual(subtitle(track(subtitle: "Hafs", rewayahId: nil), .en), "Reciter", "An unknown rewayah is not guessed")
        XCTAssertEqual(subtitle(track(subtitle: "Morning", source: .adhkar), .en), "Reciter · Morning")

        func title(_ track: BayaanCoreModels.AudioTrack, _ language: LanguageCode) -> String {
            BayaanPlayerStudyL10n.queueRowTitle(track, engine: engine, language: language)
        }
        XCTAssertEqual(title(track(subtitle: ""), .en), "2. \(surah.name)")
        XCTAssertEqual(title(track(subtitle: ""), .ar), "٢. \(surah.nameArabic)")
    }

    @MainActor
    func testQueueRowsNameARewayahWithoutMushafText() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson("""
        {"data": [{"id": "panes-kisai", "name": "Reciter", "slug": "panes-kisai", "rewayat": [
            {"id": "panes-duri", "name": "AlDorai A'n Al-Kisa'ai", "style": "murattal", "server": "https://example.com/a"}
        ]}]}
        """)
        let track = BayaanCoreModels.AudioTrack(
            id: "panes-kisai-2",
            source: .main,
            title: "Al-Baqarah",
            subtitle: "Al-Duri (al-Kisa'i)",
            artist: "Reciter",
            url: "https://example.com/2.mp3",
            surah: 2,
            reciterId: "panes-kisai",
            rewayahId: "panes-duri"
        )
        let artist = BayaanPlayerStudyL10n.localizedTrackArtist(track, engine: engine, language: .ar)
        XCTAssertEqual(
            BayaanPlayerStudyL10n.queueRowSubtitle(track, engine: engine, language: .ar),
            "\(artist) · الدوري (الكسائي)"
        )
    }

    private func uploadTrack(rewayah: String? = nil) -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: "upload-panes",
            source: .main,
            title: "Al-Baqarah",
            subtitle: "Hafs A'n Assem",
            artist: "My Recitations",
            url: "file:///panes.m4a",
            surah: 2,
            reciterId: rewayah == nil ? nil : "panes-reciter",
            rewayahId: rewayah
        )
    }

    private func upload(
        verses: ClosedRange<UInt16>? = nil,
        style: String? = nil,
        type: UserUploadTypeKind? = .surah,
        category: UserUploadCategoryKind? = nil,
        recordingType: UploadRecordingTypeKind? = nil
    ) -> UserUploadRecord {
        UserUploadRecord(
            id: "panes",
            localPath: "panes.m4a",
            originalFilename: "panes.m4a",
            surahNumber: 2,
            startVerse: verses?.lowerBound,
            endVerse: verses?.upperBound,
            style: style,
            uploadType: type,
            category: category,
            recordingType: recordingType,
            createdAtMs: 1,
            updatedAtMs: 1
        )
    }

    @MainActor
    func testQueueRowsTellUploadsOfOneSurahApart() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        func subtitle(_ upload: UserUploadRecord?, _ language: LanguageCode = .en) -> String {
            BayaanPlayerStudyL10n.queueRowSubtitle(uploadTrack(), upload: upload, engine: engine, language: language)
        }
        XCTAssertEqual(BayaanPlayerStudyL10n.queueRowTitle(uploadTrack(), engine: engine, language: .en), "2. Al-Baqarah")
        XCTAssertEqual(subtitle(upload(verses: 1...5, recordingType: .salah)), "My Recitations · 1-5 · Salah")
        XCTAssertEqual(subtitle(upload(verses: 255...257, recordingType: .studio)), "My Recitations · 255-257 · Studio")
        XCTAssertEqual(subtitle(upload(verses: 1...5, recordingType: .salah), .ar), "My Recitations · ١-٥ · صلاة")
        XCTAssertEqual(subtitle(upload(type: .other, category: .lecture)), "My Recitations · Lecture")
        XCTAssertEqual(subtitle(upload(type: .surah, category: .lecture)), "My Recitations")
        XCTAssertEqual(subtitle(nil), "My Recitations")
        // The phone's list shows the same words apart, the tags as small labels.
        let names = BayaanPlayerStudyL10n.queueRowNames(
            uploadTrack(), upload: upload(verses: 1...5, recordingType: .salah), engine: nil, language: .en
        )
        XCTAssertEqual(names.artist, "My Recitations")
        XCTAssertEqual(names.tags, ["1-5", "Salah"])

        var fromVerse = upload()
        fromVerse.startVerse = 12
        XCTAssertEqual(subtitle(fromVerse), "My Recitations · v12")
        XCTAssertEqual(subtitle(fromVerse, .ar), "My Recitations · آية ١٢")
    }

    @MainActor
    func testStyleIsShownOnlyForTheRecitationItBelongsTo() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson("""
        {"data": [{
            "id": "panes-reciter", "name": "Reciter", "slug": "panes-reciter",
            "rewayat": [
                {"id": "panes-hafs", "name": "Hafs A'n Assem", "style": "murattal", "server": "https://example.com/a", "surah_total": 114},
                {"id": "panes-hafs-m", "name": "Hafs A'n Assem", "style": "mojawwad", "server": "https://example.com/b", "surah_total": 114}
            ]
        }]}
        """)
        func style(_ track: BayaanCoreModels.AudioTrack) -> String? {
            PlayerTrackMetadataHelper.recitationStyleLabel(for: track, engine: engine, language: .en)
        }
        func catalogue(_ rewayahId: String?, reciterId: String = "panes-reciter") -> BayaanCoreModels.AudioTrack {
            BayaanCoreModels.AudioTrack(
                id: "panes-2",
                source: .main,
                title: "Al-Baqarah",
                subtitle: "",
                artist: "Reciter",
                url: "https://example.com/2.mp3",
                surah: 2,
                reciterId: reciterId,
                rewayahId: rewayahId
            )
        }
        XCTAssertEqual(style(catalogue("panes-hafs")), "Murattal")
        XCTAssertEqual(style(catalogue("panes-hafs-m")), "Mojawwad")
        XCTAssertNil(style(catalogue(nil)))
        XCTAssertNil(style(catalogue("Hafs A'n Assem")))
        XCTAssertNil(style(catalogue("panes-hafs", reciterId: "someone-else")))

        XCTAssertNil(style(uploadTrack(rewayah: "Warsh A'n Nafi'")), "The reciter has no such recitation")
        try engine.upsertUserUpload(upload(style: "mojawwad"))
        XCTAssertEqual(style(uploadTrack(rewayah: "Hafs A'n Assem")), "Mojawwad")
        // The collection's uploads already carry the recitation's id (`UserCollectionStore.audioTrack(for:)`).
        XCTAssertEqual(style(uploadTrack(rewayah: "panes-hafs-m")), "Mojawwad")
        try engine.upsertUserUpload(upload(style: "hadr"))
        XCTAssertNil(style(uploadTrack(rewayah: "Hafs A'n Assem")))
    }

    @MainActor
    func testRewayahIsLabelledOnlyWhenTheTrackNamesOne() throws {
        let (player, _) = try makePlayer()
        try loadTimedReciter(into: player.engine)
        func namesRewayah(_ track: BayaanCoreModels.AudioTrack) -> Bool {
            PlayerTrackMetadataHelper.namesRewayah(player.resolvedRewayah(for: track))
        }
        XCTAssertFalse(namesRewayah(uploadTrack()), "An upload without a rewayah tag is not Hafs")
        XCTAssertTrue(namesRewayah(uploadTrack(rewayah: "Warsh A'n Nafi'")))
        XCTAssertTrue(namesRewayah(uploadTrack(rewayah: "Khalaf A'n Hamzah")))
        XCTAssertTrue(namesRewayah(mainTrack(surah: 2)))
    }

    // MARK: - iPad drag to close

    @MainActor
    func testOnlyADownwardDragClosesTheIPadPlayer() {
        XCTAssertTrue(TabletPlayerLayout.isDismissDrag(CGSize(width: 4, height: 16)))
        XCTAssertFalse(TabletPlayerLayout.isDismissDrag(CGSize(width: 16, height: 4)))
        XCTAssertFalse(TabletPlayerLayout.isDismissDrag(CGSize(width: -16, height: 4)))
        XCTAssertFalse(TabletPlayerLayout.isDismissDrag(CGSize(width: 0, height: -16)))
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

    // @ai-start
    /// The root view, the player and each sheet hold a host, and all of them show the same notice.
    @MainActor
    func testANoticeShownInSeveralPlacesIsSaidOnce() {
        var announcer = PlayerNoticeAnnouncer()
        XCTAssertFalse(announcer.shouldSay(nil))
        XCTAssertEqual((0 ..< 3).map { _ in announcer.shouldSay("failure|1") }, [true, false, false])
        XCTAssertTrue(announcer.shouldSay("failure|2"))
        XCTAssertFalse(announcer.shouldSay(nil), "Dismissed")
        XCTAssertTrue(announcer.shouldSay("failure|2"), "The same failure after another try")
    }

    // @ai-end
    @MainActor
    func testRustNoticesAreShownInTheAppLanguage() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let previous = engine.currentLanguage()
        defer { engine.setLanguage(previous) }
        engine.setLanguage(.ar)
        let surah = try engine.surah(number: 2)

        func shown(
            _ kind: AudioNoticeKindModel,
            title: String,
            message: String?,
            rewayah: RewayahId? = nil,
            dedupeKey: String = "panes"
        ) -> [String?] {
            let notice = AudioNoticeModel(
                kind: kind,
                preset: .done,
                title: title,
                message: message,
                rewayah: rewayah,
                surah: 2,
                dedupeKey: dedupeKey
            )
            let result = PlayerNoticesOverlayHost.localized(notice, engine: engine, language: .ar)
            XCTAssertEqual(result.id, notice.id)
            return [result.title, result.message]
        }

        XCTAssertEqual(
            shown(.playingRewayahSwitch, title: "Now reading", message: "Warsh", rewayah: .warsh),
            ["الرواية الحالية", "ورش"]
        )
        XCTAssertEqual(
            shown(.playingRewayahFallbackToHafs, title: "Showing in Hafs", message: nil, rewayah: .hafs),
            ["العرض برواية حفص", nil]
        )
        XCTAssertEqual(
            shown(.savedRewayahFallback, title: "Couldn't load Warsh", message: "Showing Hafs instead.", rewayah: .warsh),
            ["تعذّر تحميل رواية ورش", "تُعرض رواية حفص بدلًا منها."]
        )
        XCTAssertEqual(
            shown(.playbackFailure, title: "Couldn't play this recitation", message: "Check your internet connection and try again."),
            ["تعذّر تشغيل هذه التلاوة", "يُرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى."]
        )
        XCTAssertEqual(
            shown(
                .mushafUntrackedSurah,
                title: "Verse tracking unavailable",
                message: "Al-Baqarah plays without verse highlighting for this reciter.",
                dedupeKey: "untracked|panes|2"
            ),
            ["تتبّع الآيات غير متاح", "تُشغّل \(surah.nameArabic) دون تمييز الآيات لهذا القارئ."]
        )
        XCTAssertEqual(
            shown(
                .mushafUntrackedSurah,
                title: "Verse tracking unavailable",
                message: "Al-Baqarah plays from the beginning without verse tracking for this reciter.",
                dedupeKey: "untracked|panes|2"
            ),
            ["تتبّع الآيات غير متاح", "تُشغّل \(surah.nameArabic) من البداية دون تتبّع الآيات لهذا القارئ."]
        )
        XCTAssertEqual(
            shown(.mushafUntrackedSurah, title: "Posted by the app", message: nil, dedupeKey: "download-failed|2"),
            ["Posted by the app", nil],
            "The app words its own notices"
        )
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
        ), fromReader: false)
        player.audioBackendDidEncounterError("offline")
        XCTAssertEqual(player.activeNotice?.preset, .error)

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

    // MARK: - Reciters pane order and translation footnotes

    @MainActor
    func testReciterPaneFollowsTheReciterPageSortAndView() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let surahs = engine.surahs().filter { [1, 2, 114].contains($0.id) }

        func listed(_ sort: SurahBrowseSortOption, _ viewMode: SurahBrowseViewMode) -> (ids: [UInt16], headers: Int) {
            let rows = TabletReciterPaneQueue.listRows(of: surahs, sort: sort, viewMode: viewMode, engine: engine)
            let ids = TabletReciterPaneQueue.listedSurahs(rows, from: surahs).map(\.id)
            let headers = rows.filter { row in
                if case .juzHeader = row { return true }
                return false
            }.count
            return (ids, headers)
        }

        XCTAssertEqual(listed(.asc, .list).ids, [1, 2, 114])
        XCTAssertEqual(listed(.asc, .list).headers, 2)
        XCTAssertEqual(listed(.desc, .list).ids, [114, 2, 1])
        XCTAssertEqual(listed(.revelation, .list).ids, [1, 114, 2])
        XCTAssertEqual(listed(.revelation, .list).headers, 0)
        XCTAssertEqual(listed(.asc, .card).headers, 0)
        XCTAssertEqual(listed(.desc, .card).ids, [114, 2, 1])
        // Cards go two to a row.
        XCTAssertEqual(TabletReciterPaneQueue.listRows(of: surahs, sort: .asc, viewMode: .card, engine: engine).count, 2)
    }

    @MainActor
    func testReciterPaneMarksASurahOnlyInTheRecitationThatPlays() {
        let track = mainTrack(surah: 2)
        func isCurrent(_ surah: UInt16, _ reciterId: String?, _ rewayatId: String?) -> Bool {
            TabletReciterPaneQueue.isCurrent(track, surah: surah, reciterId: reciterId, rewayatId: rewayatId)
        }

        XCTAssertTrue(isCurrent(2, "panes-reciter", "panes-hafs"))
        XCTAssertFalse(isCurrent(2, "panes-reciter", "panes-warsh"))
        XCTAssertFalse(isCurrent(2, "another-reciter", "panes-hafs"))
        XCTAssertFalse(isCurrent(3, "panes-reciter", "panes-hafs"))
    }

    @MainActor
    func testEveryFootnoteMarkerIsANamedVoiceOverAction() {
        let text = NSMutableAttributedString(string: "a")
        for (number, id) in [("1", "12"), ("2", "13")] {
            text.append(NSAttributedString(string: "[\(number)]", attributes: [PlayerTranslationFootnotes.idKey: id]))
            text.append(NSAttributedString(string: " b"))
        }

        let english = PlayerTranslationFootnotes.actions(in: text, name: "Footnote", language: .en)
        XCTAssertEqual(english.map(\.title), ["Footnote 1", "Footnote 2"])
        XCTAssertEqual(english.map(\.footnoteId), ["12", "13"])
        let arabic = PlayerTranslationFootnotes.actions(in: text, name: "حاشية", language: .ar)
        XCTAssertEqual(arabic.map(\.title), ["حاشية ١", "حاشية ٢"])
    }

    @MainActor
    private func loads(in backend: ListeningPanesRecordingBackend) -> [String] {
        backend.recordedEffects.compactMap { effect in
            guard case let .loadAndPlay(source, track, startPositionMs, _) = effect else { return nil }
            return "\(source.rawValue) \(track.id) \(startPositionMs)"
        }
    }
}
