import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Text that could not be read, and the way to read it again (RN `MushafLoadFailed`, `app/mushaf.tsx`).
public struct MushafLoadFailure {
    public let title: String
    public let message: String?
    public let retryLabel: String
    public let retry: @MainActor () -> Void
}

/// Stands where the text would, in the colours of the page.
struct MushafLoadFailedView: View {
    let failure: MushafLoadFailure
    let themeSpec: MushafReadingThemeSpec
    @Environment(\.bayaanLanguage) private var language

    var body: some View {
        VStack(spacing: 0) {
            Text(failure.title)
                .font(BayaanFont.ui(size: 17, weight: .semibold, language: language))
                .padding(.horizontal, 24)
            if let message = failure.message {
                Text(message)
                    .font(BayaanFont.ui(size: 14, weight: .regular, language: language))
                    .opacity(0.7)
                    .padding(.top, 8)
                    .padding(.horizontal, 32)
            }
            Button {
                failure.retry()
            } label: {
                Text(failure.retryLabel)
                    .font(BayaanFont.ui(size: 15, weight: .semibold, language: language))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(themeSpec.text, lineWidth: 0.5))
                    .contentShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .padding(.top, 20)
            .accessibilityIdentifier("mushaf_load_retry")
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(themeSpec.text)
        .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
    }
}

/// Wraps a single `MushafPageCanvasView` inside Bayaan's exact Book Page Edge Decoration
/// (`origin/develop` `components/mushaf/PageEdgeDecoration.tsx`, `constants.ts`, `main.tsx`):
/// - Full-bleed physical LTR book coordinate frame (isolating from RTL `TabView` paging)
/// - Exact `edgeBg` backdrop (`#dcdeda` Cream light, `#000000` dark) behind a `40pt`-radius
///   book card (`top: safeAreaTop, bottom: safeAreaTop`) with 2 darkened between-line strips
///   (`darken(0.08)` & `darken(0.04)`) and 3 uniform `1pt` concentric borders spaced `4pt` apart
/// - Absolutely positioned `Manrope-Regular 12pt` 100% `textSecondary` labels:
///   Surah name(s) top-left, `"Juz N"` top-right (no Hizb suffix), page number bottom-center
/// - Exact 15-line vertical geometry (`paddingTop = compact ? 95 : 130`, `paddingBottom = compact ? 70 : 100`).
public struct MushafPageFrameView: View {
    /// Exact `origin/develop` (`components/mushaf/constants.ts:190`) max single-page width on iPad.
    public nonisolated static let iPadMaxPageWidthSingle: CGFloat = 720

    @Environment(\.bayaanLanguage) private var language
    @State private var isCanvasZoomed: Bool = false
    /// The last complete Digital Khatt page of this cell.
    @State private var drawnPage: MushafShownPage?
    /// The window this cell is in, once it is in one.
    @State private var hostWindow: MushafWindowGeometry?

    public let pageNumber: UInt16
    public let pageLayout: PageLayout?
    /// Set when the page could not be read.
    public let loadFailure: MushafLoadFailure?
    public let shapedPage: ShapedPageModel?
    public let decorations: PageDecorationsModel?
    public let rustTajweedSpans: [LineTajweedSpansModel]
    public let rewayahDiffs: PageRewayahDiffsModel?
    public let allahNameSpans: [LineAllahNameSpansModel]
    public let allahNameWordKeys: Set<String>
    public let themeZebraVerses: Set<VerseKey>
    public let basmalaText: String?
    public let surahs: [SurahMeta]
    public let renderer: MushafRenderer
    public let rewayah: RewayahId
    public let scriptOption: MushafScriptOption
    public let pageDesign: MushafPageDesign
    public let themeSpec: MushafReadingThemeSpec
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
    public let verseBands: MushafVerseBands?
    public let playingBasmalaSurah: UInt16?
    public let tajweedEnabled: Bool
    public let showRewayahDiffs: Bool
    public let allahNameHighlightEnabled: Bool
    public let allahNamePalette: AllahNameHighlightPalette
    public let arabicTextWeight: MushafTextWeight
    public let symmetricEdges: Bool
    public let enablePinchZoom: Bool
    public let isCompactLandscape: Bool
    public let isCurrentPage: Bool
    public let isChromeVisible: Bool
    public let recitationWordStatuses: [String: HifzWordStatus]
    public let recitationMarks: [RecitationMistakeSelection]
    public let recitationFlaggedAyahs: Set<VerseKey>
    public let recitationHideText: Bool
    public let recitationRevealedWords: Set<String>
    public let recitationRevealedThrough: HifzRevealedThrough?
    public let dataSource: (any MushafStudyDataSource)?
    public let downloadExecutor: BayaanDownloadExecutor?
    public let onTapWord: (VerseKey, UInt16) -> Void
    public let onTapNormalized: (Float, Float) -> Void
    public let onLongPressNormalized: (Float, Float) -> Void
    public let onToggleChrome: (() -> Void)?
    public let onTapRecitationMark: ((RecitationMistakeSelection) -> Void)?
    public let onDragSelectStart: ((UInt32, VerseKey) -> Bool)?
    public let onDragSelectUpdate: ((UInt32, VerseKey) -> Void)?
    public let onDragSelectEnd: (() -> Void)?
    public let onDragSelectCancel: (() -> Void)?
    public let onViewportMeasured: ((Float, Float) -> Void)?
    public let onZoomedChanged: ((Bool) -> Void)?

