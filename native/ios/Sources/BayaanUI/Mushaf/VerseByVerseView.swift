import BayaanCoreModels
import CoreGraphics
import CoreText
import SwiftUI

#if os(iOS)
import UIKit
#endif

private let defaultVerseModeBasmallah = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ"

/// Production-parity Reading List / Verse-by-Verse Mode matching `origin/develop`
/// (`components/mushaf/reading/ReadingPageView.tsx`, `SurahDivider.tsx`, `VerseItem.tsx`, `FormattedText.tsx`):
/// - Wrapped inside the Book Page Edge Decoration (`40pt` outer corner radius, 2 darkened strips,
///   3 uniform `1pt` concentric borders, `edgeBackground` backdrop) when `pageDesign == .book`.
/// - Clean top metadata row (`Surah` left, `Juz N` right in `Manrope-Regular 12pt`) & bottom page numeral.
/// - Ornamental calligraphic `SurahDivider` (`quran-common.ttf` U+E000 + `surah-name-qcf.ttf`) + Basmala.
/// - Flat borderless verse rows directly on page paper separated by hairline bottom dividers,
///   with neutral alpha tint (`0.06` selected/search flash, `0.12` playing/zebra) only when active.
/// - Single bare `...` (`Feather more-horizontal @ms(18) @ 0.50`) + `1:1` pill + optional bookmark/note icons.
/// - Digital Khatt Arabic text (`26pt` default) with single crisp `#06151C` ayah rosette (`U+06DD` + digits).
/// - `18pt Manrope-Regular` translation with interactive blue `#3498db` superscript footnotes `[1]`, `[2]`
///   + expandable footnote panel, and sentence-case italic attribution (`@ms(11) @ 0.60`) BELOW translation.
/// - Unnumbered Fatiha Basmala (`1:0` in Warsh/Qalun/Al-Duri/Al-Susi) contract preserved 1:1.
public struct VerseByVerseView: View {
    public let store: MushafReaderStore
    /// Verse the reader is reciting to the app. It is lit and followed in the player's place.
    public let recitedVerse: VerseKey?
    /// Latest jump to a surah, `nil` once the reader has gone elsewhere.
    public let surahJump: ReadingListSurahJump?
    @State private var loader = ReadingListRowLoader()

    public init(
        store: MushafReaderStore,
        recitedVerse: VerseKey? = nil,
        surahJump: ReadingListSurahJump? = nil
    ) {
        self.store = store
        self.recitedVerse = recitedVerse
        self.surahJump = surahJump
    }

    public var body: some View {
        let key = contentKey
        surface
            .onAppear {
                load(key)
            }
            .onChange(of: key) { _, next in
                load(next)
            }
            .onChange(of: store.currentPage) { _, _ in
                loadSurroundingPagesIfPaged()
            }
            .onChange(of: store.isVerticalScroll) { _, _ in
                loadSurroundingPagesIfPaged()
            }
            .onDisappear {
                loader.stop()
            }
    }

    /// Sideways, one mushaf page at a time, or one continuous list, as Scroll Direction says.
    @ViewBuilder
    private var surface: some View {
        if store.isVerticalScroll {
            ReadingListSurfaceView(
                store: store,
                loader: loader,
                fixedPage: nil,
                recitedVerse: recitedVerse,
                surahJump: surahJump
            )
        } else {
            #if os(iOS)
            ReadingListPager(
                store: store,
                loader: loader,
                currentPage: store.currentPage,
                totalPages: store.totalPages,
                recitedVerse: recitedVerse
            )
            .ignoresSafeArea()
            #else
            ReadingListSurfaceView(
                store: store,
                loader: loader,
                fixedPage: store.currentPage,
                recitedVerse: recitedVerse
            )
            .id(store.currentPage)
            #endif
        }
    }

    private var contentKey: ReadingListContentKey {
        // The app language is not observable. The store replaces these rows when it changes, and
        // reading them here has the key worked out again then.
        _ = store.verseByVerseItems
        let isHafs = store.rewayah == .hafs
        let selectedIds = store.selectedTranslationIds
        return ReadingListContentKey(
            script: store.script,
            rewayah: store.rewayah,
            totalPages: store.totalPages,
            isDark: store.themeSpec.isDark,
            tajweedEnabled: store.effectiveTajweedEnabled,
            showThemes: store.showThemes,
            translationIds: selectedIds.isEmpty ? ["saheeh"] : selectedIds,
            language: store.language,
            showTransliteration: isHafs && (store.wbwShowTransliteration || store.showTransliterationInVerseMode),
            showInlineWords: store.wbwInlineEnabled,
            showRewayahDiffs: store.effectiveRewayahDiffsEnabled
        )
    }

    private func load(_ key: ReadingListContentKey) {
        guard let dataSource = store.dataSource else { return }
        let radius = store.isVerticalScroll ? ReadingListSurfaceView.continuousPageRadius : 1
        let near = ReadingListPaging.wantedPages(
            around: store.currentPage,
            radius: radius,
            totalPages: store.totalPages
        )
        let engine = store.engine
        loader.configure(key: key) { page, key, canceller in
            ReadingListRowBuilder.content(
                page: page,
                key: key,
                dataSource: dataSource,
                canceller: canceller,
                pageLayout: { try? engine.loadPage(script: key.script, rewayah: key.rewayah, pageNumber: $0) },
                verseUnits: { (try? engine.rewayahVerseUnitsForSurah(rewayah: key.rewayah, surah: $0)) ?? [] }
            )
        }
        loader.focus(on: store.currentPage, radius: radius, totalPages: store.totalPages)
        // Pages further off still have the rows of the earlier settings.
        loader.prune { near.contains($0) }
    }

    private func loadSurroundingPagesIfPaged() {
        guard !store.isVerticalScroll else { return }
        let page = store.currentPage
        loader.focus(on: page, radius: 1, totalPages: store.totalPages)
        loader.prune { abs(Int($0) - Int(page)) <= 3 }
    }

    /// Non-breaking joiner gluing the ayah-end rosette (`U+06DD` + digits) to the final word so
    /// CoreText / SwiftUI line breaking never strands the medallion alone on a blank trailing line.
    nonisolated public static let ayahMedallionJoiner: String = "\u{00A0}\u{2060}"

    /// Joins Arabic verse words with ordinary spaces and glues any ayah-end medallion to the final
    /// word using `ayahMedallionJoiner` (`\u{00A0}\u{2060}`).
    nonisolated public static func joinedArabicVerseText(
        words: [String],
        ayahMedallionText: String?
    ) -> String {
        let body = words.joined(separator: " ")
        guard let medallion = ayahMedallionText, !medallion.isEmpty else { return body }
        return body.isEmpty ? medallion : "\(body)\(ayahMedallionJoiner)\(medallion)"
    }

    /// Matches Mushaf typography (`shaper.rs:1727`, `decorations.rs:579`, `SkiaLine.tsx:138`):
    /// Pages 1–2 (Al-Fatihah and Al-Baqarah) render a compact natural centered Basmalah rather
    /// than the wide kashida-stretched `basm=1` calligraphic form used on Surahs 3–114.
    nonisolated public static func shouldUseBasmOpentypeFeature(pageNumber: UInt16, surahId: UInt16) -> Bool {
        pageNumber > 2 && surahId != 2
    }

    /// Resolves the Reading List row identifier holding the Hafs verse `verseKey` (including merged Rewayah
    /// units whose `hafsKeys` contain it, while excluding the unnumbered Fatiha Basmala `1:0`). A row's id is
    /// in the shown rewayah's numbering and must not be compared with it: Warsh row `2:2` is Hafs 2:3.
    nonisolated public static func targetRowId(
        for verseKey: VerseKey,
        in rows: [VerseByVerseRowItem]
    ) -> String? {
        if let exact = rows.first(where: {
            !$0.isUnnumberedBasmala && $0.verseKey == verseKey
        }) {
            return exact.id
        }
        if let merged = rows.first(where: {
            !$0.isUnnumberedBasmala && $0.hafsKeys.contains(verseKey)
        }) {
            return merged.id
        }
        return nil
    }
}

/// One mushaf page of the reading list, or the continuous list when `fixedPage` is `nil`.
struct ReadingListSurfaceView: View {
    /// Pages the continuous list keeps loaded on either side of the reader. On an iPad a page of short
    /// verses fills less than the screen, so a few more are needed for a fast scroll not to run out.
    nonisolated static let continuousPageRadius = 4

    @Bindable var store: MushafReaderStore
    let loader: ReadingListRowLoader
    let fixedPage: UInt16?
    let recitedVerse: VerseKey?
    /// Only for the continuous list; a single page opens at its top, as in RN `main.tsx` `navigateToSurah`.
    let surahJump: ReadingListSurahJump?
    @State private var expandedFootnote: ExpandedFootnote?

    private struct ExpandedFootnote: Equatable {
        let rowId: String
        let editionId: String
        let footnoteId: String
        let number: String
        let text: String
    }

    init(
        store: MushafReaderStore,
        loader: ReadingListRowLoader,
        fixedPage: UInt16?,
        recitedVerse: VerseKey? = nil,
        surahJump: ReadingListSurahJump? = nil
    ) {
        self.store = store
        self.loader = loader
        self.fixedPage = fixedPage
        self.recitedVerse = recitedVerse
        self.surahJump = surahJump
    }

    private var page: UInt16 { fixedPage ?? store.currentPage }
    private var pageRows: [VerseByVerseRowItem] { loader.rows(on: page) }
    private var recitation: ReadingListRecitation {
        ReadingListRecitation(store: store, recitedVerse: recitedVerse)
    }
    private var rowBands: ReadingListBands {
        ReadingListBands(store: store, recitedVerse: recitedVerse, rows: loader.pages.values.flatMap(\.rows))
    }
    private var isBook: Bool { store.pageDesign == .book }
    private var isRightPage: Bool { page % 2 == 1 }

    private var activeLanguage: LanguageCode {
        store.language
    }

    private var isRTL: Bool {
        store.engine.isLanguageRTL(activeLanguage)
    }

    private func t(_ key: String, fallbackEn: String, fallbackAr: String) -> String {
        let val = store.engine.translateLocalized(key, localizeDigits: true)
        if !val.isEmpty && val != key { return val }
        return isRTL ? fallbackAr : fallbackEn
    }

    private func t(
        _ key: String,
        params: [TranslationParam],
        fallbackEn: String,
        fallbackAr: String
    ) -> String {
        let val = store.engine.translateWithLocalized(
            key: key,
            params: params,
            localizeDigits: true
        )
        if !val.isEmpty && val != key { return val }
        return isRTL ? fallbackAr : fallbackEn
    }

    private func localizedDigits(_ text: String) -> String {
        store.engine.localizeDigits(language: activeLanguage, text: text)
    }

    private var surahLabel: String {
        if isRTL {
            if let layout = store.loadedPages[page] {
                var seen: Set<UInt16> = []
                var arabicNames: [String] = []
                for line in layout.lines where line.lineType == .surahName {
                    if let sId = line.surahNumber, sId >= 1, sId <= 114, seen.insert(sId).inserted {
                        if let meta = store.surahs.first(where: { $0.id == sId }), !meta.nameArabic.isEmpty {
                            arabicNames.append(meta.nameArabic)
                        }
                    }
                }
                if !arabicNames.isEmpty {
                    return arabicNames.joined(separator: " · ")
                }
            }
            if let primary = MushafMetadata.primarySurahForPage(
                page,
                surahs: store.surahs,
                script: store.script
            ), !primary.nameArabic.isEmpty {
                return primary.nameArabic
            }
            if let decAr = store.pageDecorations[page]?.primarySurahNameAr, !decAr.isEmpty {
                return decAr
            }
            return t("common:terms.quran", fallbackEn: "Al-Quran", fallbackAr: "القرآن")
        }
        let resolved = MushafMetadata.surahLabelForPage(
            page,
            layout: store.loadedPages[page],
            surahs: store.surahs,
            script: store.script
        )
        if !resolved.isEmpty { return resolved }
        return store.pageDecorations[page]?.primarySurahNameEn ?? "Al-Quran"
    }

    private var juzLabel: String {
        // Not the page's own juz number: that is the juz of its first verse.
        let juz = MushafMetadata.juzForPage(page, script: store.script)
        return t(
            "common:labels.juzNumber",
            params: [TranslationParam(key: "number", value: "\(juz)")],
            fallbackEn: "Juz \(juz)",
            fallbackAr: "الجزء \(localizedDigits("\(juz)"))"
        )
    }

    private struct WindowMetrics {
        let size: CGSize
        let safeTop: CGFloat
        let safeBottom: CGFloat
        let isTablet: Bool
    }

