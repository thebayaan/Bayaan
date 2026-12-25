import AVFoundation
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class PlayerRepeatTests: XCTestCase {
    @MainActor
    func testM4LiveRustAbRepeatStudioProgressionAndCounterReset() throws {
        let dir = try makeTempDir(prefix: "ab_repeat")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        // Surah 1: ayah 1 = 1000..5000, ayah 2 = 5000..9000, ayah 3 = 9000..13000
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: "ab-reciter",
            surah: 1,
            json: makeSurahTimingsJson(surah: 1, ayahs: 7),
            source: "r2"
        )

        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend, audioSessionCoordinator: coord)

        // Start Mushaf A-B Repeat: 1:1..1:2, verseRepeat=2, rangeRepeat=2
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "ab-reciter",
            reciterName: "Alafasy",
            serverUrl: "https://cdn.thebayaan.com/audio/ab",
            surah: 1,
            startAyah: 1,
            rangeStartSurah: 1,
            rangeStartAyah: 1,
            rangeEndSurah: 1,
            rangeEndAyah: 2,
            verseRepeat: 2,
            rangeRepeat: 2,
            rate: 1.0,
            reciterRewayahName: "Hafs",
            mushafRewayah: .hafs
        ))
        XCTAssertEqual(player.mushafState.verseRepeatCount, 2)
        XCTAssertEqual(player.mushafState.rangeRepeatCount, 2)
        XCTAssertEqual(player.mushafState.versePlayCount, 1)
        XCTAssertEqual(player.mushafState.rangePlayCount, 1)

        // @ai-start
        // Rust ignores positions until the start seek has landed.
        player.syncPositionMs(1_200)
        player.syncPositionMs(1_500)
        // @ai-end
        // Crossing into ayah 2 on pass 1 of ayah 1 -> Rust loops back to ayah 1 (1000 ms)
        backend.recordedEffects.removeAll()
        player.syncPositionMs(5_200)
        XCTAssertTrue(backend.recordedEffects.contains { effect in
            if case let .seekToMs(.mushaf, pos) = effect { return pos == 1_000 }
            return false
        }, "Pass 1 of ayah 1 with verseRepeat=2 must seek back to 1000ms")
        XCTAssertEqual(player.mushafState.versePlayCount, 2)

        // Stray pre-seek ticks at 5200ms are ignored by Rust's 2,000 ms stale-seek guard; settling into
        // ayah 1 (2 landed ticks at 1200ms -> 1500ms) clears the settle guard, and then crossing into
        // 5200ms advances to ayah 2 & resets versePlayCount to 1!
        player.syncPositionMs(5_200)
        XCTAssertEqual(player.mushafState.currentAyah, 1, "Seek-settle guard must ignore stray pre-seek tick")
        player.syncPositionMs(1_200)
        player.syncPositionMs(1_500)
        backend.recordedEffects.removeAll()
        player.syncPositionMs(5_200)
        XCTAssertEqual(player.mushafState.currentAyah, 2)
        XCTAssertEqual(player.mushafState.versePlayCount, 1)

        // Updating repeat counts & range cleanly resets counters to 1
        _ = try player.mushafSetRepeatCounts(verseRepeat: 3, rangeRepeat: 1)
        XCTAssertEqual(player.mushafState.verseRepeatCount, 3)
        XCTAssertEqual(player.mushafState.rangeRepeatCount, 1)
        XCTAssertEqual(player.mushafState.versePlayCount, 1)
        XCTAssertEqual(player.mushafState.rangePlayCount, 1)

        _ = try player.mushafSetRange(start: BayaanCoreModels.VerseKey(surah: 1, ayah: 2), end: BayaanCoreModels.VerseKey(surah: 1, ayah: 4))
        XCTAssertEqual(player.mushafState.versePlayCount, 1)
        XCTAssertEqual(player.mushafState.rangePlayCount, 1)
    }

    @MainActor
    func testM4Gate2R2RepeatStudioSplitVerseBazzi112AndTwoSecondSeekSettleWindow() throws {
        let fixtures = timingFixturesRoot()
        let bazzi112URL = fixtures.appendingPathComponent("bazzi-296/112.json")
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: bazzi112URL.path),
            "Frozen Bazzi 112 fixture required at \(bazzi112URL.path)"
        )

        let dir = try makeTempDir(prefix: "repeat_split_bazzi112")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        _ = try engine.timingRememberRewayah(rewayatId: "296", rewayahName: "Al-Bazzi")
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: "296",
            surah: 112,
            json: try String(contentsOf: bazzi112URL),
            source: "r2"
        )
        let raw112 = try engine.timestampsRawForSurah(rewayatId: "296", surah: 112)
        let entry3 = try XCTUnwrap(raw112.first(where: { $0.ayah == 3 }))
        let entry4 = try XCTUnwrap(raw112.first(where: { $0.ayah == 4 }))

        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)
        var fakeClockMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
        player.clockMsProvider = { fakeClockMs }

        let surah112 = try engine.surah(number: 112)
        player.playSurah(surah112, reciterId: "bazzi-rec", reciterName: "Bazzi Reciter", rewayahId: "296")
        XCTAssertEqual(player.currentSurahMapping?.mode, .riwayah)

        // Start Repeat Studio on Hafs 112:3 (which splits across Bazzi entries 3..=4), 2 passes of verse, 1 pass of range.
        player.startVerseRepeatStudio(VerseRepeatStudioConfig(
            surahNumber: 112,
            fromAyah: 3,
            toAyah: 3,
            verseRepeatCount: 2,
            rangeRepeatCount: 1,
            rate: 1.0
        ))
        backend.recordedEffects.removeAll()

        // 1. Mid and near-end of entry 3 MUST NOT loop early (must allow entry 4 to play!).
        player.audioBackendDidUpdatePosition(ms: entry3.timestampFromMs + 100, durationMs: 30_000)
        player.audioBackendDidUpdatePosition(ms: entry3.timestampToMs - 50, durationMs: 30_000)
        let earlyLoopSeeks = backend.recordedEffects.filter { fx in
            if case .seekToMs = fx { return true }
            return false
        }
        XCTAssertTrue(earlyLoopSeeks.isEmpty, "MAJOR-3: Split verse Bazzi 112:3 must NEVER loop at end of entry 3 before entry 4 plays")

        // 2. Reaching end of entry 4 triggers pass 1 -> pass 2 seek back to entry 3's start.
        player.audioBackendDidUpdatePosition(ms: entry4.timestampFromMs + 100, durationMs: 30_000)
        player.audioBackendDidUpdatePosition(ms: entry4.timestampToMs - 50, durationMs: 30_000)
        let seekTargetMs: UInt64? = backend.recordedEffects.compactMap { fx in
            if case let .seekToMs(_, pos) = fx { return pos }
            return nil
        }.last
        XCTAssertEqual(seekTargetMs, entry3.timestampFromMs, "MAJOR-3: Split verse loop must seek back to entry 3 start")
        XCTAssertTrue(player.repeatStudio.isActive)

        // 3. 25 consecutive 20 Hz pre-seek ticks over 1,250 ms (< 2,000 ms settle window) MUST NOT burn pass 2!
        backend.recordedEffects.removeAll()
        for _ in 0..<25 {
            fakeClockMs += 50
            player.audioBackendDidUpdatePosition(ms: entry4.timestampToMs - 50, durationMs: 30_000)
        }
        XCTAssertTrue(player.repeatStudio.isActive, "MAJOR-3: 2,000 ms seek-settle window must suppress 1,250 ms of slow-HTTP pre-seek ticks")
        XCTAssertNotEqual(player.playbackState.status, .paused)

        // 4. Seek lands near entry 3 start -> plays entry 3 + entry 4 -> finishes pass 2 & pauses cleanly.
        fakeClockMs += 50
        player.audioBackendDidUpdatePosition(ms: entry3.timestampFromMs + 50, durationMs: 30_000)
        fakeClockMs += 50
        player.audioBackendDidUpdatePosition(ms: entry4.timestampFromMs + 50, durationMs: 30_000)
        fakeClockMs += 50
        player.audioBackendDidUpdatePosition(ms: entry4.timestampToMs - 50, durationMs: 30_000)
        XCTAssertFalse(player.repeatStudio.isActive)
        XCTAssertEqual(player.playbackState.status, .paused)
    }

    @MainActor
    func testM4R4Major3EofEndGuardSuppressesFalseExternalPauseAndMushafEofRepeatStaysLive() throws {
        // 1. Pure `END_GUARD_S = 0.5` predicate (`MushafAudioService.ts:53-56`)
        XCTAssertTrue(AVFoundationAudioBackend.isAtAudioEnd(currentSeconds: 9.5, durationSeconds: 10.0))
        XCTAssertTrue(AVFoundationAudioBackend.isAtAudioEnd(currentSeconds: 9.6, durationSeconds: 10.0))
        XCTAssertTrue(AVFoundationAudioBackend.isAtAudioEnd(currentSeconds: 10.0, durationSeconds: 10.0))
        XCTAssertFalse(AVFoundationAudioBackend.isAtAudioEnd(currentSeconds: 9.49, durationSeconds: 10.0))
        XCTAssertFalse(AVFoundationAudioBackend.isAtAudioEnd(currentSeconds: 5.0, durationSeconds: 10.0))
        XCTAssertFalse(AVFoundationAudioBackend.isAtAudioEnd(currentSeconds: 5.0, durationSeconds: 0.0))
        XCTAssertFalse(AVFoundationAudioBackend.isAtAudioEnd(currentSeconds: .nan, durationSeconds: 10.0))

        // 2. `AVFoundationAudioBackend.handleTimeControlStatusChange` suppresses EOF pause within 0.5s
        //    while still reporting real mid-surah OS external pauses.
        final class PauseSpyDelegate: AudioPlaybackDelegate {
            var externalPauseCount = 0
            func audioBackendDidUpdatePosition(ms: UInt64, durationMs: UInt64?) {}
            func audioBackendDidBecomeReady(durationMs: UInt64?) {}
            func audioBackendDidChangeBuffering(_ buffering: Bool) {}
            func audioBackendDidPauseExternally() { externalPauseCount += 1 }
            func audioBackendDidFinishCurrentItem() {}
            func audioBackendDidEncounterError(_ message: String) {}
        }

        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let avBackend = AVFoundationAudioBackend(audioSessionCoordinator: coord)
        let spy = PauseSpyDelegate()
        avBackend.delegate = spy
        avBackend.execute(effect: .loadAndPlay(
            source: .mushaf,
            track: makeMainTrack(id: "eof-guard-track", title: "Al-Ikhlas", surah: 112),
            startPositionMs: 0,
            playbackRate: 1.0
        ))
        // Confirm playing first so external pause guard is armed.
        avBackend.handleTimeControlStatusChange(.playing, liveRate: 1.0, currentSeconds: 1.0, durationSeconds: 10.0, hasCurrentItem: true)
        XCTAssertTrue(avBackend.isPrimaryPlaybackActive)

        // Pause within END_GUARD_S (0.5s) of EOF -> MUST NOT fire external pause!
        avBackend.handleTimeControlStatusChange(.paused, liveRate: 0.0, currentSeconds: 9.6, durationSeconds: 10.0, hasCurrentItem: true)
        XCTAssertEqual(spy.externalPauseCount, 0, "MAJOR-3: Natural EOF pause within 0.5s must NOT trigger audioBackendDidPauseExternally()")
        XCTAssertTrue(avBackend.isPrimaryPlaybackActive, "MAJOR-3: EOF pause within 0.5s must keep primary playback active for DidPlayToEndTime")

        // Boundary check at exact `duration - 0.5`
        avBackend.handleTimeControlStatusChange(.paused, liveRate: 0.0, currentSeconds: 9.5, durationSeconds: 10.0, hasCurrentItem: true)
        XCTAssertEqual(spy.externalPauseCount, 0, "MAJOR-3: Exact END_GUARD_S boundary must suppress external pause")

        // Real mid-surah OS pause (`5.0s` of `10.0s`) -> MUST fire external pause!
        avBackend.handleTimeControlStatusChange(.paused, liveRate: 0.0, currentSeconds: 5.0, durationSeconds: 10.0, hasCurrentItem: true)
        XCTAssertEqual(spy.externalPauseCount, 1, "Mid-surah external OS pause must still fire audioBackendDidPauseExternally()")
        XCTAssertFalse(avBackend.isPrimaryPlaybackActive)

        // 3. Defense-in-depth Rust + Swift: even if `audioBackendDidPauseExternally()` races EOF
        //    during Mushaf final-verse repeat AND same-surah range repeat, `audioBackendDidFinishCurrentItem()`
        //    must reset `mushafState.paused = false`, keep Lock Screen live, and continue tracking!
        let dir = try makeTempDir(prefix: "m4_r4_major3_mushaf_eof")
        defer { try? FileManager.default.removeItem(at: dir) }
        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        let json112 = """
        {"ayahs":[
            {"ayah_number":1,"timestamp_from":0,"timestamp_to":3000},
            {"ayah_number":2,"timestamp_from":3000,"timestamp_to":6000},
            {"ayah_number":3,"timestamp_from":6000,"timestamp_to":9000},
            {"ayah_number":4,"timestamp_from":9000,"timestamp_to":12000}
        ]}
        """
        _ = try engine.timestampsCacheSurahJson(rewayatId: "eof-mushaf-rw", surah: 112, json: json112, source: "r2")

        let recBackend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: recBackend,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "eof-mushaf-rw",
            reciterName: "Hafs Reciter",
            serverUrl: "https://cdn.thebayaan.com/audio/eof-mushaf-rw",
            surah: 112,
            startAyah: 4,
            verseRepeat: 2,
            rangeRepeat: 1
        ))
        // Simulate external pause racing right before EOF on final verse 112:4
        player.audioBackendDidPauseExternally()
        XCTAssertTrue(player.mushafState.paused)

        player.audioBackendDidFinishCurrentItem()
        XCTAssertFalse(player.mushafState.paused, "MAJOR-3: Final-verse EOF repeat must clear paused state")
        XCTAssertEqual(player.lockScreen?.isPlaying, true, "MAJOR-3: Lock Screen must stay live after EOF repeat")
        XCTAssertTrue(player.capabilities.canPause)
        XCTAssertEqual(player.mushafState.currentAyah, 4)

        // Now test same-surah range repeat (112:3..112:4, 2x range) racing external pause at EOF
        _ = try player.mushafSetRange(
            start: VerseKey(surah: 112, ayah: 3),
            end: VerseKey(surah: 112, ayah: 4)
        )
        _ = try player.mushafSetRepeatCounts(verseRepeat: 1, rangeRepeat: 2)
        player.syncPositionMs(9_200)
        XCTAssertEqual(player.mushafState.currentAyah, 4)

        player.audioBackendDidPauseExternally()
        XCTAssertTrue(player.mushafState.paused)
        player.audioBackendDidFinishCurrentItem()
        XCTAssertFalse(player.mushafState.paused, "MAJOR-3: Same-surah range EOF repeat must clear paused state")
        XCTAssertEqual(player.lockScreen?.isPlaying, true)
        XCTAssertEqual(player.mushafState.currentAyah, 3)

        // Land the seek across Mushaf's 10 settle ticks on ayah 3 (`6_050..6_410 ms`), then advance
        // into ayah 4 (`9_500 ms`): subsequent ticks MUST keep tracking verses (NOT frozen by `paused == true`).
        for i in 0..<10 {
            player.syncPositionMs(6_050 + UInt64(i) * 40)
        }
        XCTAssertEqual(player.mushafState.currentAyah, 3)
        player.syncPositionMs(9_500)
        XCTAssertEqual(player.mushafState.currentAyah, 4, "MAJOR-3: Verse tracking must remain live after EOF repeat resume")
    }

    @MainActor
    func testM4R4Major4RepeatStudioOnDifferentUncachedSurahWithFromAyahGt1SeeksWhenCdnTimingsArrive() throws {
        let dir = try makeTempDir(prefix: "m4_r4_major4_deferred_seek")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        var fakeClockMs: Int64 = 100_000
        player.clockMsProvider = { fakeClockMs }

        // 1. Start on Surah 1 with custom uncached rewayah ID
        let surah1 = try engine.surah(number: 1)
        player.playSurah(surah1, reciterId: "rec-uncached", reciterName: "Uncached Reciter", rewayahId: "rw-uncached-m4")
        XCTAssertEqual(player.playbackState.currentTrack?.surah, 1)

        // 2. Start Verse Repeat Studio on a DIFFERENT uncached Surah 107 (Al-Ma'un, 7 ayahs) with `fromAyah: 3, toAyah: 5`
        backend.recordedEffects.removeAll()
        player.startVerseRepeatStudio(VerseRepeatStudioConfig(
            surahNumber: 107,
            fromAyah: 3,
            toAyah: 5,
            verseRepeatCount: 2,
            rangeRepeatCount: 1,
            rate: 1.0
        ))
        XCTAssertEqual(player.playbackState.currentTrack?.surah, 107)
        XCTAssertTrue(player.repeatStudio.isActive)
        XCTAssertEqual(player.repeatStudio.fromAyah, 3)
        XCTAssertEqual(player.repeatStudio.toAyah, 5)
        let preTimingSeeks = backend.recordedEffects.filter { if case .seekToMs = $0 { return true }; return false }
        XCTAssertTrue(preTimingSeeks.isEmpty, "No seek possible before Surah 107 CDN timestamps arrive")

        // 3. Async CDN timestamps arrive via `applyCdnTimestampsJson` (with default `seekToAyah: nil`!)
        let surah107Json = """
        {"ayahs":[
            {"ayah_number":1,"timestamp_from":0,"timestamp_to":3000},
            {"ayah_number":2,"timestamp_from":3000,"timestamp_to":7000},
            {"ayah_number":3,"timestamp_from":7000,"timestamp_to":10000},
            {"ayah_number":4,"timestamp_from":10000,"timestamp_to":13000},
            {"ayah_number":5,"timestamp_from":13000,"timestamp_to":16000},
            {"ayah_number":6,"timestamp_from":16000,"timestamp_to":19000},
            {"ayah_number":7,"timestamp_from":19000,"timestamp_to":22000}
        ]}
        """
        backend.recordedEffects.removeAll()
        player.applyCdnTimestampsJson(
            rewayahId: "rw-uncached-m4",
            surah: 107,
            json: surah107Json
        )

        let deferredSeeks: [UInt64] = backend.recordedEffects.compactMap { fx in
            if case let .seekToMs(_, posMs) = fx { return posMs }
            return nil
        }
        XCTAssertEqual(
            deferredSeeks,
            [7_000],
            "MAJOR-4: Arriving CDN timestamps must immediately emit EXACTLY ONE .seekToMs to fromAyah 3 (7,000 ms)"
        )
        XCTAssertEqual(player.playbackState.positionMs, 7_000)
        XCTAssertEqual(player.currentAyahTimestamp?.ayahNumber, 3)

        // 4. Verify Rust's 2,000 ms seek-settle guard was armed (stale pre-seek ticks at 200 ms absorbed)
        backend.recordedEffects.removeAll()
        for _ in 0..<10 {
            fakeClockMs += 50
            player.audioBackendDidUpdatePosition(ms: 200, durationMs: 22_000)
        }
        XCTAssertTrue(player.repeatStudio.isActive)
        XCTAssertTrue(
            backend.recordedEffects.filter { if case .seekToMs = $0 { return true }; return false }.isEmpty,
            "Stale pre-seek ticks during 2,000 ms settle window must not trigger extra seeks"
        )

        // 5. Direct `UniFfiBayaanEngine.m4AudioRepeatStudioAttachTimings` FFI bridge verification (Surah 112, 4 ayahs)
        let engine2 = try UniFfiBayaanEngine.inMemory()
        _ = try engine2.audioUnifiedLoadQueueM4(
            source: .main,
            tracks: [makeMainTrack(id: "attach-s112", title: "Al-Ikhlas", surah: 112)],
            startIndex: 0,
            autoPlay: true
        )
        _ = try engine2.audioRepeatStudioStart(RepeatStudioRequestModel(
            source: .main,
            surah: 112,
            fromAyah: 3,
            toAyah: 4,
            verseRepeatCount: 2,
            rangeRepeatCount: 1,
            rawTimings: [],
            seekToStart: true
        ))
        let attachTransition = try engine2.m4AudioRepeatStudioAttachTimings(
            surah: 112,
            rewayatId: nil,
            reciterRewayahName: nil,
            rawTimings: [
                RawAyahTimingModel(surah: 112, ayah: 1, timestampFromMs: 0, timestampToMs: 3_000),
                RawAyahTimingModel(surah: 112, ayah: 2, timestampFromMs: 3_000, timestampToMs: 7_000),
                RawAyahTimingModel(surah: 112, ayah: 3, timestampFromMs: 7_000, timestampToMs: 10_000),
                RawAyahTimingModel(surah: 112, ayah: 4, timestampFromMs: 10_000, timestampToMs: 13_000),
            ]
        )
        XCTAssertTrue(
            attachTransition.effects.contains { fx in
                if case .coordinator(effect: .seekToMs(source: .main, positionMs: 7_000)) = fx { return true }
                return false
            },
            "UniFfiBayaanEngine.m4AudioRepeatStudioAttachTimings must emit deferred .seekToMs(7_000)"
        )
    }
}