    public init(
        pageNumber: UInt16,
        pageLayout: PageLayout?,
        loadFailure: MushafLoadFailure? = nil,
        shapedPage: ShapedPageModel? = nil,
        decorations: PageDecorationsModel? = nil,
        rustTajweedSpans: [LineTajweedSpansModel] = [],
        rewayahDiffs: PageRewayahDiffsModel? = nil,
        allahNameSpans: [LineAllahNameSpansModel] = [],
        allahNameWordKeys: Set<String> = [],
        themeZebraVerses: Set<VerseKey> = [],
        basmalaText: String? = nil,
        surahs: [SurahMeta] = [],
        renderer: MushafRenderer? = nil,
        rewayah: RewayahId? = nil,
        scriptOption: MushafScriptOption,
        pageDesign: MushafPageDesign,
        themeSpec: MushafReadingThemeSpec,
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
        tajweedEnabled: Bool,
        showRewayahDiffs: Bool = true,
        allahNameHighlightEnabled: Bool,
        allahNamePalette: AllahNameHighlightPalette = .gold,
        arabicTextWeight: MushafTextWeight,
        symmetricEdges: Bool = false,
        enablePinchZoom: Bool = true,
        isCompactLandscape: Bool = false,
        isCurrentPage: Bool = true,
        isChromeVisible: Bool = false,
        recitationWordStatuses: [String: HifzWordStatus] = [:],
        recitationMarks: [RecitationMistakeSelection] = [],
        recitationFlaggedAyahs: Set<VerseKey> = [],
        recitationHideText: Bool = false,
        recitationRevealedWords: Set<String> = [],
        recitationRevealedThrough: HifzRevealedThrough? = nil,
        dataSource: (any MushafStudyDataSource)? = nil,
        downloadExecutor: BayaanDownloadExecutor? = nil,
        onTapWord: @escaping (VerseKey, UInt16) -> Void = { _, _ in },
        onTapNormalized: @escaping (Float, Float) -> Void = { _, _ in },
        onLongPressNormalized: @escaping (Float, Float) -> Void = { _, _ in },
        onToggleChrome: (() -> Void)? = nil,
        onTapRecitationMark: ((RecitationMistakeSelection) -> Void)? = nil,
        onDragSelectStart: ((UInt32, VerseKey) -> Bool)? = nil,
        onDragSelectUpdate: ((UInt32, VerseKey) -> Void)? = nil,
        onDragSelectEnd: (() -> Void)? = nil,
        onDragSelectCancel: (() -> Void)? = nil,
        onViewportMeasured: ((Float, Float) -> Void)? = nil,
        onZoomedChanged: ((Bool) -> Void)? = nil
    ) {
        self.pageNumber = pageNumber
        self.pageLayout = pageLayout
        self.loadFailure = loadFailure
        self.shapedPage = shapedPage
        self.decorations = decorations
        self.rustTajweedSpans = rustTajweedSpans
        self.rewayahDiffs = rewayahDiffs
        self.allahNameSpans = allahNameSpans
        self.allahNameWordKeys = allahNameWordKeys
        self.themeZebraVerses = themeZebraVerses
        self.basmalaText = basmalaText
        self.surahs = surahs
        self.renderer = renderer ?? scriptOption.renderer
        self.rewayah = rewayah ?? pageLayout?.rewayah ?? .hafs
        self.scriptOption = scriptOption
        self.pageDesign = pageDesign
        self.themeSpec = themeSpec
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
        self.verseBands = verseBands
        self.playingBasmalaSurah = playingBasmalaSurah
        self.tajweedEnabled = tajweedEnabled
        self.showRewayahDiffs = showRewayahDiffs
        self.allahNameHighlightEnabled = allahNameHighlightEnabled
        self.allahNamePalette = allahNamePalette
        self.arabicTextWeight = arabicTextWeight
        self.symmetricEdges = symmetricEdges
        self.enablePinchZoom = enablePinchZoom
        self.isCompactLandscape = isCompactLandscape
        self.isCurrentPage = isCurrentPage
        self.isChromeVisible = isChromeVisible
        self.recitationWordStatuses = recitationWordStatuses
        self.recitationMarks = recitationMarks
        self.recitationFlaggedAyahs = recitationFlaggedAyahs
        self.recitationHideText = recitationHideText
        self.recitationRevealedWords = recitationRevealedWords
        self.recitationRevealedThrough = recitationRevealedThrough
        self.dataSource = dataSource
        self.downloadExecutor = downloadExecutor
        self.onTapWord = onTapWord
        self.onTapNormalized = onTapNormalized
        self.onLongPressNormalized = onLongPressNormalized
        self.onToggleChrome = onToggleChrome
        self.onTapRecitationMark = onTapRecitationMark
        self.onDragSelectStart = onDragSelectStart
        self.onDragSelectUpdate = onDragSelectUpdate
        self.onDragSelectEnd = onDragSelectEnd
        self.onDragSelectCancel = onDragSelectCancel
        self.onViewportMeasured = onViewportMeasured
        self.onZoomedChanged = onZoomedChanged
    }