    private func resolvedWindowMetrics(fallbackSize: CGSize) -> WindowMetrics {
        #if os(iOS)
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
        let winSize = window?.bounds.size ?? scene?.screen.bounds.size ?? fallbackSize
        let insets = window?.safeAreaInsets ?? .zero
        return WindowMetrics(
            size: (winSize.width > 0 && winSize.height > 0) ? winSize : fallbackSize,
            safeTop: insets.top,
            safeBottom: insets.bottom,
            isTablet: UIDevice.current.userInterfaceIdiom == .pad
        )
        #else
        return WindowMetrics(size: fallbackSize, safeTop: 0, safeBottom: 0, isTablet: false)
        #endif
    }

    var body: some View {
        if fixedPage == nil {
            continuousBody
        } else {
            pageBody
        }
    }

    /// RN `ContinuousListView.tsx`: the verses on the plain paper, without page cards or page numbers.
    private var continuousBody: some View {
        let theme = store.themeSpec
        let pageColor = theme.pageSurface(isBookLayout: false)
        let bands = rowBands
        return GeometryReader { geo in
            let size = geo.size
            let win = resolvedWindowMetrics(fallbackSize: size)
            let globalFrame = geo.frame(in: .global)
            let topPad = max(8, win.safeTop + BayaanScale.vs(60) - max(0, globalFrame.minY))
            let bottomGap = max(0, win.size.height - globalFrame.maxY)
            let bottomPad = max(24, win.safeBottom + BayaanScale.vs(80) - bottomGap)
            let horizontalPad = max(BayaanScale.ms(8), (size.width - 680) * 0.5)
            let contentWidth = max(120, size.width - horizontalPad * 2)
            ZStack {
                pageColor.ignoresSafeArea()
                ReadingListContinuousScroll(
                    store: store,
                    loader: loader,
                    recitedVerse: recitedVerse,
                    surahJump: surahJump,
                    topPad: topPad,
                    bottomPad: bottomPad,
                    horizontalPad: horizontalPad
                ) { page, row in
                    listRow(row, on: page, contentItemWidth: contentWidth, bands: bands)
                }
                edgeScrim(pageCardColor: pageColor, isDark: theme.isDark, topPad: topPad, bottomPad: bottomPad)
            }
            .frame(width: size.width, height: size.height)
            .environment(\.layoutDirection, .leftToRight)
        }
        .ignoresSafeArea()
    }

