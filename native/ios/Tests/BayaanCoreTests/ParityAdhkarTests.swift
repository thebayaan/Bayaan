// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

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

    func testAdhkarLayoutUsesTheWindowAndNotThePane() {
        func layout(_ pane: CGFloat, _ window: CGFloat?, _ shell: Bool) -> AdhkarPaneLayout {
            AdhkarPaneLayout(paneWidth: pane, windowWidth: window, isTabletShell: shell)
        }
        // iPad 13-inch portrait, 11-inch class just below and at the breakpoint.
        XCTAssertTrue(layout(792, 1032, true).isTwoColumn)
        XCTAssertFalse(layout(811, 899, true).isTwoColumn)
        XCTAssertTrue(layout(660, 900, true).isTwoColumn)
        // iPad mini portrait beside its rail is still a tablet.
        XCTAssertTrue(layout(656, 744, true).isTablet)
        XCTAssertFalse(layout(656, 744, true).isTwoColumn)
        // 13-inch landscape: margins of the window.
        XCTAssertEqual(layout(1096, 1376, true).margin, 40)
        XCTAssertEqual(layout(1096, 1376, true).gap, 24)
        // A phone in landscape keeps one column.
        XCTAssertFalse(layout(932, 932, false).isTwoColumn)
        // Callers that do not know the window.
        XCTAssertTrue(layout(900, nil, false).isTwoColumn)
        XCTAssertTrue(layout(700, nil, false).isTablet)
        XCTAssertFalse(layout(699, nil, true).isTablet)
    }

    func testJumpTargetIsTheRowThatHoldsTheDhikr() {
        let sections = [["a", "b", "c"], ["d", "e"]]
        func target(_ id: String, _ twoColumn: Bool) -> String? {
            AdhkarListRows.scrollTarget(dhikrId: id, sections: sections, isTwoColumn: twoColumn)
        }
        XCTAssertEqual(target("e", false), "e")
        XCTAssertNil(target("x", true))

        let rows = sections.flatMap { AdhkarListRows.pairs($0) { $0 } }
        XCTAssertEqual(rows.map(\.entries), [["a", "b"], ["c"], ["d", "e"]])
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count)
        for row in rows {
            for id in row.entries {
                XCTAssertEqual(target(id, true), row.id)
            }
        }
    }

    func testJumpDirectionNeedsAVisibleRow() {
        XCTAssertNil(AdhkarListRows.jumpDirection(visible: [], target: 4))
        XCTAssertNil(AdhkarListRows.jumpDirection(visible: [3, 4], target: 4))
        XCTAssertEqual(AdhkarListRows.jumpDirection(visible: [6, 5], target: 4), .up)
        XCTAssertEqual(AdhkarListRows.jumpDirection(visible: [1, 2], target: 4), .down)
    }

    func testUnresolvedPassagesAreNotComplete() {
        XCTAssertTrue(AdhkarPassageText.isComplete(passageCount: 0, resolvedTexts: []))
        XCTAssertFalse(AdhkarPassageText.isComplete(passageCount: 1, resolvedTexts: []))
        XCTAssertFalse(AdhkarPassageText.isComplete(passageCount: 1, resolvedTexts: [""]))
        XCTAssertFalse(AdhkarPassageText.isComplete(passageCount: 2, resolvedTexts: ["x", ""]))
        XCTAssertTrue(AdhkarPassageText.isComplete(passageCount: 1, resolvedTexts: ["x"]))
        XCTAssertNil(AdhkarPassageText.resolved(0, in: [""]))
        XCTAssertNil(AdhkarPassageText.resolved(2, in: ["x"]))
        XCTAssertEqual(AdhkarPassageText.resolved(0, in: ["x"]), "x")
    }

    func testPassageInsideNarrationIsSmallAndMuted() throws {
        let theme = BayaanTheme(readingThemeID: .default)
        XCTAssertEqual(AdhkarSegmentTone.scale(for: .narration), 0.80)
        XCTAssertEqual(AdhkarSegmentTone.scale(for: .dhikr), 1)
        XCTAssertEqual(AdhkarSegmentTone.color(for: .narration, theme: theme), theme.textSecondary)
        XCTAssertEqual(AdhkarSegmentTone.color(for: .dhikr, theme: theme), theme.text)

        // The verse quoted after the Istikharah dua is explanation, Ayat al-Kursi is recited.
        let engine = try openEngine()
        func passageKinds(_ dhikrId: String) throws -> [AdhkarSegmentKindModel] {
            let arabic = try XCTUnwrap(engine.getAdhkarByIds([dhikrId]).first).arabic
            let passages = try XCTUnwrap(engine.adhkarResolvedQuranPassages(dhikrId: dhikrId))
            XCTAssertTrue(
                AdhkarPassageText.isComplete(
                    passageCount: passages.ranges.count,
                    resolvedTexts: passages.resolvedTexts
                )
            )
            return engine.adhkarParseArabicSegments(arabic: arabic, quranRanges: passages.ranges)
                .filter { $0.quranIndex != nil }
                .map(\.kind)
        }
        XCTAssertEqual(try passageKinds("74"), [.narration])
        XCTAssertEqual(try passageKinds("75"), [.dhikr])
    }

    @MainActor
    func testQuranPassagesFollowTheMushafSettings() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let settings = AdhkarLayoutSettingsStore()
        settings.hydrate(engine: engine, language: .en)
        XCTAssertEqual(settings.quranStyle, AdhkarQuranTextStyle(renderer: .dkV1, weight: .normal))
        XCTAssertEqual(settings.quranStyle.strokeWidth(fontSize: 26), 0)

        _ = try engine.updateAppSettings(AppSettingsPatchModel(mushafScript: .indoPak, arabicTextWeight: "bold"))
        settings.hydrate(engine: engine, language: .en)
        XCTAssertEqual(settings.quranStyle, AdhkarQuranTextStyle(renderer: .dkIndopak, weight: .bold))
        XCTAssertEqual(settings.quranStyle.strokeWidth(fontSize: 26), 0.728, accuracy: 0.001)
        XCTAssertEqual(AdhkarQuranTextStyle(weight: .medium).strokeWidth(fontSize: 10), 0.25, accuracy: 0.001)
    }

    @MainActor
    func testNamesOfAllahAreTintedInAPassage() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let text = "قُلْ هُوَ ٱللَّهُ أَحَدٌ"
        let spans = engine.allahNameSpans(in: text)
        XCTAssertFalse(spans.isEmpty)
        let tinted = AdhkarQuranTextStyle.tinted(text, names: spans, color: .red)
        XCTAssertEqual(String(tinted.characters), text)
        let names = tinted.runs.filter { $0.foregroundColor != nil }
            .map { String(tinted[$0.range].characters) }
        XCTAssertEqual(names.count, 1)
        XCTAssertTrue(names[0].unicodeScalars.contains("\u{0647}"))
        XCTAssertFalse(names[0].contains(" "))

        let settings = AdhkarLayoutSettingsStore()
        _ = try engine.updateAppSettings(
            AppSettingsPatchModel(setAllahNameHighlight: true, allahNameHighlightColor: .rose)
        )
        settings.refreshQuranStyle(engine: engine)
        XCTAssertEqual(settings.quranStyle.allahNames, .rose)
    }

    @MainActor
    func testReaderClearsTheMiniPlayerOnlyWhereItCoversTheText() {
        let covered = AdhkarReaderMetrics.bottomSpace(isMiniPlayerVisible: true, miniPlayerCoversContent: true)
        XCTAssertEqual(covered, 108)
        XCTAssertLessThan(
            AdhkarReaderMetrics.bottomSpace(isMiniPlayerVisible: false, miniPlayerCoversContent: true),
            covered
        )
        XCTAssertLessThan(
            AdhkarReaderMetrics.bottomSpace(isMiniPlayerVisible: true, miniPlayerCoversContent: false),
            covered
        )
    }

    func testScrubberStepsStayInsideTheClip() {
        XCTAssertEqual(AdhkarReaderMetrics.steppedPosition(from: 10, duration: 40, forward: true), 14, accuracy: 0.001)
        XCTAssertEqual(AdhkarReaderMetrics.steppedPosition(from: 39, duration: 40, forward: true), 40, accuracy: 0.001)
        XCTAssertEqual(AdhkarReaderMetrics.steppedPosition(from: 2, duration: 40, forward: false), 0, accuracy: 0.001)
    }

    @MainActor
    func testLivePositionIsSavedWhilePlaying() throws {
        let engine = try openEngine()
        let (player, coordinator, _) = makePlayer(engine)
        let dhikrId = try XCTUnwrap(playableItems("morning-adhkar", engine).first?.dhikrId)
        coordinator.pressCard(listId: "morning-adhkar", dhikrId: dhikrId, engine: engine, player: player)
        player.audioBackendDidBecomeReady(durationMs: 20_000)
        player.audioBackendDidUpdatePosition(ms: 7_000, durationMs: 20_000)
        coordinator.saveLivePosition(engine: engine, player: player)

        XCTAssertNotEqual(coordinator.session?.status, .paused)
        let restored = AdhkarPlaybackCoordinator()
        restored.hydrateIfNeeded(engine: engine)
        XCTAssertEqual(restored.session?.positionSec ?? 0, 7, accuracy: 0.1)

        // Leaving the foreground saves it without a call from any screen.
        player.audioBackendDidUpdatePosition(ms: 12_000, durationMs: 20_000)
        #if os(iOS)
        let leaving = UIApplication.willResignActiveNotification
        #else
        let leaving = NSApplication.willResignActiveNotification
        #endif
        // The observer holds both weakly.
        withExtendedLifetime((coordinator, player)) {
            NotificationCenter.default.post(name: leaving, object: nil)
        }
        let relaunched = AdhkarPlaybackCoordinator()
        relaunched.hydrateIfNeeded(engine: engine)
        XCTAssertEqual(relaunched.session?.positionSec ?? 0, 12, accuracy: 0.1)
    }

    @MainActor
    func testPlayAfterAFailedLoadLoadsTheClipAgain() throws {
        let engine = try openEngine()
        let (player, coordinator, backend) = makePlayer(engine)
        let dhikrId = try XCTUnwrap(playableItems("morning-adhkar", engine).first?.dhikrId)
        func loads() -> Int {
            backend.effects.filter { effect in
                if case let .loadAndPlay(source, track, _, _) = effect {
                    return source == .adhkar && track.id == "adhkar:\(dhikrId)"
                }
                return false
            }.count
        }

        coordinator.pressCard(listId: "morning-adhkar", dhikrId: dhikrId, engine: engine, player: player)
        XCTAssertEqual(loads(), 1)
        for attempt in 1...2 {
            player.audioBackendDidEncounterError("media services were reset")
            XCTAssertEqual(coordinator.session?.status, .paused)
            XCTAssertEqual(coordinator.session?.error, true)

            coordinator.toggle(engine: engine, player: player)
            XCTAssertEqual(loads(), attempt + 1)
        }

        // A clip that did load is resumed and not loaded again.
        player.audioBackendDidBecomeReady(durationMs: 20_000)
        coordinator.toggle(engine: engine, player: player)
        coordinator.toggle(engine: engine, player: player)
        XCTAssertEqual(loads(), 3)
    }

    @MainActor
    func testPlayAllMovesToTheDhikrShownAfterTheCurrentOneIsUnsaved() throws {
        let engine = try openEngine()
        let (player, coordinator, _) = makePlayer(engine)
        for item in try playableItems("morning-adhkar", engine).prefix(3) {
            _ = try engine.toggleFavoriteDhikr(dhikrId: item.dhikrId, nowMs: 1_000)
        }
        coordinator.pressPlayAll(listId: "saved", engine: engine, player: player)
        let playing = try XCTUnwrap(coordinator.currentItem?.dhikrId)
        let shownNext = try XCTUnwrap(coordinator.session?.items.first { $0.playable && $0.dhikrId != playing }?.dhikrId)

        _ = try engine.toggleFavoriteDhikr(dhikrId: playing, nowMs: 2_000)
        coordinator.onReaderSwiped(listId: "saved", dhikrId: shownNext, engine: engine, player: player)

        XCTAssertEqual(coordinator.currentItem?.dhikrId, shownNext)
        XCTAssertEqual(player.currentTrackSummary?.id, "adhkar:\(shownNext)")
    }

    func testTasbeehCountStartsAgainAtMidnight() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Riyadh"))
        func time(_ iso: String) throws -> LocalTimeContext {
            .now(date: try XCTUnwrap(ISO8601DateFormatter().date(from: iso)), timeZone: zone)
        }
        let evening = try time("2026-10-13T23:58:00+03:00")
        let beforeMidnight = try time("2026-10-13T23:59:59+03:00")
        let afterMidnight = try time("2026-10-14T00:00:01+03:00")
        XCTAssertFalse(TasbeehCounterView.isNewDay(beforeMidnight, since: evening))
        XCTAssertTrue(TasbeehCounterView.isNewDay(afterMidnight, since: beforeMidnight))

        // Taps written after midnight with the time they were made at stay on the old day.
        let engine = try openEngine()
        for _ in 0..<2 {
            _ = try engine.incrementAdhkarProgress(
                dhikrKey: "76",
                time: beforeMidnight,
                targetCount: 3,
                wrapAtTarget: false
            )
        }
        func count(_ at: LocalTimeContext) throws -> UInt32 {
            try engine.getAdhkarDailySummary(time: at).entries.first { $0.dhikrKey == "76" }?.count ?? 0
        }
        XCTAssertEqual(try count(beforeMidnight), 2)
        XCTAssertEqual(try count(afterMidnight), 0)
    }

    func testAdhkarLinkOpensTheListTheHubOrTheEmptyScreen() throws {
        let engine = try openEngine()
        let categories = try engine.adhkarBentoInterleaved(section: .main)
        let morning = try XCTUnwrap(categories.first { $0.id == "morning-adhkar" })
        func entry(_ id: String?, saved: Bool = false, in categories: [AdhkarSuperCategoryModel]) -> AdhkarDestination? {
            .entry(categoryId: id, openSaved: saved, dhikrId: "76", openReader: false, categories: categories)
        }

        XCTAssertEqual(
            entry("morning-adhkar", in: categories),
            .category(morning, initialDhikrId: "76", openReader: false)
        )
        XCTAssertEqual(entry("saved", in: []), .saved(initialDhikrId: "76", openReader: false))
        XCTAssertEqual(entry(nil, saved: true, in: categories), .saved(initialDhikrId: "76", openReader: false))
        XCTAssertNil(entry(nil, in: categories))
        XCTAssertEqual(entry("old-list", in: categories), .notFound)
        // Until the catalogue loads, a valid link must not say that the list is gone.
        XCTAssertNil(entry("morning-adhkar", in: []))
    }

    func testAdhkarAnalyticsEventsMatchReactNative() {
        let opened = AdhkarAnalyticsEvent.listOpened(superCategoryId: "morning-adhkar", title: "Morning Adhkar")
        XCTAssertEqual(opened.name, "adhkar_session_started")
        XCTAssertEqual(opened.properties, ["category": .string("Morning Adhkar")])
        XCTAssertEqual(
            AdhkarAnalyticsEvent.listOpened(superCategoryId: "morning-adhkar", title: "").properties,
            ["category": .string("morning-adhkar")]
        )

        let completed = AdhkarAnalyticsEvent.tasbeehCompleted(dhikrId: "76", targetCount: 33)
        XCTAssertEqual(completed.name, "tasbeeh_completed")
        XCTAssertEqual(completed.properties, ["category": .string("76"), "count": .int(33)])
    }
}
