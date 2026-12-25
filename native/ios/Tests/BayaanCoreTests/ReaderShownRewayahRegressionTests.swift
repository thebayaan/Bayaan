// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

/// The reader in a rewayah other than Hafs: its verses, marks and translations.
final class ReaderShownRewayahRegressionTests: ReaderStoreTestCase {
    // MARK: - A rewayah picked in the reader is said

    @MainActor
    func testAPickedRewayahIsSaid() throws {
        let store = try makeReader().store
        store.chooseRewayah(.hafs)
        XCTAssertNil(store.activeToast)
        store.chooseRewayah(.warsh)
        XCTAssertEqual(store.rewayah, .warsh)
        XCTAssertEqual(store.activeToast?.message, store.localizedShortRewayahLabel(.warsh))
    }

    @MainActor
    func testAPickedRewayahIsSaidAfterAFontChangeToo() throws {
        let store = try makeReader().store
        store.setRenderer(.dkIndopak)
        store.chooseRewayah(.warsh)
        XCTAssertEqual(store.renderer, .dkV2)
        XCTAssertEqual(store.activeToast?.title, "Now reading")
        XCTAssertEqual(store.activeToast?.message, store.localizedShortRewayahLabel(.warsh))
    }

    // MARK: - A saved rewayah that does not load

    @MainActor
    func testAFallbackKeepsTheSavedRewayah() throws {
        let reader = try makeReader()
        _ = try reader.engine.updateAppSettings(AppSettingsPatchModel(rewayah: .warsh))
        let store = MushafReaderStore(
            engine: reader.engine,
            player: reader.player,
            initialRewayah: .warsh,
            deferInitialLoad: true
        )
        XCTAssertEqual(reader.player.displayedMushafRewayah, .warsh)
        store.recordRewayahStartupFallback(from: .warsh)
        XCTAssertEqual(store.rewayah, .hafs)
        XCTAssertEqual(reader.player.displayedMushafRewayah, .hafs)
        XCTAssertEqual(store.rewayahFallbackFrom, .warsh)
        XCTAssertEqual(try reader.engine.getAppSettings().rewayah, .warsh)
        store.clearRewayahFallback()
        XCTAssertNil(store.rewayahFallbackFrom)
        XCTAssertEqual(try reader.engine.getAppSettings().rewayah, .hafs)
    }

    // MARK: - Verses of the shown rewayah

    @MainActor
    func testAHafsKeyIsNotTakenForAWarshVerse() throws {
        let (store, _) = try makeDataStore(rewayah: .warsh)
        // Warsh divides Hafs 1:7 into its 1:6 and 1:7.
        store.openVerseActionsHub(verseKey: Key(surah: 1, ayah: 7))
        XCTAssertEqual(store.selectedHit?.unitKeys, ["1:6", "1:7"])
        XCTAssertEqual(store.selectedHit?.rangeLabel, "1:6-7")
        store.openWordStudyFromReadingList(verseKey: Key(surah: 1, ayah: 7), wordPosition: 1)
        XCTAssertEqual(store.selectedHit?.unitKeys, ["1:6"])
        store.openWordStudyFromReadingList(verseKey: Key(surah: 1, ayah: 7), wordPosition: 6)
        XCTAssertEqual(store.selectedHit?.unitKeys, ["1:7"])

        store.selectedHit = SelectedVerseHit(verseKey: Key(surah: 1, ayah: 7))
        XCTAssertEqual(store.activeSelectionPayload?.unitKeys, [], "Not Warsh 1:7")
    }

    @MainActor
    func testSavedMarksFollowTheVersesOfTheShownRewayah() async throws {
        let (store, engine) = try makeDataStore(rewayah: .warsh)
        _ = try engine.addFlatBookmark(FlatBookmarkModel(
            id: "warsh-1-7",
            verseKey: "1:7:5",
            surahNumber: 1,
            ayahNumber: 7,
            rewayahId: .warsh,
            createdAtMs: 1,
            updatedAtMs: 1
        ))
        store.onPageSettled(1)
        await store.awaitPendingLoads()
        let words = try XCTUnwrap(store.loadedPages[1]).lines.flatMap(\.words)
        let marked = words.filter { store.verseBands.bookmarked.contains(wordId: $0.id, verseKey: $0.verseKey) }
        XCTAssertEqual(Set(marked.map(\.verseKey)), [Key(surah: 1, ayah: 7)])
        let verseSeven = words.filter { $0.verseKey == Key(surah: 1, ayah: 7) }
        XCTAssertLessThan(marked.count, verseSeven.count, "Warsh 1:6 holds the first words of Hafs 1:7")

        store.setRewayah(.hafs)
        await store.awaitPendingLoads()
        XCTAssertTrue(store.verseBands.bookmarked.isEmpty, "Hafs has no verse for a part of 1:7")
        XCTAssertFalse(store.bookmarkedVerses.contains(Key(surah: 1, ayah: 7)))
    }