    private func edgeScrim(
        pageCardColor: Color,
        isDark: Bool,
        topPad: CGFloat,
        bottomPad: CGFloat
    ) -> some View {
        readingListEdgeScrim(pageCardColor: pageCardColor, isDark: isDark, topPad: topPad, bottomPad: bottomPad)
            .opacity(store.isChromeVisible && !store.isSearchMode ? 1 : 0)
            .animation(.easeInOut(duration: 0.30), value: store.isChromeVisible)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var pageBody: some View {
        let theme = store.themeSpec
        let outerBg = isBook ? theme.edgeBackground : theme.background
        let pageCardColor = theme.pageSurface(isBookLayout: isBook)

        GeometryReader { geo in
            let size = geo.size
            let win = resolvedWindowMetrics(fallbackSize: size)
            let globalFrame = geo.frame(in: .global)
            let globalMinY = max(0, globalFrame.minY)
            let bottomGapToWindow = max(0, win.size.height - globalFrame.maxY)

            let compact = win.size.height < 700
            let windowPaddingTop: CGFloat = win.isTablet ? max(win.safeTop, 8) + 110 : (compact ? 95 : 130)
            let windowPaddingBottom: CGFloat = win.isTablet ? max(win.safeBottom, 8) + 74 : (compact ? 70 : 100)

            let bookAnchor = max(win.safeTop, win.isTablet ? 12 : 0)
            let bookTopInset = max(0, bookAnchor - globalMinY)
            let bookBottomInset = max(0, bookAnchor - bottomGapToWindow)

            let bookContentPad = BayaanScale.ms(12)
            let readingColumnMax: CGFloat = 680
            let sheetWidth = min(size.width, readingColumnMax + (bookContentPad + 4) * 2)
            let symmetricEdges = sheetWidth < size.width - 1
            let cardLeftInset: CGFloat = isBook && (symmetricEdges || !isRightPage) ? 4 : 0
            let cardRightInset: CGFloat = isBook && (symmetricEdges || isRightPage) ? 4 : 0
            let leftCornerR: CGFloat = isBook && (symmetricEdges || !isRightPage) ? 40 : 0
            let rightCornerR: CGFloat = isBook && (symmetricEdges || isRightPage) ? 40 : 0

            let scrollTopPadding: CGFloat = {
                if isBook {
                    let windowMetaTop = windowPaddingTop - 30
                    let cardWindowTop = max(globalMinY, bookAnchor)
                    return max(8, windowMetaTop - cardWindowTop)
                } else {
                    return max(8, (windowPaddingTop - 30) - globalMinY)
                }
            }()
            let scrollBottomPadding: CGFloat = {
                if isBook {
                    return max(24, windowPaddingBottom - bookAnchor)
                } else {
                    return max(24, windowPaddingBottom - bottomGapToWindow)
                }
            }()

            let cardWidth = max(120, sheetWidth - cardLeftInset - cardRightInset)
            let horizontalPad = isBook ? bookContentPad : max(16, (size.width - readingColumnMax) * 0.5)
            let contentItemWidth = max(120, (isBook ? cardWidth : size.width) - horizontalPad * 2)

            ZStack {
                outerBg.ignoresSafeArea()

                if isBook {
                    ZStack {
                        UnevenRoundedRectangle(
                            topLeadingRadius: leftCornerR,
                            bottomLeadingRadius: leftCornerR,
                            bottomTrailingRadius: rightCornerR,
                            topTrailingRadius: rightCornerR,
                            style: .continuous
                        )
                        .fill(pageCardColor)
                        .overlay {
                            ZStack {
                                scrollBody(
                                    theme: theme,
                                    contentItemWidth: contentItemWidth,
                                    horizontalPad: horizontalPad,
                                    topPad: scrollTopPadding,
                                    bottomPad: scrollBottomPadding
                                )

                                // Reference frosted top & bottom scroll-edge gradient scrim behind floating chrome
                                edgeScrim(
                                    pageCardColor: pageCardColor,
                                    isDark: theme.isDark,
                                    topPad: scrollTopPadding,
                                    bottomPad: scrollBottomPadding
                                )
                            }
                        }
                        .clipShape(
                            UnevenRoundedRectangle(
                                topLeadingRadius: leftCornerR,
                                bottomLeadingRadius: leftCornerR,
                                bottomTrailingRadius: rightCornerR,
                                topTrailingRadius: rightCornerR,
                                style: .continuous
                            )
                        )
                        .padding(.leading, cardLeftInset)
                        .padding(.trailing, cardRightInset)
                        .padding(.top, bookTopInset)
                        .padding(.bottom, bookBottomInset)

                        BookEdgeOverlayView(
                            isRightPage: isRightPage,
                            symmetric: symmetricEdges,
                            topInset: bookTopInset,
                            bottomInset: bookBottomInset,
                            borderColor: theme.edgeBorderColor,
                            outerStripColor: theme.bookEdgeOuterStripColor,
                            innerStripColor: theme.bookEdgeInnerStripColor
                        )
                        .allowsHitTesting(false)
                    }
                    .frame(width: sheetWidth, height: size.height)
                } else {
                    ZStack {
                        scrollBody(
                            theme: theme,
                            contentItemWidth: contentItemWidth,
                            horizontalPad: horizontalPad,
                            topPad: scrollTopPadding,
                            bottomPad: scrollBottomPadding
                        )

                        edgeScrim(
                            pageCardColor: pageCardColor,
                            isDark: theme.isDark,
                            topPad: scrollTopPadding,
                            bottomPad: scrollBottomPadding
                        )
                    }
                    .background(pageCardColor.ignoresSafeArea())
                }
            }
            .frame(width: size.width, height: size.height)
            .environment(\.layoutDirection, .leftToRight)
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func readingListEdgeScrim(
        pageCardColor: Color,
        isDark: Bool,
        topPad: CGFloat,
        bottomPad: CGFloat
    ) -> some View {
        // Matches iOS 26 UINavigationBar/UIToolbar scroll-edge frosting in `int_04` & `m2_15`:
        // opaque fade directly behind floating nav pills (`0..topPad`), soft `0.17/0.22` feather
        // over the metadata row, tapering to `0.0` cleanly above the Surah Header.
        let metaAlpha: Double = isDark ? 0.22 : 0.17
        let topScrimHeight = topPad + 24
        let bottomScrimHeight = bottomPad + 22

        VStack(spacing: 0) {
            LinearGradient(
                stops: [
                    .init(color: pageCardColor.opacity(0.95), location: 0.0),
                    .init(color: pageCardColor.opacity(0.75), location: 0.48),
                    .init(color: pageCardColor.opacity(metaAlpha), location: 0.66),
                    .init(color: pageCardColor.opacity(0.0), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: topScrimHeight)

            Spacer(minLength: 0)

            LinearGradient(
                stops: [
                    .init(color: pageCardColor.opacity(0.0), location: 0.0),
                    .init(color: pageCardColor.opacity(0.35), location: 0.55),
                    .init(color: pageCardColor.opacity(0.92), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: bottomScrimHeight)
        }
    }

    private static let topScrollAnchorId = "reading_list_top_anchor"

    private func scrollBody(
        theme: MushafReadingThemeSpec,
        contentItemWidth: CGFloat,
        horizontalPad: CGFloat,
        topPad: CGFloat,
        bottomPad: CGFloat
    ) -> some View {
        let bands = rowBands
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                // Use eager `VStack` instead of `LazyVStack` because each Mushaf page contains
                // at most ~35 verses (median ~10): `LazyVStack` with `UIViewRepresentable` Arabic
                // rows can under-estimate `contentSize` on live Classic -> List switch and clamp
                // scrolling before reaching bottom verses & the page number (`RE-12`).
                VStack(spacing: 0) {
                    Color.clear
                        .frame(height: 0)
                        .id(Self.topScrollAnchorId)

                    // Top metadata row (`ReadingPageView.tsx:511-522`): Surah left, Juz right.
                    // Fade out cleanly while the floating top chrome pills are visible so the static
                    // header never collides behind the `<` Back / `[Share | Settings]` glass pills (`RC-07`).
                    let isFloatingChromeShown = store.isChromeVisible && !store.isSearchMode
                    HStack {
                        Text(surahLabel)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        Text(juzLabel)
                            .lineLimit(1)
                    }
                    .font(BayaanFont.ui(size: 12, weight: .regular, language: activeLanguage))
                    .foregroundStyle(theme.textSecondary)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 8)
                    .opacity(isFloatingChromeShown ? 0 : 1)
                    .animation(.easeInOut(duration: 0.22), value: isFloatingChromeShown)
                    .allowsHitTesting(false)

                    ForEach(pageRows) { row in
                        listRow(row, on: page, contentItemWidth: contentItemWidth, bands: bands)
                            .id(row.id)
                    }

                    // Bottom page number (`ReadingPageView.tsx` `styles.pageNumber`)
                    Text(localizedDigits("\(page)"))
                        .font(BayaanFont.ui(size: 12, weight: .regular, language: activeLanguage))
                        .foregroundStyle(theme.textSecondary)
                        .padding(.top, 12)
                        .accessibilityIdentifier("reading_list_page_number")
                }
                .padding(.horizontal, horizontalPad)
            }
            // Use `contentMargins` (iOS 17+) instead of inner top/bottom padding so `ScrollViewReader.scrollTo`
            // always preserves full top floating-header clearance (`[F-12]`, preventing Al-Baqarah clipping).
            .contentMargins(.top, topPad, for: .scrollContent)
            .contentMargins(.bottom, bottomPad, for: .scrollContent)
            .accessibilityIdentifier("reading_list_scroll")
            .contentShape(Rectangle())
            .onTapGesture {
                store.toggleImmersive()
            }
            .onAppear {
                scrollToStart(using: proxy)
            }
            .onChange(of: recitation) { old, next in
                // A take that ends leaves the page where it is, unless the player is reciting.
                guard next.isReader || !old.isReader || store.isAudioPlaying else { return }
                scrollToRecitation(next, using: proxy)
            }
            .onChange(of: store.searchHighlightedVerse) { _, nextKey in
                scrollToTargetIfLoaded(nextKey, using: proxy)
            }
            .onChange(of: store.searchHighlightNonce) { _, _ in
                scrollToTargetIfLoaded(store.searchHighlightedVerse, using: proxy)
            }
            .onChange(of: pageRows.map(\.id)) { _, _ in
                scrollToStart(using: proxy)
            }
        }
    }

    private func listRow(
        _ row: VerseByVerseRowItem,
        on page: UInt16,
        contentItemWidth: CGFloat,
        bands: ReadingListBands
    ) -> some View {
        let content = loader.pages[page]
        let translationKeys = content?.translationKeys[row.rowKey] ?? row.hafsKeys
        let mushafTexts = content?.wordMushafTexts[row.rowKey] ?? [:]
        let wordsAreCut = content?.cutWordRows.contains(row.rowKey) ?? false
        let rowWidth = max(120, contentItemWidth - BayaanScale.ms(8) * 2)
        return VStack(spacing: 0) {
            if row.isSurahStart {
                surahHeaderSection(
                    surahId: row.verseKey.surah,
                    pageNumber: page,
                    width: contentItemWidth,
                    showBismillah: row.showBismillah,
                    basmalaText: row.basmalaText
                )
            }
            if row.isUnnumberedBasmala {
                unnumberedBasmalaRow(
                    row: row,
                    availableWidth: rowWidth,
                    rewayahMarks: content?.rewayahMarks ?? [:],
                    translationKeys: translationKeys,
                    mushafTexts: mushafTexts,
                    wordsAreCut: wordsAreCut
                )
            } else {
                verseRow(
                    row: row,
                    availableWidth: rowWidth,
                    bands: bands,
                    rewayahMarks: content?.rewayahMarks ?? [:],
                    translationKeys: translationKeys,
                    mushafTexts: mushafTexts,
                    wordTajweedSpans: content?.wordTajweedSpans[row.rowKey] ?? [:],
                    wordsAreCut: wordsAreCut
                )
            }
        }
    }

    /// What a freshly shown page scrolls to: the search result, else the recitation.
    private func scrollToStart(using proxy: ScrollViewProxy) {
        if let verse = store.searchHighlightedVerse {
            scrollToTargetIfLoaded(verse, using: proxy)
        } else {
            scrollToRecitation(recitation, using: proxy)
        }
    }

    private func scrollToRecitation(_ recitation: ReadingListRecitation, using proxy: ScrollViewProxy) {
        let rows = pageRows
        let band = recitation.band(rows: loader.pages.values.flatMap(\.rows), store: store)
        let index = ReadingListTargets.followedRowIndex(in: rows, band: band, verse: recitation.verse)
        scroll(toRow: index.map { rows[$0].id }, using: proxy)
    }

    private func scrollToTargetIfLoaded(_ target: VerseKey?, using proxy: ScrollViewProxy) {
        let rowId = target.flatMap { VerseByVerseView.targetRowId(for: $0, in: pageRows) }
        scroll(toRow: rowId, using: proxy)
    }

    private func scroll(toRow rowId: String?, using proxy: ScrollViewProxy) {
        guard let rowId else { return }
        // When targeting the page's very first row (e.g. QuickJump `2:1` on Al-Baqarah), anchor cleanly
        // at the top of the page above the metadata row & Surah Header so the header is never clipped
        // behind the top floating nav bar (`[F-12]`).
        if rowId == pageRows.first?.id {
            proxy.scrollTo(Self.topScrollAnchorId, anchor: .top)
            return
        }
        withAnimation(.easeInOut(duration: 0.25)) {
            proxy.scrollTo(rowId, anchor: .top)
        }
    }

    // MARK: - Ornamental Calligraphic SurahDivider & `basm=1` Basmala (`SurahDivider.tsx` + `BasmalaHeader.tsx` 1:1)

    @ViewBuilder
    private func surahHeaderSection(
        surahId: UInt16,
        pageNumber: UInt16,
        width: CGFloat,
        showBismillah: Bool,
        basmalaText: String?
    ) -> some View {
        let theme = store.themeSpec

        VStack(spacing: 0) {
            ReadingSurahDividerView(
                surahNumber: surahId,
                width: width,
                dividerColor: theme.textSecondary,
                nameColor: theme.text,
                fallbackLabel: t(
                    "common:labels.surahNumber",
                    params: [TranslationParam(key: "number", value: "\(surahId)")],
                    fallbackEn: "Surah \(surahId)",
                    fallbackAr: "سورة \(localizedDigits("\(surahId)"))"
                ),
                accessibilityName: surahName(surahId),
                language: activeLanguage
            )
            .padding(.vertical, BayaanScale.vs(4))

            if showBismillah {
                basmalaHeader(surahId: surahId, pageNumber: pageNumber, width: width, basmalaText: basmalaText)
            }
        }
    }

    private func surahName(_ surahId: UInt16) -> String? {
        let meta = store.surahs.first { $0.id == surahId }
        let name = isRTL ? meta?.nameArabic : meta?.name
        return name?.isEmpty == false ? name : nil
    }

    private func basmalaHeader(
        surahId: UInt16,
        pageNumber: UInt16,
        width: CGFloat,
        basmalaText: String?
    ) -> some View {
        let theme = store.themeSpec
        let shown = basmalaText ?? defaultVerseModeBasmallah
        // Some Hafs sources spell it with a tatweel. The colours are placed in the spelling without one, as
        // RN draws it (`BASMALLAH_TEXT`).
        let isHafsSpelling = DigitalKhattBasmalaGlyphs.isCanonicalHafsBasmala(shown)
        let text = isHafsSpelling ? defaultVerseModeBasmallah : shown
        // Lit while the recitation is in it, as a recited verse is.
        let isRecited = store.playingBasmalaSurah == surahId

        return ReadingBasmalaHeaderView(
            text: text,
            fontFilename: BayaanSurahHeaderGlyphs.fontFilename(for: store.renderer, rewayah: store.rewayah),
            fontSize: BayaanScale.ms(26),
            width: width,
            textColor: theme.text,
            inks: basmalaInks(text: text, isHafsSpelling: isHafsSpelling),
            arabicTextWeight: store.arabicTextWeight,
            useBasmFeature: VerseByVerseView.shouldUseBasmOpentypeFeature(
                pageNumber: pageNumber,
                surahId: surahId
            )
        )
        .background(
            isRecited ? theme.text.opacity(0.12) : Color.clear,
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
        )
    }

    /// Tajweed colours (Hafs only), then the name of Allah over them.
    private func basmalaInks(text: String, isHafsSpelling: Bool) -> [ReadingBasmalaInk] {
        let isDark = store.themeSpec.isDark
        var inks: [ReadingBasmalaInk] = []
        if store.rewayah == .hafs && isHafsSpelling {
            for span in store.rustSampleTajweedSpans(text: text, darkMode: isDark) where span.endChar > span.startChar {
                let color = TajweedRule.fromRuleKey(span.ruleKey)?.color(isDarkMode: isDark)
                    ?? Color(argb: span.colorArgb)
                inks.append(ReadingBasmalaInk(range: Int(span.startChar)..<Int(span.endChar), ink: color))
            }
        }
        if store.allahNameHighlightEnabled, let name = ReadingListBasmala.divineName(in: text) {
            inks.append(ReadingBasmalaInk(range: name, ink: store.allahNamePalette.color(isDark: isDark)))
        }
        return inks
    }

    // MARK: - Unnumbered Fatiha Basmala Row (`1:0` in Warsh/Qalun/Al-Duri/Al-Susi)

    @ViewBuilder
    private func unnumberedBasmalaRow(
        row: VerseByVerseRowItem,
        availableWidth: CGFloat,
        rewayahMarks: [UInt32: ReadingListRewayahMark],
        translationKeys: [VerseKey],
        mushafTexts: [VerseKey: [UInt16: String]],
        wordsAreCut: Bool
    ) -> some View {
        let theme = store.themeSpec
        let arabicSize = BayaanScale.ms(26) * CGFloat(min(max(0.75, store.fontScale), 1.8))
        let wordTokens = interactiveWordTokens(for: row, rewayahMarks: rewayahMarks)
        let fontFilename = BayaanSurahHeaderGlyphs.fontFilename(for: store.renderer, rewayah: store.rewayah)

        VStack(alignment: .center, spacing: 0) {
            if ReadingListTargets.showsWordGrid(inlineWords: store.wbwInlineEnabled, row: row) {
                wordByWord(row: row, wordsAreCut: wordsAreCut, mushafTexts: mushafTexts) { tapped in
                    store.openWordStudyFromReadingList(
                        verseKey: tapped.verseKey,
                        wordPosition: tapped.position,
                        isUnnumberedBasmala: true
                    )
                }
                .accessibilityIdentifier("reading_list_basmala_wbw_grid")
            } else {
                ReadingListArabicTextView(
                    words: wordTokens.map { token in
                        ReadingListArabicWord(
                            text: token.text,
                            isKaraoke: false,
                            tajweedSpans: [],
                            allahSpans: token.allahSpans,
                            rewayahMark: token.rewayahMark
                        )
                    },
                    ayahMedallionText: nil,
                    fontFilename: fontFilename,
                    fontSize: arabicSize,
                    availableWidth: availableWidth,
                    isCentered: true,
                    textColor: theme.text,
                    karaokeFillColor: theme.activeWordFill,
                    divineNameColor: store.allahNamePalette.color(isDark: theme.isDark),
                    isDark: theme.isDark,
                    tajweedEnabled: false,
                    highlightDivineNames: store.allahNameHighlightEnabled,
                    arabicTextWeight: store.arabicTextWeight,
                    onTap: {
                        store.toggleImmersive()
                    },
                    // The unnumbered basmala is no verse: it has no actions (RN `VerseItem.tsx`).
                    onLongPress: nil
                )
                .frame(maxWidth: .infinity)
            }

            // It has the translation of a Hafs verse that no verse of the rewayah holds.
            translationStack(of: row, ownedKeys: translationKeys)
        }
        .padding(.horizontal, BayaanScale.ms(8))
        .padding(.vertical, BayaanScale.vs(12))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.edgeBorderColor.opacity(0.55))
                .frame(height: 0.5)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            store.toggleImmersive()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reading_list_unnumbered_basmala")
    }

    /// Word study of a word in `row`, naming the row's own verse: Warsh 1:6 and 1:7 are both parts of Hafs 1:7.
    private func openWordStudy(verseKey: VerseKey, wordPosition: UInt16, in row: VerseByVerseRowItem) {
        store.selectedHit = SelectedVerseHit(
            verseKey: verseKey,
            wordPosition: wordPosition,
            initialScreen: .words,
            wordStudyOnly: false,
            unitKeys: row.unitKey.map { [$0] } ?? [],
            hafsKeys: row.hafsKeys,
            rangeLabel: row.displayVerseLabel
        )
    }

    // MARK: - Word by Word

    /// The words with their glosses in place of the verse line, one grid for each Hafs verse of the row.
    private func wordByWord(
        row: VerseByVerseRowItem,
        wordsAreCut: Bool,
        timedVerse: VerseKey? = nil,
        mushafTexts: [VerseKey: [UInt16: String]] = [:],
        tajweedSpans: [UInt16: [LineTajweedSpanModel]] = [:],
        onWordPress: @escaping (WbwWord) -> Void
    ) -> some View {
        // The mushaf face, size, Text Thickness and Allah-name colour of the verse line it stands for.
        let style = StudyArabicStyle(
            fontScale: store.fontScale,
            weight: store.arabicTextWeight,
            renderer: store.renderer,
            divineNames: store.allahNameHighlightEnabled ? store.allahNamePalette : nil
        )
        let allahNames = store.dataSource as? any VerseTextAllahNameSource
        return VStack(alignment: isRTL ? .trailing : .leading, spacing: 6) {
            ForEach(ReadingListWordGrid.grids(of: row.wbwWords)) { grid in
                if store.rewayah != .hafs {
                    wordByWordNotice(
                        grid.verseKey,
                        namesVerse: ReadingListTargets.noticeNamesHafsVerse(
                            grid.verseKey, row: row, wordsAreCut: wordsAreCut
                        )
                    )
                }
                HafsWordGridView(
                    words: grid.words,
                    selectedWordPosition: grid.verseKey == timedVerse ? store.activeWordPosition : nil,
                    themeSpec: store.themeSpec,
                    language: store.language,
                    showTranslation: store.wbwShowTranslation,
                    showTransliteration: store.rewayah == .hafs && store.wbwShowTransliteration,
                    tajweedEnabled: store.effectiveTajweedEnabled,
                    tajweedSpansByPosition: tajweedSpans,
                    arabicStyle: style,
                    divineNamePositions: style.divineNamePositions(in: grid.words, source: allahNames),
                    mushafTexts: mushafTexts[grid.verseKey] ?? [:],
                    selectOnTap: false,
                    onTapBackground: {
                        store.toggleImmersive()
                    },
                    onWordPress: onWordPress
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: isRTL ? .trailing : .leading)
    }

    private func wordByWordNotice(_ verse: VerseKey, namesVerse: Bool) -> some View {
        let theme = store.themeSpec
        let notice = t(
            "player:verse.wbwHafsNotice",
            fallbackEn: "Word-by-word shown in Hafs",
            fallbackAr: "يُعرض كلمة بكلمة وفق رواية حفص"
        )
        return Text(namesVerse ? "\(notice) \(localizedDigits(verse.keyString))" : notice)
            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: activeLanguage))
            .foregroundStyle(theme.textSecondary.opacity(0.8))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(theme.pillBackground, in: Capsule())
    }

    // MARK: - Flat Borderless Verse Row (`VerseItem.tsx` 1:1)

    @ViewBuilder
    private func verseRow(
        row: VerseByVerseRowItem,
        availableWidth: CGFloat,
        bands: ReadingListBands,
        rewayahMarks: [UInt32: ReadingListRewayahMark],
        translationKeys: [VerseKey],
        mushafTexts: [VerseKey: [UInt16: String]],
        wordTajweedSpans: [UInt16: [LineTajweedSpanModel]],
        wordsAreCut: Bool
    ) -> some View {
        let theme = store.themeSpec
        let isPlaying = ReadingListTargets.isLit(row, in: bands.recited)
        // The word timing is the player's, not the reader's.
        let timedVerse = isPlaying ? bands.timedVerse : nil
        let isSelected = ReadingListTargets.isLit(row, in: bands.selected)
        let showsWordGrid = ReadingListTargets.showsWordGrid(inlineWords: store.wbwInlineEnabled, row: row)
        // Do not paint a transient 3.5s search-flash grey box over the opening ayah of a surah at the
        // very top of the page (eliminates `int_04` `t=1.3s` timer-expiry repaint pop-in while preserving
        // mid-page search result highlighting).
        let isOpeningSurahStart = fixedPage != nil && row.isSurahStart && row.id == pageRows.first?.id
        let isSearchFlash = row.holds(store.searchHighlightedVerse) && !isOpeningSurahStart
        let isBookmarked = ReadingListTargets.isLit(row, in: bands.bookmarked)
        // The continuous list shows no themes (RN `ContinuousListView.tsx`).
        let isThemeZebra = store.showThemes && fixedPage != nil
            && (loader.pages[page]?.shadedThemeVerses.contains(row.verseKey) ?? false)
        let hasNote = bands.hasNote(row)
        let highlight = bands.highlightColor(of: row)

        // Exact `VerseItem.tsx` flat row highlight fills (transparent by default; NO grey card, NO cyan tint!)
        let rowTint: Color = {
            if isPlaying { return theme.text.opacity(0.12) }
            if isSelected { return theme.text.opacity(0.06) }
            if isSearchFlash { return theme.text.opacity(0.06) }
            if let highlight {
                return BayaanHighlightPalette.resolveCanvasColor(hexOrKey: highlight, isDark: theme.isDark)
            }
            if isBookmarked { return theme.bookmarkHighlightFill }
            if isThemeZebra { return theme.text.opacity(0.12) }
            return .clear
        }()

        VStack(alignment: .leading, spacing: 0) {
            // 1. Minimal header row (`VerseItem.tsx:716-757`): [1:1 pill] [optional bookmark/note] ... [bare ...]
            HStack(spacing: BayaanScale.ms(4)) {
                if let badge = row.displayVerseLabel {
                    Text(localizedDigits(badge))
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: activeLanguage))
                        .foregroundStyle(theme.text)
                        .padding(.horizontal, BayaanScale.ms(4))
                        .padding(.vertical, BayaanScale.ms(3))
                        .background(
                            theme.text.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
                        )
                        .accessibilityIdentifier("reading_list_badge_\(badge)")
                }

                if isBookmarked {
                    BayaanExtendedIconView(
                        .featherBookmark,
                        size: BayaanScale.ms(12),
                        color: theme.text.opacity(0.70)
                    )
                }

                if hasNote {
                    BayaanExtendedIconView(
                        .featherFileText,
                        size: BayaanScale.ms(12),
                        color: theme.text.opacity(0.70)
                    )
                }

                Spacer(minLength: 8)

                // Exact `VerseItem.tsx:746-755, 936-939`: single bare Feather `more-horizontal` @ms(18) @ 0.50 alpha + padding @ms(4)
                Button {
                    openVerseActions(for: row)
                } label: {
                    BayaanExtendedIconView(
                        .featherMoreHorizontal,
                        size: BayaanScale.ms(18),
                        color: theme.text.opacity(0.50)
                    )
                    .padding(BayaanScale.ms(4))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(moreOptionsLabel)
                .accessibilityIdentifier("reading_list_options_\(row.rowKey)")
            }
            .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
            .padding(.bottom, BayaanScale.vs(6))

            // 2. The verse: word by word, or the continuous Arabic line
            if showsWordGrid {
                wordByWord(
                    row: row,
                    wordsAreCut: wordsAreCut,
                    timedVerse: timedVerse,
                    mushafTexts: mushafTexts,
                    tajweedSpans: wordTajweedSpans
                ) { tapped in
                    openWordStudy(verseKey: tapped.verseKey, wordPosition: tapped.position, in: row)
                }
            } else {
                verseLine(
                    row: row,
                    availableWidth: availableWidth,
                    timedVerse: timedVerse,
                    rewayahMarks: rewayahMarks
                )
            }

            // 3. Hafs-only transliteration, with word by word or without (`VerseItem.tsx`)
            if store.rewayah == .hafs && store.showTransliterationInVerseMode && !row.transliteration.isEmpty {
                transliterationText(of: row)
            }

            // 4. Translations
            translationStack(of: row, ownedKeys: translationKeys)
        }
        .padding(.horizontal, BayaanScale.ms(8))
        .padding(.vertical, BayaanScale.vs(12))
        .background(
            rowTint,
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.edgeBorderColor.opacity(0.55))
                .frame(height: 0.5)
        }
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.40) {
            longPressVerse(row)
        }
        .onTapGesture {
            store.toggleImmersive()
        }
    }

