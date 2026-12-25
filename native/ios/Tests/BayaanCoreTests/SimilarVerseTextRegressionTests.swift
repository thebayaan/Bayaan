// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class SimilarVerseTextRegressionTests: XCTestCase {
    private func openEngine() throws -> UniFfiBayaanEngine {
        let dataDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_similar_\(UUID().uuidString)", isDirectory: true)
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

    @MainActor
    private func store(_ engine: UniFfiBayaanEngine, _ rewayah: RewayahId) -> VerseStudyStore {
        VerseStudyStore(
            initialVerseKey: VerseKey(surah: 2, ayah: 2),
            rewayah: rewayah,
            engine: engine,
            dataSource: LiveRustMushafStudyAdapter(rust: engine)
        )
    }

    @MainActor
    func testPreviewIsTheMushafsVerseWithItsMarker() throws {
        let engine = try openEngine()
        let verse = VerseKey(surah: 2, ayah: 29)
        XCTAssertTrue(store(engine, .hafs).arabicPreview(for: verse).hasSuffix("\u{06DD}\u{0662}\u{0669}"))
        XCTAssertEqual(
            store(engine, .warsh).arabicPreview(for: verse),
            try engine.verseShareText(rewayah: .warsh, verseKey: verse)
        )
    }

    @MainActor
    func testPreviewHasTheMushafsSlotsWhereAWordTakesTwo() throws {
        let engine = try openEngine()
        let source = LiveRustMushafStudyAdapter(rust: engine)
        for (surah, ayah) in [(2, 181), (8, 6), (13, 37)] {
            let verse = VerseKey(surah: UInt16(surah), ayah: UInt16(ayah))
            let slots = source.getMushafWordSlots(verseKey: verse, rewayah: .hafs)
            XCTAssertEqual(
                store(engine, .hafs).arabicPreview(for: verse),
                slots.map(\.text).filter { !$0.isEmpty }.joined(separator: " ")
            )
        }
    }

    @MainActor
    func testExpandedVerseHasTajweedInHafsOnly() throws {
        let engine = try openEngine()
        let verse = VerseKey(surah: 2, ayah: 29)
        let hafs = store(engine, .hafs)
        let text = hafs.arabicPreview(for: verse)
        let spans = hafs.rustTajweedSpans(forText: text, verseKey: verse, darkMode: false)
        XCTAssertFalse(spans.isEmpty)
        // The verse marker stays in the text colour.
        let marker = try XCTUnwrap(text.unicodeScalars.firstIndex(of: "\u{06DD}"))
        let markerOffset = text.unicodeScalars.distance(from: text.unicodeScalars.startIndex, to: marker)
        XCTAssertTrue(spans.allSatisfy { Int($0.endChar) <= markerOffset })

        let warsh = store(engine, .warsh)
        XCTAssertTrue(
            warsh.rustTajweedSpans(forText: warsh.arabicPreview(for: verse), verseKey: verse, darkMode: false).isEmpty
        )
    }
}