    @MainActor
    func testHighlightsFollowTheVersesOfTheShownRewayah() async throws {
        let (store, engine) = try makeDataStore(rewayah: .warsh)
        // Warsh divides Hafs 1:7 into its 1:6 and 1:7, which starts at the fifth word.
        for (anchor, color, savedIn) in [
            ("1:7", HighlightColorKind.yellow, BayaanCoreModels.RewayahId.hafs),
            ("1:7:5", HighlightColorKind.green, BayaanCoreModels.RewayahId.warsh),
        ] {
            _ = try engine.upsertAnnotatedHighlight(AnnotatedHighlightModel(
                id: anchor,
                verseKey: anchor,
                surahNumber: 1,
                ayahNumber: 7,
                color: color,
                rewayahId: savedIn,
                createdAtMs: 1,
                updatedAtMs: 1
            ))
        }
        store.onPageSettled(1)
        await store.awaitPendingLoads()
        let seven = [Key(surah: 1, ayah: 7)]
        XCTAssertEqual(store.verseBands.highlighted["yellow"]?.unitKeys, ["1:6"])
        XCTAssertEqual(store.verseBands.highlighted["green"]?.unitKeys, ["1:7"], "The shown rewayah's row wins")

        store.setRewayah(.hafs)
        await store.awaitPendingLoads()
        XCTAssertEqual(store.verseBands.highlighted["yellow"]?.verseKeys, Set(seven))
        XCTAssertNil(store.verseBands.highlighted["green"])
    }

    @MainActor
    func testATypedVerseNamesTheShownRewayahsOwnVerse() throws {
        let (_, engine) = try makeDataStore(rewayah: .warsh)
        func verse(_ query: String, _ rewayah: BayaanCoreModels.RewayahId) -> (key: Key, label: String)? {
            let results = QuickJumpParser.parse(rawQuery: query, rewayah: rewayah, engine: engine)
            for case let .verse(key, name, primary, _) in results {
                return (key, String(primary.dropFirst(name.count)))
            }
            return nil
        }
        // Warsh has 285 verses in al-Baqarah; its last is Hafs 2:286.
        for query in ["2:285", "2-285", "٢:٢٨٥"] {
            XCTAssertEqual(verse(query, .warsh)?.key, Key(surah: 2, ayah: 286), query)
            XCTAssertEqual(verse(query, .warsh)?.label, " 2:285", query)
        }
        XCTAssertNil(verse("2:286", .warsh), "Never the Hafs verse under the rewayah's number")
        XCTAssertNil(verse("2-286", .warsh))
        XCTAssertEqual(verse("2-286", .hafs)?.key, Key(surah: 2, ayah: 286))
        // A nickname is a Hafs verse, shown under the number Warsh gives it.
        XCTAssertEqual(verse("kursi", .warsh)?.key, Key(surah: 2, ayah: 255))
        XCTAssertEqual(verse("kursi", .warsh)?.label, " 2:253")
    }

    // MARK: - C095: a Hafs translation shared by several verses

    func testADividedVerseIsTranslatedOnceAndNotedUnderEachPart() {
        func unit(_ ayah: UInt16, holding hafs: [String]) -> VerseUnitModel {
            VerseUnitModel(
                rewayah: .duri,
                surah: 1,
                ayah: ayah,
                key: "1:\(ayah)",
                index: UInt32(ayah),
                firstWordId: 1,
                lastWordId: 1,
                hafsKeys: hafs,
                anchorKey: "1:\(ayah)"
            )
        }
        let units = [unit(1, holding: ["1:2"]), unit(6, holding: ["1:7"]), unit(7, holding: ["1:7"])]
        let seven = Key(surah: 1, ayah: 7)
        let shared = SharedHafsVerse(hafsKey: seven, unitKeys: ["1:6", "1:7"])

        let first = RowTranslationParts(unitKey: "1:6", hafsKeys: [seven], units: units)
        XCTAssertEqual(first.ownedKeys, [seven])
        XCTAssertEqual(first.sharedVerses, [shared])
        let second = RowTranslationParts(unitKey: "1:7", hafsKeys: [seven], units: units)
        XCTAssertEqual(second.ownedKeys, [])
        XCTAssertEqual(second.sharedVerses, [shared])

        // The unnumbered basmala translates the Hafs verse that no verse holds.
        let basmala = RowTranslationParts(unitKey: nil, hafsKeys: [Key(surah: 1, ayah: 1)], units: units)
        XCTAssertEqual(basmala.ownedKeys, [Key(surah: 1, ayah: 1)])
        XCTAssertEqual(basmala.sharedVerses, [])
        // Hafs rows, and verses that could not be read, keep their translations.
        let unread = RowTranslationParts(unitKey: "1:7", hafsKeys: [seven], units: [])
        XCTAssertEqual(unread.ownedKeys, [seven])
        XCTAssertEqual(unread.sharedVerses, [])

        XCTAssertEqual(SharedHafsVerse.list(["22:19", "22:20", "22:21"], language: .en), "22:19, 22:20 and 22:21")
    }

    @MainActor
    func testTheWarshFatihaSharesHafsVerseSeven() throws {
        let (store, engine) = try makeDataStore(rewayah: .warsh)
        let units = try engine.rewayahVerseUnitsForSurah(rewayah: .warsh, surah: 1)
        let sixth = try XCTUnwrap(units.first { $0.key == "1:6" })
        let parts = RowTranslationParts(
            unitKey: sixth.key,
            hafsKeys: sixth.hafsKeys.compactMap { try? Key.parse($0) },
            units: units
        )
        XCTAssertEqual(parts.ownedKeys, [Key(surah: 1, ayah: 7)])
        XCTAssertEqual(
            parts.sharedVerses.map { store.sharedTranslationNote($0) },
            ["Translation of all of Hafs 1:7, which Warsh divides between verses 1:6 and 1:7."]
        )
    }
}
