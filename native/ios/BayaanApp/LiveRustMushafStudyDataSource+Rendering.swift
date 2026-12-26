import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import Foundation

extension LiveRustMushafStudyDataSource {
    // MARK: - M2 4-Renderer Resolution, 20-Rewayah Taxonomy, Overlays & Drag Selection

    public func resolveMushafRenderer(
        renderer: BayaanCoreModels.MushafRenderer,
        rewayah: BayaanCoreModels.RewayahId
    ) -> RendererResolutionModel {
        let ffi = rustEngine.rawEngine.resolveMushafRenderer(
            renderer: Self.toFfiRenderer(renderer),
            rewayah: Self.toFfiRewayah(rewayah)
        )
        return Self.mapRendererResolution(ffi)
    }

    public func rewayahTaxonomy() -> [RewayahTaxonomyEntryModel] {
        rustEngine.rawEngine.rewayahTaxonomy().map(Self.mapTaxonomyEntry)
    }

    public func resolveRewayahSlug(_ input: String) -> RewayahTaxonomyEntryModel? {
        if let entry = rustEngine.rawEngine.resolveRewayahSlug(input: input) {
            return Self.mapTaxonomyEntry(entry)
        }
        // A reciter option carries the catalogue id of the recording instead of a slug.
        let reciters = try? rustEngine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        )
        guard let recording = reciters?.flatMap(\.rewayat).first(where: { $0.id == input }),
              let slug = rustEngine.resolveRewayatTeacherStudent(rawName: recording.rawName)?.canonicalRewayahId
        else {
            return nil
        }
        return rustEngine.rawEngine.resolveRewayahSlug(input: slug).map(Self.mapTaxonomyEntry)
    }

    public func loadPageForRenderer(
        renderer: BayaanCoreModels.MushafRenderer,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16
    ) -> (layout: BayaanCoreModels.PageLayout, resolution: RendererResolutionModel)? {
        guard let bundle = try? rustEngine.rawEngine.loadPageForRenderer(
            renderer: Self.toFfiRenderer(renderer),
            rewayah: Self.toFfiRewayah(rewayah),
            pageNumber: page
        ) else {
            return nil
        }
        return (Self.mapPageLayout(bundle.layout), Self.mapRendererResolution(bundle.resolution))
    }

    public func shapeMushafPageForRenderer(
        renderer: BayaanCoreModels.MushafRenderer,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        viewportWidth: Float,
        viewportHeight: Float,
        darkMode: Bool,
        tajweedEnabled: Bool,
        fontSizePx: Float?
    ) -> (page: ShapedPageModel, resolution: RendererResolutionModel)? {
        shapeMushafPageForRenderer(
            renderer: renderer,
            rewayah: rewayah,
            page: page,
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled,
            fontSizePx: fontSizePx,
            canceller: nil
        )
    }

    public func shapeMushafPageForRenderer(
        renderer: BayaanCoreModels.MushafRenderer,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        viewportWidth: Float,
        viewportHeight: Float,
        darkMode: Bool,
        tajweedEnabled: Bool,
        fontSizePx: Float?,
        canceller: MushafOperationCanceller?
    ) -> (page: ShapedPageModel, resolution: RendererResolutionModel)? {
        if canceller?.isCancelled == true { return nil }
        let token = UniFfiBayaanEngine.makeCancellationToken()
        canceller?.registerOnCancel { token.cancel() }
        guard let bundle = try? rustEngine.rawEngine.shapeMushafPageForRenderer(
            renderer: Self.toFfiRenderer(renderer),
            rewayah: Self.toFfiRewayah(rewayah),
            pageNumber: page,
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled,
            fontSizePx: fontSizePx,
            cancel: token
        ) else {
            return nil
        }
        let resolution = Self.mapRendererResolution(bundle.resolution)
        return (mapShapedPage(bundle.page, script: resolution.layoutScript, rewayah: rewayah), resolution)
    }

    public func getPageRewayahDiffs(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16
    ) -> PageRewayahDiffsModel {
        guard let ffi = try? rustEngine.rawEngine.getPageRewayahDiffs(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            pageNumber: page
        ) else {
            return PageRewayahDiffsModel(pageNumber: page, script: script, rewayah: rewayah)
        }
        return PageRewayahDiffsModel(
            pageNumber: ffi.pageNumber,
            script: script,
            rewayah: rewayah,
            diffBackgroundArgb: ffi.diffBackgroundArgb,
            silahColorArgb: ffi.silahColorArgb,
            wordDiffs: ffi.wordDiffs.map { d in
                RewayahWordDiffSpanModel(
                    lineNumber: d.lineNumber,
                    wordId: d.wordId,
                    verseKey: BayaanCoreModels.VerseKey(surah: d.verseKey.surah, ayah: d.verseKey.ayah),
                    position: d.position,
                    startChar: d.startChar,
                    endChar: d.endChar,
                    colorArgb: d.colorArgb
                )
            },
            silahSpans: ffi.silahSpans.map { s in
                RewayahSilahSpanModel(
                    lineNumber: s.lineNumber,
                    wordId: s.wordId,
                    verseKey: BayaanCoreModels.VerseKey(surah: s.verseKey.surah, ayah: s.verseKey.ayah),
                    position: s.position,
                    startChar: s.startChar,
                    endChar: s.endChar,
                    colorArgb: s.colorArgb
                )
            }
        )
    }

    public func getRewayahBasmalaText(rewayah: BayaanCoreModels.RewayahId, surah: UInt16?) -> String {
        (try? rustEngine.rawEngine.getRewayahBasmalaText(rewayah: Self.toFfiRewayah(rewayah), surah: surah))
            ?? "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ"
    }

    public func getPageAllahNameSpans(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        colorKey: String,
        darkMode: Bool
    ) -> [LineAllahNameSpansModel] {
        guard let lines = try? rustEngine.rawEngine.getPageAllahNameSpansColored(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            page: page,
            colorKey: colorKey,
            darkMode: darkMode
        ) else {
            return []
        }
        return lines.map { line in
            LineAllahNameSpansModel(
                lineNumber: line.lineNumber,
                colorHex: line.colorHex,
                spans: line.spans.map { s in
                    AllahNameSpanModel(
                        startByte: s.startByte,
                        endByte: s.endByte,
                        startChar: s.startChar,
                        endChar: s.endChar
                    )
                }
            )
        }
    }

    public func getPageAllahNameWordKeys(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16
    ) -> Set<String> {
        guard let keys = try? rustEngine.rawEngine.getPageAllahNameWordKeys(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            page: page
        ) else {
            return []
        }
        return Set(keys)
    }

    public func getPageThemeZebraEntries(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16
    ) -> [PageThemeZebraEntryModel] {
        guard let entries = try? rustEngine.rawEngine.getPageThemeZebraEntries(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            page: page
        ) else {
            return []
        }
        return entries.map { e in
            PageThemeZebraEntryModel(
                verseKey: BayaanCoreModels.VerseKey(surah: e.verseKey.surah, ayah: e.verseKey.ayah),
                themeIndex: e.themeIndex,
                isEvenTheme: e.isEvenTheme,
                theme: e.theme,
                ayahFrom: e.ayahFrom,
                ayahTo: e.ayahTo
            )
        }
    }

    public func allahNameHighlightOptions() -> [AllahNameHighlightOptionModel] {
        rustEngine.rawEngine.allahNameHighlightOptions().map { opt in
            AllahNameHighlightOptionModel(
                key: opt.key,
                label: opt.label,
                lightHex: opt.lightHex,
                darkHex: opt.darkHex,
                lightArgb: opt.lightArgb,
                darkArgb: opt.darkArgb
            )
        }
    }

    public func verseHighlightPalette() -> [VerseHighlightColorSpecModel] {
        rustEngine.rawEngine.verseHighlightPalette().map { spec in
            VerseHighlightColorSpecModel(
                id: spec.id,
                rgbaCss: spec.rgbaCss,
                rgbHex: spec.rgbHex,
                argb: spec.argb,
                isBookmarkTint: spec.isBookmarkTint
            )
        }
    }

    public func hitTestDetailed(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        viewportWidth: Float,
        viewportHeight: Float,
        x: Float,
        y: Float
    ) -> MushafTapHitModel? {
        guard let hit = try? rustEngine.rawEngine.hitTestDetailed(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            pageNumber: page,
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight,
            x: x,
            y: y
        ) else {
            return nil
        }
        return MushafTapHitModel(
            wordId: hit.wordId,
            verseKey: BayaanCoreModels.VerseKey(surah: hit.verseKey.surah, ayah: hit.verseKey.ayah),
            position: hit.position,
            lineIndex: hit.lineIndex,
            lineNumber: hit.lineNumber,
            wordIndexInLine: hit.wordIndexInLine,
            charStart: hit.charStart,
            charEnd: hit.charEnd,
            charIndex: hit.charIndex,
            isAyahEnd: hit.isAyahEnd,
            isUnnumberedFatihaBasmala: hit.isUnnumberedFatihaBasmala,
            unitKey: hit.unitKey,
            rect: MushafRect(x: hit.rect.x, y: hit.rect.y, width: hit.rect.width, height: hit.rect.height)
        )
    }

    public func selectVerseUnitsInRange(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        startWordId: UInt32,
        currentWordId: UInt32?
    ) -> VerseUnitSelectionModel? {
        guard let sel = try? rustEngine.rawEngine.selectVerseUnitsInRange(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            pageNumber: page,
            startWordId: startWordId,
            currentWordId: currentWordId
        ) else {
            return nil
        }
        return Self.mapVerseUnitSelection(sel)
    }

    public func selectVerseUnitsByPoints(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        viewportWidth: Float,
        viewportHeight: Float,
        startX: Float,
        startY: Float,
        currentX: Float,
        currentY: Float
    ) -> VerseUnitSelectionModel? {
        guard let sel = try? rustEngine.rawEngine.selectVerseUnitsByPoints(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            pageNumber: page,
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight,
            startX: startX,
            startY: startY,
            currentX: currentX,
            currentY: currentY
        ) else {
            return nil
        }
        return Self.mapVerseUnitSelection(sel)
    }

    public func getVerseByVersePageRange(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        startPage: UInt16,
        endPage: UInt16,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> [ReadingPageProjectionModel] {
        getVerseByVersePageRange(
            script: script,
            rewayah: rewayah,
            startPage: startPage,
            endPage: endPage,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled,
            canceller: nil
        )
    }

    public func getVerseByVersePageRange(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        startPage: UInt16,
        endPage: UInt16,
        darkMode: Bool,
        tajweedEnabled: Bool,
        canceller: MushafOperationCanceller?
    ) -> [ReadingPageProjectionModel] {
        if canceller?.isCancelled == true { return [] }
        let token = UniFfiBayaanEngine.makeCancellationToken()
        canceller?.registerOnCancel { token.cancel() }
        let numbering: BayaanFFI.NumberingSystem = rustEngine.currentLanguage() == .ar ? .arab : .latn
        guard let pages = try? rustEngine.rawEngine.getVerseByVersePageRange(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            startPage: startPage,
            endPage: endPage,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled,
            numbering: numbering,
            cancel: token
        ) else {
            return []
        }
        return pages.map { ffi in
            mapReadingPageProjection(ffi, script: script, rewayah: rewayah)
        }
    }
}
