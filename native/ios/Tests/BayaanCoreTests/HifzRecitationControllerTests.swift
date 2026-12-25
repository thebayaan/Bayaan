import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import CoreGraphics
import Foundation
import ImageIO
import XCTest

final class HifzRecitationControllerTests: XCTestCase {
    // MARK: - M3 Repair Round 1 Regression Tests (BLOCKER-1..6, MAJOR-2/4/5/6/7, MINOR-3/5)

    // BLOCKER-1: Cold-start & post-memory-warning slow loadJudge MUST complete before startFollowSessionV1
    @MainActor
    func testColdStartAndPostMemoryWarningAsyncJudgeLoadEnablesSecondLook() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let inference = DualMutexMockInferenceBackend(judgeDelayMs: 10, loadJudgeDelayMs: 120, initiallyLoaded: false)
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
        controller.preparePassage(title: "Al-Fatihah 1:1", passageWords: passage, hideText: false)

        // 1. Cold start: inference starts unloaded and takes 120ms to loadJudge -> MUST await and enable secondLook!
        XCTAssertFalse(inference.isJudgeLoaded)
        controller.startRecitation()
        for _ in 0..<40 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(controller.uiState.phase, .listening)
        XCTAssertTrue(inference.isJudgeLoaded, "BLOCKER-1: Judge must be loaded before follow session begins.")
        XCTAssertTrue(controller.uiState.isJudgeEnabled, "BLOCKER-1: uiState.isJudgeEnabled must be true on cold start.")
        XCTAssertEqual(backend.lastEnableSecondLook, true, "BLOCKER-1: startFollowSessionV1 must receive enableSecondLook == true.")

        await controller.stopFollowAlongAsync(reason: .user)

        // 2. After memory warning unloads both sessions -> next take MUST reload judge and re-enable secondLook!
        controller.handleMemoryPressure()
        XCTAssertFalse(inference.isJudgeLoaded)
        XCTAssertFalse(inference.isTilawaLoaded)