    private var isRightPage: Bool { pageNumber % 2 == 1 }
    private var isBook: Bool { pageDesign == .book }
    private var drawsQcf: Bool { renderer.usesQcfGlyphs(for: rewayah) }

    private var surahLabel: String {
        if language.isRTL {
            if let layout = pageLayout {
                var seen: Set<UInt16> = []
                var arabicNames: [String] = []
                for line in layout.lines where line.lineType == .surahName {
                    if let sId = line.surahNumber, sId >= 1, sId <= 114, seen.insert(sId).inserted {
                        if let meta = surahs.first(where: { $0.id == sId }), !meta.nameArabic.isEmpty {
                            arabicNames.append(meta.nameArabic)
                        }
                    }
                }
                if !arabicNames.isEmpty {
                    return arabicNames.joined(separator: " · ")
                }
            }
            if let primary = MushafMetadata.primarySurahForPage(
                pageNumber,
                surahs: surahs,
                script: scriptOption.coreScript
            ), !primary.nameArabic.isEmpty {
                return primary.nameArabic
            }
            if let decAr = decorations?.primarySurahNameAr, !decAr.isEmpty {
                return decAr
            }
            return "القرآن"
        }
        let resolved = MushafMetadata.surahLabelForPage(
            pageNumber,
            layout: pageLayout,
            surahs: surahs,
            script: scriptOption.coreScript
        )
        if !resolved.isEmpty { return resolved }
        return decorations?.primarySurahNameEn ?? "Al-Quran"
    }

    /// Exact `origin/develop` parity (`main.tsx:185-189`): strictly `"Juz N"` / `"الجزء N"` without Hizb suffix.
    private var juzLabel: String {
        Self.juzLabel(page: pageNumber, script: scriptOption.coreScript, language: language)
    }

    /// By the juz start pages (`getJuzForPage`, `constants.ts`), not by the first verse of the page: a juz that
    /// starts partway down a page is the juz of that page.
    nonisolated static func juzLabel(page: UInt16, script: MushafScript, language: LanguageCode) -> String {
        let juz = MushafMetadata.juzForPage(page, script: script)
        if language.isRTL {
            return "الجزء \(MushafMetadata.localizedDigits(Int(juz), language: language))"
        }
        return "Juz \(juz)"
    }

    private func handleCanvasZoomChanged(_ zoomed: Bool) {
        if isCanvasZoomed != zoomed {
            withAnimation(.easeInOut(duration: 0.22)) {
                isCanvasZoomed = zoomed
            }
        }
        if let onZoomedChanged {
            onZoomedChanged(zoomed)
        } else if isCurrentPage || !zoomed {
            MushafZoomChromeBridge.shared.notify(isZoomed: zoomed, pageNumber: pageNumber)
        }
    }

    /// Computed scrollable geometry for compact phone landscape (`!isTablet && width > height`),
    /// matching `origin/develop/components/mushaf/constants.ts:290-350` & `main.tsx:480-514`.
    public struct PhoneLandscapeLayoutMetrics: Equatable, Sendable {
        public let safeLeft: CGFloat
        public let safeRight: CGFloat
        public let safeHorizontalWidth: CGFloat
        public let pageWidth: CGFloat
        public let paddingHorizontal: CGFloat
        public let paddingTop: CGFloat
        public let paddingBottom: CGFloat
        public let canvasHeight: CGFloat
        public let cardHeight: CGFloat
        public let shortTopOffset: CGFloat
        public let baseLineHeight: CGFloat
    }

