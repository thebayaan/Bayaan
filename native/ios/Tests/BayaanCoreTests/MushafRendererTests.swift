import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import SwiftUI
import XCTest

final class MushafRendererTests: XCTestCase {
    func testCanonical21TajweedRulesReadingThemesAndHighlights() {
        // 20 canonical Hafs Tajweed rules + 1 non-Hafs Silah (`#8A4FFF`) = 21 canonical entries
        XCTAssertEqual(TajweedRule.allCases.count, 21)
        XCTAssertEqual(TajweedRule.hafsRules.count, 20)
        XCTAssertEqual(TajweedRule.silah.lightColorHex & 0x00FF_FFFF, 0x8A4FFF)
        for rule in TajweedRule.allCases {
            XCTAssertNotNil(TajweedRule.fromRuleKey(rule.rawValue))
            _ = rule.color(isDarkMode: false)
            _ = rule.color(isDarkMode: true)
        }

        // 14 Reading themes (7 Light + 7 Dark), 4 Allah-name palettes, 5 Pastel highlight swatches + Bookmark teal
        XCTAssertEqual(ReadingThemeId.allCases.count, 14)
        XCTAssertEqual(ReadingThemeId.lightThemes.count, 7)
        XCTAssertEqual(ReadingThemeId.darkThemes.count, 7)
        XCTAssertEqual(AllahNameHighlightPalette.allCases.count, 4)
        XCTAssertEqual(BayaanHighlightPalette.swatches.count, 5)
        XCTAssertEqual(BayaanHighlightPalette.bookmarkTealArgb, 0x5740BEBE)
    }

