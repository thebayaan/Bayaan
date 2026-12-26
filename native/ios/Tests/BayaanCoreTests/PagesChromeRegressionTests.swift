// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import CoreText
import Foundation
import SwiftUI
import XCTest

@MainActor
private final class PagesChromeSilentBackend: AudioExecutionBackend {
    func execute(effect: BayaanCoreModels.AudioEffect) {}
    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}

final class PagesChromeRegressionTests: XCTestCase {
    // MARK: - Text weight

    func testTextWeightStrokeFollowsTheTextSize() {
        XCTAssertEqual(MushafTextWeight.normal.strokeWidth(fontSize: 40), 0)
        XCTAssertEqual(MushafTextWeight.bold.strokeWidth(fontSize: 35.6), 0.9968, accuracy: 0.0001)
        XCTAssertEqual(MushafTextWeight.bold.strokeWidth(fontSize: 19.8), 0.5544, accuracy: 0.0001)
        XCTAssertEqual(MushafTextWeight.bold.strokeWidth(fontSize: 10), 0.45, accuracy: 0.0001)
        XCTAssertEqual(MushafTextWeight.medium.strokeWidth(fontSize: 46.8), 0.702, accuracy: 0.0001)
        XCTAssertEqual(MushafTextWeight.medium.strokeWidth(fontSize: 10), 0.25, accuracy: 0.0001)
    }

    // MARK: - Surah header

    /// Al-Fath's name on a low, wide line, as in a two-page view on an iPad in landscape.
    func testSurahNameLayerHoldsTheWholeName() throws {
        BayaanAssetResolver.shared.registerAllAssets(
            additionalRoot: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("BayaanApp/Resources/bayaan_data")
        )
        let font = try XCTUnwrap(BayaanAssetResolver.shared.ctFont(filename: "surah-name-qcf.ttf", size: 24.3))
        let scalar = try XCTUnwrap(BayaanSurahHeaderGlyphs.qcfScalar(for: 48))
        var character = UniChar(scalar.value)
        var glyph: CGGlyph = 0
        XCTAssertTrue(CTFontGetGlyphsForCharacters(font, &character, &glyph, 1))
        let ink = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, nil, 1)