    /// Computes crisp, overlap-free vertical scroll geometry for iPhone landscape so 15 lines
    /// maintain natural portrait line-height/font-size ratio (`~2.1×`), respect left/right
    /// Dynamic Island / notch safe-area insets, and keep opening Pages 1–2 anchored at top.
    public nonisolated static func computePhoneLandscapeMetrics(
        viewportSize: CGSize,
        safeTop: CGFloat,
        safeBottom: CGFloat,
        safeLeft: CGFloat,
        safeRight: CGFloat,
        pageNumber: UInt16,
        lineCount: Int?
    ) -> PhoneLandscapeLayoutMetrics {
        let clampedLeft = max(0, safeLeft)
        let clampedRight = max(0, safeRight)
        let safeHorizontalWidth = max(1, viewportSize.width - clampedLeft - clampedRight)
        // `constants.ts`: a phone fills the width between the cutouts. The 720pt cap is for tablets.
        let pageWidth = safeHorizontalWidth
        let paddingHorizontal: CGFloat = viewportSize.height < 700 ? 4 : 8
        let paddingTop = max(safeTop + 56, 56)
        let paddingBottom = max(safeBottom + 56, 56)

        let contentWidth = max(1, pageWidth - paddingHorizontal * 2)
        // Exact `constants.ts:329-333`: `fontSizeEst = contentWidth * 0.053`, `baseLineHeight = fontSizeEst * 2.1`
        let estimatedFontSize = contentWidth * 0.053
        let rnContentHeight = estimatedFontSize * 2.1 * 15.0
        let rnCanvasHeight = rnContentHeight + paddingTop + paddingBottom
        let aspectCanvasHeight = pageWidth * 1.62
        let canvasHeight = max(viewportSize.height, max(aspectCanvasHeight, rnCanvasHeight))

        let contentHeight = max(1, canvasHeight - paddingTop - paddingBottom)
        let baseLineHeight = contentHeight / 15.0

        let shortTopSlack: CGFloat
        let cardHeight: CGFloat
        if pageNumber <= 2 {
            // Opening pages (1–2) vertically center ~8 lines inside `MushafPageCanvasView` (both DK & QCF).
            // In scrollable phone landscape, trim that blank upper/lower slack so Al-Fatihah / Al-Baqarah
            // start cleanly above the fold (`constants.ts:135-140` `centerShortPages = false`).
            let resolvedLines = CGFloat(min(15, max(1, lineCount ?? 8)))
            let slack = max(0, (contentHeight - resolvedLines * baseLineHeight) * 0.5)
            shortTopSlack = slack
            cardHeight = max(viewportSize.height, canvasHeight - slack * 2)
        } else {
            shortTopSlack = 0
            cardHeight = canvasHeight
        }

        return PhoneLandscapeLayoutMetrics(
            safeLeft: clampedLeft,
            safeRight: clampedRight,
            safeHorizontalWidth: safeHorizontalWidth,
            pageWidth: pageWidth,
            paddingHorizontal: paddingHorizontal,
            paddingTop: paddingTop,
            paddingBottom: paddingBottom,
            canvasHeight: canvasHeight,
            cardHeight: cardHeight,
            shortTopOffset: -shortTopSlack,
            baseLineHeight: baseLineHeight
        )
    }

    /// Whether the book edge goes on both sides (`symmetricEdges` in `constants.ts`): a tablet page
    /// narrower than its item. Phone landscape keeps the one-sided edge, though cutouts inset it.
    nonisolated static func usesSymmetricEdges(
        isBook: Bool,
        requested: Bool,
        isPhoneLandscape: Bool,
        isTablet: Bool,
        pageWidth: CGFloat,
        viewWidth: CGFloat
    ) -> Bool {
        isBook && !isPhoneLandscape && (requested || (isTablet && pageWidth < viewWidth - 0.5))
    }

    private struct WindowMetrics {
        let window: MushafWindowGeometry
        let isTablet: Bool
    }

    private func resolvedWindowMetrics(fallbackSize: CGSize) -> WindowMetrics {
        #if os(iOS)
        let window = hostWindow?.current ?? Self.activeWindowGeometry() ?? MushafWindowGeometry(size: fallbackSize)
        return WindowMetrics(window: window, isTablet: UIDevice.current.userInterfaceIdiom == .pad)
        #else
        return WindowMetrics(window: MushafWindowGeometry(size: fallbackSize), isTablet: false)
        #endif
    }

    #if os(iOS)
    /// A guess for the frames before the cell is in a window. It is right while there is only one.
    private static func activeWindowGeometry() -> MushafWindowGeometry? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
        return window.flatMap { MushafWindowGeometry(reading: $0) }
    }
    #endif

