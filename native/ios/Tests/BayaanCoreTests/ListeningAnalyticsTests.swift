// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest

@MainActor
private final class AnalyticsRecordingBackend: AudioExecutionBackend {
    var simulatedPositionMs: UInt64 = 0

    func execute(effect: AudioEffect) {}
    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { simulatedPositionMs }
}

final class ListeningAnalyticsTests: XCTestCase {
    private typealias Tracker = PlaybackAnalyticsTracker

    private let listen = PlaybackAnalyticsTracker.Listen(
        surahId: 2,
        reciterId: "rec",
        reciterName: "Reciter",
        rewayahId: "rw"
    )

    private var listenProperties: [String: AnalyticsPropertyValue] {
        ["surah_id": .int(2), "reciter_id": "rec", "reciter_name": "Reciter"]
    }

    private func with(_ extra: [String: AnalyticsPropertyValue]) -> [String: AnalyticsPropertyValue] {
        listenProperties.merging(extra) { $1 }
    }

    private func check(
        _ event: BayaanAnalyticsEvent?,
        _ name: String,
        _ properties: [String: AnalyticsPropertyValue],
        line: UInt = #line
    ) {
        XCTAssertEqual(event?.name, name, line: line)
        XCTAssertEqual(event?.properties, properties, line: line)
    }

    // MARK: - Names and property types (`services/analytics/events.ts`)

    func testListeningEventsMatchReactNative() {
        check(
            .playbackStarted(listen, isAutoplay: false, positionMs: 5),
            "playback_started",
            with(["rewayah_id": "rw", "source": "queue", "position_ms": .int(5)])
        )
        check(
            .playbackPaused(listen, positionMs: 9, listenedMs: 4),
            "playback_paused",
            with(["position_ms": .int(9), "listened_ms": .int(4)])
        )
        check(.playbackResumed(listen, positionMs: 9), "playback_resumed", with(["position_ms": .int(9)]))
        check(
            .playbackCompleted(listen, durationMs: 3_000, listenedMs: 2_000),
            "playback_completed",
            with(["duration_ms": .int(3_000), "listened_ms": .int(2_000), "completion_pct": .int(67)])
        )
        check(
            .playbackSkipped(listen, positionMs: 9, listenedMs: 4, direction: .prev),
            "playback_skipped",
            with(["position_ms": .int(9), "listened_ms": .int(4), "direction": "prev"])
        )
        check(
            .playbackSeeked(surahId: 2, fromMs: 1, toMs: 8),
            "playback_seeked",
            ["surah_id": .int(2), "from_ms": .int(1), "to_ms": .int(8)]
        )
        check(.meaningfulListen(listen), "meaningful_listen", with(["rewayah_id": "rw"]))
        check(.rateChanged(from: 1, to: 1.25), "rate_changed", ["old_rate": .double(1), "new_rate": .double(1.25)])
    }

    func testMushafAndFeatureEventsMatchReactNative() {
        check(
            .mushafPageOpened(pageNumber: 3, surahId: 2, juzNumber: 1),
            "mushaf_page_opened",
            ["page_number": .int(3), "surah_id": .int(2), "juz_number": .int(1)]
        )
        check(
            .mushafPageRead(pageNumber: 3, durationMs: 15_000, surahId: 2),
            "mushaf_page_read",
            ["page_number": .int(3), "duration_ms": .int(15_000), "surah_id": .int(2)]
        )
        check(
            .mushafSessionEnded(pagesOpened: 2, pagesRead: 1, totalDurationMs: 20_000),
            "mushaf_session_ended",
            ["pages_opened": .int(2), "pages_read": .int(1), "total_duration_ms": .int(20_000)]
        )
        check(
            .reciterSelected(reciterId: "rec", reciterName: "Reciter"),
            "reciter_selected",
            ["reciter_id": "rec", "reciter_name": "Reciter"]
        )
        check(
            .downloadStarted(surahId: 2, reciterId: "rec"),
            "download_started",
            ["surah_id": .int(2), "reciter_id": "rec"]
        )
        check(
            .downloadCompleted(surahId: 2, reciterId: "rec", fileSizeBytes: 10),
            "download_completed",
            ["surah_id": .int(2), "reciter_id": "rec", "file_size_bytes": .int(10)]
        )
        check(
            .ambientToggled(soundType: "rain", enabled: false),
            "ambient_toggled",
            ["sound_type": "rain", "enabled": .bool(false)]
        )
        check(
            .ambientToggled(soundType: nil, enabled: true),
            "ambient_toggled",
            ["sound_type": "unknown", "enabled": .bool(true)]
        )
        check(
            .favoriteToggled(surahId: 2, reciterId: nil, added: false),
            "favorite_toggled",
            ["surah_id": .int(2), "reciter_id": "", "action": "remove"]
        )
        check(
            .playlistModified(.addTrack, trackCount: 4),
            "playlist_modified",
            ["action": "add_track", "track_count": .int(4)]
        )
        check(
            .searchPerformed(query: "rahman", resultsCount: 3),
            "search_performed",
            ["query": "rahman", "results_count": .int(3)]
        )
        check(
            .translationViewed(translationId: "saheeh"),
            "translation_viewed",
            ["translation_id": "saheeh", "language": "English"]
        )
        check(
            .translationViewed(translationId: "fr.hamidullah"),
            "translation_viewed",
            ["translation_id": "fr.hamidullah", "language": "fr"]
        )
    }

