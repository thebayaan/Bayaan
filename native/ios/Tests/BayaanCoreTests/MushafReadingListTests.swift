import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import SwiftUI
import XCTest

final class MushafReadingListTests: XCTestCase {
    @MainActor
    func testReadingList2_2QulPositionsWarshPage1UnitsAndThemeZebra() async throws {
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live Reading List & theme zebra test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 2)
        await store.awaitPendingLoads()

        // MAJOR-2: Reading List 2:2 structured `readingWords` carry exact 1-based QUL positions (unaffected by ۛ stop marks)
        store.setReadingMode(.verseByVerse)
        await store.awaitPendingLoads()
        let row2_2 = try XCTUnwrap(store.verseByVerseItems.first { $0.verseKey == BayaanCoreModels.VerseKey(surah: 2, ayah: 2) })
        let contentWords = row2_2.readingWords.filter { !$0.isAyahEnd && $0.qulPosition > 0 }
        let qulPositions = contentWords.map(\.qulPosition)
        XCTAssertEqual(qulPositions, [1, 2, 3, 4, 5, 6, 7], "2:2 Reading List words must map strictly to QUL positions 1..7")

        // MAJOR-2: Warsh Page 1 Reading List projects authentic Rewayah VerseUnits (1:0 unnumbered + 1:1..1:7 split)
        store.setRewayah(.warsh)
        store.onPageSettled(1)
        await store.awaitPendingLoads()
        let basmalaRow = store.verseByVerseItems.first { $0.isUnnumberedBasmala }
        XCTAssertNotNil(basmalaRow, "Warsh Page 1 Reading List must render unnumbered Fatiha Basmala row")
        let numberedRows = store.verseByVerseItems.filter { !$0.isUnnumberedBasmala }
        XCTAssertEqual(numberedRows.count, 7, "Warsh Al-Fatiha has 7 numbered ayah units (splitting Hafs 1:7)")
        XCTAssertEqual(numberedRows.map { $0.rewayahAyah }, [1, 2, 3, 4, 5, 6, 7])

