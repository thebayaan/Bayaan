// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class ListeningRootRecordingBackend: AudioExecutionBackend {
    var recordedEffects: [BayaanCoreModels.AudioEffect] = []

    func execute(effect: BayaanCoreModels.AudioEffect) {
        recordedEffects.append(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 { 0 }
}

final class ListeningRootTests: XCTestCase {
    private func track(
        id: String,
        source: BayaanCoreModels.AudioSourceKind,
        surah: UInt16? = nil
    ) -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: id,
            source: source,
            title: "Title",
            subtitle: "Subtitle",
            artist: "Artist",
            url: "https://example.com/\(surah ?? 0).mp3",
            durationMs: 90_000,
            surah: surah
        )
    }

    // MARK: - Mini player while a dhikr has the audio

    /// The root view shows the mini player while `mainPlayerTrack` is set, and activates Main before
    /// it opens the full player, which otherwise goes to the dhikr.
    @MainActor
    func testMiniPlayerStaysDuringADhikrAndOpensTheSurah() throws {
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = ListeningRootRecordingBackend()
        let player = BayaanAudioPlayer(
            engine: try UniFfiBayaanEngine.inMemory(),
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
            audioSessionCoordinator: coordinator
        )
        let surah = track(id: "root-main", source: .main, surah: 2)
        player.loadQueue(source: .main, tracks: [surah], autoPlay: true)
        _ = try player.startAdhkarSession(
            categoryId: "morning-adhkar",
            categoryTitle: "Morning Adhkar",
            items: [AdhkarItemSpecModel(track: track(id: "adhkar:1", source: .adhkar), repeatCount: 1)]
        )
        XCTAssertEqual(player.activeChannel, .adhkar)
        XCTAssertEqual(player.mainPlayerTrack?.id, surah.id)

        backend.recordedEffects.removeAll()
        player.activateMainPlayer()
        XCTAssertEqual(player.activeChannel, .main)
        XCTAssertEqual(player.currentTrackSummary?.id, surah.id)
        XCTAssertFalse(player.isActivelyPlaying, "Opening the player does not start the surah")
        XCTAssertFalse(backend.recordedEffects.contains { effect in
            if case .loadAndPlay = effect { return true }
            return false
        })
    }

    // MARK: - Opening the reader

    func testASavedVerseKeepsItsAnchorAndRewayah() {
        let verse = BayaanCoreModels.VerseKey(surah: 2, ayah: 1)
        let target = RootLinks.readerTarget(
            verse,
            page: 2,
            readingMode: .classicPage,
            savedRewayah: .warsh,
            savedAnchor: "2:1:2"
        )
        XCTAssertEqual(target.verseKey, verse)
        XCTAssertEqual(target.anchor, "2:1:2")
        XCTAssertEqual(target.rewayahHint, .warsh)
        XCTAssertNil(target.focusWord, "A focus word is a deep link's, not a saved row's")
        XCTAssertNil(target.surahId)
    }

    func testASearchHitHandsOnItsMatchedWords() {
        let verse = BayaanCoreModels.VerseKey(surah: 2, ayah: 255)
        let target = RootLinks.readerTarget(verse, page: 42, readingMode: .classicPage, flashWords: [2, 3])
        XCTAssertEqual(target.verseKey, verse)
        XCTAssertEqual(target.flashWords, [2, 3])
        XCTAssertNil(target.surahId)
    }

    func testRepeatInThePlayerAsksTheReaderForItsOptions() {
        let verse = BayaanCoreModels.VerseKey(surah: 106, ayah: 4)
        let options = MushafPlayerOptionsRequest(reciterId: "rec", rewayahId: "rw", unitKey: "106:5")
        let target = RootLinks.readerTarget(verse, page: 602, readingMode: .classicPage, playerOptions: options)
        XCTAssertEqual(target.verseKey, verse)
        XCTAssertEqual(target.playerOptions, options)
    }

    func testASurahOpenedByNameIsNamedToTheReader() {
        let start = BayaanCoreModels.VerseKey(surah: 113, ayah: 1)
        let paged = RootLinks.readerTarget(start, page: 604, readingMode: .classicPage, asSurahStart: true)
        XCTAssertNil(paged.verseKey, "Nothing flashes")
        XCTAssertEqual(paged.surahId, 113)

        let listed = RootLinks.readerTarget(start, page: 604, readingMode: .verseByVerse, asSurahStart: true)
        XCTAssertEqual(listed.verseKey, start, "The verse list scrolls to the surah")
        XCTAssertEqual(listed.surahId, 113)
    }

    // MARK: - Recitation links

    func testALinkForAnUnknownReciterIsIgnored() {
        func isIgnored(_ slug: String, surah: Int?) -> Bool {
            RootLinks.isUnknownRecitation(
                .reciter(slug: slug, surah: surah),
                hasReciter: { $0 == "known" }
            )
        }
        XCTAssertTrue(isIgnored("removed", surah: 2))
        XCTAssertFalse(isIgnored("known", surah: 2))
        XCTAssertFalse(isIgnored(" known ", surah: 2))
        XCTAssertFalse(isIgnored("removed", surah: nil), "A profile link still opens its page")
        XCTAssertFalse(isIgnored("browse", surah: 2))
    }

    // MARK: - Go to Reciter

    func testGoToReciterStaysInTheTabOnShow() {
        func place(
            shown: String? = nil,
            isHomeTab: Bool = false,
            homeHasRoute: Bool = false,
            isPageOnShow: Bool = true
        ) -> RootReciterPlacement {
            RootReciterPlacement.resolve(
                "reciter",
                shownReciterId: shown,
                isHomeTab: isHomeTab,
                homeHasRoute: homeHasRoute,
                isPageOnShow: isPageOnShow
            )
        }
        XCTAssertEqual(place(), .tabStack)
        XCTAssertEqual(place(shown: "another"), .tabStack)
        XCTAssertEqual(place(shown: "reciter", isPageOnShow: false), .alreadyShown)
        XCTAssertEqual(place(isPageOnShow: false), .sheet, "A pushed playlist stays open underneath")
        XCTAssertEqual(place(isHomeTab: true, isPageOnShow: false), .homeRoute)
        XCTAssertEqual(place(isHomeTab: true, homeHasRoute: true), .aboveHomeRoute)
        XCTAssertEqual(place(isHomeTab: true, homeHasRoute: true, isPageOnShow: false), .sheet)
        XCTAssertEqual(place(shown: "reciter", isHomeTab: true, homeHasRoute: true), .alreadyShown)
    }

    // MARK: - Share card opened outside the verse sheet

    private func openListeningRootData() throws -> UniFfiBayaanEngine {
        let dataDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_listening_root_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempDir) }
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)
        return engine
    }

    @MainActor
    func testShareCardOfAHafsVerseHoldsTheRewayahsVerses() throws {
        let engine = try openListeningRootData()
        let verseKey = BayaanCoreModels.VerseKey(surah: 1, ayah: 7)
        func card(_ rewayah: BayaanCoreModels.RewayahId) -> StudioShareCardInput {
            BayaanRootView.verseShareCardInput(
                engine: engine,
                verseKey: verseKey,
                rewayah: rewayah,
                script: .madani1421,
                language: .en,
                translationIds: []
            )
        }

        // Warsh reads Hafs 1:7 as two verses, 1:6 and 1:7.
        let warsh = card(.warsh)
        XCTAssertEqual(warsh.verses.map(\.verseKey), ["1:6", "1:7"])
        XCTAssertEqual(
            warsh.verses.map(\.text).joined(separator: " "),
            try engine.verseShareText(rewayah: .warsh, verseKey: verseKey)
        )
        XCTAssertEqual(warsh.anchorKey, "1:7:1")
        XCTAssertEqual(warsh.linkSurah, 1)
        XCTAssertEqual(warsh.linkAyah, 7)
        XCTAssertTrue(warsh.verseRefText.hasSuffix(" 1:6-7"), warsh.verseRefText)
        XCTAssertTrue(warsh.linkRefText.hasSuffix(" 1:6"), warsh.linkRefText)

        let hafs = card(.hafs)
        XCTAssertEqual(hafs.verses.map(\.verseKey), ["1:7"])
        XCTAssertEqual(hafs.anchorKey, "1:7")
        XCTAssertTrue(hafs.verseRefText.hasSuffix(" 1:7"), hafs.verseRefText)
    }

    // MARK: - Swipe up on the mini player

    func testPlayerFollowsTheFingerOnASwipeUp() {
        func progress(_ translationY: CGFloat) -> CGFloat {
            BayaanRootView.miniPlayerSwipeProgress(translationY: translationY, openDistance: 800)
        }
        XCTAssertEqual(progress(0), 0)
        XCTAssertEqual(progress(-200), 0.25, accuracy: 0.0001)
        XCTAssertEqual(progress(-900), 1)
        XCTAssertEqual(progress(50), 0, "Back below where it started")
    }

    func testSwipeSettlesByItsProjectedVelocity() {
        func opens(_ translationY: CGFloat, _ velocityY: CGFloat) -> Bool {
            BayaanRootView.miniPlayerSwipeOpens(
                translationY: translationY,
                velocityY: velocityY,
                openDistance: 800
            )
        }
        XCTAssertTrue(opens(-500, 0))
        XCTAssertFalse(opens(-300, 0))
        XCTAssertTrue(opens(-100, -1_600), "A flick opens it early")
        XCTAssertFalse(opens(-500, 800), "Thrown back down")
        XCTAssertFalse(opens(0, 0), "A swipe the system cancels closes it")
    }

    // MARK: - Analytics

    func testSurahDownloadEventsCarryRNProperties() {
        func spec(_ kind: BayaanCoreModels.DownloadAssetKind) -> BayaanCoreModels.DownloadSpecModel {
            BayaanCoreModels.DownloadSpecModel(
                taskId: "surah:reciter-1:002",
                kind: kind,
                url: "https://example.com/002.mp3",
                partPath: "/tmp/002.part",
                finalPath: "/tmp/002.mp3",
                relativePath: "002.mp3",
                expectedBytes: nil,
                expectedSha256: nil,
                allowCellular: true,
                metadataJson: #"{"reciter_id":"reciter-1","rewayat_id":null,"surah":2}"#
            )
        }
        XCTAssertEqual(BayaanRootView.surahDownload(spec(.surahAudio))?.surahId, 2)
        XCTAssertEqual(BayaanRootView.surahDownload(spec(.surahAudio))?.reciterId, "reciter-1")
        XCTAssertNil(BayaanRootView.surahDownload(spec(.translation)))
    }

    @MainActor
    func testWidgetEventKeepsItsNumbersAndItsOwnDay() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let store = AppSettingsStore(engine: engine, initialSystemIsDark: false)
        store.analyticsConsent = true
        let analytics = BayaanAnalyticsPolicyCoordinator(
            settingsStore: store,
            buildAnalyticsEnabled: true,
            initialLifecycleState: .background,
            postHogTransport: { _ in throw URLError(.notConnectedToInternet) }
        )
        analytics.syncConsentToSDK()

        let suiteName = "bayaan.tests.listening-root.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let container = FileManager.default.temporaryDirectory
            .appendingPathComponent(suiteName, isDirectory: true)
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: container)
        }
        let bridge = BayaanWidgetSyncBridge(
            engine: engine,
            appGroupSuiteName: suiteName,
            overrideContainerURL: container
        )
        bridge.sendPendingEvents(to: analytics)

        let name = "adhkar_session_completed"
        let queued = #"[{"name":"adhkar_session_completed","props":{"count":7},"completedAtMs":1797426000000}]"#
        defaults.set(queued, forKey: BayaanWidgetAppGroup.pendingEventsKey)
        _ = bridge.drainPendingEvents()

        let sent = try XCTUnwrap(analytics.postHogClient.queuedEvents.first { $0.event == name })
        XCTAssertEqual(sent.properties["count"], .int(7))
        XCTAssertNil(sent.properties["source"], "RN adds nothing to the widget's properties")
        XCTAssertEqual(sent.timestampISO8601, "2026-12-16T13:00:00.000Z")
    }
}
