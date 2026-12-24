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
