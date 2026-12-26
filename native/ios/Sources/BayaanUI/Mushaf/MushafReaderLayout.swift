import Foundation
#if os(iOS)
import UIKit
#endif

/// Where the reader's page furniture sits. The iPad numbers are those of the React Native reader
/// (`getMushafLayoutMetrics` and `getPageLabelOffsets`, `components/mushaf/constants.ts`).
enum MushafReaderLayout {
    /// An iPad, which is what the page layout treats as a tablet.
    @MainActor
    static var isPad: Bool {
        #if os(iOS)
        return UIDevice.current.userInterfaceIdiom == .pad
        #else
        return false
        #endif
    }

    /// Room above the first line and below the last one.
    struct Gutters: Equatable {
        let top: CGFloat
        let bottom: CGFloat
    }

    /// The fixed gutters of a phone held upright, which the paged verse list uses on every device
    /// (`PAGE_PADDING_TOP` and `PAGE_PADDING_BOTTOM`, `ReadingPageView.tsx`).
    static func fixedGutters(compact: Bool) -> Gutters {
        compact ? Gutters(top: 95, bottom: 70) : Gutters(top: 130, bottom: 100)
    }

    /// The gutters of a Mushaf page that does not scroll. Where the header and the toolbar are not
    /// glass, an iPad page also keeps their 60pt each clear (`main.tsx`).
    static func pageGutters(
        isTablet: Bool,
        compact: Bool,
        safeTop: CGFloat,
        safeBottom: CGFloat,
        liquidGlass: Bool
    ) -> Gutters {
        guard isTablet else { return fixedGutters(compact: compact) }
        let chrome: CGFloat = liquidGlass ? 0 : 60
        return Gutters(
            top: chrome + max(safeTop, 8) + 28,
            bottom: max(chrome + max(safeBottom, 8) + 24, 43)
        )
    }

    /// Top of the surah and juz labels. A phone keeps them inside the book card.
    static func labelTop(
        isTablet: Bool,
        isPhoneLandscape: Bool,
        paddingTop: CGFloat,
        bookTopInset: CGFloat
    ) -> CGFloat {
        let aboveText = paddingTop - 30
        if isTablet { return aboveText }
        return max(bookTopInset + (isPhoneLandscape ? 6 : 4), aboveText)
    }

    /// An iPad always shows the surah and juz labels of a page that is not zoomed. On a phone they
    /// also give way to the floating header.
    static func hidesLabels(isTablet: Bool, isZoomed: Bool, isChromeShown: Bool) -> Bool {
        isZoomed || (!isTablet && isChromeShown)
    }

    /// Distance of the page number from the bottom of the page.
    static func pageNumberBottom(
        isTablet: Bool,
        isPhoneLandscape: Bool,
        compact: Bool,
        isBook: Bool,
        paddingBottom: CGFloat,
        bookAnchor: CGFloat,
        bookBottomInset: CGFloat,
        safeBottom: CGFloat
    ) -> CGFloat {
        if isPhoneLandscape { return max(bookBottomInset + 6, paddingBottom - 35) }
        let inGutter = isBook ? bookAnchor + (paddingBottom - bookAnchor) * 0.5 - 8 : paddingBottom - 35
        if isTablet { return inGutter }
        // A phone's number stays above the floating toolbar.
        let clearOfToolbar: CGFloat = compact ? 0 : (safeBottom >= 20 ? 78 : 68)
        return max(bookBottomInset + 2, inGutter, clearOfToolbar)
    }

    /// Height of the fades behind the floating header and toolbar. `isTabletWindow` also holds for a
    /// wide window that is not an iPad's.
    static func veilHeights(isPad: Bool, isTabletWindow: Bool) -> Gutters {
        if isPad { return Gutters(top: 58, bottom: 58) }
        return isTabletWindow ? Gutters(top: 98, bottom: 44) : Gutters(top: 72, bottom: 36)
    }

    /// The bottom toolbar: the side of its round buttons and their distance from the screen's edges.
    struct Toolbar: Equatable {
        let button: CGFloat
        let side: CGFloat
        let bottom: CGFloat
    }

    static func toolbar(isPad: Bool, safeBottom: CGFloat) -> Toolbar {
        if isPad { return Toolbar(button: 44, side: 10, bottom: 20) }
        // The system bar RN uses rests 28pt up over the home indicator of an upright phone (34pt).
        let bottom: CGFloat = safeBottom >= 30 ? 28 : (safeBottom >= 20 ? 22 : 12)
        return Toolbar(button: 48, side: 28, bottom: bottom)
    }

    /// The floating header: its offset from the safe area and its distance from the sides. On an iPad and
    /// an upright phone it starts above the safe area, which centres it 22pt below, as a navigation bar.
    struct Header: Equatable {
        let top: CGFloat
        let side: CGFloat
    }

    static func header(isPad: Bool, isTabletWindow: Bool, safeTop: CGFloat) -> Header {
        if isPad { return Header(top: -6, side: 10) }
        if isTabletWindow { return Header(top: 5, side: 16) }
        // A phone on its side has no safe area above: the title would leave the screen.
        return Header(top: safeTop > 0 ? -5 : 0, side: 16)
    }
}
