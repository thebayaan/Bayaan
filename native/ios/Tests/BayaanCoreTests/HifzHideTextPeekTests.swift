import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import CoreGraphics
import Foundation
import ImageIO
import XCTest

final class HifzHideTextPeekTests: XCTestCase {
    // MINOR-2: `recitationCheckMistakes` and `recitationMistakeHaptics` persist via Rust `AppSettings` / `UserDb`
    // across `MushafReaderStore` recreations and stay decoupled from general `hapticsEnabled`.
    @MainActor
    func testRecitationSettingsPersistAcrossMushafReaderStoreRecreations() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingAudioExecutionBackend(),
            audioSessionCoordinator: coord
        )

        let store1 = MushafReaderStore(engine: engine, player: player)
        XCTAssertTrue(store1.recitationCheckMistakes)
        XCTAssertTrue(store1.recitationMistakeHaptics)

        // Toggle both OFF while global `hapticsEnabled` remains ON in Rust UserDb.
        store1.recitationCheckMistakes = false
        store1.recitationMistakeHaptics = false
        let persisted1 = try engine.getAppSettings()
        XCTAssertFalse(persisted1.recitationCheckMistakes, "MINOR-2: recitationCheckMistakes must persist to Rust AppSettings.")
        XCTAssertFalse(persisted1.recitationMistakeHaptics, "MINOR-2: recitationMistakeHaptics must persist to Rust AppSettings.")
        XCTAssertTrue(persisted1.hapticsEnabled, "MINOR-2: Global hapticsEnabled must remain untouched.")

        // Recreate store -> MUST hydrate false/false from Rust UserDb (NOT reset to true!).
        let store2 = MushafReaderStore(engine: engine, player: player)
        XCTAssertFalse(store2.recitationCheckMistakes, "MINOR-2: Recreated MushafReaderStore must hydrate recitationCheckMistakes.")
        XCTAssertFalse(store2.recitationMistakeHaptics, "MINOR-2: Recreated MushafReaderStore must hydrate recitationMistakeHaptics.")

        // Disable global hapticsEnabled while enabling recitationMistakeHaptics -> must stay independent!
        _ = try engine.updateAppSettings(AppSettingsPatchModel(hapticsEnabled: false))
        store2.recitationMistakeHaptics = true
        let store3 = MushafReaderStore(engine: engine, player: player)
        XCTAssertTrue(
            store3.recitationMistakeHaptics,
            "MINOR-2: recitationMistakeHaptics must hydrate from its own setting, not global hapticsEnabled."
        )
    }

    // MARK: - Round 3 Gate 2 Regression Tests (BLOCKER-1, MAJOR-1, MAJOR-2, MINOR-1)

    // BLOCKER-1: `recitationHideText` persisted in UserDb MUST NEVER blank out Mushaf pages when idle,
    // after stopping a take, across app relaunches, or on non-Hafs rewayat — AND during an active
    // hidden-text take, adjacent already-recited pages (and facing dual-spread pages) MUST retain
    // their revealed words across page turns.
    @MainActor
    func testRecitationHideTextGatedOnActiveHafsTakeAndPreservesAdjacentRecitedPages() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingAudioExecutionBackend(),
            audioSessionCoordinator: coord
        )

        // 1. User enables Hide Text during a take -> persisted to Rust UserDb.
        let store1 = MushafReaderStore(engine: engine, player: player, initialRewayah: .hafs)
        XCTAssertFalse(store1.recitationHideText)
        store1.toggleRecitationHideText()
        XCTAssertTrue(store1.recitationHideText)

        // 2. App relaunches -> MushafReaderStore hydrates `recitationHideText == true`, while idle (`phase: .idle` / `nil`).
        let relaunchedStore = MushafReaderStore(engine: engine, player: player, initialRewayah: .hafs)
        XCTAssertTrue(relaunchedStore.recitationHideText, "Persisted recitationHideText preference must hydrate across launch.")

        for inactivePhase: HifzRecitationPhase? in [nil, .idle, .completed, .error, .modelsRequired, .downloading] {
            let mask = MushafReaderView.resolveCanvasRecitationMask(
                hideTextSetting: relaunchedStore.recitationHideText,
                phase: inactivePhase,
                isRecitationAvailable: true,
                revealedWords: [],
                revealedThrough: nil
            )
            XCTAssertFalse(
                mask.hideText,
                "BLOCKER-1: Idle/stopped/relaunch Mushaf (phase=\(String(describing: inactivePhase))) MUST NOT hide text."
            )
            XCTAssertFalse(
                MushafPageCanvasView.isWordHiddenDuringRecitation(
                    hideText: mask.hideText,
                    isAyahEnd: false,
                    surah: 1,
                    ayah: 1,
                    position1Based: 1,
                    revealedWords: mask.revealedWords,
                    revealedThrough: mask.revealedThrough,
                    wordStatus: .pending
                ),
                "BLOCKER-1: Unrecited words must render visible when no take is active."
            )
        }

        // 3. Switching to any non-Hafs rewayah (e.g. Warsh) MUST NEVER blank out Mushaf text — even if
        //    `recitationHideText == true` is persisted and even in Digital Khatt render models!
        relaunchedStore.setRewayah(.warsh)
        XCTAssertEqual(relaunchedStore.rewayah, .warsh)
        XCTAssertFalse(relaunchedStore.isRecitationAvailable, "BLOCKER-1: Warsh must never report recitation available.")
        XCTAssertFalse(relaunchedStore.effectiveRecitationHideText(isRecitationActive: true))

        let warshMask = MushafReaderView.resolveCanvasRecitationMask(
            hideTextSetting: relaunchedStore.recitationHideText,
            phase: .listening,
            isRecitationAvailable: relaunchedStore.isRecitationAvailable,
            revealedWords: [],
            revealedThrough: nil
        )
        XCTAssertFalse(warshMask.hideText, "BLOCKER-1: Non-Hafs rewayah must NEVER hide Mushaf text.")

        let dummyShaped = ShapedPageModel(
            pageNumber: 1,
            script: .madani1421,
            rewayah: .warsh,
            isShaped: true,
            lines: []
        )
        let warshDkModel = DKMushafRenderModel(
            shapedPage: dummyShaped,
            renderer: .dkV2,
            rewayah: .warsh,
            themeSpec: .spec(for: .parchment),
            tajweedEnabled: false,
            activePlayingVerse: nil,
            activeWordPosition: nil,
            selectedVerse: nil,
            highlightsByVerse: [:],
            bookmarkedVerses: [],
            arabicTextWeight: .normal,
            pagePaddingTop: 8,
            pagePaddingBottom: 8,
            pagePaddingHorizontal: 10,
            contentMarginLeft: 0,
            isBookLayout: true,
            headerSurahName: "",
            headerJuzLabel: "",
            recitationHideText: true
        )
        XCTAssertFalse(
            warshDkModel.effectiveRecitationHideText,
            "BLOCKER-1: DKMushafRenderModel must refuse to hide text on non-Hafs rewayah."
        )

        // 4. Active Hafs hidden-text take across page turn (Page 1 -> Page 2) & dual-page spread:
        //    Adjacent Page 1 (all words strictly before `revealedThrough = 2:1:2`) MUST stay visible!
        relaunchedStore.setRewayah(.hafs)
        let activeThrough = HifzRevealedThrough(surah: 2, ayah: 1, position: 2)
        let activeMask = MushafReaderView.resolveCanvasRecitationMask(
            hideTextSetting: relaunchedStore.recitationHideText,
            phase: .listening,
            isRecitationAvailable: true,
            revealedWords: ["2:1:1", "2:1:2"],
            revealedThrough: activeThrough
        )
        XCTAssertTrue(activeMask.hideText, "Active Hafs take with hideText=true must mask unrevealed words.")
        XCTAssertEqual(activeMask.revealedThrough, activeThrough)

        // Page 1 (adjacent page `p-1` or right spread page) — words NOT in `revealedWords` set,
        // yet behind `revealedThrough = 2:1:2` -> MUST stay visible!
        XCTAssertFalse(
            MushafPageCanvasView.isWordHiddenDuringRecitation(
                hideText: activeMask.hideText,
                isAyahEnd: false,
                surah: 1,
                ayah: 1,
                position1Based: 1,
                revealedWords: activeMask.revealedWords,
                revealedThrough: activeMask.revealedThrough,
                wordStatus: nil
            ),
            "BLOCKER-1: Adjacent Page 1 word (1:1:1) behind revealedThrough (2:1:2) MUST stay visible."
        )
        XCTAssertFalse(
            MushafPageCanvasView.isWordHiddenDuringRecitation(
                hideText: activeMask.hideText,
                isAyahEnd: false,
                surah: 1,
                ayah: 7,
                position1Based: 9,
                revealedWords: activeMask.revealedWords,
                revealedThrough: activeMask.revealedThrough,
                wordStatus: nil
            ),
            "BLOCKER-1: Adjacent Page 1 final word (1:7:9) behind revealedThrough (2:1:2) MUST stay visible."
        )

        // Page 2 (current page): words <= 2 visible, unrecited `.current` word 3 hidden, ayah-end visible.
        XCTAssertFalse(
            MushafPageCanvasView.isWordHiddenDuringRecitation(
                hideText: activeMask.hideText,
                isAyahEnd: false,
                surah: 2,
                ayah: 1,
                position1Based: 2,
                revealedWords: activeMask.revealedWords,
                revealedThrough: activeMask.revealedThrough,
                wordStatus: .revealed
            )
        )
        XCTAssertTrue(
            MushafPageCanvasView.isWordHiddenDuringRecitation(
                hideText: activeMask.hideText,
                isAyahEnd: false,
                surah: 2,
                ayah: 1,
                position1Based: 3,
                revealedWords: activeMask.revealedWords,
                revealedThrough: activeMask.revealedThrough,
                wordStatus: .current
            ),
            "Unrecited .current word ahead of revealedThrough must remain hidden."
        )
        XCTAssertFalse(
            MushafPageCanvasView.isWordHiddenDuringRecitation(
                hideText: activeMask.hideText,
                isAyahEnd: true,
                surah: 2,
                ayah: 1,
                position1Based: 4,
                revealedWords: activeMask.revealedWords,
                revealedThrough: activeMask.revealedThrough,
                wordStatus: .pending
            ),
            "Ayah-end medallions must remain visible while hiding text."
        )

        // Page 3 (adjacent page `p+1` ahead of revealedThrough): stays hidden during active take.
        XCTAssertTrue(
            MushafPageCanvasView.isWordHiddenDuringRecitation(
                hideText: activeMask.hideText,
                isAyahEnd: false,
                surah: 2,
                ayah: 6,
                position1Based: 1,
                revealedWords: activeMask.revealedWords,
                revealedThrough: activeMask.revealedThrough,
                wordStatus: nil
            ),
            "Future Page 3 words ahead of revealedThrough must remain hidden during an active hidden-text take."
        )

        // Stopping the take (`phase: .completed`) IMMEDIATELY unhides every page.
        let postStopMask = MushafReaderView.resolveCanvasRecitationMask(
            hideTextSetting: relaunchedStore.recitationHideText,
            phase: .completed,
            isRecitationAvailable: true,
            revealedWords: activeMask.revealedWords,
            revealedThrough: activeThrough
        )
        XCTAssertFalse(postStopMask.hideText, "BLOCKER-1: Stopping a hidden-text take MUST restore full Mushaf text.")
        XCTAssertFalse(
            MushafPageCanvasView.isWordHiddenDuringRecitation(
                hideText: postStopMask.hideText,
                isAyahEnd: false,
                surah: 2,
                ayah: 6,
                position1Based: 1,
                revealedWords: postStopMask.revealedWords,
                revealedThrough: postStopMask.revealedThrough,
                wordStatus: nil
            )
        )
    }

    // MAJOR-1: Consecutive multi-tap `peekNextWord()` and `peekNextAyah()` MUST advance monotonically
    // across words, ayahs, surah boundaries (`1:7` -> `2:1`), and even beyond the local passage slice,
    // recording every advance in `controller.recordedPeeks` and persisting every peek in `RecitationLog` v4!
    @MainActor
    func testMultiTapPeekNextWordAndAyahAcrossAyahAndSurahBoundariesViaLiveFfi() async throws {
        let contiguousRefJson = #"""
        {
          "version": "ref-v3",
          "inventory": {"id": "tilawa-atomic-v3", "size": 38, "compact_tokens": "|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~"},
          "ayahs": [
            {"s": 1, "a": 1, "w": ["بِسْمِ","ٱللَّهِ","ٱلرَّحْمَـٰنِ","ٱلرَّحِيمِ"], "p": "بiسمi|لAهi|رaحمAنi|رaحIم", "o": [0, 6, 11, 19]},
            {"s": 1, "a": 2, "w": ["ٱلْحَمْدُ","لِلَّهِ","رَبِّ","ٱلْعَـٰلَمِينَ"], "p": "ءaلحaمدu|لiلAهi|رaبi|عAلaمIن", "o": [0, 8, 14, 19]},
            {"s": 1, "a": 3, "w": ["ٱلرَّحْمَـٰنِ","ٱلرَّحِيمِ"], "p": "رaحمAنi|رaحIم", "o": [0, 8]},
            {"s": 1, "a": 4, "w": ["مَـٰلِكِ","يَوْمِ","ٱلدِّينِ"], "p": "مAلiكi|يaومi|دIن", "o": [0, 7, 12]},
            {"s": 1, "a": 5, "w": ["إِيَّاكَ","نَعْبُدُ"], "p": "ءiيAكa|نaعبuدu", "o": [0, 7]},
            {"s": 1, "a": 6, "w": ["ٱهْدِنَا","ٱلصِّرَٰطَ"], "p": "ءiهدiنA|صiرAطa", "o": [0, 8]},
            {"s": 1, "a": 7, "w": ["صِرَٰطَ","ٱلَّذِينَ"], "p": "صiرAطa|لaذIنa", "o": [0, 6]},
            {"s": 2, "a": 1, "w": ["الٓمٓ"], "p": "ءaلiف|لAم|مIم", "o": [0]},
            {"s": 2, "a": 2, "w": ["ذَٰلِكَ","ٱلْكِتَـٰبُ"], "p": "ذAلiكa|كiتAبu", "o": [0, 7]}
          ]
        }
        """#

        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let rustDb = try UniFfiBayaanEngine.inMemory()
        let logAdapter = TestRecitationLogAdapter(engine: rustDb)
        let backend = try TestLiveRustHifzBackend(refBytes: Data(contiguousRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let inference = DualMutexMockInferenceBackend(judgeDelayMs: 0, initiallyLoaded: true)
        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference,
            recitationLog: logAdapter
        )

        // Passage spans 1:1..1:7 + 2:1 (leaving 2:2 beyond the local passage to prove reference-backed peek!).
        let passage: [HifzPassageWord] = [
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 2, arabicText: "ٱلرَّحْمَـٰنِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 3, arabicText: "ٱلرَّحِيمِ"),
            HifzPassageWord(surah: 1, ayah: 2, wordInAyah: 0, arabicText: "ٱلْحَمْدُ"),
            HifzPassageWord(surah: 1, ayah: 2, wordInAyah: 1, arabicText: "لِلَّهِ"),
            HifzPassageWord(surah: 1, ayah: 2, wordInAyah: 2, arabicText: "رَبِّ"),
            HifzPassageWord(surah: 1, ayah: 2, wordInAyah: 3, arabicText: "ٱلْعَـٰلَمِينَ"),
            HifzPassageWord(surah: 1, ayah: 3, wordInAyah: 0, arabicText: "ٱلرَّحْمَـٰنِ"),
            HifzPassageWord(surah: 1, ayah: 3, wordInAyah: 1, arabicText: "ٱلرَّحِيمِ"),
            HifzPassageWord(surah: 1, ayah: 4, wordInAyah: 0, arabicText: "مَـٰلِكِ"),
            HifzPassageWord(surah: 1, ayah: 4, wordInAyah: 1, arabicText: "يَوْمِ"),
            HifzPassageWord(surah: 1, ayah: 4, wordInAyah: 2, arabicText: "ٱلدِّينِ"),
            HifzPassageWord(surah: 1, ayah: 5, wordInAyah: 0, arabicText: "إِيَّاكَ"),
            HifzPassageWord(surah: 1, ayah: 5, wordInAyah: 1, arabicText: "نَعْبُدُ"),
            HifzPassageWord(surah: 1, ayah: 6, wordInAyah: 0, arabicText: "ٱهْدِنَا"),
            HifzPassageWord(surah: 1, ayah: 6, wordInAyah: 1, arabicText: "ٱلصِّرَٰطَ"),
            HifzPassageWord(surah: 1, ayah: 7, wordInAyah: 0, arabicText: "صِرَٰطَ"),
            HifzPassageWord(surah: 1, ayah: 7, wordInAyah: 1, arabicText: "ٱلَّذِينَ"),
            HifzPassageWord(surah: 2, ayah: 1, wordInAyah: 0, arabicText: "الٓمٓ"),
        ]

        controller.preparePassage(title: "Al-Fatihah -> Al-Baqarah", passageWords: passage, hideText: true)
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(controller.uiState.phase, .listening, "Follow-along session must enter .listening before peeking.")

        // 1. Consecutive multi-tap `peekNextWord()` through 1:1 (words 1..4) and across ayah boundary to 1:2:1.
        controller.peekNextWord()
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 1, position: 1))
        controller.peekNextWord()
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 1, position: 2))
        controller.peekNextWord()
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 1, position: 3))
        controller.peekNextWord()
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 1, position: 4))
        controller.peekNextWord()
        XCTAssertEqual(
            controller.uiState.revealedThrough,
            HifzRevealedThrough(surah: 1, ayah: 2, position: 1),
            "MAJOR-1: 5th peekNextWord must advance across ayah boundary from 1:1:4 -> 1:2:1."
        )

        // 2. Consecutive multi-tap `peekNextAyah()` finishes 1:2, then advances 1:3 -> 1:4.
        controller.peekNextAyah()
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 2, position: UInt16.max))
        controller.peekNextAyah()
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 3, position: UInt16.max))
        controller.peekNextAyah()
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 4, position: UInt16.max))

        // 3. `peekNextWord()` immediately after `peekNextAyah()` advances to word 1 of the NEXT ayah (1:5:1).
        controller.peekNextWord()
        XCTAssertEqual(
            controller.uiState.revealedThrough,
            HifzRevealedThrough(surah: 1, ayah: 5, position: 1),
            "MAJOR-1: peekNextWord after peekNextAyah must reveal word 1 of the next ayah (1:5:1)."
        )

        // 4. Advance across the Surah 1 -> Surah 2 boundary (`1:7` -> `2:1`) and beyond the local passage (`2:2`).
        controller.peekNextAyah() // finishes 1:5
        controller.peekNextAyah() // reveals 1:6
        controller.peekNextAyah() // reveals 1:7
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 7, position: UInt16.max))

        controller.peekNextWord() // crosses surah boundary -> 2:1:1!
        XCTAssertEqual(
            controller.uiState.revealedThrough,
            HifzRevealedThrough(surah: 2, ayah: 1, position: 1),
            "MAJOR-1: peekNextWord after 1:7 must cross surah boundary to 2:1:1."
        )

        controller.peekNextAyah() // extends beyond local passage (2:1) into 2:2 via ReferenceIndex!
        XCTAssertEqual(
            controller.uiState.revealedThrough,
            HifzRevealedThrough(surah: 2, ayah: 2, position: UInt16.max),
            "MAJOR-1: peekNextAyah after 2:1 must advance into 2:2 even past the local passage slice."
        )

        // Every single advance (14 taps total) MUST have been logged in `controller.recordedPeeks`!
        XCTAssertEqual(controller.recordedPeeks.count, 14, "MAJOR-1: Every advancing peek tap must be recorded.")
        XCTAssertEqual(controller.recordedPeeks[4].surah, 1)
        XCTAssertEqual(controller.recordedPeeks[4].ayah, 2)
        XCTAssertEqual(controller.recordedPeeks[4].kind, "word")
        XCTAssertEqual(controller.recordedPeeks[12].surah, 2)
        XCTAssertEqual(controller.recordedPeeks[12].ayah, 1)
        XCTAssertEqual(controller.recordedPeeks[12].kind, "word")
        XCTAssertEqual(controller.recordedPeeks[13].surah, 2)
        XCTAssertEqual(controller.recordedPeeks[13].ayah, 2)
        XCTAssertEqual(controller.recordedPeeks[13].kind, "ayah")

        // Verify all 14 peeks persist cleanly to Rust `RecitationLog` v4 on stop.
        await controller.stopFollowAlongAsync(reason: .user)
        let takeId = try XCTUnwrap(controller.uiState.lastTakeId)
        let savedTake = try XCTUnwrap(try logAdapter.getRecitationTake(takeId: takeId))
        XCTAssertEqual(savedTake.peeks.count, 14, "MAJOR-1: All 14 multi-tap peeks must persist in RecitationLog v4.")
    }
}
