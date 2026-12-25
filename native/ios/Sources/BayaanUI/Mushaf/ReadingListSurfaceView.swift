import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// In place of the rows of a page that is loading or could not be read (RN `VerseUnitsPending.tsx`).
struct ReadingListPendingView: View {
    let store: MushafReaderStore
    let loader: ReadingListRowLoader
    let page: UInt16

    var body: some View {
        content
            .frame(maxWidth: .infinity, minHeight: BayaanScale.ms(160))
    }

    @ViewBuilder
    private var content: some View {
        if loader.state(of: page) == .failed {
            MushafLoadFailedView(
                failure: store.readingListLoadFailure { loader.retry(page) },
                themeSpec: store.themeSpec
            )
        } else if store.rewayah == .hafs {
            spinner
        } else {
            spinner.accessibilityLabel(loadingLabel)
        }
    }

    private var spinner: some View {
        ProgressView()
            .tint(store.themeSpec.textSecondary)
    }

    private var loadingLabel: String {
        let label = store.localizedShortRewayahLabel(store.rewayah)
        return store.translatedOrFallback(
            "reader:verseUnits.loading",
            params: [TranslationParam(key: "rewayah", value: label)],
            fallback: store.engine.isLanguageRTL(store.language)
                ? "جارٍ تحميل آيات رواية \(label)"
                : "Loading the \(label) verses"
        )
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
    @State var expandedFootnote: ExpandedFootnote?
    /// The bundled Saheeh footnotes are decoded. The lookup is not observable: the rows read this.
    @State var bundledTranslationReady = PlayerBundledTranslationLookup.shared.isLoaded

    struct ExpandedFootnote: Equatable {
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

    var page: UInt16 { fixedPage ?? store.currentPage }
    var pageRows: [VerseByVerseRowItem] { loader.rows(on: page) }
    private var recitation: ReadingListRecitation {
        ReadingListRecitation(store: store, recitedVerse: recitedVerse)
    }
    private var rowBands: ReadingListBands {
        ReadingListBands(store: store, recitedVerse: recitedVerse, rows: loader.pages.values.flatMap(\.rows))
    }
    private var isBook: Bool { store.pageDesign == .book }
    private var isRightPage: Bool { page % 2 == 1 }

    var activeLanguage: LanguageCode {
        store.language
    }

    var isRTL: Bool {
        store.engine.isLanguageRTL(activeLanguage)
    }

    func t(_ key: String, fallbackEn: String, fallbackAr: String) -> String {
        let val = store.engine.translateLocalized(key, localizeDigits: true)
        if !val.isEmpty && val != key { return val }
        return isRTL ? fallbackAr : fallbackEn
    }

    func t(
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

    func localizedDigits(_ text: String) -> String {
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
        Group {
            if fixedPage == nil {
                continuousBody
            } else {
                pageBody
            }
        }
        .task {
            guard !bundledTranslationReady else { return }
            await PlayerBundledTranslationLookup.shared.preloadAsync()
            bundledTranslationReady = true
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
            // The same on iPad as on a phone (`ReadingPageView.tsx`).
            let gutters = MushafReaderLayout.fixedGutters(compact: compact)
            let windowPaddingTop = gutters.top
            let windowPaddingBottom = gutters.bottom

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

                    // Top metadata row (`ReadingPageView.tsx:511-522`): surah then juz, in the app's direction.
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
                    // The page is laid out left to right for its card; this row is not.
                    .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
                    .font(BayaanFont.ui(size: 12, weight: .regular, language: activeLanguage))
                    .foregroundStyle(theme.textSecondary)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 8)
                    .opacity(isFloatingChromeShown ? 0 : 1)
                    .animation(.easeInOut(duration: 0.22), value: isFloatingChromeShown)
                    .allowsHitTesting(false)

                    if loader.state(of: page) == .ready {
                        ForEach(pageRows) { row in
                            listRow(row, on: page, contentItemWidth: contentItemWidth, bands: bands)
                                .id(row.id)
                        }
                    } else {
                        ReadingListPendingView(store: store, loader: loader, page: page)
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
            .onChange(of: store.isAudioPlaying) { _, isPlaying in
                // Resumed after the reader scrolled away.
                if isPlaying { scrollToRecitation(recitation, using: proxy) }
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
        let rowId = target.flatMap {
            VerseByVerseView.targetRowId(for: $0, unitKey: store.searchHighlightedUnitKey, in: pageRows)
        }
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
}