    // MARK: - Translations

    /// The notes of a row's divided Hafs verses, placed as RN `UnitRowTranslations` places them, verse by
    /// verse: a verse translated under an earlier row leads the row, so its note goes above the row's own
    /// translations (Warsh 11:82 ends Hafs 11:82 and holds 11:83); any other note goes below them.
    nonisolated static func sharedNotes(
        _ shared: [SharedHafsVerse],
        ownedKeys: [VerseKey]
    ) -> (above: [SharedHafsVerse], below: [SharedHafsVerse]) {
        let above = shared.filter { !ownedKeys.contains($0.hafsKey) }
        let below = shared.filter { ownedKeys.contains($0.hafsKey) }
        return (above, below)
    }

    /// The translations of the Hafs verses the row owns, with a note for each Hafs verse the rewayah
    /// divides.
    @ViewBuilder
    private func translationStack(of row: VerseByVerseRowItem, ownedKeys: [VerseKey]) -> some View {
        let isEmpty = row.translations.isEmpty && row.sharedTranslations.isEmpty
        if store.showTranslationsInVerseMode && !isEmpty {
            let notes = Self.sharedNotes(row.sharedTranslations, ownedKeys: ownedKeys)
            VStack(alignment: .leading, spacing: BayaanScale.vs(6)) {
                sharedTranslationNotes(notes.above)
                ForEach(row.translations) { trans in
                    translationEntry(trans, of: row, ownedKeys: ownedKeys)
                }
                sharedTranslationNotes(notes.below)
            }
            .padding(.top, BayaanScale.vs(8))
        }
    }

    private func sharedTranslationNotes(_ verses: [SharedHafsVerse]) -> some View {
        ForEach(verses, id: \.self) { verse in
            sharedTranslationNote(verse)
        }
    }

