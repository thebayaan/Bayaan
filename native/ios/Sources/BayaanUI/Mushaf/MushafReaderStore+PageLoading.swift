import BayaanCoreModels
import Foundation

extension MushafReaderStore {
    public func setEffectiveDualSpread(_ active: Bool) {
        guard isEffectiveDualSpread != active else { return }
        isEffectiveDualSpread = active
        // The pages of this layout can have been measured before the switch.
        if let measured = measuredViewports[active], applyViewport(measured) { return }
        loadWindowAround(currentPage)
    }

    public func activeWindowPages(centerPage: UInt16) -> Set<UInt16> {
        let total = totalPages
        if readingMode == .dualSpread || isEffectiveDualSpread {
            let spreadIdx = MushafMetadata.spreadIndexForPage(centerPage, totalPages: total)
            let count = MushafMetadata.spreadCount(totalPages: total)
            var pages = Set<UInt16>()
            for idx in max(0, spreadIdx - 1)...min(count - 1, spreadIdx + 1) {
                let pair = MushafMetadata.spreadForIndex(idx, totalPages: total)
                pages.insert(pair.rightPage)
                if let left = pair.leftPage { pages.insert(left) }
            }
            return pages
        } else {
            // The vertical scroll shows the pages below the current one too (short pages, tall screens).
            let radius: UInt16 = isVerticalScroll ? 2 : MushafReaderView.classicPageWindowRadius
            let low = centerPage > radius ? centerPage - radius : 1
            let high = min(total, centerPage + radius)
            return Set(low...high)
        }
    }

    /// Monotonic counter incremented each time Phase 1 window hydration actually spawns a task.
    public var windowHydrationDispatchCount: UInt64 { windowHydrationGeneration }

    /// Monotonic counter incremented each time Phase 2 HarfBuzz shaping actually spawns a task.
    public var shapingDispatchCount: UInt64 { shapeGeneration }

    /// Awaits any in-flight off-main-thread window hydration (layouts, decorations, basmalas,
    /// theme zebra, QCF metadata) and Reading List tasks without waiting on background HarfBuzz shaping.
    public func awaitPendingLoads() async {
        while true {
            let wTask = windowHydrationTask
            let rTask = readingListTask
            await wTask?.value
            await rTask?.value
            if windowHydrationTask == wTask && readingListTask == rTask {
                break
            }
        }
    }

    /// Awaits in-flight off-main-thread HarfBuzz page shaping & overlay tasks.
    public func awaitPendingShaping() async {
        while true {
            let sTask = shapingTask
            await sTask?.value
            if shapingTask == sTask {
                break
            }
        }
    }

    /// Takes the line width and font size of a page on screen. While an iPad turns, pages of the layout
    /// that goes away can still report theirs: `inSpread` says whose they are, and only the layout on
    /// screen decides how the pages are shaped. Lines shaped for the other one would be cut off.
    public func updateViewportMetrics(
        widthPx: Float,
        fontSizePx: Float,
        heightPx: Float? = nil,
        inSpread: Bool? = nil
    ) {
        let isSpread = inSpread ?? isEffectiveDualSpread
        let measured = MeasuredViewport(widthPx: widthPx, fontSizePx: fontSizePx, heightPx: heightPx)
        measuredViewports[isSpread] = measured
        if isSpread == isEffectiveDualSpread {
            applyViewport(measured)
        }
    }

    /// Shapes the pages anew for `measured`; `false` when they already have that size.
    @discardableResult
    private func applyViewport(_ measured: MeasuredViewport) -> Bool {
        let clampedW = max(120, measured.widthPx)
        let clampedF = max(12, measured.fontSizePx)
        let clampedH = max(240, measured.heightPx ?? lastMeasuredHeight)
        guard abs(clampedW - lastMeasuredWidth) > 3.0
                || abs(clampedF - lastMeasuredFontSize) > 0.5
                || abs(clampedH - lastMeasuredHeight) > 6.0
        else {
            return false
        }
        lastMeasuredWidth = clampedW
        lastMeasuredFontSize = clampedF
        lastMeasuredHeight = clampedH
        shapedPages.removeAll(keepingCapacity: true)
        loadWindowAround(currentPage, viewportWidth: clampedW, fontSizePx: clampedF)
        return true
    }

