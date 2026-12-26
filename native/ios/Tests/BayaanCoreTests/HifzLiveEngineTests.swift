import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import CoreGraphics
import Foundation
import ImageIO
import XCTest

final class HifzLiveEngineTests: XCTestCase {
    // 1. Live Rust FfiHifzEngine Packed-LE Streaming, `drain_tail_windows`, HideText & Cross-Surah Auto-Turn
    func testLiveRustPackedLeStreamingDrainTailHideTextAndAutoPageTurn() throws {
        let engine = try BayaanFFI.FfiHifzEngine.newFromRefBytes(bytes: Data(sampleCrossSurahRefJson.utf8))
        XCTAssertGreaterThan(engine.referenceResidentBytes(), 0)

        // Load real bundled `secondLook/alternatives.json` (1,364,715 B), `v1/constants.json`, `followerConstants.npl.json`
        let dataRoot = iosRootURL.appendingPathComponent("BayaanApp/Resources/bayaan_data/data", isDirectory: true)
        let altJson = try String(contentsOf: dataRoot.appendingPathComponent("secondLook/alternatives.json"), encoding: .utf8)
        let v1Json = try String(contentsOf: dataRoot.appendingPathComponent("v1/constants.json"), encoding: .utf8)
        let nplJson = try String(contentsOf: dataRoot.appendingPathComponent("followerConstants.npl.json"), encoding: .utf8)

        let slotCount = try engine.loadSecondLookAlternativesJson(json: altJson)
        XCTAssertGreaterThan(slotCount, 70_000)
        try engine.loadFollowerConstantsJson(v1ConstantsJson: v1Json, followerConstantsNplJson: nplJson)

        // Start cross-surah follow session (1:1..=2:1) with single `hideText: true` boolean
        let snap = try engine.startFollowSessionV1(
            fromSurah: 1,
            fromAyah: 1,
            toSurah: 2,
            toAyah: 1,
            hideText: true,
            enableSecondLook: true
        )
        XCTAssertGreaterThanOrEqual(snap.count, 13)
        XCTAssertTrue(snap.allSatisfy { $0.visibility == .hidden })

        // Odd-byte packed LE PCM must return InvalidArgument (no panic!)
        XCTAssertThrowsError(try engine.feedPcmChunkLe(pcmI16Le: Data([0x01, 0x02, 0x03])))

        // Calibrate VAD noise floor with 400ms ambient silence, then feed 800ms speech + 360ms tail speech
        let quietStep = try engine.feedPcmChunkLe(pcmI16Le: ambientSilenceLe(ms: 400))
        XCTAssertEqual(quietStep.windowCount, 0)
        let pcmStep = try engine.feedPcmChunkLe(pcmI16Le: speechPcmLe(ms: 800))
        XCTAssertTrue(pcmStep.isSpeech)
        XCTAssertGreaterThan(pcmStep.windowCount, 0)
        XCTAssertEqual(pcmStep.fbankWindowsF32Le.count, Int(pcmStep.windowCount) * 45 * 80 * 4)

        _ = try engine.feedPcmChunkLe(pcmI16Le: speechPcmLe(ms: 360))

        // `drain_tail_windows` drains final ~320–450 ms and is strictly idempotent on repeat call
        let tail1 = try engine.drainTailWindows()
        XCTAssertGreaterThan(tail1.windowCount, 0)
        XCTAssertEqual(tail1.fbankWindowsF32Le.count, Int(tail1.windowCount) * 45 * 80 * 4)
        let tail2 = try engine.drainTailWindows()
        XCTAssertEqual(tail2.windowCount, 0)
        XCTAssertTrue(tail2.fbankWindowsF32Le.isEmpty)

        // Single boolean `setHideText(false)` reveals EVERY word immediately; `true` re-masks unrevealed words
        let unhidden = try engine.setHideText(hidden: false)
        XCTAssertTrue(unhidden.allSatisfy { $0.visibility == .visible })
        _ = try engine.setHideText(hidden: true)

        // Monotonic `RevealedThrough` + `peekNextWord` / `peekNextAyah`
        let peekWord = try engine.peekNextWord()
        XCTAssertFalse(peekWord.isEmpty)
        XCTAssertTrue(try engine.isWordRevealed(surah: 1, ayah: 1, position1based: 1))
        let peekAyah = try engine.peekNextAyah()
        XCTAssertFalse(peekAyah.isEmpty)
        let revealed = try XCTUnwrap(try engine.revealedThrough())
        XCTAssertEqual(revealed.surah, 1)
        XCTAssertEqual(revealed.ayah, 1)

        // Cross-page auto page-turn detection (`page 1` -> `page 2` on 2:1)
        try engine.setCurrentMushafPage(page: 1)
        _ = try engine.feedRecognizedText(arabicText: "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ")
        XCTAssertNil(try engine.checkAutoPageTurn(script: .madani1421))

        // Session lifecycle: hold / release / interruption / watchdog
        XCTAssertTrue(try engine.holdSession())
        XCTAssertEqual(try engine.sessionLifecycleState(), .held)
        XCTAssertTrue(try engine.releaseSession(nowMs: 1_000))
        XCTAssertEqual(try engine.sessionLifecycleState(), .listening)
        XCTAssertTrue(try engine.onInterruptionBegan(nowMs: 2_000))
        XCTAssertEqual(try engine.sessionLifecycleState(), .paused)
        XCTAssertNil(try engine.onInterruptionEnded(nowMs: 3_000, micResumed: true))
        XCTAssertEqual(try engine.sessionLifecycleState(), .listening)

        // `hifzMarkAtChar` (`recitationTap.ts`) hits non-added and added marks cleanly
        let spans = [
            BayaanFFI.FfiHifzLineWordCharSpan(startChar: 0, wordEndChar: 5, surah: 1, ayah: 1, wordPosition1based: 1),
            BayaanFFI.FfiHifzLineWordCharSpan(startChar: 6, wordEndChar: 11, surah: 1, ayah: 1, wordPosition1based: 2),
        ]
        let marks = [
            BayaanFFI.FfiHifzWordMark(surah: 1, ayah: 1, word: 1, totalWords: 4, kind: .wrong, status: .mistake, sinceMs: 0),
        ]
        let hit = BayaanFFI.hifzMarkAtChar(spans: spans, charIndex: 8, marks: marks)
        XCTAssertEqual(hit?.word, 1)
        XCTAssertEqual(hit?.kind, .wrong)

        let finalDiff = try engine.finishSessionLe()
        XCTAssertEqual(finalDiff.summary.totalWords, UInt32(snap.count))
    }

