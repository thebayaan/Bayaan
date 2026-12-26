import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import CoreGraphics
import Foundation
import ImageIO
import XCTest

final class HifzRecitationFlowTests: XCTestCase {
    // MARK: - Round 2 Gate 2 Regression Tests (MAJOR-1..5 & MINOR-2)

    // MAJOR-1: `recitationCheckMistakes == false` MUST still track/reveal words, emit ZERO mistakes/marks/banners,
    // and NEVER open `RecitationSummarySheet` (while `checkMistakesEnabled == true` marks and opens summary).
    @MainActor
    func testCheckMistakesDisabledEmitsZeroMarksTracksWordsAndSuppressesSummarySheet() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let backend = try TestLiveRustHifzBackend(
            refBytes: Data(sampleCrossSurahRefJson.utf8),
            marksWithoutSecondLook: true
        )
        let capture = MockAudioCaptureSource()
        let inference = DualMutexMockInferenceBackend(
            judgeDelayMs: 0,
            initiallyLoaded: false,
            tilawaLoadSucceeds: true,
            judgeLoadSucceeds: true
        )
        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference
        )
        let passage = [
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 2, arabicText: "ٱلرَّحْمَـٰنِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 3, arabicText: "ٱلرَّحِيمِ"),
        ]

        // 1. Checking OFF: words advance/reveal, ZERO mistake statuses, ZERO activeMarks, ZERO banner, NO summary sheet.
        controller.setCheckMistakesEnabled(false)
        controller.preparePassage(title: "Al-Fatihah 1:1", passageWords: passage, hideText: false)
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(backend.lastCheckMistakes, false, "MAJOR-1: Rust must receive checkMistakes == false.")
        XCTAssertEqual(backend.lastEnableSecondLook, false, "MAJOR-1: Judge must not run when checking is OFF.")
        XCTAssertFalse(controller.uiState.activeTakeChecksMistakes)

        controller.feedRecognizedText("بِسْمِ الحمد ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ")

        XCTAssertTrue(
            controller.uiState.words.contains(where: { $0.status == .revealed }),
            "MAJOR-1: Words must still track/reveal when checkMistakes is OFF."
        )
        XCTAssertTrue(
            controller.uiState.words.allSatisfy { $0.status != .mistake && $0.status != .skipped },
            "MAJOR-1: Zero .mistake/.skipped statuses may appear when checkMistakes is OFF."
        )
        XCTAssertTrue(controller.uiState.activeMarks.isEmpty, "MAJOR-1: Zero marks may be emitted when checkMistakes is OFF.")
        XCTAssertNil(controller.uiState.activeBanner, "MAJOR-1: No mistake banner may appear when checkMistakes is OFF.")

        await controller.stopFollowAlongAsync(reason: .user)
        XCTAssertTrue(controller.uiState.activeMarks.isEmpty, "MAJOR-1: Stop must keep activeMarks empty when checking is OFF.")
        XCTAssertTrue(
            controller.uiState.summaryPayload?.marks.isEmpty ?? true,
            "MAJOR-1: Summary payload marks must stay empty when checking is OFF."
        )
        XCTAssertFalse(
            controller.uiState.showSummarySheet,
            "MAJOR-1: RecitationSummarySheet MUST NOT open when recitationCheckMistakes == false."
        )

        // 2. Checking ON: same mismatch emits a mistake mark and DOES open RecitationSummarySheet on .user stop.
        controller.setCheckMistakesEnabled(true)
        controller.preparePassage(title: "Al-Fatihah 1:1", passageWords: passage, hideText: false)
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(backend.lastCheckMistakes, true)
        XCTAssertTrue(controller.uiState.activeTakeChecksMistakes)
        controller.feedRecognizedText("بِسْمِ الحمد ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ")
        XCTAssertFalse(controller.uiState.activeMarks.isEmpty, "MAJOR-1: Checking ON must emit mistake marks.")

        await controller.stopFollowAlongAsync(reason: .user)
        XCTAssertTrue(controller.uiState.showSummarySheet, "MAJOR-1: Checking ON + .user stop must open RecitationSummarySheet.")
    }

    // MAJOR-2: `.interruptionEnded(shouldResume: true)` while `micCapture` is active (or while playback was paused)
    // MUST NOT dispatch `.play`, MUST NOT emit `.stopRecitation`, and MUST NOT blast previously-paused Quran audio;
    // when Quran audio WAS actively playing before the interruption, `.interruptionEnded(shouldResume: true)` resumes it.
    @MainActor
    func testAudioInterruptionEndedDuringMicCaptureDoesNotResumePlaybackOrStopRecitation() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let appEngine = try UniFfiBayaanEngine.inMemory()
        let avBackend = AVFoundationAudioBackend(audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: appEngine,
            backend: avBackend,
            audioSessionCoordinator: coord
        )

        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let inference = DualMutexMockInferenceBackend(judgeDelayMs: 0, initiallyLoaded: true)
        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference,
            appEngine: appEngine,
            audioSessionCoordinator: coord
        )

        final class StopRecitationObserver: BayaanCoreModels.EngineObserver, @unchecked Sendable {
            private let lock = NSLock()
            private var _sawStopRecitation = false
            var sawStopRecitation: Bool { lock.withLock { _sawStopRecitation } }
            func onEngineEvent(_ event: BayaanCoreModels.EngineEvent) {
                if case let .audioTransition(transition) = event,
                   transition.effects.contains(where: {
                       if case .stopRecitation = $0 { return true }
                       return false
                   }) {
                    lock.withLock { _sawStopRecitation = true }
                }
            }
        }

        let engineObserver = StopRecitationObserver()
        try appEngine.setObserver(engineObserver)
        defer { try? appEngine.clearObserver() }

        var sawCoordStopRecitation = false
        let token = coord.addTransitionListener { transition in
            if transition.effects.contains(where: {
                if case .stopRecitation = $0 { return true }
                return false
            }) {
                sawCoordStopRecitation = true
            }
        }
        defer { coord.removeTransitionListener(token) }

        // 1. Load a Quran track (local dummy URL so AVPlayer never touches the network) and play it.
        let track = BayaanCoreModels.AudioTrack(
            id: "test-fatiha",
            source: .main,
            title: "Al-Fatihah",
            subtitle: "الفاتحة",
            artist: "Mishary Alafasi",
            url: "file:///tmp/bayaan-test-fatiha.mp3",
            durationMs: 42_000,
            surah: 1,
            ayah: 1
        )
        player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
        player.dispatch(.play)
        XCTAssertEqual(player.playbackState.status, .playing)
        XCTAssertEqual(coord.currentMode, .playback)

        // 2. Start Tilawa follow-along (`setMicActive(true)` pauses playback & sets `.micCapture`).
        controller.preparePassage(
            title: "Al-Fatihah 1:1",
            passageWords: [
                HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
                HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            ],
            hideText: false
        )
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(coord.currentMode, .micCapture)
        XCTAssertEqual(player.playbackState.status, .paused)
        XCTAssertEqual(controller.activeMode, .followAlong)

        // 3. Simulate phone call/Siri interruption ending with `shouldResume: true` during active mic capture.
        coord.handleSystemEvent(.interruptionBegan)
        coord.handleSystemEvent(.interruptionEnded(shouldResume: true))
        try await Task.sleep(nanoseconds: 30_000_000)

        XCTAssertFalse(sawCoordStopRecitation, "MAJOR-2: Coordinator must NOT receive .stopRecitation on interruption end.")
        XCTAssertFalse(engineObserver.sawStopRecitation, "MAJOR-2: Rust UnifiedAudioState must NOT emit .stopRecitation on interruption end.")
        XCTAssertEqual(coord.currentMode, .micCapture, "MAJOR-2: Audio session must stay in .micCapture.")
        XCTAssertEqual(controller.activeMode, .followAlong, "MAJOR-2: Active Tilawa recitation must NOT be aborted.")
        XCTAssertEqual(controller.uiState.phase, .listening, "MAJOR-2: Recitation phase must remain listening.")
        XCTAssertNotEqual(player.playbackState.status, .playing, "MAJOR-2: Previously-paused Quran audio MUST NOT resume.")

        await controller.stopFollowAlongAsync(reason: .user)

        // 4. When Quran playback is explicitly paused (no mic capture), interruption end MUST NOT blast audio.
        coord.apply(mode: .playback)
        player.dispatch(.pause)
        XCTAssertNotEqual(player.playbackState.status, .playing)
        coord.handleSystemEvent(.interruptionBegan)
        coord.handleSystemEvent(.interruptionEnded(shouldResume: true))
        XCTAssertNotEqual(player.playbackState.status, .playing, "MAJOR-2: Paused Quran playback must remain paused after interruption.")

        // 5. When Quran playback WAS actively playing, interruption pauses it and `.interruptionEnded(shouldResume: true)` resumes it.
        player.dispatch(.play)
        XCTAssertEqual(player.playbackState.status, .playing)
        coord.handleSystemEvent(.interruptionBegan)
        XCTAssertNotEqual(player.playbackState.status, .playing)
        coord.handleSystemEvent(.interruptionEnded(shouldResume: true))
        XCTAssertEqual(player.playbackState.status, .playing, "MAJOR-2: Actively playing Quran audio must resume when shouldResume == true.")
    }

    // MAJOR-3: First-run `startModelDownload(..., onSuccess:)` invokes caller dismissal + auto-start callback
    // even when `activePassage` wasn't populated before presenting the intro sheet.
    @MainActor
    func testModelDownloadOnSuccessCallbackAutoDismissesAndStartsFollowAlong() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let inference = DualMutexMockInferenceBackend(judgeDelayMs: 0, initiallyLoaded: true)
        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference
        )

        var localSheetPresented = true
        var callbackCount = 0
        controller.openModelDownloadSheet()
        XCTAssertTrue(controller.uiState.showModelDownloadSheet)

        // Notice `activePassage` is intentionally empty (mirrors MushafReaderView Mic tap before download).
        controller.startModelDownload(includeJudge: true, autoStartAfter: true) {
            callbackCount += 1
            localSheetPresented = false
            controller.preparePassage(
                title: "Al-Fatihah 1:1",
                passageWords: [
                    HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
                    HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
                ],
                hideText: false
            )
            controller.startRecitation()
        }

        for _ in 0..<40 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(callbackCount, 1, "MAJOR-3: onSuccess callback must fire once after bundle verification.")
        XCTAssertFalse(localSheetPresented, "MAJOR-3: Sheet binding must auto-dismiss on download completion.")
        XCTAssertFalse(controller.uiState.showModelDownloadSheet)
        XCTAssertEqual(controller.uiState.phase, .listening, "MAJOR-3: Follow-along must auto-start after download.")
        await controller.stopFollowAlongAsync(reason: .user)
    }

    // MAJOR-5: When `inference.loadTilawa(...)` returns `false`, Follow-Along, Identify, and Practice MUST
    // transition explicitly to `.error` and NEVER acquire the microphone.
    @MainActor
    func testLoadTilawaFailureTransitionsAllThreeFlowsToErrorWithoutAcquiringMic() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let failingInference = DualMutexMockInferenceBackend(
            judgeDelayMs: 0,
            initiallyLoaded: false,
            tilawaLoadSucceeds: false,
            judgeLoadSucceeds: true
        )
        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: failingInference
        )

        // 1. Follow-Along
        controller.preparePassage(
            title: "Al-Fatihah 1:1",
            passageWords: [HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ")],
            hideText: false
        )
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .error {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(controller.uiState.phase, .error, "MAJOR-5: Follow-Along must enter .error when loadTilawa fails.")
        XCTAssertEqual(controller.uiState.lifecycleState, .error)
        XCTAssertEqual(controller.activeMode, .none)
        XCTAssertEqual(capture.startCaptureCallCount, 0, "MAJOR-5: Mic must NEVER be acquired when loadTilawa fails.")

        // 2. Which Ayah (Identify)
        controller.startWhichAyah()
        for _ in 0..<30 where controller.identifyState.status != .error {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(controller.identifyState.status, .error, "MAJOR-5: Identify must enter .error when loadTilawa fails.")
        XCTAssertEqual(controller.identifyState.errorCode, .other)
        XCTAssertFalse(controller.identifyState.micOn)
        XCTAssertEqual(capture.startCaptureCallCount, 0, "MAJOR-5: Identify must NEVER acquire mic when loadTilawa fails.")

        // 3. Ayah Practice
        controller.startPractice(
            target: PracticeTargetModel(
                fromSurah: 1,
                fromAyah: 1,
                toSurah: 1,
                toAyah: 1,
                mode: .correction
            )
        )
        for _ in 0..<30 where controller.practiceState.status != .error {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(controller.practiceState.status, .error, "MAJOR-5: Practice must enter .error when loadTilawa fails.")
        XCTAssertEqual(controller.practiceState.errorCode, .other)
        XCTAssertEqual(capture.startCaptureCallCount, 0, "MAJOR-5: Practice must NEVER acquire mic when loadTilawa fails.")
    }

    // MAJOR-2: With an observer mirroring `BayaanAppMain.CoordinatorEngineObserver`:
    // (a) `playSurah` / `playVerse` / `loadQueue` executes `backend.execute(.loadAndPlay)` EXACTLY ONCE
    //     and preserves subsequent `seekToAyah` positions without async echo overwrite;
    // (b) starting playback while Tilawa follow-along is listening dispatches `.stopRecitation` and
    //     synchronously stops `audioCapture` BEFORE `AVAudioSession` switches to `.playback` and playback starts!
    @MainActor
    func testAudioPlayerExecutesLoadAndPlayOnceWithObserverAndStopsRecitationBeforeSessionSwitch() async throws {
        final class MirrorCoordinatorObserver: BayaanCoreModels.EngineObserver, @unchecked Sendable {
            let coordinator: BayaanAudioSessionCoordinator
            init(coordinator: BayaanAudioSessionCoordinator) {
                self.coordinator = coordinator
            }
            func onEngineEvent(_ event: BayaanCoreModels.EngineEvent) {
                if case let .audioTransition(transition) = event {
                    Task { @MainActor [coordinator] in
                        coordinator.applyEffects(from: transition)
                    }
                }
            }
        }

        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let appEngine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let observer = MirrorCoordinatorObserver(coordinator: coord)
        try appEngine.setObserver(observer)
        defer { try? appEngine.clearObserver() }

        let audioBackend = RecordingAudioExecutionBackend()
        let player = BayaanAudioPlayer(
            engine: appEngine,
            backend: audioBackend,
            audioSessionCoordinator: coord
        )

        let hifzBackend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let inference = DualMutexMockInferenceBackend(judgeDelayMs: 0, initiallyLoaded: true)
        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: hifzBackend,
            inference: inference,
            appEngine: appEngine,
            audioSessionCoordinator: coord
        )

        // 1. Start active Tilawa follow-along (`coord.currentMode == .micCapture`, `capture.isCapturing == true`).
        controller.preparePassage(
            title: "Al-Fatihah 1:1",
            passageWords: [
                HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
                HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            ],
            hideText: false
        )
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(controller.activeMode, .followAlong)
        XCTAssertEqual(coord.currentMode, .micCapture)
        XCTAssertTrue(capture.isCapturing)

        // 2. Instrument strict ordering timeline across capture teardown, AVAudioSession switch, and `.loadAndPlay`.
        var timeline: [String] = []
        capture.setOnStopCapture {
            MainActor.assumeIsolated {
                timeline.append("stopCapture:mode=\(coord.currentMode.rawValue)")
            }
        }
        audioBackend.onExecute = { effect in
            if case .loadAndPlay = effect {
                timeline.append("loadAndPlay:mode=\(coord.currentMode.rawValue):capturing=\(capture.isCapturing)")
            }
        }
        audioBackend.executedEffects.removeAll()

        // 3. Start Quran surah playback while Tilawa follow-along is listening.
        let fatiha = BayaanCoreModels.SurahMeta(
            id: 1,
            name: "Al-Fatihah",
            nameArabic: "الفاتحة",
            translatedNameEnglish: "The Opener",
            revelationPlace: .makkah,
            versesCount: 7,
            startPage: 1,
            endPage: 1,
            juzStart: 1
        )
        player.playSurah(fatiha)

        // Wait for async `MirrorCoordinatorObserver` tasks + follow-along async stop cleanup to settle.
        try await Task.sleep(nanoseconds: 100_000_000)

        let loadAndPlayCount1 = audioBackend.executedEffects.filter {
            if case .loadAndPlay = $0 { return true }
            return false
        }.count
        XCTAssertEqual(
            loadAndPlayCount1,
            1,
            "MAJOR-2: playSurah with CoordinatorEngineObserver MUST execute .loadAndPlay EXACTLY ONCE (not twice!)."
        )
        XCTAssertEqual(
            timeline.first,
            "stopCapture:mode=micCapture",
            "MAJOR-2: .stopRecitation MUST stop AVAudioEngine BEFORE AVAudioSession transitions from .micCapture to .playback."
        )
        XCTAssertTrue(
            timeline.contains("loadAndPlay:mode=playback:capturing=false"),
            "MAJOR-2: .loadAndPlay MUST execute AFTER capture stopped and AFTER session transitioned to .playback. Timeline=\(timeline)"
        )
        XCTAssertEqual(controller.activeMode, .none, "MAJOR-2: Active Tilawa follow-along must be stopped when playback starts.")
        XCTAssertEqual(coord.currentMode, .playback)

        // 4. Verify `playVerse` + immediate `seekToAyah` executes `.loadAndPlay` EXACTLY ONCE and
        //    preserves the sought position even after the async observer echo arrives!
        audioBackend.executedEffects.removeAll()
        // @ai-start
        player.loadQueue(
            source: .mushaf,
            tracks: [
                BayaanCoreModels.AudioTrack(
                    id: "mushaf-echo-1", source: .mushaf, title: "Al-Fatihah 1:4", subtitle: "R", artist: "R",
                    url: "https://example.com/001.mp3", surah: 1, ayah: 4
                ),
            ],
            autoPlay: true
        )
        // @ai-end
        player.setTimestamps([
            AyahTimestamp(surahNumber: 1, ayahNumber: 1, timestampFromMs: 0, timestampToMs: 5_000),
            AyahTimestamp(surahNumber: 1, ayahNumber: 2, timestampFromMs: 5_000, timestampToMs: 10_000),
            AyahTimestamp(surahNumber: 1, ayahNumber: 3, timestampFromMs: 10_000, timestampToMs: 15_000),
            AyahTimestamp(surahNumber: 1, ayahNumber: 4, timestampFromMs: 15_000, timestampToMs: 21_000),
        ])
        player.seekToAyah(4)
        XCTAssertEqual(player.playbackState.positionMs, 15_000)

        try await Task.sleep(nanoseconds: 100_000_000)

        let loadAndPlayCount2 = audioBackend.executedEffects.filter {
            if case .loadAndPlay = $0 { return true }
            return false
        }.count
        XCTAssertEqual(
            loadAndPlayCount2,
            1,
            "MAJOR-2: playVerse with CoordinatorEngineObserver MUST execute .loadAndPlay EXACTLY ONCE."
        )
        XCTAssertEqual(
            player.playbackState.positionMs,
            15_000,
            "MAJOR-2: Async observer echo MUST NOT overwrite post-timestamp ayah seek back to 0 ms."
        )
    }

    // MINOR-1: `RecitationPracticeSheetView` MUST prompt an actionable model-download CTA when
    // `!isV1BundleReady` rather than stalling indefinitely on an `.idle` spinner ("Getting ready…").
    @MainActor
    func testPracticeSheetPromptsDownloadWhenOfflineModelsMissingAndAutoStartsWhenReady() throws {
        XCTAssertEqual(
            RecitationPracticeSheetView.resolveInitialAction(autoStart: true, isV1BundleReady: false),
            .promptDownloadModel,
            "MINOR-1: Missing offline models must present download CTA instead of indefinite idle spinner."
        )
        XCTAssertEqual(
            RecitationPracticeSheetView.resolveInitialAction(autoStart: false, isV1BundleReady: false),
            .promptDownloadModel,
            "MINOR-1: Even with autoStart=false, missing offline models must prompt model download."
        )
        XCTAssertEqual(
            RecitationPracticeSheetView.resolveInitialAction(autoStart: true, isV1BundleReady: true),
            .autoStartListening,
            "Installed v1 bundle with autoStart=true must begin practice immediately."
        )
        XCTAssertEqual(
            RecitationPracticeSheetView.resolveInitialAction(autoStart: false, isV1BundleReady: true),
            .readyToStartManually,
            "Installed v1 bundle with autoStart=false must present manual Start practice CTA instead of idle spinner."
        )
    }
}
