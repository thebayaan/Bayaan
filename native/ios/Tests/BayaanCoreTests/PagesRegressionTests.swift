// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class PagesRegressionTests: XCTestCase {
    // MARK: - Verse bands (selection, playback, saved marks)

    private static let hafs17 = VerseKey(surah: 1, ayah: 7)
    private static let hafs21 = VerseKey(surah: 2, ayah: 1)
    private static let hafs22 = VerseKey(surah: 2, ayah: 2)

    /// Verses of `dk_words_warsh.db` around the turn from al-Fatihah to al-Baqarah.
    private static let warsh = MushafShownVerses(rewayah: .warsh, units: [
        unit(1, 5, index: 4, words: 23...26, hafs: ["1:6"], anchor: "1:6"),
        unit(1, 6, index: 5, words: 27...30, hafs: ["1:7"], anchor: "1:7:1"),
        unit(1, 7, index: 6, words: 31...36, hafs: ["1:7"], anchor: "1:7:5"),
        unit(2, 1, index: 7, words: 37...46, hafs: ["2:1", "2:2"], anchor: "2:1"),
    ])

    private static func unit(
        _ surah: UInt16, _ ayah: UInt16, index: UInt32,
        words: ClosedRange<UInt32>, hafs: [String], anchor: String
    ) -> VerseUnitModel {
        VerseUnitModel(
            rewayah: .warsh, surah: surah, ayah: ayah, key: "\(surah):\(ayah)", index: index,
            firstWordId: words.lowerBound, lastWordId: words.upperBound, hafsKeys: hafs, anchorKey: anchor
        )
    }

    /// Word ids of al-Fatihah's end and al-Baqarah 1-2 with the Hafs verse whose slot they sit in.
    private static let pageWords: [(id: UInt32, verseKey: VerseKey)] =
        (23...26).map { ($0, VerseKey(surah: 1, ayah: 6)) }
            + (27...36).map { ($0, hafs17) }
            + (37...38).map { ($0, hafs21) }
            + (39...46).map { ($0, hafs22) }

    private func words(in band: MushafVerseBand) -> [UInt32] {
        Self.pageWords.filter { band.contains(wordId: $0.id, verseKey: $0.verseKey) }.map(\.id)
    }

    private func bookmark(_ key: String, _ rewayah: RewayahId) -> FlatBookmarkModel {
        FlatBookmarkModel(
            id: "\(rewayah):\(key)", verseKey: key, surahNumber: 0, ayahNumber: 0,
            rewayahId: rewayah, createdAtMs: 0, updatedAtMs: 0
        )
    }

    private func highlight(_ key: String, _ rewayah: RewayahId, _ color: HighlightColorKind) -> AnnotatedHighlightModel {
        AnnotatedHighlightModel(
            id: "\(rewayah):\(key)", verseKey: key, surahNumber: 0, ayahNumber: 0, color: color,
            rewayahId: rewayah, createdAtMs: 0, updatedAtMs: 0
        )
    }

    private func entry(_ reciterKey: String, hafs: [VerseKey]) -> MappedAyahTimingModel {
        MappedAyahTimingModel(
            surah: hafs[0].surah, entryAyah: 1, timestampFromMs: 0, timestampToMs: 1, durationMs: 1,
            reciterVerseKey: reciterKey, primaryHafsAyah: hafs[0].ayah, primaryHafsKey: hafs[0].keyString,
            hafsKeys: hafs.map(\.keyString), unitKeys: [], displayLabel: nil
        )
    }

    private func mapping(_ mode: TimingNumberingModeKind, _ slug: String?) -> SurahTimingMappingModel {
        SurahTimingMappingModel(
            surah: 1, mode: mode, reciterRewayahSlug: slug, reason: "",
            needsSetClass: false, hasBasmalaIntro: false, entries: []
        )
    }

    func testSelectionCoversOnlyTheSelectedPartOfASplitVerse() {
        XCTAssertEqual(words(in: Self.warsh.selected(unitKeys: ["1:6"], hafsKeys: [Self.hafs17])), Array(27...30))
        XCTAssertEqual(words(in: Self.warsh.selected(unitKeys: ["1:7"], hafsKeys: [Self.hafs17])), Array(31...36))
        XCTAssertEqual(words(in: Self.warsh.selected(unitKeys: ["1:7:5"], hafsKeys: [Self.hafs17])), Array(31...36))
        XCTAssertEqual(
            words(in: Self.warsh.selected(unitKeys: ["2:1"], hafsKeys: [Self.hafs21, Self.hafs22])), Array(37...46)
        )
        // Hafs 1:6 opened by its Hafs key is Warsh 1:5, not Warsh 1:6.
        let sixth = VerseKey(surah: 1, ayah: 6)
        XCTAssertEqual(words(in: Self.warsh.selected(unitKeys: ["1:6"], hafsKeys: [sixth])), Array(23...26))

        let hafs = MushafShownVerses(rewayah: .hafs)
        XCTAssertEqual(words(in: hafs.selected(unitKeys: ["1:7"], hafsKeys: [Self.hafs17])), Array(27...36))
    }

    func testPlaybackLightsEveryHafsVerseOfTheRecitedEntry() {
        let warshEntry = entry("2:1", hafs: [Self.hafs21, Self.hafs22])
        let hafs = MushafShownVerses(rewayah: .hafs)
        let band = hafs.playing(Self.hafs21, entry: warshEntry, mapping: mapping(.riwayah, "warsh"))
        XCTAssertEqual(band.verseKeys, [Self.hafs21, Self.hafs22])
        XCTAssertEqual(words(in: band), Array(37...46))

        XCTAssertEqual(
            hafs.playing(Self.hafs21, entry: nil, mapping: nil, sessionVerseKeys: ["2:1", "2:2"]).verseKeys,
            [Self.hafs21, Self.hafs22]
        )
        XCTAssertEqual(hafs.playing(Self.hafs22, entry: warshEntry, mapping: nil).verseKeys, [Self.hafs22])
        XCTAssertTrue(hafs.playing(nil, entry: warshEntry, mapping: nil).isEmpty)
    }

    func testTheRecitedEntryFollowsTheSession() {
        let parts = ["1:6", "1:7"].enumerated().map { offset, key in
            MappedAyahTimingModel(
                surah: 1, entryAyah: UInt16(6 + offset), timestampFromMs: 0, timestampToMs: 1, durationMs: 1,
                reciterVerseKey: key, primaryHafsAyah: 7, primaryHafsKey: "1:7",
                hafsKeys: ["1:7"], unitKeys: [], displayLabel: nil
            )
        }
        let mapping = SurahTimingMappingModel(
            surah: 1, mode: .riwayah, reciterRewayahSlug: "warsh", reason: "",
            needsSetClass: false, hasBasmalaIntro: false, entries: parts
        )
        func state(surah: UInt16, ayah: UInt16) -> MushafPlaybackSnapshotModel {
            MushafPlaybackSnapshotModel(
                active: true, paused: true, rewayatId: "", reciterName: "", currentSurah: surah,
                currentAyah: ayah, rate: 1, inBasmalaIntro: false, hasTimestamps: true
            )
        }
        let seventh = MushafShownVerses.recitedEntry(in: state(surah: 1, ayah: 7), mapping: mapping)
        XCTAssertEqual(seventh?.reciterVerseKey, "1:7")
        XCTAssertEqual(words(in: Self.warsh.playing(Self.hafs17, entry: seventh, mapping: mapping)), Array(31...36))
        XCTAssertNil(MushafShownVerses.recitedEntry(in: state(surah: 2, ayah: 7), mapping: mapping))
        XCTAssertNil(MushafShownVerses.recitedEntry(in: .idle, mapping: mapping))
    }

    func testPlaybackOnAWarshPageLightsWarshVerses() {
        let sixth = entry("1:6", hafs: [Self.hafs17])
        let own = Self.warsh.playing(Self.hafs17, entry: sixth, mapping: mapping(.riwayah, "warsh"))
        XCTAssertEqual(words(in: own), Array(27...30))

        // A reciter who counts as Hafs recites both parts, and all of Warsh 2:1 while in Hafs 2:2.
        let whole = entry("1:7", hafs: [Self.hafs17])
        XCTAssertEqual(
            words(in: Self.warsh.playing(Self.hafs17, entry: whole, mapping: mapping(.hafs, "hafs"))), Array(27...36)
        )
        XCTAssertEqual(
            words(in: Self.warsh.playing(Self.hafs17, entry: sixth, mapping: mapping(.riwayah, "qalun"))),
            Array(27...36)
        )
        let second = entry("2:2", hafs: [Self.hafs22])
        XCTAssertEqual(
            words(in: Self.warsh.playing(Self.hafs22, entry: second, mapping: mapping(.hafs, "hafs"))), Array(37...46)
        )
    }

    func testBookmarksMarkTheVersesTheRowNames() {
        XCTAssertEqual(words(in: Self.warsh.bookmarked([bookmark("1:7:1", .warsh)])), Array(27...30))
        XCTAssertEqual(words(in: Self.warsh.bookmarked([bookmark("1:7:5", .warsh)])), Array(31...36))
        XCTAssertEqual(words(in: Self.warsh.bookmarked([bookmark("2:1", .warsh)])), Array(37...46))
        XCTAssertEqual(words(in: Self.warsh.bookmarked([bookmark("1:7", .hafs)])), Array(27...36))
        // Another rewayah's row marks from its word on.
        XCTAssertEqual(words(in: Self.warsh.bookmarked([bookmark("1:7:1", .duri)])), Array(27...36))
        XCTAssertEqual(words(in: Self.warsh.bookmarked([bookmark("1:7:5", .duri)])), Array(31...36))
        // Warsh does not number the basmala of al-Fatihah.
        XCTAssertTrue(Self.warsh.bookmarked([bookmark("1:1", .hafs)]).isEmpty)

        let hafs = MushafShownVerses(rewayah: .hafs)
        XCTAssertTrue(hafs.bookmarked([bookmark("1:7:1", .warsh)]).isEmpty)
        XCTAssertEqual(words(in: hafs.bookmarked([bookmark("2:1", .warsh)])), [37, 38])
    }

    func testTheRowOfTheVerseItselfDecidesItsColour() {
        let highlighted = Self.warsh.highlighted([
            highlight("1:7", .hafs, .green),
            highlight("1:7:5", .warsh, .blue),
            highlight("1:7:1", .duri, .purple),
        ])
        XCTAssertEqual(Set(highlighted.keys), ["green", "blue"])
        XCTAssertEqual(highlighted["green"].map(words), Array(27...30))
        XCTAssertEqual(highlighted["blue"].map(words), Array(31...36))

        let bands = MushafVerseBands(highlighted: highlighted)
        XCTAssertEqual(bands.highlightColor(wordId: 30, verseKey: Self.hafs17), "green")
        XCTAssertEqual(bands.highlightColor(wordId: 31, verseKey: Self.hafs17), "blue")
        XCTAssertNil(bands.highlightColor(wordId: 37, verseKey: Self.hafs21))
        XCTAssertEqual(bands.highlightColor(unitKey: "1:7", verseKey: Self.hafs17), "blue")
    }

    func testPagesWithoutUnitsShowNoBands() {
        let unread = MushafShownVerses(rewayah: .warsh)
        XCTAssertTrue(unread.selected(unitKeys: ["1:6"], hafsKeys: [Self.hafs17]).isEmpty)
        XCTAssertTrue(unread.bookmarked([bookmark("1:7", .hafs)]).isEmpty)
    }

    /// The word ids of the verses are those the page draws, in the bundled data of every rewayah.
    func testEveryNumberedWordOfAPageBelongsToOneVerse() throws {
        let dataDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_pages_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempDir) }
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)

        for rewayah in RewayahId.allCases where rewayah != .hafs {
            let page = try engine.loadPage(script: .madani1421, rewayah: rewayah, pageNumber: 2)
            let units = try engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: 2)
            let all = MushafVerseBand(units: units)
            for word in page.lines.flatMap(\.words) {
                XCTAssertTrue(all.contains(wordId: word.id, verseKey: word.verseKey), "\(rewayah) \(word.id)")
            }
        }

        let units = try ([1, 2] as [UInt16]).flatMap { try engine.rewayahVerseUnitsForSurah(rewayah: .warsh, surah: $0) }
        let warsh = MushafShownVerses(rewayah: .warsh, units: units)
        XCTAssertEqual(words(in: warsh.selected(unitKeys: ["1:6"], hafsKeys: [Self.hafs17])), Array(27...30))
        XCTAssertEqual(words(in: warsh.bookmarked([bookmark("1:7:5", .warsh)])), Array(31...36))
        XCTAssertEqual(words(in: warsh.bookmarked([bookmark("2:2", .hafs)])), Array(37...46))
    }
}
