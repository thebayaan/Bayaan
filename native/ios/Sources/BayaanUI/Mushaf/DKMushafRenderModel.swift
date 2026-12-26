import BayaanCoreModels
import CoreGraphics
import Foundation
import SwiftUI

/// Pure CoreGraphics / CoreText Digital Khatt Mushaf page renderer driven directly by
/// Rust `bayaan-mushaf` HarfBuzz (`rustybuzz`) positioned glyphs (`ShapedPageModel`).
///
/// Mirrors `origin/develop` `SkiaPage.tsx` + `SkiaSurahHeader.tsx` + `recitationTap.ts` +
/// `verseUnitDragSelect.ts` 1:1:
/// - **ZERO UniFFI calls inside `draw(_:)`** — all glyphs, Tajweed spans, Rewayah diffs, Silah,
///   and Allah/Rabb spans are pre-computed off-main by Rust and passed in `DKMushafRenderModel`.
/// - Supports `dk_v1` (`DigitalKhattQuranicV1.otf`), `dk_v2` (`DigitalKhattFont.otf`),
///   `dk_indopak` (`DigitalKhattIndoPak.otf`, strictly Hafs-only gated), and non-Hafs `qcf_v2` DK fallback.
/// - Exact highlight layering: Rewayah diff tint (`#FF6B35 @ 30%`) -> Bookmark Teal (`#40BEBE @ 34%`)
///   -> 5 user highlights (`@ 30%`) -> Active playback / Search flash / Karaoke -> Multi-verse drag selection.
/// - Exact foreground coloring: 20 Hafs-only Tajweed rules, non-Hafs Silah (`#8A4FFF`), 4 Allah/Rabb colors,
///   recitation mistake marks (`missed`/`wrong`/`added`), and `recitationHideText` masking.
/// - Exact `origin/develop` gestures:
///   - Single tap: `markAtChar()` (`recitation-mistake` sheet) ELSE `toggleImmersive()` (NEVER selects a verse!).
///   - Long-press (400ms) + forward drag: rewayah verse-unit range selection -> Actions Hub on release.
public struct DKMushafRenderModel: Equatable {
    public let shapedPage: ShapedPageModel
    public let renderer: MushafRenderer
    public let rewayah: RewayahId
    public let themeSpec: MushafReadingThemeSpec
    public let tajweedEnabled: Bool
    public let showRewayahDiffs: Bool
    public let rewayahDiffs: PageRewayahDiffsModel?
    public let allahNameSpans: [LineAllahNameSpansModel]
    public let activePlayingVerse: VerseKey?
    public let activeWordPosition: UInt16?
    public let selectedVerse: VerseKey?
    public let selectedVerseKeys: Set<VerseKey>
    public let searchHighlightedVerse: VerseKey?
    public let searchHighlightedWordPosition: UInt16?
    public let searchHighlightedWords: Set<UInt16>
    public let searchHighlightedWordIds: ClosedRange<UInt32>?
    public let highlightsByVerse: [VerseKey: VerseHighlight]
    public let bookmarkedVerses: Set<VerseKey>
    public let verseBands: MushafVerseBands
    public let playingBasmalaSurah: UInt16?
    public let themeZebraVerses: Set<VerseKey>
    public let arabicTextWeight: MushafTextWeight
    public let pagePaddingTop: CGFloat
    public let pagePaddingBottom: CGFloat
    public let pagePaddingHorizontal: CGFloat
    public let contentMarginLeft: CGFloat
    public let isBookLayout: Bool
    public let headerSurahName: String
    public let headerJuzLabel: String
    public let drawsBackground: Bool
    public let recitationWordStatuses: [String: HifzWordStatus]
    public let recitationMarks: [RecitationMistakeSelection]
    public let recitationFlaggedAyahs: Set<VerseKey>
    public let recitationHideText: Bool
    public let recitationRevealedWords: Set<String>
    public let recitationRevealedThrough: HifzRevealedThrough?

    /// Defense-in-depth Hafs gate: non-Hafs Digital Khatt pages never blank out text.
    public var effectiveRecitationHideText: Bool {
        recitationHideText && rewayah == .hafs
    }