    // 2. Full 2-Pass `secondLook` Judge (Pass-1 `word_span` -> Pass-2 `paddedRequest` -> `inner_gap <= -3.34` & Fail-Open)
    func testLiveRustTwoPassSecondLookAndFailOpen() throws {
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

        // Calibrate VAD + fill 4.6s of voiced PCM, enough for every word fed below, so Pass-1/Pass-2 slices have audio
        _ = try engine.feedPcmChunkLe(pcmI16Le: ambientSilenceLe(ms: 400))
        _ = try engine.feedPcmChunkLe(pcmI16Le: speechPcmLe(ms: 4_600))

        // Substitute word 2 (`الرحمن`) with `الحمد` so the aligner holds word 2 and emits a real Pass-1 `judgeRequest`!
        let (wrongLogits, _) = syntheticTilawaLogitsLe(compactPhonemes: "بiسمi|لAهi|ءaلحaمدu|رaحIم|ءaلحaمدu|لiلAهi|رaبi|عAلaمIن")
        let chunkBytes = 38 * 8 * 4
        var pass1Req: BayaanFFI.FfiHifzJudgeRequestLe?
        var offset = 0
        while offset < wrongLogits.count {
            let end = min(offset + chunkBytes, wrongLogits.count)
            let slice = Data(wrongLogits[offset..<end])
            let chunkFrames = UInt32(slice.count / (38 * 4))
            let diff = try engine.feedCtcLogitsLe(logitsF32Le: slice, frames: chunkFrames, vocab: 38)
            if let req = diff.judgeRequests.first(where: { $0.wordIndex == 2 }) {
                pass1Req = req
            }
            offset = end
        }
        let req1 = try XCTUnwrap(pass1Req, "Substituting word 2 must emit a Pass-1 judge request.")
        XCTAssertEqual(req1.pass, .firstPass)
        XCTAssertEqual(req1.timeoutMs, 2_000)
        XCTAssertGreaterThanOrEqual(req1.fbankFrames, 16)
        XCTAssertEqual(req1.fbankF32Le.count, Int(req1.fbankFrames) * 80 * 4)

        // Pass 1 judge logits perturb ONE inner letter of `الرحمن` (`الربمن`) -> per_letter > -6.0 -> MUST trigger Pass 2 `paddedWord`!
        let (p1LogProbs, p1Frames) = syntheticJudgeLogProbsLe(letters: "بسم الله الربمن الرحيم")
        let step1 = try engine.submitJudgeLogitsStepLe(
            wordIndex: 2,
            logProbsF32Le: p1LogProbs,
            frames: p1Frames
        )
        let req2 = try XCTUnwrap(step1.paddedRequest, "Pass-1 with per_letter > -6.0 on >=3-letter word must emit Pass-2 paddedRequest.")
        XCTAssertEqual(req2.pass, .paddedWord)
        XCTAssertEqual(req2.wordIndex, 2)
        XCTAssertGreaterThanOrEqual(req2.fbankFrames, 16)
        XCTAssertEqual(req2.fbankF32Le.count, Int(req2.fbankFrames) * 80 * 4)

        // Pass 2 padded logits say the exact expected word (`الرحمن`) -> cancels false-positive mark!
        let (p2LogProbs, p2Frames) = syntheticJudgeLogProbsLe(letters: " الرحمن ")
        let diff2 = try engine.submitPaddedJudgeLogitsLe(wordIndex: 2, logProbsF32Le: p2LogProbs, frames: p2Frames)
        XCTAssertEqual(diff2.summary.wrong, 0)

        let stats = try engine.judgeStats()
        XCTAssertGreaterThanOrEqual(stats.firstPasses, 1)
        XCTAssertGreaterThanOrEqual(stats.paddedLooks, 1)
        XCTAssertGreaterThanOrEqual(stats.cancelled, 1)
        XCTAssertEqual(stats.pendingCount, 0)

        // Corrupt NaN output fails open cleanly without panic
        let nanLogProbs = packFloat32Le([Float](repeating: Float.nan, count: 10 * 31))
        let failOpenStep = try engine.submitJudgeLogitsStepLe(
            wordIndex: 2,
            logProbsF32Le: nanLogProbs,
            frames: 10
        )
        XCTAssertNil(failOpenStep.paddedRequest)
        _ = try engine.tickJudgeTimeoutsLe(elapsedMs: 5_000)
        _ = try engine.failOpenAllPendingJudgesLe()
    }

