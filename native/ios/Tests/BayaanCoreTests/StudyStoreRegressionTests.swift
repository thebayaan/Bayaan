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
        XCTAssertTrue(hafs.isMarked(byRow: "1:7:5", savedIn: .warsh))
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
}