    public func loadWindowAround(_ centerPage: UInt16, viewportWidth: Float? = nil, fontSizePx: Float? = nil) {
        let effectiveWidth = viewportWidth ?? lastMeasuredWidth
        let effectiveHeight = lastMeasuredHeight
        let effectiveFont = fontSizePx ?? lastMeasuredFontSize
        let currentRenderer = self.renderer
        let currentScript = self.script
        let currentRewayah = self.rewayah

        let activeWindow = activeWindowPages(centerPage: centerPage)
        loadedPages = loadedPages.filter { activeWindow.contains($0.key) }
        pageDecorations = pageDecorations.filter { activeWindow.contains($0.key) }
        pageBasmalaTexts = pageBasmalaTexts.filter { activeWindow.contains($0.key) }
        hydratedBasmalaPages = hydratedBasmalaPages.intersection(activeWindow)
        // A page dropped with the window is asked for again when the reader returns to it.
        if !failedPages.isSubset(of: activeWindow) {
            failedPages.formIntersection(activeWindow)
        }
        currentSpread = Self.computeLocalSpread(script: currentScript, page: centerPage, totalPages: totalPages)

        // Bounded 12-page LRU for HarfBuzz-shaped glyph pages + overlays
        let minKeep = centerPage > 6 ? centerPage - 6 : 1
        let maxKeep = min(totalPages, centerPage + 6)
        let keepRange = minKeep...maxKeep
        if shapedPages.count > 12 {
            shapedPages = shapedPages.filter { keepRange.contains($0.key) }
        }
        if pageTajweedSpans.count > 12 {
            pageTajweedSpans = pageTajweedSpans.filter { keepRange.contains($0.key) }
        }
        if pageRewayahDiffs.count > 12 {
            pageRewayahDiffs = pageRewayahDiffs.filter { keepRange.contains($0.key) }
        }
        if pageAllahNameSpans.count > 12 {
            pageAllahNameSpans = pageAllahNameSpans.filter { keepRange.contains($0.key) }
        }
        if pageAllahNameWordKeys.count > 12 {
            pageAllahNameWordKeys = pageAllahNameWordKeys.filter { keepRange.contains($0.key) }
        }
        if pageThemeZebraVerseKeys.count > 12 {
            pageThemeZebraVerseKeys = pageThemeZebraVerseKeys.filter { keepRange.contains($0.key) }
        }
        if qcfPages.count > 12 {
            qcfPages = qcfPages.filter { keepRange.contains($0.key) }
        }

        // Order activeWindow with centerPage first so the visible page lands immediately.
        var windowOrder: [UInt16] = []
        if activeWindow.contains(centerPage) { windowOrder.append(centerPage) }
        for p in activeWindow.sorted() where p != centerPage { windowOrder.append(p) }

        // Phase 2 shaping strictly targets `activeWindow` (nearest first) so we never burn CPU
        // shaping pages that are unmounted or evicted from `loadedPages`.
        let orderedTargets: [UInt16] = windowOrder.sorted { lhs, rhs in
            let dl = abs(Int(lhs) - Int(centerPage))
            let dr = abs(Int(rhs) - Int(centerPage))
            if dl != dr { return dl < dr }
            return lhs > rhs
        }

        let isDark = self.themeSpec.isDark
        let wantTajweed = self.effectiveTajweedEnabled
        let wantDiffs = self.effectiveRewayahDiffsEnabled
        let wantAllah = self.allahNameHighlightEnabled
        let wantThemes = self.showThemes
        let allahKey = self.allahNamePalette.rawValue
        let wantQcf = self.drawsQcf
        // Always forward the exact measured Digital Khatt font size (`1000 * (contentWidth / 17000) * 0.9`)
        // to Rust `shape_page_with_size` so `line_width` and `font_size` match `SkiaPage.tsx:187-189` 1:1.
        let explicitFontSizePx: Float? = effectiveFont
        let eng = self.engine
        let ds = self.dataSource

        let needLayoutPages = Set(windowOrder.filter { loadedPages[$0] == nil })
        let needDecorationPages: Set<UInt16> = ds == nil
            ? []
            : Set(windowOrder.filter { pageDecorations[$0] == nil || !hydratedBasmalaPages.contains($0) })
        let existingDecorations = self.pageDecorations
        let needThemeInWindow: Set<UInt16> = (wantThemes && ds != nil)
            ? Set(windowOrder.filter { pageThemeZebraVerseKeys[$0] == nil })
            : []
        let needQcfInWindow: Set<UInt16> = (wantQcf && ds != nil)
            ? Set(windowOrder.filter { qcfPages[$0] == nil })
            : []

        let missingWindow = windowOrder.filter { p in
            needLayoutPages.contains(p)
                || needDecorationPages.contains(p)
                || needThemeInWindow.contains(p)
                || needQcfInWindow.contains(p)
        }
        let needShaping = self.readingMode != .verseByVerse && ds != nil
        let missingShaped: [UInt16] = needShaping
            ? orderedTargets.filter { p in
                // A page that failed holds an empty stand-in, not its shaped lines.
                (!wantQcf && (shapedPages[p] == nil || failedPages.contains(p)))
                    || (wantTajweed && pageTajweedSpans[p] == nil)
                    || (wantDiffs && pageRewayahDiffs[p] == nil)
                    || (wantAllah && (pageAllahNameSpans[p] == nil || pageAllahNameWordKeys[p] == nil))
                    || (wantThemes && pageThemeZebraVerseKeys[p] == nil && !needThemeInWindow.contains(p))
                    || (wantQcf && qcfPages[p] == nil && !needQcfInWindow.contains(p))
            }
            : []

        // Phase 1: Fast off-main-thread active-window SQLite layout, decorations, basmala & QCF hydration.
        let hydrationKey = "\(currentRenderer.rawValue)|\(currentRewayah.rawValue)|t\(wantThemes ? 1 : 0)|q\(wantQcf ? 1 : 0)|\(missingWindow.map(String.init).joined(separator: ","))"
        if !missingWindow.isEmpty && (activeHydrationKey != hydrationKey || windowHydrationTask == nil) {
            activeHydrationKey = hydrationKey
            windowHydrationGeneration &+= 1
            let wGen = windowHydrationGeneration
            windowHydrationCanceller?.cancel()
            windowHydrationTask?.cancel()
            let wCanceller = MushafOperationCanceller()
            windowHydrationCanceller = wCanceller

            windowHydrationTask = Task.detached(priority: .userInitiated) { [weak self] in
                var newLayouts: [UInt16: PageLayout] = [:]
                var unreadPages: Set<UInt16> = []
                var newDecorations: [UInt16: PageDecorationsModel] = [:]
                var newBasmalas: [UInt16: String] = [:]
                var hydratedBasmalas: Set<UInt16> = []
                var newThemes: [UInt16: Set<VerseKey>] = [:]
                var newQcf: [UInt16: QcfPageModel] = [:]

                for target in missingWindow {
                    if Task.isCancelled || wCanceller.isCancelled { return }
                    if needLayoutPages.contains(target) {
                        if let bundle = ds?.loadPageForRenderer(renderer: currentRenderer, rewayah: currentRewayah, page: target) {
                            newLayouts[target] = bundle.layout
                        } else if let layout = try? eng.loadPage(script: currentScript, rewayah: currentRewayah, pageNumber: target) {
                            newLayouts[target] = layout
                        } else {
                            unreadPages.insert(target)
                        }
                    }
                    if needDecorationPages.contains(target) {
                        if let ds, existingDecorations[target] == nil {
                            let dec = ds.getPageDecorationsForRewayah(script: currentScript, rewayah: currentRewayah, page: target)
                            newDecorations[target] = dec
                            if let firstBasmala = dec.basmalaMarkers.first, !firstBasmala.text.isEmpty {
                                newBasmalas[target] = firstBasmala.text
                            } else if let banner = dec.surahBanners.first, banner.bismillahPre {
                                newBasmalas[target] = ds.getRewayahBasmalaText(rewayah: currentRewayah, surah: banner.surahNumber)
                            }
                            hydratedBasmalas.insert(target)
                        } else if let dec = existingDecorations[target] {
                            if let firstBasmala = dec.basmalaMarkers.first, !firstBasmala.text.isEmpty {
                                newBasmalas[target] = firstBasmala.text
                            } else if let ds, let banner = dec.surahBanners.first, banner.bismillahPre {
                                newBasmalas[target] = ds.getRewayahBasmalaText(rewayah: currentRewayah, surah: banner.surahNumber)
                            }
                            hydratedBasmalas.insert(target)
                        }
                    }
                    if needThemeInWindow.contains(target), let ds {
                        let entries = ds.getPageThemeZebraEntries(script: currentScript, rewayah: currentRewayah, page: target)
                        newThemes[target] = Set(entries.filter(\.isEvenTheme).map(\.verseKey))
                    }
                    if needQcfInWindow.contains(target), let qcfPage = ds?.qcfGetPage(pageNumber: target) {
                        newQcf[target] = qcfPage
                    }
                }
                // Hafs loads where the rewayah does not: its words are missing.
                let lacksPage = currentRewayah != .hafs
                    && needLayoutPages.contains(centerPage)
                    && newLayouts[centerPage] == nil
                let textMissing = lacksPage && Self.canLoadHafs(eng, script: currentScript, page: centerPage)
                // Read the new surahs' verses here, so that marking them does not wait on the main thread.
                if currentRewayah != .hafs {
                    let surahs = Set(newLayouts.values.flatMap(\.lines).flatMap(\.words).map(\.verseKey.surah))
                    for surah in surahs {
                        _ = try? eng.rewayahVerseUnitsForSurah(rewayah: currentRewayah, surah: surah)
                    }
                }
                let rustSpread = ds?.getPageSpread(script: currentScript, page: centerPage)

                if Task.isCancelled || wCanceller.isCancelled { return }
                let layoutsSnapshot = newLayouts
                let unreadSnapshot = unreadPages
                let decorationsSnapshot = newDecorations
                let basmalasSnapshot = newBasmalas
                let hydratedBasmalasSnapshot = hydratedBasmalas
                let themesSnapshot = newThemes
                let qcfSnapshot = newQcf
                await MainActor.run { [weak self] in
                    guard let self, self.windowHydrationGeneration == wGen, !wCanceller.isCancelled else { return }
                    self.activeHydrationKey = nil
                    self.windowHydrationTask = nil
                    if textMissing {
                        self.missingTextRewayah = currentRewayah
                    }
                    for (p, layout) in layoutsSnapshot { self.loadedPages[p] = layout }
                    let failed = self.failedPages.subtracting(layoutsSnapshot.keys).union(unreadSnapshot)
                    if failed != self.failedPages {
                        self.failedPages = failed
                    }
                    for (p, dec) in decorationsSnapshot { self.pageDecorations[p] = dec }
                    for (p, basmala) in basmalasSnapshot { self.pageBasmalaTexts[p] = basmala }
                    self.hydratedBasmalaPages.formUnion(hydratedBasmalasSnapshot)
                    for (p, keys) in themesSnapshot { self.pageThemeZebraVerseKeys[p] = keys }
                    for (p, qcf) in qcfSnapshot { self.qcfPages[p] = qcf }
                    if let rustSpread { self.currentSpread = rustSpread }
                    if !layoutsSnapshot.isEmpty {
                        self.refreshAnnotations()
                    }
                }
            }
        }

        // Phase 2: Independent off-main-thread HarfBuzz shaping (with cooperative FfiCancellationToken) & overlays.
        guard !missingShaped.isEmpty else {
            if !needShaping {
                shapingCanceller?.cancel()
                shapingTask?.cancel()
            }
            return
        }

        shapeGeneration &+= 1
        let gen = shapeGeneration
        shapingCanceller?.cancel()
        shapingTask?.cancel()
        let canceller = MushafOperationCanceller()
        shapingCanceller = canceller

        shapingTask = Task.detached(priority: .userInitiated) { [weak self] in
            if Task.isCancelled || canceller.isCancelled { return }
            _ = try? eng.prefetchPages(script: currentScript, rewayah: currentRewayah, currentPage: centerPage)

            for target in missingShaped {
                if Task.isCancelled || canceller.isCancelled { return }
                let shaped: ShapedPageModel?
                if !wantQcf {
                    if let bundle = ds?.shapeMushafPageForRenderer(
                        renderer: currentRenderer,
                        rewayah: currentRewayah,
                        page: target,
                        viewportWidth: effectiveWidth,
                        viewportHeight: effectiveHeight,
                        darkMode: isDark,
                        tajweedEnabled: wantTajweed,
                        fontSizePx: explicitFontSizePx,
                        canceller: canceller
                    ) {
                        shaped = bundle.page
                    } else if !canceller.isCancelled {
                        shaped = ds?.shapeMushafPage(
                            script: currentScript,
                            rewayah: currentRewayah,
                            page: target,
                            widthPx: effectiveWidth,
                            fontSizePx: effectiveFont,
                            darkMode: isDark,
                            tajweedEnabled: wantTajweed
                        )
                    } else {
                        shaped = nil
                    }
                } else {
                    shaped = nil
                }

                if Task.isCancelled || canceller.isCancelled { return }
                let tajweed: [LineTajweedSpansModel]? = wantTajweed
                    ? (ds?.getPageTajweedSpansForRewayah(script: currentScript, rewayah: currentRewayah, page: target, darkMode: isDark) ?? [])
                    : nil
                let diffs: PageRewayahDiffsModel? = wantDiffs
                    ? ds?.getPageRewayahDiffs(script: currentScript, rewayah: currentRewayah, page: target)
                    : nil
                let allahSpans: [LineAllahNameSpansModel]? = wantAllah
                    ? ds?.getPageAllahNameSpans(
                        script: currentScript,
                        rewayah: currentRewayah,
                        page: target,
                        colorKey: allahKey,
                        darkMode: isDark
                    )
                    : nil
                let allahWordKeys: Set<String>? = wantAllah
                    ? (ds?.getPageAllahNameWordKeys(script: currentScript, rewayah: currentRewayah, page: target) ?? [])
                    : nil
                let themeZebraKeys: Set<VerseKey>? = (wantThemes && !needThemeInWindow.contains(target))
                    ? Set((ds?.getPageThemeZebraEntries(script: currentScript, rewayah: currentRewayah, page: target) ?? [])
                        .filter(\.isEvenTheme)
                        .map(\.verseKey))
                    : nil
                let qcfModel: QcfPageModel? = (wantQcf && !needQcfInWindow.contains(target))
                    ? ds?.qcfGetPage(pageNumber: target)
                    : nil

                if Task.isCancelled || canceller.isCancelled { return }
                await MainActor.run { [weak self] in
                    guard let self, self.shapeGeneration == gen, !canceller.isCancelled else { return }
                    if let shaped {
                        self.shapedPages[target] = shaped
                    } else if !wantQcf, self.shapedPages[target] == nil {
                        self.shapedPages[target] = ShapedPageModel(
                            pageNumber: target,
                            script: currentScript,
                            rewayah: currentRewayah,
                            isShaped: false,
                            lines: []
                        )
                    }
                    if let tajweed { self.pageTajweedSpans[target] = tajweed }
                    if let diffs { self.pageRewayahDiffs[target] = diffs }
                    if let allahSpans { self.pageAllahNameSpans[target] = allahSpans }
                    if let allahWordKeys { self.pageAllahNameWordKeys[target] = allahWordKeys }
                    if let themeZebraKeys { self.pageThemeZebraVerseKeys[target] = themeZebraKeys }
                    if let qcfModel { self.qcfPages[target] = qcfModel }
                }
            }
        }
    }

