import BayaanCoreModels
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - QCF 1440 (`qcf_v2`) Render Input Model

/// Immutable render descriptor for a single QCF 1440 (`COLR`/`CPAL`) page.
///
/// All layout (`layoutQcfPageFromFontFile` / `layoutQcfPageByNumber`), font patching (`patchQcfFontVariant`),
/// and CoreText glyph/position resolution execute **OFF the main thread** in `QCFPreparedLayoutBuilder`,
/// leaving `QCFCanvasUIView.draw(_:)` strictly **ZERO UniFFI calls** and batched `CTFontDrawGlyphs` per run
/// for sustained 120 Hz scrolling.
public struct QCFPageRenderModel: Equatable {
    public let pageNumber: UInt16
    public let themeSpec: MushafReadingThemeSpec
    public let tajweedEnabled: Bool
    public let activePlayingVerse: VerseKey?
    public let activeWordPosition: UInt16?
    public let selectedVerse: VerseKey?
    public let selectedVerseKeys: Set<VerseKey>
    public let searchHighlightedVerse: VerseKey?
    public let searchHighlightedWordPosition: UInt16?
    public let searchHighlightedWords: Set<UInt16>
    public let highlightsByVerse: [VerseKey: VerseHighlight]
    public let bookmarkedVerses: Set<VerseKey>
    public let verseBands: MushafVerseBands
    public let playingBasmalaSurah: UInt16?
    public let themeZebraVerses: Set<VerseKey>
    public let allahNameHighlightEnabled: Bool
    public let allahNameColor: Color
    public let allahHighlightedWordKeys: Set<String>
    public let arabicTextWeight: MushafTextWeight
    public let pagePaddingTop: CGFloat
    public let pagePaddingBottom: CGFloat
    public let pagePaddingHorizontal: CGFloat
    public let contentMarginLeft: CGFloat
    public let centerOpeningPages: Bool
    public let basmalaText: String
    public let drawsBackground: Bool
    public let recitationWordStatuses: [String: HifzWordStatus]
    public let recitationMarks: [RecitationMistakeSelection]
    public let recitationFlaggedAyahs: Set<VerseKey>
    public let recitationHideText: Bool
    public let recitationRevealedWords: Set<String>
    public let recitationRevealedThrough: HifzRevealedThrough?

    public var primaryVariant: QcfFontVariantKind {
        QcfFontVariantKind.resolved(tajweedEnabled: tajweedEnabled, isDarkTextLight: themeSpec.isDark)
    }

    public var needsMonoOverrideFont: Bool {
        guard primaryVariant != .v4Mono else { return false }
        let hasAllahOverrides = allahNameHighlightEnabled && !allahHighlightedWordKeys.isEmpty
        let hasMistakeOverrides = recitationMarks.contains { $0.kind != .added && $0.status == .mistake }
        return hasAllahOverrides || hasMistakeOverrides
    }

    public init(
        pageNumber: UInt16,
        themeSpec: MushafReadingThemeSpec,
        tajweedEnabled: Bool,
        activePlayingVerse: VerseKey? = nil,
        activeWordPosition: UInt16? = nil,
        selectedVerse: VerseKey? = nil,
        selectedVerseKeys: Set<VerseKey> = [],
        searchHighlightedVerse: VerseKey? = nil,
        searchHighlightedWordPosition: UInt16? = nil,
        searchHighlightedWords: Set<UInt16> = [],
        highlightsByVerse: [VerseKey: VerseHighlight] = [:],
        bookmarkedVerses: Set<VerseKey> = [],
        verseBands: MushafVerseBands? = nil,
        playingBasmalaSurah: UInt16? = nil,
        themeZebraVerses: Set<VerseKey> = [],
        allahNameHighlightEnabled: Bool = false,
        allahNameColor: Color = .clear,
        allahHighlightedWordKeys: Set<String> = [],
        arabicTextWeight: MushafTextWeight = .normal,
        pagePaddingTop: CGFloat = 8,
        pagePaddingBottom: CGFloat = 8,
        pagePaddingHorizontal: CGFloat = 10,
        contentMarginLeft: CGFloat = 0,
        centerOpeningPages: Bool = true,
        basmalaText: String = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ",
        drawsBackground: Bool = true,
        recitationWordStatuses: [String: HifzWordStatus] = [:],
        recitationMarks: [RecitationMistakeSelection] = [],
        recitationFlaggedAyahs: Set<VerseKey> = [],
        recitationHideText: Bool = false,
        recitationRevealedWords: Set<String> = [],
        recitationRevealedThrough: HifzRevealedThrough? = nil
    ) {
        self.pageNumber = pageNumber
        self.themeSpec = themeSpec
        self.tajweedEnabled = tajweedEnabled
        self.activePlayingVerse = activePlayingVerse
        self.activeWordPosition = activeWordPosition
        self.selectedVerse = selectedVerse
        self.selectedVerseKeys = selectedVerseKeys
        self.searchHighlightedVerse = searchHighlightedVerse
        self.searchHighlightedWordPosition = searchHighlightedWordPosition
        self.searchHighlightedWords = searchHighlightedWords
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
        self.allahNameHighlightEnabled = allahNameHighlightEnabled
        self.allahNameColor = allahNameColor
        self.allahHighlightedWordKeys = allahHighlightedWordKeys
        self.arabicTextWeight = arabicTextWeight
        self.pagePaddingTop = pagePaddingTop
        self.pagePaddingBottom = pagePaddingBottom
        self.pagePaddingHorizontal = pagePaddingHorizontal
        self.contentMarginLeft = contentMarginLeft
        self.centerOpeningPages = centerOpeningPages
        self.basmalaText = basmalaText
        self.drawsBackground = drawsBackground
        self.recitationWordStatuses = recitationWordStatuses
        self.recitationMarks = recitationMarks
        self.recitationFlaggedAyahs = recitationFlaggedAyahs
        self.recitationHideText = recitationHideText
        self.recitationRevealedWords = recitationRevealedWords
        self.recitationRevealedThrough = recitationRevealedThrough
    }
}
