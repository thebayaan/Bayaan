import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import SwiftUI
import XCTest

extension LiveRustMushafStudyAdapter {
    // MARK: - M2 4-Renderer Resolution, 20-Rewayah Taxonomy, Overlays & Drag Selection

    func resolveMushafRenderer(
        renderer: BayaanCoreModels.MushafRenderer,
        rewayah: BayaanCoreModels.RewayahId
    ) -> RendererResolutionModel {
        let ffi = rust.rawEngine.resolveMushafRenderer(
            renderer: Self.toFfiRenderer(renderer),
            rewayah: Self.toFfiRewayah(rewayah)
        )
        return Self.mapRendererResolution(ffi)
    }

    func rewayahTaxonomy() -> [RewayahTaxonomyEntryModel] {
        rust.rawEngine.rewayahTaxonomy().map(Self.mapTaxonomyEntry)
    }

    func resolveRewayahSlug(_ input: String) -> RewayahTaxonomyEntryModel? {
        rust.rawEngine.resolveRewayahSlug(input: input).map(Self.mapTaxonomyEntry)
    }

    func loadPageForRenderer(
        renderer: BayaanCoreModels.MushafRenderer,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16
    ) -> (layout: BayaanCoreModels.PageLayout, resolution: RendererResolutionModel)? {
        if let stub = stubPageLayouts[page] {
            let res = resolveMushafRenderer(renderer: renderer, rewayah: rewayah)
            return (stub, res)
        }
        guard let bundle = try? rust.rawEngine.loadPageForRenderer(
            renderer: Self.toFfiRenderer(renderer),
            rewayah: Self.toFfiRewayah(rewayah),
            pageNumber: page
        ) else {
            return nil
        }
        return (Self.mapPageLayout(bundle.layout), Self.mapRendererResolution(bundle.resolution))
    }

