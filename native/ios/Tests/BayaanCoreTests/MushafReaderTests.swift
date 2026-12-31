import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import SwiftUI
import XCTest

final class MushafReaderTests: XCTestCase {
    @MainActor
    func testThreeModeMushafReaderStoreAndSlidingWindow() throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let backend = NoOpAudioBackend()
        let player = BayaanAudioPlayer(engine: rust, backend: backend)
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 1)

        // 1. Classic Page bounded window <= 3 pages
        XCTAssertEqual(store.readingMode, .classicPage)
        XCTAssertLessThanOrEqual(store.loadedPages.count, 3)
        store.onPageSettled(42)
        XCTAssertEqual(store.currentPage, 42)
        XCTAssertEqual(store.currentSpread.rightPage, 41)
        XCTAssertEqual(store.currentSpread.leftPage, 42)

        // 2. Dual-Page Spread mode window <= 6 pages (3 facing spreads)
        store.setReadingMode(.dualSpread)
        XCTAssertEqual(store.readingMode, .dualSpread)
        XCTAssertEqual(store.currentSpread.rightPage, 41)
        XCTAssertEqual(store.currentSpread.leftPage, 42)
        XCTAssertLessThanOrEqual(store.loadedPages.count, 6)

        // 3. Verse-by-Verse (Reading List) mode + inline WBW toggle
        store.setReadingMode(.verseByVerse)
        XCTAssertEqual(store.readingMode, .verseByVerse)
        store.setWbwInlineEnabled(true)
        XCTAssertTrue(store.wbwInlineEnabled)

        // 4. All 4 canonical origin/develop renderers are strictly 604 pages
        for renderer in [BayaanCoreModels.MushafRenderer.dkV1, .dkV2, .dkIndopak, .qcfV2] {
            XCTAssertTrue(store.setRenderer(renderer), "Hafs supports all 4 renderers including \(renderer.rawValue)")
            XCTAssertEqual(store.totalPages, 604, "All 4 canonical origin/develop renderers are strictly 604 pages")
        }

        // 5. Memory pressure trims to active window
        store.onMemoryPressure()
        XCTAssertLessThanOrEqual(store.loadedPages.count, 6)
    }

    func testDualPageSpreadMathAndMushafMetadata() {
        XCTAssertEqual(MushafMetadata.spreadCount(totalPages: 604), 302)

        let first = MushafMetadata.spreadForPage(1, totalPages: 604)
        XCTAssertEqual(first.spreadIndex, 0)
        XCTAssertEqual(first.rightPage, 1)
        XCTAssertEqual(first.leftPage, 2)

        let midSpread = MushafMetadata.spreadForPage(416, totalPages: 604)
        XCTAssertEqual(midSpread.rightPage, 415)
        XCTAssertEqual(midSpread.leftPage, 416)

        // All 60 Hizb start pages & strictly 604p canonical formats (no 610p IndoPak)
        XCTAssertEqual(MushafMetadata.madaniHizbStartPages.count, 60)
        XCTAssertEqual(MushafMetadata.toEasternArabicDigits(255), "٢٥٥")
        XCTAssertEqual(MushafMetadata.rubQuarterForPage(1, script: .madani1421), 0)
        XCTAssertEqual(MushafScriptOption.canonicalOriginDevelopOptions.count, 4)
        XCTAssertTrue(MushafScriptOption.canonicalOriginDevelopOptions.allSatisfy { $0.totalPages == 604 })
        XCTAssertEqual(MushafScriptOption.indoPak.coreScript, .madani1421)
        XCTAssertEqual(BayaanCoreModels.MushafScript.indoPak.totalPages, 604)
    }

    func testQuickJumpSmartParserAcrossFormats() {
        let engine = PreviewBayaanEngine()
        let surahs = engine.surahs()

        let verseRes = QuickJumpParser.parse(rawQuery: "2:255", script: .madani1421, surahs: surahs, engine: engine)
        if case let .verse(vk, _, _, _)? = verseRes.first {
            XCTAssertEqual(vk, BayaanCoreModels.VerseKey(surah: 2, ayah: 255))
        } else {
            XCTFail("Expected verse result for 2:255")
        }

        let juzRes = QuickJumpParser.parse(rawQuery: "amma", script: .madani1421, surahs: surahs, engine: engine)
        if case let .juz(j, startPage, _, _)? = juzRes.first {
            XCTAssertEqual(j, 30)
            XCTAssertEqual(startPage, 582)
        } else {
            XCTFail("Expected Juz 30 for 'amma'")
        }

        let pageRes = QuickJumpParser.parse(rawQuery: "صفحة ٤٢", script: .madani1421, surahs: surahs, engine: engine)
        if case let .page(p, _, _)? = pageRes.first {
            XCTAssertEqual(p, 42)
        } else {
            XCTFail("Expected page 42 for Arabic page query")
        }

        let hizbRes = QuickJumpParser.parse(rawQuery: "hizb 15", script: .madani1421, surahs: surahs, engine: engine)
        if case let .hizb(h, _, _, _)? = hizbRes.first {
            XCTAssertEqual(h, 15)
        } else {
            XCTFail("Expected Hizb 15")
        }

        let surahRes = QuickJumpParser.parse(rawQuery: "baqarah", script: .madani1421, surahs: surahs, engine: engine)
        if case let .surah(surah, _, _, _)? = surahRes.first {
            XCTAssertEqual(surah.id, 2)
        } else {
            XCTFail("Expected Surah Al-Baqarah (2)")
        }

        let kursiRes = QuickJumpParser.parse(rawQuery: "kursi", script: .madani1421, surahs: surahs, engine: engine)
        if case let .verse(vk, _, _, _)? = kursiRes.first {
            XCTAssertEqual(vk, BayaanCoreModels.VerseKey(surah: 2, ayah: 255))
        } else {
            XCTFail("Expected Ayat al-Kursi shortcut")
        }
    }

    @MainActor
    func testExactOriginDevelopGestureStateMachineAndFatiha1_0Rule() throws {
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live gesture state machine test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 1)

        // 1. Single tap toggles immersive mode ONLY — NEVER selects a verse
        XCTAssertTrue(store.isChromeVisible)
        XCTAssertNil(store.selectedHit)
        store.toggleImmersive()
        XCTAssertFalse(store.isChromeVisible)
        XCTAssertNil(store.selectedHit)
        store.toggleImmersive()
        XCTAssertTrue(store.isChromeVisible)

        // 2. Single tapping a recitation mistake mark opens mistake sheet (does NOT toggle chrome)
        let mark = RecitationMistakeSelection(
            surah: 1,
            ayah: 2,
            wordPosition: 1,
            arabicText: "ٱلْحَمْدُ",
            kind: .wrong
        )
        store.openRecitationMistake(mark)
        XCTAssertEqual(store.activeRecitationMistake?.verseKey, BayaanCoreModels.VerseKey(surah: 1, ayah: 2))
        XCTAssertNil(store.selectedHit)
        store.activeRecitationMistake = nil

        // 3. Pending verse units emits toast and refuses drag start
        store.isVerseUnitsPending = true
        XCTAssertFalse(store.handleDragSelectStart(pageNumber: 1, wordId: 1))
        XCTAssertNotNil(store.activeToast)
        store.dismissToast()
        store.isVerseUnitsPending = false

        // 4. Long-press + forward drag selects verse units & opens Actions Hub (`initialScreen == .hub`)
        let page1 = try XCTUnwrap(adapter.loadPageForRenderer(renderer: .dkV2, rewayah: .hafs, page: 1)?.layout)
        let ayahWords = page1.lines.filter { $0.lineType == .ayah }.flatMap(\.words)
        let firstWord = try XCTUnwrap(ayahWords.first)
        let verse2Word = try XCTUnwrap(ayahWords.first { $0.verseKey.ayah == 2 })

        XCTAssertTrue(store.handleDragSelectStart(pageNumber: 1, wordId: firstWord.id))
        XCTAssertEqual(store.activeDragSelection?.units.count, 1)
        store.handleDragSelectUpdate(pageNumber: 1, currentWordId: verse2Word.id)
        XCTAssertEqual(store.activeDragSelection?.units.count, 2)
        store.handleDragSelectEnd()

        XCTAssertNil(store.activeDragSelection)
        XCTAssertEqual(store.selectedHit?.initialScreen, .hub)
        XCTAssertEqual(store.selectedHit?.wordStudyOnly, false)
        XCTAssertEqual(store.selectedHit?.hafsKeys.count, 2)
        store.selectedHit = nil

        // 5. Unnumbered Fatiha Basmala (`1:0` in Warsh — stored on Hafs verseKey 1:1 in layout words):
        //    - Mushaf long-press selects NOTHING (`isUnnumberedFatihaBasmala == true`)
        //    - Reading List word tap opens Word Study with `wordStudyOnly == true`
        store.setRewayah(.warsh)
        let warshPage1 = try XCTUnwrap(adapter.loadPageForRenderer(renderer: .dkV2, rewayah: .warsh, page: 1)?.layout)
        let basmalaWord = try XCTUnwrap(
            warshPage1.lines
                .flatMap(\.words)
                .first { $0.verseKey == BayaanCoreModels.VerseKey(surah: 1, ayah: 1) }
        )
        XCTAssertFalse(
            store.handleDragSelectStart(pageNumber: 1, wordId: basmalaWord.id),
            "Unnumbered Fatiha Basmala (1:0) in Warsh MUST select nothing on Mushaf long-press"
        )
        XCTAssertNil(store.activeDragSelection)

        store.openWordStudyFromReadingList(
            verseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 0),
            wordPosition: 1,
            isUnnumberedBasmala: true
        )
        XCTAssertEqual(store.selectedHit?.initialScreen, .words)
        XCTAssertEqual(store.selectedHit?.wordStudyOnly, true)
        XCTAssertEqual(store.selectedHit?.verseKey, BayaanCoreModels.VerseKey(surah: 1, ayah: 1))
    }

    @MainActor
    func testLiveRustFfiMushafAndStudyIntegration() async throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        _ = try rust.importTranslationJson(
            editionId: "saheeh",
            json: #"{"1:1":{"t":"In the name of Allah, the Entirely Merciful, the Especially Merciful.","f":{}}}"#
        )
        _ = try rust.importTafseerChapterJson(
            editionId: "169",
            surah: 1,
            json: #"{"tafsirs":[{"verse_key":"1:1","text":"<h3>Meaning</h3><p>Beginning in Allah's name.</p>"}]}"#
        )

        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 416)
        await store.awaitPendingLoads()

        XCTAssertEqual(store.currentSpread.rightPage, 415)
        XCTAssertEqual(store.currentSpread.leftPage, 416)
        XCTAssertEqual(store.pageDecorations[416]?.pageNumber, 416)

        let studyStore = VerseStudyStore(
            initialVerseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 1),
            initialSelectedTranslationIds: ["saheeh"],
            engine: rust,
            dataSource: adapter
        )
        studyStore.loadForVerse()
        XCTAssertEqual(studyStore.translations.first?.text, "In the name of Allah, the Entirely Merciful, the Especially Merciful.")
        XCTAssertEqual(studyStore.tafseer?.plainText, "Meaning\n\nBeginning in Allah's name.")

        // Parallel translation toggle & reorder + flat 1-tap bookmark + highlights + clipboard presets
        studyStore.toggleTranslationEdition("clear-quran")
        XCTAssertEqual(studyStore.selectedTranslationIds, ["saheeh", "clear-quran"])
        studyStore.reorderTranslationEdition(fromIndex: 1, toIndex: 0)
        XCTAssertEqual(studyStore.selectedTranslationIds, ["clear-quran", "saheeh"])

        let blocks = TafseerTextFormatter.parseBlocks("<h2>Heading</h2><p>Body paragraph</p><blockquote>ٱللَّهُ</blockquote>")
        XCTAssertEqual(blocks.count, 3)

        studyStore.toggleBookmark(pageNumber: 1)
        XCTAssertTrue(studyStore.isBookmarked)
        studyStore.toggleBookmark(pageNumber: 1)
        XCTAssertFalse(studyStore.isBookmarked)
        studyStore.toggleBookmark(pageNumber: 1)
        XCTAssertTrue(studyStore.isBookmarked)
        studyStore.setHighlightColor("#B0D4FF", pageNumber: 1)
        XCTAssertEqual(studyStore.activeHighlight?.colorHex, "#B0D4FF")
        studyStore.noteDraft = "Opening with Bismillah"
        XCTAssertNotNil(studyStore.saveNote())
        // @ai-start
        XCTAssertTrue(studyStore.formatForClipboard(preset: .bothWithCitation).hasSuffix("Quran 1:1"))
        // @ai-end

        XCTAssertEqual(
            VerseStudyStore.adjacentVerseKey(current: BayaanCoreModels.VerseKey(surah: 1, ayah: 7), delta: 1),
            BayaanCoreModels.VerseKey(surah: 2, ayah: 1)
        )
        XCTAssertEqual(
            VerseStudyStore.adjacentVerseKey(current: BayaanCoreModels.VerseKey(surah: 2, ayah: 1), delta: -1),
            BayaanCoreModels.VerseKey(surah: 1, ayah: 7)
        )

        // Live `assets-linked` Mushaf shaping, Rewayah diffs/Silah, Basmala, Allah spans & fonts
        if let repoAssets = locateRepoAssetsDir() {
            MushafFontLoader.shared.addSearchRoot(repoAssets)
            _ = MushafFontLoader.shared.font(for: .madani1421, rewayah: .hafs, pageNumber: 1, size: 22)
            _ = MushafFontLoader.shared.font(for: .indoPak, rewayah: .hafs, pageNumber: 1, size: 22)

            let liveRust = try UniFfiBayaanEngine.openAssetsDir(repoAssets.path)
            let liveAdapter = LiveRustMushafStudyAdapter(rust: liveRust)
            let liveDecorations = liveAdapter.getPageDecorationsForRewayah(script: .madani1421, rewayah: .hafs, page: 416)
            XCTAssertEqual(liveDecorations.pageNumber, 416)

            let shapedHafs = liveAdapter.shapeMushafPageForRenderer(
                renderer: .dkV2,
                rewayah: .hafs,
                page: 3,
                viewportWidth: 390,
                viewportHeight: 780,
                darkMode: true,
                tajweedEnabled: true,
                fontSizePx: nil
            )
            XCTAssertEqual(shapedHafs?.page.isShaped, true)
            XCTAssertEqual(shapedHafs?.page.lines.count, 15)
            XCTAssertTrue(shapedHafs?.page.lines.contains { !$0.tajweedSpans.isEmpty } == true)

            // Non-Hafs (Warsh) MUST have zero tajweed spans even when tajweedEnabled: true
            let shapedWarsh = liveAdapter.shapeMushafPageForRenderer(
                renderer: .dkV2,
                rewayah: .warsh,
                page: 3,
                viewportWidth: 390,
                viewportHeight: 780,
                darkMode: false,
                tajweedEnabled: true,
                fontSizePx: nil
            )
            XCTAssertEqual(shapedWarsh?.resolution.tajweedAllowed, false)
            XCTAssertTrue(shapedWarsh?.page.lines.allSatisfy { $0.tajweedSpans.isEmpty } == true)

            // Rewayah diffs + Silah + Al-Susi Surah 14 Basmala + Allah-name spans (valid colorKey + asserted colorHex)
            let diffsBazzi = liveAdapter.getPageRewayahDiffs(script: .madani1421, rewayah: .bazzi, page: 1)
            XCTAssertFalse(diffsBazzi.silahSpans.isEmpty, "Al-Bazzi page 1 must emit Silah spans (#8A4FFF)")
            XCTAssertEqual(diffsBazzi.silahColorArgb & 0x00FF_FFFF, 0x008A_4FFF)

            let susiBasmala = liveAdapter.getRewayahBasmalaText(rewayah: .susi, surah: 14)
            XCTAssertFalse(susiBasmala.isEmpty)

            let allahSpans = liveAdapter.getPageAllahNameSpans(
                script: .madani1421,
                rewayah: .hafs,
                page: 1,
                colorKey: "gold",
                darkMode: false
            )
            XCTAssertTrue(allahSpans.contains { !$0.spans.isEmpty })
            XCTAssertEqual(allahSpans.first?.colorHex.uppercased(), "#A86A00")

            let vbv = liveAdapter.getVerseByVersePage(
                script: .madani1421,
                rewayah: .hafs,
                page: 1,
                darkMode: false,
                tajweedEnabled: true
            )
            XCTAssertEqual(vbv.verses.count, 7)
        }
    }

    @MainActor
    func testToolbarErrorCodesDisabledNumberingActiveReciterAndIsolatedWordChannel() throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let backend = NoOpAudioBackend()
        let player = BayaanAudioPlayer(engine: rust, backend: backend)
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 1)

        // MAJOR-8: Exact 5 canonical error codes matching origin/develop
        XCTAssertEqual(MushafPlaybackErrorCode.allCases.map(\.rawValue), [
            "TIMESTAMPS_UNAVAILABLE_ERROR",
            "TIMESTAMPS_LOAD_FAILED_ERROR",
            "AUDIO_LOAD_FAILED_ERROR",
            "VERSE_TIMING_UNAVAILABLE_ERROR",
            "RANGE_UNPLAYABLE_ERROR",
        ])
        XCTAssertFalse(MushafPlaybackErrorCode.timestampsUnavailable.isRetryable)
        XCTAssertTrue(MushafPlaybackErrorCode.audioLoadFailed.isRetryable)

        // MAJOR-8: numberingMode == .disabled must NEVER show S:0; displays verse tracking unavailable
        let disabledInfo = MushafPlaybackNoticeEvaluator.formatPlaybackInfo(
            surahName: "Al-Fatihah",
            verseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 0),
            numberingMode: .disabled
        )
        XCTAssertEqual(disabledInfo, "Al-Fatihah · Verse tracking unavailable")
        XCTAssertFalse(disabledInfo.contains(":0"))

        // MAJOR-8: playMushafFromVerse honors selected activeReciterId (tested against live Rust reciter catalog)
        if let assetsDir = locateRepoAssetsDir() {
            let liveRust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
            try addTimedReciters(to: liveRust)
            let liveAdapter = LiveRustMushafStudyAdapter(rust: liveRust)
            let livePlayer = BayaanAudioPlayer(engine: liveRust, backend: NoOpAudioBackend())
            let liveStore = MushafReaderStore(engine: liveRust, player: livePlayer, dataSource: liveAdapter, initialPage: 1)
            XCTAssertGreaterThanOrEqual(liveStore.availableReciters.count, 2, "Live reciter catalog must expose >= 2 reciters")
            let chosen = liveStore.availableReciters[1]
            liveStore.selectReciter(chosen.id)
            XCTAssertEqual(liveStore.activeReciterId, chosen.reciterId) // @ai
            liveStore.playMushafFromVerse(BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
            XCTAssertEqual(livePlayer.playbackState.activeSource, .mushaf)
            // @ai-start
            XCTAssertEqual(livePlayer.mushafState.reciterName, chosen.name)

            // MINOR-4: Playing a WBW word clip uses isolated `.word` channel and NEVER ends the reader's session!
            // @ai-end
            WordPronunciationPlayer.shared.playWord(
                verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 2),
                position: 5,
                url: "https://audio.qurancdn.com/wbw/002_002_005.mp3",
                engine: liveRust
            )
            // @ai-start
            XCTAssertTrue(livePlayer.mushafState.active)
            XCTAssertEqual(livePlayer.mushafState.currentSurah, 2)
            // @ai-end
            WordPronunciationPlayer.shared.stop(engine: liveRust)
        } else {
            store.playMushafFromVerse(BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
            WordPronunciationPlayer.shared.playWord(
                verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 2),
                position: 5,
                url: "https://audio.qurancdn.com/wbw/002_002_005.mp3",
                engine: rust
            )
            // @ai-start
            XCTAssertTrue(player.mushafState.active)
            XCTAssertEqual(player.mushafState.currentSurah, 2)
            // @ai-end
            WordPronunciationPlayer.shared.stop(engine: rust)
        }

        // BLOCKER-1 & MINOR-5: Multi-verse VerseSelectionPayload preserves unitKeys, hafsKeys, rewayah & wordStudyOnly;
        // RasmBasisModel preserves all 4 distinct values
        let payload = VerseSelectionPayload(
            verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
            rewayah: .warsh,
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
        let studyStore = VerseStudyStore(payload: payload, engine: rust, dataSource: adapter)
        XCTAssertEqual(studyStore.rewayah, BayaanCoreModels.RewayahId.warsh)
        XCTAssertEqual(studyStore.unitKeys, ["2:1", "2:2", "2:3"])
        XCTAssertEqual(studyStore.hafsKeys.count, 3)
        XCTAssertEqual(studyStore.rangeLabel, "2:1–3")
        XCTAssertTrue(studyStore.isRange)

        XCTAssertEqual(RasmBasisModel.allCases.count, 4)
        XCTAssertTrue(RasmBasisModel.sign.isShown)
        XCTAssertTrue(RasmBasisModel.rule.isShown)
        XCTAssertTrue(RasmBasisModel.reviewed.isShown)
        XCTAssertFalse(RasmBasisModel.unconfirmed.isShown)
    }

    @MainActor
    func testGate2R3Major2SlidingWindowInvariantNoMountedEvictionAndNonBasmalaCacheHit() async throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available for live sliding-window & Basmala cache test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 42)
        await store.awaitPendingLoads()
        await store.awaitPendingShaping()

        // 1. Strict invariant across boundary and interior pages:
        //    Every page mounted by MushafReaderView.visiblePageWindow MUST be retained in store.activeWindowPages!
        for page in [UInt16(1), 2, 42, 300, 603, 604] {
            let mounted = Set(MushafReaderView.classicVisiblePageWindow(currentPage: page, totalPages: store.totalPages))
            let retained = store.activeWindowPages(centerPage: page)
            XCTAssertTrue(
                mounted.isSubset(of: retained),
                "Mounted classic TabView window \(mounted.sorted()) must be a subset of retained activeWindowPages \(retained.sorted()) on page \(page)"
            )
            XCTAssertEqual(mounted, retained)
        }

        // 2. Every mounted page around Page 42 ([41, 42, 43]) is loaded, decorated, and shaped — ZERO eviction!
        let mounted42 = MushafReaderView.classicVisiblePageWindow(currentPage: 42, totalPages: store.totalPages)
        XCTAssertEqual(mounted42, [41, 42, 43])
        for p in mounted42 {
            XCTAssertNotNil(store.loadedPages[p], "Mounted page \(p) must remain loaded (never evicted to ProgressView spinner)")
            XCTAssertNotNil(store.pageDecorations[p], "Mounted page \(p) must have cached decorations")
            XCTAssertNotNil(store.shapedPages[p], "Mounted page \(p) must be HarfBuzz-shaped")
        }
        XCTAssertNil(store.shapedPages[40], "Unmounted p-2 page 40 must NOT waste Phase 2 shaping CPU")
        XCTAssertNil(store.shapedPages[44], "Unmounted p+2 page 44 must NOT waste Phase 2 shaping CPU")

        // 3. Non-Basmala Page 42 (2:255) cache hit: repeated loadWindowAround(42) MUST NOT respawn hydration or shaping!
        XCTAssertNil(store.pageBasmalaTexts[42], "Page 42 (Al-Baqarah 2:253-256) has no Basmala line")
        let hydrationDispatchesBefore = store.windowHydrationDispatchCount
        let shapingDispatchesBefore = store.shapingDispatchCount

        store.loadWindowAround(42)
        XCTAssertEqual(
            store.windowHydrationDispatchCount,
            hydrationDispatchesBefore,
            "Repeated loadWindowAround(42) on non-Basmala page MUST hit cache in O(1) without respawning windowHydrationTask"
        )
        XCTAssertEqual(
            store.shapingDispatchCount,
            shapingDispatchesBefore,
            "Repeated loadWindowAround(42) MUST NOT respawn shapingTask when active window is already shaped"
        )

        // Switching theme (Light -> Dark) re-shapes colors but MUST STILL hit Phase 1 layout/decoration/basmala cache!
        store.setReadingTheme(.darkNavy)
        XCTAssertEqual(
            store.windowHydrationDispatchCount,
            hydrationDispatchesBefore,
            "Theme change on already-hydrated non-Basmala page MUST NOT respawn Phase 1 windowHydrationTask"
        )
        // Cancel background dark-mode shaping before exiting test so debug-build HarfBuzz doesn't linger.
        store.setReadingMode(.verseByVerse)
        await store.awaitPendingLoads()
    }
}