    private nonisolated static func canLoadHafs(
        _ engine: any BayaanEngineProtocol,
        script: MushafScript,
        page: UInt16
    ) -> Bool {
        (try? engine.loadPage(script: script, rewayah: .hafs, pageNumber: page)) != nil
    }

    // MARK: - Pages That Could Not Be Read (RN `MushafLoadFailed`, `app/mushaf.tsx`)

    /// What `page` shows in place of its text after a failed read; `nil` while it loads or once it has.
    public func loadFailure(ofPage page: UInt16) -> MushafLoadFailure? {
        guard failedPages.contains(page) else { return nil }
        return mushafLoadFailure { [weak self] in self?.retryPage(page) }
    }

    public func retryPage(_ page: UInt16) {
        guard failedPages.remove(page) != nil else { return }
        // What was read along with the failure can be empty for the same reason.
        shapedPages[page] = nil
        pageDecorations[page] = nil
        pageBasmalaTexts[page] = nil
        hydratedBasmalaPages.remove(page)
        pageTajweedSpans[page] = nil
        pageRewayahDiffs[page] = nil
        pageAllahNameSpans[page] = nil
        pageAllahNameWordKeys[page] = nil
        pageThemeZebraVerseKeys[page] = nil
        qcfPages[page] = nil
        loadWindowAround(currentPage)
    }

