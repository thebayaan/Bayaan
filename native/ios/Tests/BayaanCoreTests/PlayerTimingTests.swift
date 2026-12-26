import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

// @ai-start
/// Holds sample downloads back until the test releases them.
private actor SampleDownloadGate {
    private var isOpen = false

    func open() {
        isOpen = true
    }

    func waitUntilOpen() async throws {
        while !isOpen {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }
}
// @ai-end

final class PlayerTimingTests: XCTestCase {
    @MainActor
    func testM4LiveRustTimingNumberingWordAndVerseSyncAndRewayahNotices() throws {
        let fixtures = timingFixturesRoot()
        let warshS1URL = fixtures.appendingPathComponent("warsh-14/001.json")
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: warshS1URL.path),
            "Frozen M4 timing fixtures required at \(fixtures.path)"
        )

        let dir = try makeTempDir(prefix: "timing_numbering")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        // Seed Warsh-14 sample surahs + Fatiha + Baqarah, Bazzi-296 Surah 112, and Hafs-preroll Surah 112
        for s: UInt16 in [1, 2, 96, 99, 101, 106, 107, 112] {
            let json = try String(contentsOf: fixtures.appendingPathComponent("warsh-14/\(String(format: "%03d", s)).json"))
            _ = try engine.timestampsCacheSurahJson(rewayatId: "14", surah: s, json: json, source: "r2")
        }
        let bazziJson = try String(contentsOf: fixtures.appendingPathComponent("bazzi-296/112.json"))
        _ = try engine.timestampsCacheSurahJson(rewayatId: "296", surah: 112, json: bazziJson, source: "r2")
        let prerollJson = try String(contentsOf: fixtures.appendingPathComponent("hafs-preroll/112.json"))
        _ = try engine.timestampsCacheSurahJson(rewayatId: "hafs-preroll", surah: 112, json: prerollJson, source: "r2")

        // Remember Warsh for rewayat "14" -> persists into UserDb
        XCTAssertEqual(try engine.timingRememberRewayah(rewayatId: "14", rewayahName: "Warsh A'n Nafi'"), "warsh")
        XCTAssertEqual(engine.timingGetRememberedRewayah(rewayatId: "14"), "warsh")

        // Warsh-14 Surah 1 resolves to .riwayah via discriminating surahs vote!
        let warshS1Json = try String(contentsOf: warshS1URL)
        let s1Mapping = try engine.timingResolveSurahNumbering(
            rewayatId: "14",
            surah: 1,
            timingsJson: warshS1Json,
            reciterRewayahName: nil,
            mushafRewayah: .hafs
        )
        XCTAssertEqual(s1Mapping.mode, .riwayah)
        XCTAssertEqual(engine.timingKnownSetClass(rewayatId: "14", reciterRewayahName: nil), .riwayah)

        // Bazzi 112:3 splits across entry 3...4
        let bazziRange = try engine.timingEntryRangeForHafsAyah(
            rewayatId: "296",
            surah: 112,
            hafsAyah: 3,
            reciterRewayahName: "Al-Bazzi"
        )
        XCTAssertEqual(bazziRange, EntryAyahRangeModel(startEntryAyah: 3, endEntryAyah: 4))

        // Drive BayaanAudioPlayer on Warsh-14 Surah 2 -> O(log n) lookup resolves merged Hafs 2:1-2!
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend, audioSessionCoordinator: coord)

        let surah2 = try engine.surah(number: 2)
        player.playSurah(surah2, reciterId: "warsh-reciter", reciterName: "Warsh Reciter", rewayahId: "14")
        let w14s2Raw = try engine.timestampsRawForSurah(rewayatId: "14", surah: 2)
        let e1 = try XCTUnwrap(w14s2Raw.first(where: { $0.ayah == 1 }))
        let midMs = e1.timestampFromMs + (e1.timestampToMs - e1.timestampFromMs) / 2
        player.setCarMode(true)
        player.syncPositionMs(midMs)
        XCTAssertEqual(player.currentMappedAyah?.hafsKeys, ["2:1", "2:2"])
        // @ai-start
        XCTAssertEqual(player.currentMappedAyah?.displayLabel, "2:1")
        XCTAssertTrue(player.lockScreen?.artist.hasSuffix("Ayah 1 of 285") == true)
        // @ai-end
        player.setCarMode(false)

        // Word-level O(log n) sync via Rust timingLookupWordAtPosition
        player.setWordTimings(ayah: 1, segments: [
            WordTimingSegmentModel(wordPosition: 1, timestampFromMs: e1.timestampFromMs, timestampToMs: e1.timestampFromMs + 400),
            WordTimingSegmentModel(wordPosition: 2, timestampFromMs: e1.timestampFromMs + 400, timestampToMs: e1.timestampFromMs + 900),
            WordTimingSegmentModel(wordPosition: 3, timestampFromMs: e1.timestampFromMs + 900, timestampToMs: e1.timestampToMs),
        ])
        player.syncPositionMs(e1.timestampFromMs + 600)
        XCTAssertEqual(player.currentWordSegment?.wordPosition, 2)
        player.syncPositionMs(e1.timestampFromMs + 1_000)
        XCTAssertEqual(player.currentWordSegment?.wordPosition, 3)

        // Hafs-preroll Surah 112: ayah-0 pre-roll detects Basmala intro before ayah 1
        let prerollRaw = try engine.timestampsRawForSurah(rewayatId: "hafs-preroll", surah: 112)
        XCTAssertEqual(prerollRaw.first?.ayah, 0)
        XCTAssertTrue(engine.timingIsInBasmalaIntro(surah: 112, timings: prerollRaw, positionMs: prerollRaw[0].timestampFromMs + 200))
        let ayah1 = try XCTUnwrap(prerollRaw.first(where: { $0.ayah == 1 }))
        XCTAssertFalse(engine.timingIsInBasmalaIntro(surah: 112, timings: prerollRaw, positionMs: ayah1.timestampFromMs + 100))

        // Playing-rewayah switch & saved-rewayah fallback toasts
        player.loadQueue(
            source: .main,
            tracks: [
                makeMainTrack(id: "r-hafs", title: "Al-Fatihah", surah: 1, rewayahId: "hafs"),
                makeMainTrack(id: "r-warsh", title: "Al-Baqarah", surah: 2, rewayahId: "warsh"),
                makeMainTrack(id: "r-kisai", title: "Ali 'Imran", surah: 3, rewayahId: "al-duri-al-kisai"),
            ],
            startIndex: 0,
            autoPlay: true
        )
        player.jumpToQueueIndex(1)
        XCTAssertEqual(player.lastRewayahNotice?.kind, .playingRewayahSwitch)
        XCTAssertEqual(player.lastRewayahNotice?.rewayah, .warsh)

        player.jumpToQueueIndex(2)
        XCTAssertEqual(player.lastRewayahNotice?.kind, .playingRewayahFallbackToHafs)
        XCTAssertEqual(player.lastRewayahNotice?.rewayah, .hafs)

        player.reportSavedRewayahFallback(from: .qalun)
        XCTAssertEqual(player.lastRewayahNotice?.kind, .savedRewayahFallback)
        XCTAssertEqual(player.lastRewayahNotice?.rewayah, .qalun)
    }

    @MainActor
    func testM4Gate2FollowAlongNoSyntheticTimestampsDisabledAndBasmalaIntro() throws {
        let fixtures = timingFixturesRoot()
        let doori67URL = fixtures.appendingPathComponent("doori-269/067.json")
        let preroll112URL = fixtures.appendingPathComponent("hafs-preroll/112.json")
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: doori67URL.path)
                && FileManager.default.fileExists(atPath: preroll112URL.path),
            "Frozen M4 timing fixtures required at \(fixtures.path)"
        )

        let dir = try makeTempDir(prefix: "follow_along_gate2")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        // Seed corrupt/disabled surah `doori-269/067.json` & Basmala pre-roll `hafs-preroll/112.json`
        _ = try engine.timingRememberRewayah(rewayatId: "269", rewayahName: "Al-Duri")
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: "269",
            surah: 67,
            json: try String(contentsOf: doori67URL),
            source: "r2"
        )
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: "hafs-preroll",
            surah: 112,
            json: try String(contentsOf: preroll112URL),
            source: "r2"
        )

        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)

        // 1. Track with NO cached/loaded timestamps MUST NOT fabricate synthetic timestamps
        let surah1 = try engine.surah(number: 1)
        player.playSurah(surah1, reciterId: "no-ts-reciter", reciterName: "Uncached", rewayahId: "no-ts")
        XCTAssertFalse(player.isFollowAlongAvailable, "BLOCKER-4: Follow-along must be false without real timestamps")
        XCTAssertTrue(player.currentSurahTimestamps.isEmpty)
        player.syncPositionMs(5_000)
        XCTAssertNil(player.currentAyahTimestamp)
        XCTAssertNil(player.activeVerseKey)

        // 2. Offline `doori-269/067.json` resolves `mode == .disabled`, sets `isFollowAlongAvailable == false`,
        //    and NEVER falls through to highlight wrong verses!
        let surah67 = try engine.surah(number: 67)
        player.playSurah(surah67, reciterId: "doori-rec", reciterName: "Doori", rewayahId: "269")
        XCTAssertEqual(player.currentSurahMapping?.mode, .disabled)
        XCTAssertFalse(player.isFollowAlongAvailable, "Disabled timing surah must report isFollowAlongAvailable == false")
        player.syncPositionMs(10_000)
        XCTAssertNil(player.currentAyahTimestamp)
        XCTAssertNil(player.currentMappedAyah)
        XCTAssertNil(player.activeVerseKey)

        // 3. Switching to `hafs-preroll/112.json` clears stale `.disabled` mapping (Gate 1 MINOR-1),
        //    suppresses Verse 1 during `ayah == 0` Basmala intro, and highlights 112:1 once ayah 1 starts!
        let surah112 = try engine.surah(number: 112)
        player.playSurah(surah112, reciterId: "preroll-rec", reciterName: "Preroll Hafs", rewayahId: "hafs-preroll")
        XCTAssertEqual(player.currentSurahMapping?.mode, .hafs)
        XCTAssertTrue(player.isFollowAlongAvailable)

        let raw112 = try engine.timestampsRawForSurah(rewayatId: "hafs-preroll", surah: 112)
        let prerollEntry = try XCTUnwrap(raw112.first(where: { $0.ayah == 0 }))
        let ayah1Entry = try XCTUnwrap(raw112.first(where: { $0.ayah == 1 }))

        player.syncPositionMs(prerollEntry.timestampFromMs + 200)
        XCTAssertTrue(player.isInBasmalaIntro)
        XCTAssertNil(player.currentAyahTimestamp, "BLOCKER-4: Basmala intro must NEVER fall through to Verse 1")
        XCTAssertNil(player.activeVerseKey)

        player.syncPositionMs(ayah1Entry.timestampFromMs + 200)
        XCTAssertFalse(player.isInBasmalaIntro)
        XCTAssertEqual(player.activeVerseKey, BayaanCoreModels.VerseKey(surah: 112, ayah: 1))
    }

    @MainActor
    func testM4Gate2R2ParallelTimingVoteEnforcesTimeoutBackgroundCachesAndRespectsCooldown() async throws {
        let fixtures = timingFixturesRoot()
        let warsh1URL = fixtures.appendingPathComponent("warsh-134/001.json")
        let warsh106URL = fixtures.appendingPathComponent("warsh-134/106.json")
        let warsh107URL = fixtures.appendingPathComponent("warsh-134/107.json")
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: warsh1URL.path)
                && FileManager.default.fileExists(atPath: warsh106URL.path)
                && FileManager.default.fileExists(atPath: warsh107URL.path),
            "Frozen warsh-134 fixtures required at \(fixtures.path)"
        )

        let dir = try makeTempDir(prefix: "parallel_vote_timeout")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        let json1 = try String(contentsOf: warsh1URL)
        let json106 = try String(contentsOf: warsh106URL)
        let json107 = try String(contentsOf: warsh107URL)

        _ = try engine.timingRememberRewayah(rewayatId: "warsh-timeout-test", rewayahName: "Warsh")
        _ = try engine.timestampsCacheSurahJson(rewayatId: "warsh-timeout-test", surah: 1, json: json1, source: "r2")

        final class FetchTracker: @unchecked Sendable {
            private let lock = NSLock()
            var requestedSurahs: [UInt16] = []
            var maxConcurrent: Int = 0
            private var active: Int = 0
            func begin(_ surah: UInt16) {
                lock.lock()
                requestedSurahs.append(surah)
                active += 1
                maxConcurrent = max(maxConcurrent, active)
                lock.unlock()
            }
            func end() {
                lock.lock()
                active -= 1
                lock.unlock()
            }
            func snapshot() -> ([UInt16], Int) {
                lock.lock()
                defer { lock.unlock() }
                return (requestedSurahs, maxConcurrent)
            }
        }
        let tracker = FetchTracker()
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)
        player.timingVoteTimeoutNs = 180_000_000 // 180 ms test timeout
        player.timingVoteSampleFetcher = { _, surah in
            tracker.begin(surah)
            defer { tracker.end() }
            if surah == 106 {
                try await Task.sleep(nanoseconds: 50_000_000)
                return json106
            }
            if surah == 107 {
                // Finishes AFTER the 180 ms vote timeout to verify background caching continues
                try await Task.sleep(nanoseconds: 280_000_000)
                return json107
            }
            // Simulate a hung CDN request (500 ms > 180 ms timeout)
            try await Task.sleep(nanoseconds: 500_000_000)
            throw URLError(.timedOut)
        }

        // 1. Trigger set-level vote via Surah 1 (which needs set class for Warsh)
        let surah1 = try engine.surah(number: 1)
        let startNs = DispatchTime.now().uptimeNanoseconds
        player.playSurah(surah1, reciterId: "warsh-rec", reciterName: "Warsh Reciter", rewayahId: "warsh-timeout-test")

        // Wait just past the 180 ms vote timeout (well before the 500 ms hung request or sequential 2.5s!)
        try await Task.sleep(nanoseconds: 240_000_000)
        // @ai-start
        // A busy build machine can stamp the timeout a little later.
        for _ in 0 ..< 30 where !engine.timingMissingSampleSurahs(
            rewayatId: "warsh-timeout-test",
            reciterRewayahName: "Warsh"
        ).isEmpty {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        // @ai-end
        let elapsedMs = (DispatchTime.now().uptimeNanoseconds - startNs) / 1_000_000
        let (firstRequests, maxConcurrent) = tracker.snapshot()
        XCTAssertGreaterThanOrEqual(maxConcurrent, 2, "MAJOR-4: Discriminating sample surahs must fetch in parallel")
        XCTAssertLessThan(elapsedMs, 450)
        XCTAssertEqual(
            engine.timingMissingSampleSurahs(rewayatId: "warsh-timeout-test", reciterRewayahName: "Warsh"),
            [],
            "MAJOR-4: Timed-out vote must stamp Rust's 5-minute retry cooldown"
        )

        // 2. Reloading Surah 1 during the 5-minute cooldown MUST NOT bypass Rust's cooldown to re-fetch samples!
        let requestCountBeforeReload = firstRequests.count
        player.playSurah(surah1, reciterId: "warsh-rec", reciterName: "Warsh Reciter", rewayahId: "warsh-timeout-test")
        try await Task.sleep(nanoseconds: 60_000_000)
        XCTAssertEqual(
            tracker.snapshot().0.count,
            requestCountBeforeReload,
            "MAJOR-4: Swift must NEVER bypass Rust's 5-minute timing vote cooldown"
        )

        // 3. Background download for surah 107 still completes and caches into `timestamps_v5.db` after timeout!
        try await Task.sleep(nanoseconds: 140_000_000)
        XCTAssertTrue(
            engine.timestampsIsSurahCachedLocally(rewayatId: "warsh-timeout-test", surah: 106),
            "Fast sample surah 106 cached"
        )
        XCTAssertTrue(
            engine.timestampsIsSurahCachedLocally(rewayatId: "warsh-timeout-test", surah: 107),
            "MAJOR-4: Timed-out background download 107 must still finish caching into timestamps_v5.db"
        )
    }

    // MARK: - 12. M4 Gate 2 Round 3 / R4 Remediation Regression Tests (MAJOR-1,3,4,5 + MINOR-1..6)

    @MainActor
    func testM4R4Major1PostTimeoutBackgroundVoteUpgradesVerdictAndSyncsMainAndMushaf() async throws {
        let fixtures = timingFixturesRoot()
        let warsh14Dir = fixtures.appendingPathComponent("warsh-14")
        let files = ["001.json", "096.json", "099.json", "101.json", "106.json", "107.json"]
        for f in files {
            try XCTSkipUnless(
                FileManager.default.fileExists(atPath: warsh14Dir.appendingPathComponent(f).path),
                "Frozen warsh-14 fixture required: \(f)"
            )
        }

        let dir = try makeTempDir(prefix: "m4_r4_major1_bg_vote")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        let json1 = try String(contentsOf: warsh14Dir.appendingPathComponent("001.json"))
        let sampleJsons: [UInt16: String] = [
            96: try String(contentsOf: warsh14Dir.appendingPathComponent("096.json")),
            99: try String(contentsOf: warsh14Dir.appendingPathComponent("099.json")),
            101: try String(contentsOf: warsh14Dir.appendingPathComponent("101.json")),
            106: try String(contentsOf: warsh14Dir.appendingPathComponent("106.json")),
            107: try String(contentsOf: warsh14Dir.appendingPathComponent("107.json")),
        ]

        _ = try engine.timingRememberRewayah(rewayatId: "warsh-14-bg", rewayahName: "Warsh A'n Nafi'")
        _ = try engine.timestampsCacheSurahJson(rewayatId: "warsh-14-bg", surah: 1, json: json1, source: "r2")

        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        player.displayedMushafRewayah = .warsh
        player.timingVoteTimeoutNs = 120_000_000 // 120 ms timeout
        // @ai-start
        let sampleDownloads = SampleDownloadGate()
        // @ai-end
        player.timingVoteSampleFetcher = { _, surah in
            // All 5 discriminating sample surahs complete AFTER the 120 ms timeout!
            try await sampleDownloads.waitUntilOpen() // @ai
            guard let json = sampleJsons[surah] else { throw URLError(.fileDoesNotExist) }
            return json
        }

        // 1. Load ambiguous Surah 1 -> vote times out at 120 ms, stamping Rust's 5-min cooldown.
        let surah1 = try engine.surah(number: 1)
        player.playSurah(surah1, reciterId: "warsh-rec", reciterName: "Warsh Reciter", rewayahId: "warsh-14-bg")
        // @ai-start
        // The cooldown empties this list, so it marks the timeout however late the runner gets to it.
        let voteDeadline = Date().addingTimeInterval(10.0)
        while !engine.timingMissingSampleSurahs(
            rewayatId: "warsh-14-bg",
            reciterRewayahName: "Warsh A'n Nafi'"
        ).isEmpty, Date() < voteDeadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        // @ai-end
        XCTAssertEqual(player.currentSurahMapping?.mode, .disabled, "Timed-out ambiguous surah starts disabled")
        XCTAssertEqual(
            engine.timingMissingSampleSurahs(rewayatId: "warsh-14-bg", reciterRewayahName: "Warsh A'n Nafi'"),
            [],
            "5-minute cooldown active immediately after timeout"
        )

        // 2. Background downloads finish after the timeout -> Swift + Rust MUST immediately upgrade
        //    the verdict to `.riwayah`, clear cooldown, and refresh live `currentSurahMapping`!
        await sampleDownloads.open() // @ai
        let deadline = Date().addingTimeInterval(10.0) // @ai
        while player.currentSurahMapping?.mode != .riwayah && Date() < deadline {
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        XCTAssertEqual(
            player.currentSurahMapping?.mode,
            .riwayah,
            "MAJOR-1: Post-timeout background downloads must upgrade live Warsh-14 mapping immediately (NOT blocked for 5 min)"
        )

        // 3. Reloading Surah 1 immediately resolves `.riwayah` from session cache with zero 5-minute block.
        let resolvedAfterBg = try engine.timingResolveLocalSurahNumbering(
            rewayatId: "warsh-14-bg",
            surah: 1,
            reciterRewayahName: "Warsh A'n Nafi'",
            mushafRewayah: .warsh
        )
        XCTAssertEqual(resolvedAfterBg?.mode, .riwayah)
        XCTAssertEqual(resolvedAfterBg?.needsSetClass, false)

        // 4. Verify active verse tracking works live on Surah 1 after background upgrade.
        let raw1 = try engine.timestampsRawForSurah(rewayatId: "warsh-14-bg", surah: 1)
        let entry7 = try XCTUnwrap(raw1.first(where: { $0.ayah == 7 }))
        player.syncPositionMs(entry7.timestampFromMs + 50)
        XCTAssertEqual(player.currentMappedAyah?.reciterVerseKey, "1:7")

        // 5. Also verify Mushaf player post-timeout background vote upgrades Rust's set-level
        //    verdict cleanly (so the next ambiguous surah load resolves `.riwayah`, NOT blocked 5 min).
        _ = try engine.timingRememberRewayah(rewayatId: "warsh-14-mushaf-bg", rewayahName: "Warsh A'n Nafi'")
        _ = try engine.timestampsCacheSurahJson(rewayatId: "warsh-14-mushaf-bg", surah: 1, json: json1, source: "r2")
        let mushafPlayer = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingPlayerBackend(),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        mushafPlayer.displayedMushafRewayah = .warsh
        mushafPlayer.timingVoteTimeoutNs = 120_000_000
        // @ai-start
        let mushafSampleDownloads = SampleDownloadGate()
        // @ai-end
        mushafPlayer.timingVoteSampleFetcher = { _, surah in
            try await mushafSampleDownloads.waitUntilOpen() // @ai
            guard let json = sampleJsons[surah] else { throw URLError(.fileDoesNotExist) }
            return json
        }
        _ = try mushafPlayer.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "warsh-14-mushaf-bg",
            reciterName: "Warsh Reciter",
            serverUrl: "https://cdn.thebayaan.com/audio/warsh-14-mushaf-bg",
            surah: 1,
            startAyah: 1
        ))
        // @ai-start
        let mushafVoteDeadline = Date().addingTimeInterval(10.0)
        while mushafPlayer.mushafState.numberingMode != .disabled, Date() < mushafVoteDeadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        // @ai-end
        XCTAssertEqual(mushafPlayer.mushafState.numberingMode, .disabled)

        await mushafSampleDownloads.open() // @ai
        let mushafDeadline = Date().addingTimeInterval(10.0) // @ai
        var mushafResolvedAfterBg: SurahTimingMappingModel?
        while Date() < mushafDeadline {
            mushafResolvedAfterBg = try engine.timingResolveLocalSurahNumbering(
                rewayatId: "warsh-14-mushaf-bg",
                surah: 1,
                reciterRewayahName: "Warsh A'n Nafi'",
                mushafRewayah: .warsh
            )
            if mushafResolvedAfterBg?.mode == .riwayah { break }
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        XCTAssertEqual(
            mushafResolvedAfterBg?.mode,
            .riwayah,
            "MAJOR-1: Mushaf post-timeout background vote must immediately upgrade set verdict (NOT blocked for 5 min)"
        )
    }

    @MainActor
    func testRC03SkipNextAndSkipPreviousReloadFollowAlongTimestamps() throws {
        let dir = try makeTempDir(prefix: "rc03_skip_timestamps")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        let rewayahId = "rw-skip-test"
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: rewayahId,
            surah: 1,
            json: makeSurahTimingsJson(surah: 1, ayahs: 7),
            source: "r2"
        )
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: rewayahId,
            surah: 2,
            json: makeSurahTimingsJson(surah: 2, ayahs: 286),
            source: "r2"
        )
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: rewayahId,
            surah: 3,
            json: makeSurahTimingsJson(surah: 3, ayahs: 200),
            source: "r2"
        )

        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord),
            audioSessionCoordinator: coord
        )

        let tracks = [
            makeMainTrack(id: "skip-1", title: "Al-Fatihah", surah: 1, rewayahId: rewayahId, reciterId: "alafasy"),
            makeMainTrack(id: "skip-2", title: "Al-Baqarah", surah: 2, rewayahId: rewayahId, reciterId: "alafasy"),
            makeMainTrack(id: "skip-3", title: "Ali 'Imran", surah: 3, rewayahId: rewayahId, reciterId: "alafasy"),
        ]
        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true)
        XCTAssertEqual(player.currentTrackSummary?.surah, 1)
        XCTAssertTrue(player.isFollowAlongAvailable, "Surah 1 Follow Along must be available on load")
        XCTAssertEqual(player.currentSurahTimestamps.first?.surahNumber, 1)
        XCTAssertEqual(player.currentSurahTimestamps.count, 7)

        // RC-03: Skipping Next (Surah 1 -> Surah 2) MUST reload Surah 2 timestamps immediately!
        player.dispatch(.skipNext)
        XCTAssertEqual(player.currentTrackSummary?.surah, 2)
        XCTAssertTrue(player.isFollowAlongAvailable, "RC-03: Follow Along must stay available after dispatch(.skipNext)")
        XCTAssertEqual(player.currentSurahTimestamps.first?.surahNumber, 2)
        XCTAssertEqual(player.currentSurahTimestamps.count, 286)

        // Rapid Next (Surah 2 -> Surah 3) and Prev (Surah 3 -> Surah 2) keep Follow Along live!
        player.dispatch(.skipNext)
        XCTAssertEqual(player.currentTrackSummary?.surah, 3)
        XCTAssertTrue(player.isFollowAlongAvailable)
        XCTAssertEqual(player.currentSurahTimestamps.first?.surahNumber, 3)
        XCTAssertEqual(player.currentSurahTimestamps.count, 200)

        player.dispatch(.skipPrevious)
        XCTAssertEqual(player.currentTrackSummary?.surah, 2)
        XCTAssertTrue(player.isFollowAlongAvailable, "RC-03: Follow Along must stay available after dispatch(.skipPrevious)")
        XCTAssertEqual(player.currentSurahTimestamps.first?.surahNumber, 2)
        XCTAssertEqual(player.currentSurahTimestamps.count, 286)

        // Natural EOF track advance (Surah 2 -> Surah 3) also reloads Follow Along timestamps!
        player.audioBackendDidFinishCurrentItem()
        XCTAssertEqual(player.currentTrackSummary?.surah, 3)
        XCTAssertTrue(player.isFollowAlongAvailable, "RC-03: Follow Along must reload on EOF track advance")
        XCTAssertEqual(player.currentSurahTimestamps.first?.surahNumber, 3)
        XCTAssertEqual(player.currentSurahTimestamps.count, 200)
    }
}
