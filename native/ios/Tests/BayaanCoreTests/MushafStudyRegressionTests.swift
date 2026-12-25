import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import SwiftUI
import XCTest

final class MushafStudyRegressionTests: XCTestCase {
    @MainActor
    func testRegressionD307D317D403D606SpreadWindowThemesHydrationBulkNotesAndAnchorParsing() async throws {
        // 1. D4-03: 3-part "S:A:W" and 2-part "S:A" deep-link anchor parsing
        let threePart = MushafReaderView.parseAnchor("2:255:3")
        XCTAssertEqual(threePart?.verseKey, BayaanCoreModels.VerseKey(surah: 2, ayah: 255))
        XCTAssertEqual(threePart?.wordPosition, 3)

        let twoPart = MushafReaderView.parseAnchor("1:7")
        XCTAssertEqual(twoPart?.verseKey, BayaanCoreModels.VerseKey(surah: 1, ayah: 7))
        XCTAssertNil(twoPart?.wordPosition)

        XCTAssertNil(MushafReaderView.parseAnchor("2:255:0"))
        XCTAssertNil(MushafReaderView.parseAnchor("2:255:bad"))
        XCTAssertNil(MushafReaderView.parseAnchor("999:1"))
        XCTAssertNil(MushafReaderView.parseAnchor(""))

        // 2. D3-07: Effective iPad landscape dual-spread expands activeWindowPages to prevent facing-page eviction
        let rust = try UniFfiBayaanEngine.inMemory()
        let page1Stub = BayaanCoreModels.PageLayout(
            pageNumber: 1,
            script: .madani1421,
            rewayah: .hafs,
            juzNumber: 1,
            hizbNumber: 1,
            lines: [
                BayaanCoreModels.MushafLine(
                    lineNumber: 1,
                    lineType: .ayah,
                    isCentered: false,
                    surahNumber: 1,
                    words: [
                        BayaanCoreModels.MushafWord(id: 1, verseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 1), position: 1, text: "بِسْمِ", isAyahEnd: false),
                        BayaanCoreModels.MushafWord(id: 2, verseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 2), position: 1, text: "ٱلْحَمْدُ", isAyahEnd: false),
                        BayaanCoreModels.MushafWord(id: 3, verseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 3), position: 1, text: "ٱلرَّحْمَـٰنِ", isAyahEnd: false),
                    ]
                ),
            ]
        )
        let adapter = LiveRustMushafStudyAdapter(rust: rust, stubPageLayouts: [1: page1Stub])
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(
            engine: rust,
            player: player,
            dataSource: adapter,
            initialPage: 1,
            deferInitialLoad: true
        )

        XCTAssertEqual(store.activeWindowPages(centerPage: 10), Set([9, 10, 11]))
        store.setEffectiveDualSpread(true)
        // Page 10 sits on facing spread [10, 9]; 3-spread window covers prev [8, 7], current [10, 9], next [12, 11].
        XCTAssertEqual(store.activeWindowPages(centerPage: 10), Set([7, 8, 9, 10, 11, 12]))
        store.setEffectiveDualSpread(false)

        // 3. D6-06: Bulk refreshAnnotations() detects both single-verse & multi-verse notes without N+1 loop
        rust.upsertNote(
            BayaanCoreModels.VerseNote(
                id: "note-single-1-1",
                verseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 1),
                body: "Opening reflection",
                tags: [],
                updatedAtMs: 1_000
            )
        )
        try rust.addMultiVerseNote(
            MultiVerseNoteModel(
                id: "note-multi-1-2-3",
                verseKey: "1:2",
                surahNumber: 1,
                ayahNumber: 2,
                content: "Praise and mercy range reflection",
                verseKeys: ["1:2", "1:3"],
                tags: [],
                rewayahId: .hafs,
                createdAtMs: 2_000,
                updatedAtMs: 2_000
            )
        )
        store.loadWindowAround(1)
        await store.awaitPendingLoads()
        store.refreshAnnotations()
        XCTAssertTrue(store.notedVerses.contains(BayaanCoreModels.VerseKey(surah: 1, ayah: 1)))
        XCTAssertTrue(store.notedVerses.contains(BayaanCoreModels.VerseKey(surah: 1, ayah: 2)))
        XCTAssertTrue(store.notedVerses.contains(BayaanCoreModels.VerseKey(surah: 1, ayah: 3)))

        // 4. D3-17: Toggling showThemes while a hydration task is already in-flight on the exact
        //    same missing page set ([10, 9, 11]) MUST NOT be skipped by a colliding `hydrationKey`
        //    (which previously omitted `showThemes` & `drawsQcf`).
        store.onPageSettled(10)
        let dispatchesBefore = store.windowHydrationDispatchCount
        store.setShowThemes(true)
        await store.awaitPendingLoads()
        XCTAssertGreaterThan(
            store.windowHydrationDispatchCount,
            dispatchesBefore,
            "Toggling showThemes mid-hydration must invalidate hydrationKey and dispatch theme hydration"
        )
    }

    @MainActor
    func testRegressionD603D318HifzAudioMeterIsolationAndModelDownloadDeduplication() async throws {
        // 1. D6-03: HifzAudioMeterState updates waveform/micLevel independently of HifzUiState
        let meter = HifzAudioMeterState()
        let uiSnapshot = HifzUiState()
        meter.update(level: 0.72, isSpeech: true)
        XCTAssertEqual(meter.micLevel, 0.72, accuracy: 0.001)
        XCTAssertTrue(meter.isSpeechActive)
        XCTAssertEqual(meter.waveformBars.last ?? 0, 0.72, accuracy: 0.001)
        XCTAssertEqual(uiSnapshot.micLevel, 0, "Meter updates must remain isolated from HifzUiState")
        meter.reset()
        XCTAssertFalse(meter.isSpeechActive)
        XCTAssertEqual(meter.micLevel, 0)
        XCTAssertTrue(meter.waveformBars.allSatisfy { $0 == 0 })

        // 2. D3-18: Concurrent TilawaModelManager.ensureModels calls deduplicate onto one active task
        final class CountingSlowDownloader: ArtifactDownloading, @unchecked Sendable {
            private let lock = NSLock()
            private var calls: Int = 0
            var invocationCount: Int { lock.withLock { calls } }

            func download(
                from remoteURL: URL,
                to destinationPartURL: URL,
                expectedBytes: Int64,
                onProgress: @escaping @Sendable (_ downloaded: Int64, _ total: Int64) -> Void
            ) async throws {
                lock.withLock { calls += 1 }
                try await Task.sleep(nanoseconds: 60_000_000)
                throw TilawaDownloadError.cancelled
            }
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan-d318-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let downloader = CountingSlowDownloader()
        let manager = TilawaModelManager(
            documentsDirectory: tempDir,
            modelsDirectory: tempDir.appendingPathComponent("recitation", isDirectory: true),
            downloader: downloader
        )

        async let first = manager.ensureModels(includeJudge: true)
        async let second = manager.ensureModels(includeJudge: true)
        let (r1, r2) = await (first, second)
        if case .success = r1 { XCTFail("Expected stubbed cancellation failure") }
        if case .success = r2 { XCTFail("Expected stubbed cancellation failure") }
        XCTAssertEqual(
            downloader.invocationCount,
            1,
            "Concurrent ensureModels calls must await the single in-flight download task instead of racing on disk"
        )
    }

    @MainActor
    func testRegressionRC05RC08RC11RC12RC13RoundDMushafStudySpreadDeepLinkAndPolish() throws {
        // 1. RC-05: Compact phone landscape (874x402 w/ 59pt Dynamic Island insets) produces
        //    uncrushed, vertically scrollable 15-line metrics and trims short-page top slack on Page 2.
        let standardMetrics = MushafPageFrameView.computePhoneLandscapeMetrics(
            viewportSize: CGSize(width: 874, height: 402),
            safeTop: 0,
            safeBottom: 21,
            safeLeft: 59,
            safeRight: 59,
            pageNumber: 106,
            lineCount: 15
        )
        XCTAssertEqual(standardMetrics.pageWidth, 756, accuracy: 0.5) // the full width between the cutouts
        XCTAssertGreaterThan(standardMetrics.cardHeight, 1000, "15-line landscape canvas must scroll vertically rather than squeezing into 402pt")
        XCTAssertGreaterThanOrEqual(standardMetrics.baseLineHeight, 60, "Line height must stay well above glyph height to prevent overlapping calligraphy")
        XCTAssertEqual(standardMetrics.shortTopOffset, 0, accuracy: 0.01)

        let openingMetrics = MushafPageFrameView.computePhoneLandscapeMetrics(
            viewportSize: CGSize(width: 874, height: 402),
            safeTop: 0,
            safeBottom: 21,
            safeLeft: 59,
            safeRight: 59,
            pageNumber: 2,
            lineCount: 8
        )
        XCTAssertLessThan(openingMetrics.shortTopOffset, 0, "Opening pages 1-2 must trim blank top slack in scrollable landscape")
        XCTAssertLessThan(openingMetrics.cardHeight, standardMetrics.cardHeight)

        // 2. RC-08: Word Study placeholder resolution, WBW Arabic morph colon anchoring,
        //    Rasm LTR BiDi isolation, and Tanzil source citation formatting.
        let vk2_2 = BayaanCoreModels.VerseKey(surah: 2, ayah: 2)
        let verseWords: [BayaanCoreModels.WbwWord] = [
            .init(id: 1, verseKey: vk2_2, position: 1, textUthmani: "ذَٰلِكَ", translation: "That", transliteration: "dhalika"),
            .init(id: 2, verseKey: vk2_2, position: 2, textUthmani: "ٱلْكِتَٰبُ", translation: "the Book", transliteration: "al-kitabu"),
            .init(id: 3, verseKey: vk2_2, position: 3, textUthmani: "لَا", translation: "no", transliteration: "la"),
            .init(id: 4, verseKey: vk2_2, position: 4, textUthmani: "رَيْبَۛ", translation: "doubt", transliteration: "rayba"),
        ]
        let resolvedIrab = WordStudyTextFormatter.resolveWordRefPlaceholders(
            "بدل من {{1}}، والجملة {{3}} {{4}} خبر ثانٍ.",
            verseKey: vk2_2,
            verseWords: verseWords,
            engine: nil,
            language: .en
        )
        XCTAssertFalse(resolvedIrab.contains("{{"), "No raw {{N}} placeholders may survive formatting: \(resolvedIrab)")
        XCTAssertTrue(resolvedIrab.contains("«ذَٰلِكَ»"))
        XCTAssertTrue(resolvedIrab.contains("«لَا»"))
        XCTAssertTrue(resolvedIrab.contains("«رَيْبَ»"), "Waqf mark U+06DB must be stripped by quotableWord")

        let morphChip = WordStudyTextFormatter.formatMorphChipText(label: "الأصل المعجمي", value: "ذلك")
        XCTAssertTrue(morphChip.hasPrefix("\u{200F}الأصل المعجمي\u{200F}: "))
        XCTAssertTrue(morphChip.contains("\u{2068}ذلك\u{2069}"))

        let rasmLtr = WordStudyTextFormatter.formatRasmExplanation("ا is not written in the mushaf.", isRTL: false)
        XCTAssertTrue(rasmLtr.hasPrefix("\u{200E}\u{2068}ا\u{2069}"))
        XCTAssertTrue(rasmLtr.hasSuffix("in the mushaf."))

        let rasmSources = [
            WordStudySourceModel(id: 1, ord: 1, nameAr: "تنزيل", nameEn: "Tanzil", authorAr: "", authorEn: ""),
        ]
        let rasmCitation = WordStudyTextFormatter.formatRasmSourceCitation(sources: rasmSources, engine: nil, language: .en)
        XCTAssertNotNil(rasmCitation)
        XCTAssertTrue(rasmCitation?.contains("Tanzil") == true)

        // 3. RC-11: Dual-spread fixed-count RTL collection index bijection across all 302 spreads.
        let totalSpreads = 302
        for spread in [0, 1, 2, 150, 301] {
            let item = MushafSpreadView.collectionItemIndex(forSpreadIndex: spread, totalSpreads: totalSpreads)
            XCTAssertEqual(item, totalSpreads - 1 - spread)
            XCTAssertEqual(
                MushafSpreadView.spreadIndex(forCollectionItem: item, totalSpreads: totalSpreads),
                spread
            )
        }
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 5, currentPage: 5, totalPages: 604))
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 6, currentPage: 5, totalPages: 604))
        XCTAssertFalse(MushafSpreadView.isPageInActiveSpread(pageNumber: 4, currentPage: 5, totalPages: 604))

        // 4. RC-12: Transient deep-link ?theme=dark / ?theme=light resolves paired theme cleanly
        //    without mutating AppSettingsStore or persisted user.db!
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan-rc12-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = tmpDir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)
        let settings = AppSettingsStore(engine: engine)
        settings.readingTheme = .cream
        let beforeTheme = try engine.getPreference(key: "ui.activeReadingThemeId")

        let darkTransient = BayaanRootView.resolveTransientReadingTheme(
            for: .dark,
            currentPersisted: settings.readingTheme,
            engine: engine
        )
        XCTAssertTrue(darkTransient.isDark, "?theme=dark must resolve to a dark reading theme")
        XCTAssertEqual(settings.readingTheme, .cream, "Transient theme resolution must not mutate settingsStore")
        XCTAssertEqual(try engine.getPreference(key: "ui.activeReadingThemeId"), beforeTheme, "Transient theme resolution must not clobber user.db")

        let lightTransient = BayaanRootView.resolveTransientReadingTheme(
            for: .light,
            currentPersisted: .oled,
            engine: engine
        )
        XCTAssertFalse(lightTransient.isDark, "?theme=light from OLED must resolve to a light reading theme")

        // 5. RC-13: Deepened Light-mode active Surah title palette stops exist and are distinct.
        XCTAssertEqual(SurahActiveTitlePalette.lightColorsHex.count, 12)
        XCTAssertEqual(SurahActiveTitlePalette.lightPair(for: 1).count, 2)
    }

    func testRegressionRE01RE02RE06RE10RoundEIconIsolationJuzLookupMedallionGlueAndReciterFormatting() async {
        // 1. RE-01: BayaanIconView & BayaanExtendedIconView nonisolated Canvas builders execute safely
        //    off @MainActor (Task.detached) without hitting Swift 6 MainActor isolation assertions.
        let builtOffMain = await Task.detached(priority: .userInitiated) { () -> Bool in
            let primaryLayers = BayaanIcon.heart.resolvedPaths(filled: true)
            let primaryRenderer: @Sendable (inout GraphicsContext, CGSize) -> Void =
                BayaanIconView.makeLayerRenderer(
                    layers: primaryLayers,
                    rawScale: 1.0,
                    size: 22,
                    color: .primary,
                    secondaryColor: nil
                )
            _ = primaryRenderer
            _ = BayaanIconView.makeLayerCanvas(
                for: .heart,
                size: 22,
                color: .primary,
                secondaryColor: nil,
                filled: true
            )
            _ = BayaanIconView.makeLayerCanvas(
                for: .makkah,
                size: 20,
                color: .primary,
                secondaryColor: .secondary,
                filled: false
            )
            let extLayers = BayaanExtendedIcon.featherBookmark.resolvedPaths()
            _ = BayaanExtendedIconView.makeLayerCanvas(
                for: .featherBookmark,
                size: 20,
                color: .primary,
                secondaryColor: nil
            )
            return !primaryLayers.isEmpty && !extLayers.isEmpty
        }.value
        XCTAssertTrue(builtOffMain, "Icon Canvas builders must execute cleanly on background threads off @MainActor")

        // 2. RE-02: Canonical MushafMetadata Juz lookup never falls back to Juz 1 on mid-Mushaf pages.
        XCTAssertEqual(MushafMetadata.juzForPage(1), 1)
        XCTAssertEqual(MushafMetadata.juzForPage(50), 3)
        XCTAssertEqual(MushafMetadata.juzForPage(106), 6)
        XCTAssertEqual(MushafMetadata.juzForPage(50, script: .qcfV2), 3)
        XCTAssertEqual(MushafMetadata.juzForPage(106, script: .qcfV2), 6)
        XCTAssertEqual(MushafMetadata.juzForPage(604, script: .qcfV2), 30)

        // 3. RE-06: Reading List ayah-end medallion uses non-breaking joiner (\u{00A0}) and
        //    Page 2 (Al-Baqarah) disables wide basm=1 stretching while Pages 3+ enable it.
        XCTAssertTrue(VerseByVerseView.ayahMedallionJoiner.contains("\u{00A0}"))
        let glued = VerseByVerseView.joinedArabicVerseText(
            words: ["ذَٰلِكَ", "ٱلْكِتَٰبُ", "لَا", "رَيْبَ", "فِيهِ"],
            ayahMedallionText: "\u{06DD}٢"
        )
        XCTAssertTrue(
            glued.contains("فِيهِ\u{00A0}"),
            "Ayah-end medallion must be glued to the last word with NBSP to prevent orphan trailing lines: \(glued)"
        )
        XCTAssertFalse(
            glued.contains("فِيهِ \u{06DD}"),
            "Breakable ASCII space before ayah-end medallion must not be emitted"
        )
        XCTAssertFalse(VerseByVerseView.shouldUseBasmOpentypeFeature(pageNumber: 1, surahId: 1))
        XCTAssertFalse(VerseByVerseView.shouldUseBasmOpentypeFeature(pageNumber: 2, surahId: 2))
        XCTAssertTrue(VerseByVerseView.shouldUseBasmOpentypeFeature(pageNumber: 50, surahId: 3))
        XCTAssertTrue(VerseByVerseView.shouldUseBasmOpentypeFeature(pageNumber: 604, surahId: 112))

        // 4. RE-10: Reciters singular/plural formatting & unique rewayat count consistency.
        XCTAssertEqual(M5Formatting.recitersFoundLabel(1, engine: nil, language: .en), "1 reciter found")
        XCTAssertEqual(M5Formatting.recitersFoundLabel(0, engine: nil, language: .en), "0 reciters found")
        XCTAssertEqual(M5Formatting.recitersFoundLabel(2, engine: nil, language: .en), "2 reciters found")
        XCTAssertEqual(M5Formatting.recitersFoundLabel(1, engine: nil, language: .ar), "قارئ واحد")
        XCTAssertEqual(M5Formatting.recitersFoundLabel(2, engine: nil, language: .ar), "قارئان")
        XCTAssertEqual(M5Formatting.recitersFoundLabel(5, engine: nil, language: .ar), "5 قرّاء")

        let multiStyleHafsReciter = CatalogReciter(
            id: "rec-test",
            name: "Test Reciter",
            slug: "test-reciter",
            rewayat: [
                CatalogRewayatStream(id: "r1", reciterId: "rec-test", rawName: "Hafs A'n Assem", slug: "hafs", displayName: "Hafs", rawStyle: "murattal", style: .murattal, serverUrl: "https://example.com/1/"),
                CatalogRewayatStream(id: "r2", reciterId: "rec-test", rawName: "Hafs A'n Assem", slug: "hafs", displayName: "Hafs", rawStyle: "mojawwad", style: .mojawwad, serverUrl: "https://example.com/2/"),
                CatalogRewayatStream(id: "r3", reciterId: "rec-test", rawName: "Warsh A'n Nafi'", slug: "warsh", displayName: "Warsh", rawStyle: "murattal", style: .murattal, serverUrl: "https://example.com/3/"),
            ]
        )
        XCTAssertEqual(M5Formatting.countUniqueRewayat(for: multiStyleHafsReciter), 2)
        XCTAssertEqual(
            M5Formatting.browseReciterCardSubtitle(multiStyleHafsReciter, engine: nil, language: .en),
            "2 rewayat available"
        )
    }
}