    func testSharedLinksAreReadAsReactNativeReadsThem() {
        let base = "https://app.example"
        let cases: [(String, String, Int?)] = [
            ("/quran/2/255?theme=light", "verse", 2),
            ("/quran/18", "surah", 18),
            ("/mushaf/604", "mushaf", nil),
            ("/adhkar/morning/3", "adhkar", nil),
            ("/reciter/abc-1", "reciter", nil),
            ("/reciter/abc-1/36?rewayah=r&t=4", "reciter", 36),
        ]
        for (path, type, surah) in cases {
            var expected: [String: AnalyticsPropertyValue] = ["content_type": .string(type)]
            expected["surah_id"] = surah.map(AnalyticsPropertyValue.int)
            check(.shareCreated(url: base + path), "share_created", expected)
        }
    }

    func testRecitationEventsMatchReactNative() {
        check(
            .recitationTrackingError(stage: .modelLoad, errorMessage: "x"),
            "recitation_tracking_error",
            ["stage": "model_load", "error_message": "x"]
        )
        check(
            .recitationModelDownloaded(succeeded: true, durationMs: 7, errorMessage: nil),
            "recitation_model_downloaded",
            ["outcome": "completed", "duration_ms": .int(7), "error_message": .null]
        )

        var take = RecitationTakeAnalytics(hintSurahId: nil, nowMs: 1_000)
        check(
            take.startedEvent(modelLoaded: true),
            "recitation_tracking_started",
            ["hint_surah_id": .null, "model_loaded": .bool(true)]
        )
        check(
            take.locked(surahId: 2, ayah: 5, nowMs: 1_800),
            "recitation_tracking_locked",
            ["time_to_lock_ms": .int(800), "surah_id": .int(2), "ayah": .int(5), "page_hint_matched": .bool(false)]
        )
        XCTAssertNil(take.locked(surahId: 3, ayah: 1, nowMs: 2_000), "Only the first lock")
        var stats = RecitationFeedStats()
        stats.fed(byteCount: 32_000, elapsedMs: 100.4)
        stats.fed(byteCount: 32_000, elapsedMs: 300.6)
        check(
            take.stopped(reason: HifzStopReason.mushafClosed.rawValue, ayatRecited: 3, stats: stats, loadMs: 40, nowMs: 6_000),
            "recitation_tracking_stopped",
            [
                "duration_ms": .int(5_000),
                "locked": .bool(true),
                "ayat_recited": .int(3),
                "stop_reason": "mushaf_closed",
                "rtf": .double(0.201),
                "max_feed_ms": .int(301),
                "load_ms": .int(40),
            ]
        )

        var run = RecitationIdentifyAnalytics(nowMs: 100)
        check(.recitationIdentifyStarted(modelLoaded: false), "recitation_identify_started", ["model_loaded": .bool(false)])
        run.matched(nowMs: 400)
        run.matched(nowMs: 900)
        check(
            run.ended(reason: .user, surahId: 36, nowMs: 1_100),
            "recitation_identify_ended",
            ["outcome": "found", "time_to_match_ms": .int(300), "surah_id": .int(36), "listened_ms": .int(1_000)]
        )
        let unmatched = RecitationIdentifyAnalytics(nowMs: 0)
        for (reason, outcome) in [
            (HifzStopReason.notFound, "not_found"),
            (.micSilent, "error"),
            (.interruption, "error"),
            (.superseded, "cancelled"),
        ] {
            check(
                unmatched.ended(reason: reason, surahId: nil, nowMs: 5),
                "recitation_identify_ended",
                ["outcome": .string(outcome), "time_to_match_ms": .null, "surah_id": .null, "listened_ms": .int(5)]
            )
        }
    }