    public init(
        shapedPage: ShapedPageModel,
        renderer: MushafRenderer? = nil,
        rewayah: RewayahId? = nil,
        themeSpec: MushafReadingThemeSpec,
        tajweedEnabled: Bool,
        showRewayahDiffs: Bool = true,
        rewayahDiffs: PageRewayahDiffsModel? = nil,
        allahNameSpans: [LineAllahNameSpansModel] = [],
        activePlayingVerse: VerseKey?,
        activeWordPosition: UInt16?,
        selectedVerse: VerseKey?,
        selectedVerseKeys: Set<VerseKey> = [],
        searchHighlightedVerse: VerseKey? = nil,
        searchHighlightedWordPosition: UInt16? = nil,
        searchHighlightedWords: Set<UInt16> = [],
        searchHighlightedWordIds: ClosedRange<UInt32>? = nil,
        highlightsByVerse: [VerseKey: VerseHighlight],
        bookmarkedVerses: Set<VerseKey>,
        verseBands: MushafVerseBands? = nil,
        playingBasmalaSurah: UInt16? = nil,
        themeZebraVerses: Set<VerseKey> = [],
        arabicTextWeight: MushafTextWeight,
        pagePaddingTop: CGFloat,
        pagePaddingBottom: CGFloat,
        pagePaddingHorizontal: CGFloat,
        contentMarginLeft: CGFloat,
        isBookLayout: Bool,
        headerSurahName: String,
        headerJuzLabel: String,
        drawsBackground: Bool = true,
        recitationWordStatuses: [String: HifzWordStatus] = [:],
        recitationMarks: [RecitationMistakeSelection] = [],
        recitationFlaggedAyahs: Set<VerseKey> = [],
        recitationHideText: Bool = false,
        recitationRevealedWords: Set<String> = [],
        recitationRevealedThrough: HifzRevealedThrough? = nil
    ) {
        self.shapedPage = shapedPage
        self.renderer = renderer ?? MushafRenderer.from(script: shapedPage.script)
        self.rewayah = rewayah ?? shapedPage.rewayah
        self.themeSpec = themeSpec
        self.tajweedEnabled = tajweedEnabled
        self.showRewayahDiffs = showRewayahDiffs
        self.rewayahDiffs = rewayahDiffs
        self.allahNameSpans = allahNameSpans
        self.activePlayingVerse = activePlayingVerse
        self.activeWordPosition = activeWordPosition
        self.selectedVerse = selectedVerse
        self.selectedVerseKeys = selectedVerseKeys
        self.searchHighlightedVerse = searchHighlightedVerse
        self.searchHighlightedWordPosition = searchHighlightedWordPosition
        self.searchHighlightedWords = searchHighlightedWords
        self.searchHighlightedWordIds = searchHighlightedWordIds
        self.highlightsByVerse = highlightsByVerse
        self.bookmarkedVerses = bookmarkedVerses
        self.verseBands = verseBands ?? MushafVerseBands(
            activePlayingVerse: activePlayingVerse,
            selectedVerse: selectedVerse,
            selectedVerseKeys: selectedVerseKeys,
            highlightsByVerse: highlightsByVerse,
            bookmarkedVerses: bookmarkedVerses
        )
        self.playingBasmalaSurah = playingBasmalaSurah
        self.themeZebraVerses = themeZebraVerses
        self.arabicTextWeight = arabicTextWeight
        self.pagePaddingTop = pagePaddingTop
        self.pagePaddingBottom = pagePaddingBottom
        self.pagePaddingHorizontal = pagePaddingHorizontal
        self.contentMarginLeft = contentMarginLeft
        self.isBookLayout = isBookLayout
        self.headerSurahName = headerSurahName
        self.headerJuzLabel = headerJuzLabel
        self.drawsBackground = drawsBackground
        self.recitationWordStatuses = recitationWordStatuses
        self.recitationMarks = recitationMarks
        self.recitationFlaggedAyahs = recitationFlaggedAyahs
        self.recitationHideText = recitationHideText
        self.recitationRevealedWords = recitationRevealedWords
        self.recitationRevealedThrough = recitationRevealedThrough
    }
}
