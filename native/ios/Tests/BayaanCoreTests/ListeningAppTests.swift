// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class AppLaneAudioBackend: LockScreenContextAwareAudioBackend {
    func execute(effect _: BayaanCoreModels.AudioEffect) {}

    func configureRemoteCommands(handler _: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 { 0 }

    func updateLockScreenContext(
        carMode _: Bool,
        adhkarTrackControls _: BayaanCoreModels.TrackControlsModel?,
        repeatMode _: BayaanCoreModels.RepeatMode
    ) {}
}

final class ListeningAppTests: XCTestCase {
    private var appURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp", isDirectory: true)
    }

    private var bundledDataURL: URL {
        appURL.appendingPathComponent("Resources/bayaan_data", isDirectory: true)
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_app_lane_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeBundledEngine() throws -> UniFfiBayaanEngine {
        let engine = try UniFfiBayaanEngine.openFast(
            bundledDataURL.path,
            userDbPath: try makeTempDir().appendingPathComponent("user.db").path
        )
        _ = try engine.hydrateBackground(cancel: nil)
        return engine
    }

    // MARK: - Background widget refresh in a new process

    @MainActor
    private func makePlayer(engine: UniFfiBayaanEngine, defaults: UserDefaults) -> BayaanAudioPlayer {
        BayaanAudioPlayer(
            engine: engine,
            backend: AppLaneAudioBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.appLane.mainSession"
        )
    }

    private func track(surah: UInt16, title: String) -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: "rec-1-rew-1-\(surah)",
            source: .main,
            title: title,
            subtitle: "Hafs",
            artist: "Reciter",
            artworkUrl: nil,
            url: "https://server16.mp3quran.net/reciter/00\(surah).mp3",
            durationMs: 120_000,
            surah: surah,
            ayah: nil,
            localPath: nil,
            reciterId: "rec-1",
            rewayahId: "rew-1"
        )
    }

    /// `BayaanAppMain` restores the session before a snapshot is written without a window.
    @MainActor
    func testSnapshotOfANewProcessKeepsThePausedTrackOnceTheSessionIsRestored() async throws {
        let suiteName = "com.bayaan.tests.appLane.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_app_lane_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }
        var config = BayaanFFI.defaultEngineConfig()
        config.userDbPath = tempDir.appendingPathComponent("user.db").path

        let oldPlayer = makePlayer(engine: try UniFfiBayaanEngine(config: config), defaults: defaults)
        oldPlayer.loadQueue(
            source: .main,
            tracks: [track(surah: 1, title: "Al-Fatihah"), track(surah: 2, title: "Al-Baqarah")],
            startIndex: 0,
            autoPlay: true
        )
        oldPlayer.dispatch(.seekTo(positionMs: 18_500))
        oldPlayer.dispatch(.pause)
        oldPlayer.flushListeningProgress(synchronous: true)

        let engine = try UniFfiBayaanEngine(config: config)
        let player = makePlayer(engine: engine, defaults: defaults)
        let bridge = BayaanWidgetSyncBridge(
            engine: engine,
            player: player,
            appGroupSuiteName: suiteName,
            overrideContainerURL: tempDir.appendingPathComponent("group", isDirectory: true)
        )
        XCTAssertTrue(player.restorePersistedSessionIfNeeded())

        let built = await bridge.syncSnapshotsAsync(changedKinds: nil, reloadAll: false)
        let snapshot = try XCTUnwrap(built)
        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(snapshot.snapshotJson.utf8)) as? [String: Any]
        )
        let nowPlaying = try XCTUnwrap(json["nowPlaying"] as? [String: Any])
        XCTAssertEqual(nowPlaying["isPlaying"] as? Bool, false)
        XCTAssertEqual((nowPlaying["track"] as? [String: Any])?["surahId"] as? Int, 1)
        let upNext = try XCTUnwrap(json["upNext"] as? [[String: Any]])
        XCTAssertEqual(upNext.first?["surahId"] as? Int, 2)
    }

    // MARK: - Start-up

    /// `BayaanAppMain` shows its error screen for this. An in-memory engine would show an empty library
    /// and let the launch sweep delete every uploaded recitation.
    func testAUserDatabaseThatCannotBeOpenedIsReportedAndNeverReplacedByAnEmptyOne() throws {
        let dir = try makeTempDir()
        let unopenable = dir.appendingPathComponent("user.db", isDirectory: true)
        try FileManager.default.createDirectory(at: unopenable, withIntermediateDirectories: true)
        XCTAssertThrowsError(try UniFfiBayaanEngine.openFast(dir.path, userDbPath: unopenable.path))
        XCTAssertThrowsError(try UniFfiBayaanEngine(userDbPath: unopenable.path))

        let source = try String(contentsOf: appURL.appendingPathComponent("BayaanAppMain.swift"), encoding: .utf8)
        XCTAssertFalse(source.contains("inMemory()"))
        XCTAssertFalse(source.contains("try? UniFfiBayaanEngine"))
    }

    /// A slot of the app's own would be a second builder of the card, which knows Hafs verses only.
    func testTheAppSharesAVerseWithTheCardOfTheRootView() throws {
        let source = try String(contentsOf: appURL.appendingPathComponent("BayaanAppMain.swift"), encoding: .utf8)
        XCTAssertFalse(source.contains("shareCardView"))
    }

    // MARK: - Data behind the study adapter (`RustAdapters.swift`, app target)

    /// The engine numbers the readings by word-by-word position, so the adapter must pass them on as they
    /// are. 8:6 and 13:37 are stored one Digital Khatt slot further on.
    func testReadingSlotsAreNumberedAsTheWordDataIncludingTheVersesWithAJoinedWord() throws {
        let engine = try makeBundledEngine()
        func words(_ surah: UInt16, _ ayah: UInt16) -> [BayaanCoreModels.WbwWord] {
            engine.wbwForVerse(verseKey: BayaanCoreModels.VerseKey(surah: surah, ayah: ayah), language: .en)
        }
        func slots(_ surah: UInt16, _ ayah: UInt16) throws -> [UInt16] {
            try engine.rawEngine
                .mushafVerseReadings(verseKey: BayaanFFI.VerseKey(surah: surah, ayah: ayah))
                .map(\.position)
        }
        // 8:6 وَهُمْ and 13:37 وَاقٖ, after the joined word.
        XCTAssertEqual(try slots(8, 6), [10])
        XCTAssertEqual(words(8, 6).count, 11)
        XCTAssertEqual(words(8, 6).first { $0.position == 10 }?.transliteration, "wahum")
        XCTAssertEqual(try slots(13, 37).last, 19)
        XCTAssertEqual(words(13, 37).last?.position, 19)
        // Before the joined word slot and word agree.
        XCTAssertEqual(try slots(13, 37).first, 2)
        XCTAssertEqual(words(13, 37).first { $0.position == 2 }?.transliteration, "anzalnāhu")
    }

    /// The study screens find these conformances with `as?`, so losing one compiles and shows nothing.
    func testTheStudyAdapterAnswersTheOptionalStudyProtocols() throws {
        let source = try String(contentsOf: appURL.appendingPathComponent("RustAdapters.swift"), encoding: .utf8)
        for name in ["VerseTextAllahNameSource", "ReadableWordReadingsSource"] {
            XCTAssertTrue(source.contains("extension LiveRustMushafStudyDataSource: \(name) {"), name)
        }
        XCTAssertTrue(source.contains("viaAr: s.viaAr"))
        XCTAssertTrue(source.contains("viaEn: s.viaEn"))
    }

    func testThemePassagesHaveAnArabicTitleUnderTheirFirstVerse() throws {
        struct Catalog: Decodable {
            let themes: [String: String]
        }
        let engine = try makeBundledEngine()
        let data = try Data(contentsOf: bundledDataURL.appendingPathComponent("data/quran-themes.ar.json"))
        let titles = try JSONDecoder().decode(Catalog.self, from: data).themes
        XCTAssertEqual(titles["1:1"], "دعاء بطلب الهداية علّمه الله لعباده")
        for (surah, ayah) in [(1, 1), (2, 1), (2, 255), (18, 60), (36, 12), (114, 6)] as [(UInt16, UInt16)] {
            let theme = try XCTUnwrap(
                engine.rawEngine.themesForVerse(verseKey: BayaanFFI.VerseKey(surah: surah, ayah: ayah)).first
            )
            XCTAssertFalse(titles["\(theme.surahNumber):\(theme.ayahFrom)", default: ""].isEmpty)
        }
    }

    /// `ayah-themes.db` has no theme for 36 verses; the staged `quran-themes.json` covers every one.
    func testEveryVerseBelongsToAThemePassageOfTheStagedData() throws {
        let engine = try makeBundledEngine()
        for surah in engine.surahs() {
            let passages = try engine.rawEngine.themesForSurah(surah: surah.id)
            for ayah in 1...surah.versesCount {
                XCTAssertTrue(
                    passages.contains { $0.ayahFrom <= ayah && ayah <= $0.ayahTo && !$0.theme.isEmpty },
                    "\(surah.id):\(ayah)"
                )
            }
        }
        let gardens = try XCTUnwrap(
            engine.rawEngine.themesForVerse(verseKey: BayaanFFI.VerseKey(surah: 55, ayah: 60)).first
        )
        XCTAssertEqual([gardens.ayahFrom, gardens.ayahTo], [56, 78])
    }

    /// The reader asks for a recording's rewayah by its catalogue id; its name leads to the taxonomy.
    func testEveryRecordingOfOneRewayahResolvesToTheTaxonomyByItsName() throws {
        let engine = try makeBundledEngine()
        let recordings = try engine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        ).flatMap(\.rewayat)
        XCTAssertFalse(recordings.isEmpty)
        for recording in recordings {
            XCTAssertNil(engine.rawEngine.resolveRewayahSlug(input: recording.id))
            guard let slug = engine.resolveRewayatTeacherStudent(rawName: recording.rawName)?.canonicalRewayahId else {
                // Only a recording of two narrators has no single rewayah.
                XCTAssertTrue(recording.rawName.contains(" and "), recording.rawName)
                continue
            }
            let entry = try XCTUnwrap(engine.rawEngine.resolveRewayahSlug(input: slug), recording.rawName)
            XCTAssertEqual(entry.bundledId == nil, recording.mushafRewayah == nil, recording.rawName)
        }
    }

    // MARK: - App resources

    func testLaunchScreenShowsTheLogoAndItsBackgroundInBothAppearances() throws {
        let info = try infoPlist()
        XCTAssertNil(info["UILaunchScreen"])
        let name = try XCTUnwrap(info["UILaunchStoryboardName"] as? String)
        let storyboard = try String(
            contentsOf: appURL.appendingPathComponent("\(name).storyboard"),
            encoding: .utf8
        )
        for (asset, list) in [
            ("SplashScreenLogo.imageset", "images"),
            ("SplashScreenBackground.colorset", "colors"),
        ] {
            XCTAssertTrue(storyboard.contains((asset as NSString).deletingPathExtension))
            let folder = appURL.appendingPathComponent("Assets.xcassets/\(asset)", isDirectory: true)
            let contents = try XCTUnwrap(
                JSONSerialization.jsonObject(
                    with: Data(contentsOf: folder.appendingPathComponent("Contents.json"))
                ) as? [String: Any]
            )
            let entries = try XCTUnwrap(contents[list] as? [[String: Any]])
            XCTAssertTrue(entries.contains { $0["appearances"] == nil })
            XCTAssertTrue(entries.contains { $0["appearances"] != nil })
            for case let file as String in entries.map({ $0["filename"] as Any }) {
                XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(file).path))
            }
        }
    }

    func testSaveImageOfASharedCardHasItsPhotoPermissionText() throws {
        let key = "NSPhotoLibraryAddUsageDescription"
        let base = try XCTUnwrap(try infoPlist()[key] as? String)
        XCTAssertFalse(base.isEmpty)
        for language in ["en", "ar"] {
            let data = try Data(contentsOf: appURL.appendingPathComponent("\(language).lproj/InfoPlist.strings"))
            let strings = try XCTUnwrap(
                PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String]
            )
            let text = try XCTUnwrap(strings[key])
            XCTAssertEqual(text == base, language == "en")
        }
    }

    /// `CatalogSyncConfiguration` and the analytics clients read these from the Info.plist, which only a
    /// build setting can fill.
    func testEveryCatalogueAndAnalyticsSettingOfTheInfoPlistHasABuildSetting() throws {
        let info = try infoPlist()
        let project = try String(
            contentsOf: appURL.deletingLastPathComponent().appendingPathComponent("project.yml"),
            encoding: .utf8
        )
        for (key, setting) in [
            ("BayaanApiBaseURL", "BAYAAN_API_URL"),
            ("BayaanApiKey", "BAYAAN_API_KEY"),
            ("BAYAAN_CATALOG_VERSION_ENDPOINT", "BAYAAN_CATALOG_VERSION_ENDPOINT"),
            ("BAYAAN_KILLSWITCH_URL", "BAYAAN_KILLSWITCH_URL"),
            ("BAYAAN_POSTHOG_API_KEY", "BAYAAN_POSTHOG_API_KEY"),
            ("BAYAAN_SENTRY_DSN", "BAYAAN_SENTRY_DSN"),
            ("BAYAAN_ANALYTICS_ENABLED", "BAYAAN_ANALYTICS_ENABLED"),
        ] {
            XCTAssertEqual(info[key] as? String, "$(\(setting))", key)
            XCTAssertTrue(project.contains("\n    \(setting): "), setting)
        }
    }

    private func infoPlist() throws -> [String: Any] {
        let data = try Data(contentsOf: appURL.appendingPathComponent("Info.plist"))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }
}
