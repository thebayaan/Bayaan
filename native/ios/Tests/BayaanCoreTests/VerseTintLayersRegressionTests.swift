// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import XCTest

/// A verse has one tint, the highest of its layers (`verseHighlightLayers.ts`), instead of a stack of them.
final class VerseTintLayersRegressionTests: XCTestCase {
    private static let hafs17 = VerseKey(surah: 1, ayah: 7)

    func testEachLayerReplacesTheOnesBelow() {
        func top(selected: Bool = false, playing: Bool = false, highlight: String? = nil) -> MushafVerseTint? {
            MushafVerseTint.top(
                selected: selected, playing: playing, highlight: highlight, bookmarked: true, zebra: true
            )
        }
        XCTAssertEqual(top(selected: true, playing: true, highlight: "yellow"), .selected)
        XCTAssertEqual(top(playing: true, highlight: "yellow"), .playing)
        XCTAssertEqual(top(highlight: "yellow"), .highlight("yellow"))
        XCTAssertEqual(top(), .bookmark)
        XCTAssertEqual(MushafVerseTint.top(selected: false, playing: false, highlight: nil, zebra: true), .zebra)
        XCTAssertNil(MushafVerseTint.top(selected: false, playing: false, highlight: nil))
    }

    func testAFlashedVerseShowsTheSelectionTint() {
        let bands = MushafVerseBands(
            activePlayingVerse: Self.hafs17, selectedVerse: nil, selectedVerseKeys: [],
            highlightsByVerse: [:], bookmarkedVerses: [Self.hafs17]
        )
        XCTAssertEqual(bands.tint(wordId: 1, verseKey: Self.hafs17, flashed: false, zebra: true), .playing)
        XCTAssertEqual(bands.tint(wordId: 1, verseKey: Self.hafs17, flashed: true, zebra: true), .selected)
    }

    /// Hafs 1:7 is Warsh 1:6 and 1:7, so its words can take different tints.
    func testTheTopLayerIsDecidedPerWordOfADividedHafsVerse() {
        let first = MushafVerseBand(units: [Self.unit(6, index: 5, words: 27...30, anchor: "1:7:1")])
        let second = MushafVerseBand(units: [Self.unit(7, index: 6, words: 31...36, anchor: "1:7:5")])
        let bands = MushafVerseBands(playing: second, bookmarked: first, highlighted: ["yellow": second])

        func tint(_ wordId: UInt32) -> MushafVerseTint? {
            bands.tint(wordId: wordId, verseKey: Self.hafs17, flashed: false, zebra: true)
        }
        XCTAssertEqual(tint(28), .bookmark)
        XCTAssertEqual(tint(32), .playing)
    }

    func testOnlyTheSameTintMergesIntoOneBand() {
        let tints: [MushafVerseTint] = [
            .selected, .playing, .highlight("yellow"), .highlight("green"), .bookmark, .zebra,
        ]
        XCTAssertEqual(Set(tints.map(\.mergeKey)).count, tints.count)
        XCTAssertEqual(MushafVerseTint.highlight("#FFAA00").mergeKey, MushafVerseTint.highlight("#ffaa00").mergeKey)
    }

    private static func unit(
        _ ayah: UInt16, index: UInt32, words: ClosedRange<UInt32>, anchor: String
    ) -> VerseUnitModel {
        VerseUnitModel(
            rewayah: .warsh, surah: 1, ayah: ayah, key: "1:\(ayah)", index: index,
            firstWordId: words.lowerBound, lastWordId: words.upperBound, hafsKeys: ["1:7"], anchorKey: anchor
        )
    }
}
