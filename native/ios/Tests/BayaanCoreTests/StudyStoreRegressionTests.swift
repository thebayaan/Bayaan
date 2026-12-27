// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class StudyStoreRegressionTests: XCTestCase {
    private func openEngine() throws -> UniFfiBayaanEngine {
        let dataDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_study_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempDir) }
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)
        return engine
    }

    // MARK: - Annotation anchors in rewayat that number verses differently

    @MainActor
    func testWarshAnnotationsAreStoredUnderTheHafsAnchor() throws {
        let engine = try openEngine()
        let hafs17 = VerseKey(surah: 1, ayah: 7)
        func sheet(_ unit: String) -> VerseStudyStore {
            let store = VerseStudyStore(
                initialVerseKey: hafs17,
                rewayah: .warsh,
                unitKeys: [unit],
                hafsKeys: [hafs17],
                engine: engine
            )
            store.loadForVerse()
            return store
        }

        // Warsh 1:6 and 1:7 are the two parts of Hafs 1:7.
        let sixth = sheet("1:6")
        sixth.toggleBookmark(pageNumber: 1)
        sixth.setHighlightColor("blue", pageNumber: 1)
        sixth.noteDraft = "Note"
        XCTAssertNotNil(sixth.saveNote())

        XCTAssertEqual(try engine.listFlatBookmarks().map(\.verseKey), ["1:7:1"])
        XCTAssertEqual(try engine.annotatedHighlightsForSurah(1).map(\.verseKey), ["1:7:1"])
        let note = try XCTUnwrap(engine.listMultiVerseNotes().first)
        XCTAssertEqual(note.verseKeys, ["1:7:1"])
        XCTAssertEqual(note.ayahNumber, 7)

        XCTAssertTrue(sheet("1:6").isBookmarked)
        XCTAssertNotNil(sheet("1:6").activeHighlight)
        XCTAssertEqual(sheet("1:6").verseNotes.count, 1)
        XCTAssertFalse(sheet("1:7").isBookmarked)
        XCTAssertNil(sheet("1:7").activeHighlight)
        XCTAssertEqual(sheet("1:7").verseNotes.count, 0)

        let again = sheet("1:6")
        again.toggleBookmark(pageNumber: 1)
        again.clearHighlight()
        XCTAssertEqual(try engine.listFlatBookmarks().count, 0)
        XCTAssertEqual(try engine.annotatedHighlightsForSurah(1).count, 0)
    }

    private static let warshFatiha: [VerseUnitModel] = [
        unit("1:5", index: 5, hafs: ["1:6"], anchor: "1:6"),
        unit("1:6", index: 6, hafs: ["1:7"], anchor: "1:7:1"),
        unit("1:7", index: 7, hafs: ["1:7"], anchor: "1:7:5"),
    ]

    private static func unit(_ key: String, index: UInt32, hafs: [String], anchor: String) -> VerseUnitModel {
        let parts = key.split(separator: ":")
        return VerseUnitModel(
            rewayah: .warsh,
            surah: UInt16(parts[0]) ?? 0,
            ayah: UInt16(parts[1]) ?? 0,
            key: key,
            index: index,
            firstWordId: 0,
            lastWordId: 0,
            hafsKeys: hafs,
            anchorKey: anchor
        )
    }

    private func warshSelection(_ unitKeys: [String], hafs: [VerseKey]) -> VerseAnnotationAnchors {
        VerseAnnotationAnchors(unitKeys: unitKeys, hafsKeys: hafs, rewayah: .warsh, units: { _ in Self.warshFatiha })
    }

    func testAnchorsNeverUseTheRewayahNumber() {
        let hafs16 = VerseKey(surah: 1, ayah: 6)
        let hafs17 = VerseKey(surah: 1, ayah: 7)
        XCTAssertEqual(warshSelection(["1:6"], hafs: [hafs17]).anchors, ["1:7:1"])
        XCTAssertEqual(warshSelection(["1:7"], hafs: [hafs17]).anchors, ["1:7:5"])
        XCTAssertEqual(warshSelection(["1:5", "1:6"], hafs: [hafs16, hafs17]).anchors, ["1:6", "1:7:1"])
        // Callers without unit keys pass the Hafs key: Hafs 1:6 is Warsh 1:5, not Warsh 1:6.
        XCTAssertEqual(warshSelection(["1:6"], hafs: [hafs16]).anchors, ["1:6"])
        XCTAssertEqual(warshSelection(["1:7:5"], hafs: [hafs17]).anchors, ["1:7:5"])

        let unreadable = VerseAnnotationAnchors(
            unitKeys: ["1:6"], hafsKeys: [hafs17], rewayah: .warsh, units: { _ in [] }
        )
        XCTAssertEqual(unreadable.anchors, ["1:7"])
    }

    func testRowsMarkTheVersesHoldingTheirWords() {
        let hafs17 = VerseKey(surah: 1, ayah: 7)
        let sixth = warshSelection(["1:6"], hafs: [hafs17])
        let seventh = warshSelection(["1:7"], hafs: [hafs17])
        XCTAssertTrue(sixth.isMarked(byRow: "1:7", savedIn: .hafs))
        XCTAssertTrue(seventh.isMarked(byRow: "1:7", savedIn: .hafs))
        XCTAssertFalse(sixth.isMarked(byRow: "1:6", savedIn: .hafs))
        XCTAssertFalse(seventh.isMarked(byRow: "1:7:1", savedIn: .warsh))
        XCTAssertFalse(sixth.isMarked(byRow: "1:7:5", savedIn: .qalun))
        XCTAssertTrue(seventh.isMarked(byRow: "1:7:5", savedIn: .qalun))

        let hafs = VerseAnnotationAnchors(unitKeys: ["1:7"], hafsKeys: [hafs17], rewayah: .hafs, units: { _ in [] })
        XCTAssertEqual(hafs.anchors, ["1:7"])
        XCTAssertTrue(hafs.isMarked(byRow: "1:7", savedIn: .warsh))
        // The Hafs page paints no mark on a part of a verse, so the Hafs sheet neither shows nor removes it.
        XCTAssertFalse(hafs.isMarked(byRow: "1:7:5", savedIn: .warsh))
    }

    // MARK: - Text of the selected rewayah verses

    func testRewayahVerseTextHoldsOnlyItsOwnWordsAndMarker() {
        let hafs: [VerseKey: String] = [
            VerseKey(surah: 1, ayah: 6): "a b \u{06DD}\u{0665}",
            VerseKey(surah: 1, ayah: 7): "c d \u{06DD}\u{0666} e f \u{06DD}\u{0667}",
        ]
        func text(_ unit: VerseUnitModel) -> String? {
            SelectedRewayahVerse.text(of: unit) { hafs[$0] }
        }
        XCTAssertEqual(Self.warshFatiha.map(text), [
            "a b \u{06DD}\u{0665}", "c d \u{06DD}\u{0666}", "e f \u{06DD}\u{0667}",
        ])

        // Two Hafs verses read as one verse, whose first part has no marker.
        let merged: [VerseKey: String] = [
            VerseKey(surah: 2, ayah: 1): "a",
            VerseKey(surah: 2, ayah: 2): "b c \u{06DD}\u{0661}",
        ]
        let first = Self.unit("2:1", index: 1, hafs: ["2:1", "2:2"], anchor: "2:1")
        XCTAssertEqual(SelectedRewayahVerse.text(of: first) { merged[$0] }, "a b c \u{06DD}\u{0661}")
        XCTAssertNil(SelectedRewayahVerse.text(of: first) { _ in nil })
        XCTAssertNil(SelectedRewayahVerse.text(of: first) { _ in "a b" })
    }

    func testAnchorsNameTheirVersesAndLabel() {
        func units(_ anchors: [String]) -> [VerseUnitModel] {
            SelectedRewayahVerse.units(named: anchors, in: { _ in Self.warshFatiha })
        }
        XCTAssertEqual(units(["1:7:5"]).map(\.key), ["1:7"])
        XCTAssertEqual(units(["1:6", "1:7:1"]).map(\.key), ["1:5", "1:6"])
        XCTAssertEqual(units(["1:7"]), [])
        XCTAssertEqual(SelectedRewayahVerse.rangeLabel(of: units(["1:7:5"])), "1:7")
        XCTAssertEqual(SelectedRewayahVerse.rangeLabel(of: units(["1:6", "1:7:1"])), "1:5-6")
        XCTAssertNil(SelectedRewayahVerse.rangeLabel(of: []))
    }

    @MainActor
    func testDividedAndMergedVersesAreCopiedAndSharedByUnit() throws {
        let engine = try openEngine()
        func whole(_ rewayah: RewayahId, _ surah: UInt16, _ ayah: UInt16) throws -> String {
            try engine.verseShareText(rewayah: rewayah, verseKey: VerseKey(surah: surah, ayah: ayah))
        }
        func sheet(_ rewayah: RewayahId, _ units: [String], _ hafs: [VerseKey]) -> VerseStudyStore {
            let store = VerseStudyStore(
                initialVerseKey: hafs[0], rewayah: rewayah, unitKeys: units, hafsKeys: hafs, engine: engine
            )
            store.loadForVerse()
            return store
        }
        func card(_ store: VerseStudyStore) -> StudioShareCardInput {
            store.makeStudioShareCardInput(language: .en, digitalKhattFontFilename: nil)
        }
        let divided: [(RewayahId, VerseKey, String, String)] = [
            (.warsh, VerseKey(surah: 1, ayah: 7), "1:6", "1:7"),
            (.duri, VerseKey(surah: 1, ayah: 7), "1:6", "1:7"),
            (.warsh, VerseKey(surah: 2, ayah: 255), "2:253", "2:254"),
            (.bazzi, VerseKey(surah: 2, ayah: 255), "2:253", "2:254"),
        ]
        for (rewayah, hafsKey, firstUnit, secondUnit) in divided {
            let first = sheet(rewayah, [firstUnit], [hafsKey])
            let second = sheet(rewayah, [secondUnit], [hafsKey])
            XCTAssertFalse(first.arabicText.isEmpty)
            XCTAssertFalse(second.arabicText.isEmpty)
            XCTAssertEqual(
                first.arabicText + " " + second.arabicText,
                try whole(rewayah, hafsKey.surah, hafsKey.ayah)
            )
            XCTAssertEqual(first.rangeLabel, firstUnit)
            XCTAssertEqual(card(second).verses.map(\.text), [second.arabicText])
            XCTAssertEqual(card(second).verses.map(\.verseKey), [secondUnit])

            let both = sheet(rewayah, [firstUnit, secondUnit], [hafsKey])
            XCTAssertEqual(card(both).verses.map(\.text), [first.arabicText, second.arabicText])
            XCTAssertTrue(
                both.formatForClipboard(preset: .arabicOnly, language: .en)
                    .hasPrefix(first.arabicText + "\n" + second.arabicText)
            )
        }

        // The link of the second part names its first word.
        let seventh = card(sheet(.warsh, ["1:7"], [VerseKey(surah: 1, ayah: 7)]))
        XCTAssertEqual(seventh.anchorKey, "1:7:5")
        XCTAssertEqual(seventh.linkAyah, 7)
        XCTAssertTrue(seventh.linkRefText.hasSuffix("1:7"))
        XCTAssertTrue(seventh.shareLink(engine: engine, isLightTheme: false).contains("word=5"))
        let sixth = card(sheet(.warsh, ["1:6"], [VerseKey(surah: 1, ayah: 7)]))
        XCTAssertFalse(sixth.shareLink(engine: engine, isLightTheme: false).contains("word="))

        // Hafs 2:1 and 2:2 are one verse in Warsh: one entry with one marker.
        let opening = [VerseKey(surah: 2, ayah: 1), VerseKey(surah: 2, ayah: 2)]
        let merged = sheet(.warsh, ["2:1"], opening)
        XCTAssertEqual(merged.arabicText, try whole(.warsh, 2, 1) + " " + whole(.warsh, 2, 2))
        XCTAssertEqual(merged.arabicText.unicodeScalars.filter { $0 == "\u{06DD}" }.count, 1)
        XCTAssertEqual(card(merged).verses.count, 1)

        // Hafs keeps its own path.
        let hafs = sheet(.hafs, [], opening)
        XCTAssertTrue(hafs.selectedRewayahVerses.isEmpty)
        // The preview shows each verse with its number, in the pager too.
        let marked = try whole(.hafs, 2, 1) + " " + whole(.hafs, 2, 2)
        XCTAssertEqual(hafs.shownArabicText, marked)
        XCTAssertEqual(marked.unicodeScalars.filter { $0 == "\u{06DD}" }.count, 2)
        hafs.openScreen(.translation)
        XCTAssertEqual(hafs.shownArabicText, try whole(.hafs, 2, 1))
        XCTAssertEqual(card(hafs).verses.map(\.text), [try whole(.hafs, 2, 1), try whole(.hafs, 2, 2)])
        XCTAssertEqual(card(hafs).anchorKey, "2:1")
    }

    @MainActor
    func testOpeningAnotherVerseMovesTheSelection() throws {
        let engine = try openEngine()
        let store = VerseStudyStore(
            initialVerseKey: VerseKey(surah: 1, ayah: 7),
            rewayah: .warsh,
            unitKeys: ["1:7"],
            hafsKeys: [VerseKey(surah: 1, ayah: 7)],
            engine: engine
        )
        store.loadForVerse()
        store.loadForVerse(VerseKey(surah: 2, ayah: 3))
        XCTAssertEqual(store.rangeLabel, "2:2")
        store.toggleBookmark(pageNumber: 2)
        XCTAssertEqual(try engine.listFlatBookmarks().map(\.verseKey), ["2:3"])
    }

    // MARK: - Active tafseer

    @MainActor
    func testSheetUsesAndSavesTheActiveTafseer() throws {
        let engine = try openEngine()
        func sheet() -> VerseStudyStore {
            VerseStudyStore(initialVerseKey: VerseKey(surah: 1, ayah: 1), engine: engine)
        }
        _ = try engine.updateAppSettings(AppSettingsPatchModel(setActiveTafseer: true, activeTafseerId: "16"))
        XCTAssertEqual(sheet().selectedTafseerId, "16")
        sheet().selectTafseerEdition("169")
        XCTAssertEqual(try engine.getAppSettings().activeTafseerId, "169")
        XCTAssertEqual(sheet().selectedTafseerId, "169")
    }

    // MARK: - Translation and Tafseer pager

    @MainActor
    private func sheet(
        _ engine: UniFfiBayaanEngine,
        _ rewayah: RewayahId,
        _ units: [String],
        _ hafs: [VerseKey]
    ) -> VerseStudyStore {
        let store = VerseStudyStore(
            initialVerseKey: hafs[0], rewayah: rewayah, unitKeys: units, hafsKeys: hafs, engine: engine
        )
        store.loadForVerse()
        return store
    }

    @MainActor
    func testPagerStepsTheRewayahsOwnVersesAndKeepsTheSelection() throws {
        let engine = try openEngine()
        let store = sheet(engine, .warsh, ["1:6"], [VerseKey(surah: 1, ayah: 7)])
        store.openScreen(.tafseer)
        XCTAssertEqual(store.shownLabel, "1:6")

        var seen: [String] = []
        var hafs: [[String]] = []
        for _ in 0..<3 {
            store.stepToAdjacentVerse(delta: 1)
            seen.append(store.shownLabel)
            hafs.append(store.pagerPage?.hafsKeys.map(\.keyString) ?? [])
        }
        XCTAssertEqual(seen, ["1:7", "2:1", "2:2"])
        XCTAssertEqual(hafs, [["1:7"], ["2:1", "2:2"], ["2:3"]])
        store.stepToAdjacentVerse(delta: -1)
        store.stepToAdjacentVerse(delta: -1)
        XCTAssertEqual(store.shownLabel, "1:7")

        // Back in the menu every action is on the selected verse again.
        XCTAssertEqual(store.rangeLabel, "1:6")
        XCTAssertEqual(store.hafsKeys, [VerseKey(surah: 1, ayah: 7)])
        XCTAssertTrue(store.navigateBack())
        XCTAssertEqual(store.shownLabel, "1:6")
        XCTAssertEqual(store.shownArabicText, store.arabicText)
        store.toggleBookmark(pageNumber: 1)
        XCTAssertEqual(try engine.listFlatBookmarks().map(\.verseKey), ["1:7:1"])

        // Warsh numbers the last verse of al-Baqarah 285, Hafs 286.
        let last = sheet(engine, .warsh, ["2:285"], [VerseKey(surah: 2, ayah: 286)])
        last.openScreen(.translation)
        XCTAssertEqual(last.shownLabel, "2:285")
        last.stepToAdjacentVerse(delta: -1)
        XCTAssertEqual(last.shownLabel, "2:284")
        XCTAssertEqual(last.pagerPage?.hafsKeys, [VerseKey(surah: 2, ayah: 285)])
    }

    @MainActor
    func testPagerOpensARangeOnItsFirstVerseAndStopsAtTheEnds() throws {
        let engine = try openEngine()
        let keys = (1...3).map { VerseKey(surah: 2, ayah: UInt16($0)) }
        let range = sheet(engine, .hafs, keys.map(\.keyString), keys)
        range.openScreen(.translation)
        XCTAssertEqual(range.shownLabel, "2:1")
        range.stepToAdjacentVerse(delta: 1)
        XCTAssertEqual(range.shownLabel, "2:2")
        range.navigateBack()
        XCTAssertTrue(range.isRange)
        XCTAssertEqual(range.shownLabel, range.rangeLabel)
        XCTAssertEqual(range.hafsKeys, keys)

        let first = sheet(engine, .hafs, ["1:1"], [VerseKey(surah: 1, ayah: 1)])
        first.openScreen(.translation)
        XCTAssertEqual(first.pagerPage?.hasPrevious, false)
        XCTAssertNil(first.stepToAdjacentVerse(delta: -1))
        let end = sheet(engine, .hafs, ["114:6"], [VerseKey(surah: 114, ayah: 6)])
        end.openScreen(.tafseer)
        XCTAssertEqual(end.pagerPage?.hasNext, false)
        XCTAssertNil(end.stepToAdjacentVerse(delta: 1))
    }

    func testPagerNamesTheVersesThatShareAHafsVerse() {
        let pager = VersePager { $0 == 1 ? Self.warshFatiha : [] }
        let sixth = pager.page(of: Self.warshFatiha[1])
        XCTAssertEqual(sixth.label, "1:6")
        XCTAssertEqual(sixth.hafsKeys, [VerseKey(surah: 1, ayah: 7)])
        XCTAssertEqual(sixth.dividedVerses.map(\.unitKeys), [["1:6", "1:7"]])
        XCTAssertTrue(pager.page(of: Self.warshFatiha[0]).dividedVerses.isEmpty)
        XCTAssertEqual(pager.page(from: sixth, delta: 1)?.label, "1:7")
    }

    func testTafsirOfARewayahPageNamesTheHafsVerses() {
        func passage(_ from: UInt16, _ to: UInt16) -> VerseTafseerModel {
            VerseTafseerModel(
                editionId: "169", editionName: "Ibn Kathir", language: "en", direction: .ltr,
                surahNumber: 2, fromAyah: from, toAyah: to, groupVerseKey: "2:\(from)",
                rawHtml: "<p>Text</p>", plainText: "Text"
            )
        }
        func page(_ results: [VerseTafseerModel], rewayahVerse: String?) -> VerseTafseerModel? {
            TafseerPassages.joined(results, rewayahVerse: rewayahVerse) { "Hafs \($0.ayah)-\($1.ayah)" }
        }

        // The Hafs verse of the same number needs no reference.
        XCTAssertEqual(page([passage(6, 6)], rewayahVerse: "2:6"), passage(6, 6))
        XCTAssertEqual(page([passage(6, 7)], rewayahVerse: nil), passage(6, 7))

        let other = page([passage(6, 6)], rewayahVerse: "2:5")
        XCTAssertEqual(other?.sections.first, .heading(text: "Hafs 6-6"))

        // A grouped passage says "Hafs" and leaves no bare range for the screen to draw.
        let grouped = page([passage(6, 7)], rewayahVerse: "2:5")
        XCTAssertEqual(grouped?.sections.first, .heading(text: "Hafs 6-7"))
        XCTAssertEqual(grouped?.sections.count, 2)
        XCTAssertEqual(grouped?.toAyah, grouped?.fromAyah)
    }

    // MARK: - One verse, several Hafs verses

    @MainActor
    func testOneRewayahVerseIsNoRange() throws {
        let engine = try openEngine()
        let opening = [VerseKey(surah: 2, ayah: 1), VerseKey(surah: 2, ayah: 2)]
        let merged = sheet(engine, .warsh, ["2:1"], opening)
        XCTAssertFalse(merged.isRange)
        XCTAssertFalse(merged.hasSimilarVerses)
        XCTAssertEqual(merged.wordByWordParts.map(\.verseKey), opening)
        XCTAssertFalse(merged.wordByWordParts.contains { $0.words.isEmpty })

        // Word Study on the second half comes back to the whole verse.
        merged.openScreen(.wordByWord)
        merged.openWordStudy(fromWordByWord: 2, of: opening[1])
        XCTAssertEqual(merged.verseKey, opening[1])
        XCTAssertEqual(merged.selectedWordPosition, 2)
        XCTAssertTrue(merged.navigateBack())
        XCTAssertEqual(merged.activeScreen, .wordByWord)
        XCTAssertTrue(merged.navigateBack())
        XCTAssertEqual(merged.verseKey, opening[0])

        XCTAssertTrue(sheet(engine, .warsh, ["2:1", "2:2"], opening + [VerseKey(surah: 2, ayah: 3)]).isRange)
        XCTAssertTrue(sheet(engine, .hafs, [], opening).isRange)
        let part = sheet(engine, .warsh, ["1:6"], [VerseKey(surah: 1, ayah: 7)])
        XCTAssertFalse(part.isRange)
        XCTAssertTrue(part.wordByWordParts.isEmpty)
        // A Hafs verse opened without verse numbers stands for both verses holding its words.
        XCTAssertTrue(sheet(engine, .warsh, [], [VerseKey(surah: 1, ayah: 7)]).isRange)
    }

    // MARK: - Ranges with saved verses

    @MainActor
    func testRangeIsBookmarkedOnlyWhenEveryVerseIs() throws {
        let engine = try openEngine()
        let keys = (2...4).map { VerseKey(surah: 2, ayah: UInt16($0)) }
        func range() -> VerseStudyStore { sheet(engine, .hafs, keys.map(\.keyString), keys) }
        func third() -> VerseStudyStore { sheet(engine, .hafs, ["2:3"], [keys[1]]) }

        third().toggleBookmark(pageNumber: 2)
        third().setHighlightColor("blue", pageNumber: 2)
        XCTAssertFalse(range().isBookmarked)
        // The shown colour is the first verse's, and 2:2 has none.
        XCTAssertNil(range().activeHighlight)
        XCTAssertNotNil(third().activeHighlight)

        range().toggleBookmark(pageNumber: 2)
        XCTAssertEqual(try engine.listFlatBookmarks().map(\.verseKey).sorted(), ["2:2", "2:3", "2:4"])
        XCTAssertTrue(range().isBookmarked)
        range().toggleBookmark(pageNumber: 2)
        XCTAssertEqual(try engine.listFlatBookmarks().count, 0)

        // In Warsh 1:5 and 1:6 are Hafs 1:6 and the first part of 1:7.
        let hafs = [VerseKey(surah: 1, ayah: 6), VerseKey(surah: 1, ayah: 7)]
        sheet(engine, .warsh, ["1:6"], [hafs[1]]).toggleBookmark(pageNumber: 1)
        let both = sheet(engine, .warsh, ["1:5", "1:6"], hafs)
        XCTAssertFalse(both.isBookmarked)
        both.toggleBookmark(pageNumber: 1)
        XCTAssertEqual(try engine.listFlatBookmarks().map(\.verseKey).sorted(), ["1:6", "1:7:1"])
        XCTAssertTrue(sheet(engine, .warsh, ["1:5", "1:6"], hafs).isBookmarked)
    }

    // MARK: - Copied text

    @MainActor
    func testCopiedVersesKeepTheirMarkersAndTheReference() throws {
        let engine = try openEngine()
        let keys = (1...3).map { VerseKey(surah: 112, ayah: UInt16($0)) }
        let store = VerseStudyStore(
            initialVerseKey: keys[0], unitKeys: keys.map(\.keyString), hafsKeys: keys,
            rangeLabel: "112:1-3", engine: engine
        )
        store.loadForVerse()
        let parts = store.formatForClipboard(preset: .bothWithCitation, language: .en)
            .components(separatedBy: "\n\n")
        let lines = parts[0].components(separatedBy: "\n")
        XCTAssertEqual(lines, try keys.map { try engine.verseShareText(rewayah: .hafs, verseKey: $0) })
        XCTAssertEqual(parts.last, "Quran 112:1-3")

        let warsh = sheet(engine, .warsh, ["1:6"], [VerseKey(surah: 1, ayah: 7)])
        let copied = warsh.formatForClipboard(preset: .bothWithCitation, language: .en)
        XCTAssertTrue(copied.hasPrefix(warsh.arabicText))
        XCTAssertTrue(copied.hasSuffix("\n\nQuran 1:6 · Warsh"))
    }

    func testCopiedTextJoinsVersesAndTranslations() {
        // A text without a marker is the first part of a longer verse.
        XCTAssertEqual(
            VerseCopyText.joined(["a \u{06DD}\u{0661}", "b", "", "c \u{06DD}\u{0662}", "d \u{06DD}\u{0663}"]),
            "a \u{06DD}\u{0661}\nb c \u{06DD}\u{0662}\nd \u{06DD}\u{0663}"
        )
        let keys = [1, 1, 2, 3].map { VerseKey(surah: 1, ayah: UInt16($0)) }
        let text = VerseCopyText.translation(of: keys) { key in
            key.ayah == 2 ? "" : "t\(key.ayah)"
        } note: { key in
            key.ayah == 3 ? nil : "n\(key.ayah)"
        }
        XCTAssertEqual(text, "t1\nn1\nt3")
        XCTAssertEqual(
            VerseClipboardFormatter.plainTranslation("In<sup foot_note=\"1\">1</sup> the <i>name</i>"),
            "In the name"
        )
    }

    // MARK: - Translations & Tafaseer page

    @MainActor
    func testSheetReadsTheEditionsAgainAfterTheSettingsPage() throws {
        let engine = try openEngine()
        let store = sheet(engine, .hafs, ["2:3"], [VerseKey(surah: 2, ayah: 3)])
        store.openScreen(.tafseer)
        _ = try engine.updateAppSettings(
            AppSettingsPatchModel(activeTranslationIds: ["clear-quran"], setActiveTafseer: true, activeTafseerId: "16")
        )
        store.reloadContentEditions()
        XCTAssertEqual(store.selectedTranslationIds, ["clear-quran"])
        XCTAssertEqual(store.selectedTafseerId, "16")
        XCTAssertEqual(store.verseKey, VerseKey(surah: 2, ayah: 3))
        XCTAssertEqual(store.activeScreen, .tafseer)
        XCTAssertEqual(store.shownLabel, "2:3")
    }

    // MARK: - Shared translation

    @MainActor
    func testSharedTranslationIsOneLinePerVerseWithTheDividedVerseNote() throws {
        let engine = try openEngine()
        let source = LiveRustMushafStudyAdapter(rust: engine)
        func shared(_ rewayah: RewayahId, _ units: [String], _ hafs: [VerseKey]) -> [String] {
            let store = VerseStudyStore(
                initialVerseKey: hafs[0], rewayah: rewayah, unitKeys: units, hafsKeys: hafs,
                engine: engine, dataSource: source
            )
            store.loadForVerse()
            let card = store.makeStudioShareCardInput(language: .en, digitalKhattFontFilename: nil)
            return card.translation?.components(separatedBy: "\n") ?? []
        }
        func translation(_ key: VerseKey) throws -> String {
            // What a new installation shares: The Clear Quran.
            let row = source.getParallelTranslations(verseKey: key, editionIds: ["clear-quran"]).first
            return VerseClipboardFormatter.plainTranslation(try XCTUnwrap(row).text)
        }

        let ikhlas = (1...3).map { VerseKey(surah: 112, ayah: UInt16($0)) }
        XCTAssertEqual(shared(.hafs, ikhlas.map(\.keyString), ikhlas), try ikhlas.map(translation))

        // Warsh divides Hafs 2:255 between 2:253 and 2:254.
        let kursi = VerseKey(surah: 2, ayah: 255)
        XCTAssertEqual(
            shared(.warsh, ["2:253"], [kursi]),
            [
                try translation(kursi),
                "Translation of all of Hafs 2:255, which Warsh divides between verses 2:253 and 2:254.",
            ]
        )
        XCTAssertEqual(shared(.warsh, ["2:253", "2:254"], [kursi]), [try translation(kursi)])
    }

    // MARK: - Word Study

    @MainActor
    func testWordStepperCrossesTheSelectedVerses() throws {
        let engine = try openEngine()
        let keys = (1...4).map { VerseKey(surah: 112, ayah: UInt16($0)) }
        let store = sheet(engine, .hafs, keys.map(\.keyString), keys)
        store.openScreen(.wordStudy)
        XCTAssertEqual(store.wordStepPosition, WordStepPosition(number: 1, total: 15))
        XCTAssertFalse(store.wordStepPosition.canPrevious)

        for _ in 0..<4 { store.stepWord(delta: 1) }
        XCTAssertEqual(store.verseKey, keys[1])
        XCTAssertEqual(store.selectedWordPosition, 1)
        XCTAssertEqual(store.wordStepPosition.number, 5)
        XCTAssertEqual(store.hafsKeys, keys)

        XCTAssertEqual(store.stepWord(delta: -1)?.verseKey, keys[0])
        XCTAssertEqual(store.selectedWordPosition, 4)

        while store.stepWord(delta: 1) != nil {}
        XCTAssertEqual(store.verseKey, keys[3])
        XCTAssertEqual(store.wordStepPosition, WordStepPosition(number: 15, total: 15))
        XCTAssertFalse(store.wordStepPosition.canNext)

        // The menu's actions stay on the selection's first verse.
        store.navigateBack()
        XCTAssertEqual(store.verseKey, keys[0])
        XCTAssertEqual(store.hafsKeys, keys)
    }

    @MainActor
    func testWordStudyShowsOnlyTheWordsOfTheRewayahVerse() throws {
        let engine = try openEngine()
        let hafs17 = [VerseKey(surah: 1, ayah: 7)]
        func study(_ units: [String]) -> VerseStudyStore {
            let store = sheet(engine, .warsh, units, hafs17)
            store.openScreen(.wordStudy)
            return store
        }
        XCTAssertEqual(study(["1:6"]).wbwWords.map(\.position), [1, 2, 3, 4])
        XCTAssertEqual(study(["1:6", "1:7"]).wbwWords.count, 9)

        let seventh = study(["1:7"])
        XCTAssertEqual(seventh.wbwWords.map(\.position), [5, 6, 7, 8, 9])
        // Word by Word lists the whole Hafs verse, but only the verse's own words open Word Study.
        XCTAssertEqual(seventh.verseWbwWords.count, 9)
        XCTAssertEqual(seventh.studyPositions(of: VerseKey(surah: 1, ayah: 7)), [5, 6, 7, 8, 9])
        XCTAssertEqual(study(["1:6", "1:7"]).studyPositions(of: VerseKey(surah: 1, ayah: 7)).count, 9)
        XCTAssertEqual(seventh.selectedWordPosition, 5)
        XCTAssertEqual(seventh.wordStepPosition, WordStepPosition(number: 1, total: 5))
        XCTAssertNil(seventh.stepWord(delta: -1))
        // Word by Word shows the whole Hafs verse; a word of the other verse opens on this one's first.
        XCTAssertEqual(seventh.verseWbwWords.count, 9)
        seventh.openScreen(.wordByWord)
        seventh.openWordStudy(fromWordByWord: 2, of: hafs17[0])
        XCTAssertEqual(seventh.selectedWordPosition, 5)
    }

    func testHeldSlotsFollowTheUnitAnchors() {
        let hafs17 = VerseKey(surah: 1, ayah: 7)
        func held(_ units: [Int], of key: VerseKey = VerseKey(surah: 1, ayah: 7)) -> ClosedRange<UInt16>? {
            WordStudySequence.heldSlots(
                of: key, selected: units.map { Self.warshFatiha[$0] }, surahUnits: Self.warshFatiha
            )
        }
        XCTAssertEqual(held([1]), 1...4)
        XCTAssertEqual(held([2]), 5...UInt16.max)
        XCTAssertNil(held([1, 2]))
        XCTAssertNil(held([0], of: VerseKey(surah: 1, ayah: 6)))
        XCTAssertNil(held([], of: hafs17))

        // The mushaf writes word 3 of 2:181 over the slots 3 and 4.
        let split = VerseKey(surah: 2, ayah: 181)
        let words = (1...5).map {
            WbwWord(
                id: UInt32($0), verseKey: split, position: UInt16($0),
                textUthmani: "w", translation: "", transliteration: ""
            )
        }
        XCTAssertEqual(WordStudySequence.words(words, of: split, in: 4...UInt16.max).map(\.position), [4, 5])
        XCTAssertEqual(WordStudySequence.words(words, of: split, in: 1...3).map(\.position), [1, 2, 3])
    }

    @MainActor
    func testWordStudyOpensAnewEveryTime() throws {
        let engine = try openEngine()
        let keys = [VerseKey(surah: 2, ayah: 2), VerseKey(surah: 2, ayah: 3)]
        let store = sheet(engine, .hafs, keys.map(\.keyString), keys)
        store.openScreen(.wordStudy)
        store.selectWord(position: 3)
        store.selectWordStudyTab(.books)
        store.wordStudyShowAll = true
        store.navigateBack()

        store.openScreen(.wordStudy)
        XCTAssertEqual(store.wordStudyTab, .words)
        XCTAssertFalse(store.wordStudyShowAll)
        XCTAssertEqual(store.verseKey, keys[0])
        XCTAssertEqual(store.selectedWordPosition, 1)

        store.navigateBack()
        store.openScreen(.wordStudy, wordPosition: 4, fromWbw: true)
        XCTAssertEqual(store.selectedWordPosition, 4)
    }

    // MARK: - Similar Verses

    @MainActor
    func testEverySimilarVerseHasItsText() throws {
        let engine = try openEngine()
        let refrain = VerseKey(surah: 55, ayah: 13)
        let store = VerseStudyStore(
            initialVerseKey: refrain, engine: engine, dataSource: LiveRustMushafStudyAdapter(rust: engine)
        )
        store.loadForVerse()
        store.openScreen(.similarVerses)
        XCTAssertGreaterThan(store.similarVerseMatches.count, 25)
        for match in store.similarVerseMatches {
            XCTAssertFalse(store.similarArabicPreviews[match.matchedVerseKey]?.isEmpty ?? true)
        }
    }

    // MARK: - Removing marks

    @MainActor
    func testRemovingAMarkFromARewayahVerseTakesEveryRowThatMarksItAndNoOther() throws {
        let engine = try openEngine()
        let hafs17 = VerseKey(surah: 1, ayah: 7)
        // A Hafs row marks Warsh 1:6 and 1:7; "1:7:1" marks 1:6 alone and "1:7:5" 1:7 alone.
        for (anchor, rewayah) in [("1:7", RewayahId.hafs), ("1:7:1", .warsh), ("1:7:5", .warsh)] {
            try engine.addFlatBookmark(
                FlatBookmarkModel(
                    id: "bm-\(anchor)", verseKey: anchor, surahNumber: 1, ayahNumber: 7,
                    pageNumber: 1, label: "Al-Fatihah", rewayahId: rewayah, createdAtMs: 1, updatedAtMs: 1
                )
            )
            try engine.upsertAnnotatedHighlight(
                AnnotatedHighlightModel(
                    id: "hl-\(anchor)", verseKey: anchor, surahNumber: 1, ayahNumber: 7, color: .blue,
                    pageNumber: 1, rewayahId: rewayah, createdAtMs: 1, updatedAtMs: 1
                )
            )
        }

        let sixth = sheet(engine, .warsh, ["1:6"], [hafs17])
        XCTAssertTrue(sixth.isBookmarked)
        sixth.toggleBookmark(pageNumber: 1)
        sixth.clearHighlight()

        XCTAssertFalse(sixth.isBookmarked)
        XCTAssertNil(sixth.activeHighlight)
        XCTAssertEqual(try engine.listFlatBookmarks().map(\.verseKey), ["1:7:5"])
        XCTAssertEqual(try engine.annotatedHighlightsForSurah(1).map(\.verseKey), ["1:7:5"])
    }

    // MARK: - The other translations and the note of a divided verse

    @MainActor
    func testTranslationScreenListsTheEditionsThatAreNotSelected() throws {
        let engine = try openEngine()
        let store = VerseStudyStore(
            initialVerseKey: VerseKey(surah: 2, ayah: 255),
            engine: engine,
            dataSource: LiveRustMushafStudyAdapter(rust: engine)
        )
        store.loadForVerse()
        XCTAssertTrue(store.shownOtherTranslations.isEmpty)

        store.openScreen(.translation)
        let others = store.shownOtherTranslations.map(\.editionId)
        XCTAssertTrue(others.contains("saheeh"))
        XCTAssertFalse(others.contains("clear-quran"))

        store.toggleTranslationEdition("saheeh")
        XCTAssertFalse(store.shownOtherTranslations.map(\.editionId).contains("saheeh"))

        store.navigateBack()
        XCTAssertTrue(store.shownOtherTranslations.isEmpty)
    }

    @MainActor
    func testTheDefaultTranslationStandsInForOneThatIsNotOnThePhone() throws {
        let engine = try openEngine()
        let store = VerseStudyStore(
            initialVerseKey: VerseKey(surah: 2, ayah: 255),
            initialSelectedTranslationIds: ["not-on-this-phone"],
            engine: engine,
            dataSource: LiveRustMushafStudyAdapter(rust: engine)
        )
        store.loadForVerse()
        XCTAssertEqual(store.translations.map(\.editionId), ["clear-quran"])

        store.openScreen(.translation)
        XCTAssertEqual(store.shownTranslations.map(\.editionId), ["clear-quran"])
        XCTAssertFalse(store.shownOtherTranslations.map(\.editionId).contains("clear-quran"))
        let others = TranslationStudyView.otherEditions(
            of: store.availableTranslations,
            selected: store.selectedTranslationIds,
            shown: store.shownTranslations
        )
        XCTAssertFalse(others.map(\.identifier).contains("clear-quran"))

        // Copy sends what is shown.
        let shown = VerseClipboardFormatter.plainTranslation(try XCTUnwrap(store.translations.first).text)
        XCTAssertFalse(shown.isEmpty)
        XCTAssertTrue(store.formatForClipboard(preset: .bothWithCitation, language: .en).contains(shown))
    }

    @MainActor
    func testTafsirOfADividedVerseIsNotCalledATranslation() throws {
        let engine = try openEngine()
        let store = VerseStudyStore(
            initialVerseKey: VerseKey(surah: 2, ayah: 255),
            rewayah: .warsh,
            unitKeys: ["2:253"],
            hafsKeys: [VerseKey(surah: 2, ayah: 255)],
            engine: engine,
            dataSource: LiveRustMushafStudyAdapter(rust: engine)
        )
        store.loadForVerse()
        store.openScreen(.tafseer)
        XCTAssertEqual(
            store.pagerNotes(language: .en),
            ["Tafsir of all of Hafs 2:255, which Warsh divides between verses 2:253 and 2:254."]
        )
        store.openScreen(.translation)
        XCTAssertEqual(
            store.pagerNotes(language: .en),
            ["Translation of all of Hafs 2:255, which Warsh divides between verses 2:253 and 2:254."]
        )
    }

    // MARK: - Tafsir spans

    func testJoinedTafsirPassagesKeepTheKindOfEachRun() {
        let quote = TafseerInlineSpanModel(kind: .quranQuote, text: "b")
        func passage(_ ayah: UInt16) -> VerseTafseerModel {
            VerseTafseerModel(
                editionId: "169", editionName: "Ibn Kathir", language: "en", direction: .ltr,
                surahNumber: 2, fromAyah: ayah, toAyah: ayah, groupVerseKey: "2:\(ayah)",
                rawHtml: "", plainText: "b", sections: [.paragraph(spans: [quote])]
            )
        }
        let joined = TafseerPassages.joined([passage(1), passage(2)]) { first, _ in "Hafs \(first.ayah)" }
        XCTAssertEqual(
            joined?.sections,
            [.heading(text: "Hafs 1"), .paragraph(spans: [quote]), .heading(text: "Hafs 2"), .paragraph(spans: [quote])]
        )
        XCTAssertEqual(
            TafseerSectionNodeModel.paragraph(text: "a"),
            .paragraph(spans: [TafseerInlineSpanModel(kind: .text, text: "a")])
        )
    }

    // MARK: - Root search

    @MainActor
    func testAFailedRootLookupPublishesNothingAndIsReportedAsFailed() async throws {
        struct Failure: Error {}
        let store = VerseStudyStore(initialVerseKey: VerseKey(surah: 1, ayah: 1), engine: try openEngine())
        var published = 0

        store.runRootLookup({ throw Failure() }, publish: { _, _ in published += 1 })
        await store.rootSearchTask?.value
        XCTAssertEqual(store.rootSearchState, .failed)
        XCTAssertEqual(published, 0)

        store.runRootLookup({ RootLookup() }, publish: { _, _ in published += 1 })
        await store.rootSearchTask?.value
        XCTAssertEqual(store.rootSearchState, .done)
        XCTAssertEqual(published, 1)
    }

    // MARK: - Shared phrase text

    func testSharedPhraseTextUsesTheSourceVerse() {
        func slots(_ texts: [String]) -> [SharedPhraseText.Slot] {
            texts.enumerated().map { SharedPhraseText.Slot(position: UInt16($0.offset + 1), text: $0.element) }
        }
        let numbered = slots((1...15).map { "w\($0)" })
        func join(_ verse: VerseKey, _ from: UInt16, _ to: UInt16) -> String {
            SharedPhraseText.join(slots: numbered, sourceVerse: verse, from: from, to: to, rewayah: .hafs)
        }
        XCTAssertEqual(join(VerseKey(surah: 2, ayah: 23), 3, 5), "w3 w4 w5")
        XCTAssertEqual(join(VerseKey(surah: 2, ayah: 181), 10, 13), "w11 w12 w13 w14")
        XCTAssertEqual(join(VerseKey(surah: 2, ayah: 23), 5, 3), "")

        // Warsh 5:15 has its own verse marker inside the Hafs range, and overlays leave blank slots.
        let warsh = slots(["a", "", "b \u{06DD}\u{0661}\u{0666}"])
        XCTAssertEqual(
            SharedPhraseText.join(
                slots: warsh, sourceVerse: VerseKey(surah: 5, ayah: 15), from: 1, to: 3, rewayah: .warsh
            ),
            "a b"
        )
    }

    // MARK: - Divided verses, translation lines and the Highlight row

    @MainActor
    func testSimilarityScreensAreNotOfferedForAPartOfAHafsVerse() throws {
        let engine = try openEngine()
        let adapter = LiveRustMushafStudyAdapter(rust: engine)
        func offered(_ rewayah: RewayahId, _ units: [String], _ hafs: VerseKey) -> [Bool] {
            let store = VerseStudyStore(
                initialVerseKey: hafs, rewayah: rewayah, unitKeys: units, hafsKeys: [hafs],
                engine: engine, dataSource: adapter
            )
            store.loadForVerse()
            return [store.hasSimilarVerses, store.hasSharedPhrases]
        }

        let asr = VerseKey(surah: 103, ayah: 3)
        XCTAssertEqual(offered(.hafs, [], asr), [true, true])
        // Warsh 103:2 and 103:3 are the two parts of Hafs 103:3; Warsh 2:253 is the start of Hafs 2:255.
        XCTAssertEqual(offered(.warsh, ["103:2"], asr), [false, false])
        XCTAssertEqual(offered(.warsh, ["103:3"], asr), [false, false])
        XCTAssertEqual(offered(.warsh, ["2:253"], VerseKey(surah: 2, ayah: 255)), [false, false])
        // Warsh 2:4 is the whole of Hafs 2:5.
        XCTAssertEqual(offered(.warsh, ["2:4"], VerseKey(surah: 2, ayah: 5)), [true, true])
    }

    @MainActor
    func testAMergedVerseShowsEachTranslationOnItsOwnLine() throws {
        let engine = try openEngine()
        let adapter = LiveRustMushafStudyAdapter(rust: engine)
        let opening = [VerseKey(surah: 2, ayah: 1), VerseKey(surah: 2, ayah: 2)]
        let store = VerseStudyStore(
            initialVerseKey: opening[0], rewayah: .warsh, unitKeys: ["2:1"], hafsKeys: opening,
            engine: engine, dataSource: adapter
        )
        store.loadForVerse()
        let lines = opening.map { key in
            (adapter.getParallelTranslations(verseKey: key, editionIds: ["clear-quran"]).first?.text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        XCTAssertFalse(lines.contains(""))
        XCTAssertEqual(store.primaryTranslationText, lines.joined(separator: "\n"))
        store.openScreen(.translation)
        XCTAssertEqual(store.shownTranslations.first?.text, lines.joined(separator: "\n"))
    }

    @MainActor
    func testTheHighlightRowTakesAnExistingHighlightOff() throws {
        let engine = try openEngine()
        let store = sheet(engine, .hafs, [], [VerseKey(surah: 2, ayah: 255)])
        XCTAssertFalse(store.removeHighlightOrChooseColor())
        XCTAssertEqual(store.activeScreen, .highlight)
        XCTAssertNil(store.activeHighlight)

        store.setHighlightColor("blue", pageNumber: 42)
        store.navigateBack()
        XCTAssertNotNil(store.activeHighlight)
        XCTAssertTrue(store.removeHighlightOrChooseColor())
        XCTAssertNil(store.activeHighlight)
        XCTAssertEqual(store.activeScreen, .menu)
        XCTAssertTrue(try engine.annotatedHighlightsForSurah(2).isEmpty)
    }
}
