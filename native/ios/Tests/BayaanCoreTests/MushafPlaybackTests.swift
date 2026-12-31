import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import SwiftUI
import XCTest

final class MushafPlaybackTests: XCTestCase {
    @MainActor
    func testGate2R2Major2PlaySelectionReciterAndRepeatMultiVerseRange() throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available for live reciter & range repeat test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        try addTimedReciters(to: rust)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 2)

        XCTAssertGreaterThanOrEqual(store.availableReciters.count, 2)
        let nonDefaultReciter = try XCTUnwrap(
            store.availableReciters.first { $0.reciterId != BayaanAudioPlayer.defaultReciterId } // @ai
        )
        store.selectReciter(nonDefaultReciter.id)

        // 1. Multi-verse payload (2:1–3): Actions Sheet Play Selection honors user-selected activeReciterId
        let rangePayload = VerseSelectionPayload(
            verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
            rewayah: .hafs,
            unitKeys: ["2:1", "2:2", "2:3"],
            hafsKeys: [
                BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 2),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 3),
            ],
            rangeLabel: "2:1–3",
            initialScreen: .hub,
            wordStudyOnly: false
        )
        let studyStore = VerseStudyStore(payload: rangePayload, engine: rust, dataSource: adapter)
        XCTAssertEqual(studyStore.selectionStartVerse, BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
        XCTAssertEqual(studyStore.selectionEndVerse, BayaanCoreModels.VerseKey(surah: 2, ayah: 3))

        store.playMushafSelection(
            startVerse: studyStore.selectionStartVerse,
            endVerse: studyStore.selectionEndVerse
        )
        XCTAssertEqual(player.playbackState.activeSource, .mushaf)
        XCTAssertEqual(player.mushafState.reciterName, nonDefaultReciter.name) // @ai
        XCTAssertEqual(store.repeatRangeStart, BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
        XCTAssertEqual(store.repeatRangeEnd, BayaanCoreModels.VerseKey(surah: 2, ayah: 3))
        XCTAssertFalse(store.hasActiveAbRepeat, "Play Selection must not force A-B repeat mode")

        // 2. Actions Sheet Repeat on 3-verse payload sets repeatRangeStart=2:1, repeatRangeEnd=2:3 & honors reciter
        store.configureAbRepeat(
            startVerse: studyStore.selectionStartVerse,
            endVerse: studyStore.selectionEndVerse,
            verseRepeatCount: studyStore.selectionStartVerse == studyStore.selectionEndVerse ? 0 : 1
        )
        XCTAssertTrue(store.hasActiveAbRepeat)
        XCTAssertEqual(store.repeatRangeStart, BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
        XCTAssertEqual(store.repeatRangeEnd, BayaanCoreModels.VerseKey(surah: 2, ayah: 3))
        // @ai-start
        XCTAssertTrue(player.mushafState.active)
        XCTAssertEqual(player.mushafState.currentAyah, 1)
        XCTAssertEqual(player.mushafState.verseRepeatCount, 1)
        XCTAssertEqual(player.mushafState.rangeRepeatCount, 0)
        XCTAssertEqual(player.mushafState.reciterName, nonDefaultReciter.name)
        // @ai-end

        // 3. Merged Warsh 2:1 (Hafs 2:1 + 2:2) Repeat covers both Hafs keys [2:1..2:2]
        let warshMergedPayload = VerseSelectionPayload(
            verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
            rewayah: .warsh,
            unitKeys: ["2:1"],
            hafsKeys: [
                BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 2),
            ],
            rangeLabel: "2:1",
            initialScreen: .hub,
            wordStudyOnly: false
        )
        let warshStudy = VerseStudyStore(payload: warshMergedPayload, engine: rust, dataSource: adapter)
        store.configureAbRepeat(
            startVerse: warshStudy.selectionStartVerse,
            endVerse: warshStudy.selectionEndVerse,
            verseRepeatCount: 1
        )
        XCTAssertEqual(store.repeatRangeStart, BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
        XCTAssertEqual(store.repeatRangeEnd, BayaanCoreModels.VerseKey(surah: 2, ayah: 2))
    }

    // MARK: - Gate 2 Round 3 Repair Regression Tests (MAJOR-1, MAJOR-2, MINOR-1, MINOR-3, MINOR-4)

    @MainActor
    func testGate2R3Major1AbRepeatRangeAdvancesResetsStaleCountersAndClearsCrossSurah() throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let backend = NoOpAudioBackend()
        let player = BayaanAudioPlayer(engine: rust, backend: backend)
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 1)

        // @ai-start
        // Deterministic Surah 1 timestamps: 1:1 = 0..4000, ..., 1:7 = 24000..28000
        let fatihaEntries = (1...7).map { ayah in
            #"{"surah_number":1,"ayah_number":\#(ayah),"timestamp_from":\#((ayah - 1) * 4_000),"timestamp_to":\#(ayah * 4_000)}"#
        }
        let fatihaJson = "[\(fatihaEntries.joined(separator: ","))]"
        // The surah loads, and its first verse starts, once the timings have arrived.
        func provideFatihaTimings() {
            player.applyCdnTimestampsJson(rewayahId: player.mushafState.rewayatId, surah: 1, json: fatihaJson)
        }
        // @ai-end

        func hasSeekEffect(_ effects: [BayaanCoreModels.AudioEffect], toMs: UInt64? = nil) -> Bool {
            effects.contains { effect in
                if case let .seekToMs(_, pos) = effect {
                    return toMs == nil || pos == toMs
                }
                return false
            }
        }

        // 1. Seed a prior Full Player Repeat Studio session with verseRepeatCount = 3, rangeRepeatCount = 2
        //    so private activeVerseLoopRemaining (3) and activeRangeLoopRemaining (2) are non-trivial.
        player.startVerseRepeatStudio(
            VerseRepeatStudioConfig(
                surahNumber: 1,
                fromAyah: 1,
                toAyah: 3,
                verseRepeatCount: 3,
                rangeRepeatCount: 2,
                rate: 1.0,
                isActive: true
            )
        )
        XCTAssertEqual(player.repeatStudio.verseRepeatCount, 3)

        // 2. Call configureAbRepeat(1:1 -> 1:7) WITHOUT passing verseRepeatCount (exact Audio Options default):
        //    MUST default verseRepeatCount to 1 (NOT 0!) AND atomically reset stale loop counters!
        store.configureAbRepeat(
            startVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 1),
            endVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 7)
        )
        XCTAssertTrue(store.hasActiveAbRepeat)
        XCTAssertEqual(store.verseRepeatCount, 1, "Multi-verse A-B Repeat MUST default verseRepeatCount to 1, not 0")
        // @ai-start
        XCTAssertFalse(player.repeatStudio.isActive, "The reader's own player repeats, not the Repeat Studio")
        XCTAssertTrue(player.mushafState.active)
        XCTAssertEqual(player.mushafState.currentSurah, 1)
        XCTAssertEqual(player.mushafState.verseRepeatCount, 1)
        XCTAssertEqual(player.mushafState.rangeRepeatCount, 0)

        provideFatihaTimings()
        // @ai-end
        player.syncPositionMs(100)
        XCTAssertEqual(store.activePlayingVerse, BayaanCoreModels.VerseKey(surah: 1, ayah: 1))

        // Drive end-of-ayah ticks across 1:1 -> 1:2 -> ... -> 1:6: MUST advance cleanly with ZERO seek-back!
        for ayah in UInt16(1)...UInt16(6) {
            let startMs = UInt64(ayah - 1) * 4_000 + 200
            let nearEndMs = UInt64(ayah) * 4_000 - 50 // @ai
            backend.effects.removeAll()
            player.syncPositionMs(startMs)
            XCTAssertEqual(store.activePlayingVerse, BayaanCoreModels.VerseKey(surah: 1, ayah: ayah))

            backend.effects.removeAll()
            player.syncPositionMs(nearEndMs)
            XCTAssertFalse(
                hasSeekEffect(backend.effects) || hasSeekEffect(player.lastEffects),
                "A-B Repeat 1:1..1:7 must NOT trap or re-loop ayah 1:\(ayah) when verseRepeatCount == 1"
            )
        }

        // End of 1:7 (toAyah): MUST loop cleanly back to 1:1 (position 0 ms)!
        backend.effects.removeAll()
        player.syncPositionMs(24_200)
        XCTAssertEqual(store.activePlayingVerse, BayaanCoreModels.VerseKey(surah: 1, ayah: 7))
        backend.effects.removeAll()
        player.syncPositionMs(27_950) // @ai
        XCTAssertTrue(
            hasSeekEffect(backend.effects, toMs: 0) && hasSeekEffect(player.lastEffects, toMs: 0),
            "End of 1:7 in A-B Repeat 1:1..1:7 must seek back to 1:1 (0 ms)"
        )
        XCTAssertEqual(store.activePlayingVerse, BayaanCoreModels.VerseKey(surah: 1, ayah: 1))

        // 3. Explicit finite verseRepeatCount = 2, rangeRepeatCount = 1 on 1:1..1:2:
        //    Repeats 1:1 twice (even if an extra tick fires near end of pass 2), advances to 1:2,
        //    repeats 1:2 twice, then stops repeat studio & pauses.
        store.configureAbRepeat(
            startVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 1),
            endVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 2),
            verseRepeatCount: 2,
            rangeRepeatCount: 1
        )
        provideFatihaTimings() // @ai
        player.syncPositionMs(100)
        // End of 1:1 pass 1 -> seeks back to 0
        backend.effects.removeAll()
        player.syncPositionMs(3_950) // @ai
        XCTAssertTrue(hasSeekEffect(backend.effects, toMs: 0), "Pass 1 of 1:1 with verseRepeatCount=2 must loop back")
        // End of 1:1 pass 2 -> must advance without seeking (even on two ticks before boundary)
        // @ai-start
        player.syncPositionMs(100) // Two ticks inside the verse settle the seek.
        player.syncPositionMs(200)
        backend.effects.removeAll()
        player.syncPositionMs(3_950)
        // @ai-end
        XCTAssertFalse(hasSeekEffect(backend.effects), "Pass 2 of 1:1 must advance to 1:2")
        player.syncPositionMs(3_960)
        XCTAssertFalse(hasSeekEffect(backend.effects), "Stray tick at end of 1:1 pass 2 must not falsely re-loop 1:1")
        // Enter 1:2 -> pass 1 loops back to 4000, pass 2 finishes rangeRepeatCount=1 and pauses
        player.syncPositionMs(4_200)
        XCTAssertEqual(store.activePlayingVerse, BayaanCoreModels.VerseKey(surah: 1, ayah: 2))
        backend.effects.removeAll()
        player.syncPositionMs(7_950) // @ai
        XCTAssertTrue(hasSeekEffect(backend.effects, toMs: 4_000), "Pass 1 of 1:2 must loop back to 4000 ms")
        // @ai-start
        player.syncPositionMs(4_100)
        player.syncPositionMs(4_200)
        player.syncPositionMs(7_950)
        XCTAssertFalse(player.mushafState.active, "Completing finite rangeRepeatCount=1 must end the playback")
        // @ai-end

        // 4. Single-verse repeat (1:1 -> 1:1) defaults verseRepeatCount to 0 (infinite single-verse loop)
        store.configureAbRepeat(
            startVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 1),
            endVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 1)
        )
        XCTAssertEqual(player.mushafState.verseRepeatCount, 0) // @ai
        provideFatihaTimings() // @ai
        player.syncPositionMs(100)
        backend.effects.removeAll()
        player.syncPositionMs(3_950) // @ai
        XCTAssertTrue(hasSeekEffect(backend.effects, toMs: 0), "Single-verse repeat must loop 1:1 back to 0 ms")

        // 5. Cross-surah range (112:4 -> 113:1) MUST clear stale Surah 1 repeatStudio
        //    AND activate Rust cross-surah MushafPlaybackController A-B repeat (`D3-03`).
        store.configureAbRepeat(
            startVerse: BayaanCoreModels.VerseKey(surah: 112, ayah: 4),
            endVerse: BayaanCoreModels.VerseKey(surah: 113, ayah: 1),
            verseRepeatCount: 2,
            rangeRepeatCount: 3
        )
        XCTAssertFalse(player.repeatStudio.isActive, "Cross-surah A-B range must clear prior single-surah repeatStudio")
        XCTAssertTrue(store.hasActiveAbRepeat, "Cross-surah A-B range must remain active via Rust MushafPlaybackController")
        XCTAssertEqual(store.repeatRangeStart, BayaanCoreModels.VerseKey(surah: 112, ayah: 4))
        XCTAssertEqual(store.repeatRangeEnd, BayaanCoreModels.VerseKey(surah: 113, ayah: 1))
        XCTAssertEqual(store.verseRepeatCount, 2)
        XCTAssertEqual(store.rangeRepeatCount, 3)
        XCTAssertTrue(player.mushafState.active, "Cross-surah A-B repeat must activate Rust mushaf playback controller")
        XCTAssertEqual(player.mushafState.currentSurah, 112)
    }

    @MainActor
    func testMushafAndPlayerHonorDefaultReciterInsteadOfHardcodedMishary() async throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available for default-reciter Mushaf test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let catalog = try rust.searchReciters(query: nil, rewayahFilter: nil, styleFilter: nil, favoritesOnly: false)
        let hussary = try XCTUnwrap(
            catalog.first(where: {
                $0.id != BayaanAudioPlayer.defaultReciterId
                    && ($0.name.localizedCaseInsensitiveContains("hussary")
                        || $0.name.localizedCaseInsensitiveContains("husary")
                        || ($0.nameArabic?.contains("الحصري") == true))
                    && $0.rewayat.contains(where: { !$0.serverUrl.isEmpty })
            }) ?? catalog.first(where: {
                $0.id != BayaanAudioPlayer.defaultReciterId
                    && $0.rewayat.contains(where: { !$0.serverUrl.isEmpty })
            }),
            "Catalog must contain a non-Mishary reciter (e.g. Al-Hussary)"
        )
        let secondReciter = try XCTUnwrap(
            catalog.first(where: {
                $0.id != BayaanAudioPlayer.defaultReciterId
                    && $0.id != hussary.id
                    && $0.rewayat.contains(where: { !$0.serverUrl.isEmpty })
            }),
            "Catalog must contain a second distinct non-Mishary reciter"
        )

        // 1. User configures Al-Hussary as Default Reciter (without ever touching Mushaf picker).
        _ = try? rust.deletePreference(key: MushafReaderStore.reciterPrefKey)
        try rust.updateAppSettings(
            AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: hussary.id)
        )

        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(
            engine: rust,
            player: player,
            dataSource: adapter,
            initialPage: 1,
            deferInitialLoad: true
        )

        XCTAssertEqual(
            store.activeReciterId,
            hussary.id,
            "MushafReaderStore.init must honor saved defaultReciterId (Hussary) instead of forcing Mishary"
        )

        // 2. Playing from Mushaf plays Hussary (NOT Mishary).
        store.playMushafFromVerse(BayaanCoreModels.VerseKey(surah: 1, ayah: 1))
        XCTAssertEqual(
            player.mushafState.reciterId, // @ai
            hussary.id,
            "playMushafFromVerse must play user's default reciter (Hussary), never hardcoded Mishary"
        )
        store.stopPlayback() // @ai The reader's session hides the queue's track.

        // 3. Direct player.playVerse (e.g. VerseActionsSheet / Search 'Play from Here') plays Hussary.
        player.playVerse(BayaanCoreModels.VerseKey(surah: 2, ayah: 255), surahName: "Al-Baqarah")
        XCTAssertEqual(
            player.mushafState.reciterId,
            hussary.id,
            "BayaanAudioPlayer.playVerse with omitted reciter must honor user's default reciter (Hussary)"
        )

        // 4. Direct player.playSurah with omitted reciter plays Hussary.
        if let fatihah = try? rust.surah(number: 1) {
            player.playSurah(fatihah)
            XCTAssertEqual(
                player.playbackState.currentTrack?.reciterId,
                hussary.id,
                "BayaanAudioPlayer.playSurah with omitted reciter must honor user's default reciter (Hussary)"
            )
        }

        // 5. Explicit Mushaf reciter pick persists across fresh MushafReaderStore instances.
        store.selectReciter(secondReciter.id)
        let reopenedStore = MushafReaderStore(
            engine: rust,
            player: player,
            dataSource: adapter,
            initialPage: 1,
            deferInitialLoad: true
        )
        XCTAssertEqual(
            reopenedStore.activeReciterId,
            secondReciter.id,
            "Explicit Mushaf selectReciter must persist across reopening Mushaf"
        )

        // 6. Changing Default Reciter via AppSettingsStore syncs Mushaf back to Hussary.
        let settingsStore = AppSettingsStore(engine: rust)
        settingsStore.defaultReciterId = hussary.id
        reopenedStore.syncPreferredReciter()
        XCTAssertEqual(
            reopenedStore.activeReciterId,
            hussary.id,
            "Updating Settings -> Default Reciter must sync Mushaf's preferred reciter immediately"
        )
    }

    @MainActor
    func testRegressionD302D303FiniteEndingVerseContinuousPlaybackAndAutoPageTurn() throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let backend = NoOpAudioBackend()
        let player = BayaanAudioPlayer(engine: rust, backend: backend)
        let store = MushafReaderStore(
            engine: rust,
            player: player,
            dataSource: adapter,
            initialPage: 1,
            deferInitialLoad: true
        )

        // 1. D3-03: 1x/1x finite same-surah selection (1:1 -> 1:3) MUST enforce ending verse 1:3!
        store.playMushafSelection(
            startVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 1),
            endVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 3)
        )
        // @ai-start
        // (ReaderRangeRepeatRegressionTests plays such a range to its end.)
        XCTAssertTrue(player.mushafState.active, "1x/1x finite range must run via Rust MushafPlaybackController")
        XCTAssertEqual(player.mushafState.currentSurah, 1)
        XCTAssertEqual(player.mushafState.verseRepeatCount, 1)
        XCTAssertEqual(player.mushafState.rangeRepeatCount, 1)
        // @ai-end
        XCTAssertEqual(store.repeatRangeStart, BayaanCoreModels.VerseKey(surah: 1, ayah: 1))
        XCTAssertEqual(store.repeatRangeEnd, BayaanCoreModels.VerseKey(surah: 1, ayah: 3))
        XCTAssertFalse(store.hasActiveAbRepeat, "1x/1x finite play must not falsely show repeat-active badge")

        // 2. D3-03: 1x/1x cross-surah selection (112:3 -> 113:2) routes through Rust MushafPlaybackController
        store.playMushafSelection(
            startVerse: BayaanCoreModels.VerseKey(surah: 112, ayah: 3),
            endVerse: BayaanCoreModels.VerseKey(surah: 113, ayah: 2)
        )
        XCTAssertTrue(player.mushafState.active, "Cross-surah 1x/1x range must run via Rust MushafPlaybackController")
        XCTAssertEqual(store.repeatRangeStart, BayaanCoreModels.VerseKey(surah: 112, ayah: 3))
        XCTAssertEqual(store.repeatRangeEnd, BayaanCoreModels.VerseKey(surah: 113, ayah: 2))
        XCTAssertFalse(store.hasActiveAbRepeat)

        // @ai-start
        // 3. D3-02: Continuous playMushafFromVerse has no end, so playback never stops dead at 1:7
        // (ReaderPlaybackStartRegressionTests plays on into the next surah; without timings nothing plays here.)
        store.playMushafFromVerse(BayaanCoreModels.VerseKey(surah: 1, ayah: 1))
        XCTAssertNil(store.repeatRangeEnd)
        XCTAssertTrue(player.mushafState.active)
        // @ai-end

        // 4. D3-02: Auto-page-turn follows activePlayingVerse onto Page 42 (2:255) when enabled
        player.audioBackendDidBecomeReady(durationMs: 45_000)
        XCTAssertTrue(store.isAudioPlaying, "Mushaf audio must be actively playing once backend reports track ready")
        store.autoPageTurnEnabled = false
        let turnedWhileDisabled = store.followActivePlayingVersePageIfNeeded(
            BayaanCoreModels.VerseKey(surah: 2, ayah: 255)
        )
        XCTAssertFalse(turnedWhileDisabled)
        XCTAssertEqual(store.currentPage, 1)

        store.autoPageTurnEnabled = true
        let turnedWhileEnabled = store.followActivePlayingVersePageIfNeeded(
            BayaanCoreModels.VerseKey(surah: 2, ayah: 255)
        )
        XCTAssertTrue(turnedWhileEnabled)
        XCTAssertEqual(store.currentPage, 42, "Auto-page-turn must turn to Page 42 for Al-Baqarah 2:255")
    }
}