    /// The reading list's message: a rewayah other than Hafs is named (RN `VerseUnitsPending.tsx`).
    func readingListLoadFailure(retry: @escaping @MainActor () -> Void) -> MushafLoadFailure {
        guard rewayah != .hafs else { return mushafLoadFailure(retry: retry) }
        let label = localizedShortRewayahLabel(rewayah)
        return MushafLoadFailure(
            title: translatedOrFallback(
                "reader:verseUnits.loadFailed",
                params: [TranslationParam(key: "rewayah", value: label)],
                fallback: engine.isLanguageRTL(language)
                    ? "تعذّر تحميل آيات رواية \(label)."
                    : "Couldn't load the \(label) verses."
            ),
            message: nil,
            retryLabel: tryAgainLabel,
            retry: retry
        )
    }

    private func mushafLoadFailure(retry: @escaping @MainActor () -> Void) -> MushafLoadFailure {
        let isRTL = engine.isLanguageRTL(language)
        return MushafLoadFailure(
            title: translatedOrFallback(
                "reader:mushaf.loadFailedTitle",
                fallback: isRTL ? "تعذّر تحميل المصحف" : "Couldn't load the mushaf"
            ),
            message: translatedOrFallback(
                "reader:mushaf.loadFailedBody",
                fallback: isRTL
                    ? "تأكّد من توفّر مساحة تخزين كافية على جهازك، ثم حاول مجددًا."
                    : "Check that your device has some free storage, then try again."
            ),
            retryLabel: tryAgainLabel,
            retry: retry
        )
    }