    public var body: some View {
        let outerBg = isBook ? themeSpec.edgeBackground : themeSpec.background
        let pageCardColor = themeSpec.pageSurface(isBookLayout: isBook)

        GeometryReader { proxy in
            let size = proxy.size
            let win = resolvedWindowMetrics(fallbackSize: size)
            let isPhoneLandscape = !win.isTablet && (isCompactLandscape || size.width > size.height)

            let landscapeMetrics: PhoneLandscapeLayoutMetrics? = isPhoneLandscape
                ? Self.computePhoneLandscapeMetrics(
                    viewportSize: size,
                    safeTop: win.window.safeTop,
                    safeBottom: win.window.safeBottom,
                    safeLeft: win.window.safeLeft,
                    safeRight: win.window.safeRight,
                    pageNumber: pageNumber,
                    lineCount: pageLayout?.lines.count
                )
                : nil

            let compact = win.window.size.height < 700
            let paddingHorizontal: CGFloat = landscapeMetrics?.paddingHorizontal
                ?? (win.isTablet ? 24 : (compact ? 4 : 8))

            // Exact `origin/develop` `constants.ts:235-256` vertical gutters. Every pager is full-bleed, so
            // they depend on the window only: following the page's position on screen would stretch the
            // text and the card while a vertical pager scrolls.
            let paddingTop: CGFloat = {
                if let lm = landscapeMetrics {
                    return lm.paddingTop
                }
                if win.isTablet {
                    // Clears floating iPad top Liquid Glass pills (`y = 24..78pt`) so top metadata
                    // labels (`paddingTop - 30 = 104pt`) never collide on either facing page.
                    return max(win.window.safeTop, 8) + 110
                }
                return compact ? 95 : 130
            }()
            let paddingBottom: CGFloat = {
                if let lm = landscapeMetrics {
                    return lm.paddingBottom
                }
                if win.isTablet {
                    return max(max(win.window.safeBottom, 8) + 74, 43)
                }
                return compact ? 70 : 100
            }()

            // Exact `PageEdgeDecoration.tsx:95-96` (`top: insets.top, bottom: insets.top`)
            let bookEdgeVerticalAnchor = max(win.window.safeTop, win.isTablet ? 12 : 0)
            let bookTopInset: CGFloat = isPhoneLandscape ? max(8, win.window.safeTop) : bookEdgeVerticalAnchor
            let bookBottomInset: CGFloat = isPhoneLandscape ? 8 : bookEdgeVerticalAnchor

            // Exact `constants.ts:78-91,393-413` & `main.tsx:255-264` book-mode width cap & horizontal content shift.
            // On iPad single-page views (portrait / split-view), cap page width at `720pt` and center symmetrically
            // so `fontSize` never exceeds `lineHeight`. In iPad landscape dual-page spreads (`cappedPageWidth <= 640pt`),
            // `pageWidth == size.width` and `useSymmetric == false` preserves authentic facing book edges.
            let pageWidth: CGFloat = landscapeMetrics?.pageWidth
                ?? (win.isTablet ? min(size.width, Self.iPadMaxPageWidthSingle) : size.width)
            let cardHeight: CGFloat = landscapeMetrics?.cardHeight ?? size.height
            let canvasHeight: CGFloat = landscapeMetrics?.canvasHeight ?? size.height
            let shortTopOffset: CGFloat = landscapeMetrics?.shortTopOffset ?? 0
            let contentWidth = max(1, pageWidth - paddingHorizontal * 2)
            let useSymmetric = Self.usesSymmetricEdges(
                isBook: isBook,
                requested: symmetricEdges,
                isPhoneLandscape: isPhoneLandscape,
                isTablet: win.isTablet,
                pageWidth: pageWidth,
                viewWidth: size.width
            )
            let contentLeft: CGFloat = (isBook && !useSymmetric)
                ? (isRightPage ? 2 : 14)
                : paddingHorizontal
            let effectiveOuterMargin: CGFloat = (isBook && !useSymmetric)
                ? max(0, pageWidth - contentLeft - contentWidth)
                : paddingHorizontal
            let effectiveLabelLeft = contentLeft + 8
            let effectiveLabelRight = effectiveOuterMargin + 8

            // Exact `constants.ts:64-74` absolute label coordinates, clamped strictly above the
            // 48pt floating glass bottom toolbar (`22..70pt` on Home-Indicator phones) so the page
            // numeral (`1`, `106`, `604`) never clips behind the center pill on 6.1" notch iPhones
            // (`safeTop = 47pt` on iPhone 14) or 6.3" Dynamic Island phones (`safeTop = 62pt`).
            let labelTop: CGFloat = isPhoneLandscape
                ? max(bookTopInset + 6, paddingTop - 30)
                : max(bookTopInset + 4, paddingTop - 30)
            let rawPageNumBottom: CGFloat = isBook
                ? bookEdgeVerticalAnchor + (paddingBottom - bookEdgeVerticalAnchor) * 0.5 - 8
                : paddingBottom - 35
            let minToolbarClearPageNumBottom: CGFloat = (!win.isTablet && !isPhoneLandscape && !compact)
                ? (win.window.safeBottom >= 20 ? 78 : 68)
                : 0
            let pageNumBottom: CGFloat = isPhoneLandscape
                ? max(bookBottomInset + 6, paddingBottom - 35)
                : max(bookBottomInset + 2, rawPageNumBottom, minToolbarClearPageNumBottom)

            let cardLeftInset: CGFloat = isBook && (useSymmetric || !isRightPage) ? 4 : 0
            let cardRightInset: CGFloat = isBook && (useSymmetric || isRightPage) ? 4 : 0
            let leftCornerR: CGFloat = isBook && (useSymmetric || !isRightPage) ? 40 : 0
            let rightCornerR: CGFloat = isBook && (useSymmetric || isRightPage) ? 40 : 0

            let zoomAllowed = enablePinchZoom && !isPhoneLandscape

            let shown: MushafShownPage = shownPage(pageWidth: pageWidth, paddingHorizontal: paddingHorizontal)

            let pageCard = ZStack(alignment: .topLeading) {
                // 2. Book page surface card (`top: insets.top, bottom: insets.top, radius: 40pt`)
                if isBook {
                    UnevenRoundedRectangle(
                        topLeadingRadius: leftCornerR,
                        bottomLeadingRadius: leftCornerR,
                        bottomTrailingRadius: rightCornerR,
                        topTrailingRadius: rightCornerR,
                        style: .continuous
                    )
                    .fill(pageCardColor)
                    .padding(.leading, cardLeftInset)
                    .padding(.trailing, cardRightInset)
                    .padding(.top, bookTopInset)
                    .padding(.bottom, bookBottomInset)

                    if isCanvasZoomed {
                        pageCardColor.ignoresSafeArea()
                            .transition(.opacity)
                    }
                } else {
                    pageCardColor.ignoresSafeArea()
                }

                // 3. Full-frame Mushaf Canvas (QCF 1440 or HarfBuzz Digital Khatt) drawn directly over page card
                Group {
                    if let layout = shown.layout ?? qcfPlaceholderLayout {
                        MushafPageCanvasView(
                            pageLayout: layout,
                            shapedPage: shown.shapedPage,
                            decorations: decorations,
                            rustTajweedSpans: rustTajweedSpans,
                            rewayahDiffs: rewayahDiffs,
                            allahNameSpans: allahNameSpans,
                            allahNameWordKeys: allahNameWordKeys,
                            themeZebraVerses: themeZebraVerses,
                            basmalaText: basmalaText,
                            surahs: surahs,
                            renderer: shown.renderer,
                            rewayah: shown.rewayah,
                            scriptOption: scriptOption,
                            themeSpec: themeSpec,
                            activePlayingVerse: activePlayingVerse,
                            activeWordPosition: activeWordPosition,
                            selectedVerse: selectedVerse,
                            selectedVerseKeys: selectedVerseKeys,
                            searchHighlightedVerse: searchHighlightedVerse,
                            searchHighlightedWordPosition: searchHighlightedWordPosition,
                            searchHighlightedWords: searchHighlightedWords,
                            // Like the bands below, word ids are those of the reader's rewayah.
                            searchHighlightedWordIds: shown.rewayah == rewayah ? searchHighlightedWordIds : nil,
                            highlightsByVerse: highlightsByVerse,
                            bookmarkedVerses: bookmarkedVerses,
                            // Bands name the words of their own rewayah; on the text kept from another one the verses do.
                            verseBands: shown.rewayah == rewayah ? verseBands : nil,
                            playingBasmalaSurah: playingBasmalaSurah,
                            tajweedEnabled: tajweedEnabled,
                            showRewayahDiffs: showRewayahDiffs,
                            allahNameHighlightEnabled: allahNameHighlightEnabled,
                            allahNamePalette: allahNamePalette,
                            arabicTextWeight: arabicTextWeight,
                            enablePinchZoom: zoomAllowed,
                            showInnerPageBorder: !isBook,
                            pagePaddingTop: paddingTop,
                            pagePaddingBottom: paddingBottom,
                            pagePaddingHorizontal: paddingHorizontal,
                            contentLeft: contentLeft,
                            drawsBackground: false,
                            recitationWordStatuses: recitationWordStatuses,
                            recitationMarks: recitationMarks,
                            recitationFlaggedAyahs: recitationFlaggedAyahs,
                            recitationHideText: recitationHideText,
                            recitationRevealedWords: recitationRevealedWords,
                            recitationRevealedThrough: recitationRevealedThrough,
                            dataSource: dataSource,
                            downloadExecutor: downloadExecutor,
                            onTapWord: onTapWord,
                            onTapNormalized: onTapNormalized,
                            onLongPressNormalized: onLongPressNormalized,
                            onToggleChrome: onToggleChrome,
                            onTapRecitationMark: onTapRecitationMark,
                            onDragSelectStart: onDragSelectStart,
                            onDragSelectUpdate: onDragSelectUpdate,
                            onDragSelectEnd: onDragSelectEnd,
                            onDragSelectCancel: onDragSelectCancel,
                            onViewportMeasured: onViewportMeasured,
                            isActivePage: isCurrentPage,
                            onZoomedChanged: handleCanvasZoomChanged
                        )
                    } else if let loadFailure {
                        // A phone held sideways shows only the top of the canvas.
                        MushafLoadFailedView(failure: loadFailure, themeSpec: themeSpec)
                            .padding(.top, landscapeMetrics == nil ? 0 : paddingTop - shortTopOffset)
                            .frame(
                                maxWidth: .infinity,
                                maxHeight: .infinity,
                                alignment: landscapeMetrics == nil ? .center : .top
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                onToggleChrome?()
                            }
                    } else if isCurrentPage {
                        ProgressView()
                            .tint(themeSpec.accent)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                onToggleChrome?()
                            }
                    } else {
                        Color.clear
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                onToggleChrome?()
                            }
                    }
                }
                .frame(width: pageWidth, height: canvasHeight)
                .offset(y: shortTopOffset)
                .frame(width: pageWidth, height: cardHeight, alignment: .top)
                .clipped()

                // 4. Stacked book-edge concentric paper borders + 2 darkened strips (`PageEdgeDecoration.tsx`)
                if isBook {
                    BookEdgeOverlayView(
                        isRightPage: isRightPage,
                        symmetric: useSymmetric,
                        topInset: bookTopInset,
                        bottomInset: bookBottomInset,
                        borderColor: themeSpec.edgeBorderColor,
                        outerStripColor: themeSpec.bookEdgeOuterStripColor,
                        innerStripColor: themeSpec.bookEdgeInnerStripColor
                    )
                    .opacity(isCanvasZoomed ? 0 : 1)
                    .allowsHitTesting(false)
                }

                // 5. Absolutely positioned page metadata labels (`main.tsx:382-422`)
                //    Physical top-left: Surah name(s), physical top-right: "Juz N",
                //    physical bottom-center: page numeral — 12pt @ 100% textSecondary.
                //    Fade out top Surah/Juz labels whenever the floating top chrome overlay is shown
                //    (since the floating center pill already displays Surah / Page · Juz · Rewayah) so
                //    they never visually collide behind the glass pills on Dynamic Island iPhones.
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(surahLabel)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 8)
                    Text(juzLabel)
                        .lineLimit(1)
                }
                .font(BayaanFont.ui(size: 12, weight: .regular, language: language))
                .foregroundStyle(themeSpec.textSecondary)
                .padding(.leading, effectiveLabelLeft)
                .padding(.trailing, effectiveLabelRight)
                .padding(.top, labelTop)
                .frame(width: pageWidth, alignment: .top)
                .opacity((isCanvasZoomed || isChromeVisible) ? 0 : 1)
                .animation(.easeInOut(duration: 0.25), value: isChromeVisible)
                .allowsHitTesting(false)

                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Text(MushafMetadata.localizedDigits(Int(pageNumber), language: language))
                        .font(BayaanFont.ui(size: 12, weight: .regular, language: language))
                        .foregroundStyle(themeSpec.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.bottom, pageNumBottom)
                }
                .frame(width: pageWidth, height: cardHeight)
                .opacity(isCanvasZoomed ? 0 : 1)
                .allowsHitTesting(false)
            }
            .frame(width: pageWidth, height: cardHeight)

            ZStack(alignment: .center) {
                // 1. Outer book-edge backdrop (`#dcdeda` Cream light, `#000000` dark)
                outerBg.ignoresSafeArea()

                if let lm = landscapeMetrics {
                    ScrollView(.vertical, showsIndicators: false) {
                        pageCard
                            .frame(width: lm.safeHorizontalWidth, height: lm.cardHeight, alignment: .center)
                            .padding(.leading, lm.safeLeft)
                            .padding(.trailing, lm.safeRight)
                            .frame(width: size.width, height: lm.cardHeight, alignment: .leading)
                    }
                    // Every page opens at its first line, also in a pager cell that showed another page.
                    .id(pageNumber)
                    .frame(width: size.width, height: size.height)
                } else {
                    pageCard
                }
            }
            .frame(width: size.width, height: size.height)
            // Rotating to landscape takes the zoom away without it reporting that it ended.
            .onChange(of: zoomAllowed) { _, allowed in
                if !allowed && isCanvasZoomed {
                    handleCanvasZoomChanged(false)
                }
            }
        }
        .onHostWindowGeometry { geometry in
            hostWindow = geometry
        }
        // Physical book coordinates are strictly LTR regardless of RTL TabView paging or app locale (`main.tsx:302`).
        .environment(\.layoutDirection, .leftToRight)
        .onAppear {
            keepDrawnPage(currentPage)
        }
        .onChange(of: currentPage) { _, page in
            keepDrawnPage(page)
        }
        .onChange(of: pageNumber) { _, _ in
            if isCanvasZoomed {
                handleCanvasZoomChanged(false)
            }
        }
        .onChange(of: isCurrentPage) { _, active in
            if !active && isCanvasZoomed {
                handleCanvasZoomChanged(false)
            }
        }
        .onDisappear {
            if isCanvasZoomed {
                handleCanvasZoomChanged(false)
            }
        }
    }

    private var currentPage: MushafShownPage {
        MushafShownPage(layout: pageLayout, shapedPage: shapedPage, renderer: renderer, rewayah: rewayah)
    }

    /// The page to draw now: while the text, font or size changes, the page drawn before stays up.
    private func shownPage(pageWidth: CGFloat, paddingHorizontal: CGFloat) -> MushafShownPage {
        let metrics = DigitalKhattPageMetrics(pageWidth: pageWidth, paddingHorizontal: paddingHorizontal)
        return currentPage.filled(from: drawnPage, pageNumber: pageNumber, lineWidth: metrics.lineWidth)
    }

    private func keepDrawnPage(_ page: MushafShownPage) {
        if page.isDrawnDigitalKhatt {
            drawnPage = page
        } else if drawsQcf, drawnPage != nil {
            drawnPage = nil
        }
    }

    /// Mushaf 1440 draws from its own page data and does not wait for the layout.
    private var qcfPlaceholderLayout: PageLayout? {
        if drawsQcf {
            return PageLayout(
                pageNumber: pageNumber,
                script: .qcfV2,
                rewayah: rewayah,
                juzNumber: decorations?.juzNumber ?? MushafMetadata.juzForPage(pageNumber, script: .qcfV2),
                hizbNumber: decorations?.hizbNumber ?? 1,
                lines: []
            )
        }
        return nil
    }
}

