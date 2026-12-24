// @ai-generated
import BayaanCoreModels
import func BayaanFFI.findTextAllahNameSpans
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import SwiftUI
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

    /// 2:124 word 3 leaves out two different letters; each has its own line.
    func testRasmKeepsTwoNotesOfOneKind() {
        let units = RasmWordUnit.units(from: [
            note(.hadhf, standard: "ا", from: 3, to: 3, imlaei: "إِبْرَاهِيمَ", mark: (6, 7)),
            note(.hadhf, standard: "ي", from: 3, to: 3, imlaei: "إِبْرَاهِيمَ", mark: (9, 10)),
        ])
        XCTAssertEqual(units.map { $0.notes.map(\.standard) }, [["ا", "ي"]])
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

    // MARK: - Root search ayahs in another rewayah

    func testRootSearchNamesTheRewayahsOwnVerse() throws {
        let engine = try openEngine()
        func label(_ surah: UInt16, _ ayah: UInt16, position: UInt32) throws -> [String?] {
            let reference = MushafSearchVerses.hitReference(
                verseKey: VerseKey(surah: surah, ayah: ayah),
                position: position,
                rewayah: .warsh,
                units: try engine.rewayahVerseUnitsForSurah(rewayah: .warsh, surah: surah)
            )
            return [reference.key, reference.rewayah?.rawValue]
        }
        let warsh = RewayahId.warsh.rawValue
        XCTAssertEqual(try label(2, 285, position: 1), ["2:284", warsh])
        XCTAssertEqual(try label(1, 7, position: 2), ["1:6", warsh])
        XCTAssertEqual(try label(1, 7, position: 6), ["1:7", warsh])
        XCTAssertEqual(try label(1, 1, position: 1), ["1:1", RewayahId.hafs.rawValue])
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

    // MARK: - A reader's own spelling in the Readings section

    private func reading(
        _ groups: [WordReadingGroupModel],
        own: [(RewayahId, String?)]
    ) -> WordReadingSlotModel {
        WordReadingSlotModel(
            verseKey: Self.verse100,
            position: 1,
            wordId: 1,
            texts: groups.map(\.text),
            groups: groups,
            memberOverrides: own.map {
                MemberReadingOverrideModel(
                    rewayah: $0.0,
                    ownText: $0.1,
                    silahIndices: [],
                    verseEndOverride: nil,
                    wordCountOverride: nil
                )
            },
            unnumberedBasmalaMembers: []
        )
    }

    /// 107:1 word 1: Warsh and Qalun share a group, but Qalun writes the word in its own way.
    func testReadingsShowTheSpellingOfEachReader() {
        let hafs = WordReadingGroupModel(kind: .asHafs, text: "أَرَءَيْتَ", members: [.hafs, .shubah])
        let differs = WordReadingGroupModel(kind: .differs, text: "اَرَٰٓي۟تَ", members: [.warsh, .qalun])
        let slot = reading([hafs, differs], own: [(.qalun, "أَرَٰ۬ي۟تَ")])
        XCTAssertEqual(MemberReadingLine.lines(of: hafs, in: slot), [])
        XCTAssertEqual(
            MemberReadingLine.lines(of: differs, in: slot),
            [MemberReadingLine(rewayah: .qalun, text: "أَرَٰ۬ي۟تَ")]
        )
    }

    /// 2:6 word 6: read alike by all, with silah in three readers. The lines are in member order.
    func testReadingsShowSilahSpellings() {
        let group = WordReadingGroupModel(
            kind: .asHafs,
            text: "ءَأَنذَرْتَهُمْ",
            members: [.hafs, .shubah, .bazzi, .qunbul, .warsh, .qalun]
        )
        let slot = reading(
            [group],
            own: [(.warsh, "ءَآنذَر۟تَهُمُۥٓ"), (.bazzi, "ءَا۬نذَرْتَهُمُۥ"), (.qunbul, "ءَا۬نذَرْتَهُمُۥ"), (.qalun, nil)]
        )
        XCTAssertEqual(
            MemberReadingLine.lines(of: group, in: slot).map(\.rewayah),
            [.bazzi, .qunbul, .warsh]
        )
    }

    func testReadingOfOneReaderIsNotRepeated() {
        let group = WordReadingGroupModel(kind: .differs, text: "x", members: [.warsh])
        XCTAssertEqual(MemberReadingLine.lines(of: group, in: reading([group], own: [(.warsh, "x")])), [])
        XCTAssertEqual(MemberReadingLine.lines(of: group, in: reading([group], own: [(.warsh, "y")])).count, 1)
    }

    /// 1:7 word 7: Bazzi reads the word with silah; the added marks are coloured.
    func testSilahMarksAreMarkedInTheReadersOwnText() throws {
        let group = WordReadingGroupModel(kind: .asHafs, text: "عَلَيْهِمْ", members: [.hafs, .bazzi])
        let slot = silahReading(group, member: .bazzi, text: "عَلَيْهِمُۥ", silah: [9, 10])

        let line = try XCTUnwrap(MemberReadingLine.lines(of: group, in: slot).first)
        XCTAssertEqual(line.rewayah, .bazzi)
        XCTAssertEqual(line.runs.map(\.text), ["عَلَيْهِم", "\u{064F}\u{06E5}"])
        XCTAssertEqual(line.runs.map(\.marked), [false, true])

        let shared = MemberReadingLine.groupLine(of: group, in: slot)
        XCTAssertEqual(shared.rewayah, .hafs)
        XCTAssertEqual(shared.runs, [MarkedTextRun(text: "عَلَيْهِمْ", marked: false)])
    }

    /// The group's text belongs to its first member: that reader's font, and silah only if it is theirs.
    func testGroupTextBelongsToItsFirstMember() {
        let group = WordReadingGroupModel(kind: .differs, text: "عَلَيْهِمُۥ", members: [.qunbul, .warsh])
        let own = silahReading(group, member: .qunbul, text: "عَلَيْهِمُۥ", silah: [9, 10])
        XCTAssertEqual(
            MemberReadingLine.groupLine(of: group, in: own),
            MemberReadingLine(rewayah: .qunbul, text: "عَلَيْهِمُۥ", silahIndices: [9, 10])
        )
        let otherMember = silahReading(group, member: .warsh, text: "عَلَيْهِمُۥ", silah: [9, 10])
        XCTAssertEqual(MemberReadingLine.groupLine(of: group, in: otherMember).silahIndices, [])
        let otherText = silahReading(group, member: .qunbul, text: "عَلَيْهُمُۥ", silah: [9, 10])
        XCTAssertEqual(MemberReadingLine.groupLine(of: group, in: otherText).silahIndices, [])
    }

    private func silahReading(
        _ group: WordReadingGroupModel,
        member: RewayahId,
        text: String,
        silah: [UInt16]
    ) -> WordReadingSlotModel {
        WordReadingSlotModel(
            verseKey: Self.verse100,
            position: 1,
            wordId: 1,
            texts: [group.text],
            groups: [group],
            memberOverrides: [
                MemberReadingOverrideModel(
                    rewayah: member,
                    ownText: text,
                    silahIndices: silah,
                    verseEndOverride: nil,
                    wordCountOverride: nil
                ),
            ],
            unnumberedBasmalaMembers: []
        )
    }

    // MARK: - Verses of a tafseer passage

    func testTafseerNamesTheVersesOfAGroupedPassageOnly() {
        XCTAssertEqual(TafseerPassageRange.label(surah: 112, fromAyah: 1, toAyah: 4), "112:1 – 112:4")
        XCTAssertNil(TafseerPassageRange.label(surah: 2, fromAyah: 2, toAyah: 2))
    }

    // MARK: - Caption of the i'rab books

    func testHafsVerseRangeLabel() {
        func label(_ keys: [(UInt16, UInt16)]) -> String {
            HafsVerseRange.label(of: keys.map { VerseKey(surah: $0.0, ayah: $0.1) })
        }
        XCTAssertEqual(label([(2, 6)]), "2:6")
        XCTAssertEqual(label([(2, 1), (2, 2)]), "2:1-2")
        XCTAssertEqual(label([(2, 286), (3, 1)]), "2:286 - 3:1")
        XCTAssertEqual(label([]), "")
    }

    // MARK: - Active translations

    private func edition(_ id: String) -> TranslationEditionModel {
        TranslationEditionModel(identifier: id, name: id, englishName: id, language: "en", direction: .ltr)
    }

    func testActiveTranslationsLeaveOutEditionsNotOnTheDevice() {
        let list = ActiveTranslationList(
            savedIds: ["saheeh", "ur.jalandhry", "clear-quran"],
            installed: [edition("saheeh"), edition("clear-quran")]
        )
        XCTAssertEqual(list.rows.map(\.editionId), ["saheeh", "clear-quran"])
        // Moving a row passes the places in the saved list.
        XCTAssertEqual(list.savedIndex(from: 0, by: 1), 2)
        XCTAssertEqual(list.savedIndex(from: 1, by: -1), 0)
        XCTAssertNil(list.savedIndex(from: 0, by: -1))
        XCTAssertNil(list.savedIndex(from: 1, by: 1))
        XCTAssertTrue(list.canToggle("saheeh"))
    }

    func testLastTranslationWithTextStaysOn() {
        let list = ActiveTranslationList(
            savedIds: ["ur.jalandhry", "saheeh"],
            installed: [edition("saheeh"), edition("clear-quran")]
        )
        XCTAssertFalse(list.canToggle("saheeh"))
        XCTAssertTrue(list.canToggle("clear-quran"))

        let onlyMissing = ActiveTranslationList(savedIds: ["ur.jalandhry"], installed: [edition("saheeh")])
        XCTAssertEqual(onlyMissing.rows, [])
        XCTAssertTrue(onlyMissing.canToggle("saheeh"))
    }

    func testActiveTranslationsWithoutACatalogueAreAllListed() {
        let list = ActiveTranslationList(savedIds: ["saheeh", "a"], installed: [])
        XCTAssertEqual(list.rows.map(\.savedIndex), [0, 1])
    }

    // MARK: - Readings of every word

    private struct ReadingsStub: ReadableWordReadingsSource {
        let rows: [WordReadingSlotModel]?
        func readableVerseReadings(verseKey: VerseKey) -> [WordReadingSlotModel]? { rows }
    }

    private func readingsRow(
        _ position: UInt16,
        texts: [String],
        members: [RewayahId],
        overrides: [MemberReadingOverrideModel] = [],
        basmala: [RewayahId] = [],
        mergedSpan: WordIdSpanModel? = nil
    ) -> WordReadingSlotModel {
        WordReadingSlotModel(
            verseKey: Self.verse100,
            position: position,
            wordId: UInt32(position),
            texts: texts,
            groups: [WordReadingGroupModel(kind: .asHafs, text: texts.first ?? "", members: members)],
            memberOverrides: overrides,
            unnumberedBasmalaMembers: basmala,
            mergedSpan: mergedSpan
        )
    }

    private func readingOverride(
        _ rewayah: RewayahId,
        ownText: String? = nil,
        verseEnd: Int32? = nil,
        words: UInt16? = nil
    ) -> MemberReadingOverrideModel {
        MemberReadingOverrideModel(
            rewayah: rewayah,
            ownText: ownText,
            silahIndices: [],
            verseEndOverride: verseEnd,
            wordCountOverride: words
        )
    }

    func testAFailedReadIsNotAWordReadAlike() {
        let row = readingsRow(2, texts: ["a"], members: [.hafs])
        let verse = Self.verse100
        XCTAssertEqual(WordReadings.rows(loaded: [row], source: nil, verseKey: verse), [row])
        XCTAssertNil(WordReadings.rows(loaded: [], source: nil, verseKey: verse))
        XCTAssertNil(WordReadings.rows(loaded: [], source: ReadingsStub(rows: nil), verseKey: verse))
        XCTAssertEqual(WordReadings.rows(loaded: [], source: ReadingsStub(rows: []), verseKey: verse), [])
        XCTAssertEqual(WordReadings.rows(loaded: [], source: ReadingsStub(rows: [row]), verseKey: verse), [row])
    }

    func testMushafSlotsOfAWordByWordPosition() {
        func positions(_ surah: UInt16, _ ayah: UInt16, _ position: UInt16) -> [UInt16] {
            WordReadings.mushafPositions(verseKey: VerseKey(surah: surah, ayah: ayah), position: position)
        }
        XCTAssertEqual(positions(2, 181, 2), [2])
        XCTAssertEqual(positions(2, 181, 3), [3, 4])
        XCTAssertEqual(positions(2, 181, 4), [5])
        XCTAssertEqual(positions(2, 1, 3), [3])
    }

    /// A word without a row shows no text, so there the rewayah's own spelling is always drawn.
    func testTheCurrentRewayahsOwnSpelling() {
        let words = [
            SharedPhraseText.Slot(position: 1, text: "warsh"),
            SharedPhraseText.Slot(position: 2, text: "last \u{06DD}\u{0662}"),
        ]
        func own(_ slot: WordReadingSlotModel?, position: UInt16 = 1, rewayah: RewayahId = .warsh) -> String? {
            WordReadings.currentText(
                slot: slot,
                verseKey: Self.verse100,
                position: position,
                rewayah: rewayah,
                mushafWords: { words }
            )
        }
        XCTAssertEqual(own(nil), "warsh")
        XCTAssertEqual(own(nil, position: 2), "last")
        XCTAssertNil(own(nil, position: 3))
        XCTAssertNil(own(nil, rewayah: .hafs))
        XCTAssertEqual(own(readingsRow(1, texts: ["hafs"], members: [.hafs, .warsh])), "warsh")
        XCTAssertNil(own(readingsRow(1, texts: ["warsh"], members: [.hafs, .warsh])))
        let shownAlready = readingsRow(
            1,
            texts: ["hafs"],
            members: [.hafs, .warsh],
            overrides: [readingOverride(.warsh, ownText: "other")]
        )
        XCTAssertNil(own(shownAlready))
    }

    func testTheCurrentSpellingTakesItsPlaceAmongTheReadersLines() {
        let row = readingsRow(
            1,
            texts: ["hafs"],
            members: [.hafs, .bazzi, .warsh, .qalun],
            overrides: [readingOverride(.bazzi, ownText: "b"), readingOverride(.qalun, ownText: "q")]
        )
        XCTAssertEqual(
            MemberReadingLine.lines(of: row.groups[0], in: row, current: .warsh, mushafText: "w"),
            [
                MemberReadingLine(rewayah: .bazzi, text: "b"),
                MemberReadingLine(rewayah: .warsh, text: "w"),
                MemberReadingLine(rewayah: .qalun, text: "q"),
            ]
        )
    }

    /// 15:7 word 1: two Hafs words that the other rewayat write apart from Hafs's one, with a row each.
    func testAWordWrittenOverTwoWordsIsNotedAsReadTogether() {
        let texts = ["one two", "onetwo"]
        let overrides = [readingOverride(.warsh, words: 1), readingOverride(.qalun, words: 3)]
        let span = WordIdSpanModel(firstWordId: 1, lastWordId: 2)
        let first = readingsRow(1, texts: texts, members: [.hafs, .warsh, .qalun], overrides: overrides, mergedSpan: span)
        let second = readingsRow(2, texts: texts, members: [.hafs, .warsh, .qalun], overrides: overrides, mergedSpan: span)
        let notes = WordReadings.notes(of: first)
        XCTAssertEqual(notes.span, .next)
        XCTAssertEqual(notes.joined, [.warsh])
        XCTAssertEqual(notes.apart, [.qalun])
        XCTAssertEqual(WordReadings.span(of: second), .previous)
        // 37:130 word 3 holds a space and is one word: the index gives it no span.
        XCTAssertNil(WordReadings.span(of: readingsRow(3, texts: texts, members: [.hafs])))
        XCTAssertEqual(
            WordReadings.currentText(
                slot: second,
                verseKey: Self.verse100,
                position: 2,
                rewayah: .warsh,
                mushafWords: {
                    [SharedPhraseText.Slot(position: 1, text: "a"), SharedPhraseText.Slot(position: 2, text: "b")]
                }
            ),
            "a b"
        )
    }

    func testVerseEndAndBasmalaNotes() {
        let row = readingsRow(
            4,
            texts: ["a"],
            members: [.hafs, .bazzi, .qunbul, .warsh, .susi],
            overrides: [
                readingOverride(.bazzi, verseEnd: 3),
                readingOverride(.qunbul, verseEnd: 3),
                readingOverride(.warsh, verseEnd: 0),
                readingOverride(.susi, verseEnd: 0),
            ],
            basmala: [.warsh]
        )
        let notes = WordReadings.notes(of: row)
        XCTAssertEqual(notes.verseEnds, [WordReadings.VerseEnd(verse: 3, rewayat: [.bazzi, .qunbul])])
        XCTAssertEqual(notes.noVerseEnd, [.susi])
        XCTAssertEqual(notes.basmalaUnnumbered, [.warsh])
        XCTAssertNil(notes.span)
    }

    // MARK: - I'rab books of a range

    private func book(_ bookId: UInt32, _ passageIds: [UInt32]) -> IrabBookPassagesModel {
        IrabBookPassagesModel(
            bookId: bookId,
            bookNameAr: "book \(bookId)",
            authorAr: "author",
            passages: passageIds.map {
                IrabPassageModel(id: $0, bookId: bookId, bookNameAr: "book \(bookId)", authorAr: "author", text: "t\($0)")
            }
        )
    }

    private func ayat(_ range: ClosedRange<UInt16>) -> [VerseKey] {
        range.map { VerseKey(surah: 100, ayah: $0) }
    }

    /// 100:1-6: one page covers all six, one the first five and one the sixth.
    func testBookPassagesAreGroupedByTheVersesThatHaveThem() {
        let parts = ayat(1...6).map { key in
            (verseKey: key, books: [book(309, [34]), book(318, [key.ayah < 6 ? 1343 : 1344])])
        }
        let groups = IrabBookGroups.merge(parts)
        XCTAssertEqual(groups.map(\.verseKeys), [ayat(1...6), ayat(1...5), ayat(6...6)])
        XCTAssertEqual(groups.map { $0.books.map(\.bookId) }, [[309], [318], [318]])
        XCTAssertEqual(groups.map { $0.books.flatMap(\.passages).map(\.id) }, [[34], [1343], [1344]])
    }

    func testBookPassagesKeepTheirOrderAndVersesWithoutOneMakeNoGroup() {
        let keys = ayat(1...3)
        let groups = IrabBookGroups.merge([
            (verseKey: keys[0], books: [book(1, [1, 2]), book(2, [9])]),
            (verseKey: keys[1], books: []),
            (verseKey: keys[2], books: [book(1, [3])]),
        ])
        XCTAssertEqual(groups.map(\.verseKeys), [[keys[0]], [keys[2]]])
        XCTAssertEqual(groups.first?.books, [book(1, [1, 2]), book(2, [9])])
        XCTAssertEqual(groups.last?.books, [book(1, [3])])
    }

    func testBookGroupsAreReadOncePerSelection() {
        let cache = IrabBookGroupsCache()
        var reads: [UInt16] = []
        func groups(_ range: ClosedRange<UInt16>) -> [IrabBookGroup] {
            cache.groups(of: ayat(range)) { key in
                reads.append(key.ayah)
                return [book(1, [7])]
            }
        }
        XCTAssertEqual(groups(1...2).map(\.verseKeys), [ayat(1...2)])
        XCTAssertEqual(groups(1...2).count, 1)
        XCTAssertEqual(reads, [1, 2])
        XCTAssertEqual(groups(3...3).map(\.verseKeys), [ayat(3...3)])
        XCTAssertEqual(reads, [1, 2, 3])
    }

    func testLongBookPassagesAreCutAt700() {
        let exact = String(repeating: "a", count: 700)
        XCTAssertFalse(IrabPassageCut.isLong(exact))
        XCTAssertEqual(IrabPassageCut.shown(exact, open: false), exact)
        XCTAssertEqual(IrabPassageCut.shown(exact + "b", open: false), exact + "…")
        XCTAssertEqual(IrabPassageCut.shown(exact + "b", open: true), exact + "b")
        // A letter is not parted from its mark.
        let marked = String(repeating: "a", count: 699) + "\u{0628}\u{064E}tail"
        XCTAssertEqual(IrabPassageCut.shown(marked, open: false), String(repeating: "a", count: 699) + "…")
    }

    // MARK: - Arabic meaning, quoted words and word options

    private func meaning(_ from: UInt16?, _ to: UInt16?) -> GharibEntryModel {
        GharibEntryModel(
            verseKey: Self.verse100,
            sourceId: 1,
            ord: 1,
            wordFrom: from,
            wordTo: to,
            headword: "headword",
            gloss: "gloss",
            note: "",
            part: "",
            page: ""
        )
    }

    func testArabicMeaningQuotesTheMushafsWordsOfALongerSpanOnly() {
        let words = [word(1, "a"), word(2, "b"), word(3, "c")]
        XCTAssertEqual(GharibQuote.text(of: meaning(2, 3), in: words), "b c")
        XCTAssertNil(GharibQuote.text(of: meaning(2, 2), in: words))
        XCTAssertNil(GharibQuote.text(of: meaning(2, nil), in: words))
        XCTAssertNil(GharibQuote.text(of: meaning(3, 4), in: words))
        XCTAssertNil(GharibQuote.text(of: meaning(nil, nil), in: words))
    }

    func testAQuotedWordsLinkNamesItAndOpensOnlyInsideTheSelection() throws {
        let ref = StudyWordRef(verseKey: VerseKey(surah: 2, ayah: 3), position: 1)
        let url = try XCTUnwrap(ref.url)
        XCTAssertEqual(url.absoluteString, "bayaan-word://word/2/3/1")
        XCTAssertEqual(StudyWordRef(url: url), ref)
        XCTAssertNil(StudyWordRef(url: try XCTUnwrap(URL(string: "https://example.com/2/3/1"))))

        let shown = VerseKey(surah: 2, ayah: 2)
        let third = VerseKey(surah: 2, ayah: 3)
        XCTAssertFalse(ref.canOpen(shownVerse: shown, positions: [1, 2], selection: [shown]))
        XCTAssertTrue(ref.canOpen(shownVerse: shown, positions: [1, 2], selection: [shown, third]))
        XCTAssertTrue(ref.canOpen(shownVerse: third, positions: [1, 2], selection: [third]))
        XCTAssertFalse(ref.canOpen(shownVerse: third, positions: [2], selection: [third]))
    }

    @MainActor
    func testQuotedWordsOfTheSelectionAreLinks() {
        let shown = VerseKey(surah: 2, ayah: 2)
        func links(_ selection: [VerseKey]) -> [String] {
            let line = WordStudyTextFormatter.resolveWordRefs(
                "x {{1}} y {{2:3:1}}",
                verseKey: shown,
                verseWords: [word(1, "w")],
                engine: nil,
                language: .en,
                linkColor: .red,
                canOpen: { $0.canOpen(shownVerse: shown, positions: [1], selection: selection) }
            )
            return line.runs.compactMap { $0.link?.absoluteString }
        }
        XCTAssertEqual(links([shown]), ["bayaan-word://word/2/2/1"])
        XCTAssertEqual(
            links([shown, VerseKey(surah: 2, ayah: 3)]),
            ["bayaan-word://word/2/2/1", "bayaan-word://word/2/3/1"]
        )
    }

    func testWordSheetsFollowTheWordByWordOptionsOfTheLanguage() throws {
        let engine = PreviewBayaanEngine()
        func shown(_ language: LanguageCode) -> [Bool] {
            let aids = WordReadingAids.of(language, engine: engine)
            return [aids.wbwShowTranslation, aids.wbwShowTransliteration]
        }
        XCTAssertEqual(shown(.en), [true, false])
        XCTAssertEqual(shown(.ar), [false, false])
        _ = try engine.updateReadingAidsForLanguage(.en, patch: ReadingAidsPatchModel(wbwShowTranslation: false))
        XCTAssertEqual(shown(.en), [false, false])
        XCTAssertEqual(shown(.ar), [false, false])
    }

    // MARK: - Word study citations

    private func source(_ id: UInt32, viaAr: String = "", viaEn: String = "") -> WordStudySourceModel {
        WordStudySourceModel(
            id: id,
            nameAr: "name",
            nameEn: "Name",
            authorAr: "",
            authorEn: "",
            viaAr: viaAr,
            viaEn: viaEn
        )
    }

    func testCitationsNameThePublisherOncePerPublisher() {
        let publisher = source(1, viaAr: "ar", viaEn: "en")
        XCTAssertEqual(WordStudyCitation.via(of: publisher, isRTL: false), "en")
        XCTAssertEqual(WordStudyCitation.via(of: publisher, isRTL: true), "ar")
        XCTAssertEqual(WordStudyCitation.via(of: source(1, viaAr: "ar"), isRTL: false), "ar")

        let entries = [meaning(1, 1), meaning(1, 2)]
        XCTAssertEqual(WordStudyCitation.publishers(of: entries, sources: [1: publisher], isRTL: false), ["en"])
        XCTAssertEqual(WordStudyCitation.publishers(of: entries, sources: [1: source(1)], isRTL: false), [])
        XCTAssertEqual(WordStudyCitation.publishers(of: entries, sources: [:], isRTL: false), [])
    }

    @MainActor
    func testRasmCitationNamesThePublisherNotTheBook() throws {
        let named = try XCTUnwrap(
            WordStudyTextFormatter.formatRasmSourceCitation(
                sources: [source(1, viaAr: "ar", viaEn: "Publisher")],
                engine: nil,
                language: .en
            )
        )
        XCTAssertTrue(named.contains("Publisher"))
        XCTAssertFalse(named.contains("Name"))
    }

    // MARK: - The reader's Arabic text settings on the word screens

    private struct RustAllahNames: VerseTextAllahNameSource {
        func allahNameSpans(inText text: String) -> [AllahNameSpanModel] {
            findTextAllahNameSpans(text: text).map {
                AllahNameSpanModel(startByte: $0.startByte, endByte: $0.endByte, startChar: $0.startChar, endChar: $0.endChar)
            }
        }
    }

    func testWordScreensReadTheSavedArabicSettings() throws {
        let engine = try openEngine()
        _ = try engine.updateAppSettings(
            AppSettingsPatchModel(
                mushafScript: .indoPak,
                setAllahNameHighlight: true,
                allahNameHighlightColor: .emerald,
                arabicFontScale: 1.8,
                arabicTextWeight: "bold"
            )
        )
        XCTAssertEqual(
            StudyArabicStyle(engine: engine),
            StudyArabicStyle(fontScale: 1.8, weight: .bold, renderer: .dkIndopak, divineNames: .emerald)
        )
        XCTAssertNil(StudyArabicStyle(settings: AppSettingsSnapshotModel()).divineNames)
        // A fresh install reads as the 1405 mushaf, a chosen 1421 one as itself.
        XCTAssertEqual(StudyArabicStyle(settings: AppSettingsSnapshotModel()).renderer, .dkV1)
        XCTAssertEqual(StudyArabicStyle(settings: AppSettingsSnapshotModel(updatedAtMs: 1)).renderer, .dkV2)
    }

    func testWordSizesFollowTheArabicFontSize() {
        func size(_ use: StudyArabicStyle.Use, _ scale: Float) -> CGFloat {
            StudyArabicStyle.size(use, scale: scale, base: 26)
        }
        XCTAssertEqual(size(.grid, 1.0), 26)
        XCTAssertEqual(size(.header, 1.0), 36)
        XCTAssertEqual(size(.compact, 1.0), 22)
        XCTAssertEqual(size(.grid, 1.8), 26 * CGFloat(Float(1.8)), accuracy: 0.001)
        XCTAssertEqual(size(.grid, 9), size(.grid, 1.8))
    }

    func testAllahAndRabbAreTheHighlightedWordsOfAlFatihahTwo() throws {
        let words = try openEngine().wbwForVerse(verseKey: VerseKey(surah: 1, ayah: 2), language: .en)
        let on = StudyArabicStyle(divineNames: .gold)
        XCTAssertEqual(on.divineNamePositions(in: words, source: RustAllahNames()), [2, 3])
        XCTAssertEqual(StudyArabicStyle().divineNamePositions(in: words, source: RustAllahNames()), [])
        XCTAssertEqual(on.divineNamePositions(in: words, source: nil), [])
    }

    func testAHighlightedNameTakesItsColourWholeAndNoTajweed() {
        let theme = MushafReadingThemeSpec.spec(for: .cream)
        let style = StudyArabicStyle(divineNames: .gold)
        let tajweed = LineTajweedSpanModel(ruleKey: "x", colorHex: "#FF0000", colorArgb: 0xFFFF_0000, startChar: 0, endChar: 2)
        func colours(isDivineName: Bool) -> [Color?] {
            style.attributedWord(
                "abcd",
                isDivineName: isDivineName,
                tajweedSpans: [tajweed],
                tajweedEnabled: true,
                theme: theme
            ).runs.map { $0.foregroundColor }
        }
        XCTAssertEqual(colours(isDivineName: true), [AllahNameHighlightPalette.gold.color(isDark: theme.isDark)])
        XCTAssertEqual(colours(isDivineName: false).count, 2)
    }

    // MARK: - The mushaf's own words

    func testWordByWordPositionsNameTheirMushafSlots() {
        let joined = VerseKey(surah: 2, ayah: 181)
        XCTAssertEqual(MushafWordText.slotPositions(of: 2, in: joined), [2])
        XCTAssertEqual(MushafWordText.slotPositions(of: 3, in: joined), [3, 4])
        XCTAssertEqual(MushafWordText.slotPositions(of: 4, in: joined), [5])
        XCTAssertEqual(MushafWordText.slotPositions(of: 8, in: VerseKey(surah: 13, ayah: 37)), [8, 9])
        let slots: [UInt16: String] = [3: "c", 4: "d", 5: "e"]
        XCTAssertEqual(MushafWordText.text(of: 3, in: joined, slots: slots), "c d")
        XCTAssertEqual(MushafWordText.text(of: 4, in: joined, slots: slots), "e")
        XCTAssertNil(MushafWordText.text(of: 5, in: joined, slots: slots))
        XCTAssertEqual(MushafWordText.texts(of: [word(1, "a")], source: nil), [:])
    }

    /// The word-by-word text of 2:2 writes an open tanween with U+06ED, a small meem in the mushaf faces.
    func testTheMushafFacesDrawTheMushafsText() throws {
        let engine = try openEngine()
        let source = LiveRustMushafStudyAdapter(rust: engine)
        let words = engine.wbwForVerse(verseKey: VerseKey(surah: 2, ayah: 2), language: .en)
        let texts = MushafWordText.texts(of: words, source: source)
        XCTAssertFalse(words.isEmpty)
        XCTAssertEqual(texts.count, words.count)
        XCTAssertFalse(texts.values.contains { $0.unicodeScalars.contains("\u{06ED}") })

        let joined = engine.wbwForVerse(verseKey: VerseKey(surah: 2, ayah: 181), language: .en)
        let joinedTexts = MushafWordText.texts(of: joined, source: source)
        XCTAssertEqual(joinedTexts.count, joined.count)
        XCTAssertEqual(joinedTexts[3]?.split(separator: " ").count, 2)
    }

    // MARK: - Word audio

    func testOnlyThePlayingWordHasAPhase() {
        let key = VerseKey(surah: 1, ayah: 2)
        let state = WordAudioState(verseKey: key, position: 2, phase: .playing)
        XCTAssertEqual(state.phase(verseKey: key, position: 2), .playing)
        XCTAssertEqual(state.phase(verseKey: key, position: 3), .idle)
        XCTAssertEqual(state.phase(verseKey: VerseKey(surah: 1, ayah: 3), position: 2), .idle)
        XCTAssertEqual(
            [WordAudioPhase.idle, .loading, .playing, .failed].map(\.isActive),
            [false, true, true, false]
        )
    }

    @MainActor
    func testAWordClipLoadsAndStops() throws {
        let engine = try openEngine()
        let player = WordPronunciationPlayer()
        let key = VerseKey(surah: 1, ayah: 2)
        player.playWord(verseKey: key, position: 2, url: missingClipUrl(), engine: engine)
        XCTAssertEqual(player.state.phase(verseKey: key, position: 2), .loading)
        XCTAssertEqual(player.state.phase(verseKey: key, position: 1), .idle)
        player.stop(engine: engine)
        XCTAssertEqual(player.state.phase(verseKey: key, position: 2), .idle)
    }

    @MainActor
    func testAClipThatCannotLoadIsReportedAsFailedUntilTheWordIsLeft() async throws {
        let engine = try openEngine()
        let player = WordPronunciationPlayer()
        let key = VerseKey(surah: 1, ayah: 2)
        player.playWord(verseKey: key, position: 2, url: missingClipUrl(), engine: engine)
        for _ in 0..<100 where player.state.phase == .loading {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        try XCTSkipIf(player.state.phase == .loading, "AVFoundation reported nothing on this machine")
        XCTAssertEqual(player.state.phase(verseKey: key, position: 2), .failed)
        player.leaveWord(engine: engine)
        XCTAssertEqual(player.state.phase(verseKey: key, position: 2), .idle)
    }

    private func missingClipUrl() -> String {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).mp3")
            .absoluteString
    }

    // MARK: - Switch on the Translation screen

    @MainActor
    private func switched(
        to id: String,
        from savedIds: [String],
        installed: [String],
        engine: UniFfiBayaanEngine
    ) -> [String] {
        let store = VerseStudyStore(
            initialVerseKey: VerseKey(surah: 2, ayah: 255),
            initialSelectedTranslationIds: savedIds,
            engine: engine
        )
        let list = ActiveTranslationList(savedIds: savedIds, installed: installed.map(edition))
        for step in list.stepsToActivate(id) {
            switch step {
            case .toggle(let editionId):
                store.toggleTranslationEdition(editionId)
            case .move(let from, let to):
                store.reorderTranslationEdition(fromIndex: from, toIndex: to)
            }
        }
        return store.selectedTranslationIds
    }

    @MainActor
    func testSwitchPutsTheTranslationInTheActiveOnesPlace() throws {
        let engine = try openEngine()
        func result(_ id: String, _ savedIds: [String]) -> [String] {
            switched(to: id, from: savedIds, installed: ["saheeh", "clear-quran", "c"], engine: engine)
        }
        XCTAssertEqual(result("clear-quran", ["saheeh"]), ["clear-quran"])
        XCTAssertEqual(result("c", ["saheeh", "clear-quran"]), ["c", "clear-quran"])
        XCTAssertEqual(result("c", ["saheeh", "clear-quran", "c"]), ["c", "clear-quran"])
        XCTAssertEqual(result("saheeh", ["saheeh", "c"]), ["saheeh", "c"])
    }

    /// A saved edition that is not on the device is not the active one, and stays saved.
    @MainActor
    func testSwitchKeepsASavedEditionThatIsNotOnTheDevice() throws {
        let result = switched(
            to: "clear-quran",
            from: ["ur.jalandhry", "saheeh"],
            installed: ["saheeh", "clear-quran"],
            engine: try openEngine()
        )
        XCTAssertEqual(result, ["clear-quran", "ur.jalandhry"])
    }

    // MARK: - Styled tafsir

    func testEachKindOfTafsirTextHasItsOwnStyle() {
        let kinds: [TafseerSpanKindModel] = [.text, .narrator, .hadith, .quranQuote, .reference]
        for isRTL in [true, false] {
            let styles = kinds.map { TafseerSpanStyle.of($0, isRTL: isRTL) }
            for (index, style) in styles.enumerated() {
                XCTAssertFalse(styles[(index + 1)...].contains(style), "\(kinds[index]) looks like a later kind")
            }
        }
        XCTAssertTrue(TafseerSpanStyle.of(.text, isRTL: true).usesScheherazade)
        XCTAssertFalse(TafseerSpanStyle.of(.text, isRTL: false).usesScheherazade)
        XCTAssertTrue(TafseerSpanStyle.of(.quranQuote, isRTL: false).usesScheherazade)
    }

    func testTafsirParagraphRunsKeepTheirKinds() {
        let spans = [
            TafseerInlineSpanModel(kind: .text, text: "a "),
            TafseerInlineSpanModel(kind: .quranQuote, text: "b"),
        ]
        XCTAssertEqual(TafseerParagraphRuns.of(spans), spans)
        XCTAssertEqual(TafseerParagraphRuns.of("a b"), [TafseerInlineSpanModel(kind: .text, text: "a b")])
    }

    // MARK: - Root search chips

    func testRootChipsCountWordsNotAyahs() {
        let root = QuranRootModel(id: 1, root: "r", words: 339, ayahs: 313)
        let lemmas = [
            QuranRootLemmaModel(id: 1, rootId: 1, lemma: "a", words: 170, ayahs: 160, postings: ""),
            QuranRootLemmaModel(id: 2, rootId: 1, lemma: nil, words: 3, ayahs: 2, postings: ""),
        ]
        XCTAssertEqual(RootLemmaChipText.allForms("All", root: root, lemmas: lemmas, language: .en), "All (339)")
        XCTAssertEqual(RootLemmaChipText.allForms("All", root: nil, lemmas: lemmas, language: .en), "All (173)")
        func chip(_ lemma: String?, _ words: UInt32, _ language: LanguageCode) -> String {
            RootLemmaChipText.lemma(lemma, otherForms: "Other", words: words, language: language)
        }
        XCTAssertEqual(chip("a", 170, .en), "a (170)")
        // The words without a lemma have a chip of their own.
        XCTAssertEqual(chip(nil, 3, .en), "Other (3)")
        // A form's homonym number is written in the app's digits, as its count is.
        XCTAssertEqual(chip("a2", 12, .ar), "a\u{0662} (\u{0661}\u{0662})")
    }

    // MARK: - I'rab lines of the word card

    private func entry(_ kind: IrabEntryKindModel, _ label: String) -> IrabEntryModel {
        IrabEntryModel(kind: kind, label: label, text: "")
    }

    func testOnlyAnImpliedIrabLineTakesTheAppsOwnLabel() {
        func label(_ kind: IrabEntryKindModel, _ stored: String, _ language: LanguageCode) -> String {
            IrabCardRules.label(of: entry(kind, stored), engine: nil, language: language)
        }
        XCTAssertEqual(label(.implied, "مقدَّر", .en), "Implied")
        XCTAssertEqual(label(.implied, "مقدَّر", .ar), "مقدَّر")
        XCTAssertEqual(label(.alt, "وجه آخر", .en), "وجه آخر")
        XCTAssertEqual(label(.stem, "", .en), "")
    }

    func testAParticlesMorphologyFactsAllShowAtOnce() {
        XCTAssertEqual(IrabCardRules.shownFacts([1, 2, 3], headed: false, showMore: false), [1, 2, 3])
        XCTAssertEqual(IrabCardRules.shownFacts([1, 2, 3], headed: true, showMore: false), [])
        XCTAssertEqual(IrabCardRules.shownFacts([1, 2, 3], headed: true, showMore: true), [1, 2, 3])
    }

    @MainActor
    func testAReferenceToAnotherVerseIsMarkedAsHafsInOtherRewayat() {
        func line(_ rewayah: RewayahId) -> String {
            WordStudyTextFormatter.resolveWordRefPlaceholders(
                "{{100:1:1}}",
                verseKey: VerseKey(surah: 100, ayah: 2),
                verseWords: [],
                engine: nil,
                language: .en,
                rewayah: rewayah
            )
        }
        XCTAssertEqual(line(.hafs), "\u{2068}word 1 (100:1)\u{2069}")
        XCTAssertEqual(line(.warsh), "\u{2068}word 1 (Hafs 100:1)\u{2069}")
    }

    @MainActor
    func testHomonymNumbersTakeTheArabicDigitsAndKeepTheFullStop() {
        func line(_ text: String, _ language: LanguageCode) -> String {
            WordStudyTextFormatter.resolveWordRefPlaceholders(
                text, verseKey: Self.verse100, verseWords: [word(1, "w")], engine: nil, language: language
            )
        }
        XCTAssertEqual(line("هُود2", .ar), "هُود٢")
        XCTAssertEqual(line("هُود2", .en), "هُود2")
        XCTAssertEqual(line("أ2. {{1}} ب3.", .ar), "أ٢. «w» ب٣.")
    }

    func testAWordIsNamedByItsNumber() {
        XCTAssertEqual(WordStudyTextFormatter.wordNumberLabel(position: 3, engine: nil, language: .en), "word 3")
        XCTAssertEqual(WordStudyTextFormatter.wordNumberLabel(position: 3, engine: nil, language: .ar), "الكلمة ٣")
    }

    // MARK: - Readers of the Readings section

    func testNarratorsAreNamedUnderTheirReaders() {
        func line(_ rewayat: [RewayahId]) -> String {
            ReadingNarrators.line(rewayat, engine: nil, language: .en)
        }
        XCTAssertEqual(line([.hafs, .shubah]), "Hafs, Shu'bah (Asim)")
        XCTAssertEqual(line([.warsh, .qalun, .duri]), "Warsh, Qalun (Nafi') · Al-Duri (Abu Amr)")
        XCTAssertEqual(
            ReadingNarrators.line([.bazzi, .qunbul], engine: nil, language: .ar),
            "البزي، قنبل (ابن كثير)"
        )
    }

    func testAReadingsGroupIsOneSentenceToAScreenReader() {
        func label(_ kind: WordReadingGroupKindModel, _ members: [RewayahId]) -> String {
            ReadingNarrators.groupLabel(
                WordReadingGroupModel(kind: kind, text: "w", members: members),
                current: .warsh,
                engine: nil,
                language: .en
            )
        }
        XCTAssertEqual(label(.asHafs, [.hafs]), "w, read by Hafs (Asim)")
        XCTAssertEqual(label(.differs, [.warsh]), "w, read by Warsh (Nafi'), including the current rewayah")
        XCTAssertEqual(label(.omitted, [.qalun]), "Not read by Qalun (Nafi')")
        XCTAssertEqual(
            label(.omitted, [.warsh, .qalun]),
            "Not read by Warsh, Qalun (Nafi'), including the current rewayah"
        )
    }

    // MARK: - More of a similar verses list

    @MainActor
    func testMoreOfASimilarVersesListReadsAsAPlusCount() {
        XCTAssertEqual(SimilarVersesStudyView.moreLabel(11, engine: nil, language: .en), "+11 more")
        XCTAssertEqual(SimilarVersesStudyView.moreLabel(11, engine: nil, language: .ar), "+\u{0661}\u{0661} أخرى")
    }

    // MARK: - Translations of a verse of several Hafs verses

    func testEachHafsVersesTranslationGetsItsOwnLine() {
        let keys = [VerseKey(surah: 2, ayah: 1), VerseKey(surah: 2, ayah: 2)]
        let joined = VerseTranslationAggregator.aggregate(verseKeys: keys, editionIds: ["e"]) { key, _ in
            [
                VerseTranslationModel(
                    editionId: "e",
                    editionName: "E",
                    language: "en",
                    direction: .ltr,
                    verseKey: key,
                    text: "verse \(key.ayah)"
                ),
            ]
        }
        XCTAssertEqual(joined.map(\.text), ["verse 1\nverse 2"])
    }

    // MARK: - Tafsir picker

    func testTafsirEditionsOfTheReadersLanguageComeFirstThenByName() {
        let editions = [
            (id: "160", name: "Ibn Kathir", language: "Urdu"),
            (id: "91", name: "Saadi", language: "Arabic"),
            (id: "14", name: "Ibn Kathir", language: "Arabic"),
        ]
        let ordered = TafseerEditionLabels.ordered(
            editions, language: .ar, editionLanguage: { $0.language }, name: { $0.name }
        )
        XCTAssertEqual(ordered.map(\.id), ["14", "91", "160"])
    }

    func testTwoTafsirChipsOfOneNameSayTheirLanguage() {
        let titles = TafseerEditionLabels.chipTitles([
            (id: "14", name: "Ibn Kathir", language: "Arabic"),
            (id: "160", name: "Ibn Kathir", language: "Urdu"),
            (id: "91", name: "Saadi", language: "Arabic"),
        ])
        XCTAssertEqual(titles, ["14": "Ibn Kathir · Arabic", "160": "Ibn Kathir · Urdu", "91": "Saadi"])
        XCTAssertEqual(TafseerEditionLabels.languageCode("Bengali"), "bn")
        XCTAssertEqual(TafseerEditionLabels.languageCode("Kurdish"), "ku")
    }

    func testTheOnlyTafsirThatIsShownOffersNoChoice() {
        XCTAssertFalse(TafseerEditionLabels.offersChoice(ids: ["169"], selected: "169"))
        XCTAssertFalse(TafseerEditionLabels.offersChoice(ids: [], selected: "169"))
        XCTAssertTrue(TafseerEditionLabels.offersChoice(ids: ["14", "169"], selected: "169"))
        // The chosen one is not on the device, so the only other one can still be picked.
        XCTAssertTrue(TafseerEditionLabels.offersChoice(ids: ["14"], selected: "169"))
    }

    // MARK: - Word chips and buttons

    func testAChildWiderThanTheLineIsOfferedTheLinesWidth() {
        let wrap = { (width: CGFloat) in CGSize(width: width, height: 60) }
        let wide = CGSize(width: 420, height: 20)
        XCTAssertEqual(RtlFlowLayout.fitted(wide, maxWidth: 300, measure: wrap), CGSize(width: 300, height: 60))
        XCTAssertEqual(RtlFlowLayout.fitted(wide, maxWidth: 500, measure: wrap), wide)
        XCTAssertEqual(RtlFlowLayout.fitted(wide, maxWidth: .infinity, measure: wrap), wide)
        XCTAssertEqual(RtlFlowLayout.fitted(wide, maxWidth: 0, measure: wrap), wide)
    }

    @MainActor
    func testTheRootButtonSaysThatItSearchesTheRoot() {
        XCTAssertEqual(
            WordStudyTextFormatter.searchRootLabel("م ل ك", engine: nil, language: .en),
            "Search the root م ل ك"
        )
        XCTAssertEqual(
            WordStudyTextFormatter.searchRootLabel("م ل ك", engine: nil, language: .ar),
            "ابحث بالجذر م ل ك"
        )
    }
}