        let slot = CGRect(x: 0, y: 100, width: 500, height: 34.4)
        let centerY = slot.minY + slot.height * 0.54
        let ascent = CTFontGetAscent(font)
        let descent = CTFontGetDescent(font)
        let layer = MushafPageGeometry.surahNameLayerRect(
            xOrigin: slot.minX, yTop: slot.minY, lineWidth: slot.width, lineHeight: slot.height,
            centerY: centerY, ascent: ascent, descent: descent
        )
        // The baseline `drawSurahHeader` draws on; the glyph box is measured upwards from it.
        let baseline = centerY + 1.0 / 3.0 + (ascent - descent) * 0.5
        XCTAssertLessThanOrEqual(layer.minY, baseline - ink.maxY)
        XCTAssertGreaterThanOrEqual(layer.maxY, baseline - ink.minY)
        XCTAssertGreaterThan(baseline - ink.minY, slot.maxY, "the name is taller than its line")
        XCTAssertTrue(layer.contains(slot))
    }

    // MARK: - Touches

    private func line(_ yTop: CGFloat, text: Bool = true) -> MushafPageGeometry.LineBounds {
        MushafPageGeometry.LineBounds(yTop: yTop, height: 41, isText: text)
    }

    func testALineOwnsOnlyItsOwnSlot() {
        let lines = [line(0), line(41), line(82, text: false)]
        XCTAssertEqual(MushafPageGeometry.textLine(atY: 44, in: lines, margin: 4), 1)
        XCTAssertEqual(MushafPageGeometry.textLine(atY: 40.9, in: lines, margin: 4), 0)
        XCTAssertEqual(MushafPageGeometry.textLine(atY: 41, in: lines, margin: 4), 1)
        XCTAssertNil(MushafPageGeometry.textLine(atY: 83, in: lines, margin: 4), "the basmala line, not line 2")
        XCTAssertEqual(MushafPageGeometry.textLine(atY: -3, in: lines, margin: 4), 0)
        XCTAssertNil(MushafPageGeometry.textLine(atY: -5, in: lines, margin: 4))
        XCTAssertNil(MushafPageGeometry.textLine(atY: -3, in: lines))
    }

    func testTheNearestWordWinsWithoutPadding() {
        let words: [ClosedRange<CGFloat>] = [200...240, 170...199.8]
        XCTAssertEqual(MushafPageGeometry.nearestWord(toX: 199, in: words, slack: 6), 1)
        XCTAssertEqual(MushafPageGeometry.nearestWord(toX: 199.95, in: words, slack: 6), 0)
        XCTAssertEqual(MushafPageGeometry.nearestWord(toX: 245, in: words, slack: 6), 0)
        XCTAssertNil(MushafPageGeometry.nearestWord(toX: 247, in: words, slack: 6))
        XCTAssertNil(MushafPageGeometry.nearestWord(toX: 0, in: [], slack: 6))
    }

    private func word(_ id: UInt32, ayah: UInt16, x: CGFloat, width: CGFloat) -> QCFPreparedWord {
        QCFPreparedWord(
            word: QcfWordModel(id: id, surah: 2, ayah: ayah, position: 1, glyph: "a", isAyahEnd: false),
            x: x, width: width, glyphs: [], positions: []
        )
    }

    private func preparedLine(_ index: Int, yTop: CGFloat, words: [QCFPreparedWord]) -> QCFPreparedLine {
        QCFPreparedLine(
            lineIndex: index, lineNumber: UInt8(index + 1), lineType: .ayah, surahNumber: 2, yTop: yTop,
            height: 41, baseline: yTop + 30, fontSize: 22, primaryDrawFont: nil, monoDrawFont: nil,
            preparedBanner: nil, words: words
        )
    }

    func testMushaf1440TouchesFollowTheRnHitTest() {
        let page = QCFPreparedPageSnapshot(
            cacheKey: "test", pageNumber: 3, variant: .v4, hasMonoOverrideFont: false,
            contentWidth: 374, contentHeight: 615, lineLeft: 0, lineWidth: 374,
            lines: [
                preparedLine(0, yTop: 100, words: [word(1, ayah: 6, x: 200, width: 50)]),
                preparedLine(1, yTop: 141, words: [
                    word(2, ayah: 6, x: 200, width: 40), word(3, ayah: 7, x: 170, width: 29.8),
                ]),
            ]
        )
        func touched(_ x: CGFloat, _ y: CGFloat) -> UInt32? {
            page.word(at: CGPoint(x: x, y: y))?.word.id
        }
        XCTAssertEqual(touched(220, 142), 2, "the top of line 2 is line 2")
        XCTAssertEqual(touched(220, 140.9), 1)
        XCTAssertEqual(touched(199, 160), 3, "the start of a word is that word, not the one before it")
        XCTAssertEqual(touched(245, 160), 2)
        XCTAssertNil(touched(247, 160), "beyond the slack of max(gap, a quarter of the font size)")
        XCTAssertNil(touched(220, 97), "above the first line")
    }

    // MARK: - Basmala of the Mushaf 1440 pages

    func testBasmalaHighlightCoversTheWordAllah() throws {
        let table = try XCTUnwrap(DigitalKhattBasmalaGlyphs.table(for: "DigitalKhattFont.otf"))
        let allah = try XCTUnwrap(DigitalKhattBasmalaGlyphs.allahNameGlyphs(for: "DigitalKhattFont.otf"))
        // Glyphs run left to right, so the second word of the basmala lies between the second and third space.
        let spaces = table.glyphs.indices.filter { table.glyphs[$0].gid == 3 }
        XCTAssertEqual(spaces.count, 3)
        XCTAssertEqual(allah, (spaces[1] + 1)..<spaces[2])
        XCTAssertNil(DigitalKhattBasmalaGlyphs.allahNameGlyphs(for: "DigitalKhattIndoPak.otf"))
    }

    // MARK: - Juz label

    func testPageLabelNamesTheJuzThatStartsOnThePage() {
        for (page, juz) in [(61, 3), (62, 4), (121, 7), (201, 11), (502, 26), (582, 30)] as [(UInt16, Int)] {
            XCTAssertEqual(
                MushafPageFrameView.juzLabel(page: page, script: .madani1421, language: .en),
                "Juz \(juz)",
                "page \(page)"
            )
        }
    }

    // MARK: - Repeat counts of Playback Settings

    private func read(_ preferences: [String: String]) -> SavedRepeatCounts {
        SavedRepeatCounts { preferences[$0] }
    }

    func testRepeatCountsAreThoseLastPlayedFromTheSheet() {
        XCTAssertEqual(read([:]), SavedRepeatCounts(verse: 1, range: 1))

        var stored: [String: String] = [:]
        SavedRepeatCounts(verse: 3, range: 0).save { stored[$0] = $1 }
        XCTAssertEqual(read(stored), SavedRepeatCounts(verse: 3, range: 0))

        XCTAssertEqual(
            read([SavedRepeatCounts.verseKey: "9", SavedRepeatCounts.rangeKey: "x"]),
            SavedRepeatCounts(verse: 1, range: 1)
        )
    }

    func testRepeatCountsSurviveTheUpgrade() {
        let upgraded = #"{"state":{"savedVerseRepeatCount":3,"savedRangeRepeatCount":2,"rate":1},"version":1}"#
        XCTAssertEqual(read(["mushaf-player-store": upgraded]), SavedRepeatCounts(verse: 3, range: 2))
        XCTAssertEqual(
            read(["mushaf-player-store": upgraded, SavedRepeatCounts.verseKey: "2"]),
            SavedRepeatCounts(verse: 2, range: 2)
        )
        XCTAssertEqual(read(["mushaf-player-store": "{}"]), SavedRepeatCounts(verse: 1, range: 1))
    }

    // MARK: - Reading settings popover

    @MainActor
    func testReadingSettingsPopoverFitsTheWindow() {
        typealias Popover = ReadingSettingsPopover<EmptyView>
        XCTAssertEqual(Popover.popoverHeight(windowHeight: 1180), 826)
        XCTAssertEqual(Popover.popoverHeight(windowHeight: 640), 480)
        XCTAssertEqual(Popover.popoverHeight(windowHeight: 430), 330)
    }

    // MARK: - Recognition model row

    func testModelRowShowsTheDownloadProgress() {
        XCTAssertEqual(
            RecitationModelRowState(isDownloading: true, fraction: 0.4, isReady: false),
            .downloading(percent: 40)
        )
        XCTAssertEqual(RecitationModelRowState(isDownloading: false, fraction: 1, isReady: true), .downloaded)
        XCTAssertEqual(RecitationModelRowState(isDownloading: false, fraction: 0, isReady: false), .notDownloaded)
    }

    // MARK: - Marks the IndoPak font lacks

    func testFallbackGlyphsAreDrawnFromTheFontRustNames() {
        XCTAssertEqual(MushafFallbackFont.filename(family: "DigitalKhatt New Madina"), "DigitalKhattFont.otf")
        XCTAssertNil(MushafFallbackFont.filename(family: "DigitalKhatt IndoPak"))
        XCTAssertNil(MushafFallbackFont.filename(family: nil))
    }

    func testAnIndoPakPageKeepsTheMarksItsFontLacks() throws {
        let assets = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("assets-linked")
        guard FileManager.default.fileExists(atPath: assets.appendingPathComponent("mushaf").path) else {
            throw XCTSkip("assets-linked directory not available")
        }
        let adapter = LiveRustMushafStudyAdapter(rust: try UniFfiBayaanEngine.openAssetsDir(assets.path))
        // Page 4 has the small waw of 2:17, which the IndoPak font lacks.
        let shaped = try XCTUnwrap(adapter.shapeMushafPageForRenderer(
            renderer: .dkIndopak,
            rewayah: .hafs,
            page: 4,
            viewportWidth: 390,
            viewportHeight: 780,
            darkMode: false,
            tajweedEnabled: false,
            fontSizePx: nil
        ))
        XCTAssertTrue(shaped.page.lines.allSatisfy { line in line.glyphs.allSatisfy { $0.glyphId != 0 } })
        let marked = shaped.page.lines.filter { !$0.fallbackGlyphs.isEmpty }
        XCTAssertFalse(marked.isEmpty)
        XCTAssertTrue(marked.allSatisfy { MushafFallbackFont.filename(family: $0.fallbackFontFamily) != nil })
    }

    // MARK: - Search flash

    func testASearchFlashMarksTheVerseAndTheMatchedWordsOverIt() {
        let flashed = VerseKey(surah: 2, ayah: 5)
        let next = VerseKey(surah: 2, ayah: 6)
        let search = MushafSearchFlash(verse: flashed, wordPosition: nil, words: [2, 4], wordIds: nil)
        XCTAssertTrue(search.holds(wordId: 1, verseKey: flashed))
        XCTAssertFalse(search.holds(wordId: 1, verseKey: next))
        XCTAssertTrue(search.matches(verseKey: flashed, position: 4, isAyahEnd: false))
        XCTAssertFalse(search.matches(verseKey: flashed, position: 3, isAyahEnd: false))
        XCTAssertFalse(search.matches(verseKey: flashed, position: 4, isAyahEnd: true))
        XCTAssertFalse(search.matches(verseKey: next, position: 4, isAyahEnd: false))

        let link = MushafSearchFlash(verse: flashed, wordPosition: 3, words: [], wordIds: nil)
        XCTAssertTrue(link.holds(wordId: 1, verseKey: flashed), "the whole verse stays marked under the word")
        XCTAssertTrue(link.matches(verseKey: flashed, position: 3, isAyahEnd: false))
    }

    /// A verse of another rewayah can begin inside a Hafs verse and end inside the next one.
    func testAFlashedVerseOfAnotherRewayahIsToldByItsWords() {
        let flash = MushafSearchFlash(
            verse: VerseKey(surah: 2, ayah: 5), wordPosition: nil, words: [], wordIds: 40...44
        )
        XCTAssertTrue(flash.holds(wordId: 44, verseKey: VerseKey(surah: 2, ayah: 6)))
        XCTAssertFalse(flash.holds(wordId: 39, verseKey: VerseKey(surah: 2, ayah: 5)))
    }

    // MARK: - Playback refusals

    func testOnlyARefusalThatPlayingAgainCannotClearTakesTheBar() {
        func shown(_ error: String?, glass: Bool = false) -> MushafPlaybackErrorCode? {
            MushafPlaybackErrorCode.shownInBar(error, liquidGlass: glass)
        }
        XCTAssertEqual(shown("TIMESTAMPS_UNAVAILABLE_ERROR"), .timestampsUnavailable)
        XCTAssertEqual(shown("RANGE_UNPLAYABLE_ERROR"), .rangeUnplayable)
        XCTAssertNil(shown("TIMESTAMPS_LOAD_FAILED_ERROR"))
        XCTAssertNil(shown("AUDIO_LOAD_FAILED_ERROR"))
        XCTAssertNil(shown("TIMESTAMPS_UNAVAILABLE_ERROR", glass: true))
        XCTAssertNil(shown(nil))
    }

    func testBelowIOS26OnlyASkippedStartVerseNoticesAnUntrackedSurah() {
        func noticed(skipped: String?, glass: Bool) -> MushafPlaybackNumberingMode {
            MushafPlaybackNoticeEvaluator.noticedNumberingMode(
                .disabled, ignoredStartVerseKey: skipped, liquidGlass: glass
            )
        }
        XCTAssertEqual(noticed(skipped: nil, glass: false), .tracked)
        XCTAssertEqual(noticed(skipped: "2:5", glass: false), .disabled)
        XCTAssertEqual(noticed(skipped: nil, glass: true), .disabled)
    }

    // MARK: - Phone landscape

    func testAPhoneInLandscapeFillsTheWidthBetweenTheCutouts() {
        func width(_ screen: CGSize, side: CGFloat) -> CGFloat {
            MushafPageFrameView.computePhoneLandscapeMetrics(
                viewportSize: screen, safeTop: 0, safeBottom: 21, safeLeft: side, safeRight: side,
                pageNumber: 3, lineCount: 15
            ).pageWidth
        }
        XCTAssertEqual(width(CGSize(width: 956, height: 440), side: 62), 832)
        XCTAssertEqual(width(CGSize(width: 852, height: 393), side: 59), 734)
    }

    func testPhoneLandscapeKeepsTheOneSidedBookEdge() {
        func symmetric(requested: Bool, landscapePhone: Bool, tablet: Bool, page: CGFloat, view: CGFloat) -> Bool {
            MushafPageFrameView.usesSymmetricEdges(
                isBook: true, requested: requested, isPhoneLandscape: landscapePhone, isTablet: tablet,
                pageWidth: page, viewWidth: view
            )
        }
        XCTAssertFalse(symmetric(requested: true, landscapePhone: true, tablet: false, page: 832, view: 956))
        XCTAssertTrue(symmetric(requested: false, landscapePhone: false, tablet: true, page: 720, view: 820))
        XCTAssertFalse(symmetric(requested: false, landscapePhone: false, tablet: true, page: 590, view: 590))
    }

    // MARK: - Mushaf 1440 surah frame and highlight bands

    func testASurahFrameBelowTheFirstLineMovesDown() {
        let inset = MushafPageGeometry.surahHeaderTopInset(yInContent: 82, lineHeight: 41)
        XCTAssertEqual(inset, 3.28, accuracy: 0.001)
        XCTAssertEqual(
            MushafPageGeometry.surahHeaderBaseline(topInset: inset, lineHeight: 41, ascent: 35.43, descent: 8.87),
            38.71, accuracy: 0.001
        )
        XCTAssertEqual(MushafPageGeometry.surahHeaderTopInset(yInContent: 0, lineHeight: 41), 0)
        XCTAssertEqual(
            MushafPageGeometry.surahHeaderBaseline(topInset: 0, lineHeight: 41, ascent: 35.43, descent: 8.87),
            35.43, accuracy: 0.001
        )
    }

    func testABandSitsInsideItsLineAndPastItsWords() {
        let band = MushafPageGeometry.qcfBandRect(minX: 50, maxX: 90, yTop: 100, lineHeight: 40, fontSize: 22)
        XCTAssertEqual(band.minX, 48.68, accuracy: 0.001)
        XCTAssertEqual(band.minY, 101.6, accuracy: 0.001)
        XCTAssertEqual(band.width, 42.64, accuracy: 0.001)
        XCTAssertEqual(band.height, 36.8, accuracy: 0.001)
    }

    // MARK: - Tajweed colours

    func testDarkThemesKeepTheTajweedColoursOfTheSpans() {
        let span = LineTajweedSpanModel(
            ruleKey: "ham_wasl", colorHex: "#AAAAAA", colorArgb: 0xFFAAAAAA, startChar: 0, endChar: 1
        )
        let text = TajweedSpanRenderer.attributedString(
            text: "ab", tajweedSpans: [span], defaultColor: .white, isDarkMode: true
        )
        XCTAssertEqual(text.runs.first?.swiftUI.foregroundColor, Color(argb: 0xFFAAAAAA))
        XCTAssertEqual(TajweedRule.qalaqah.color(isDarkMode: true), Color(argb: 0xFF57CFFF))
    }

    func testOnlyTheSettingsGradientIsLightenedInTheDark() {
        XCTAssertEqual(TajweedRule.gradientPreviewHexes(isDarkMode: false).first, 0xFFBF0100)
        XCTAssertEqual(TajweedRule.gradientPreviewHexes(isDarkMode: true).first, 0xFFF80100)
        XCTAssertEqual(TajweedRule.gradientPreviewHexes(isDarkMode: true).count, 7)
    }

    // MARK: - Sheet colours and icons

    func testSheetsTakeTheAppColoursNotThePaper() {
        XCTAssertEqual(MushafReadingThemeSpec.spec(for: .sand).chrome.backgroundHex, 0xFFF4F3EC)
        XCTAssertEqual(MushafReadingThemeSpec.spec(for: .trueBlackOled).chrome.backgroundHex, 0xFF050B10)
    }

    func testTheMakkahCutOutsAreOpaque() {
        let details = BayaanIconRegistry.spec(for: .makkah, filled: false).layers.filter(\.usesSecondaryColor)
        XCTAssertEqual(details.count, 4)
        XCTAssertTrue(details.allSatisfy { $0.fillOpacity == nil && $0.opacity == 1 })
    }

    // MARK: - Player bar and Playback Settings

    func testOnlyARangeOrAnEndlessRepeatIsNamed() {
        let kursi = VerseKey(surah: 2, ayah: 255)
        func named(_ end: VerseKey, verse: Int, range: Int) -> Bool {
            MushafPlaybackNoticeEvaluator.namesRepeat(start: kursi, end: end, verseRepeat: verse, rangeRepeat: range)
        }
        XCTAssertFalse(named(kursi, verse: 2, range: 1))
        XCTAssertTrue(named(kursi, verse: 0, range: 1))
        XCTAssertTrue(named(kursi, verse: 1, range: 0))
        XCTAssertTrue(named(VerseKey(surah: 2, ayah: 256), verse: 1, range: 2))
    }

    /// The surah is known while the timings load, the button waits, and Play from Here leaves a range for
    /// Playback Settings to open on.
    @MainActor
    func testAStartingRecitationKnowsItsSurahAndRange() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let player = BayaanAudioPlayer(engine: engine, backend: PagesChromeSilentBackend())
        let store = MushafReaderStore(
            engine: engine,
            player: player,
            dataSource: LiveRustMushafStudyAdapter(rust: engine),
            initialPage: 1,
            deferInitialLoad: true
        )
        XCTAssertFalse(store.isAudioStarting)

        store.playMushafFromVerse(VerseKey(surah: 2, ayah: 1))
        XCTAssertNil(store.activePlayingVerse)
        XCTAssertEqual(player.mushafState.currentSurah, 2)
        XCTAssertTrue(store.isAudioStarting)

        store.playMushafSelection(startVerse: VerseKey(surah: 2, ayah: 255))
        XCTAssertEqual(store.repeatRangeStart, VerseKey(surah: 2, ayah: 255))
        XCTAssertEqual(store.repeatRangeEnd, VerseKey(surah: 2, ayah: 286))

        store.stopPlayback()
        XCTAssertFalse(store.isAudioStarting)
    }

    func testPlaybackSettingsOpenOnThePageUnlessARangeIsSet() throws {
        let page = [VerseKey(surah: 2, ayah: 0), VerseKey(surah: 2, ayah: 253), VerseKey(surah: 2, ayah: 256)]
        let onPage = try XCTUnwrap(MushafAudioOptionsSheetView.openingRange(stored: nil, pageVerses: page))
        XCTAssertEqual(onPage.start, VerseKey(surah: 2, ayah: 253))
        XCTAssertEqual(onPage.end, VerseKey(surah: 2, ayah: 256))
        let set = (start: VerseKey(surah: 3, ayah: 1), end: VerseKey(surah: 3, ayah: 9))
        let stored = try XCTUnwrap(MushafAudioOptionsSheetView.openingRange(stored: set, pageVerses: page))
        XCTAssertEqual(stored.start, set.start)
        XCTAssertEqual(stored.end, set.end)
        XCTAssertNil(MushafAudioOptionsSheetView.openingRange(stored: nil, pageVerses: []))
    }

    func testANoticeIsSpokenWithItsReason() {
        XCTAssertEqual(
            MushafToastBannerView.spokenLabel(title: "Recitation stopped", message: "No connection"),
            "Recitation stopped. No connection"
        )
        XCTAssertEqual(MushafToastBannerView.spokenLabel(title: "Saved", message: nil), "Saved")
    }

    // MARK: - Mushaf Settings

    func testTheSizeSampleCutsTheVerseIntoWords() {
        let warsh = SettingsArabicSample(verseText: "ab cde", hafsFallback: "", numbersBasmala: false)
        XCTAssertEqual(warsh.words.map(\.text), ["ab", "cde"])
        XCTAssertEqual(warsh.words.map(\.start), [0, 3])
        XCTAssertEqual(warsh.words.map(\.end), [2, 6])
        XCTAssertNil(warsh.ayahMedallion)

        let hafs = SettingsArabicSample(verseText: nil, hafsFallback: "x y", numbersBasmala: true)
        XCTAssertEqual(hafs.text, "x y")
        XCTAssertEqual(hafs.ayahMedallion, "\u{06DD}\u{0661}")
        XCTAssertTrue(SettingsArabicSample(verseText: nil, hafsFallback: "", numbersBasmala: false).words.isEmpty)
    }

    func testEveryRewayahHasALongNameAndADescription() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let slugs = [
            "hafs", "shubah", "al-bazzi", "qunbul", "warsh", "qalun", "al-duri-abi-amr", "al-susi", "hisham",
            "ibn-dhakwan", "khalaf-an-hamzah", "khallad", "al-duri-al-kisai", "abu-al-harith", "ibn-jammaz",
            "ibn-wardan", "rawh", "ruwais", "idris", "ishaq",
        ]
        for slug in slugs {
            for key in ["content:rewayah.long.\(slug)", "content:rewayah.description.\(slug)"] {
                let text = engine.translateLocalized(key, localizeDigits: true)
                XCTAssertFalse(text.isEmpty, key)
                XCTAssertNotEqual(text, key)
            }
        }
    }
}