    private var tryAgainLabel: String {
        translatedOrFallback(
            "common:actions.tryAgain",
            fallback: engine.isLanguageRTL(language) ? "حاول مجددًا" : "Try again"
        )
    }

    public func onMemoryPressure() {
        _ = engine.onMemoryPressure()
        QCFV4FontCache.shared.clearMemoryCache()
        let keep = activeWindowPages(centerPage: currentPage)
        loadedPages = loadedPages.filter { keep.contains($0.key) }
        shapedPages = shapedPages.filter { keep.contains($0.key) }
        pageDecorations = pageDecorations.filter { keep.contains($0.key) }
        pageBasmalaTexts = pageBasmalaTexts.filter { keep.contains($0.key) }
        hydratedBasmalaPages = hydratedBasmalaPages.intersection(keep)
        pageTajweedSpans = pageTajweedSpans.filter { keep.contains($0.key) }
        pageRewayahDiffs = pageRewayahDiffs.filter { keep.contains($0.key) }
        pageAllahNameSpans = pageAllahNameSpans.filter { keep.contains($0.key) }
        pageAllahNameWordKeys = pageAllahNameWordKeys.filter { keep.contains($0.key) }
        pageThemeZebraVerseKeys = pageThemeZebraVerseKeys.filter { keep.contains($0.key) }
        qcfPages = qcfPages.filter { keep.contains($0.key) }
    }