        // MAJOR-11: Layer 0 theme_zebra toggled via store.setShowThemes(true) backed by Rust `getPageThemeZebraEntries`
        store.setRewayah(.hafs)
        store.onPageSettled(2)
        await store.awaitPendingLoads()
        XCTAssertFalse(store.showThemes)
        XCTAssertTrue(store.pageThemeZebraVerseKeys[2]?.isEmpty ?? true)
        store.setShowThemes(true)
        await store.awaitPendingLoads()
        XCTAssertTrue(store.showThemes)
        let entries = adapter.getPageThemeZebraEntries(script: .madani1421, rewayah: .hafs, page: 2)
        let expectedEvenKeys = Set(entries.filter(\.isEvenTheme).map(\.verseKey))
        XCTAssertFalse(expectedEvenKeys.isEmpty, "Page 2 must contain even-index theme_zebra verses from Rust")
        XCTAssertEqual(store.pageThemeZebraVerseKeys[2], expectedEvenKeys)
    }

    @MainActor
    func testGate2R2Major3MultiVerseAndMergedWarshTranslationsCopyShareAndReadingList() async throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available for live multi-verse translation/Reading List test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)

        // A reader who chose Saheeh International: the reading list shows it too.
        _ = try rust.updateAppSettings(AppSettingsPatchModel(activeTranslationIds: ["saheeh"]))

        // 1. Multi-verse drag selection (2:1–3): Translations, Copy (with rangeLabel citation), and Share Card
        let payload2_1_3 = VerseSelectionPayload(
            verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
            rewayah: .hafs,
            unitKeys: ["2:1", "2:2", "2:3"],
            hafsKeys: [
                BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 2),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 3),
            ],
            rangeLabel: "2:1-3",
            initialScreen: .hub,
            wordStudyOnly: false
        )
        let studyStore = VerseStudyStore(
            payload: payload2_1_3,
            initialSelectedTranslationIds: ["saheeh"],
            engine: rust,
            dataSource: adapter
        )
        studyStore.loadForVerse()

        let tr1 = adapter.getParallelTranslations(verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 1), editionIds: ["saheeh"]).first?.text ?? ""
        let tr2 = adapter.getParallelTranslations(verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 2), editionIds: ["saheeh"]).first?.text ?? ""
        let tr3 = adapter.getParallelTranslations(verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 3), editionIds: ["saheeh"]).first?.text ?? ""
        XCTAssertFalse(tr1.isEmpty)
        XCTAssertFalse(tr2.isEmpty)
        XCTAssertFalse(tr3.isEmpty)

        let combinedTr = try XCTUnwrap(studyStore.primaryTranslationText)
        XCTAssertTrue(combinedTr.contains(tr1.trimmingCharacters(in: .whitespacesAndNewlines)), "2:1-3 translation must contain 2:1")
        XCTAssertTrue(combinedTr.contains(tr2.trimmingCharacters(in: .whitespacesAndNewlines)), "2:1-3 translation must contain 2:2")
        XCTAssertTrue(combinedTr.contains(tr3.trimmingCharacters(in: .whitespacesAndNewlines)), "2:1-3 translation must contain 2:3")

        // @ai-start
        // Copy holds every verse's translation and cites the whole range, never its first verse alone.
        let copied = studyStore.formatForClipboard(preset: .bothWithCitation)
        XCTAssertTrue(copied.hasSuffix("\n\nQuran 2:1-3"), "Clipboard citation must use rangeLabel, got: \(copied)")
        XCTAssertTrue(copied.contains(VerseClipboardFormatter.plainTranslation(tr2)))
        XCTAssertTrue(copied.contains(VerseClipboardFormatter.plainTranslation(tr3)))
        // @ai-end

        // Share Card carries matching 3-verse ayahStart/ayahEnd AND 3-verse translationText
        let shareReq = studyStore.makeShareCardRequest(readingThemeId: ReadingThemeId.cream.rawValue)
        XCTAssertEqual(shareReq.ayahStart, 1)
        XCTAssertEqual(shareReq.ayahEnd, 3)
        // @ai-start
        // One verse per line, without footnote numbers.
        XCTAssertEqual(
            shareReq.translationText,
            [tr1, tr2, tr3].map(VerseClipboardFormatter.plainTranslation).joined(separator: "\n")
        )
        // @ai-end

        // Toggling another edition preserves aggregation across all 3 verses
        if let secondEdition = studyStore.availableTranslations.first(where: { $0.identifier != "saheeh" })?.identifier {
            studyStore.toggleTranslationEdition(secondEdition)
            let saheehAfterToggle = studyStore.translations.first { $0.editionId == "saheeh" }?.text ?? ""
            XCTAssertTrue(saheehAfterToggle.contains(tr3.trimmingCharacters(in: .whitespacesAndNewlines)))
        }

        // 2. Merged Warsh 2:1 (= Hafs 2:1 + 2:2) in Reading List joins translations AND concatenates WBW (1 + 7 = 8 words)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let readerStore = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 2)
        readerStore.setReadingMode(.verseByVerse)
        readerStore.setWbwInlineEnabled(true)
        readerStore.setRewayah(.warsh)
        await readerStore.awaitPendingLoads()

        let warshRow2_1 = try XCTUnwrap(
            readerStore.verseByVerseItems.first { $0.rewayahAyah == 1 && $0.verseKey.surah == 2 },
            "Warsh Page 2 Reading List must include merged verse 2:1"
        )
        XCTAssertEqual(
            warshRow2_1.hafsKeys,
            [BayaanCoreModels.VerseKey(surah: 2, ayah: 1), BayaanCoreModels.VerseKey(surah: 2, ayah: 2)]
        )
        let warshTr = try XCTUnwrap(warshRow2_1.translations.first?.text)
        XCTAssertTrue(warshTr.contains(tr1.trimmingCharacters(in: .whitespacesAndNewlines)), "Warsh 2:1 must include Hafs 2:1 translation")
        XCTAssertTrue(warshTr.contains(tr2.trimmingCharacters(in: .whitespacesAndNewlines)), "Warsh 2:1 must include Hafs 2:2 translation")
        XCTAssertEqual(warshRow2_1.wbwWords.count, 8, "Warsh 2:1 merged WBW must concatenate Hafs 2:1 (1) + 2:2 (7) = 8 words")
        XCTAssertEqual(warshRow2_1.wbwWords.first?.verseKey, BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
        XCTAssertEqual(warshRow2_1.wbwWords.last?.verseKey, BayaanCoreModels.VerseKey(surah: 2, ayah: 2))
    }

    @MainActor
    func testGate2R2Major4ReadingListTajweedThemeRefreshAndMinor1WordStudyOnlyHighlightAndMinor2Cancel() async throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available for live Reading List Tajweed/Theme/Cancel test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 1)
        await store.awaitPendingLoads()

        // MAJOR-4: Entering Reading List with default tajweedEnabled == false has empty tajweedSpans;
        // toggling setTajweedEnabled(true) immediately refreshes verseByVerseItems with non-empty Tajweed spans!
        store.setReadingMode(.verseByVerse)
        await store.awaitPendingLoads()
        XCTAssertFalse(store.tajweedEnabled)
        XCTAssertTrue(store.verseByVerseItems.allSatisfy { $0.tajweedSpans.isEmpty })

        store.setTajweedEnabled(true)
        await store.awaitPendingLoads()
        let lightSpans = store.verseByVerseItems.flatMap(\.tajweedSpans)
        XCTAssertFalse(lightSpans.isEmpty, "Toggling Tajweed ON in Reading List MUST immediately populate tajweedSpans")
        let lightPalette = Set(lightSpans.map(\.colorArgb))

        // Switching Light -> Dark in Reading List keeps the Tajweed spans and their colors.
        store.setReadingTheme(.darkNavy)
        await store.awaitPendingLoads()
        let darkSpans = store.verseByVerseItems.flatMap(\.tajweedSpans)
        XCTAssertFalse(darkSpans.isEmpty, "Dark theme switch in Reading List MUST retain non-empty tajweedSpans")
        let darkPalette = Set(darkSpans.map(\.colorArgb))
        XCTAssertEqual(lightPalette, darkPalette, "Tajweed marks have the same colors in every reading theme, as tajweedColors.ts")

        // MINOR-1: wordStudyOnly (Warsh Fatiha 1:0) MUST NOT highlight a verse on canvas or Reading List
        store.openWordStudyFromReadingList(
            verseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 0),
            wordPosition: 1,
            isUnnumberedBasmala: true
        )
        XCTAssertEqual(store.selectedHit?.wordStudyOnly, true)
        XCTAssertNil(store.selectedVerseForHighlight, "selectedVerseForHighlight MUST be nil for wordStudyOnly (Fatiha 1:0)")
        XCTAssertTrue(store.selectedVerseKeysOnCanvas.isEmpty, "selectedVerseKeysOnCanvas MUST be empty for wordStudyOnly")
        store.selectedHit = nil

        // MINOR-2: MushafOperationCanceller cancels cooperative FfiCancellationToken calls cleanly
        let preCancelled = MushafOperationCanceller()
        preCancelled.cancel()
        XCTAssertNil(
            adapter.shapeMushafPageForRenderer(
                renderer: .dkV2,
                rewayah: .hafs,
                page: 1,
                viewportWidth: 390,
                viewportHeight: 780,
                darkMode: false,
                tajweedEnabled: true,
                fontSizePx: nil,
                canceller: preCancelled
            )
        )
        XCTAssertTrue(
            adapter.getVerseByVersePageRange(
                script: .madani1421,
                rewayah: .hafs,
                startPage: 1,
                endPage: 1,
                darkMode: false,
                tajweedEnabled: true,
                canceller: preCancelled
            ).isEmpty
        )
    }

    @MainActor
    func testGate2R3Minor1Minor3Minor4ReadingListScrollSpreadGateQuickJumpAndBasmalaWbw() async throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available for live MINOR-1/3/4 test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 2)
        store.setReadingMode(.verseByVerse)
        await store.awaitPendingLoads()

        // MINOR-1: Cross-page highlightSearchResult(2:255) from Page 2 -> Page 42 resolves target row once Page 42 rows load!
        let kursi = BayaanCoreModels.VerseKey(surah: 2, ayah: 255)
        let nonceBefore = store.searchHighlightNonce
        store.highlightSearchResult(verseKey: kursi)
        XCTAssertEqual(store.currentPage, 42)
        XCTAssertEqual(store.searchHighlightedVerse, kursi)
        XCTAssertEqual(store.searchHighlightNonce, nonceBefore + 1)
        // Before async load finishes, Page 2's rows do not contain 2:255
        XCTAssertNil(VerseByVerseView.targetRowId(for: kursi, in: store.verseByVerseItems))
        // After async Reading List hydration finishes, targetRowId resolves "2:255" so onChange(verseByVerseItems) scrolls to it!
        await store.awaitPendingLoads()
        XCTAssertEqual(VerseByVerseView.targetRowId(for: kursi, in: store.verseByVerseItems), "2:255")

        // MINOR-3a: Dual-Spread active-spread recitation gate handles BOTH odd right pages and even left pages!
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 1, currentPage: 2, totalPages: 604))
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 2, currentPage: 2, totalPages: 604))
        XCTAssertFalse(MushafSpreadView.isPageInActiveSpread(pageNumber: 3, currentPage: 2, totalPages: 604))
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 41, currentPage: 42, totalPages: 604))
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 42, currentPage: 42, totalPages: 604))
        XCTAssertFalse(MushafSpreadView.isPageInActiveSpread(pageNumber: 43, currentPage: 42, totalPages: 604))
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 1, currentPage: 1, totalPages: 604))
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 2, currentPage: 1, totalPages: 604))
        XCTAssertFalse(MushafSpreadView.isPageInActiveSpread(pageNumber: 3, currentPage: 1, totalPages: 604))

        // MINOR-4: Warsh Page 1 Reading List unnumbered Fatiha Basmala (1:0) has 4 Hafs 1:1 WBW words
        //          for inline HafsWordGridView AND preserves wordStudyOnly: true on word press!
        store.onPageSettled(1)
        store.setRewayah(.warsh)
        store.setWbwInlineEnabled(true)
        await store.awaitPendingLoads()

        let basmalaRow = try XCTUnwrap(
            store.verseByVerseItems.first(where: \.isUnnumberedBasmala),
            "Warsh Page 1 Reading List must contain unnumbered Fatiha Basmala row"
        )
        XCTAssertEqual(basmalaRow.wbwWords.count, 4, "Unnumbered Fatiha Basmala must carry 4 Hafs 1:1 WBW words for inline HafsWordGridView")
        let firstWbwWord = try XCTUnwrap(basmalaRow.wbwWords.first)
        store.openWordStudyFromReadingList(
            verseKey: firstWbwWord.verseKey,
            wordPosition: firstWbwWord.position,
            isUnnumberedBasmala: true
        )
        XCTAssertEqual(store.selectedHit?.wordStudyOnly, true)
        XCTAssertEqual(store.selectedHit?.initialScreen, .words)
        XCTAssertNil(store.selectedVerseForHighlight)
        XCTAssertTrue(store.selectedVerseKeysOnCanvas.isEmpty)
    }
}