    private func sharedTranslationNote(_ verse: SharedHafsVerse) -> some View {
        Text(store.sharedTranslationNote(verse))
            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: activeLanguage))
            .foregroundStyle(store.themeSpec.text.opacity(0.60))
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
    }

    /// `VerseItem.tsx:861-910`, `FormattedText.tsx`: 18pt Manrope-Regular with inline clickable blue
    /// `#3498db` `[1]`,`[2]` footnote superscripts, zero extra iOS lineSpacing (`FormattedText.tsx:163`),
    /// and upright Manrope-Regular attribution below.
    @ViewBuilder
    private func translationEntry(
        _ trans: VerseTranslationModel,
        of row: VerseByVerseRowItem,
        ownedKeys: [VerseKey]
    ) -> some View {
        let theme = store.themeSpec
        let translationSize = BayaanScale.ms(store.translationFontSizePt)
        let isRtl = trans.direction == .rtl
        let resolved = resolvedTranslationContent(for: trans, keys: ownedKeys)

        VStack(alignment: isRtl ? .trailing : .leading, spacing: 0) {
            #if os(iOS)
            ReadingTranslationLabelView(
                html: resolved.html,
                baseFontSize: translationSize,
                textColor: theme.text,
                isRtl: isRtl,
                onTapFootnote: { url in
                    handleFootnoteURL(url, row: row, trans: trans, resolvedFootnotes: resolved.footnotes)
                },
                onTapBackground: {
                    store.toggleImmersive()
                },
                onLongPressRow: {
                    longPressVerse(row)
                }
            )
            .frame(maxWidth: .infinity, alignment: isRtl ? .trailing : .leading)
            #else
            let attributed = Self.buildFormattedTranslation(
                html: resolved.html,
                baseFontSize: translationSize,
                textColor: theme.text,
                rowId: row.id,
                editionId: trans.editionId
            )
            Text(attributed)
                .multilineTextAlignment(isRtl ? .trailing : .leading)
                .frame(maxWidth: .infinity, alignment: isRtl ? .trailing : .leading)
                .environment(\.layoutDirection, isRtl ? .rightToLeft : .leftToRight)
                .environment(\.openURL, OpenURLAction { url in
                    handleFootnoteURL(url, row: row, trans: trans, resolvedFootnotes: resolved.footnotes)
                    return .handled
                })
            #endif

            Text(trans.editionName)
                .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: isRtl ? .ar : .en))
                .foregroundStyle(theme.text.opacity(0.60))
                .frame(maxWidth: .infinity, alignment: isRtl ? .trailing : .leading)
                .padding(.top, BayaanScale.vs(2))
                .padding(.bottom, BayaanScale.vs(4))

            if let open = expandedFootnote,
               open.rowId == row.id,
               open.editionId == trans.editionId {
                footnoteCard(open, theme: theme, isTranslationRTL: isRtl)
            }
        }
    }

    private var moreOptionsLabel: String {
        t("player:a11y.moreOptions", fallbackEn: "More options", fallbackAr: "خيارات إضافية")
    }

    private func openVerseActions(for row: VerseByVerseRowItem) {
        store.openVerseActionsHub(
            verseKey: row.verseKey,
            rewayahUnitKeys: row.unitKey.map { [$0] } ?? [],
            hafsKeys: row.hafsKeys,
            rangeLabel: row.displayVerseLabel
        )
    }

    private func longPressVerse(_ row: VerseByVerseRowItem) {
        // The unnumbered basmala is no verse: it has no actions.
        guard !row.isUnnumberedBasmala else { return }
        #if os(iOS)
        BayaanHaptics.impact(.medium)
        #endif
        openVerseActions(for: row)
    }

    /// The source marks letters with `<u>` and `<b>`, so it is drawn as a translation is (RN `VerseItem.tsx`).
    @ViewBuilder
    private func transliterationText(of row: VerseByVerseRowItem) -> some View {
        let theme = store.themeSpec
        let size = BayaanScale.ms(store.transliterationFontSizePt)
        #if os(iOS)
        ReadingTranslationLabelView(
            html: row.transliteration,
            baseFontSize: size,
            textColor: theme.text,
            isRtl: false,
            onTapFootnote: { _ in },
            onTapBackground: {
                store.toggleImmersive()
            },
            onLongPressRow: {
                longPressVerse(row)
            }
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, BayaanScale.vs(8))
        #else
        Text(Self.buildFormattedTranslation(
            html: row.transliteration,
            baseFontSize: size,
            textColor: theme.text,
            rowId: row.id,
            editionId: "transliteration"
        ))
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, .leftToRight)
        .padding(.top, BayaanScale.vs(8))
        #endif
    }

    /// The continuous RTL Digital Khatt line of a verse row (`SkiaVerseText` 1:1 natural spacing +
    /// DisableAll metrics).
    private func verseLine(
        row: VerseByVerseRowItem,
        availableWidth: CGFloat,
        timedVerse: VerseKey?,
        rewayahMarks: [UInt32: ReadingListRewayahMark]
    ) -> some View {
        let theme = store.themeSpec
        let arabicSize = BayaanScale.ms(26) * CGFloat(min(max(0.75, store.fontScale), 1.8))
        let fontFilename = BayaanSurahHeaderGlyphs.fontFilename(for: store.renderer, rewayah: store.rewayah)
        let medallionAyah = Int(row.rewayahAyah ?? row.verseKey.ayah)
        let medallionText = "\u{06DD}\(MushafMetadata.toEasternArabicDigits(medallionAyah))"
        let words = interactiveWordTokens(for: row, rewayahMarks: rewayahMarks).map { token in
            ReadingListArabicWord(
                text: token.text,
                isKaraoke: token.verseKey == timedVerse && store.activeWordPosition == token.position,
                tajweedSpans: token.tajweedSpans,
                allahSpans: token.allahSpans,
                rewayahMark: token.rewayahMark
            )
        }

        return ReadingListArabicTextView(
            words: words,
            ayahMedallionText: medallionText,
            fontFilename: fontFilename,
            fontSize: arabicSize,
            availableWidth: availableWidth,
            isCentered: false,
            textColor: theme.text,
            karaokeFillColor: theme.activeWordFill,
            divineNameColor: store.allahNamePalette.color(isDark: theme.isDark),
            isDark: theme.isDark,
            tajweedEnabled: store.effectiveTajweedEnabled,
            highlightDivineNames: store.allahNameHighlightEnabled,
            arabicTextWeight: store.arabicTextWeight,
            accessibilityActionName: moreOptionsLabel,
            onTap: {
                store.toggleImmersive()
            },
            // The verse's actions, as on the rest of the row. Word study is the word grid's.
            onLongPress: {
                longPressVerse(row)
            }
        )
        .frame(maxWidth: .infinity)
    }

    // MARK: - Formatted Translation & Interactive Footnotes (`FormattedText.tsx` 1:1)

    /// Resolves raw HTML translation markup carrying `<sup foot_note="ID">N</sup>` tags and its footnote bodies.
    /// Uses `trans.text` directly whenever it already carries `<sup>` tags; otherwise, for bundled Saheeh International,
    /// hydrates exact `<sup foot_note="ID">N</sup>` markup and footnote map from `PlayerBundledTranslationLookup`.
    private func resolvedTranslationContent(
        for trans: VerseTranslationModel,
        keys: [VerseKey]
    ) -> (html: String, footnotes: [String: String]) {
        if trans.text.localizedCaseInsensitiveContains("<sup") {
            return (trans.text, trans.footnotes)
        }
        let isSaheeh = trans.editionId == "20"
            || trans.editionId.lowercased() == "en.sahih"
            || trans.editionId.lowercased().contains("saheeh")
            || trans.editionName.localizedCaseInsensitiveContains("saheeh")
            || trans.editionName.localizedCaseInsensitiveContains("sahih")
        if isSaheeh {
            if let bundled = PlayerBundledTranslationLookup.shared.lookupCombined(
                verseKeys: keys,
                fallbackPlainText: { trans.text }
            ), !bundled.rawHtml.isEmpty {
                var merged = trans.footnotes
                for (k, v) in bundled.footnotes where merged[k] == nil {
                    merged[k] = v
                }
                return (bundled.rawHtml, merged)
            }
        }
        return (trans.text, trans.footnotes)
    }

    private func handleFootnoteURL(
        _ url: URL,
        row: VerseByVerseRowItem,
        trans: VerseTranslationModel,
        resolvedFootnotes: [String: String]
    ) {
        guard url.scheme == "bayaan-footnote" else { return }
        let comps = url.pathComponents.filter { $0 != "/" }
        guard comps.count >= 2 else { return }
        let fnId = comps[0]
        let fnNum = comps[1]
        if let current = expandedFootnote,
           current.rowId == row.id,
           current.editionId == trans.editionId,
           current.footnoteId == fnId {
            expandedFootnote = nil
            return
        }
        let footnoteWord = t("player:verse.footnote", fallbackEn: "Footnote", fallbackAr: "حاشية")
        let body = resolvedFootnotes[fnId]
            ?? resolvedFootnotes[fnNum]
            ?? trans.footnotes[fnId]
            ?? trans.footnotes[fnNum]
            ?? "\(footnoteWord) [\(localizedDigits(fnNum))]"
        expandedFootnote = ExpandedFootnote(
            rowId: row.id,
            editionId: trans.editionId,
            footnoteId: fnId,
            number: fnNum,
            text: VerseClipboardFormatter.stripHtmlTags(body)
        )
    }

    @ViewBuilder
    private func footnoteCard(
        _ fn: ExpandedFootnote,
        theme: MushafReadingThemeSpec,
        isTranslationRTL: Bool
    ) -> some View {
        let footnoteWord = t("player:verse.footnote", fallbackEn: "Footnote", fallbackAr: "حاشية")
        let closeLabel = t("common:actions.close", fallbackEn: "Close", fallbackAr: "إغلاق")
        VStack(alignment: .leading, spacing: BayaanScale.vs(6)) {
            HStack {
                Text("\(footnoteWord) \(localizedDigits(fn.number))")
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .bold, language: activeLanguage))
                    .foregroundStyle(theme.text)
                Spacer()
                Button {
                    expandedFootnote = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                        .padding(4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(closeLabel)
            }
            .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)

            Text(fn.text)
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: isTranslationRTL ? .ar : .en))
                .foregroundStyle(theme.text.opacity(0.9))
                .lineSpacing(4)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, isTranslationRTL ? .rightToLeft : .leftToRight)
        }
        .padding(BayaanScale.ms(12))
        .background(
            theme.text.opacity(0.08),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
        )
        .padding(.top, BayaanScale.vs(6))
    }

    /// Parses `<b>`, `<i>`, `<u>`, and `<sup foot_note="ID">N</sup>` HTML tags matching
    /// `origin/develop/components/utils/FormattedText.tsx`, rendering clickable `#3498db` bold `[N]` markers.
    private static func buildFormattedTranslation(
        html: String,
        baseFontSize: CGFloat,
        textColor: Color,
        rowId: String,
        editionId: String
    ) -> AttributedString {
        let cleaned = decodeBasicEntities(html)
        let pattern = #"(<\/?(?:b|i|u|sup)(?:\s+[^>]*)?\/?>)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            var fallback = AttributedString(VerseClipboardFormatter.stripHtmlTags(cleaned))
            fallback.font = BayaanFont.ui(size: baseFontSize, weight: .regular)
            fallback.foregroundColor = textColor
            return fallback
        }

        let ns = cleaned as NSString
        let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
        var tokens: [String] = []
        var cursor = 0
        for m in matches {
            if m.range.location > cursor {
                tokens.append(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
            }
            tokens.append(ns.substring(with: m.range))
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length {
            tokens.append(ns.substring(from: cursor))
        }

        var result = AttributedString()
        var isBold = false
        var isItalic = false
        var isUnderline = false
        var inFootnote = false
        var currentFootnoteId = ""
        var currentFootnoteNum = ""
        let footnoteBlue = Color(bayaanHex: "#3498db")
        let supSize = max(baseFontSize * 0.75, 10)

        for token in tokens {
            let lower = token.lowercased()
            if lower.hasPrefix("<sup") && lower.contains("foot_note") {
                inFootnote = true
                currentFootnoteNum = ""
                if let range = token.range(of: #"foot_note\s*=\s*["']([^"']+)["']"#, options: .regularExpression) {
                    let attr = String(token[range])
                    if let firstQuote = attr.firstIndex(where: { $0 == "\"" || $0 == "'" }),
                       let lastQuote = attr.lastIndex(where: { $0 == "\"" || $0 == "'" }),
                       firstQuote < lastQuote {
                        currentFootnoteId = String(attr[attr.index(after: firstQuote)..<lastQuote])
                    } else {
                        currentFootnoteId = ""
                    }
                } else {
                    currentFootnoteId = ""
                }
                continue
            }

            switch lower {
            case "<b>":
                isBold = true
            case "</b>":
                isBold = false
            case "<i>":
                isItalic = true
            case "</i>":
                isItalic = false
            case "<u>":
                isUnderline = true
            case "</u>":
                isUnderline = false
            case "<sup>":
                inFootnote = true
                currentFootnoteId = ""
                currentFootnoteNum = ""
            case "</sup>":
                if inFootnote, !currentFootnoteNum.isEmpty {
                    let label = "[\(currentFootnoteNum)]"
                    var sup = AttributedString(label)
                    // Matches `FormattedText.tsx:25,121-125` on iOS: inline `Manrope-Regular @ 0.75x`, `#3498db`, zero baseline shift.
                    sup.font = BayaanFont.ui(size: supSize, weight: .regular)
                    sup.foregroundColor = footnoteBlue
                    let safeId = (currentFootnoteId.isEmpty ? currentFootnoteNum : currentFootnoteId)
                        .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? currentFootnoteNum
                    let safeNum = currentFootnoteNum
                        .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? currentFootnoteNum
                    if let url = URL(string: "bayaan-footnote://fn/\(safeId)/\(safeNum)") {
                        sup.link = url
                    }
                    result.append(sup)
                }
                inFootnote = false
                currentFootnoteId = ""
                currentFootnoteNum = ""
            default:
                if inFootnote {
                    currentFootnoteNum += token
                } else {
                    // Strip any stray unrecognized tags (e.g. `<span>`) cleanly
                    let plain = token.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                    guard !plain.isEmpty else { continue }
                    var seg = AttributedString(plain)
                    let baseFont = BayaanFont.ui(size: baseFontSize, weight: isBold ? .bold : .regular)
                    seg.font = isItalic ? baseFont.italic() : baseFont
                    seg.foregroundColor = textColor
                    if isUnderline {
                        seg.underlineStyle = .single
                    }
                    result.append(seg)
                }
            }
        }
        return result
    }

    private static func decodeBasicEntities(_ input: String) -> String {
        input
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }

    private struct WordToken: Identifiable {
        let id: String
        let verseKey: VerseKey
        let position: UInt16
        let text: String
        let tajweedSpans: [LineTajweedSpanModel]
        let allahSpans: [AllahNameSpanModel]
        var rewayahMark: ReadingListRewayahMark? = nil
    }

    /// Projects structured Rust `ReadingWordProjectionModel` entries (preserving Rust `qulPosition`
    /// so `2:2` stop marks never corrupt word positions — NEVER splits `arabicText` by whitespace).
    private func interactiveWordTokens(
        for row: VerseByVerseRowItem,
        rewayahMarks: [UInt32: ReadingListRewayahMark]
    ) -> [WordToken] {
        if !row.readingWords.isEmpty {
            return row.readingWords.compactMap { rw in
                guard !rw.isAyahEnd else { return nil }
                let slicedTajweed = TajweedSpanRenderer.sliceTajweedSpans(
                    row.tajweedSpans,
                    startChar: rw.startChar,
                    endChar: rw.endChar
                )
                let spans = slicedTajweed.isEmpty ? rw.tajweedSpans : slicedTajweed
                let allahSpans = TajweedSpanRenderer.sliceAllahSpans(
                    row.allahNameSpans,
                    startChar: rw.startChar,
                    endChar: rw.endChar
                )
                return WordToken(
                    id: "\(row.id):\(rw.wordId):\(rw.dkPosition)",
                    verseKey: rw.verseKey,
                    position: rw.effectiveWordPosition,
                    text: rw.text,
                    tajweedSpans: spans,
                    allahSpans: allahSpans,
                    rewayahMark: rewayahMarks[rw.wordId]
                )
            }
        }
        return row.wbwWords.map { w in
            WordToken(
                id: "\(row.id):\(w.position)",
                verseKey: w.verseKey,
                position: w.position,
                text: w.textUthmani,
                tajweedSpans: [],
                allahSpans: []
            )
        }
    }
}

// MARK: - Ornamental Calligraphic SurahDivider (`SurahDivider.tsx` 1:1)

private struct ReadingSurahDividerView: View {
    let surahNumber: UInt16
    let width: CGFloat
    let dividerColor: Color
    let nameColor: Color
    var fallbackLabel: String? = nil
    /// Name of the surah, read after its number.
    var accessibilityName: String? = nil
    var language: LanguageCode = .en

    private var spokenName: String {
        [fallbackLabel ?? "Surah \(surahNumber)", accessibilityName].compactMap { $0 }.joined(separator: ", ")
    }

    private var computedHeight: CGFloat {
        // `quran-common.ttf` U+E000 has advance ~804.7 @100pt and ascent+descent = 100 @100pt -> ratio ~0.1243
        max(36, width * (100.0 / 804.6875))
    }

    var body: some View {
        #if os(iOS)
        ReadingSurahDividerUIViewRepresentable(
            surahNumber: surahNumber,
            targetWidth: width,
            dividerColor: UIColor(dividerColor),
            nameColor: UIColor(nameColor),
            spokenName: spokenName
        )
        .frame(width: width, height: computedHeight)
        #else
        Text(fallbackLabel ?? "Surah \(surahNumber)")
            .font(BayaanFont.ui(size: 18, weight: .semibold, language: language))
            .foregroundStyle(nameColor)
            .frame(width: width, height: 36)
            .accessibilityLabel(spokenName)
            .accessibilityAddTraits(.isHeader)
        #endif
    }
}

#if os(iOS)
private struct ReadingSurahDividerUIViewRepresentable: UIViewRepresentable {
    let surahNumber: UInt16
    let targetWidth: CGFloat
    let dividerColor: UIColor
    let nameColor: UIColor
    let spokenName: String

    func makeUIView(context: Context) -> ReadingSurahDividerCanvasUIView {
        let view = ReadingSurahDividerCanvasUIView()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.contentMode = .redraw
        view.isAccessibilityElement = true
        view.accessibilityTraits = .header
        return view
    }

