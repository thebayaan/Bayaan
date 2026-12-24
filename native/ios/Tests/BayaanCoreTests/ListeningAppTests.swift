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

    private func track(surah: UInt16, title: String) -> AudioTrack {
        AudioTrack(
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

    private func infoPlist() throws -> [String: Any] {
        let data = try Data(contentsOf: appURL.appendingPathComponent("Info.plist"))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }
}
