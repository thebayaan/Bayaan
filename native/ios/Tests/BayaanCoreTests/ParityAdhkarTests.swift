// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class AdhkarRecordingBackend: AudioExecutionBackend {
    var effects: [AudioEffect] = []
    func execute(effect: AudioEffect) { effects.append(effect) }
    func configureRemoteCommands(handler: @escaping @MainActor (PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}

final class ParityAdhkarTests: XCTestCase {
    private func openEngine(filePath: StaticString = #filePath) throws -> UniFfiBayaanEngine {
        let dataDir = URL(fileURLWithPath: "\(filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_parity_adhkar_\(UUID().uuidString)", isDirectory: true)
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
    private func makePlayer(
        _ engine: UniFfiBayaanEngine
    ) -> (BayaanAudioPlayer, AdhkarPlaybackCoordinator, AdhkarRecordingBackend) {
        let backend = AdhkarRecordingBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)
        let coordinator = AdhkarPlaybackCoordinator()
        coordinator.bindGlobalPlayer(player, engine: engine)
        return (player, coordinator, backend)
    }

    private func playableItems(_ listId: String, _ engine: UniFfiBayaanEngine) throws -> [AdhkarPlayAllItemModel] {
        try engine.adhkarBuildPlayAllQueueForSuperCategory(listId).items.filter(\.playable)
    }

    @MainActor
    func testWidgetPlayStartsPlayAllAtTheDhikrAndNeverPauses() throws {
        let engine = try openEngine()
        let (player, coordinator, _) = makePlayer(engine)
        let items = try playableItems("morning-adhkar", engine)
        let target = items[items.count / 2].dhikrId

        coordinator.playFromWidget(listId: "morning-adhkar", dhikrId: target, engine: engine, player: player)
        XCTAssertEqual(coordinator.session?.mode, .all)
        XCTAssertEqual(coordinator.currentItem?.dhikrId, target)
        XCTAssertEqual(player.currentTrackSummary?.id, "adhkar:\(target)")

        // A stale widget sends the same dhikr again while it plays.
        let token = coordinator.session?.trackToken
        coordinator.playFromWidget(listId: "morning-adhkar", dhikrId: target, engine: engine, player: player)
        XCTAssertNotEqual(coordinator.session?.status, .paused)
        XCTAssertEqual(coordinator.session?.trackToken, token)

        // Paused: the same dhikr resumes, another one plays.
        coordinator.toggle(engine: engine, player: player)
        XCTAssertEqual(coordinator.session?.status, .paused)
        coordinator.playFromWidget(listId: "morning-adhkar", dhikrId: target, engine: engine, player: player)
        XCTAssertNotEqual(coordinator.session?.status, .paused)
        XCTAssertEqual(coordinator.session?.trackToken, token)

        coordinator.toggle(engine: engine, player: player)
        coordinator.playFromWidget(listId: "morning-adhkar", dhikrId: nil, engine: engine, player: player)
        XCTAssertNotEqual(coordinator.session?.status, .paused)
        XCTAssertEqual(coordinator.currentItem?.dhikrId, items.first?.dhikrId)
    }

    @MainActor
    func testStaleSessionIsDroppedOnlyWhenPausedAndExpired() throws {
        let engine = try openEngine()
        let (player, coordinator, _) = makePlayer(engine)
        let hourMs: Int64 = 3_600_000

        coordinator.pressPlayAll(listId: "quranic-duas", engine: engine, player: player)
        let startedAt = try XCTUnwrap(coordinator.session?.lastActiveAtMs)
        coordinator.dropStaleSession(engine: engine, player: player, nowMs: startedAt + 48 * hourMs)
        XCTAssertNotNil(coordinator.session, "A session that is not paused must be kept")

        coordinator.toggle(engine: engine, player: player)
        let pausedAt = try XCTUnwrap(coordinator.session?.lastActiveAtMs)
        coordinator.dropStaleSession(engine: engine, player: player, nowMs: pausedAt + 23 * hourMs)
        XCTAssertNotNil(coordinator.session)

        coordinator.dropStaleSession(engine: engine, player: player, nowMs: pausedAt + 24 * hourMs)
        XCTAssertNil(coordinator.session)
        XCTAssertNil(try engine.getPreference(key: "adhkar-session-v1"))
    }

    @MainActor
    func testSessionTitlesFollowTheAppLanguageAlsoAfterRestore() throws {
        let engine = try openEngine()
        let (player, coordinator, _) = makePlayer(engine)
        let queue = try engine.adhkarBuildPlayAllQueueForSuperCategory("morning-adhkar")
        let arabicTitle = try XCTUnwrap(queue.listArabicTitle)
        XCTAssertNotEqual(arabicTitle, queue.listTitle)

        coordinator.pressPlayAll(listId: "morning-adhkar", engine: engine, player: player)
        XCTAssertEqual(coordinator.session?.listTitle, queue.listTitle)

        // Saved in English, restored in Arabic.
        engine.setLanguage(.ar)
        let restored = AdhkarPlaybackCoordinator()
        restored.hydrateIfNeeded(engine: engine)
        XCTAssertEqual(restored.session?.listTitle, arabicTitle)
        XCTAssertEqual(restored.session?.listId, "morning-adhkar")

        coordinator.stop(engine: engine, player: player)
        coordinator.pressPlayAll(listId: "morning-adhkar", engine: engine, player: player)
        XCTAssertEqual(coordinator.session?.listTitle, arabicTitle)
        XCTAssertEqual(
            AdhkarMetadataLookup.listDisplayTitle(listId: "saved", title: "Saved", arabicTitle: nil, engine: engine),
            "المحفوظة"
        )
    }

    @MainActor
    func testSeekingAPausedDhikrIgnoresOtherAudio() throws {
        let engine = try openEngine()
        let (player, coordinator, _) = makePlayer(engine)
        let dhikrId = try XCTUnwrap(playableItems("morning-adhkar", engine).first?.dhikrId)

        coordinator.pressCard(listId: "morning-adhkar", dhikrId: dhikrId, engine: engine, player: player)
        player.audioBackendDidBecomeReady(durationMs: 20_000)
        player.dispatch(.pause)
        XCTAssertEqual(coordinator.session?.durationSec ?? 0, 20, accuracy: 0.01)

        let surah = AudioTrack(
            id: "main-2",
            source: .main,
            title: "Al-Baqarah",
            subtitle: "Mishary",
            artist: "Mishary",
            url: "https://server8.mp3quran.net/afs/002.mp3",
            surah: 2
        )
        player.loadQueue(source: .main, tracks: [surah], startIndex: 0, autoPlay: true)
        player.audioBackendDidBecomeReady(durationMs: 2_400_000)

        coordinator.seek(toSeconds: 10, engine: engine, player: player)
        XCTAssertEqual(coordinator.session?.positionSec ?? 0, 10, accuracy: 0.01)
        XCTAssertEqual(coordinator.session?.durationSec ?? 0, 20, accuracy: 0.01)

        coordinator.seek(toSeconds: 500, engine: engine, player: player)
        XCTAssertEqual(coordinator.session?.positionSec ?? 0, 20, accuracy: 0.01)
    }

    @MainActor
    func testSingleDhikrTrackCarriesItsPlaceInTheListAndTheReciter() throws {
        let engine = try openEngine()
        let (player, coordinator, _) = makePlayer(engine)
        let queue = try engine.adhkarBuildPlayAllQueueForSuperCategory("morning-adhkar")
        let index = try XCTUnwrap(queue.items.lastIndex(where: \.playable))

        coordinator.pressCard(
            listId: "morning-adhkar",
            dhikrId: queue.items[index].dhikrId,
            engine: engine,
            player: player
        )
        XCTAssertEqual(
            player.currentTrackSummary?.title,
            "\(queue.listTitle) · \(index + 1) of \(queue.items.count)"
        )
        XCTAssertEqual(player.currentTrackSummary?.artist, "Mishary Rashid Alafasy")

        let otherLists = try engine.adhkarBentoInterleaved(section: .main).map(\.id)
            .filter { !["morning-adhkar", "evening-adhkar", "quranic-duas"].contains($0) }
        let otherList = try XCTUnwrap(otherLists.first(where: { id in
            ((try? playableItems(id, engine)) ?? []).isEmpty == false
        }))
        coordinator.pressPlayAll(listId: otherList, engine: engine, player: player)
        XCTAssertEqual(player.currentTrackSummary?.artist, "Bayaan")
    }

    @MainActor
    func testArmedRepeatIsUsedUpByPlay() throws {
        let engine = try openEngine()
        let (player, coordinator, _) = makePlayer(engine)
        let list = "morning-adhkar"
        let dhikrId = try XCTUnwrap(playableItems(list, engine).first?.dhikrId)

        coordinator.toggleRepeat(listId: list, dhikrId: dhikrId, engine: engine, player: player)
        XCTAssertTrue(coordinator.isRepeatActive(listId: list, dhikrId: dhikrId))
        coordinator.pressCard(listId: list, dhikrId: dhikrId, engine: engine, player: player)
        XCTAssertEqual(coordinator.session?.loopSingle, true)
        coordinator.stop(engine: engine, player: player)
        XCTAssertFalse(coordinator.isRepeatActive(listId: list, dhikrId: dhikrId))

        // Repeat switched on while playing belongs to that session alone.
        coordinator.pressCard(listId: list, dhikrId: dhikrId, engine: engine, player: player)
        XCTAssertEqual(coordinator.session?.loopSingle, false)
        coordinator.toggleRepeat(listId: list, dhikrId: dhikrId, engine: engine, player: player)
        XCTAssertEqual(coordinator.session?.loopSingle, true)
        coordinator.stop(engine: engine, player: player)
        XCTAssertFalse(coordinator.isRepeatActive(listId: list, dhikrId: dhikrId))

        coordinator.toggleRepeat(listId: list, dhikrId: dhikrId, engine: engine, player: player)
        coordinator.clearArmedRepeat()
        XCTAssertFalse(coordinator.isRepeatActive(listId: list, dhikrId: dhikrId))
    }

    @MainActor
    func testRefreshAfterHydrationKeepsPlayingSessionAndRestoresAMissingOne() throws {
        let engine = try openEngine()
        let (player, coordinator, _) = makePlayer(engine)
        let late = AdhkarPlaybackCoordinator()
        late.hydrateIfNeeded(engine: engine)
        XCTAssertNil(late.session)

        coordinator.pressPlayAll(listId: "morning-adhkar", engine: engine, player: player)
        let token = coordinator.session?.trackToken
        coordinator.refreshAfterHydration(engine: engine)
        XCTAssertEqual(coordinator.session?.trackToken, token)
        XCTAssertNotEqual(coordinator.session?.status, .paused)
        XCTAssertEqual(player.activeChannel, .adhkar)

        late.refreshAfterHydration(engine: engine)
        XCTAssertEqual(late.session?.listId, "morning-adhkar")
        XCTAssertEqual(late.session?.status, .paused)
    }

    @MainActor
    func testSavedSessionSurvivesARestoreWithoutTheCatalog() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let saved = AdhkarPlaybackSessionModel(
            listId: "quranic-duas",
            listTitle: "Quranic Duas",
            items: [],
            index: 0,
            mode: .all,
            loopSingle: false,
            status: .paused,
            error: false,
            trackToken: 1,
            positionSec: 0,
            durationSec: nil,
            lastActiveAtMs: nowMs
        )
        let json = try XCTUnwrap(String(data: JSONEncoder().encode(saved), encoding: .utf8))
        try engine.setPreference(key: "adhkar-session-v1", value: json, updatedAtMs: nowMs)

        let coordinator = AdhkarPlaybackCoordinator()
        coordinator.hydrateIfNeeded(engine: engine)
        XCTAssertNil(coordinator.session)
        XCTAssertEqual(try engine.getPreference(key: "adhkar-session-v1"), json)
    }
}