    func updateUIView(_ uiView: ReadingSurahDividerCanvasUIView, context: Context) {
        uiView.accessibilityLabel = spokenName
        uiView.configure(
            surahNumber: surahNumber,
            targetWidth: targetWidth,
            dividerColor: dividerColor,
            nameColor: nameColor
        )
    }
}

private final class ReadingSurahDividerCanvasUIView: UIView {
    private var surahNumber: UInt16 = 1
    private var targetWidth: CGFloat = 320
    private var dividerColor: UIColor = .secondaryLabel
    private var nameColor: UIColor = .label

    func configure(surahNumber: UInt16, targetWidth: CGFloat, dividerColor: UIColor, nameColor: UIColor) {
        self.surahNumber = surahNumber
        self.targetWidth = max(100, targetWidth)
        self.dividerColor = dividerColor
        self.nameColor = nameColor
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.clear(rect)

        let resolver = BayaanAssetResolver.shared
        let width = min(bounds.width, targetWidth)
        let xOrigin = (bounds.width - width) * 0.5
        let centerX = xOrigin + width * 0.5
        let centerY = bounds.height * 0.5

        var scaledSize: CGFloat = bounds.height

        // 1. Ornamental divider (`quran-common.ttf` U+E000) scaled to full `width`, `scaleY = 0.85`
        if let probe = resolver.ctFont(filename: "quran-common.ttf", size: 100) {
            var ch = BayaanSurahHeaderGlyphs.dividerChar
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(probe, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(probe, .horizontal, &gid, &adv, 1)
                if adv.width > 1 {
                    scaledSize = 100.0 * (width / adv.width)
                }
                if let divFont = resolver.ctFont(filename: "quran-common.ttf", size: scaledSize) {
                    var sAdv = CGSize.zero
                    CTFontGetAdvancesForGlyphs(divFont, .horizontal, &gid, &sAdv, 1)
                    let divAsc = CTFontGetAscent(divFont)
                    let divDesc = CTFontGetDescent(divFont)
                    let divGlyphH = divAsc + divDesc
                    let baselineY = max(0, (bounds.height - divGlyphH) * 0.5) + divAsc
                    let drawX = xOrigin + (width - sAdv.width) * 0.5

                    ctx.saveGState()
                    ctx.textMatrix = .identity
                    ctx.translateBy(x: centerX, y: centerY)
                    ctx.scaleBy(x: 1.0, y: 0.85)
                    ctx.translateBy(x: -centerX, y: -centerY)
                    ctx.translateBy(x: 0, y: baselineY)
                    ctx.scaleBy(x: 1.0, y: -1.0)
                    ctx.setFillColor(dividerColor.cgColor)
                    var pos = CGPoint(x: drawX, y: 0)
                    CTFontDrawGlyphs(divFont, &gid, &pos, 1, ctx)
                    ctx.restoreGState()
                }
            }
        }

        // 2. Calligraphic Surah Name (`surah-name-qcf.ttf`) at exact `SurahDivider.tsx:16` `NAME_SCALE = 0.32`,
        //    centered via SkParagraph font-metrics (`SkiaSurahHeader.tsx:104-112`) rather than ink bbox.
        let nameSize = scaledSize * 0.32
        if let scalar = BayaanSurahHeaderGlyphs.qcfScalar(for: surahNumber),
           let qcfFont = resolver.ctFont(filename: "surah-name-qcf.ttf", size: nameSize) {
            var ch = UniChar(scalar.value)
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(qcfFont, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(qcfFont, .horizontal, &gid, &adv, 1)
                let qAsc = CTFontGetAscent(qcfFont)
                let qDesc = CTFontGetDescent(qcfFont)
                let x = -adv.width * 0.5
                let yOff = -(qAsc - qDesc) * 0.5

                ctx.saveGState()
                ctx.beginTransparencyLayer(in: bounds, auxiliaryInfo: nil)
                ctx.saveGState()
                ctx.textMatrix = .identity
                ctx.translateBy(x: centerX, y: centerY)
                ctx.scaleBy(x: 1.0, y: -1.0)
                ctx.setFillColor(nameColor.cgColor)
                var pos = CGPoint(x: x, y: yOff)
                CTFontDrawGlyphs(qcfFont, &gid, &pos, 1, ctx)
                ctx.restoreGState()
                ctx.setBlendMode(.sourceIn)
                ctx.setFillColor(nameColor.cgColor)
                ctx.fill(bounds)
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            }
        }
    }
}
#endif

// MARK: - Continuous CoreText Digital Khatt Reading List Verse (`SkiaVerseText.tsx` 1:1)

private struct ReadingListArabicWord: Equatable {
    let text: String
    let isKaraoke: Bool
    let tajweedSpans: [LineTajweedSpanModel]
    let allahSpans: [AllahNameSpanModel]
    var rewayahMark: ReadingListRewayahMark? = nil
}

private struct ReadingListArabicTextView: View {
    let words: [ReadingListArabicWord]
    let ayahMedallionText: String?
    let fontFilename: String
    let fontSize: CGFloat
    let availableWidth: CGFloat
    let isCentered: Bool
    let textColor: Color
    let karaokeFillColor: Color
    let divineNameColor: Color
    let isDark: Bool
    let tajweedEnabled: Bool
    let highlightDivineNames: Bool
    let arabicTextWeight: MushafTextWeight
    /// VoiceOver's name for what a long press does.
    var accessibilityActionName: String? = nil
    let onTap: () -> Void
    let onLongPress: (() -> Void)?

    var body: some View {
        #if os(iOS)
        let model = ReadingListArabicRenderModel(
            words: words,
            ayahMedallionText: ayahMedallionText,
            fontFilename: fontFilename,
            fontSize: fontSize,
            availableWidth: max(80, availableWidth),
            isCentered: isCentered,
            textColor: UIColor(textColor),
            karaokeFillColor: UIColor(karaokeFillColor),
            divineNameColor: UIColor(divineNameColor),
            isDark: isDark,
            tajweedEnabled: tajweedEnabled,
            highlightDivineNames: highlightDivineNames,
            arabicTextWeight: arabicTextWeight
        )
        let measuredH = ReadingListArabicLayoutEngine.measureHeight(for: model)
        ReadingListArabicCanvasRepresentable(
            model: model,
            accessibilityActionName: accessibilityActionName,
            onTap: onTap,
            onLongPress: onLongPress
        )
        .frame(width: model.availableWidth, height: measuredH)
        #else
        let joined = VerseByVerseView.joinedArabicVerseText(
            words: words.map(\.text),
            ayahMedallionText: ayahMedallionText
        )
        Text(joined)
            .font(MushafFontLoader.shared.arabicReadingFont(size: fontSize))
            .foregroundStyle(textColor)
            .multilineTextAlignment(isCentered ? .center : .trailing)
            .environment(\.layoutDirection, .rightToLeft)
            .frame(maxWidth: .infinity, alignment: isCentered ? .center : .trailing)
        #endif
    }
}

#if os(iOS)
private struct ReadingListArabicRenderModel: Equatable {
    let words: [ReadingListArabicWord]
    let ayahMedallionText: String?
    let fontFilename: String
    let fontSize: CGFloat
    let availableWidth: CGFloat
    let isCentered: Bool
    let textColor: UIColor
    let karaokeFillColor: UIColor
    let divineNameColor: UIColor
    let isDark: Bool
    let tajweedEnabled: Bool
    let highlightDivineNames: Bool
    let arabicTextWeight: MushafTextWeight

    var strokeWidth: CGFloat {
        arabicTextWeight.strokeWidth(fontSize: fontSize)
    }
}

private struct ReadingListArabicLayoutResult {
    let ctFont: CTFont
    let ascent: CGFloat
    let descent: CGFloat
    let lineHeight: CGFloat
    let yOffset: CGFloat
    let lines: [(line: CTLine, range: CFRange, xOrigin: CGFloat, baselineY: CGFloat)]
    let wordRanges: [(range: NSRange, word: ReadingListArabicWord)]
    let totalHeight: CGFloat
}

private enum ReadingListArabicLayoutEngine {
    static func resolveFont(filename: String, size: CGFloat) -> CTFont {
        let resolver = BayaanAssetResolver.shared
        return resolver.ctFont(filename: filename, size: size)
            ?? resolver.ctFont(filename: "DigitalKhattQuranicV1.otf", size: size)
            ?? resolver.ctFont(filename: "DigitalKhattFont.otf", size: size)
            ?? CTFontCreateWithName("GeezaPro" as CFString, size, nil)
    }

    static func buildAttributedString(
        for model: ReadingListArabicRenderModel,
        ctFont: CTFont
    ) -> (NSAttributedString, [(range: NSRange, word: ReadingListArabicWord)]) {
        let result = NSMutableAttributedString()
        var wordRanges: [(range: NSRange, word: ReadingListArabicWord)] = []
        wordRanges.reserveCapacity(model.words.count)

        let para = NSMutableParagraphStyle()
        para.baseWritingDirection = .rightToLeft
        para.alignment = model.isCentered ? .center : .right

        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: ctFont,
            .foregroundColor: model.textColor,
            .paragraphStyle: para,
        ]
        let spaceAttr = NSAttributedString(string: " ", attributes: baseAttrs)

        for (idx, word) in model.words.enumerated() {
            if idx > 0 {
                result.append(spaceAttr)
            }
            let startUTF16 = result.length
            let wordAttr = NSMutableAttributedString(string: word.text, attributes: baseAttrs)
            let scalars = word.text.unicodeScalars
            let totalScalars = scalars.count

            if model.tajweedEnabled && !word.tajweedSpans.isEmpty {
                for span in word.tajweedSpans {
                    let s = max(0, min(Int(span.startChar), totalScalars))
                    let e = max(s, min(Int(span.endChar), totalScalars))
                    guard e > s else { continue }
                    let sIdx = scalars.index(scalars.startIndex, offsetBy: s)
                    let eIdx = scalars.index(scalars.startIndex, offsetBy: e)
                    let nsRange = NSRange(sIdx..<eIdx, in: word.text)
                    let color = TajweedRule.fromRuleKey(span.ruleKey)?.color(isDarkMode: model.isDark)
                        ?? Color(argb: span.colorArgb)
                    wordAttr.addAttribute(.foregroundColor, value: UIColor(color), range: nsRange)
                }
            }

            if let mark = word.rewayahMark {
                let silah = UIColor(Color(argb: mark.silahArgb))
                for range in mark.silah {
                    guard let nsRange = ReadingListRewayahMarks.utf16Range(range, in: word.text) else { continue }
                    wordAttr.addAttribute(.foregroundColor, value: silah, range: nsRange)
                }
            }

            if model.highlightDivineNames && !word.allahSpans.isEmpty {
                for span in word.allahSpans {
                    let s = max(0, min(Int(span.startChar), totalScalars))
                    let e = max(s, min(Int(span.endChar), totalScalars))
                    guard e > s else { continue }
                    let sIdx = scalars.index(scalars.startIndex, offsetBy: s)
                    let eIdx = scalars.index(scalars.startIndex, offsetBy: e)
                    let nsRange = NSRange(sIdx..<eIdx, in: word.text)
                    wordAttr.addAttribute(.foregroundColor, value: model.divineNameColor, range: nsRange)
                }
            }

            result.append(wordAttr)
            let range = NSRange(location: startUTF16, length: wordAttr.length)
            wordRanges.append((range: range, word: word))
        }

        if let medallion = model.ayahMedallionText, !medallion.isEmpty {
            if result.length > 0 {
                result.append(NSAttributedString(string: VerseByVerseView.ayahMedallionJoiner, attributes: baseAttrs))
            }
            result.append(NSAttributedString(string: medallion, attributes: baseAttrs))
        }