/// Exact SwiftUI `Canvas` port of `origin/develop/components/mushaf/PageEdgeDecoration.tsx`:
/// - `EDGE_BORDER_RADIUS = 40`, `EDGE_LINE_SPACING = 4`, `EDGE_HORIZONTAL_INSET = 4`
/// - Two darkened between-line strips (`base.darken(0.08)` outer, `base.darken(0.04)` inner) clipped to the 40pt outer card
/// - Three uniform `1pt` concentric borders in `edgeBorderColor` (no spine stroke on asymmetric pages).
internal struct BookEdgeOverlayView: View {
    let isRightPage: Bool
    let symmetric: Bool
    let topInset: CGFloat
    let bottomInset: CGFloat
    let borderColor: Color
    let outerStripColor: Color
    let innerStripColor: Color

    static let borderRadius: CGFloat = 40
    static let lineSpacing: CGFloat = 4
    static let horizontalInset: CGFloat = 4

    var body: some View {
        Canvas { context, size in
            let yTop = topInset
            let yBottom = max(yTop + 2, size.height - bottomInset)
            let h = yBottom - yTop
            let r = min(Self.borderRadius, h * 0.5)
            let hInset = Self.horizontalInset
            let spacing = Self.lineSpacing

            // 1. Clipped darkened between-line fill strips (outermost 4pt = darken(0.08), next 4pt = darken(0.04))
            let outerLeft: CGFloat = (symmetric || !isRightPage) ? hInset : 0
            let outerRight: CGFloat = (symmetric || isRightPage) ? size.width - hInset : size.width
            let outerClipRect = CGRect(x: outerLeft, y: yTop, width: max(1, outerRight - outerLeft), height: h)
            let outerClipPath = UnevenRoundedRectangle(
                topLeadingRadius: (symmetric || !isRightPage) ? r : 0,
                bottomLeadingRadius: (symmetric || !isRightPage) ? r : 0,
                bottomTrailingRadius: (symmetric || isRightPage) ? r : 0,
                topTrailingRadius: (symmetric || isRightPage) ? r : 0,
                style: .continuous
            ).path(in: outerClipRect)

            context.drawLayer { layerCtx in
                layerCtx.clip(to: outerClipPath)
                if symmetric || isRightPage {
                    let s0 = CGRect(x: outerRight - spacing, y: yTop, width: spacing, height: h)
                    let s1 = CGRect(x: outerRight - spacing * 2, y: yTop, width: spacing, height: h)
                    layerCtx.fill(Path(s0), with: .color(outerStripColor))
                    layerCtx.fill(Path(s1), with: .color(innerStripColor))
                }
                if symmetric || !isRightPage {
                    let s0 = CGRect(x: outerLeft, y: yTop, width: spacing, height: h)
                    let s1 = CGRect(x: outerLeft + spacing, y: yTop, width: spacing, height: h)
                    layerCtx.fill(Path(s0), with: .color(outerStripColor))
                    layerCtx.fill(Path(s1), with: .color(innerStripColor))
                }
            }

            // 2. Three uniform 1pt concentric border curves at offsets [0, 4, 8]
            let strokeStyle = StrokeStyle(lineWidth: 1.0)
            for layer in 0..<3 {
                let offset = hInset + CGFloat(layer) * spacing
                if symmetric {
                    let rect = CGRect(
                        x: offset + 0.5,
                        y: yTop + 0.5,
                        width: max(1, size.width - offset * 2 - 1),
                        height: max(1, h - 1)
                    )
                    let path = Path(roundedRect: rect, cornerRadius: r, style: .continuous)
                    context.stroke(path, with: .color(borderColor), style: strokeStyle)
                } else if isRightPage {
                    // Open Top -> Right curve -> Right -> Bottom-Right curve -> Bottom (NO left spine stroke!)
                    let rightX = size.width - offset - 0.5
                    let topY = yTop + 0.5
                    let botY = yBottom - 0.5
                    let arcR = min(r, max(1, rightX), max(1, (botY - topY) * 0.5))
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: topY))
                    p.addLine(to: CGPoint(x: rightX - arcR, y: topY))
                    p.addArc(
                        center: CGPoint(x: rightX - arcR, y: topY + arcR),
                        radius: arcR,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(0),
                        clockwise: false
                    )
                    p.addLine(to: CGPoint(x: rightX, y: botY - arcR))
                    p.addArc(
                        center: CGPoint(x: rightX - arcR, y: botY - arcR),
                        radius: arcR,
                        startAngle: .degrees(0),
                        endAngle: .degrees(90),
                        clockwise: false
                    )
                    p.addLine(to: CGPoint(x: 0, y: botY))
                    context.stroke(p, with: .color(borderColor), style: strokeStyle)
                } else {
                    // Open Top -> Left curve -> Left -> Bottom-Left curve -> Bottom (NO right spine stroke!)
                    let leftX = offset + 0.5
                    let topY = yTop + 0.5
                    let botY = yBottom - 0.5
                    let arcR = min(r, max(1, size.width - leftX), max(1, (botY - topY) * 0.5))
                    var p = Path()
                    p.move(to: CGPoint(x: size.width, y: topY))
                    p.addLine(to: CGPoint(x: leftX + arcR, y: topY))
                    p.addArc(
                        center: CGPoint(x: leftX + arcR, y: topY + arcR),
                        radius: arcR,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(180),
                        clockwise: true
                    )
                    p.addLine(to: CGPoint(x: leftX, y: botY - arcR))
                    p.addArc(
                        center: CGPoint(x: leftX + arcR, y: botY - arcR),
                        radius: arcR,
                        startAngle: .degrees(180),
                        endAngle: .degrees(90),
                        clockwise: true
                    )
                    p.addLine(to: CGPoint(x: size.width, y: botY))
                    context.stroke(p, with: .color(borderColor), style: strokeStyle)
                }
            }
        }
    }
}