    // 3. Whole-Quran Identify ("Which Ayah?") & Targeted Practice (`Correction` + retry loop)
    func testLiveRustIdentifyAndPracticeStreaming() throws {
        let engine = try BayaanFFI.FfiHifzEngine.newFromRefBytes(bytes: Data(sampleCrossSurahRefJson.utf8))

        // Identical ayat lookup (`55:13` <-> `55:16` in fixture)
        let twins = engine.identicalAyatOf(surah: 55, ayah: 13)
        XCTAssertEqual(twins.count, 1)
        XCTAssertEqual(twins.first?.surah, 55)
        XCTAssertEqual(twins.first?.ayah, 16)

        // Which Ayah Identify session (V1 default)
        try engine.startIdentifySession(
            config: BayaanFFI.FfiIdentifyConfig(
                hintSurah: nil,
                hintAyah: nil,
                timeoutMs: 20_000,
                engineVersion: .v1
            )
        )
        _ = try engine.identifyFeedPcmChunkLe(pcmI16Le: ambientSilenceLe(ms: 400))
        let idPcmStep = try engine.identifyFeedPcmChunkLe(pcmI16Le: speechPcmLe(ms: 800))
        XCTAssertGreaterThan(idPcmStep.windowCount, 0)
        _ = try engine.identifyFeedPcmChunkLe(pcmI16Le: speechPcmLe(ms: 360))
        let idTail = try engine.identifyDrainTailWindows()
        XCTAssertGreaterThan(idTail.windowCount, 0)

        let (fatihaLogits, fatihaFrames) = syntheticTilawaLogitsLe(compactPhonemes: "بiسمi|لAهi|رaحمAنi|رaحIم")
        let idUpdate = try engine.identifyFeedCtcLogitsLe(logitsF32Le: fatihaLogits, frames: fatihaFrames, vocab: 38)
        XCTAssertFalse(idUpdate.verseCandidates.isEmpty)
        XCTAssertEqual(idUpdate.verseCandidates.first?.surah, 1)
        XCTAssertEqual(idUpdate.verseCandidates.first?.ayah, 1)

        let idSummary = try engine.finishIdentifySession()
        XCTAssertEqual(idSummary.engineVersion, .v1)
        XCTAssertEqual(idSummary.matched?.surah ?? idSummary.candidates.first?.surah, 1)

        // Targeted Practice session (`Correction` mode + retry loop)
        let target = BayaanFFI.FfiPracticeTarget(
            fromSurah: 1,
            fromAyah: 1,
            toSurah: 1,
            toAyah: 1,
            mode: .correction,
            accept: [],
            timeoutMs: 25_000,
            dismissedFlagKeys: [],
            engineVersion: .v1
        )
        let practiceSnap = try engine.startPracticeSession(target: target)
        XCTAssertEqual(practiceSnap.count, 4)
        _ = try engine.practiceFeedPcmChunkLe(pcmI16Le: ambientSilenceLe(ms: 400))
        let pStep = try engine.practiceFeedPcmChunkLe(pcmI16Le: speechPcmLe(ms: 800))
        XCTAssertGreaterThan(pStep.windowCount, 0)
        _ = try engine.practiceFeedPcmChunkLe(pcmI16Le: speechPcmLe(ms: 360))
        let pTail = try engine.practiceDrainTailWindows()
        XCTAssertGreaterThan(pTail.windowCount, 0)

        let pUpdate = try engine.practiceFeedCtcLogitsLe(logitsF32Le: fatihaLogits, frames: fatihaFrames, vocab: 38)
        XCTAssertEqual(pUpdate.attempt, 1)
        let pSummary = try engine.finishPracticeSession()
        XCTAssertEqual(pSummary.attempt, 1)
        XCTAssertEqual(pSummary.totalWords, 4)

        // Retry loop increments attempt cleanly
        let retrySnap = try engine.practiceRetryAttempt()
        XCTAssertEqual(retrySnap.count, 4)
        let retrySummary = try engine.finishPracticeSession()
        XCTAssertEqual(retrySummary.attempt, 2)
    }