        return (result, wordRanges)
    }

    static func layout(for model: ReadingListArabicRenderModel) -> ReadingListArabicLayoutResult {
        let ctFont = resolveFont(filename: model.fontFilename, size: model.fontSize)
        let ascent = CTFontGetAscent(ctFont)
        let descent = CTFontGetDescent(ctFont)
        // Exact `SkiaVerseText.tsx:41` (`TextHeightBehavior.DisableAll`): lineHeight = ascent + descent, zero half-leading.
        let lineHeight = max(1, ascent + descent)
        let yOffset = ceil(model.strokeWidth)

        let (attr, wordRanges) = buildAttributedString(for: model, ctFont: ctFont)
        let totalLen = attr.length
        guard totalLen > 0 else {
            return ReadingListArabicLayoutResult(
                ctFont: ctFont,
                ascent: ascent,
                descent: descent,
                lineHeight: lineHeight,
                yOffset: yOffset,
                lines: [],
                wordRanges: [],
                totalHeight: lineHeight + yOffset * 2
            )
        }

        let typesetter = CTTypesetterCreateWithAttributedString(attr)
        let maxW = Double(max(40, model.availableWidth))
        var lines: [(line: CTLine, range: CFRange, xOrigin: CGFloat, baselineY: CGFloat)] = []
        var startIdx: CFIndex = 0
        var lineIndex = 0
        let hasMedallion = model.ayahMedallionText?.isEmpty == false
        let lastWordRange = wordRanges.last?.range

        while startIdx < totalLen {
            let count = CTTypesetterSuggestLineBreak(typesetter, startIdx, maxW)
            var safeCount = max(1, count)
            // Defense-in-depth: never strand the ayah-end medallion alone on a trailing line
            // without the preceding word, even if CoreText suggests a break before `U+06DD`.
            if hasMedallion,
               let lastWordRange,
               startIdx + safeCount < totalLen,
               startIdx + safeCount >= lastWordRange.location + lastWordRange.length,
               lastWordRange.location > startIdx
            {
                safeCount = lastWordRange.location - startIdx
            }
            let range = CFRangeMake(startIdx, safeCount)
            let line = CTTypesetterCreateLine(typesetter, range)
            let xOrigin = CGFloat(CTLineGetPenOffsetForFlush(line, model.isCentered ? 0.5 : 1.0, Double(model.availableWidth)))
            let baselineY = yOffset + CGFloat(lineIndex) * lineHeight + ascent
            lines.append((line: line, range: range, xOrigin: xOrigin, baselineY: baselineY))
            startIdx += safeCount
            lineIndex += 1
        }

        let totalHeight = CGFloat(max(1, lines.count)) * lineHeight + yOffset * 2
        return ReadingListArabicLayoutResult(
            ctFont: ctFont,
            ascent: ascent,
            descent: descent,
            lineHeight: lineHeight,
            yOffset: yOffset,
            lines: lines,
            wordRanges: wordRanges,
            totalHeight: totalHeight
        )
    }

    static func measureHeight(for model: ReadingListArabicRenderModel) -> CGFloat {
        layout(for: model).totalHeight
    }
}

private struct ReadingListArabicCanvasRepresentable: UIViewRepresentable {
    let model: ReadingListArabicRenderModel
    let accessibilityActionName: String?
    let onTap: () -> Void
    let onLongPress: (() -> Void)?

    func makeUIView(context: Context) -> ReadingListArabicCanvasUIView {
        let view = ReadingListArabicCanvasUIView()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.contentMode = .redraw
        view.onTap = onTap
        view.onLongPress = onLongPress
        view.accessibilityActionName = accessibilityActionName
        view.model = model
        return view
    }

    func updateUIView(_ uiView: ReadingListArabicCanvasUIView, context: Context) {
        uiView.onTap = onTap
        uiView.onLongPress = onLongPress
        uiView.accessibilityActionName = accessibilityActionName
        if uiView.model != model {
            uiView.model = model
        }
    }
}

private final class ReadingListArabicCanvasUIView: UIView {
    var model: ReadingListArabicRenderModel? {
        didSet {
            cachedLayout = nil
            setNeedsDisplay()
            describeForAccessibility()
        }
    }
    var onTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    var accessibilityActionName: String? {
        didSet {
            if accessibilityActionName != oldValue { offerAccessibilityAction() }
        }
    }

    private var cachedLayout: ReadingListArabicLayoutResult?

    override init(frame: CGRect) {
        super.init(frame: frame)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)

        let lp = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        lp.minimumPressDuration = 0.40
        lp.cancelsTouchesInView = true
        addGestureRecognizer(lp)

        // The glyphs are drawn, so VoiceOver has nothing to read unless the view says it.
        isAccessibilityElement = true
        accessibilityTraits = .staticText
    }

    private func describeForAccessibility() {
        let text = model?.words.map(\.text).joined(separator: " ") ?? ""
        accessibilityAttributedLabel = NSAttributedString(
            string: text,
            attributes: [.accessibilitySpeechLanguage: "ar"]
        )
    }

    private func offerAccessibilityAction() {
        accessibilityCustomActions = accessibilityActionName.map { name in
            [UIAccessibilityCustomAction(name: name) { [weak self] _ in
                self?.onLongPress?()
                return self != nil
            }]
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func resolvedLayout() -> ReadingListArabicLayoutResult? {
        if let cachedLayout { return cachedLayout }
        guard let model else { return nil }
        let built = ReadingListArabicLayoutEngine.layout(for: model)
        cachedLayout = built
        return built
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        onTap?()
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        onLongPress?()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(),
              let model,
              let layout = resolvedLayout()
        else { return }

        ctx.clear(rect)

        // 1. Behind the glyphs: the words that differ from Hafs, then the karaoke active word.
        for wr in layout.wordRanges {
            guard let mark = wr.word.rewayahMark, let tint = mark.tint,
                  let inWord = ReadingListRewayahMarks.utf16Range(tint, in: wr.word.text)
            else { continue }
            let range = NSRange(location: wr.range.location + inWord.location, length: inWord.length)
            fillBehind(range, color: UIColor(Color(argb: mark.tintArgb)), layout: layout, in: ctx)
        }
        for wr in layout.wordRanges where wr.word.isKaraoke {
            fillBehind(wr.range, color: model.karaokeFillColor, layout: layout, in: ctx)
        }

        // 2. Continuous RTL Digital Khatt text lines (in Y-flipped local context)
        for entry in layout.lines {
            ctx.saveGState()
            ctx.translateBy(x: entry.xOrigin, y: entry.baselineY)
            ctx.scaleBy(x: 1.0, y: -1.0)
            drawReadingListLine(entry.line, in: ctx, strokeWidth: model.strokeWidth, textColor: model.textColor)
            ctx.restoreGState()
        }
    }

    /// A rounded band behind `range` on each line it is on.
    private func fillBehind(
        _ range: NSRange,
        color: UIColor,
        layout: ReadingListArabicLayoutResult,
        in ctx: CGContext
    ) {
        for entry in layout.lines {
            let lStart = entry.range.location
            let lEnd = entry.range.location + entry.range.length
            let interStart = max(range.location, lStart)
            let interEnd = min(range.location + range.length, lEnd)
            guard interEnd > interStart else { continue }
            let x1 = entry.xOrigin + CTLineGetOffsetForStringIndex(entry.line, interStart, nil)
            let x2 = entry.xOrigin + CTLineGetOffsetForStringIndex(entry.line, interEnd, nil)
            let bandTop = entry.baselineY - layout.ascent
            let band = CGRect(x: min(x1, x2), y: bandTop, width: max(4, abs(x2 - x1)), height: layout.lineHeight)
            ctx.saveGState()
            ctx.setFillColor(color.cgColor)
            ctx.addPath(UIBezierPath(roundedRect: band, cornerRadius: 4).cgPath)
            ctx.fillPath()
            ctx.restoreGState()
        }
    }
}

/// Draws a line at the context's origin, each run outlined in its own colour: `CTLineDraw` takes only
/// the fill from the text, and would outline every glyph in the context's stroke colour.
private func drawReadingListLine(_ line: CTLine, in ctx: CGContext, strokeWidth: CGFloat, textColor: UIColor) {
    ctx.textMatrix = .identity
    guard strokeWidth > 0 else {
        ctx.setTextDrawingMode(.fill)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        return
    }
    ctx.setLineWidth(strokeWidth)
    ctx.setLineJoin(.round)
    ctx.setTextDrawingMode(.fillStroke)
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let attributes = CTRunGetAttributes(run) as NSDictionary
        let ink = attributes.object(forKey: NSAttributedString.Key.foregroundColor.rawValue) as? UIColor ?? textColor
        ctx.setFillColor(ink.cgColor)
        ctx.setStrokeColor(ink.cgColor)
        ctx.textPosition = .zero
        CTRunDraw(run, ctx, CFRange(location: 0, length: 0))
    }
}
#endif

// MARK: - Calligraphic `basm=1` Reading List Basmala (`BasmalaHeader.tsx` 1:1)

/// Colour of a part of the basmala, in Unicode scalar offsets. Later ones are drawn over earlier ones.
private typealias ReadingBasmalaInk = (range: Range<Int>, ink: Color)

private struct ReadingBasmalaHeaderView: View {
    let text: String
    let fontFilename: String
    let fontSize: CGFloat
    let width: CGFloat
    let textColor: Color
    let inks: [ReadingBasmalaInk]
    let arabicTextWeight: MushafTextWeight
    let useBasmFeature: Bool

    private var strokeWidth: CGFloat {
        arabicTextWeight.strokeWidth(fontSize: fontSize)
    }

    private var computedHeight: CGFloat {
        #if os(iOS)
        let ctFont = ReadingListArabicLayoutEngine.resolveFont(filename: fontFilename, size: fontSize)
        return max(24, ceil(CTFontGetAscent(ctFont) + CTFontGetDescent(ctFont)))
        #else
        return max(28, fontSize * 1.6)
        #endif
    }

    var body: some View {
        #if os(iOS)
        ReadingBasmalaCanvasRepresentable(
            text: text,
            fontFilename: fontFilename,
            fontSize: fontSize,
            textColor: UIColor(textColor),
            inks: inks.map { (range: $0.range, ink: UIColor($0.ink)) },
            strokeWidth: strokeWidth,
            useBasmFeature: useBasmFeature
        )
        .frame(width: width, height: computedHeight)
        #else
        Text(text)
            .font(MushafFontLoader.shared.arabicReadingFont(size: fontSize))
            .foregroundStyle(textColor)
            .multilineTextAlignment(.center)
            .frame(width: width)
        #endif
    }
}

#if os(iOS)
private struct ReadingBasmalaCanvasRepresentable: UIViewRepresentable {
    let text: String
    let fontFilename: String
    let fontSize: CGFloat
    let textColor: UIColor
    let inks: [(range: Range<Int>, ink: UIColor)]
    let strokeWidth: CGFloat
    let useBasmFeature: Bool

    func makeUIView(context: Context) -> ReadingBasmalaCanvasUIView {
        let view = ReadingBasmalaCanvasUIView()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.contentMode = .redraw
        view.isAccessibilityElement = true
        view.accessibilityTraits = .staticText
        return view
    }

    func updateUIView(_ uiView: ReadingBasmalaCanvasUIView, context: Context) {
        uiView.accessibilityAttributedLabel = NSAttributedString(
            string: text,
            attributes: [.accessibilitySpeechLanguage: "ar"]
        )
        uiView.configure(
            text: text,
            fontFilename: fontFilename,
            fontSize: fontSize,
            textColor: textColor,
            inks: inks,
            strokeWidth: strokeWidth,
            useBasmFeature: useBasmFeature
        )
    }
}

private final class ReadingBasmalaCanvasUIView: UIView {
    private var text: String = defaultVerseModeBasmallah
    private var fontFilename: String = "DigitalKhattQuranicV1.otf"
    private var fontSize: CGFloat = 26
    private var textColor: UIColor = .label
    private var inks: [(range: Range<Int>, ink: UIColor)] = []
    private var strokeWidth: CGFloat = 0
    private var useBasmFeature: Bool = true

    func configure(
        text: String,
        fontFilename: String,
        fontSize: CGFloat,
        textColor: UIColor,
        inks: [(range: Range<Int>, ink: UIColor)],
        strokeWidth: CGFloat,
        useBasmFeature: Bool
    ) {
        self.text = text
        self.fontFilename = fontFilename
        self.fontSize = fontSize
        self.textColor = textColor
        self.inks = inks
        self.strokeWidth = strokeWidth
        self.useBasmFeature = useBasmFeature
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.clear(rect)

        let ctFont = ReadingListArabicLayoutEngine.resolveFont(filename: fontFilename, size: fontSize)
        let asc = CTFontGetAscent(ctFont)
        let desc = CTFontGetDescent(ctFont)
        let baselineY = max(0, (bounds.height - (asc + desc)) * 0.5) + asc
        let centerX = bounds.width * 0.5

        if useBasmFeature,
           DigitalKhattBasmalaGlyphs.isCanonicalHafsBasmala(text),
           let spec = DigitalKhattBasmalaGlyphs.table(for: fontFilename)
        {
            let naturalWidth = spec.totalAdvance * (fontSize / 1000.0)
            let maxWidth = max(1, bounds.width * 0.94)
            let effectiveFontSize = naturalWidth > maxWidth
                ? fontSize * (maxWidth / naturalWidth)
                : fontSize
            if !inks.isEmpty {
                if drawColouredGlyphs(ctx: ctx, fontSize: effectiveFontSize, centerX: centerX, baselineY: baselineY) {
                    return
                }
            } else if DigitalKhattBasmalaGlyphs.draw(
                ctx: ctx,
                fontFilename: fontFilename,
                fontSize: effectiveFontSize,
                centerX: centerX,
                baselineY: baselineY,
                color: textColor.cgColor,
                strokeWidth: strokeWidth
            ) {
                return
            }
        }

        // Clean compact centered Digital Khatt Basmala without CoreText `basm=1`
        // (used on Page 2 / Al-Baqarah matching Mushaf typography, and for non-Hafs spellings where
        // CoreText mishandles Digital Khatt's negative GPOS advances when `basm=1` is enabled).
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.baseWritingDirection = .rightToLeft
        var drawFont = ctFont
        var line = CTLineCreateWithAttributedString(attributedText(font: drawFont, paragraphStyle: para))
        let naturalLineWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let maxLineWidth = max(1, bounds.width * 0.96)
        if naturalLineWidth > maxLineWidth {
            let scaledSize = fontSize * (maxLineWidth / naturalLineWidth)
            drawFont = ReadingListArabicLayoutEngine.resolveFont(filename: fontFilename, size: scaledSize)
            line = CTLineCreateWithAttributedString(attributedText(font: drawFont, paragraphStyle: para))
        }
        let penX = CGFloat(CTLineGetPenOffsetForFlush(line, 0.5, Double(bounds.width)))
        ctx.saveGState()
        ctx.translateBy(x: penX, y: baselineY)
        ctx.scaleBy(x: 1.0, y: -1.0)
        drawReadingListLine(line, in: ctx, strokeWidth: strokeWidth, textColor: textColor)
        ctx.restoreGState()
    }