    @MainActor
    func testRewayahTaxonomyEightBundledIndoPakAndTajweedHafsOnlyGating() throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 1)

        // 1. All 20 canonical taxonomy entries: 8 bundled (hasTextData) + 12 taxonomy-only
        let taxonomy = adapter.rewayahTaxonomy()
        XCTAssertEqual(taxonomy.count, 20)
        XCTAssertEqual(taxonomy.filter(\.hasTextData).count, 8)
        XCTAssertEqual(taxonomy.filter { !$0.hasTextData }.count, 12)
        XCTAssertEqual(adapter.resolveRewayahSlug("al-susi")?.bundledId, .susi)
        XCTAssertNil(adapter.resolveRewayahSlug("hisham")?.bundledId)
        XCTAssertEqual(adapter.allahNameHighlightOptions().count, 4)
        XCTAssertEqual(adapter.verseHighlightPalette().count, 6) // 5 verse colors + 1 bookmark tint

        // 2. IndoPak (`dk_indopak`) strictly Hafs-only gated
        XCTAssertEqual(store.rewayah, .hafs)
        XCTAssertTrue(store.setRenderer(.dkIndopak))
        XCTAssertEqual(store.renderer, .dkIndopak)

        // Switching from Hafs + IndoPak -> Warsh MUST auto-switch renderer to `dk_v2` (Madani 1421) with toast
        store.setRewayah(.warsh)
        XCTAssertEqual(store.rewayah, .warsh)
        XCTAssertEqual(store.renderer, .dkV2)
        XCTAssertNotNil(store.activeToast)

        // Attempting to pick IndoPak while on Warsh MUST be refused with toast & leave renderer unchanged
        store.dismissToast()
        XCTAssertFalse(store.setRenderer(.dkIndopak))
        XCTAssertEqual(store.renderer, .dkV2)
        XCTAssertNotNil(store.activeToast)

        // 3. Tajweed is strictly Hafs-only gated
        store.setTajweedEnabled(true)
        XCTAssertFalse(store.effectiveTajweedEnabled, "Tajweed must be disabled on non-Hafs rewayat (Warsh)")
        XCTAssertTrue(store.effectiveRewayahDiffsEnabled, "Rewayah diffs apply on non-Hafs rewayat")

        // 4. QCF 1440 (`qcf_v2`) falls back transparently to DK Madani 1421 on non-Hafs and returns to QCF on Hafs
        XCTAssertTrue(store.setRenderer(.qcfV2))
        XCTAssertTrue(store.rendererResolution.usesDkFallback)
        XCTAssertFalse(store.rendererResolution.usesQcfGlyphs)

        store.setRewayah(.hafs)
        XCTAssertEqual(store.renderer, .qcfV2)
        XCTAssertTrue(store.rendererResolution.usesQcfGlyphs)
        XCTAssertFalse(store.rendererResolution.usesDkFallback)
        XCTAssertTrue(store.effectiveTajweedEnabled, "Tajweed becomes active again when returning to Hafs")
        XCTAssertFalse(store.effectiveRewayahDiffsEnabled, "Rewayah diffs are inactive on Hafs")
    }

    func testQcfV4FontPathsLegacySweepPatchingLruAndOffMainThreadLayout() async throws {
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live QCF V4 test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)

        let docsDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan-m2-qcf-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: docsDir) }

        // 1. Canonical path `Documents/qcf-fonts/p{page}-v4.ttf` & CDN URL
        let p1Path = try XCTUnwrap(adapter.qcfFontPathForPage(documentsDir: docsDir.path, pageNumber: 1))
        XCTAssertTrue(p1Path.hasSuffix("/qcf-fonts/p1-v4.ttf"), "Expected canonical p1-v4.ttf path, got \(p1Path)")
        XCTAssertFalse(adapter.isQcfPageReady(documentsDir: docsDir.path, pageNumber: 1))

        let plan = try XCTUnwrap(adapter.planQcfPageDownload(documentsDir: docsDir.path, pageNumber: 1))
        let spec = try XCTUnwrap(plan.specs.first)
        XCTAssertEqual(spec.url, "https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p1.ttf")
        XCTAssertTrue(spec.finalPath.hasSuffix("/qcf-fonts/p1-v4.ttf"))

        // 2. Legacy `QCF2\d{3}.ttf(.download)?` sweep
        let fontsDir = docsDir.appendingPathComponent("qcf-fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: fontsDir, withIntermediateDirectories: true)
        let legacy1 = fontsDir.appendingPathComponent("QCF2001.ttf")
        let legacy2 = fontsDir.appendingPathComponent("QCF2002.ttf.download")
        try Data(repeating: 0xAB, count: 512).write(to: legacy1)
        try Data(repeating: 0xCD, count: 256).write(to: legacy2)

        let sweep = try XCTUnwrap(adapter.qcfSweepLegacyFonts(documentsDir: docsDir.path))
        XCTAssertEqual(sweep.removedLegacyFiles, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy1.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy2.path))

        // 3. Atomic `.part` staging + `qcfCommitStagedFont` + `v4-dark` / `v4-mono` patching
        let ttfBytes = buildMinimalValidQcfTtf()
        let stagedPart = URL(fileURLWithPath: p1Path + ".part")
        try ttfBytes.write(to: stagedPart)
        let committedPath = try XCTUnwrap(adapter.qcfCommitStagedFont(documentsDir: docsDir.path, pageNumber: 1))
        XCTAssertEqual(committedPath, p1Path)
        XCTAssertTrue(adapter.isQcfPageReady(documentsDir: docsDir.path, pageNumber: 1))

        let darkBytes = adapter.patchQcfFontVariant(ttfBytes: ttfBytes, variant: .v4Dark)
        let monoBytes = adapter.patchQcfFontVariant(ttfBytes: ttfBytes, variant: .v4Mono)
        XCTAssertEqual(darkBytes.count, ttfBytes.count)
        XCTAssertNotEqual(darkBytes, ttfBytes, "v4-dark must patch CPAL dark palette entries")
        XCTAssertNotEqual(monoBytes, ttfBytes, "v4-mono must patch COLR table tag")

        // 4. Shared 24-typeface LRU across `v4` / `v4-dark` / `v4-mono`
        for page in UInt16(1)...24 {
            let variant: QcfFontVariantKind = switch page % 3 {
            case 0: .v4Mono
            case 1: .v4
            default: .v4Dark
            }
            let res = try XCTUnwrap(adapter.qcfRecordTypefaceLoaded(pageNumber: page, variant: variant, byteSize: 120_000))
            XCTAssertNil(res.evictedPage)
            XCTAssertEqual(res.capacity, 24)
        }
        let res25 = try XCTUnwrap(adapter.qcfRecordTypefaceLoaded(pageNumber: 25, variant: .v4, byteSize: 120_000))
        XCTAssertEqual(res25.evictedPage, 1)
        XCTAssertEqual(res25.evictedVariant, "v4")
        XCTAssertEqual(res25.liveCount, 24)

        let stats = try XCTUnwrap(adapter.qcfCacheStats(documentsDir: docsDir.path))
        XCTAssertEqual(stats.loadedTypefaces, 24)
        XCTAssertEqual(stats.downloadedPagesOnDisk, 1)
        XCTAssertEqual(stats.evictions, 1)

        // 5. Off-main-thread `layoutQcfPageByNumber` + O(1) `hitTestQcfPage`
        let offMainResult: (wasOffMain: Bool, lines: [QcfPlacedLineModel], hit: QcfWordHitModel?) = await Task.detached(priority: .userInitiated) {
            let offMain = !isRunningOnMainThread()
            let lines = adapter.layoutQcfPageByNumber(
                pageNumber: 1,
                fontTtfBytes: ttfBytes,
                contentWidth: 350,
                contentHeight: 600,
                contentMarginLeft: 15,
                paddingTop: 20,
                baseLineHeight: 40,
                centerOpeningPages: true
            )
            var hit: QcfWordHitModel?
            if let firstLine = lines.first(where: { !$0.wordXs.isEmpty }) {
                let x = firstLine.wordXs[0] + firstLine.wordWidths[0] * 0.5
                let y = firstLine.yTop + firstLine.height * 0.5
                hit = adapter.hitTestQcfPage(pageNumber: 1, x: x, y: y)
            }
            return (offMain, lines, hit)
        }.value

        XCTAssertTrue(offMainResult.wasOffMain, "QCF layout must run off the main thread for 120 Hz scrolling")
        XCTAssertFalse(offMainResult.lines.isEmpty)
        XCTAssertEqual(offMainResult.hit?.wordIndex, 0)
    }

    // MARK: - Gate 1 & Gate 2 Repair Regression Tests

    @MainActor
    func testIndoPakStrictly604pDefaultDkV1AndBasmalaOverrides() async throws {
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live 604p & Basmala test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 1)
        await store.awaitPendingLoads()

        // MINOR-1: Default renderer matches origin/develop dk_v1 (.madani1405)
        XCTAssertEqual(store.renderer, .dkV1)
        XCTAssertEqual(store.scriptOption, .madani1405)

        // BLOCKER-5: IndoPak (`dk_indopak`) strictly 604 pages across spreads, jump, decorations, drag-select & VBV
        XCTAssertTrue(store.setRenderer(.dkIndopak))
        XCTAssertEqual(store.totalPages, 604)
        XCTAssertEqual(store.script, .madani1421)
        XCTAssertEqual(store.currentSpread.totalSpreads, 302)
        store.jumpToVerse(BayaanCoreModels.VerseKey(surah: 2, ayah: 255))
        await store.awaitPendingLoads()
        XCTAssertEqual(store.currentPage, 42, "2:255 MUST land on 604p Page 42 under dk_indopak")
        XCTAssertEqual(store.pageDecorations[42]?.pageNumber, 42)
        store.setReadingMode(.verseByVerse)
        await store.awaitPendingLoads()
        XCTAssertTrue(store.verseByVerseItems.contains { $0.verseKey == BayaanCoreModels.VerseKey(surah: 2, ayah: 255) })

        // BLOCKER-3: pageBasmalaTexts populated & Al-Susi Surah 14 (Page 255) + line-1 Basmala (Page 77)
        store.setReadingMode(.classicPage)
        store.setRewayah(.susi)
        store.onPageSettled(255)
        await store.awaitPendingLoads()
        let susiPage255Decorations = adapter.getPageDecorationsForRewayah(script: .madani1421, rewayah: .susi, page: 255)
        let hafsBasmala = adapter.getRewayahBasmalaText(rewayah: .hafs, surah: 14)
        let susiBasmala14 = adapter.getRewayahBasmalaText(rewayah: .susi, surah: 14)
        XCTAssertNotEqual(susiBasmala14, hafsBasmala, "Al-Susi Surah 14 Basmala must differ from Hafs")
        XCTAssertTrue(
            susiPage255Decorations.basmalaMarkers.contains { $0.surahNumber == 14 && $0.text == susiBasmala14 },
            "Page 255 decorations must carry Al-Susi Surah 14 bySurah Basmala override"
        )
        XCTAssertEqual(store.pageBasmalaTexts[255], susiBasmala14, "MushafReaderStore.pageBasmalaTexts must be populated")

        // Line-1 Basmala page (Page 77 = Surah 4 Al-Nisa starts with Basmala on line 1)
        let page77Decorations = adapter.getPageDecorationsForRewayah(script: .madani1421, rewayah: .susi, page: 77)
        let line1Basmala = page77Decorations.basmalaMarkers.first { $0.lineNumber == 1 }
        XCTAssertNotNil(line1Basmala, "Line-1 Basmala page 77 must resolve its Basmala marker")
        XCTAssertEqual(line1Basmala?.surahNumber, 4)
    }

    @MainActor
    func testQcfAyahEndRustAllahWordKeysShaperFontScaleAndHafsNoSilah() throws {
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live QCF/Tajweed/shaper test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)

        // MAJOR-1: QCF compact page 1 must mark isAyahEnd == true on verse-end medallion tokens (e.g. 1:1 word 5)
        let qcfPage1 = try XCTUnwrap(adapter.qcfGetPage(pageNumber: 1))
        let allQcfWords = qcfPage1.lines.flatMap(\.words)
        XCTAssertTrue(allQcfWords.contains { $0.isAyahEnd }, "QCF compact page 1 must flag ayah-end medallion words")
        let ayah1End = allQcfWords.last { $0.surah == 1 && $0.ayah == 1 }
        XCTAssertEqual(ayah1End?.isAyahEnd, true)

        // MAJOR-1: Rust `getPageAllahNameWordKeys` drives QCF divine-name highlighting
        let allahKeys = adapter.getPageAllahNameWordKeys(script: .madani1421, rewayah: .hafs, page: 1)
        XCTAssertTrue(allahKeys.contains("1:1:2"), "1:1 word 2 (ٱللَّهِ) must be returned by Rust getPageAllahNameWordKeys")

        // MAJOR-5: `shapeMushafPageForRenderer` honors explicit `fontSizePx` scale change
        let smallPage = try XCTUnwrap(adapter.shapeMushafPageForRenderer(
            renderer: .dkV2,
            rewayah: .hafs,
            page: 3,
            viewportWidth: 390,
            viewportHeight: 780,
            darkMode: false,
            tajweedEnabled: true,
            fontSizePx: 18
        ))
        let largePage = try XCTUnwrap(adapter.shapeMushafPageForRenderer(
            renderer: .dkV2,
            rewayah: .hafs,
            page: 3,
            viewportWidth: 390,
            viewportHeight: 780,
            darkMode: false,
            tajweedEnabled: true,
            fontSizePx: 28
        ))
        let smallAyahLine = try XCTUnwrap(smallPage.page.lines.first { $0.lineType == .ayah })
        let largeAyahLine = try XCTUnwrap(largePage.page.lines.first { $0.lineType == .ayah })
        XCTAssertGreaterThan(largeAyahLine.fontSize, smallAyahLine.fontSize, "fontSizePx must be honored by Rust shaper")

        // MAJOR-6: Hafs verse containing U+06E5 (small waw) / U+06E6 (small yeh) MUST NEVER emit .silah (#8A4FFF)
        let hafsSmallWawText = "بِهِۦ وَمَا لَهُۥ"
        let spans = adapter.getVerseTajweedSpans(
            verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 26),
            text: hafsSmallWawText,
            darkMode: false
        )
        XCTAssertFalse(
            spans.contains { $0.ruleKey == TajweedRule.silah.rawValue || ($0.colorArgb & 0x00FF_FFFF) == 0x008A_4FFF },
            "Hafs small waw/yeh (U+06E5/U+06E6) MUST NEVER be tagged as non-Hafs .silah (#8A4FFF)"
        )
    }

    @MainActor
    func testRegressionD102D103D108MushafSettingsPersistenceAndScaling() throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(
            engine: rust,
            player: player,
            dataSource: adapter,
            initialPage: 1,
            deferInitialLoad: true
        )

        // 1. D1-02 / D3-P1-3: Scroll direction persists to BOTH app:settings:v1 and ui.mushafScrollDirection
        XCTAssertEqual(store.scrollDirection, "horizontal")
        XCTAssertFalse(store.isVerticalScroll)
        store.setScrollDirection("vertical")
        XCTAssertEqual(store.scrollDirection, "vertical")
        XCTAssertTrue(store.isVerticalScroll)
        XCTAssertEqual(try rust.getAppSettings().scrollDirection, "vertical")
        XCTAssertEqual(try rust.getPreference(key: MushafReaderStore.scrollDirectionPrefKey), "vertical")

        // 2. D1-03 / D3-04: Translation & Transliteration font size steppers persist & compute exact pt sizes
        //    Formula: `actualFontSize(forDisplayLevel: L) = 10 + (L - 1) * 4` (L=3 -> 18pt, L=7 -> 34pt, L=8 -> 38pt)
        store.setTranslationFontSizeLevel(8)
        XCTAssertEqual(store.translationFontSizeLevel, 8)
        XCTAssertEqual(store.translationFontSizePt, 38, accuracy: 0.01)
        XCTAssertEqual(try rust.getPreference(key: MushafReaderStore.translationFontSizePrefKey), "8")

        store.setTransliterationFontSizeLevel(7)
        XCTAssertEqual(store.transliterationFontSizeLevel, 7)
        XCTAssertEqual(store.transliterationFontSizePt, 34, accuracy: 0.01)
        XCTAssertEqual(try rust.getPreference(key: MushafReaderStore.transliterationFontSizePrefKey), "7")

        // 3. D1-08: keepScreenOn persists to app:settings:v1.keepScreenAwake
        store.keepScreenOn = false
        XCTAssertFalse(try rust.getAppSettings().keepScreenAwake)

        // 4. D3-05: appearanceMode persists to app:settings:v1.appearanceMode
        store.setAppearanceMode(.dark)
        XCTAssertEqual(store.appearanceMode, .dark)
        XCTAssertEqual(try rust.getAppSettings().appearanceMode, "dark")

        // 5. Reopening a fresh MushafReaderStore hydrates EVERY persisted setting accurately
        let reopened = MushafReaderStore(
            engine: rust,
            player: player,
            dataSource: adapter,
            initialPage: 1,
            deferInitialLoad: true
        )
        XCTAssertEqual(reopened.scrollDirection, "vertical")
        XCTAssertTrue(reopened.isVerticalScroll)
        XCTAssertEqual(reopened.translationFontSizeLevel, 8)
        XCTAssertEqual(reopened.transliterationFontSizeLevel, 7)
        XCTAssertFalse(reopened.keepScreenOn)
        XCTAssertEqual(reopened.appearanceMode, .dark)
    }
}
