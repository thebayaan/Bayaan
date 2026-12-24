// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class StudyViewsRegressionTests: XCTestCase {
    // MARK: - Rasm of a word

    private static let verse100 = VerseKey(surah: 100, ayah: 1)

    private func note(
        _ kind: RasmKindModel,
        standard: String,
        mushaf: String = "",
        from: UInt16 = 1,
        to: UInt16 = 1,
        imlaei: String,
        mark: (UInt32, UInt32)?,
        basis: RasmBasisModel = .sign
    ) -> RasmNoteModel {
        RasmNoteModel(
            verseKey: Self.verse100,
            wordFrom: from,
            wordTo: to,
            imlaei: imlaei,
            kind: kind,
            standard: standard,
            mushaf: mushaf,
            markFrom: mark?.0,
            markTo: mark?.1,
            basis: basis
        )
    }

    private func word(_ position: UInt16, _ text: String) -> WbwWord {
        WbwWord(
            id: UInt32(position),
            verseKey: Self.verse100,
            position: position,
            textUthmani: text,
            translation: "",
            transliteration: ""
        )
    }

    /// 100:1 word 1 has two omitted alifs: one card with both spellings, not one card per letter.
    func testRasmShowsBothSpellingsOncePerWord() throws {
        let imlaei = "وَالْعَادِيَاتِ"
        let units = RasmWordUnit.units(from: [
            note(.hadhf, standard: "ا", imlaei: imlaei, mark: (7, 8)),
            note(.hadhf, standard: "ا", imlaei: imlaei, mark: (12, 13)),
            note(.badal, standard: "ا", mushaf: "و", imlaei: imlaei, mark: (1, 2), basis: .unconfirmed),
        ])
        XCTAssertEqual(units.count, 1)
        let unit = try XCTUnwrap(units.first)
        XCTAssertEqual(unit.notes.map(\.markFrom), [7, 12])
        XCTAssertEqual(unit.mushafText(in: [word(1, "وَٱلْعَٰدِيَٰتِ")]), "وَٱلْعَٰدِيَٰتِ")

        let runs = unit.standardRuns
        XCTAssertEqual(runs.map(\.text).joined(), imlaei)
        XCTAssertEqual(runs.filter(\.marked).map(\.text), ["ا", "ا"])
        XCTAssertEqual(runs.map(\.marked), [false, true, false, true, false])
    }

    func testRasmOfJoinedWordsNeedsEveryWord() throws {
        let unit = try XCTUnwrap(
            RasmWordUnit.units(from: [
                note(.fasl, standard: "", from: 2, to: 3, imlaei: "كُلَّمَا", mark: nil),
            ]).first
        )
        XCTAssertEqual(unit.mushafText(in: [word(1, "a"), word(2, "b"), word(3, "c")]), "b c")
        XCTAssertNil(unit.mushafText(in: [word(1, "a"), word(2, "b")]))
        XCTAssertEqual(unit.standardRuns, [MarkedTextRun(text: "كُلَّمَا", marked: false)])
    }

    func testMarkedRunsMergeAndClampRanges() {
        XCTAssertEqual(
            MarkedTextRun.runs(of: "abcdef", marks: [(4, 99), (1, 3), (2, 4), (5, 5)]),
            [MarkedTextRun(text: "a", marked: false), MarkedTextRun(text: "bcdef", marked: true)]
        )
        XCTAssertEqual(MarkedTextRun.runs(of: "", marks: [(0, 1)]), [])
    }

    func testNotesOfDifferentWordsStaySeparate() {
        let units = RasmWordUnit.units(from: [
            note(.hadhf, standard: "ا", from: 1, to: 1, imlaei: "x", mark: nil),
            note(.hadhf, standard: "ا", from: 2, to: 2, imlaei: "y", mark: nil),
        ])
        XCTAssertEqual(units.map(\.imlaei), ["x", "y"])
    }

    // MARK: - Theme passage in another rewayah

    private func unit(_ ayah: UInt16, surah: UInt16 = 2, hafs: [String]) -> VerseUnitModel {
        VerseUnitModel(
            rewayah: .warsh,
            surah: surah,
            ayah: ayah,
            key: "\(surah):\(ayah)",
            index: UInt32(ayah),
            firstWordId: 0,
            lastWordId: 0,
            hafsKeys: hafs,
            anchorKey: hafs.first ?? ""
        )
    }

    func testThemePassageCountsTheRewayahsVerses() {
        // Warsh joins Hafs 2:1 and 2:2.
        let units = [
            unit(1, hafs: ["2:1", "2:2"]), unit(2, hafs: ["2:3"]), unit(3, hafs: ["2:4"]),
            unit(4, hafs: ["2:5"]), unit(5, hafs: ["2:6"]), unit(6, hafs: ["2:7"]),
        ]
        XCTAssertEqual(
            ThemePassage.inRewayah(surah: 2, ayahFrom: 1, ayahTo: 5, units: units),
            ThemePassage(rangeLabel: "2:1 – 2:4", verseCount: 4)
        )
        XCTAssertEqual(
            ThemePassage.inRewayah(surah: 2, ayahFrom: 6, ayahTo: 7, units: units),
            ThemePassage(rangeLabel: "2:5 – 2:6", verseCount: 2)
        )
        XCTAssertNil(ThemePassage.inRewayah(surah: 2, ayahFrom: 6, ayahTo: 7, units: []))
        XCTAssertNil(ThemePassage.inRewayah(surah: 2, ayahFrom: 7, ayahTo: 6, units: units))
    }

    func testWarshThemePassagesFromTheRealVerseMap() throws {
        let engine = try openEngine()
        func passage(_ surah: UInt16, _ from: UInt16, _ to: UInt16) throws -> ThemePassage? {
            ThemePassage.inRewayah(
                surah: surah,
                ayahFrom: from,
                ayahTo: to,
                units: try engine.rewayahVerseUnitsForSurah(rewayah: .warsh, surah: surah)
            )
        }
        XCTAssertEqual(try passage(2, 1, 5), ThemePassage(rangeLabel: "2:1 – 2:4", verseCount: 4))
        XCTAssertEqual(try passage(2, 8, 16), ThemePassage(rangeLabel: "2:7 – 2:15", verseCount: 9))
        XCTAssertEqual(try passage(106, 1, 4), ThemePassage(rangeLabel: "106:1 – 106:5", verseCount: 5))
    }

    private func openEngine() throws -> UniFfiBayaanEngine {
        let dataDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_study_views_\(UUID().uuidString)", isDirectory: true)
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

    // MARK: - Root search, 30 ayahs at a time

    func testRootSearchShowsThirtyMoreAtATime() {
        let all = RootSearchPaging.Query(root: "ء ل ه", lemmaId: nil, lemma: nil)
        var paging = RootSearchPaging()
        XCTAssertEqual(paging.shown(of: 1879, for: all), 30)
        XCTAssertEqual(paging.nextPage(of: 1879, for: all), 30)
        paging.showMore(for: all)
        XCTAssertEqual(paging.shown(of: 1879, for: all), 60)
        XCTAssertEqual(paging.shown(of: 31, for: all), 31)
        XCTAssertEqual(paging.nextPage(of: 31, for: all), 0)

        XCTAssertEqual(RootSearchPaging().nextPage(of: 31, for: all), 1)
        XCTAssertEqual(RootSearchPaging().shown(of: 0, for: all), 0)
        XCTAssertEqual(RootSearchPaging().nextPage(of: 0, for: all), 0)
    }

    func testAnotherFormOrRootStartsAtThirtyAgain() {
        let all = RootSearchPaging.Query(root: "ء ل ه", lemmaId: nil, lemma: nil)
        let form = RootSearchPaging.Query(root: "ء ل ه", lemmaId: 4, lemma: "إِلَٰه")
        let other = RootSearchPaging.Query(root: "ق و ل", lemmaId: nil, lemma: nil)
        var paging = RootSearchPaging()
        paging.showMore(for: all)
        paging.showMore(for: all)
        XCTAssertEqual(paging.shown(of: 1000, for: all), 90)
        XCTAssertEqual(paging.shown(of: 1000, for: form), 30)
        XCTAssertEqual(paging.shown(of: 1000, for: other), 30)
        paging.showMore(for: form)
        XCTAssertEqual(paging.shown(of: 1000, for: form), 60)
        XCTAssertEqual(paging.shown(of: 1000, for: all), 30)
    }
}