    func testRecitationErrorTextCarriesNoPaths() {
        let message = "Could not open /var/mobile/Containers/Data/A1/Documents/model.onnx from https://x.example/y?k=1"
        XCTAssertEqual(RecitationAnalytics.errorText(message), "Could not open <path> from <url>")
        XCTAssertEqual(RecitationAnalytics.errorText("Download failed with HTTP 404."), "Download failed with HTTP 404.")
    }

    func testMushafStayCountsPagesAsReactNativeDoes() {
        let first = MushafReadingAnalytics.Page(number: 1, surahId: 1, juzNumber: 1)
        var stay = MushafReadingAnalytics(page: first, nowMs: 0)
        XCTAssertEqual(stay.openedEvent.properties["page_number"], .int(1))
        XCTAssertNil(stay.show(first, nowMs: 10))
        check(
            stay.show(.init(number: 2, surahId: 2, juzNumber: 1), nowMs: 100),
            "mushaf_page_opened",
            ["page_number": .int(2), "surah_id": .int(2), "juz_number": .int(1)]
        )
        check(
            stay.pageRead(nowMs: 15_100),
            "mushaf_page_read",
            ["page_number": .int(2), "duration_ms": .int(15_000), "surah_id": .int(2)]
        )
        // RN starts its count at 1 and adds the first page as well.
        check(
            stay.ended(nowMs: 20_000),
            "mushaf_session_ended",
            ["pages_opened": .int(3), "pages_read": .int(1), "total_duration_ms": .int(20_000)]
        )
    }

    // MARK: - Playback tracker (`ListenSession.ts`, `MeaningfulListenTracker.ts`)

    private func track(_ id: String) -> PlaybackAnalyticsTracker.Track {
        .init(id: id, listen: listen)
    }

    private func started(_ tracker: inout PlaybackAnalyticsTracker, id: String = "a", durationMs: Int = 100_000) {
        tracker.loaded(trackId: id, durationMs: durationMs)
        _ = tracker.update(track: track(id), phase: .playing, positionMs: 0, nowMs: 0)
    }

    func testSessionStartsOnlyOnceTheLoadedFileReportsItsLength() {
        var tracker = Tracker()
        XCTAssertEqual(tracker.update(track: track("a"), phase: .waiting, positionMs: 0, nowMs: 0), [])
        XCTAssertEqual(tracker.update(track: track("a"), phase: .playing, positionMs: 0, nowMs: 10), [])
        tracker.loaded(trackId: "a", durationMs: 100_000)
        XCTAssertEqual(
            tracker.update(track: track("a"), phase: .playing, positionMs: 120, nowMs: 20),
            [.playbackStarted(listen, isAutoplay: false, positionMs: 120)]
        )
        XCTAssertEqual(tracker.update(track: track("a"), phase: .playing, positionMs: 170, nowMs: 70), [])
    }

    func testPauseResumeAndStall() {
        var tracker = Tracker()
        started(&tracker)
        XCTAssertEqual(
            tracker.update(track: track("a"), phase: .paused, positionMs: 4_000, nowMs: 4_000),
            [.playbackPaused(listen, positionMs: 4_000, listenedMs: 4_000)]
        )
        XCTAssertEqual(tracker.update(track: track("a"), phase: .paused, positionMs: 4_000, nowMs: 5_000), [])
        XCTAssertEqual(
            tracker.update(track: track("a"), phase: .playing, positionMs: 4_000, nowMs: 9_000),
            [.playbackResumed(listen, positionMs: 4_000)]
        )
        // A stall is neither a pause nor listened time, and a pause during it sends nothing.
        XCTAssertEqual(tracker.update(track: track("a"), phase: .waiting, positionMs: 5_000, nowMs: 10_000), [])
        XCTAssertEqual(tracker.update(track: track("a"), phase: .paused, positionMs: 5_000, nowMs: 12_000), [])
        XCTAssertEqual(tracker.update(track: track("a"), phase: .playing, positionMs: 5_000, nowMs: 13_000), [])
        XCTAssertEqual(
            tracker.update(track: track("a"), phase: .paused, positionMs: 7_000, nowMs: 15_000),
            [.playbackPaused(listen, positionMs: 7_000, listenedMs: 2_000)]
        )
    }

