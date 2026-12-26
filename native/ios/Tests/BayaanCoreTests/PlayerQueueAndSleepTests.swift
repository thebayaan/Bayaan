import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class PlayerQueueAndSleepTests: XCTestCase {
    // MARK: - 8. Speed, Sleep Timer, Verse A-B Repeat, Queue, 7-Track Ambient Mixer & CarPlay

    @MainActor
    func testPlayerControlsRepeatSleepQueueAmbientAndCarPlay() throws {
        let engine = PreviewBayaanEngine()
        let backend = RecordingPlayerBackend()
        let mixer = AmbientSoundsMixer(enableAudioHardware: false)
        let player = BayaanAudioPlayer(engine: engine, backend: backend, ambientMixer: mixer)

        // Queue load & drag-reorder
        let s1 = try engine.surah(number: 1)
        let s2 = try engine.surah(number: 2)
        let s3 = try engine.surah(number: 18)
        let tracks = [s1, s2, s3].map { s in
            BayaanCoreModels.AudioTrack(
                id: "t-\(s.id)",
                source: .main,
                title: s.name,
                subtitle: s.nameArabic,
                artist: "Alafasy",
                url: "https://cdn.thebayaan.com/audio/alafasy/\(String(format: "%03d", s.id)).mp3",
                durationMs: 60_000,
                surah: s.id,
                ayah: 1
            )
        }
        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true)
        XCTAssertEqual(player.queueTracks.map(\.id), ["t-1", "t-2", "t-18"])

        player.moveQueueTracks(fromOffsets: IndexSet(integer: 2), toOffset: 1)
        XCTAssertEqual(player.queueTracks.map(\.id), ["t-1", "t-18", "t-2"])

        // Speed clamping & Arabic localization
        player.setPlaybackRate(1.25)
        XCTAssertEqual(player.playbackState.playbackRate, 1.25, accuracy: 0.001)
        engine.setLanguage(.ar)
        XCTAssertEqual(PlaybackSpeedSheet.formattedSpeed(1.25, engine: engine), "١٫٢٥x")
        engine.setLanguage(.en)

        // Sleep timer countdown -> pauses on expiration
        player.setSleepTimer(minutes: 1)
        XCTAssertTrue(player.isSleepTimerActive)
        XCTAssertEqual(player.sleepTimerRemainingSeconds, 60)
        for _ in 0..<60 {
            player.tickSleepTimerOneSecond()
        }
        XCTAssertFalse(player.isSleepTimerActive)
        XCTAssertEqual(player.playbackState.status, .paused)

        // Verse A-B Repeat Studio
        let repeatCfg = VerseRepeatStudioConfig(
            surahNumber: 1,
            fromAyah: 2,
            toAyah: 5,
            verseRepeatCount: 2,
            rangeRepeatCount: 3,
            rate: 0.75
        )
        player.startVerseRepeatStudio(repeatCfg)
        XCTAssertTrue(player.repeatStudio.isActive)
        XCTAssertEqual(player.repeatStudio.fromAyah, 2)
        XCTAssertEqual(player.repeatStudio.toAyah, 5)
        XCTAssertEqual(player.playbackState.repeatMode, .ayahRange)
        XCTAssertEqual(player.playbackState.playbackRate, 0.75, accuracy: 0.001)

        // 7-Track Ambient Mixer + presets + sampling stop
        XCTAssertEqual(AmbientSoundTrack.allCases.count, 7)
        mixer.applyPreset(AmbientPreset.allPresets[0]) // Night Rain: rain + thunder
        XCTAssertTrue(mixer.isMasterEnabled)
        XCTAssertEqual(Set(mixer.activeTracks), [.rain, .thunder])
        mixer.setTrackVolume(.rain, volume: 0.8)
        XCTAssertEqual(mixer.channel(for: .rain).volume, 0.8, accuracy: 0.001)
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0.8 * AmbientSoundsMixer.defaultMasterVolume, accuracy: 0.001)

        // Closing the Ambient sheet while paused silences preview audio WITHOUT wiping the user's
        // selected tracks so pressing Play later resumes them cleanly (`D2-02`).
        mixer.stopSamplingIfMainIdle(isMainActivelyPlaying: false)
        XCTAssertTrue(mixer.isMasterEnabled)
        XCTAssertTrue(mixer.isPausedWithMain)
        XCTAssertFalse(mixer.isAudible)
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0, accuracy: 0.0001)
        XCTAssertEqual(Set(mixer.activeTracks), [.rain, .thunder])
        mixer.syncWithPrimaryPlayback(isPrimaryPlaying: true)
        XCTAssertTrue(mixer.isAudible)
        XCTAssertGreaterThan(mixer.effectiveGain(for: .rain), 0)
        mixer.stopAll()
        XCTAssertFalse(mixer.isMasterEnabled)
        XCTAssertTrue(mixer.activeTracks.isEmpty)

        // CarPlay Rust-backed Snapshot Builder (4 tabs, 30 Juz groups, 114 surahs, .png/-light.png artwork)
        let liveCarEngine: any BayaanCoreModels.BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        let carTime = LocalTimeContext(
            nowUnixMs: 1_797_426_000_000,
            localYmd: "2026-12-11",
            localHour: 14,
            localWeekday: 6,
            tzOffsetMinutes: 0
        )
        let carSnapshot = try liveCarEngine.carBuildSnapshot(time: carTime)
        XCTAssertEqual(carSnapshot.tabs, [.home, .library, .reciters, .surahs])
        XCTAssertEqual(carSnapshot.juz30Groups.count, 30)
        XCTAssertEqual(carSnapshot.surahs.count, 114)
        XCTAssertEqual(
            liveCarEngine.carBuildSurahArtworkUrlForStyle(baseOverride: nil, surahId: 1, isLight: true),
            "https://cdn.thebayaan.com/assets/car/surah/1-light.png"
        )
    }

    @MainActor
    func testM4LiveRustQueueShuffleRepeatSpeedPresetsAndSleepTimerWithAmbientFade() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: mixer,
            audioSessionCoordinator: coord
        )

        // 1. Exact Rust speed & sleep-timer presets
        XCTAssertEqual(player.playbackSpeedPresets.options, [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
        XCTAssertEqual(player.playbackSpeedPresets.carplayCycleRates, [0.75, 1.0, 1.25, 1.5])
        XCTAssertEqual(player.sleepTimerPresets.presetMinutes, [5, 15, 30, 45, 60])
        XCTAssertTrue(player.sleepTimerPresets.supportsEndOfSurah)

        // 2. Queue PlayNext / Add / Reorder / Shuffle / Unshuffle / ShuffleUpNext / Remove / Clear
        let t1 = makeMainTrack(id: "t1", title: "Al-Fatihah", surah: 1)
        let t2 = makeMainTrack(id: "t2", title: "Al-Baqarah", surah: 2)
        let t3 = makeMainTrack(id: "t3", title: "Ali 'Imran", surah: 3)
        let t4 = makeMainTrack(id: "t4", title: "An-Nisa", surah: 4)
        let t5 = makeMainTrack(id: "t5", title: "Al-Ma'idah", surah: 5)

        player.playPlaylist(tracks: [t1, t2], startIndex: 0, autoPlay: true)
        player.playNext(t3)
        player.addToQueue([t4, t5])
        XCTAssertEqual(player.queueTracks.map(\.id), ["t1", "t3", "t2", "t4", "t5"])

        // Drag reorder t5 (index 4) -> index 1
        player.moveQueueTracks(fromOffsets: IndexSet(integer: 4), toOffset: 1)
        XCTAssertEqual(player.queueTracks.map(\.id), ["t1", "t5", "t3", "t2", "t4"])

        // Fisher-Yates shuffle pins current track at index 0
        player.shuffleQueue(seed: 42)
        XCTAssertTrue(player.isShuffled)
        XCTAssertEqual(player.queueTracks.first?.id, "t1")
        XCTAssertEqual(Set(player.queueTracks.map(\.id)), Set(["t1", "t5", "t3", "t2", "t4"]))

        // Unshuffle restores original pre-shuffle order
        player.unshuffleQueue()
        XCTAssertFalse(player.isShuffled)
        XCTAssertEqual(player.queueTracks.map(\.id), ["t1", "t5", "t3", "t2", "t4"])

        // Shuffle Up Next preserves 0...currentIndex and permutes only upcoming tracks
        player.jumpToQueueIndex(1) // current = t5
        XCTAssertEqual(player.playbackState.currentTrack?.id, "t5")
        player.shuffleUpNext(seed: 99)
        XCTAssertEqual(Array(player.queueTracks.prefix(2).map(\.id)), ["t1", "t5"])
        XCTAssertEqual(Set(player.queueTracks.dropFirst(2).map(\.id)), Set(["t3", "t2", "t4"]))

        // 3. Repeat mode cycle via Rust: Off -> All -> One -> Off
        XCTAssertEqual(player.playbackState.repeatMode, .off)
        player.cycleRepeatMode()
        XCTAssertEqual(player.playbackState.repeatMode, .all)
        player.cycleRepeatMode()
        XCTAssertEqual(player.playbackState.repeatMode, .one)
        player.cycleRepeatMode()
        XCTAssertEqual(player.playbackState.repeatMode, .off)

        // 4. EndOfSurah sleep timer suppresses auto-advance/repeat on track end & fades ambient
        mixer.setTrackEnabled(.rain, enabled: true)
        XCTAssertTrue(mixer.isMasterEnabled)
        player.setSleepTimerEndOfSurah()
        XCTAssertEqual(player.sleepTimerMode, .endOfSurah)
        XCTAssertEqual(player.selectedSleepTimerOption, "endOfSurah")
        player.audioBackendDidFinishCurrentItem()
        XCTAssertEqual(player.sleepTimerMode, .off)
        XCTAssertFalse(player.isActivelyPlaying)
        // @ai-start
        XCTAssertTrue(mixer.isMasterEnabled)
        XCTAssertTrue(mixer.isPausedWithMain)
        XCTAssertFalse(mixer.isAudible)
        // @ai-end

        // 5. Timed countdown sleep timer ticks through Rust & pauses playback + fades ambient on expiry
        player.dispatch(.play)
        mixer.setTrackEnabled(.ocean, enabled: true)
        player.setSleepTimer(minutes: 5)
        XCTAssertEqual(player.selectedSleepTimerOption, "5")
        XCTAssertTrue(player.isSleepTimerActive)
        // Drive 300 ticks (5 minutes) via Rust `audioOnSleepTimerTick`
        for _ in 0..<300 {
            player.tickSleepTimerOneSecond()
        }
        XCTAssertFalse(player.isSleepTimerActive)
        XCTAssertFalse(player.isActivelyPlaying)
        // @ai-start
        XCTAssertTrue(mixer.isMasterEnabled)
        XCTAssertTrue(mixer.isPausedWithMain)
        XCTAssertFalse(mixer.isAudible)
        // @ai-end
    }

    // MARK: - 10. M4 Gate 1 & Gate 2 Repair Round 1 Regression Tests

    @MainActor
    func testM4Gate1SleepTimerStabilityZeroOneHzMenuRebuildChurn() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)

        player.loadQueue(
            source: .main,
            tracks: [makeMainTrack(id: "st-1", title: "Al-Fatihah", surah: 1)],
            startIndex: 0,
            autoPlay: true
        )
        player.setSleepTimer(minutes: 15)
        XCTAssertTrue(player.isSleepTimerActive)
        XCTAssertEqual(player.sleepTimerRemainingSeconds, 900)
        XCTAssertEqual(player.sleepTimerDisplayMinutes, 15)
        XCTAssertNil(player.sleepTimerSubMinuteSeconds)
        XCTAssertTrue(ListeningFormatting.isSleepTimerPresetSelected(minutes: 15, player: player))

        // 59 consecutive 1 Hz ticks inside the 15-minute bucket (900s -> 841s) MUST NOT mutate
        // `sleepTimerDisplayMinutes`, `sleepTimerSubMinuteSeconds`, or `isSleepTimerActive`,
        // preventing 1 Hz SwiftUI rebuilds of FullPlayerView / TabletPlayerLayout menus.
        for _ in 0..<59 {
            player.tickSleepTimerOneSecond()
            XCTAssertTrue(player.isSleepTimerActive)
            XCTAssertEqual(player.sleepTimerDisplayMinutes, 15)
            XCTAssertNil(player.sleepTimerSubMinuteSeconds)
        }
        XCTAssertEqual(player.sleepTimerRemainingSeconds, 841)

        // Crossing below 60 seconds exposes sub-minute countdown cleanly.
        for _ in 0..<782 {
            player.tickSleepTimerOneSecond()
        }
        XCTAssertEqual(player.sleepTimerRemainingSeconds, 59)
        XCTAssertNil(player.sleepTimerDisplayMinutes)
        XCTAssertEqual(player.sleepTimerSubMinuteSeconds, 59)
    }

    @MainActor
    func testM4Gate2ResolvedRewayahQueuePlayNextPersistedLoveAndRepeatStudioOrder() throws {
        let dir = try makeTempDir(prefix: "player_ui_gate2")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)

        // 1. `playSurah` with Arabic surah subtitle + opaque UUID rewayahId MUST NOT trigger false fallback toast (MAJOR-5).
        let fatihah = try engine.surah(number: 1)
        player.playSurah(fatihah)
        let playingTrack = try XCTUnwrap(player.playbackState.currentTrack)
        XCTAssertEqual(playingTrack.subtitle, fatihah.nameArabic)
        let resolved = player.resolvedRewayah(for: playingTrack)
        XCTAssertEqual(resolved.rewayah, .hafs)
        XCTAssertFalse(resolved.isFallback, "MAJOR-5: Arabic surah subtitle / opaque UUID must never produce false 'Showing in Hafs' fallback")

        // 2. Persisted Love button writes to Rust UserDb and survives fresh player initialization (MAJOR-5).
        XCTAssertFalse(player.isCurrentTrackLoved)
        player.toggleLoveCurrentTrack()
        XCTAssertTrue(player.isCurrentTrackLoved)
        XCTAssertFalse(try engine.listFavoriteSurahs().isEmpty)

        let secondPlayer = BayaanAudioPlayer(engine: engine, backend: RecordingPlayerBackend())
        secondPlayer.playSurah(fatihah)
        XCTAssertTrue(secondPlayer.isCurrentTrackLoved, "MAJOR-5: Loved track state must persist across player restarts")
        secondPlayer.toggleLoveCurrentTrack()
        XCTAssertFalse(secondPlayer.isCurrentTrackLoved)
        XCTAssertTrue(try engine.listFavoriteSurahs().isEmpty)

        // 3. Queue "Play Next" on a Played track (index 0 while playing index 2) lands immediately after current track (MAJOR-5).
        let q1 = makeMainTrack(id: "q1", title: "Al-Fatihah", surah: 1)
        let q2 = makeMainTrack(id: "q2", title: "Al-Baqarah", surah: 2)
        let q3 = makeMainTrack(id: "q3", title: "Ali 'Imran", surah: 3)
        let q4 = makeMainTrack(id: "q4", title: "An-Nisa", surah: 4)
        player.loadQueue(source: .main, tracks: [q1, q2, q3, q4], startIndex: 2, autoPlay: true)
        XCTAssertEqual(player.playbackState.currentTrack?.id, "q3")
        let curIdx = Int(player.playbackState.queueIndex)
        player.moveQueueTracks(fromOffsets: IndexSet(integer: 0), toOffset: curIdx + 1)
        let newCurIdx = Int(player.playbackState.queueIndex)
        XCTAssertEqual(player.playbackState.currentTrack?.id, "q3")
        XCTAssertEqual(player.queueTracks[newCurIdx + 1].id, "q1", "MAJOR-5: Play Next on Played track must place it immediately after current")

        // 4. `clearUpNext()` terminates cleanly and leaves only 0...currentIndex (MINOR-3).
        player.clearUpNext()
        XCTAssertEqual(player.queueTracks.count, newCurIdx + 1)

        // 5. `startVerseRepeatStudio` on a different surah loads target surah FIRST while preserving reciter & repeat range (MAJOR-3).
        player.startVerseRepeatStudio(VerseRepeatStudioConfig(
            surahNumber: 112,
            fromAyah: 1,
            toAyah: 3,
            verseRepeatCount: 2,
            rangeRepeatCount: 2,
            rate: 0.75
        ))
        XCTAssertEqual(player.playbackState.currentTrack?.surah, 112)
        XCTAssertEqual(player.playbackState.currentTrack?.reciterId, "alafasy")
        XCTAssertTrue(player.repeatStudio.isActive)
        XCTAssertEqual(player.repeatStudio.fromAyah, 1)
        XCTAssertEqual(player.repeatStudio.toAyah, 3)
        XCTAssertEqual(player.playbackState.repeatMode, .ayahRange)
        XCTAssertEqual(player.playbackState.playbackRate, 0.75, accuracy: 0.001)
    }

    @MainActor
    func testM4Gate2R2AtomicClearUpNextAndUploadUserRecitationLovedIsolation() throws {
        let dir = try makeTempDir(prefix: "atomic_clear_and_upload_love")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)

        // 1. Atomic `clearUpNext()` removes 3 upcoming tracks in a SINGLE Rust transition_seq step (MINOR-2)
        let tracks = [
            makeMainTrack(id: "c1", title: "Al-Fatihah", surah: 1),
            makeMainTrack(id: "c2", title: "Al-Baqarah", surah: 2),
            makeMainTrack(id: "c3", title: "Ali 'Imran", surah: 3),
            makeMainTrack(id: "c4", title: "An-Nisa", surah: 4),
            makeMainTrack(id: "c5", title: "Al-Ma'idah", surah: 5),
        ]
        player.loadQueue(source: .main, tracks: tracks, startIndex: 1, autoPlay: true)
        let seqBeforeClear = try engine.audioUnifiedSnapshotM4().transitionSeq
        player.clearUpNext()
        let seqAfterClear = try engine.audioUnifiedSnapshotM4().transitionSeq
        XCTAssertEqual(player.queueTracks.map(\.id), ["c1", "c2"])
        XCTAssertEqual(
            seqAfterClear,
            seqBeforeClear + 1,
            "MINOR-2: clearUpNext() must use atomic Rust audio_queue_clear_up_next (1 transition, not N)"
        )

        // 2. Two user uploads of Surah 1 MUST have isolated persisted loved states (MINOR-3)
        let uploadA = BayaanCoreModels.AudioTrack(
            id: "upload-rec-A",
            source: .main,
            title: "My Al-Fatihah A",
            subtitle: "Upload",
            artist: "Me",
            url: "file:///tmp/upload_a.mp3",
            durationMs: 30_000,
            surah: 1,
            ayah: nil,
            localPath: "/tmp/upload_a.mp3",
            reciterId: nil,
            rewayahId: nil
        )
        let uploadB = BayaanCoreModels.AudioTrack(
            id: "upload-rec-B",
            source: .main,
            title: "My Al-Fatihah B",
            subtitle: "Upload",
            artist: "Me",
            url: "file:///tmp/upload_b.mp3",
            durationMs: 30_000,
            surah: 1,
            ayah: nil,
            localPath: "/tmp/upload_b.mp3",
            reciterId: nil,
            rewayahId: nil
        )
        player.loadQueue(source: .main, tracks: [uploadA, uploadB], startIndex: 0, autoPlay: false)
        XCTAssertFalse(player.isCurrentTrackLoved)
        player.toggleLoveCurrentTrack()
        XCTAssertTrue(player.isCurrentTrackLoved)
        XCTAssertTrue(player.isTrackLoved(uploadA))
        XCTAssertFalse(player.isTrackLoved(uploadB), "MINOR-3: Upload B must NOT inherit Upload A's loved state")

        // Verify persisted across fresh player restart
        let restarted = BayaanAudioPlayer(engine: engine, backend: RecordingPlayerBackend())
        restarted.loadQueue(source: .main, tracks: [uploadA, uploadB], startIndex: 1, autoPlay: false)
        XCTAssertFalse(restarted.isCurrentTrackLoved, "MINOR-3: Restarted player on Upload B must NOT read Upload A favorite")
        XCTAssertTrue(restarted.isTrackLoved(uploadA))
    }
}