    func shapeMushafPageForRenderer(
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

    func shapeMushafPageForRenderer(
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
        guard let bundle = try? rust.rawEngine.shapeMushafPageForRenderer(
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

    func getPageRewayahDiffs(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16
    ) -> PageRewayahDiffsModel {
        guard let ffi = try? rust.rawEngine.getPageRewayahDiffs(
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

    func getRewayahBasmalaText(rewayah: BayaanCoreModels.RewayahId, surah: UInt16?) -> String {
        (try? rust.rawEngine.getRewayahBasmalaText(rewayah: Self.toFfiRewayah(rewayah), surah: surah)) ?? ""
    }

    func getPageAllahNameSpans(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        colorKey: String,
        darkMode: Bool
    ) -> [LineAllahNameSpansModel] {
        guard let lines = try? rust.rawEngine.getPageAllahNameSpansColored(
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

    func allahNameHighlightOptions() -> [AllahNameHighlightOptionModel] {
        rust.rawEngine.allahNameHighlightOptions().map { opt in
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

    func verseHighlightPalette() -> [VerseHighlightColorSpecModel] {
        rust.rawEngine.verseHighlightPalette().map { spec in
            VerseHighlightColorSpecModel(
                id: spec.id,
                rgbaCss: spec.rgbaCss,
                rgbHex: spec.rgbHex,
                argb: spec.argb,
                isBookmarkTint: spec.isBookmarkTint
            )
        }
    }

    func selectVerseUnitsInRange(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        startWordId: UInt32,
        currentWordId: UInt32?
    ) -> VerseUnitSelectionModel? {
        guard let sel = try? rust.rawEngine.selectVerseUnitsInRange(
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

    // MARK: - M2 QCF V4 Layout, Hit-Test & Font Manager

    func qcfGetPage(pageNumber: UInt16) -> QcfPageModel? {
        guard let ffi = rust.rawEngine.qcfGetPage(pageNumber: pageNumber) else { return nil }
        return QcfPageModel(
            pageNumber: ffi.pageNumber,
            lines: ffi.lines.map { line in
                let lt: BayaanCoreModels.MushafLineType = switch line.lineType {
                case .surahName: .surahName
                case .basmallah: .basmallah
                case .ayah: .ayah
                }
                return QcfLineModel(
                    lineNumber: line.lineNumber,
                    lineType: lt,
                    isCentered: line.isCentered,
                    surahNumber: line.surahNumber,
                    words: line.words.map { w in
                        QcfWordModel(
                            id: w.id,
                            surah: w.surah,
                            ayah: w.ayah,
                            position: w.position,
                            glyph: w.glyph,
                            isAyahEnd: w.isAyahEnd
                        )
                    }
                )
            }
        )
    }

    func qcfLineCount(pageNumber: UInt16) -> UInt8 {
        rust.rawEngine.qcfLineCount(pageNumber: pageNumber)
    }

    func patchQcfFontVariant(ttfBytes: Data, variant: QcfFontVariantKind) -> Data {
        guard variant != .v4 else { return ttfBytes }
        return BayaanFFI.patchQcfFontVariant(ttfBytes: ttfBytes, variant: variant.rawValue)
    }

    func layoutQcfPageByNumber(
        pageNumber: UInt16,
        fontTtfBytes: Data?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Bool
    ) -> [QcfPlacedLineModel] {
        guard let lines = try? rust.rawEngine.layoutQcfPageByNumber(
            pageNumber: pageNumber,
            fontTtfBytes: fontTtfBytes,
            contentWidth: contentWidth,
            contentHeight: contentHeight,
            contentMarginLeft: contentMarginLeft,
            paddingTop: paddingTop,
            baseLineHeight: baseLineHeight,
            centerOpeningPages: centerOpeningPages
        ) else {
            return []
        }
        return lines.map(Self.mapQcfPlacedLine)
    }

    func layoutQcfPageFromFontFile(
        pageNumber: UInt16,
        fontPath: String?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Bool
    ) -> [QcfPlacedLineModel] {
        guard let lines = try? rust.rawEngine.layoutQcfPageFromFontFile(
            pageNumber: pageNumber,
            fontPath: fontPath,
            contentWidth: contentWidth,
            contentHeight: contentHeight,
            contentMarginLeft: contentMarginLeft,
            paddingTop: paddingTop,
            baseLineHeight: baseLineHeight,
            centerOpeningPages: centerOpeningPages
        ) else {
            return []
        }
        return lines.map(Self.mapQcfPlacedLine)
    }

    func hitTestQcfPage(pageNumber: UInt16, x: Float, y: Float) -> QcfWordHitModel? {
        guard let hit = try? rust.rawEngine.hitTestQcfPage(pageNumber: pageNumber, x: x, y: y) else {
            return nil
        }
        return QcfWordHitModel(
            lineIndex: hit.lineIndex,
            lineNumber: hit.lineNumber,
            wordIndex: hit.wordIndex,
            wordId: hit.wordId,
            verseKey: BayaanCoreModels.VerseKey(surah: hit.verseKey.surah, ayah: hit.verseKey.ayah),
            position: hit.position,
            glyph: hit.glyph,
            isAyahEnd: hit.isAyahEnd,
            x: hit.x,
            yTop: hit.yTop,
            width: hit.width,
            height: hit.height
        )
    }

    func isQcfPageReady(documentsDir: String, pageNumber: UInt16) -> Bool {
        (try? rust.rawEngine.isQcfPageReady(documentsDir: documentsDir, pageNumber: pageNumber)) ?? false
    }

    func qcfFontPathForPage(documentsDir: String, pageNumber: UInt16) -> String? {
        try? rust.rawEngine.qcfFontPathForPage(documentsDir: documentsDir, pageNumber: pageNumber)
    }

    func planQcfPageDownload(documentsDir: String, pageNumber: UInt16) -> DownloadPlanModel? {
        try? rust.downloadPlanQcfFont(page: pageNumber, documentsDir: documentsDir)
    }

    func qcfCommitStagedFont(documentsDir: String, pageNumber: UInt16) -> String? {
        try? rust.rawEngine.qcfCommitStagedFont(documentsDir: documentsDir, pageNumber: pageNumber)
    }

    func qcfRecordTypefaceLoaded(
        pageNumber: UInt16,
        variant: QcfFontVariantKind,
        byteSize: UInt64
    ) -> QcfTypefaceInsertResultModel? {
        guard let res = try? rust.rawEngine.qcfRecordTypefaceLoaded(
            pageNumber: pageNumber,
            variant: variant.rawValue,
            byteSize: byteSize
        ) else {
            return nil
        }
        return QcfTypefaceInsertResultModel(
            evictedPage: res.evictedPage,
            evictedVariant: res.evictedVariant,
            liveCount: res.liveCount,
            capacity: res.capacity
        )
    }

    func qcfCacheStats(documentsDir: String) -> QcfCacheStatsModel? {
        guard let stats = try? rust.rawEngine.qcfCacheStats(documentsDir: documentsDir) else { return nil }
        return QcfCacheStatsModel(
            loadedTypefaces: stats.loadedTypefaces,
            capacity: stats.capacity,
            hits: stats.hits,
            misses: stats.misses,
            evictions: stats.evictions,
            estimatedMemoryBytes: stats.estimatedMemoryBytes,
            downloadedPagesOnDisk: stats.downloadedPagesOnDisk,
            diskBytes: stats.diskBytes,
            activeFamilies: stats.activeFamilies
        )
    }

    func qcfSweepLegacyFonts(documentsDir: String) -> QcfLegacyCleanupReportModel? {
        guard let report = try? rust.rawEngine.qcfSweepLegacyFonts(documentsDir: documentsDir) else {
            return nil
        }
        return QcfLegacyCleanupReportModel(
            removedLegacyFiles: report.removedLegacyFiles,
            removedStaleParts: report.removedStaleParts,
            freedBytes: report.freedBytes
        )
    }
}