    func testStopAtTheTrackEndIsNotAPause() {
        var tracker = Tracker()
        started(&tracker)
        XCTAssertEqual(tracker.update(track: track("a"), phase: .paused, positionMs: 98_001, nowMs: 1), [])
        var finished = Tracker()
        started(&finished)
        XCTAssertEqual(finished.update(track: track("a"), phase: .ended, positionMs: 0, nowMs: 1), [])
    }

    func testMeaningfulListenIsTenPercentOrThirtySecondsOnce() {
        for (durationMs, thresholdMs) in [(100_000, 10_000), (600_000, 30_000)] {
            var tracker = Tracker()
            started(&tracker, durationMs: durationMs)
            XCTAssertEqual(tracker.update(track: track("a"), phase: .playing, positionMs: thresholdMs - 1, nowMs: 1), [])
            XCTAssertEqual(
                tracker.update(track: track("a"), phase: .playing, positionMs: thresholdMs, nowMs: 2),
                [.meaningfulListen(listen)]
            )
            XCTAssertEqual(tracker.update(track: track("a"), phase: .playing, positionMs: thresholdMs + 1, nowMs: 3), [])
        }
    }

    func testCompletionThenRepeatIsAutoplay() {
        var tracker = Tracker()
        started(&tracker)
        XCTAssertEqual(
            tracker.completed(nowMs: 99_600),
            [.playbackCompleted(listen, durationMs: 100_000, listenedMs: 99_600)]
        )
        XCTAssertEqual(tracker.completed(nowMs: 99_700), [], "A session ends once")
        XCTAssertEqual(tracker.update(track: track("a"), phase: .waiting, positionMs: 0, nowMs: 99_800), [])
        XCTAssertEqual(
            tracker.update(track: track("a"), phase: .playing, positionMs: 0, nowMs: 99_900),
            [.playbackStarted(listen, isAutoplay: true, positionMs: 0)]
        )
    }

    func testNextStartIsTheListenersWhenNothingPlaysOn() {
        var tracker = Tracker()
        started(&tracker)
        _ = tracker.completed(nowMs: 1)
        _ = tracker.update(track: track("a"), phase: .ended, positionMs: 0, nowMs: 2)
        XCTAssertEqual(
            tracker.update(track: track("a"), phase: .playing, positionMs: 0, nowMs: 3),
            [.playbackStarted(listen, isAutoplay: false, positionMs: 0)]
        )
    }

    func testSkipAndTrackChange() {
        var tracker = Tracker()
        started(&tracker)
        _ = tracker.update(track: track("a"), phase: .paused, positionMs: 3_000, nowMs: 3_000)
        _ = tracker.update(track: track("a"), phase: .playing, positionMs: 3_000, nowMs: 5_000)
        XCTAssertEqual(
            tracker.skipped(.next, positionMs: 4_000, nowMs: 6_000),
            [.playbackSkipped(listen, positionMs: 4_000, listenedMs: 4_000, direction: .next)]
        )
        XCTAssertEqual(tracker.skipped(.next, positionMs: 4_000, nowMs: 6_000), [])
        tracker.loaded(trackId: "b", durationMs: 50_000)
        XCTAssertEqual(
            tracker.update(track: track("b"), phase: .playing, positionMs: 0, nowMs: 7_000),
            [.playbackStarted(listen, isAutoplay: false, positionMs: 0)]
        )
        // Another track takes over: nothing for the old one.
        tracker.loaded(trackId: "c", durationMs: 50_000)
        XCTAssertEqual(
            tracker.update(track: track("c"), phase: .playing, positionMs: 0, nowMs: 8_000),
            [.playbackStarted(listen, isAutoplay: false, positionMs: 0)]
        )
    }

