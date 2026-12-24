// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class ParityCollectionTests: XCTestCase {
    // MARK: - Saved verses in their own rewayah

    private func unit(_ surah: UInt16, _ ayah: UInt16, _ hafsKeys: [String], _ anchor: String, _ text: String) throws -> SavedVerseUnit {
        try SavedVerseUnit(
            surah: surah,
            ayah: ayah,
            hafsKeys: hafsKeys,
            hafsAnchor: XCTUnwrap(SavedVerseAnchor(key: anchor)),
            text: text
        )
    }

    private func ref(_ key: String, _ keys: [String] = [], _ rewayah: RewayahId = .warsh) throws -> SavedVerseRef {
        let anchor = try XCTUnwrap(SavedVerseAnchor(key: key))
        return SavedVerseRef(
            surahNumber: anchor.surah,
            ayahNumber: anchor.ayah,
            verseKey: key,
            verseKeys: keys,
            rewayahId: rewayah
        )
    }

    /// The Warsh verses around the split Hafs 1:7 and 2:255 and the merged Hafs 2:1-2.
    private func warshUnits() throws -> [UInt16: [SavedVerseUnit]] {
        try [
            1: [
                unit(1, 5, ["1:6"], "1:6", "five"),
                unit(1, 6, ["1:7"], "1:7:1", "six"),
                unit(1, 7, ["1:7"], "1:7:5", "seven"),
            ],
            2: [
                unit(2, 1, ["2:1", "2:2"], "2:1", "one"),
                unit(2, 2, ["2:3"], "2:3", "two"),
                unit(2, 253, ["2:255"], "2:255:1", "qayyum"),
                unit(2, 254, ["2:255"], "2:255:8", "kursi"),
                unit(2, 255, ["2:256"], "2:256", "rushd"),
                unit(2, 256, ["2:257"], "2:257", "wali"),
            ],
            3: [unit(3, 1, ["3:1", "3:2"], "3:1", "imran")],
        ]
    }

    func testSavedVerseDescriptionUsesTheRewayahNumberingAndText() throws {
        let units = try warshUnits()
        func describe(_ key: String, _ keys: [String] = []) throws -> SavedVerseRowDescription {
            try .describe(ref(key, keys)) { units[$0] }
        }

        XCTAssertEqual(try describe("2:256"), .units(label: "2:255", firstAyah: 255, text: "rushd \u{06DD}٢٥٥"))
        XCTAssertEqual(try describe("1:7:1"), .units(label: "1:6", firstAyah: 6, text: "six \u{06DD}٦"))
        XCTAssertEqual(try describe("1:7:5"), .units(label: "1:7", firstAyah: 7, text: "seven \u{06DD}٧"))
        // A word inside a verse names the verse holding it.
        XCTAssertEqual(try describe("1:7:3"), try describe("1:7:1"))
        XCTAssertEqual(try describe("2:2:4"), try describe("2:1"))
        // A bare key names every part of a split verse, and the one verse holding a merged one.
        XCTAssertEqual(
            try describe("1:7"),
            .units(label: "1:6-7", firstAyah: 6, text: "six \u{06DD}٦ seven \u{06DD}٧")
        )
        XCTAssertEqual(try describe("2:2"), .units(label: "2:1", firstAyah: 1, text: "one \u{06DD}١"))
        // Notes on several verses, out of order, repeated, and across surahs.
        XCTAssertEqual(
            try describe("2:256", ["2:257", "2:256", "2:256"]),
            .units(label: "2:255-256", firstAyah: 255, text: "rushd \u{06DD}٢٥٥ wali \u{06DD}٢٥٦")
        )
        guard case let .units(label, _, _) = try describe("2:256", ["2:256", "3:1"]) else {
            return XCTFail("Expected the verses of both surahs")
        }
        XCTAssertEqual(label, "2:255 - 3:1")
    }

    func testSavedVerseDescriptionFallsBackToAMarkedHafsReference() throws {
        let units = try warshUnits()
        XCTAssertEqual(
            try SavedVerseRowDescription.describe(ref("1:1")) { units[$0] },
            .unnumbered(hafsReference: "1:1", hafsKeys: [VerseKey(surah: 1, ayah: 1)])
        )
        XCTAssertEqual(
            try SavedVerseRowDescription.describe(ref("1:7:5", ["1:7:1", "1:7:5"])) { _ in [] },
            .unnumbered(hafsReference: "1:7", hafsKeys: [VerseKey(surah: 1, ayah: 7)])
        )
        XCTAssertEqual(try SavedVerseRowDescription.describe(ref("1:7")) { _ in nil }, .loading)
        XCTAssertEqual(try SavedVerseRowDescription.describe(ref("1:7", [], .hafs)) { _ in nil }, .hafs)

        for malformed in ["", "2", "2:x", "0:1", "115:1", "2:0", "2:5:0", "2:5:1:1"] {
            XCTAssertNil(SavedVerseAnchor(key: malformed), malformed)
        }
    }

    func testSavedVerseUnitSkipsTheUnnumberedBasmalaAndNeverDoublesTheMarker() throws {
        func row(ayah: UInt16?, basmala: Bool, anchor: String?) -> PlayerRewayahVerseModel {
            PlayerRewayahVerseModel(
                verseKey: VerseKey(surah: 1, ayah: 2),
                rowKey: "row",
                unitKey: ayah.map { "1:\($0)" },
                displayLabel: nil,
                rewayahAyah: ayah,
                isUnnumberedBasmala: basmala,
                hafsKeys: ["1:2"],
                hafsAnchor: anchor,
                arabicText: "text",
                words: []
            )
        }
        XCTAssertNil(SavedVerseUnit(row(ayah: nil, basmala: true, anchor: nil)))
        XCTAssertEqual(SavedVerseUnit(row(ayah: 1, basmala: false, anchor: "1:2"))?.textWithMarker, "text \u{06DD}١")
        XCTAssertEqual(try unit(1, 1, ["1:2"], "1:2", "text \u{06DD}١").textWithMarker, "text \u{06DD}١")
    }

    func testSavedVerseOpenRequestCarriesTheSavedRewayahAndAnchor() throws {
        let warsh = try SavedVerseOpenRequest(ref("1:7:5"))
        XCTAssertEqual(warsh.verseKey, VerseKey(surah: 1, ayah: 7))
        XCTAssertEqual(warsh.anchor, "1:7:5")
        XCTAssertEqual(warsh.rewayahId, .warsh)

        let hafs = try SavedVerseOpenRequest(ref("2:255", [], .hafs))
        XCTAssertNil(hafs.anchor)
        XCTAssertEqual(hafs.rewayahId, .hafs)
    }

    func testSavedHafsNoteNamesEveryVerseOfItsRange() throws {
        let keys = (1 ... 6).map { "2:\($0)" }
        XCTAssertEqual(
            try ref("2:1", keys, .hafs).hafsVerseKeys,
            (1 ... 6).map { VerseKey(surah: 2, ayah: $0) }
        )
        XCTAssertEqual(try ref("2:255", ["2:255"], .hafs).hafsVerseKeys, [VerseKey(surah: 2, ayah: 255)])
    }

    @MainActor
    func testSavedVerseStoreReadsBundledWarshVersesAndHafsMarkers() async throws {
        let iosDir = URL(fileURLWithPath: "\(#filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let dataDir = iosDir.appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_parity_collection_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)

        let store = SavedVerseStore()
        let rushd = try ref("2:256")
        let sixth = try ref("1:7:1")
        let seventh = try ref("1:7:5")
        XCTAssertEqual(store.description(of: rushd), .loading)
        XCTAssertNil(store.previewText(for: rushd, description: .loading, engine: engine))

        await store.load(SavedVerseStore.neededSurahs(for: [rushd, sixth, seventh]), engine: engine)

        func label(_ ref: SavedVerseRef, _ language: LanguageCode = .en) -> String? {
            store.description(of: ref).label(hafsLabel: "", engine: engine, language: language)
        }
        XCTAssertEqual(label(rushd), "2:255")
        XCTAssertEqual(label(rushd, .ar), "٢:٢٥٥")
        XCTAssertEqual(
            store.description(of: rushd).subtitle(hafsAyah: 256, engine: engine, language: .en),
            "Ayah 255"
        )
        // Warsh ends a verse inside Hafs 2:255.
        XCTAssertEqual(try label(ref("2:255")), "2:253-254")
        XCTAssertEqual(label(sixth), "1:6")
        XCTAssertEqual(label(seventh), "1:7")
        XCTAssertEqual(try label(ref("1:1")), "Hafs 1:1")

        let sixthText = try XCTUnwrap(
            store.previewText(for: sixth, description: store.description(of: sixth), engine: engine)
        )
        let seventhText = try XCTUnwrap(
            store.previewText(for: seventh, description: store.description(of: seventh), engine: engine)
        )
        XCTAssertTrue(sixthText.hasSuffix("\u{06DD}٦"), sixthText)
        XCTAssertTrue(seventhText.hasSuffix("\u{06DD}٧"), seventhText)
        XCTAssertFalse(seventhText.contains(sixthText))

        let hafsNote = try ref("2:255", (255 ... 260).map { "2:\($0)" }, .hafs)
        let hafsText = try XCTUnwrap(store.previewText(for: hafsNote, description: .hafs, engine: engine))
        XCTAssertEqual(hafsText.unicodeScalars.filter { $0 == "\u{06DD}" }.count, 6)
    }

    @MainActor
    func testRemovingOnePartOfASplitVerseKeepsTheOtherBookmark() throws {
        let dataDir = URL(fileURLWithPath: "\(#filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_parity_collection_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        for anchor in ["1:7:1", "1:7:5"] {
            store.addFlatBookmark(anchor: anchor, surahNumber: 1, ayahNumber: 7, rewayahId: .warsh)
        }
        XCTAssertEqual(Set(store.flatBookmarks.map(\.verseKey)), ["1:7:1", "1:7:5"])

        store.removeFlatBookmark(anchor: "1:7:1", fallbackVerseKey: VerseKey(surah: 1, ayah: 7))
        XCTAssertEqual(store.flatBookmarks.map(\.verseKey), ["1:7:5"])
        XCTAssertEqual(store.flatBookmarks.map(\.rewayahId), [.warsh])
    }

    // MARK: - Learn About Surah article

    func testSurahEssayKeepsInlineStylesAndDecodesEntities() {
        let blocks = SurahEssayParser.parse(
            "<h2>Name</h2><p><em>a</em> <strong>b</strong> <a href=\"/2/1\" target=\"_blank\">1-2</a></p>\n<p>Allah'&gt; peace &amp;lt;</p>"
        )
        XCTAssertEqual(blocks.map(\.text), ["Name", "a b 1-2", "Allah'> peace &lt;"])
        XCTAssertEqual(blocks.map(\.isHeading), [true, false, false])
        XCTAssertEqual(
            blocks[1].spans,
            [
                SurahEssaySpan(text: "a", isItalic: true),
                SurahEssaySpan(text: " "),
                SurahEssaySpan(text: "b", isBold: true),
                SurahEssaySpan(text: " "),
                SurahEssaySpan(text: "1-2", isLink: true),
            ]
        )
    }

    func testSurahEssayNumbersOrderedListsOnly() {
        let blocks = SurahEssayParser.parse(
            "<ol><li>one</li><li><p>two</p><p>more</p><ol><li>inner</li></ol></li><li class=\"x\">three</li></ol>"
                + "<ul><li>dot</li></ul><p>end</p><ol><li>again</li></ol>"
        )
        XCTAssertEqual(blocks.map(\.text), ["one", "two", "more", "inner", "three", "dot", "end", "again"])
        XCTAssertEqual(blocks.map(\.marker), ["1.", "2.", nil, "1.", "3.", "•", nil, "1."])
        XCTAssertEqual(blocks.map(\.listDepth), [1, 1, 1, 2, 1, 1, 0, 1])
    }

    func testSurahInfoTitleAndSummaryUseTheAppLanguage() {
        let baqarah = BayaanCoreModels.SurahMeta(
            id: 2,
            name: "Al-Baqarah",
            nameArabic: "البقرة",
            translatedNameEnglish: "The Cow",
            revelationPlace: .madinah,
            versesCount: 286,
            startPage: 2,
            endPage: 49,
            juzStart: 1
        )
        XCTAssertEqual(CollectionSurahInfoSheetView.title(for: baqarah, language: .en), "About Al-Baqarah")
        XCTAssertEqual(CollectionSurahInfoSheetView.title(for: baqarah, language: .ar), "عن سورة البقرة")
        XCTAssertTrue(SurahInfoArticleView.summary(of: baqarah, language: .ar).contains("٢٨٦"))
        XCTAssertTrue(SurahInfoArticleView.summary(of: baqarah, language: .en).contains("286 verses."))
    }

    // MARK: - Track rows

    func testTrackRowTitleLocalizesOnlyTheNumber() {
        XCTAssertEqual(CollectionTrackRow.titleText(surahId: 18, surahName: "Al-Kahf", language: .en), "18. Al-Kahf")
        XCTAssertEqual(CollectionTrackRow.titleText(surahId: 18, surahName: "الكهف", language: .ar), "١٨. الكهف")
        XCTAssertEqual(CollectionTrackRow.titleText(surahId: 0, surahName: "My recording", language: .en), "My recording")
    }

    func testCollectionBarTitleFadesInAfterTheLargeTitle() {
        XCTAssertEqual(CollectionScrollTitleState.opacity(scrollOffset: -60), 0)
        XCTAssertEqual(CollectionScrollTitleState.opacity(scrollOffset: 80), 0)
        XCTAssertEqual(CollectionScrollTitleState.opacity(scrollOffset: 100), 0.5, accuracy: 0.001)
        XCTAssertEqual(CollectionScrollTitleState.opacity(scrollOffset: 120), 1)
        XCTAssertEqual(CollectionScrollTitleState.opacity(scrollOffset: 900), 1)
    }

    func testNoteEditorCountsANoteAsSavedOnlyWhenItWasWritten() throws {
        let dataDir = URL(fileURLWithPath: "\(#filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_parity_collection_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        try engine.addMultiVerseNote(MultiVerseNoteModel(
            id: "note_parity_edit",
            verseKey: "2:255",
            surahNumber: 2,
            ayahNumber: 255,
            content: "Before",
            verseKeys: ["2:255"],
            tags: [],
            rewayahId: .hafs,
            createdAtMs: 1_000,
            updatedAtMs: 1_000
        ))
        XCTAssertFalse(VerseNoteEditorSheet.isSaved("After", noteId: "note_parity_edit", engine: engine))
        XCTAssertTrue(try engine.updateNoteContent(id: "note_parity_edit", content: "After", updatedAtMs: 2_000))
        XCTAssertTrue(VerseNoteEditorSheet.isSaved("After", noteId: "note_parity_edit", engine: engine))
        XCTAssertFalse(VerseNoteEditorSheet.isSaved("After", noteId: "missing", engine: engine))
    }

    func testTrackRowAccessibilityTextNamesRecitationAndPlayback() {
        func text(_ surahId: UInt16, _ name: String, _ rewayah: String?, _ isPlaying: Bool, _ language: LanguageCode) -> String {
            CollectionTrackRow.accessibilityText(
                surahId: surahId,
                surahName: name,
                reciterName: "Reciter",
                rewayatLabel: rewayah,
                isPlaying: isPlaying,
                language: language
            )
        }
        XCTAssertEqual(
            text(18, "Al-Kahf", "Hafs • Murattal", true, .en),
            "Surah Al-Kahf, Reciter, Hafs • Murattal, currently playing"
        )
        XCTAssertEqual(text(18, "Al-Kahf", nil, false, .en), "Surah Al-Kahf, Reciter")
        XCTAssertEqual(text(18, "الكهف", nil, true, .ar), "سورة الكهف، Reciter، قيد التشغيل")
        XCTAssertEqual(text(0, "My recording", nil, false, .en), "My recording, Reciter")
    }

    func testTrackRowInsetFollowsTheWindowWidth() {
        func inset(_ isTablet: Bool, _ isRegular: Bool, _ width: CGFloat?) -> CGFloat {
            CollectionTrackRow.tabletInset(isTablet: isTablet, isRegularWidth: isRegular, windowWidth: width)
        }
        XCTAssertEqual(inset(false, true, 932), 0)
        XCTAssertEqual(inset(true, true, 834), 24)
        XCTAssertEqual(inset(true, true, 1194), 32)
        XCTAssertEqual(inset(true, true, 500), 0)
        XCTAssertEqual(inset(true, true, nil), 24)
        XCTAssertEqual(inset(true, false, nil), 0)
    }

    func testReciterPortraitKeyChangesWithTheReciter() {
        func key(_ id: String, _ name: String) -> String {
            CollectionReciterImageView.portraitKey(reciterId: id, slug: nil, name: name, pixelSize: 150)
        }
        XCTAssertEqual(key("a", "A"), key("a", "A"))
        XCTAssertNotEqual(key("a", "A"), key("b", "B"))
    }
}