    // MARK: - Verse-by-Verse / Reading List Projection (100% Rust-Backed, Off-Main-Thread)

    public func refreshVerseByVerseItems(for pageNumber: UInt16) {
        readingListGeneration &+= 1
        let gen = readingListGeneration
        readingListCanceller?.cancel()
        readingListTask?.cancel()

        guard let ds = dataSource else {
            verseByVerseItems = []
            return
        }

        let currentRewayah = self.rewayah
        let needThemeZebra = self.showThemes && pageThemeZebraVerseKeys[pageNumber] == nil
        let key = ReadingListContentKey(
            script: self.script,
            rewayah: currentRewayah,
            totalPages: self.totalPages,
            isDark: self.themeSpec.isDark,
            tajweedEnabled: self.effectiveTajweedEnabled,
            showThemes: needThemeZebra,
            translationIds: selectedTranslationIds.isEmpty ? [BayaanTranslationDefaults.editionId] : selectedTranslationIds,
            language: language,
            showTransliteration: currentRewayah == .hafs && (wbwShowTransliteration || showTransliterationInVerseMode),
            showInlineWords: self.wbwInlineEnabled
        )
        let canceller = MushafOperationCanceller()
        readingListCanceller = canceller
        let engine = self.engine

        readingListTask = Task.detached(priority: .userInitiated) { [weak self] in
            if Task.isCancelled || canceller.isCancelled { return }
            guard let content = ReadingListRowBuilder.content(
                page: pageNumber,
                key: key,
                dataSource: ds,
                canceller: canceller,
                verseUnits: { (try? engine.rewayahVerseUnitsForSurah(rewayah: key.rewayah, surah: $0)) ?? [] }
            ) else { return }
            if Task.isCancelled { return }
            await MainActor.run { [weak self] in
                guard let self, self.readingListGeneration == gen, !canceller.isCancelled else { return }
                if needThemeZebra {
                    self.pageThemeZebraVerseKeys[pageNumber] = content.shadedThemeVerses
                }
                self.verseByVerseItems = content.rows
            }
        }
    }

    /// Translations chosen on a page that has saved them itself.
    public func applySavedTranslationIds(_ ids: [String]) {
        selectedTranslationIds = ids.isEmpty ? [BayaanTranslationDefaults.editionId] : ids
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        }
    }

    func invalidateRenderedCaches() {
        loadedPages.removeAll()
        shapedPages.removeAll()
        pageDecorations.removeAll()
        pageBasmalaTexts.removeAll()
        hydratedBasmalaPages.removeAll()
        pageTajweedSpans.removeAll()
        pageRewayahDiffs.removeAll()
        pageAllahNameSpans.removeAll()
        pageAllahNameWordKeys.removeAll()
        pageThemeZebraVerseKeys.removeAll()
        qcfPages.removeAll()
        failedPages.removeAll()
    }
}