    func testAnotherSourcePausesAndTheReturnResumes() {
        var tracker = Tracker()
        started(&tracker)
        _ = tracker.update(track: track("a"), phase: .playing, positionMs: 2_000, nowMs: 2_000)
        XCTAssertEqual(
            tracker.otherSourceTookOver(nowMs: 2_500),
            [.playbackPaused(listen, positionMs: 2_000, listenedMs: 2_500)]
        )
        XCTAssertEqual(tracker.otherSourceTookOver(nowMs: 3_000), [])
        XCTAssertEqual(
            tracker.update(track: track("a"), phase: .playing, positionMs: 2_000, nowMs: 9_000),
            [.playbackResumed(listen, positionMs: 2_000)]
        )
    }

    func testUploadSendsNothing() {
        var tracker = Tracker()
        let upload = Tracker.Track(id: "upload-1", listen: nil)
        tracker.loaded(trackId: "upload-1", durationMs: 100_000)
        XCTAssertEqual(tracker.update(track: upload, phase: .playing, positionMs: 50_000, nowMs: 0), [])
        XCTAssertEqual(tracker.update(track: upload, phase: .paused, positionMs: 50_000, nowMs: 1), [])
        XCTAssertEqual(tracker.completed(nowMs: 2), [])
    }

    // MARK: - Consent and the player

    @MainActor
    private func makeAnalytics(
        engine: any BayaanCoreModels.BayaanEngineProtocol,
        consent: Bool
    ) -> BayaanAnalyticsPolicyCoordinator {
        let store = AppSettingsStore(engine: engine, initialSystemIsDark: false)
        store.analyticsConsent = consent
        let analytics = BayaanAnalyticsPolicyCoordinator(
            settingsStore: store,
            buildAnalyticsEnabled: true,
            initialLifecycleState: .background,
            postHogTransport: { _ in throw URLError(.notConnectedToInternet) }
        )
        analytics.syncConsentToSDK()
        return analytics
    }

    @MainActor
    func testNothingIsSentWithoutConsent() throws {
        let engine = try makeEngine()
        for consent in [false, true] {
            let analytics = makeAnalytics(engine: engine, consent: consent)
            BayaanAnalytics.coordinator = analytics
            BayaanAnalytics.track(.searchPerformed(query: "q", resultsCount: 1))
            BayaanAnalytics.track([.meaningfulListen(listen), .mushafPageRead(pageNumber: 1, durationMs: 2, surahId: 1)])
            let names = analytics.postHogClient.queuedEvents.map(\.event)
            XCTAssertEqual(names, consent ? ["search_performed", "meaningful_listen", "mushaf_page_read"] : [])
            if consent {
                XCTAssertEqual(analytics.postHogClient.queuedEvents.last?.properties["duration_ms"], .int(2))
            }
            BayaanAnalytics.coordinator = nil
        }
    }