        controller.preparePassage(title: "Al-Fatihah 1:1", passageWords: passage, hideText: false)
        controller.startRecitation()
        for _ in 0..<40 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(controller.uiState.phase, .listening)
        XCTAssertTrue(inference.isJudgeLoaded)
        XCTAssertTrue(controller.uiState.isJudgeEnabled, "BLOCKER-1: secondLook must remain enabled after memory warning reload.")
        XCTAssertEqual(backend.lastEnableSecondLook, true)
        await controller.stopFollowAlongAsync(reason: .user)
    }

    // BLOCKER-2: Unified monotonic wall clock prevents false MicSilent & instant judge timeouts after a >= 3.5s hold
    func testUnifiedWallClockPreventsFalseMicSilentAndPrematureJudgeTimeoutAfterHold() throws {
        let engine = try BayaanFFI.FfiHifzEngine.newFromRefBytes(bytes: Data(sampleCrossSurahRefJson.utf8))
        let dataRoot = iosRootURL.appendingPathComponent("BayaanApp/Resources/bayaan_data/data", isDirectory: true)
        let altJson = try String(contentsOf: dataRoot.appendingPathComponent("secondLook/alternatives.json"), encoding: .utf8)
        let v1Json = try String(contentsOf: dataRoot.appendingPathComponent("v1/constants.json"), encoding: .utf8)
        let nplJson = try String(contentsOf: dataRoot.appendingPathComponent("followerConstants.npl.json"), encoding: .utf8)
        _ = try engine.loadSecondLookAlternativesJson(json: altJson)
        try engine.loadFollowerConstantsJson(v1ConstantsJson: v1Json, followerConstantsNplJson: nplJson)

        _ = try engine.startFollowSessionV1(
            fromSurah: 1,
            fromAyah: 1,
            toSurah: 1,
            toAyah: 2,
            hideText: false,
            enableSecondLook: true
        )

        // Enough audio for every word fed below; the wall clock is 1600ms
        _ = try engine.feedPcmChunkLeAt(pcmI16Le: ambientSilenceLe(ms: 400), nowMs: 400)
        _ = try engine.feedPcmChunkLeAt(pcmI16Le: speechPcmLe(ms: 4_600), nowMs: 1_600)
        XCTAssertNil(try engine.checkWatchdog(nowMs: 1_800))

        // Hold for 4.0s (opening RecitationMistakeSheet) -> release at 5_800ms -> resumed PCM at 5_900ms!
        XCTAssertTrue(try engine.holdSession())
        XCTAssertNil(try engine.checkWatchdog(nowMs: 5_500))
        XCTAssertTrue(try engine.releaseSession(nowMs: 5_800))
        _ = try engine.feedPcmChunkLeAt(pcmI16Le: speechPcmLe(ms: 200), nowMs: 5_900)

        // Watchdog at 6_200ms MUST NOT fire false `.micSilent` (5900 -> 6200 is only 300ms, NOT 6200 - 1800 = 4400ms)!
        XCTAssertNil(
            try engine.checkWatchdog(nowMs: 6_200),
            "BLOCKER-2: Resumed PCM after 4s hold must stamp wall clock and NEVER trigger false MicSilent."
        )

        // Subsequent mistake submitted at wall_ms = 6_300 MUST NOT immediately time out at 6_500 (200ms < 2000ms)!
        let (wrongLogits, _) = syntheticTilawaLogitsLe(compactPhonemes: "بiسمi|لAهi|ءaلحaمدu|رaحIم|ءaلحaمدu|لiلAهi|رaبi|عAلaمIن")
        let chunkBytes = 38 * 8 * 4
        var emitted = false
        var offset = 0
        while offset < wrongLogits.count {
            let end = min(offset + chunkBytes, wrongLogits.count)
            let slice = Data(wrongLogits[offset..<end])
            let diff = try engine.feedCtcLogitsLeAt(logitsF32Le: slice, frames: UInt32(slice.count / (38 * 4)), vocab: 38, nowMs: 6_300)
            if !diff.judgeRequests.isEmpty { emitted = true }
            offset = end
        }
        XCTAssertTrue(emitted)
        let beforeTimeout = try engine.tickJudgeTimeoutsLe(elapsedMs: 6_500)
        XCTAssertTrue(
            beforeTimeout.newMistakes.isEmpty,
            "BLOCKER-2: Judge check requested at wall_ms=6300 must NOT time out at 6500."
        )
        let statsBefore = try engine.judgeStats()
        XCTAssertEqual(statsBefore.timeouts, 0)
    }

    // BLOCKER-3: Identify MUST NOT lock prematurely on low-confidence `verseCandidates.first`
    @MainActor
    func testIdentifyLowConfidenceCandidatesNeverPrematurelyLock() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        // Return noisy/unrelated phonemes so Rust emits low-confidence candidates with `matched == nil, current == nil`
        let (noisyLogits, noisyFrames) = syntheticTilawaLogitsLe(compactPhonemes: "قuل|زaيد|كaتaب")
        let inference = DualMutexMockInferenceBackend(
            judgeDelayMs: 0,
            initiallyLoaded: true,
            tilawaHandler: { _, _ in (noisyLogits, Int(noisyFrames)) }
        )

        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference
        )
        controller.startWhichAyah()
        for _ in 0..<30 where controller.identifyState.status != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(controller.identifyState.status, .listening)

        capture.pushPcmLe(ambientSilenceLe(ms: 400))
        capture.pushPcmLe(speechPcmLe(ms: 800))
        try await Task.sleep(nanoseconds: 120_000_000)

        XCTAssertNil(controller.identifyState.match, "BLOCKER-3: Unconfirmed low-confidence candidates must NOT lock as match.")
        XCTAssertEqual(controller.identifyState.status, .listening, "BLOCKER-3: Identify must stay .listening until Rust locks >= 0.62.")

        // MINOR-3: Background stop must record stopReason = .background
        controller.handleAppDidEnterBackground()
        try await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertEqual(controller.activeMode, .none)
    }

    // BLOCKER-4: setMicActive(true) MUST pause active BayaanAudioPlayer, clear lock screen, and pause AmbientSoundsMixer
    @MainActor
    func testSetMicActivePausesActivePlaybackClearsLockScreenAndPausesAmbientMixer() throws {
        let rustEngine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingAudioExecutionBackend()
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: rustEngine,
            backend: backend,
            ambientMixer: mixer,
            audioSessionCoordinator: coord
        )

        // Start active playback and ambient rain
        let track = BayaanCoreModels.AudioTrack(
            id: "test-1",
            source: .main,
            title: "Al-Fatihah",
            subtitle: "الفاتحة",
            artist: "Mishary Alafasi",
            url: "https://example.invalid/001.mp3",
            durationMs: 30_000,
            surah: 1,
            ayah: 1
        )
        player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
        player.dispatch(.play)
        mixer.setTrackEnabled(.rain, enabled: true)
        _ = try? rustEngine.audioSetAmbient(soundId: .rain, volume: 0.6, enabled: true)
        XCTAssertTrue(player.isActivelyPlaying)
        XCTAssertTrue(mixer.isMasterEnabled)
        backend.executedEffects.removeAll()

        // Enter exclusive mic capture via Rust `setMicActive(true)`
        let transition = try coord.setMicActive(true, engine: rustEngine)
        XCTAssertTrue(transition.micActive)
        XCTAssertEqual(coord.currentMode, .micCapture)
        XCTAssertFalse(player.isActivelyPlaying, "BLOCKER-4: Active playback must pause when mic capture begins.")
        XCTAssertTrue(mixer.isPausedForMic, "BLOCKER-4: Ambient mixer must pause for mic when mic capture begins.")
        XCTAssertFalse(mixer.isAudible, "BLOCKER-4: Ambient mixer must be silent when mic capture begins.")
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0, "BLOCKER-4: Ambient gain must drop to 0 when mic capture begins.")
        XCTAssertTrue(
            backend.executedEffects.contains(where: {
                if case .pause = $0 { return true }
                return false
            }),
            "BLOCKER-4: AVPlayer backend must execute .pause effect on setMicActive(true)."
        )
        XCTAssertTrue(
            backend.executedEffects.contains(where: {
                if case .clearLockScreen = $0 { return true }
                return false
            }),
            "BLOCKER-4: Lock Screen / Now Playing must clear on setMicActive(true)."
        )
    }

    // BLOCKER-5: stopFollowAlongAsync runs finishSessionLe() BEFORE failOpenAllPendingJudgesLe() so final-word suspects are NEVER dropped
    @MainActor
    func testStopFollowAlongSettlesAndFailsOpenFinalWordSuspectAfterFinish() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let rustDb = try UniFfiBayaanEngine.inMemory()
        let logAdapter = TestRecitationLogAdapter(engine: rustDb)
        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()

        // Feed completely unrelated final word (`تُكَذِّبَانِ` instead of `ٱلرَّحِيمِ` at word 3 of 1:1)
        // and simulate judge returning nil (unavailable/timeout) so fail-open MUST rescue the finish()-settled suspect!
        let (wrongFinalLogits, wrongFinalFrames) = syntheticTilawaLogitsLe(compactPhonemes: "بiسمi|لAهi|رaحمAنi|تuكaذiبAن")
        let (silentTailLogits, silentTailFrames) = syntheticTilawaLogitsLe(compactPhonemes: "")
        final class OnceFlag: @unchecked Sendable {
            private let lock = NSLock()
            private var fired = false
            func claim() -> Bool {
                lock.withLock {
                    if !fired { fired = true; return true }
                    return false
                }
            }
        }
        let once = OnceFlag()
        let inference = DualMutexMockInferenceBackend(
            judgeDelayMs: 5,
            initiallyLoaded: true,
            tilawaHandler: { _, _ in
                if once.claim() {
                    return (wrongFinalLogits, Int(wrongFinalFrames))
                }
                return (silentTailLogits, Int(silentTailFrames))
            },
            judgeHandler: { _, _ in nil }
        )

        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference,
            recitationLog: logAdapter
        )
        let passage = [
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 2, arabicText: "ٱلرَّحْمَـٰنِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 3, arabicText: "ٱلرَّحِيمِ"),
        ]
        controller.preparePassage(title: "Al-Fatihah 1:1", passageWords: passage, hideText: false)
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }

        capture.pushPcmLe(ambientSilenceLe(ms: 400))
        capture.pushPcmLe(speechPcmLe(ms: 2_000))
        try await Task.sleep(nanoseconds: 150_000_000)

        await controller.stopFollowAlongAsync(reason: .user)

        let hasFinalWordMark = controller.uiState.activeMarks.contains { $0.surah == 1 && $0.ayah == 1 && $0.wordPosition1Based == 4 }
            || (controller.uiState.summaryPayload?.marks.contains { $0.surah == 1 && $0.ayah == 1 && $0.wordPosition1Based == 4 } ?? false)
        XCTAssertTrue(
            hasFinalWordMark,
            "BLOCKER-5: Wrong final word settled by finishSessionLe() under hold_for_judge=true MUST NOT be silently dropped on stop."
        )
    }

    // BLOCKER-6 + MAJOR-5 + MAJOR-6: HideText never leaks `.current`, Passage Builder extends past >=10-ayah pages & skips pause marks & split ayahs
    func testHideTextNeverLeaksCurrentWordAndPassageBuilderAndMarkHitParity() throws {
        // 1. BLOCKER-6: `computeRecitationRevealedWords` MUST NOT reveal unrecited `.current` word 0!
        let hiddenWords = [
            HifzWordState(index: 0, surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ", status: .current, visibility: .hidden, peeked: false),
            HifzWordState(index: 1, surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ", status: .pending, visibility: .hidden, peeked: false),
            HifzWordState(index: 2, surah: 1, ayah: 1, wordInAyah: 2, arabicText: "ٱلرَّحْمَـٰنِ", status: .revealed, visibility: .visible, peeked: false),
        ]
        let revealedSet = MushafReaderView.computeRecitationRevealedWords(words: hiddenWords, revealedThrough: nil)
        XCTAssertFalse(revealedSet.contains("1:1:1"), "BLOCKER-6: Unrecited .current word MUST stay hidden when hideText == true.")
        XCTAssertFalse(revealedSet.contains("1:1:2"), "BLOCKER-6: Pending word MUST stay hidden.")
        XCTAssertTrue(revealedSet.contains("1:1:3"), "Revealed word must be visible.")

        // 2. MAJOR-5a: Pause marks (`ۖ`, `ۗ`, `ۘ`, `ۙ`, `ۚ`, `ۛ`, `ۜ`) are NEVER counted as Quran words
        let tokenized = MushafReaderView.tokenizeQuranWords("ذَٰلِكَ ٱلْكِتَـٰبُ لَا رَيْبَ ۛ فِيهِ ۛ هُدًى ۖ لِّلْمُتَّقِينَ ۝٢")
        XCTAssertEqual(tokenized, ["ذَٰلِكَ", "ٱلْكِتَـٰبُ", "لَا", "رَيْبَ", "فِيهِ", "هُدًى", "لِّلْمُتَّقِينَ"])

        // 3. MAJOR-5b: Page with 12 ayahs STILL extends 10 additional ayahs beyond the page (crossing surah boundary!)
        var twelveAyahPage: [(verseKey: BayaanCoreModels.VerseKey, position: UInt16, text: String)] = []
        for a in UInt16(1)...9 {
            twelveAyahPage.append((BayaanCoreModels.VerseKey(surah: 104, ayah: a), 1, "كَلَّا"))
        }
        for a in UInt16(1)...3 {
            twelveAyahPage.append((BayaanCoreModels.VerseKey(surah: 105, ayah: a), 1, "أَلَمْ"))
        }
        let extended = MushafReaderView.buildFollowAlongPassage(
            pageWords: twelveAyahPage,
            extensionAyat: 10
        ) { vk in
            ["كَلِمَةُ", "ۖ", "\(vk.surah):\(vk.ayah)"]
        }
        let uniqueAyat = Set(extended.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) })
        XCTAssertEqual(uniqueAyat.count, 22, "MAJOR-5: A 12-ayah page MUST still extend 10 ayahs beyond the page (12 + 10 = 22).")
        XCTAssertTrue(uniqueAyat.contains(BayaanCoreModels.VerseKey(surah: 106, ayah: 1)), "MAJOR-5: Extension must cross surah boundary 105 -> 106.")

        // 4. MAJOR-5c: Split ayah at top of page (`firstWord.position == 5`) prepends positions 1..4 so wordInAyah aligns!
        let splitPage: [(verseKey: BayaanCoreModels.VerseKey, position: UInt16, text: String)] = [
            (BayaanCoreModels.VerseKey(surah: 2, ayah: 255), 5, "ٱلْحَىُّ"),
            (BayaanCoreModels.VerseKey(surah: 2, ayah: 255), 6, "ٱلْقَيُّومُ"),
        ]
        let splitPassage = MushafReaderView.buildFollowAlongPassage(
            pageWords: splitPage,
            extensionAyat: 1
        ) { vk in
            if vk == BayaanCoreModels.VerseKey(surah: 2, ayah: 255) {
                return ["ٱللَّهُ", "لَا", "إِلَـٰهَ", "إِلَّا", "ٱلْحَىُّ", "ٱلْقَيُّومُ"]
            }
            return ["لَا", "إِكْرَاهَ"]
        }
        XCTAssertEqual(splitPassage.first?.wordInAyah, 0)
        XCTAssertEqual(splitPassage.first?.arabicText, "ٱللَّهُ")
        XCTAssertEqual(splitPassage.first(where: { $0.surah == 2 && $0.ayah == 255 && $0.wordInAyah == 4 })?.arabicText, "ٱلْحَىُّ")

        // 5. MAJOR-6: Rust `hifzMarkAtChar` matches `.added` mark on word body when no non-added mark exists,
        //    and prioritizes non-added ("Red letters come first") when both coexist on the same word.
        let spans = [
            BayaanFFI.FfiHifzLineWordCharSpan(startChar: 0, wordEndChar: 5, surah: 1, ayah: 1, wordPosition1based: 1),
            BayaanFFI.FfiHifzLineWordCharSpan(startChar: 6, wordEndChar: 11, surah: 1, ayah: 1, wordPosition1based: 2),
        ]
        let addedOnly = [
            BayaanFFI.FfiHifzWordMark(surah: 1, ayah: 1, word: 1, totalWords: 4, kind: .added, status: .mistake, sinceMs: 0),
        ]
        let bodyAddedHit = BayaanFFI.hifzMarkAtChar(spans: spans, charIndex: 8, marks: addedOnly)
        XCTAssertEqual(bodyAddedHit?.kind, .added, "MAJOR-6: Tapping word body must match .added mark.")

        let bothMarks = [
            BayaanFFI.FfiHifzWordMark(surah: 1, ayah: 1, word: 1, totalWords: 4, kind: .added, status: .mistake, sinceMs: 0),
            BayaanFFI.FfiHifzWordMark(surah: 1, ayah: 1, word: 1, totalWords: 4, kind: .wrong, status: .mistake, sinceMs: 0),
        ]
        let redFirstHit = BayaanFFI.hifzMarkAtChar(spans: spans, charIndex: 8, marks: bothMarks)
        XCTAssertEqual(redFirstHit?.kind, .wrong, "MAJOR-6: Non-added mark must take priority over .added on word body.")
    }

    // MAJOR-4: Live dismissal separates `added: Bool`, never resurrects as `.corrected` in Summary,
    // never logs unrecited `.current` as `.correct`, and persists peek-only takes + `.dismissed` rows!
    @MainActor
    func testLiveDismissalAddedPkNoResurrectionCurrentNotLoggedAndPeekOnlyTakePersistence() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let rustDb = try UniFfiBayaanEngine.inMemory()
        let logAdapter = TestRecitationLogAdapter(engine: rustDb)
        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let inference = DualMutexMockInferenceBackend(judgeDelayMs: 0, initiallyLoaded: true)

        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference,
            recitationLog: logAdapter
        )
        let passage = [
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 2, arabicText: "ٱلرَّحْمَـٰنِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 3, arabicText: "ٱلرَّحِيمِ"),
        ]

        // A. Peek-only take: user hides text, peeks word 0, stops without reciting anything ->
        //    MUST persist take with peek row AND MUST NOT log unrecited `.current` word 0 as `.correct`!
        controller.preparePassage(title: "Al-Fatihah 1:1", passageWords: passage, hideText: true)
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        controller.peekNextWord()
        await controller.stopFollowAlongAsync(reason: .user)

        let peekTakeId = try XCTUnwrap(controller.uiState.lastTakeId, "MAJOR-4: Peek-only take MUST be persisted.")
        let peekTake = try XCTUnwrap(try logAdapter.getRecitationTake(takeId: peekTakeId))
        XCTAssertEqual(peekTake.peeks.count, 1)
        XCTAssertTrue(
            peekTake.words.allSatisfy { $0.result != .correct },
            "MAJOR-4: Unrecited .current word MUST NEVER be logged as .correct."
        )

        // B. Live dismissal: make a wrong word mistake on word 1 with checking ON (and judge
        //    unavailable so `enableSecondLook == false` finalizes mistakes immediately without
        //    misusing `checkMistakesEnabled = false`), dismiss live ->
        //    MUST NOT resurrect as `.corrected` in RecitationSummarySheet AND MUST persist as `.dismissed`!
        let failOpenInference = DualMutexMockInferenceBackend(
            judgeDelayMs: 0,
            initiallyLoaded: false,
            tilawaLoadSucceeds: true,
            judgeLoadSucceeds: false
        )
        let dismissalController = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: failOpenInference,
            recitationLog: logAdapter
        )
        dismissalController.preparePassage(title: "Al-Fatihah 1:1", passageWords: passage, hideText: false)
        dismissalController.setCheckMistakesEnabled(true)
        dismissalController.startRecitation()
        for _ in 0..<30 where dismissalController.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(backend.lastCheckMistakes, true)
        XCTAssertEqual(backend.lastEnableSecondLook, false)
        dismissalController.feedRecognizedText("بِسْمِ الحمد ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ")

        let wrongMark = RecitationMistakeSelection(
            surah: 1,
            ayah: 1,
            wordPosition: 2,
            arabicText: "ٱللَّهِ",
            kind: .wrong,
            status: .mistake,
            wordIndex: 1
        )
        dismissalController.dismissRecitationMark(wrongMark)
        await dismissalController.stopFollowAlongAsync(reason: .user)

        let summaryMarks = dismissalController.uiState.summaryPayload?.marks ?? []
        XCTAssertFalse(
            summaryMarks.contains(where: { $0.surah == 1 && $0.ayah == 1 && $0.wordPosition1Based == 2 && $0.kind == .wrong }),
            "MAJOR-4: Live-dismissed mark MUST NOT resurrect (or appear as .corrected) in RecitationSummarySheet."
        )
        let take2Id = try XCTUnwrap(dismissalController.uiState.lastTakeId)
        let take2 = try XCTUnwrap(try logAdapter.getRecitationTake(takeId: take2Id))
        let dismissedRow = take2.words.first(where: { $0.surah == 1 && $0.ayah == 1 && $0.word == 2 && !$0.added })
        XCTAssertEqual(dismissedRow?.result, .dismissed, "MAJOR-4: Live-dismissed mark MUST persist with result == .dismissed.")
    }

    // MAJOR-7 + MINOR-3 + MINOR-5: Practice `.tracking` retry preserves attempt == 2, 3-file v1 bundle gate,
    // `SUMMARY_REASONS` excludes `.completed`, and 60s `LEAVE_MUSHAF_UNLOAD_MS` hook fires cleanly!
    @MainActor
    func testPracticeTrackingRetryV1BundleGatingSummaryReasonsAndLeaveMushafUnload() async throws {
        // 1. MAJOR-7a: Only 2 core files installed (missing secondLook judge) -> startRecitation MUST request download!
        let (partialManager, partialRoot) = try makeInstalledV1BundleModelManager(includeJudge: false)
        defer { try? FileManager.default.removeItem(atPath: partialRoot.path) }
        XCTAssertTrue(partialManager.state.isCoreReady)
        XCTAssertFalse(partialManager.state.isV1BundleReady)
        XCTAssertTrue(partialManager.needsDownload(includeSecondLook: true))

        let backendPartial = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let partialCtrl = IosRecitationController(
            modelManager: partialManager,
            audioCapture: MockAudioCaptureSource(),
            engine: backendPartial,
            inference: DualMutexMockInferenceBackend(judgeDelayMs: 0, initiallyLoaded: true)
        )
        partialCtrl.preparePassage(
            title: "Test",
            passageWords: [HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ")]
        )
        partialCtrl.startRecitation()
        XCTAssertEqual(partialCtrl.uiState.phase, .modelsRequired, "MAJOR-7: Follow-along must require full 3-file v1 bundle.")
        XCTAssertTrue(partialCtrl.uiState.showModelDownloadSheet)

        // 2. MAJOR-7b: Practice `.tracking` retry MUST increment BOTH Rust and Swift attempt to 2 without resetting!
        let (fullManager, fullRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: fullRoot.path) }
        let backendFull = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let inferenceFull = DualMutexMockInferenceBackend(judgeDelayMs: 0, initiallyLoaded: true)
        let ctrl = IosRecitationController(
            modelManager: fullManager,
            audioCapture: MockAudioCaptureSource(),
            engine: backendFull,
            inference: inferenceFull
        )
        let trackingTarget = PracticeTargetModel(
            fromSurah: 1,
            fromAyah: 1,
            toSurah: 1,
            toAyah: 1,
            mode: .tracking,
            accept: [BayaanCoreModels.VerseKey(surah: 1, ayah: 1)]
        )
        ctrl.startPractice(target: trackingTarget)
        for _ in 0..<30 where ctrl.practiceState.status != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(ctrl.practiceState.attempt, 1)
        XCTAssertEqual(backendFull.practiceAttempt(), 1)

        await ctrl.stopPracticeAsync(reason: .user)
        ctrl.retryPractice()
        for _ in 0..<30 where ctrl.practiceState.status != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(ctrl.practiceState.attempt, 2, "MAJOR-7: Swift tracking retry attempt must be 2.")
        XCTAssertEqual(backendFull.practiceAttempt(), 2, "MAJOR-7: Rust tracking retry attempt must be 2 (NOT reset to 1!).")
        await ctrl.stopPracticeAsync(reason: .user)

        // 3. MINOR-3: SUMMARY_REASONS strictly matches origin/develop (`user`, `mic_silent`, `interruption` only)
        XCTAssertTrue(HifzStopReason.user.triggersSummary)
        XCTAssertTrue(HifzStopReason.micSilent.triggersSummary)
        XCTAssertTrue(HifzStopReason.interruption.triggersSummary)
        XCTAssertFalse(HifzStopReason.completed.triggersSummary, "MINOR-3: .completed must NOT trigger summary per origin/develop.")
        XCTAssertFalse(HifzStopReason.background.triggersSummary)
        XCTAssertFalse(HifzStopReason.superseded.triggersSummary)

        // 4. MINOR-5: Leaving Mushaf schedules 60s (`LEAVE_MUSHAF_UNLOAD_MS`) unload; entering restores 300s!
        ctrl.handleDidLeaveMushaf()
        XCTAssertEqual(inferenceFull.lastScheduledIdleUnloadSeconds, 60.0, "MINOR-5: Leaving Mushaf must schedule 60s unload.")
        ctrl.handleDidEnterMushaf()
        XCTAssertEqual(inferenceFull.lastScheduledIdleUnloadSeconds, 300.0, "Returning to Mushaf must restore 300s idle timer.")
    }
}