    private func attributedText(font: CTFont, paragraphStyle: NSParagraphStyle) -> NSAttributedString {
        let attributed = NSMutableAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: textColor, .paragraphStyle: paragraphStyle]
        )
        for (range, ink) in inks {
            guard let nsRange = ReadingListRewayahMarks.utf16Range(range, in: text) else { continue }
            attributed.addAttribute(.foregroundColor, value: ink, range: nsRange)
        }
        return attributed
    }

    /// The `basm=1` glyph table with each glyph in its own colour, which `DigitalKhattBasmalaGlyphs.draw`
    /// cannot do. Glyphs of one colour that follow each other are drawn together.
    private func drawColouredGlyphs(
        ctx: CGContext,
        fontSize: CGFloat,
        centerX: CGFloat,
        baselineY: CGFloat
    ) -> Bool {
        guard let spec = DigitalKhattBasmalaGlyphs.table(for: fontFilename),
              let glyphInks = ReadingListBasmala.glyphInks(fontFilename: fontFilename, spans: inks),
              glyphInks.count == spec.glyphs.count,
              let font = BayaanAssetResolver.shared.ctFont(filename: fontFilename, size: fontSize)
        else { return false }
        let scale = fontSize / 1000.0

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.translateBy(x: centerX - spec.totalAdvance * scale * 0.5, y: baselineY)
        ctx.scaleBy(x: 1.0, y: -1.0)
        if strokeWidth > 0 {
            ctx.setLineWidth(strokeWidth)
            ctx.setLineJoin(.round)
            ctx.setTextDrawingMode(.fillStroke)
        } else {
            ctx.setTextDrawingMode(.fill)
        }
        var start = 0
        while start < spec.glyphs.count {
            var end = start + 1
            while end < spec.glyphs.count, glyphInks[end] == glyphInks[start] { end += 1 }
            var glyphs = spec.glyphs[start..<end].map(\.gid)
            var positions = spec.glyphs[start..<end].map { CGPoint(x: $0.x * scale, y: $0.y * scale) }
            let ink = (glyphInks[start] ?? textColor).cgColor
            ctx.setFillColor(ink)
            ctx.setStrokeColor(ink)
            CTFontDrawGlyphs(font, &glyphs, &positions, glyphs.count, ctx)
            start = end
        }
        ctx.restoreGState()
        return true
    }
}

// MARK: - Greedy `Manrope-Regular` Translation Label with Interactive Footnotes (`FormattedText.tsx` 1:1)

/// Wraps `UILabel` with `lineBreakStrategy = []` and exact fractional `Manrope-Regular` / `Manrope-Bold`
/// `UIFont` metrics so Reading List translations wrap identically to React Native `RCTTextView`
/// (eliminating iOS SwiftUI `.standard` anti-orphan early wrapping on Verse `1:3` and integer font quantization).
private struct ReadingTranslationLabelView: UIViewRepresentable {
    let html: String
    let baseFontSize: CGFloat
    let textColor: Color
    let isRtl: Bool
    let onTapFootnote: (URL) -> Void
    let onTapBackground: () -> Void
    let onLongPressRow: () -> Void

    func makeUIView(context: Context) -> ReadingTranslationUILabel {
        let label = ReadingTranslationUILabel()
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.lineBreakStrategy = []
        label.backgroundColor = .clear
        label.isOpaque = false
        label.isUserInteractionEnabled = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        label.setContentHuggingPriority(.required, for: .vertical)
        apply(to: label)
        return label
    }

    func updateUIView(_ uiView: ReadingTranslationUILabel, context: Context) {
        apply(to: uiView)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: ReadingTranslationUILabel,
        context: Context
    ) -> CGSize? {
        apply(to: uiView)
        guard let proposedWidth = proposal.width else {
            uiView.preferredMaxLayoutWidth = 0
            let ideal = uiView.sizeThatFits(
                CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            )
            return CGSize(width: ceil(ideal.width), height: ceil(ideal.height))
        }
        if proposedWidth <= 0 {
            return CGSize(width: 0, height: ceil(baseFontSize * 1.35))
        }
        if !proposedWidth.isFinite {
            uiView.preferredMaxLayoutWidth = 0
            let ideal = uiView.sizeThatFits(
                CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            )
            return CGSize(width: ceil(ideal.width), height: ceil(ideal.height))
        }
        uiView.preferredMaxLayoutWidth = proposedWidth
        let fitted = uiView.sizeThatFits(
            CGSize(width: proposedWidth, height: CGFloat.greatestFiniteMagnitude)
        )
        return CGSize(width: proposedWidth, height: ceil(fitted.height))
    }

    private func apply(to label: ReadingTranslationUILabel) {
        label.onTapFootnote = onTapFootnote
        label.onTapBackground = onTapBackground
        label.onLongPressRow = onLongPressRow
        label.lineBreakStrategy = []
        let attr = Self.buildNSAttributedString(
            html: html,
            baseFontSize: baseFontSize,
            textColor: UIColor(textColor),
            isRtl: isRtl
        )
        label.attributedText = attr
        label.accessibilityLabel = attr.string
    }

    private static func uiFont(size: CGFloat, bold: Bool, italic: Bool) -> UIFont {
        let name = BayaanFont.manropeName(for: bold ? .bold : .regular)
        let base = UIFont(name: name, size: size) ?? UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        guard italic else { return base }
        if let desc = base.fontDescriptor.withSymbolicTraits(bold ? [.traitBold, .traitItalic] : [.traitItalic]) {
            return UIFont(descriptor: desc, size: size)
        }
        return base
    }

    private static func decodeEntities(_ input: String) -> String {
        input
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }

    private static func buildNSAttributedString(
        html: String,
        baseFontSize: CGFloat,
        textColor: UIColor,
        isRtl: Bool
    ) -> NSAttributedString {
        let cleaned = decodeEntities(html)
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byWordWrapping
        para.lineBreakStrategy = []
        para.alignment = isRtl ? .right : .left
        para.baseWritingDirection = isRtl ? .rightToLeft : .leftToRight

        let pattern = #"(<\/?(?:b|i|u|sup)(?:\s+[^>]*)?\/?>)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return NSAttributedString(
                string: VerseClipboardFormatter.stripHtmlTags(cleaned),
                attributes: [
                    .font: uiFont(size: baseFontSize, bold: false, italic: false),
                    .foregroundColor: textColor,
                    .paragraphStyle: para,
                ]
            )
        }

        let ns = cleaned as NSString
        let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
        var tokens: [String] = []
        var cursor = 0
        for m in matches {
            if m.range.location > cursor {
                tokens.append(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
            }
            tokens.append(ns.substring(with: m.range))
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length {
            tokens.append(ns.substring(from: cursor))
        }

        let result = NSMutableAttributedString()
        var isBold = false
        var isItalic = false
        var isUnderline = false
        var inFootnote = false
        var currentFootnoteId = ""
        var currentFootnoteNum = ""
        let footnoteBlue = UIColor(red: 0x34 / 255.0, green: 0x98 / 255.0, blue: 0xDB / 255.0, alpha: 1.0)
        let supSize = max(baseFontSize * 0.75, 10)
        let supFont = uiFont(size: supSize, bold: false, italic: false)

        for token in tokens {
            let lower = token.lowercased()
            if lower.hasPrefix("<sup") && lower.contains("foot_note") {
                inFootnote = true
                currentFootnoteNum = ""
                if let range = token.range(of: #"foot_note\s*=\s*["']([^"']+)["']"#, options: .regularExpression) {
                    let attr = String(token[range])
                    if let firstQuote = attr.firstIndex(where: { $0 == "\"" || $0 == "'" }),
                       let lastQuote = attr.lastIndex(where: { $0 == "\"" || $0 == "'" }),
                       firstQuote < lastQuote {
                        currentFootnoteId = String(attr[attr.index(after: firstQuote)..<lastQuote])
                    } else {
                        currentFootnoteId = ""
                    }
                } else {
                    currentFootnoteId = ""
                }
                continue
            }

            switch lower {
            case "<b>":
                isBold = true
            case "</b>":
                isBold = false
            case "<i>":
                isItalic = true
            case "</i>":
                isItalic = false
            case "<u>":
                isUnderline = true
            case "</u>":
                isUnderline = false
            case "<sup>":
                inFootnote = true
                currentFootnoteId = ""
                currentFootnoteNum = ""
            case "</sup>":
                if inFootnote, !currentFootnoteNum.isEmpty {
                    let label = "[\(currentFootnoteNum)]"
                    var attrs: [NSAttributedString.Key: Any] = [
                        .font: supFont,
                        .foregroundColor: footnoteBlue,
                        .paragraphStyle: para,
                    ]
                    let safeId = (currentFootnoteId.isEmpty ? currentFootnoteNum : currentFootnoteId)
                        .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? currentFootnoteNum
                    let safeNum = currentFootnoteNum
                        .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? currentFootnoteNum
                    if let url = URL(string: "bayaan-footnote://fn/\(safeId)/\(safeNum)") {
                        attrs[ReadingTranslationUILabel.footnoteURLKey] = url
                    }
                    result.append(NSAttributedString(string: label, attributes: attrs))
                }
                inFootnote = false
                currentFootnoteId = ""
                currentFootnoteNum = ""
            default:
                if inFootnote {
                    currentFootnoteNum += token
                } else {
                    let plain = token.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                    guard !plain.isEmpty else { continue }
                    var attrs: [NSAttributedString.Key: Any] = [
                        .font: uiFont(size: baseFontSize, bold: isBold, italic: isItalic),
                        .foregroundColor: textColor,
                        .paragraphStyle: para,
                    ]
                    if isUnderline {
                        attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
                    }
                    result.append(NSAttributedString(string: plain, attributes: attrs))
                }
            }
        }
        return result
    }
}

private final class ReadingTranslationUILabel: UILabel {
    static let footnoteURLKey = NSAttributedString.Key("BayaanReadingFootnoteURL")

    var onTapFootnote: ((URL) -> Void)?
    var onTapBackground: (() -> Void)?
    var onLongPressRow: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.40
        tap.require(toFail: longPress)
        addGestureRecognizer(tap)
        addGestureRecognizer(longPress)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        let pt = recognizer.location(in: self)
        if let url = footnoteURL(at: pt) {
            onTapFootnote?(url)
        } else {
            onTapBackground?()
        }
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        onLongPressRow?()
    }

    private func footnoteURL(at point: CGPoint) -> URL? {
        guard let attr = attributedText, attr.length > 0, bounds.width > 1, bounds.height > 1 else {
            return nil
        }
        let textStorage = NSTextStorage(attributedString: attr)
        let layoutManager = NSLayoutManager()
        let textContainer = NSTextContainer(size: CGSize(width: bounds.width, height: .greatestFiniteMagnitude))
        textContainer.lineFragmentPadding = 0
        textContainer.maximumNumberOfLines = numberOfLines
        textContainer.lineBreakMode = lineBreakMode
        layoutManager.addTextContainer(textContainer)
        textStorage.addLayoutManager(layoutManager)

        let usedRect = layoutManager.usedRect(for: textContainer)
        let yOffset = max(0, (bounds.height - usedRect.height) * 0.5)
        let adjusted = CGPoint(x: point.x, y: point.y - yOffset)
        var fraction: CGFloat = 0
        let charIdx = layoutManager.characterIndex(
            for: adjusted,
            in: textContainer,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        for delta in [0, -1, 1] {
            let idx = charIdx + delta
            if idx >= 0 && idx < attr.length,
               let url = attr.attribute(Self.footnoteURLKey, at: idx, effectiveRange: nil) as? URL
            {
                let glyphIdx = layoutManager.glyphIndexForCharacter(at: idx)
                let glyphRect = layoutManager.boundingRect(
                    forGlyphRange: NSRange(location: glyphIdx, length: 1),
                    in: textContainer
                )
                if glyphRect.insetBy(dx: -10, dy: -8).contains(adjusted) {
                    return url
                }
            }
        }
        return nil
    }
}
#endif