    private func makeEngine() throws -> UniFfiBayaanEngine {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("listening_analytics_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        var config = BayaanFFI.defaultEngineConfig()
        config.userDbPath = dir.appendingPathComponent("user.db").path
        return try UniFfiBayaanEngine(config: config)
    }

    private func surahTrack(_ surah: UInt16) -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: "rec-rw-\(surah)",
            source: .main,
            title: "Surah \(surah)",
            subtitle: "Hafs",
            artist: "Reciter",
            url: "https://example.com/\(surah).mp3",
            durationMs: 600_000,
            surah: surah,
            ayah: 1,
            reciterId: "rec",
            rewayahId: "rw"
        )
    }

    /// Plays two surahs through the player as the backend reports them, and returns what was queued.
    @MainActor
    private func playTwoSurahs(consent: Bool) throws -> [BayaanPostHogClient.QueuedEvent] {
        let engine = try makeEngine()
        let analytics = makeAnalytics(engine: engine, consent: consent)
        BayaanAnalytics.coordinator = analytics
        defer { BayaanAnalytics.coordinator = nil }

        let suiteName = "com.bayaan.tests.listeningAnalytics.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let session = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = AnalyticsRecordingBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: session),
            audioSessionCoordinator: session,
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.listeningAnalytics"
        )
        var nowMs: Int64 = 1_000_000
        player.clockMsProvider = { nowMs }
        func tick(_ positionMs: UInt64, after elapsedMs: Int64 = 1_000) {
            nowMs += elapsedMs
            backend.simulatedPositionMs = positionMs
            player.audioBackendDidUpdatePosition(ms: positionMs, durationMs: 100_000)
        }

        player.loadQueue(source: .main, tracks: [surahTrack(2), surahTrack(3)], startIndex: 0, autoPlay: true)
        player.audioBackendDidBecomeReady(durationMs: 100_000)
        tick(500)
        tick(2_000)
        player.dispatch(.pause)
        nowMs += 5_000
        player.dispatch(.play)
        tick(3_000)
        player.dispatch(.seekTo(positionMs: 20_000))
        tick(20_000)
        player.setPlaybackRate(1.5)
        player.toggleLoveCurrentTrack()
        tick(99_800)
        player.audioBackendDidFinishCurrentItem()
        backend.simulatedPositionMs = 0
        player.audioBackendDidBecomeReady(durationMs: 100_000)
        tick(100)
        // The end of a queue that does not repeat: nothing is skipped.
        player.dispatch(.skipNext)
        player.dispatch(.skipPrevious)
        return analytics.postHogClient.queuedEvents
    }

    @MainActor
    func testPlayerSendsItsListeningEvents() throws {
        let events = try playTwoSurahs(consent: true)
        XCTAssertEqual(events.map(\.event), [
            "playback_started",
            "playback_paused",
            "playback_resumed",
            "playback_seeked",
            "meaningful_listen",
            "rate_changed",
            "favorite_toggled",
            "playback_completed",
            "playback_started",
            "playback_skipped",
        ])
        let started = events.filter { $0.event == "playback_started" }
        XCTAssertEqual(started.map { $0.properties["source"] }, ["queue", "autoplay"])
        XCTAssertEqual(started.map { $0.properties["surah_id"] }, [.int(2), .int(3)])
        let paused = try XCTUnwrap(events.first { $0.event == "playback_paused" })
        XCTAssertEqual(paused.properties["position_ms"], .int(2_000))
        XCTAssertEqual(paused.properties["listened_ms"], .int(2_000))
        let rate = try XCTUnwrap(events.first { $0.event == "rate_changed" })
        XCTAssertEqual(rate.properties["old_rate"], .double(1))
        XCTAssertEqual(rate.properties["new_rate"], .double(1.5))
        let seeked = try XCTUnwrap(events.first { $0.event == "playback_seeked" })
        XCTAssertEqual(seeked.properties["from_ms"], .int(3_000))
        XCTAssertEqual(seeked.properties["to_ms"], .int(20_000))
        let completed = try XCTUnwrap(events.first { $0.event == "playback_completed" })
        XCTAssertEqual(completed.properties["duration_ms"], .int(100_000))
        XCTAssertEqual(events.last?.properties["direction"], "prev")
    }

    @MainActor
    func testPlayerSendsNothingWithoutConsent() throws {
        XCTAssertEqual(try playTwoSurahs(consent: false), [])
    }

    /// A widget or shortcut can ask for a verse. RN counts only the listener's own seeks.
    @MainActor
    func testStartingAtAVerseIsNotASeekOfTheListener() throws {
        let engine = try makeEngine()
        let entries = (1...4).map { ayah in
            #"{"surah_number":112,"ayah_number":\#(ayah),"timestamp_from":\#(ayah * 4_000),"#
                + #""timestamp_to":\#(ayah * 4_000 + 4_000),"duration":4000}"#
        }
        _ = try engine.timestampsCacheSurahJson(rewayatId: "rw", surah: 112, json: "[\(entries.joined(separator: ","))]")
        let analytics = makeAnalytics(engine: engine, consent: true)
        BayaanAnalytics.coordinator = analytics
        defer { BayaanAnalytics.coordinator = nil }
        let session = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: AnalyticsRecordingBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: session),
            audioSessionCoordinator: session
        )
        func seeks() -> [BayaanPostHogClient.QueuedEvent] {
            analytics.postHogClient.queuedEvents.filter { $0.event == "playback_seeked" }
        }

        player.playSurah(
            try XCTUnwrap(engine.surah(number: 112)),
            reciterId: "rec",
            reciterName: "Reciter",
            rewayahId: "rw",
            audioBaseUrl: "https://example.com",
            seekToAyah: 3
        )
        XCTAssertEqual(player.livePositionMs, 12_000)
        XCTAssertTrue(seeks().isEmpty)

        player.seekToAyah(2)
        XCTAssertEqual(seeks().map { $0.properties["to_ms"] }, [.int(8_000)])
    }
}