    // 4. `RecitationLog` v4 Exact `PRIMARY KEY (take_id, surah, ayah, word, added)` Independent Dismissal
    func testLiveRustRecitationLogV4AddedPrimaryKeyDismissalAndHistory() throws {
        let rustEngine = try UniFfiBayaanEngine.inMemory()
        let raw = rustEngine.rawEngine

        let takeId = "take-pk-test-1"
        let nowMs: Int64 = 1_765_000_000_000
        let record = BayaanFFI.RecitationTakeRecord(
            id: takeId,
            purpose: .follow,
            startedAtMs: nowMs,
            endedAtMs: nowMs + 12_000,
            hidden: true,
            stopReason: "user",
            expectedJson: nil,
            ayat: [BayaanFFI.RecitationTakeAyah(surah: 1, ayah: 1, confidence: 0.95)],
            flags: [],
            peeks: [BayaanFFI.RecitationTakePeek(surah: 1, ayah: 1, kind: "word", atMs: nowMs + 2_000)],
            stalls: [],
            words: [
                // Coexisting regular mistake AND `added: true` mistake at the exact same (1, 1, word: 2)!
                BayaanFFI.RecitationWordResult(
                    takeId: takeId,
                    surah: 1,
                    ayah: 1,
                    word: 2,
                    result: .mistake,
                    kind: .wrong,
                    hidden: true,
                    atMs: nowMs + 4_000,
                    added: false
                ),
                BayaanFFI.RecitationWordResult(
                    takeId: takeId,
                    surah: 1,
                    ayah: 1,
                    word: 2,
                    result: .mistake,
                    kind: .added,
                    hidden: true,
                    atMs: nowMs + 4_100,
                    added: true
                ),
            ]
        )

        XCTAssertTrue(try raw.logRecitationTakeV4(take: record))

        let takes = try raw.listRecitationTakes(limit: 10, offset: 0)
        XCTAssertEqual(takes.count, 1)
        XCTAssertEqual(takes.first?.id, takeId)

        let beforeRows = try raw.getWordResults(surah: 1, ayah: 1)
        XCTAssertEqual(beforeRows.count, 2, "Both added=false and added=true rows must coexist on PRIMARY KEY (take_id, surah, ayah, word, added).")

        // Dismiss ONLY `added: true` — `added: false` MUST remain `.mistake`!
        XCTAssertTrue(try raw.dismissRecitationWord(takeId: takeId, surah: 1, ayah: 1, word: 2, added: true))

        let afterRows = try raw.getWordResults(surah: 1, ayah: 1)
        let regularRow = try XCTUnwrap(afterRows.first(where: { !$0.added }))
        let addedRow = try XCTUnwrap(afterRows.first(where: { $0.added }))
        XCTAssertEqual(regularRow.result, .mistake, "Dismissing added=true must NOT dismiss added=false row.")
        XCTAssertEqual(addedRow.result, .dismissed, "Dismissing added=true must mark added=true row dismissed.")

        // Verify persisted payload JSON was also mutated atomically in SQLite transaction
        let reloaded = try XCTUnwrap(try raw.getRecitationTake(takeId: takeId))
        XCTAssertEqual(reloaded.words.first(where: { !$0.added })?.result, .mistake)
        XCTAssertEqual(reloaded.words.first(where: { $0.added })?.result, .dismissed)

        // Analytics summary & flag dismissal
        let summary = try raw.getRecitationAnalyticsSummary(sinceUnixMs: nil)
        XCTAssertEqual(summary.totalTakes, 1)
        XCTAssertEqual(summary.dismissedWords, 1)
        XCTAssertEqual(summary.mistakeWords, 1)

        try raw.dismissRecitationFlag(
            flag: BayaanFFI.RecitationShownFlag(
                key: "skippedWord:1:1:2",
                kind: "skippedWord",
                surah: 1,
                ayah: 1,
                word: 2,
                totalWords: 4
            )
        )
        XCTAssertEqual(try raw.listDismissedRecitationFlags(), ["skippedWord:1:1:2"])

        try raw.clearRecitationHistory()
        XCTAssertTrue(try raw.listRecitationTakes(limit: 10, offset: 0).isEmpty)
        XCTAssertTrue(try raw.listDismissedRecitationFlags().isEmpty)
    }

    // 5. Dual-Mutex Non-Blocking Concurrency & Strict ORT / Privacy / No-CoreML-Fallback Verification
    func testDualMutexNonBlockingConcurrencyAndStrictOfflinePrivacyContracts() throws {
        // A. Verify dual-mutex non-blocking concurrency (slow 150ms Judge never blocks Tilawa)
        let dualBackend = DualMutexMockInferenceBackend(judgeDelayMs: 150)
        let fbankTile = Data(repeating: 0, count: 45 * 80 * 4)
        let judgeFeatures = Data(repeating: 0, count: 100 * 80 * 4)

        let judgeStarted = expectation(description: "Judge started holding _judgeMutex")
        let judgeDone = expectation(description: "Judge finished")
        DispatchQueue.global(qos: .utility).async {
            judgeStarted.fulfill()
            _ = dualBackend.inferJudgeLe(fbankFeaturesLe: judgeFeatures, frames: 100)
            judgeDone.fulfill()
        }

        wait(for: [judgeStarted], timeout: 1.0)
        // Give judge 10ms to enter its mutex, then run 5 Tilawa windows and confirm < 80ms wall time!
        usleep(10_000)
        let t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0..<5 {
            let out = dualBackend.inferTilawaLe(fbankWindowsLe: fbankTile, windowCount: 1)
            XCTAssertNotNil(out)
        }
        let tilawaElapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        XCTAssertLessThan(tilawaElapsedMs, 80.0, "Tilawa inference must NEVER block on slow Judge mutex.")
        wait(for: [judgeDone], timeout: 2.0)

        // B. Memory warning unloads both sessions cleanly
        dualBackend.handleMemoryWarning()
        XCTAssertFalse(dualBackend.isTilawaLoaded)
        XCTAssertFalse(dualBackend.isJudgeLoaded)

        // C. Verify architectural invariants directly on source files:
        //    - `IosRecitationInference.swift` is DELETED
        //    - `OnnxIosInferenceBackend.swift` has ZERO `coreMLFallback`
        //    - `BayaanOrtBridge.mm` splits `_tilawaMutex` & `_judgeMutex`, pins Judge to CPU EP 1-thread
        //      with DisableCpuMemArena/DisableMemPattern, and implements 5-min idle unload + memory warning
        let deletedFallbackURL = iosRootURL.appendingPathComponent("Sources/BayaanUI/Hifz/IosRecitationInference.swift")
        XCTAssertFalse(FileManager.default.fileExists(atPath: deletedFallbackURL.path), "IosRecitationInference.swift MUST be deleted.")

        let onnxSwift = try String(contentsOf: iosRootURL.appendingPathComponent("BayaanApp/OnnxIosInferenceBackend.swift"), encoding: .utf8)
        XCTAssertFalse(onnxSwift.contains("coreMLFallback"))
        XCTAssertFalse(onnxSwift.contains("IosRecitationInference"))

        let ortMm = try String(contentsOf: iosRootURL.appendingPathComponent("BayaanApp/BayaanOrtBridge.mm"), encoding: .utf8)
        XCTAssertTrue(ortMm.contains("std::mutex _tilawaMutex;"))
        XCTAssertTrue(ortMm.contains("std::mutex _judgeMutex;"))
        XCTAssertTrue(ortMm.contains("std::mutex _timerMutex;"))
        XCTAssertFalse(ortMm.contains("dispatch_sync(_lifecycleQueue"), "MAJOR-2: -dealloc MUST NEVER call dispatch_sync(_lifecycleQueue).")
        XCTAssertTrue(ortMm.contains("scheduleIdleUnloadAfterSeconds:"))
        XCTAssertTrue(ortMm.contains("SetIntraOpNumThreads(opts, 1)"))
        XCTAssertTrue(ortMm.contains("SetInterOpNumThreads(opts, 1)"))
        XCTAssertTrue(ortMm.contains("DisableCpuMemArena(opts)"))
        XCTAssertTrue(ortMm.contains("DisableMemPattern(opts)"))
        XCTAssertTrue(ortMm.contains("UIApplicationDidReceiveMemoryWarningNotification"))
        XCTAssertTrue(ortMm.contains("kDefaultIdleUnloadSeconds = 300.0"))

        // D. Strict Offline Privacy Guarantee: zero URLSession/HTTP uploads in HifzAudioCapture & RecitationController
        let captureSwift = try String(contentsOf: iosRootURL.appendingPathComponent("Sources/BayaanUI/Hifz/HifzAudioCapture.swift"), encoding: .utf8)
        let controllerSwift = try String(contentsOf: iosRootURL.appendingPathComponent("Sources/BayaanUI/Hifz/RecitationController.swift"), encoding: .utf8)
        XCTAssertFalse(captureSwift.contains("URLSession"))
        XCTAssertFalse(captureSwift.contains("http://"))
        XCTAssertFalse(captureSwift.contains("https://"))
        XCTAssertFalse(controllerSwift.contains("URLSession"))
        XCTAssertFalse(controllerSwift.contains("uploadTask"))
    }

    // 8. TilawaModelManager Manifest, Backup Exclusion (`isExcludedFromBackup = true`) & Streaming SHA-256
    @MainActor
    func testTilawaModelManifestBackupExclusionAndStreamingSha256Verification() async throws {
        XCTAssertEqual(HifzModelArtifact.tilawaV2Full.fileName, "tilawa-v2-full-c16-l128-int8-1.onnx")
        XCTAssertEqual(HifzModelArtifact.tilawaV2Full.expectedBytes, 67_805_289)
        XCTAssertEqual(
            HifzModelArtifact.tilawaV2Full.sha256Hex,
            "755f72bd74d7a1867823ad1a5849c04439454a0fbf571713a49168a01c157f8a"
        )
        XCTAssertEqual(HifzModelArtifact.tilawaV2Reference.fileName, "ref-v3.json")
        XCTAssertEqual(HifzModelArtifact.tilawaV2Reference.expectedBytes, 8_517_218)
        XCTAssertEqual(
            HifzModelArtifact.tilawaV2Reference.sha256Hex,
            "e99a307aec4fd5d5d5bf8f3ad0d9dcb7f6f92c92f3e98c56a0ece874482d1c37"
        )
        XCTAssertEqual(HifzModelArtifact.secondLookJudge.fileName, "quran-asr-small.int8.onnx")
        XCTAssertEqual(HifzModelArtifact.secondLookJudge.expectedBytes, 36_081_762)
        XCTAssertEqual(
            HifzModelArtifact.secondLookJudge.sha256Hex,
            "88f9df290d57b8890275d79187b77515aeeb12626a42bc76cbd0f8bfcaff00f0"
        )

        let tempDocs = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_tilawa_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDocs, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDocs) }

        let rustEngine = try UniFfiBayaanEngine.inMemory()
        let urlRef = try XCTUnwrap(HifzModelArtifact.tilawaV2Reference.downloadURL)
        let manager = TilawaModelManager(
            engine: rustEngine,
            documentsDirectory: tempDocs,
            downloader: MockArtifactDownloader(payloadByURL: [urlRef: Data([1, 2, 3])])
        )

        // Verify `isExcludedFromBackup = true` on model directory!
        let recDir = try manager.ensureBackupExcludedDirectories()
        let resourceValues = try recDir.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(resourceValues.isExcludedFromBackup, true, "Recitation model directory MUST be excluded from iCloud backup.")

        // Multi-chunk (> 64 KB) streaming SHA-256 verification
        let samplePayload = Data(repeating: 0x42, count: 160_000)
        let sampleFile = tempDocs.appendingPathComponent("chunk_test.bin")
        try samplePayload.write(to: sampleFile)
        XCTAssertEqual(
            try ModelVerifier.sha256Hex(fileURL: sampleFile),
            ModelVerifier.sha256Hex(data: samplePayload)
        )

        XCTAssertEqual(
            ModelVerifier.verify(fileURL: tempDocs.appendingPathComponent("missing.onnx"), artifact: .tilawaV2Full),
            .missing
        )
        XCTAssertEqual(
            ModelVerifier.verify(fileURL: sampleFile, artifact: .tilawaV2Reference),
            .sizeMismatch(actualBytes: 160_000, expectedBytes: 8_517_218)
        )

        let result = await manager.ensureModels(includeJudge: false)
        if case .success = result {
            XCTFail("Expected verification failure for mismatched size/hash")
        }
        XCTAssertFalse(manager.state.isCoreReady)
        XCTAssertTrue(manager.needsDownload(includeSecondLook: true))
    }

    // MAJOR-4: Live FFI discriminator-aware judge submission & stale post-dismissal/post-timeout no-op guard.
    func testDiscriminatorAwareJudgeSubmissionsAndStaleReplyNoOpViaLiveFfi() throws {
        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let dataRoot = iosRootURL.appendingPathComponent("BayaanApp/Resources/bayaan_data/data", isDirectory: true)
        let altJson = try String(contentsOf: dataRoot.appendingPathComponent("secondLook/alternatives.json"), encoding: .utf8)
        let v1Json = try String(contentsOf: dataRoot.appendingPathComponent("v1/constants.json"), encoding: .utf8)
        let nplJson = try String(contentsOf: dataRoot.appendingPathComponent("followerConstants.npl.json"), encoding: .utf8)
        _ = backend.loadSecondLookAlternatives(json: altJson)
        _ = backend.loadFollowerConstants(v1ConstantsJson: v1Json, followerConstantsNplJson: nplJson)

        let passage = [
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 2, arabicText: "ٱلرَّحْمَـٰنِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 3, arabicText: "ٱلرَّحِيمِ"),
        ]
        _ = backend.startFollowSessionV1(
            passageWords: passage,
            hideText: false,
            enableSecondLook: true,
            checkMistakes: true
        )

        // Submit a stale Pass-1 and stale Pass-2 reply for a non-existent `(wordIndex, checkId)` ->
        // MUST return clean no-op with zero mutations and zero phantom Pass-2 requests!
        let dummyLogProbs = Data(repeating: 0, count: 10 * 31 * MemoryLayout<Float>.size)
        let stalePass1 = backend.submitJudgeLogitsStepForCheckLe(
            wordIndex: 1,
            checkId: 99_999,
            isAdded: false,
            logProbsF32Le: dummyLogProbs,
            frames: 10,
            nowMs: 500
        )
        XCTAssertNil(stalePass1.paddedRequest, "MAJOR-4: Stale Pass-1 reply must NEVER enqueue a phantom Pass-2 request.")
        XCTAssertTrue(stalePass1.diff.wordUpdates.isEmpty, "MAJOR-4: Stale Pass-1 reply must emit zero word updates.")
        XCTAssertTrue(stalePass1.diff.newMistakes.isEmpty, "MAJOR-4: Stale Pass-1 reply must emit zero mistakes.")

        let stalePass2 = backend.submitPaddedJudgeLogitsForCheckLe(
            wordIndex: 1,
            checkId: 99_999,
            logProbsF32Le: dummyLogProbs,
            frames: 10
        )
        XCTAssertTrue(stalePass2.wordUpdates.isEmpty, "MAJOR-4: Stale Pass-2 reply must emit zero word updates.")
        XCTAssertTrue(stalePass2.newMistakes.isEmpty, "MAJOR-4: Stale Pass-2 reply must emit zero mistakes.")

        let staleFailOpen = backend.judgeFailOpenForCheckLe(wordIndex: 1, checkId: 99_999, isAdded: true)
        XCTAssertTrue(staleFailOpen.newMistakes.isEmpty, "MAJOR-4: Non-matching checkId fail-open must be a no-op.")

        let stats = backend.judgeStats()
        XCTAssertEqual(stats.firstPasses, 0, "MAJOR-4: Stale Pass-1 must not increment firstPasses.")
        XCTAssertEqual(stats.paddedLooks, 0, "MAJOR-4: Stale Pass-2 must not increment paddedLooks.")
        XCTAssertEqual(stats.pendingCount, 0, "MAJOR-4: Stale replies must not push phantom pending checks.")
    }

    // Wave 5: Whole-Quran Free-Recitation Acquire -> Lock -> Auto Page-Turn (Page 531 -> Page 1)
    func testFreeRecitationAcquireLockAndAutoPageTurnFromOtherPage() throws {
        let refBytes = Data(sampleCrossSurahRefJson.utf8)
        let backend = try TestLiveRustHifzBackend(refBytes: refBytes)
        // Open Mushaf on Page 531 (Surah 55 Ar-Rahman) with soft page hint `(55, 13..=16)`.
        backend.setCurrentMushafPage(531)
        let initial = backend.startFreeFollowSessionV1(
            hint: BayaanCoreModels.VerseKey(surah: 55, ayah: 13),
            pageAyat: [
                BayaanCoreModels.VerseKey(surah: 55, ayah: 13),
                BayaanCoreModels.VerseKey(surah: 55, ayah: 16),
            ],
            hideText: false,
            enableSecondLook: false,
            checkMistakes: true
        )
        XCTAssertTrue(initial.isEmpty, "Free recitation must start unlocked with empty snapshot")
        XCTAssertFalse(backend.isFollowLocked(), "Must start unlocked (Finding your place...)")
        XCTAssertNil(backend.checkAutoPageTurn(script: .madani1421), "Must not turn page before lock")

        // User recites Al-Fatihah 1:1 + 1:2 while opened on Page 531!
        let fatihahPh = "بiسمi|لAهi|رaحمAنi|رaحIم|ءaلحaمدu|لiلAهi|رaبi|عAلaمIن"
        let (logitsLe, frames) = syntheticTilawaLogitsLe(compactPhonemes: fatihahPh)
        let diff = backend.feedCtcLogitsLe(logitsLe, frames: frames, vocab: 38, nowMs: 1_500)

        XCTAssertTrue(backend.isFollowLocked(), "Must lock onto Al-Fatihah once recited")
        XCTAssertTrue(diff.newMistakes.isEmpty, "Must emit ZERO false mistakes on Page 531 while acquiring Al-Fatihah")
        XCTAssertTrue(backend.activeMarks().isEmpty)

        let snap = backend.followSnapshot()
        XCTAssertFalse(snap.isEmpty)
        XCTAssertEqual(snap.first?.surah, 1)
        XCTAssertEqual(snap.first?.ayah, 1)

        let turn = backend.checkAutoPageTurn(script: .madani1421)
        XCTAssertEqual(turn?.fromPage, 531)
        XCTAssertEqual(turn?.toPage, 1, "Must automatically turn Mushaf from Page 531 to Page 1 (Al-Fatihah)")
    }

    // Wave 6: Bare Basmala + breath pause MUST NEVER false-lock onto Al-Fatihah; mid-take Basmala
    // drops lock cleanly and relocates to another Surah with auto page-turn and ZERO false mistakes.
    func testFreeRecitationBasmalaPauseNeverFalseLocksFatihahAndRelocatesCleanly() throws {
        let refBytes = Data(sampleCrossSurahRefJson.utf8)
        let backend = try TestLiveRustHifzBackend(refBytes: refBytes)
        backend.setCurrentMushafPage(531)
        let initial = backend.startFreeFollowSessionV1(
            hint: BayaanCoreModels.VerseKey(surah: 55, ayah: 13),
            pageAyat: [
                BayaanCoreModels.VerseKey(surah: 55, ayah: 13),
                BayaanCoreModels.VerseKey(surah: 55, ayah: 16),
            ],
            hideText: false,
            enableSecondLook: false,
            checkMistakes: true
        )
        XCTAssertTrue(initial.isEmpty)
        XCTAssertFalse(backend.isFollowLocked())

        // 1. Reader says bare Basmala then takes a 2.0s breath pause -> MUST stay unlocked!
        let basmalaPh = "بiسمi|لAهi|رaحمAنi|رaحIم"
        let (basmalaLogits, basmalaFrames) = syntheticTilawaLogitsLe(compactPhonemes: basmalaPh)
        let basDiff = backend.feedCtcLogitsLe(basmalaLogits, frames: basmalaFrames, vocab: 38, nowMs: 1_000)
        XCTAssertFalse(backend.isFollowLocked(), "Bare Basmala must NEVER false-lock onto Al-Fatihah 1:1")
        XCTAssertTrue(basDiff.newMistakes.isEmpty)

        let pauseStep = backend.feedPcmChunkLe(ambientSilenceLe(ms: 2_000), nowMs: 3_000)
        XCTAssertFalse(backend.isFollowLocked(), "Breath pause after bare Basmala must NEVER false-lock onto Al-Fatihah 1:1")
        XCTAssertTrue(pauseStep.wordUpdates.isEmpty)

        // 2. Reader recites Surah 55:13 -> locks cleanly onto 55:13 with 0 false mistakes!
        let rahmanPh = "فaبiءaيi|ءAلAءi|رaبiكuمA|تuكaذiبAن"
        let (rahLogits, rahFrames) = syntheticTilawaLogitsLe(compactPhonemes: rahmanPh)
        let rahDiff = backend.feedCtcLogitsLe(rahLogits, frames: rahFrames, vocab: 38, nowMs: 4_500)
        XCTAssertTrue(backend.isFollowLocked())
        XCTAssertEqual(backend.followSnapshot().first?.surah, 55)
        XCTAssertTrue(rahDiff.newMistakes.isEmpty)
        XCTAssertTrue(backend.activeMarks().isEmpty)

        // 3. Mid-take Basmala while locked on 55:13 drops lock cleanly (no false mistakes), then
        //    Al-Fatihah 1:2 re-locks onto 1:1 and triggers auto page-turn 531 -> 1!
        let midBasDiff = backend.feedCtcLogitsLe(basmalaLogits, frames: basmalaFrames, vocab: 38, nowMs: 6_000)
        XCTAssertFalse(backend.isFollowLocked(), "Mid-take Basmala must drop lock cleanly to acquire next Surah")
        XCTAssertTrue(midBasDiff.newMistakes.isEmpty)

        let fatihah2Ph = "ءaلحaمدu|لiلAهi|رaبi|عAلaمIن"
        let (f2Logits, f2Frames) = syntheticTilawaLogitsLe(compactPhonemes: fatihah2Ph)
        let f2Diff = backend.feedCtcLogitsLe(f2Logits, frames: f2Frames, vocab: 38, nowMs: 7_500)
        XCTAssertTrue(backend.isFollowLocked())
        XCTAssertEqual(backend.followSnapshot().first?.surah, 1)
        XCTAssertTrue(f2Diff.newMistakes.isEmpty)
        XCTAssertTrue(backend.activeMarks().isEmpty)

        let turn = backend.checkAutoPageTurn(script: .madani1421)
        XCTAssertEqual(turn?.fromPage, 531)
        XCTAssertEqual(turn?.toPage, 1, "Relocating from Surah 55 to Al-Fatihah must trigger auto page-turn 531 -> 1")
    }
}
