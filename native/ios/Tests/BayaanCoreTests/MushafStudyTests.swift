import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import SwiftUI
import XCTest

// MARK: - Live Rust Adapter Bridging UniFfiBayaanEngine -> MushafStudyDataSource (Full M2 Coverage)

// @ai-start
// Internal so StudyStoreRegressionTests can use it too.
final class LiveRustMushafStudyAdapter: MushafStudyDataSource, @unchecked Sendable {
    // @ai-end
    private let rust: UniFfiBayaanEngine
    private let tajweedRulesById: [UInt8: BayaanCoreModels.TajweedRuleMeta]
    private let stubGharibSources: [WordStudySourceModel]?
    private let stubRasmSources: [WordStudySourceModel]?
    private let stubPageLayouts: [UInt16: BayaanCoreModels.PageLayout]

    init(
        rust: UniFfiBayaanEngine,
        stubGharibSources: [WordStudySourceModel]? = nil,
        stubRasmSources: [WordStudySourceModel]? = nil,
        stubPageLayouts: [UInt16: BayaanCoreModels.PageLayout] = [:]
    ) {
        self.rust = rust
        self.stubGharibSources = stubGharibSources
        self.stubRasmSources = stubRasmSources
        self.stubPageLayouts = stubPageLayouts
        self.tajweedRulesById = Dictionary(
            uniqueKeysWithValues: rust.tajweedRuleDefinitions().map { ($0.ruleId, $0) }
        )
    }

    private func mapTajweedSpan(_ span: BayaanFFI.FfiTajweedSpan) -> LineTajweedSpanModel {
        let meta = tajweedRulesById[span.ruleId]
        let hex = meta?.colorHex ?? String(format: "#%06X", span.colorArgb & 0x00FF_FFFF)
        return LineTajweedSpanModel(
            ruleKey: meta?.key ?? "rule_\(span.ruleId)",
            colorHex: hex,
            colorArgb: span.colorArgb,
            startChar: span.startChar,
            endChar: span.endChar
        )
    }

    private func mapShapedPage(
        _ ffi: BayaanFFI.FfiShapedPage,
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId
    ) -> ShapedPageModel {
        let lines = ffi.lines.map { line -> ShapedLineModel in
            let lineType: BayaanCoreModels.MushafLineType = switch line.lineType {
            case .ayah: .ayah
            case .basmallah: .basmallah
            case .surahName: .surahName
            }
            let alignment: BayaanCoreModels.LineAlignment = switch line.alignment {
            case .justifiedRtl: .justifiedRtl
            case .centeredRtl: .centeredRtl
            case .rightAlignedRtl: .rightAlignedRtl
            }
            let runs = line.words.map { w in
                ShapedWordRunModel(
                    wordId: w.wordId,
                    verseKey: BayaanCoreModels.VerseKey(surah: w.verseKey.surah, ayah: w.verseKey.ayah),
                    position: w.position,
                    text: w.text,
                    isAyahEnd: w.isAyahEnd,
                    x: w.x,
                    width: w.width,
                    glyphStart: w.glyphStart,
                    glyphLen: w.glyphLen
                )
            }
            return ShapedLineModel(
                lineNumber: line.lineNumber,
                lineType: lineType,
                alignment: alignment,
                surahNumber: line.surahNumber,
                isShaped: line.isShaped,
                text: line.text,
                fontFamily: line.fontFamily,
                fontSize: line.fontSize,
                effectiveFontSize: line.effectiveFontSize,
                ascent: line.ascent,
                descent: line.descent,
                xOffset: line.xOffset,
                y: line.y,
                width: line.width,
                height: line.height,
                basmFeatureEnabled: line.basmFeatureEnabled,
                words: runs,
                glyphs: line.glyphs.map { g in
                    PositionedGlyphModel(
                        glyphId: g.glyphId,
                        cluster: g.cluster,
                        xAdvance: g.xAdvance,
                        yAdvance: g.yAdvance,
                        xOffset: g.xOffset,
                        yOffset: g.yOffset,
                        x: g.x,
                        y: g.y,
                        wordId: g.wordId
                    )
                },
                tajweedSpans: line.tajweedSpans.map(mapTajweedSpan),
                // @ai-start
                fallbackGlyphs: line.fallbackGlyphs.map { g in
                    PositionedGlyphModel(
                        glyphId: g.glyphId,
                        cluster: g.cluster,
                        xAdvance: g.xAdvance,
                        yAdvance: g.yAdvance,
                        xOffset: g.xOffset,
                        yOffset: g.yOffset,
                        x: g.x,
                        y: g.y,
                        wordId: g.wordId
                    )
                },
                fallbackFontFamily: line.fallbackFontFamily
                // @ai-end
            )
        }
        return ShapedPageModel(
            pageNumber: ffi.pageNumber,
            script: script,
            rewayah: rewayah,
            isShaped: ffi.isShaped,
            viewportWidth: ffi.viewportWidth,
            viewportHeight: ffi.viewportHeight,
            lines: lines
        )
    }

    func shapeMushafPage(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        widthPx: Float,
        fontSizePx: Float,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> ShapedPageModel? {
        guard let shaped = try? rust.shapeMushafPage(
            script: script,
            rewayah: rewayah,
            page: page,
            widthPx: widthPx,
            fontSizePx: fontSizePx,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled
        ) else {
            return nil
        }
        return mapShapedPage(shaped, script: script, rewayah: rewayah)
    }

    func getPageDecorations(script: BayaanCoreModels.MushafScript, page: UInt16) -> PageDecorationsModel {
        getPageDecorationsForRewayah(script: script, rewayah: .hafs, page: page)
    }

    func getPageDecorationsForRewayah(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16
    ) -> PageDecorationsModel {
        guard let dec = try? rust.rawEngine.getPageDecorationsForRewayah(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            page: page,
            numbering: .latn
        ) else {
            return PageDecorationsModel(
                pageNumber: page,
                script: script,
                pageNumberLocalized: "\(page)",
                juzNumber: 1,
                hizbNumber: 1,
                rubNumber: 1,
                juzLabelEn: "Juz 1",
                hizbLabelEn: "Hizb 1",
                primarySurahNumber: nil,
                primarySurahNameAr: nil,
                primarySurahNameEn: nil,
                surahBanners: [],
                basmalaMarkers: [],
                isHizbBoundary: false
            )
        }
        let banners = dec.surahBanners.map { b in
            SurahBannerDescriptorModel(
                surahNumber: b.surahNumber,
                lineNumber: b.lineNumber,
                nameArabic: b.nameArabic,
                nameArabicPrefixed: b.nameArabicPrefixed,
                nameEnglish: b.nameEnglish,
                revelationPlace: b.revelationPlace == .makkah ? .makkah : .madinah,
                revelationLabelAr: b.revelationLabelAr,
                ayahCount: b.ayahCount,
                ayahCountLocalized: b.ayahCountLocalized,
                bismillahPre: b.bismillahPre,
                v4IconLigature: b.v4IconLigature,
                v4NameLigature: b.v4NameLigature
            )
        }
        let basmalas = dec.basmalaMarkers.map { m in
            BasmalaMarkerModel(
                lineNumber: m.lineNumber,
                surahNumber: m.surahNumber,
                text: m.text,
                useBasmOpentypeFeature: m.useBasmOpentypeFeature
            )
        }
        return PageDecorationsModel(
            pageNumber: dec.pageNumber,
            script: script,
            pageNumberLocalized: dec.pageNumberLocalized,
            juzNumber: dec.juzNumber ?? 1,
            hizbNumber: dec.hizbNumber ?? 1,
            rubNumber: dec.rubNumber ?? 1,
            juzLabelEn: dec.juzLabelEn ?? "Juz \(dec.juzNumber ?? 1)",
            hizbLabelEn: dec.hizbLabelEn ?? "Hizb \(dec.hizbNumber ?? 1)",
            primarySurahNumber: dec.primarySurahNumber,
            primarySurahNameAr: dec.primarySurahNameAr,
            primarySurahNameEn: dec.primarySurahNameEn,
            surahBanners: banners,
            basmalaMarkers: basmalas,
            isHizbBoundary: !dec.divisionMarkers.isEmpty
        )
    }

    func getPageTajweedSpans(
        script: BayaanCoreModels.MushafScript,
        page: UInt16,
        darkMode: Bool
    ) -> [LineTajweedSpansModel] {
        getPageTajweedSpansForRewayah(script: script, rewayah: .hafs, page: page, darkMode: darkMode)
    }

    func getPageTajweedSpansForRewayah(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        darkMode: Bool
    ) -> [LineTajweedSpansModel] {
        guard let lines = try? rust.rawEngine.getPageTajweedSpansForRewayah(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            page: page,
            darkMode: darkMode
        ) else {
            return []
        }
        return lines.map { line in
            LineTajweedSpansModel(
                lineNumber: line.lineNumber,
                spans: line.spans.map(mapTajweedSpan)
            )
        }
    }

    func getVerseTajweedSpans(
        verseKey: BayaanCoreModels.VerseKey,
        text: String,
        darkMode: Bool
    ) -> [LineTajweedSpanModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let spans = try? rust.rawEngine.getVerseTajweedSpans(
            verseKey: ffiKey,
            text: text,
            darkMode: darkMode
        ) else {
            return []
        }
        return spans.map(mapTajweedSpan)
    }

    func getWordTajweedSpans(
        verseKey: BayaanCoreModels.VerseKey,
        wordPosition: UInt16,
        text: String,
        darkMode: Bool
    ) -> [LineTajweedSpanModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let spans = try? rust.rawEngine.getWordTajweedSpans(
            verseKey: ffiKey,
            wordPosition: wordPosition,
            text: text,
            darkMode: darkMode
        ) else {
            return []
        }
        return spans.map(mapTajweedSpan)
    }

    func getPageAllahNameWordKeys(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16
    ) -> Set<String> {
        guard let keys = try? rust.rawEngine.getPageAllahNameWordKeys(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            page: page
        ) else {
            return []
        }
        return Set(keys)
    }

    func getPageThemeZebraEntries(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16
    ) -> [PageThemeZebraEntryModel] {
        guard let entries = try? rust.rawEngine.getPageThemeZebraEntries(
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

    func getPageSpread(script: BayaanCoreModels.MushafScript, page: UInt16) -> PageSpreadModel {
        guard let spread = try? rust.getPageSpread(script: script, page: page) else {
            let total = script.totalPages
            let right = page % 2 == 1 ? page : max(1, page - 1)
            let left = min(total, right + 1)
            return PageSpreadModel(
                script: script,
                spreadIndex: (right - 1) / 2,
                totalSpreads: (total + 1) / 2,
                rightPage: right,
                leftPage: left,
                activePage: page,
                facingGap: 0
            )
        }
        return PageSpreadModel(
            script: script,
            spreadIndex: spread.spreadIndex,
            totalSpreads: spread.totalSpreads,
            rightPage: spread.rightPage,
            leftPage: spread.leftPage,
            activePage: spread.activePage,
            facingGap: spread.facingGap
        )
    }

    private func mapReadingPageProjection(
        _ proj: BayaanFFI.FfiReadingPageProjection,
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId
    ) -> ReadingPageProjectionModel {
        var surahBasmalas: [UInt16: String] = [:]
        var verses: [ReadingVerseProjectionModel] = []
        for entry in proj.entries {
            switch entry {
            case let .surahHeader(banner, basmala):
                if let basmala, !basmala.text.isEmpty {
                    surahBasmalas[banner.surahNumber] = basmala.text
                }
            case let .verse(v):
                let vk = BayaanCoreModels.VerseKey(surah: v.verseKey.surah, ayah: v.verseKey.ayah)
                let readingWords = v.words.map { w in
                    ReadingWordProjectionModel(
                        wordId: w.wordId,
                        verseKey: BayaanCoreModels.VerseKey(surah: w.verseKey.surah, ayah: w.verseKey.ayah),
                        dkPosition: w.dkPosition,
                        qulPosition: w.qulPosition,
                        text: w.text,
                        isAyahEnd: w.isAyahEnd,
                        startChar: w.startChar,
                        endChar: w.endChar,
                        tajweedSpans: w.tajweedSpans.map(mapTajweedSpan)
                    )
                }
                let words = readingWords.filter { !$0.isAyahEnd }.map { rw in
                    BayaanCoreModels.WbwWord(
                        id: rw.wordId,
                        verseKey: rw.verseKey,
                        position: rw.effectiveWordPosition,
                        textUthmani: rw.text,
                        translation: "",
                        transliteration: ""
                    )
                }
                let allahSpans = v.allahNameSpans.map { s in
                    AllahNameSpanModel(
                        startByte: s.startByte,
                        endByte: s.endByte,
                        startChar: s.startChar,
                        endChar: s.endChar
                    )
                }
                verses.append(
                    ReadingVerseProjectionModel(
                        verseKey: vk,
                        rowKey: v.rowKey,
                        unitKey: v.unitKey,
                        displayLabel: v.displayLabel,
                        rewayahAyah: v.rewayahAyah,
                        isUnnumberedBasmala: v.isUnnumberedBasmala,
                        hafsKeys: v.hafsKeys,
                        hafsAnchor: v.hafsAnchor,
                        arabicText: v.arabicText,
                        tajweedSpans: v.tajweedSpans.map(mapTajweedSpan),
                        allahNameSpans: allahSpans,
                        readingWords: readingWords,
                        words: words
                    )
                )
            }
        }
        return ReadingPageProjectionModel(
            pageNumber: proj.pageNumber,
            script: script,
            rewayah: rewayah,
            juzNumber: proj.juzNumber ?? 1,
            hizbNumber: proj.hizbNumber ?? 1,
            surahBasmalas: surahBasmalas,
            verses: verses
        )
    }

    func getVerseByVersePage(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> ReadingPageProjectionModel {
        guard let proj = try? rust.rawEngine.getVerseByVersePageForRewayah(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            page: page,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled,
            numbering: .latn
        ) else {
            return ReadingPageProjectionModel(
                pageNumber: page,
                script: script,
                rewayah: rewayah,
                juzNumber: 1,
                hizbNumber: 1,
                verses: []
            )
        }
        return mapReadingPageProjection(proj, script: script, rewayah: rewayah)
    }

    func getVerseByVersePageRange(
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
        guard let pages = try? rust.rawEngine.getVerseByVersePageRange(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            startPage: startPage,
            endPage: endPage,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled,
            numbering: .latn,
            cancel: token
        ) else {
            return []
        }
        return pages.map { mapReadingPageProjection($0, script: script, rewayah: rewayah) }
    }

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

    // MARK: - Word Study, Separate 'similar' & 'phrases', I'rab Books & Roots

    func getAvailableTranslations() -> [TranslationEditionModel] {
        guard let rows = try? rust.rawEngine.listTranslationCatalog(lang: nil) else { return [] }
        return rows.map { row in
            TranslationEditionModel(
                identifier: row.identifier,
                name: row.name,
                englishName: row.englishName,
                language: row.language,
                direction: row.direction == .rtl ? .rtl : .ltr
            )
        }
    }

    func getAvailableTafaseer() -> [TafseerEditionModel] {
        guard let rows = try? rust.rawEngine.listTafseerCatalog(lang: nil) else { return [] }
        return rows.map { row in
            TafseerEditionModel(
                identifier: row.identifier,
                name: row.name,
                englishName: row.englishName,
                authorName: row.authorName,
                language: row.language,
                direction: row.direction == .rtl ? .rtl : .ltr
            )
        }
    }

    func getParallelTranslations(
        verseKey: BayaanCoreModels.VerseKey,
        editionIds: [String]
    ) -> [VerseTranslationModel] {
        guard let rows = try? rust.getVerseTranslations(
            surah: verseKey.surah,
            ayah: verseKey.ayah,
            editionIds: editionIds
        ) else {
            return []
        }
        return rows.map { row in
            VerseTranslationModel(
                editionId: row.editionId,
                editionName: row.editionName,
                language: row.language,
                direction: row.direction == .rtl ? .rtl : .ltr,
                verseKey: verseKey,
                text: row.text,
                footnotes: row.footnotes
            )
        }
    }

    // @ai-start
    private static func tafseerSpan(_ span: BayaanFFI.FfiTafseerInlineSpan) -> TafseerInlineSpanModel {
        let kind: TafseerSpanKindModel
        switch span.kind {
        case .text: kind = .text
        case .narrator: kind = .narrator
        case .hadith: kind = .hadith
        case .quranQuote: kind = .quranQuote
        case .reference: kind = .reference
        }
        return TafseerInlineSpanModel(kind: kind, text: span.text)
    }
    // @ai-end

    func getVerseTafseer(verseKey: BayaanCoreModels.VerseKey, editionId: String) -> VerseTafseerModel {
        if let first = try? rust.getVerseTafaseer(
            surah: verseKey.surah,
            ayah: verseKey.ayah,
            editionIds: [editionId]
        ).first {
            let nodes: [TafseerSectionNodeModel] = first.sections.map { node in
                switch node {
                case .heading(_, let text): return .heading(text: text)
                // @ai-start
                case .paragraph(let spans): return .paragraph(spans: spans.map(Self.tafseerSpan))
                // @ai-end
                }
            }
            return VerseTafseerModel(
                editionId: first.editionId,
                editionName: first.editionName,
                authorName: first.authorName,
                language: first.language,
                direction: first.direction == .rtl ? .rtl : .ltr,
                surahNumber: first.surahNumber,
                fromAyah: first.fromAyah,
                toAyah: first.toAyah,
                groupVerseKey: first.groupVerseKey,
                rawHtml: first.rawHtml,
                plainText: first.plainText,
                sections: nodes
            )
        }
        return VerseTafseerModel(
            editionId: editionId,
            editionName: editionId,
            authorName: "",
            language: "en",
            direction: .ltr,
            surahNumber: verseKey.surah,
            fromAyah: verseKey.ayah,
            toAyah: verseKey.ayah,
            groupVerseKey: verseKey.keyString,
            rawHtml: "",
            plainText: "",
            sections: []
        )
    }

    func getWbwWords(verseKey: BayaanCoreModels.VerseKey, language: BayaanCoreModels.LanguageCode) -> [BayaanCoreModels.WbwWord] {
        rust.wbwForVerse(verseKey: verseKey, language: language)
    }

    func getWordStudy(verseKey: BayaanCoreModels.VerseKey) -> WordStudyBundleModel {
        let tab = getWordStudyWordsTab(verseKey: verseKey, language: .en)
        return WordStudyBundleModel(
            verseKey: verseKey,
            irabWords: tab.irabWords,
            irabPassages: [],
            gharibEntries: tab.gharibEntries,
            rasmNotes: tab.rasmNotes,
            sources: getGharibSources() + getRasmSources()
        )
    }

    func getSimilarVerses(verseKey: BayaanCoreModels.VerseKey) -> [SimilarVerseGroupModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let groups = try? rust.rawEngine.similarVerses(verseKey: ffiKey) else { return [] }
        return groups.map { g in
            SimilarVerseGroupModel(
                sourceVerseKey: BayaanCoreModels.VerseKey(surah: g.sourceVerseKey.surah, ayah: g.sourceVerseKey.ayah),
                phraseId: g.phraseId,
                sourceFrom: g.sourceFrom,
                sourceTo: g.sourceTo,
                surahsCount: g.surahsCount,
                ayahsCount: g.ayahsCount,
                matches: g.matches.map(Self.mapSimilarMatch)
            )
        }
    }

    func getSimilarVerseMatches(verseKey: BayaanCoreModels.VerseKey, minScore: UInt16) -> [SimilarVerseMatchModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let matches = try? rust.rawEngine.studySimilarVerses(verseKey: ffiKey, minScore: minScore) else {
            return []
        }
        return matches.map(Self.mapSimilarMatch)
    }

    func getSharedPhrases(verseKey: BayaanCoreModels.VerseKey) -> [SharedPhraseGroupModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let groups = try? rust.rawEngine.studySharedPhrases(verseKey: ffiKey) else {
            return []
        }
        return groups.map { g in
            SharedPhraseGroupModel(
                phraseId: g.phraseId,
                sourceVerseKey: BayaanCoreModels.VerseKey(surah: g.sourceVerseKey.surah, ayah: g.sourceVerseKey.ayah),
                sourceFrom: g.sourceFrom,
                sourceTo: g.sourceTo,
                surahsCount: g.surahsCount,
                ayahsCount: g.ayahsCount,
                totalOccurrences: g.totalOccurrences,
                matches: g.matches.map(Self.mapSimilarMatch)
            )
        }
    }

    // @ai-start
    func getMushafWordSlots(
        verseKey: BayaanCoreModels.VerseKey,
        rewayah: BayaanCoreModels.RewayahId
    ) -> [SharedPhraseText.Slot] {
        let words = try? rust.rawEngine.mushafVerseWords(
            script: .madani1421,
            rewayah: Self.toFfiRewayah(rewayah),
            verseKey: BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        )
        return (words ?? []).map { SharedPhraseText.Slot(position: $0.position, text: $0.text) }
    }
    // @ai-end

    func hasSimilarVerses(verseKey: BayaanCoreModels.VerseKey) -> Bool {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        return (try? rust.rawEngine.studyHasSimilarVerses(verseKey: ffiKey)) ?? false
    }

    func hasSharedPhrases(verseKey: BayaanCoreModels.VerseKey) -> Bool {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        return (try? rust.rawEngine.studyHasSharedPhrases(verseKey: ffiKey)) ?? false
    }

    func getIrabBooks() -> [IrabBookInfoModel] {
        guard let books = try? rust.rawEngine.irabBooks() else { return [] }
        return books.map { IrabBookInfoModel(id: $0.id, nameAr: $0.nameAr, authorAr: $0.authorAr) }
    }

    func getIrabBookPassages(verseKeys: [BayaanCoreModels.VerseKey]) -> [IrabBookPassagesModel] {
        let ffiKeys = verseKeys.map { BayaanFFI.VerseKey(surah: $0.surah, ayah: $0.ayah) }
        guard let list = try? rust.rawEngine.irabBookPassagesForVerses(verseKeys: ffiKeys) else {
            return []
        }
        return list.map(Self.mapIrabBookPassages)
    }

    func getGharibSources() -> [WordStudySourceModel] {
        if let stubGharibSources { return stubGharibSources }
        guard let sources = try? rust.rawEngine.gharibSources() else { return [] }
        return sources.map(Self.mapWordStudySource)
    }

    func getRasmSources() -> [WordStudySourceModel] {
        if let stubRasmSources { return stubRasmSources }
        guard let sources = try? rust.rawEngine.rasmSources() else { return [] }
        return sources.map(Self.mapWordStudySource)
    }

    func getVerseReadings(verseKey: BayaanCoreModels.VerseKey) -> [WordReadingSlotModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let slots = try? rust.rawEngine.mushafVerseReadings(verseKey: ffiKey) else {
            return []
        }
        return slots.map(Self.mapWordReadingSlot)
    }

    func getVerseTransliteration(verseKey: BayaanCoreModels.VerseKey) -> String {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        return (try? rust.rawEngine.getVerseTransliteration(verseKey: ffiKey)) ?? ""
    }

    func getWordStudyWordsTab(
        verseKey: BayaanCoreModels.VerseKey,
        language: BayaanCoreModels.LanguageCode?
    ) -> WordStudyWordsTabModel {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        let ffiLang = language.map(Self.toFfiLanguage)
        guard let tab = try? rust.rawEngine.getWordStudyWordsTab(verseKey: ffiKey, language: ffiLang) else {
            return WordStudyWordsTabModel(verseKey: verseKey)
        }
        return WordStudyWordsTabModel(
            verseKey: verseKey,
            wbwWords: tab.wbwWords.map { w in
                BayaanCoreModels.WbwWord(
                    id: w.id,
                    verseKey: BayaanCoreModels.VerseKey(surah: w.verseKey.surah, ayah: w.verseKey.ayah),
                    position: w.position,
                    textUthmani: w.textUthmani ?? "",
                    translation: w.translation,
                    transliteration: w.transliteration ?? ""
                )
            },
            irabWords: tab.irabWords.map { w in
                IrabWordModel(
                    verseKey: BayaanCoreModels.VerseKey(surah: w.verseKey.surah, ayah: w.verseKey.ayah),
                    position: w.position,
                    entries: w.entries.map { e in
                        let kind: IrabEntryKindModel = switch e.kind {
                        case .prefix: .prefix
                        case .stem: .stem
                        case .suffix: .suffix
                        case .implied: .implied
                        case .phrase: .phrase
                        case .alt: .alt
                        }
                        return IrabEntryModel(kind: kind, label: e.label, text: e.text, spanFrom: e.spanFrom, spanTo: e.spanTo)
                    },
                    agreed: w.agreed,
                    morph: w.morph.map { MorphFactModel(label: $0.label, value: $0.value) }
                )
            },
            gharibEntries: tab.gharibEntries.map { g in
                GharibEntryModel(
                    verseKey: BayaanCoreModels.VerseKey(surah: g.verseKey.surah, ayah: g.verseKey.ayah),
                    sourceId: g.sourceId,
                    ord: g.ord,
                    wordFrom: g.wordFrom,
                    wordTo: g.wordTo,
                    tier: g.tier,
                    headword: g.headword,
                    gloss: g.gloss,
                    note: g.note,
                    part: g.part,
                    page: g.page
                )
            },
            rasmNotes: tab.rasmNotes.map { r in
                let kind: RasmKindModel = switch r.kind {
                case .hadhf: .hadhf
                case .ziyada: .ziyada
                case .badal: .badal
                case .hamz: .hamz
                case .wasl: .wasl
                case .fasl: .fasl
                }
                let basis: RasmBasisModel = switch r.basis {
                case .sign: .sign
                case .rule: .rule
                case .reviewed: .reviewed
                case .unconfirmed: .unconfirmed
                }
                return RasmNoteModel(
                    verseKey: BayaanCoreModels.VerseKey(surah: r.verseKey.surah, ayah: r.verseKey.ayah),
                    wordFrom: r.wordFrom,
                    wordTo: r.wordTo,
                    imlaei: r.imlaei,
                    kind: kind,
                    standard: r.standard,
                    mushaf: r.mushaf,
                    markFrom: r.markFrom,
                    markTo: r.markTo,
                    basis: basis,
                    reviewed: r.reviewed
                )
            },
            rewayahReadings: tab.rewayahReadings.map(Self.mapWordReadingSlot),
            transliteration: tab.transliteration
        )
    }

    func getWordStudyBooksTab(verseKeys: [BayaanCoreModels.VerseKey]) -> WordStudyBooksTabModel {
        let ffiKeys = verseKeys.map { BayaanFFI.VerseKey(surah: $0.surah, ayah: $0.ayah) }
        guard let tab = try? rust.rawEngine.getWordStudyBooksTab(verseKeys: ffiKeys) else {
            return WordStudyBooksTabModel(verseKeys: verseKeys, books: [])
        }
        return WordStudyBooksTabModel(
            verseKeys: tab.verseKeys.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
            books: tab.books.map(Self.mapIrabBookPassages)
        )
    }

    func searchAllRoots(query: String?) -> [QuranRootModel] {
        guard let all = try? rust.rawEngine.searchAllRoots() else { return [] }
        let trimmed = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let filtered = trimmed.isEmpty ? all : all.filter { $0.root.contains(trimmed) }
        return filtered.map { QuranRootModel(id: $0.id, root: $0.root, words: $0.words, ayahs: $0.ayahs) }
    }

    func searchRootLemmas(rootId: UInt32) -> [QuranRootLemmaModel] {
        guard let lemmas = try? rust.rawEngine.searchRootLemmas(rootId: rootId) else { return [] }
        return lemmas.map {
            QuranRootLemmaModel(
                id: $0.id,
                rootId: $0.rootId,
                lemma: $0.lemma,
                words: $0.words,
                ayahs: $0.ayahs,
                postings: $0.postings
            )
        }
    }

    func searchRootById(rootId: UInt32, lemmaId: UInt32?) -> RootSearchHitsModel? {
        guard let ffi = try? rust.rawEngine.searchRootById(rootId: rootId, lemmaId: lemmaId) else {
            return nil
        }
        return mapRootSearchHits(ffi)
    }

    func searchRoot(rootText: String) -> RootSearchHitsModel? {
        guard let ffi = try? rust.rawEngine.searchRoot(rootText: rootText) else {
            return nil
        }
        return mapRootSearchHits(ffi)
    }

    private func mapRootSearchHits(_ ffi: BayaanFFI.FfiRootSearchHits) -> RootSearchHitsModel {
        let root = QuranRootModel(
            id: ffi.root.id,
            root: ffi.root.root,
            words: ffi.root.words,
            ayahs: ffi.root.ayahs
        )
        let lemmas = ffi.lemmas.map { l in
            QuranRootLemmaModel(
                id: l.id,
                rootId: l.rootId,
                lemma: l.lemma,
                words: l.words,
                ayahs: l.ayahs,
                postings: ""
            )
        }
        let hits = ffi.hits.map { h -> BayaanCoreModels.SearchHit in
            let vk = BayaanCoreModels.VerseKey(surah: h.verseKey.surah, ayah: h.verseKey.ayah)
            let page = (try? rust.pageForVerse(script: .madani1421, verseKey: vk)) ?? 1
            return BayaanCoreModels.SearchHit(
                verseKey: vk,
                arabicSnippet: h.snippet ?? "",
                translationSnippet: "",
                pageNumber: page,
                score: h.score
            )
        }
        return RootSearchHitsModel(root: root, lemmas: lemmas, hits: hits)
    }

    func getAyahTheme(verseKey: BayaanCoreModels.VerseKey) -> AyahThemeInfo {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        if let first = try? rust.rawEngine.themesForVerse(verseKey: ffiKey).first {
            return AyahThemeInfo(
                verseKey: verseKey,
                themeTitle: first.theme,
                summary: "Passage \(first.surahNumber):\(first.ayahFrom)–\(first.ayahTo) (\(first.totalAyahs) ayahs)",
                surahId: first.surahNumber,
                ayahFrom: first.ayahFrom,
                ayahTo: first.ayahTo,
                tags: first.keywords,
                relatedVerses: [verseKey]
            )
        }
        return AyahThemeInfo(
            verseKey: verseKey,
            themeTitle: "",
            summary: "",
            surahId: verseKey.surah,
            ayahFrom: verseKey.ayah,
            ayahTo: verseKey.ayah,
            tags: [],
            relatedVerses: [verseKey]
        )
    }

    func getVerseArabicText(
        verseKey: BayaanCoreModels.VerseKey,
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId
    ) -> String {
        (try? rust.verseArabicText(rewayah: rewayah, verseKey: verseKey)) ?? ""
    }

    /// CRITICAL: Always derive word audio URL strictly from 1-based word-only `wordPosition` via Rust
    /// `wordAudioUrl` (NEVER pass through DB's broken total-token `audio_url`!).
    func buildWbwAudioUrl(verseKey: BayaanCoreModels.VerseKey, wordPosition: UInt16, explicitUrl: String?) -> String {
        _ = explicitUrl
        return (try? BayaanFFI.wordAudioUrl(surah: verseKey.surah, ayah: verseKey.ayah, wordPosition: wordPosition))
            ?? (try? rust.buildWbwWordAudioUrl(surah: verseKey.surah, ayah: verseKey.ayah, position: wordPosition))
            ?? ""
    }

    func setVerseHighlight(verseKey: BayaanCoreModels.VerseKey, swatchKeyOrHex: String, pageNumber: UInt16?) {
        let color: FfiHighlightColor = switch swatchKeyOrHex.lowercased() {
        case "green", "#b8f0c0": .green
        case "blue", "#b0d4ff": .blue
        case "orange", "#ffd4b0": .orange
        case "purple", "#d4b0ff": .purple
        default: .yellow
        }
        _ = try? rust.setVerseHighlightColor(
            id: "hl-\(verseKey.keyString)",
            verseKey: verseKey,
            color: color,
            pageNumber: pageNumber,
            nowMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
    }

    func removeHighlight(verseKey: BayaanCoreModels.VerseKey) {
        _ = try? rust.deleteHighlightsForVerse(verseKey: verseKey)
    }

    func getAvailableReciters() -> [ReciterOptionModel] {
        guard let rows = try? rust.searchReciters(query: nil, rewayahFilter: nil, styleFilter: nil, favoritesOnly: false) else {
            return []
        }
        return rows.map { rec in
            let stream = rec.rewayat.first(where: \.hasTimestamps) ?? rec.rewayat.first
            return ReciterOptionModel(
                id: rec.id,
                name: rec.name,
                style: stream?.rawStyle ?? "Murattal",
                rewayahId: stream?.id ?? "hafs",
                audioServerUrl: stream?.serverUrl ?? "",
                hasTimestamps: stream?.hasTimestamps ?? rec.hasFollowAlongTimestamps
            )
        }
    }

    // MARK: - FFI Enum & Model Mappers

    private static func toFfiRenderer(_ r: BayaanCoreModels.MushafRenderer) -> BayaanFFI.MushafRenderer {
        switch r {
        case .dkV1: return .dkV1
        case .dkV2: return .dkV2
        case .dkIndopak: return .dkIndopak
        case .qcfV2: return .qcfV2
        }
    }

    private static func fromFfiRenderer(_ r: BayaanFFI.MushafRenderer) -> BayaanCoreModels.MushafRenderer {
        switch r {
        case .dkV1: return .dkV1
        case .dkV2: return .dkV2
        case .dkIndopak: return .dkIndopak
        case .qcfV2: return .qcfV2
        }
    }

    private static func toFfiScript(_ s: BayaanCoreModels.MushafScript) -> BayaanFFI.MushafScript {
        switch s {
        case .madani1405: return .madani1405
        case .madani1421: return .madani1421
        case .madani1441: return .madani1441
        case .indoPak: return .indoPak
        case .qcfV1: return .qcfV1
        case .qcfV2: return .qcfV2
        }
    }

    private static func fromFfiScript(_ s: BayaanFFI.MushafScript) -> BayaanCoreModels.MushafScript {
        switch s {
        case .madani1405: return .madani1405
        case .madani1421: return .madani1421
        case .madani1441: return .madani1441
        case .indoPak: return .indoPak
        case .qcfV1: return .qcfV1
        case .qcfV2: return .qcfV2
        }
    }

    private static func toFfiRewayah(_ r: BayaanCoreModels.RewayahId) -> BayaanFFI.RewayahId {
        switch r {
        case .hafs: return .hafs
        case .warsh: return .warsh
        case .qalun: return .qalun
        case .shubah: return .shubah
        case .duri: return .duri
        case .susi: return .susi
        case .bazzi: return .bazzi
        case .qunbul: return .qunbul
        }
    }

    private static func fromFfiRewayah(_ r: BayaanFFI.RewayahId) -> BayaanCoreModels.RewayahId {
        switch r {
        case .hafs: return .hafs
        case .warsh: return .warsh
        case .qalun: return .qalun
        case .shubah: return .shubah
        case .duri: return .duri
        case .susi: return .susi
        case .bazzi: return .bazzi
        case .qunbul: return .qunbul
        }
    }

    private static func toFfiLanguage(_ l: BayaanCoreModels.LanguageCode) -> BayaanFFI.LanguageCode {
        switch l {
        case .en: return .en
        case .ar: return .ar
        case .id: return .id
        case .ur: return .ur
        case .tr: return .tr
        case .fr: return .fr
        case .bn: return .bn
        case .ms: return .ms
        case .fa: return .fa
        case .es: return .es
        case .de: return .de
        case .ru: return .ru
        case .hi: return .hi
        case .sw: return .sw
        case .ha: return .ha
        case .uz: return .uz
        case .bs: return .bs
        case .nl: return .nl
        case .ml: return .ml
        case .ta: return .ta
        }
    }

    private static func mapRendererResolution(_ ffi: BayaanFFI.FfiRendererResolution) -> RendererResolutionModel {
        RendererResolutionModel(
            requestedRenderer: fromFfiRenderer(ffi.requestedRenderer),
            effectiveRenderer: fromFfiRenderer(ffi.effectiveRenderer),
            rewayah: fromFfiRewayah(ffi.rewayah),
            totalPages: ffi.totalPages,
            isCompatible: ffi.isCompatible,
            hafsOnlyGated: ffi.hafsOnlyGated,
            usesQcfGlyphs: ffi.usesQcfGlyphs,
            usesDkFallback: ffi.usesDkFallback,
            dkFontFamily: ffi.dkFontFamily,
            layoutScript: fromFfiScript(ffi.layoutScript),
            tajweedAllowed: ffi.tajweedAllowed,
            countsFatihahBasmala: ffi.countsFatihahBasmala,
            fallbackReason: ffi.fallbackReason
        )
    }

    private static func mapTaxonomyEntry(_ ffi: BayaanFFI.FfiRewayahTaxonomyEntry) -> RewayahTaxonomyEntryModel {
        RewayahTaxonomyEntryModel(
            slug: ffi.slug,
            bundledId: ffi.bundledId.map(fromFfiRewayah),
            qariId: ffi.qariId,
            hasTextData: ffi.hasTextData,
            hasDiffData: ffi.hasDiffData,
            shortNameEn: ffi.shortNameEn,
            longNameEn: ffi.longNameEn,
            shortNameArabic: ffi.shortNameArabic,
            longNameArabic: ffi.longNameArabic
        )
    }

    private static func mapPageLayout(_ ffi: BayaanFFI.PageLayout) -> BayaanCoreModels.PageLayout {
        BayaanCoreModels.PageLayout(
            pageNumber: ffi.pageNumber,
            script: fromFfiScript(ffi.script),
            rewayah: fromFfiRewayah(ffi.rewayah),
            juzNumber: ffi.juzNumber ?? 1,
            hizbNumber: ffi.hizbNumber ?? 1,
            lines: ffi.lines.map { line in
                let lt: BayaanCoreModels.MushafLineType = switch line.lineType {
                case .surahName: .surahName
                case .basmallah: .basmallah
                case .ayah: .ayah
                }
                return BayaanCoreModels.MushafLine(
                    lineNumber: line.lineNumber,
                    lineType: lt,
                    isCentered: line.isCentered,
                    surahNumber: line.surahNumber,
                    words: line.words.map { w in
                        BayaanCoreModels.MushafWord(
                            id: w.id,
                            verseKey: BayaanCoreModels.VerseKey(surah: w.verseKey.surah, ayah: w.verseKey.ayah),
                            position: w.position,
                            text: w.text,
                            isAyahEnd: w.isAyahEnd
                        )
                    }
                )
            }
        )
    }

    private static func mapVerseUnitSelection(_ sel: BayaanFFI.FfiVerseUnitSelection) -> VerseUnitSelectionModel {
        VerseUnitSelectionModel(
            rewayah: fromFfiRewayah(sel.rewayah),
            pageNumber: sel.pageNumber,
            units: sel.units.map { u in
                VerseUnitModel(
                    rewayah: fromFfiRewayah(u.rewayah),
                    surah: u.surah,
                    ayah: u.ayah,
                    key: u.key,
                    index: u.index,
                    firstWordId: u.firstWordId,
                    lastWordId: u.lastWordId,
                    hafsKeys: u.hafsKeys,
                    anchorKey: u.anchorKey
                )
            },
            hafsKeys: sel.hafsKeys,
            rangeLabel: sel.rangeLabel,
            isUnnumberedFatihaBasmala: sel.isUnnumberedFatihaBasmala,
            orderedPageUnitKeys: sel.orderedPageUnitKeys
        )
    }

    private static func mapQcfPlacedLine(_ m: BayaanFFI.FfiQcfPlacedLine) -> QcfPlacedLineModel {
        let lt: BayaanCoreModels.MushafLineType = switch m.lineType {
        case .surahName: .surahName
        case .basmallah: .basmallah
        case .ayah: .ayah
        }
        return QcfPlacedLineModel(
            lineIndex: m.lineIndex,
            lineNumber: m.lineNumber,
            lineType: lt,
            isCentered: m.isCentered,
            surahNumber: m.surahNumber,
            yTop: m.yTop,
            height: m.height,
            baseline: m.baseline,
            fontSize: m.fontSize,
            gap: m.gap,
            wordXs: m.wordXs,
            wordWidths: m.wordWidths
        )
    }

    private static func mapSimilarMatch(_ m: BayaanFFI.SimilarVerseMatch) -> SimilarVerseMatchModel {
        SimilarVerseMatchModel(
            matchedVerseKey: BayaanCoreModels.VerseKey(surah: m.matchedVerseKey.surah, ayah: m.matchedVerseKey.ayah),
            matchedWordsCount: m.matchedWordsCount,
            coverage: m.coverage,
            score: m.score,
            wordRanges: m.wordRanges.map { WordRangeModel(fromWord: $0.from, toWord: $0.to) }
        )
    }

    private static func mapIrabBookPassages(_ bp: BayaanFFI.FfiIrabBookPassages) -> IrabBookPassagesModel {
        IrabBookPassagesModel(
            bookId: bp.bookId,
            bookNameAr: bp.bookNameAr,
            authorAr: bp.authorAr,
            passages: bp.passages.map { p in
                IrabPassageModel(
                    id: p.id,
                    bookId: p.bookId,
                    bookNameAr: p.bookNameAr,
                    authorAr: p.authorAr,
                    part: p.part,
                    page: p.page,
                    text: p.text
                )
            }
        )
    }

    private static func mapWordStudySource(_ s: BayaanFFI.WordStudySource) -> WordStudySourceModel {
        WordStudySourceModel(
            id: s.id,
            ord: s.ord,
            nameAr: s.nameAr,
            nameEn: s.nameEn.isEmpty ? s.nameAr : s.nameEn,
            authorAr: s.authorAr,
            authorEn: s.authorEn.isEmpty ? s.authorAr : s.authorEn
        )
    }

    private static func mapWordReadingSlot(_ s: BayaanFFI.FfiWordReadingSlot) -> WordReadingSlotModel {
        WordReadingSlotModel(
            verseKey: BayaanCoreModels.VerseKey(surah: s.verseKey.surah, ayah: s.verseKey.ayah),
            position: s.position,
            wordId: s.wordId,
            texts: s.texts,
            groups: s.groups.map { g in
                let kind: WordReadingGroupKindModel = switch g.kind {
                case .asHafs: .asHafs
                case .differs: .differs
                case .omitted: .omitted
                }
                return WordReadingGroupModel(
                    kind: kind,
                    text: g.text,
                    members: g.members.map(fromFfiRewayah)
                )
            },
            memberOverrides: s.memberOverrides.map { o in
                MemberReadingOverrideModel(
                    rewayah: fromFfiRewayah(o.rewayah),
                    ownText: o.ownText,
                    silahIndices: o.silahIndices,
                    verseEndOverride: o.verseEndOverride,
                    wordCountOverride: o.wordCountOverride
                )
            },
            unnumberedBasmalaMembers: s.unnumberedBasmalaMembers.map(fromFfiRewayah)
        )
    }
}

@MainActor
private final class NoOpAudioBackend: AudioExecutionBackend {
    var effects: [BayaanCoreModels.AudioEffect] = []
    func execute(effect: BayaanCoreModels.AudioEffect) { effects.append(effect) }
    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}

@MainActor
private final class CapturingShareCardPresenter: ShareCardPresenter, @unchecked Sendable {
    var capturedRequests: [ShareCardPresentationRequest] = []

    nonisolated func formattedShareText(for request: ShareCardPresentationRequest) -> String {
        SystemTextShareCardPresenter().formattedShareText(for: request)
    }

    @MainActor
    func presentShare(for request: ShareCardPresentationRequest) {
        capturedRequests.append(request)
    }
}

// MARK: - Helpers

private func isRunningOnMainThread() -> Bool {
    Thread.isMainThread
}

private func locateRepoAssetsDir() -> URL? {
    let worktreeRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let localAssets = worktreeRoot.appendingPathComponent("assets-linked")
    if FileManager.default.fileExists(atPath: localAssets.appendingPathComponent("mushaf").path) {
        return localAssets
    }
    let mainRepoAssets = worktreeRoot
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("bayaan-native/assets-linked")
    if FileManager.default.fileExists(atPath: mainRepoAssets.appendingPathComponent("mushaf").path) {
        return mainRepoAssets
    }
    return nil
}

/// Locates the staged iOS `bayaan_data` runtime asset bundle (containing `data/qpc-hafs-tajweed.json`,
/// `data/saheeh.json`, `databases/wbw-en.db`, and all 14 rewayah overlays).
private func locateStagedIosBayaanDataDir() -> URL? {
    let worktreeRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let staged = worktreeRoot.appendingPathComponent("ios/BayaanApp/Resources/bayaan_data")
    if FileManager.default.fileExists(atPath: staged.appendingPathComponent("data/qpc-hafs-tajweed.json").path) {
        return staged
    }
    return locateRepoAssetsDir()
}

/// Builds a minimal valid TrueType sfnt font with `head`, `hhea`, `maxp`, `cmap`, `hmtx`, `COLR`, `CPAL`
/// (matching Rust `bayaan-ffi` `m2_mushaf_study_ffi_tests.rs` for QCF V4 atomic commit & COLR/CPAL patching).
private func buildMinimalValidQcfTtf() -> Data {
    func be16(_ v: UInt16) -> [UInt8] { [UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
    func be16s(_ v: Int16) -> [UInt8] { be16(UInt16(bitPattern: v)) }
    func be32(_ v: UInt32) -> [UInt8] {
        [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
    }

    var head = [UInt8](repeating: 0, count: 54)
    head.replaceSubrange(0..<4, with: be32(0x0001_0000))
    head.replaceSubrange(12..<16, with: be32(0x5F0F_3CF5))
    head.replaceSubrange(18..<20, with: be16(1000))
    head.replaceSubrange(50..<52, with: be16s(1))

    var hhea = [UInt8](repeating: 0, count: 36)
    hhea.replaceSubrange(0..<4, with: be32(0x0001_0000))
    hhea.replaceSubrange(4..<6, with: be16s(800))
    hhea.replaceSubrange(6..<8, with: be16s(-200))
    hhea.replaceSubrange(34..<36, with: be16(2))

    var maxp = [UInt8](repeating: 0, count: 6)
    maxp.replaceSubrange(0..<4, with: be32(0x0000_5000))
    maxp.replaceSubrange(4..<6, with: be16(2))

    var cmapSub: [UInt8] = []
    cmapSub += be16(4) + be16(32) + be16(0) + be16(4) + be16(2) + be16(0) + be16(2)
    cmapSub += be16(0xFC41) + be16(0xFFFF) + be16(0)
    cmapSub += be16(0xFC41) + be16(0xFFFF)
    let delta0 = Int16(truncatingIfNeeded: Int32(1) &- Int32(0xFC41))
    cmapSub += be16s(delta0) + be16s(1) + be16(0) + be16(0)

    var cmap: [UInt8] = []
    cmap += be16(0) + be16(1) + be16(3) + be16(1) + be32(12) + cmapSub

    var hmtx: [UInt8] = []
    hmtx += be16(950) + be16s(0) + be16(1450) + be16s(0)

    var colr = [UInt8](repeating: 0, count: 14)
    colr.replaceSubrange(0..<2, with: be16(0))

    var cpal: [UInt8] = []
    cpal += be16(0) + be16(1) + be16(2) + be16(2) + be32(16) + be16(0) + be16(1)
    cpal += [0x10, 0x20, 0x30, 0xFF]
    cpal += [0xAA, 0xBB, 0xCC, 0xFF]

    let padTable = [UInt8](repeating: 0, count: 1024)

    var tables: [(String, [UInt8])] = [
        ("COLR", colr),
        ("CPAL", cpal),
        ("cmap", cmap),
        ("head", head),
        ("hhea", hhea),
        ("hmtx", hmtx),
        ("maxp", maxp),
        ("zzzz", padTable),
    ]
    tables.sort { $0.0 < $1.0 }

    var out: [UInt8] = []
    out += be32(0x0001_0000)
    out += be16(UInt16(tables.count))
    out += [UInt8](repeating: 0, count: 6)

    var offset = 12 + tables.count * 16
    var payloads: [[UInt8]] = []
    for (tag, raw) in tables {
        var data = raw
        let len = UInt32(data.count)
        while data.count % 4 != 0 { data.append(0) }
        out += Array(tag.utf8)
        out += be32(0)
        out += be32(UInt32(offset))
        out += be32(len)
        offset += data.count
        payloads.append(data)
    }
    for payload in payloads {
        out += payload
    }
    return Data(out)
}

// MARK: - Comprehensive M2 Mushaf, Renderers, QCF V4, Gestures & Word Study Tests

final class MushafStudyTests: XCTestCase {
    @MainActor
    func testThreeModeMushafReaderStoreAndSlidingWindow() throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let backend = NoOpAudioBackend()
        let player = BayaanAudioPlayer(engine: rust, backend: backend)
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 1)

        // 1. Classic Page bounded window <= 3 pages
        XCTAssertEqual(store.readingMode, .classicPage)
        XCTAssertLessThanOrEqual(store.loadedPages.count, 3)
        store.onPageSettled(42)
        XCTAssertEqual(store.currentPage, 42)
        XCTAssertEqual(store.currentSpread.rightPage, 41)
        XCTAssertEqual(store.currentSpread.leftPage, 42)

        // 2. Dual-Page Spread mode window <= 6 pages (3 facing spreads)
        store.setReadingMode(.dualSpread)
        XCTAssertEqual(store.readingMode, .dualSpread)
        XCTAssertEqual(store.currentSpread.rightPage, 41)
        XCTAssertEqual(store.currentSpread.leftPage, 42)
        XCTAssertLessThanOrEqual(store.loadedPages.count, 6)

        // 3. Verse-by-Verse (Reading List) mode + inline WBW toggle
        store.setReadingMode(.verseByVerse)
        XCTAssertEqual(store.readingMode, .verseByVerse)
        store.setWbwInlineEnabled(true)
        XCTAssertTrue(store.wbwInlineEnabled)

        // 4. All 4 canonical origin/develop renderers are strictly 604 pages
        for renderer in [BayaanCoreModels.MushafRenderer.dkV1, .dkV2, .dkIndopak, .qcfV2] {
            XCTAssertTrue(store.setRenderer(renderer), "Hafs supports all 4 renderers including \(renderer.rawValue)")
            XCTAssertEqual(store.totalPages, 604, "All 4 canonical origin/develop renderers are strictly 604 pages")
        }

        // 5. Memory pressure trims to active window
        store.onMemoryPressure()
        XCTAssertLessThanOrEqual(store.loadedPages.count, 6)
    }

    func testDualPageSpreadMathAndMushafMetadata() {
        XCTAssertEqual(MushafMetadata.spreadCount(totalPages: 604), 302)

        let first = MushafMetadata.spreadForPage(1, totalPages: 604)
        XCTAssertEqual(first.spreadIndex, 0)
        XCTAssertEqual(first.rightPage, 1)
        XCTAssertEqual(first.leftPage, 2)

        let midSpread = MushafMetadata.spreadForPage(416, totalPages: 604)
        XCTAssertEqual(midSpread.rightPage, 415)
        XCTAssertEqual(midSpread.leftPage, 416)

        // All 60 Hizb start pages & strictly 604p canonical formats (no 610p IndoPak)
        XCTAssertEqual(MushafMetadata.madaniHizbStartPages.count, 60)
        XCTAssertEqual(MushafMetadata.toEasternArabicDigits(255), "٢٥٥")
        XCTAssertEqual(MushafMetadata.rubQuarterForPage(1, script: .madani1421), 0)
        XCTAssertEqual(MushafScriptOption.canonicalOriginDevelopOptions.count, 4)
        XCTAssertTrue(MushafScriptOption.canonicalOriginDevelopOptions.allSatisfy { $0.totalPages == 604 })
        XCTAssertEqual(MushafScriptOption.indoPak.coreScript, .madani1421)
        XCTAssertEqual(BayaanCoreModels.MushafScript.indoPak.totalPages, 604)
    }

    func testQuickJumpSmartParserAcrossFormats() {
        let engine = PreviewBayaanEngine()
        let surahs = engine.surahs()

        let verseRes = QuickJumpParser.parse(rawQuery: "2:255", script: .madani1421, surahs: surahs, engine: engine)
        if case let .verse(vk, _, _, _)? = verseRes.first {
            XCTAssertEqual(vk, BayaanCoreModels.VerseKey(surah: 2, ayah: 255))
        } else {
            XCTFail("Expected verse result for 2:255")
        }

        let juzRes = QuickJumpParser.parse(rawQuery: "amma", script: .madani1421, surahs: surahs, engine: engine)
        if case let .juz(j, startPage, _, _)? = juzRes.first {
            XCTAssertEqual(j, 30)
            XCTAssertEqual(startPage, 582)
        } else {
            XCTFail("Expected Juz 30 for 'amma'")
        }

        let pageRes = QuickJumpParser.parse(rawQuery: "صفحة ٤٢", script: .madani1421, surahs: surahs, engine: engine)
        if case let .page(p, _, _)? = pageRes.first {
            XCTAssertEqual(p, 42)
        } else {
            XCTFail("Expected page 42 for Arabic page query")
        }

        let hizbRes = QuickJumpParser.parse(rawQuery: "hizb 15", script: .madani1421, surahs: surahs, engine: engine)
        if case let .hizb(h, _, _, _)? = hizbRes.first {
            XCTAssertEqual(h, 15)
        } else {
            XCTFail("Expected Hizb 15")
        }

        let surahRes = QuickJumpParser.parse(rawQuery: "baqarah", script: .madani1421, surahs: surahs, engine: engine)
        if case let .surah(surah, _, _, _)? = surahRes.first {
            XCTAssertEqual(surah.id, 2)
        } else {
            XCTFail("Expected Surah Al-Baqarah (2)")
        }

        let kursiRes = QuickJumpParser.parse(rawQuery: "kursi", script: .madani1421, surahs: surahs, engine: engine)
        if case let .verse(vk, _, _, _)? = kursiRes.first {
            XCTAssertEqual(vk, BayaanCoreModels.VerseKey(surah: 2, ayah: 255))
        } else {
            XCTFail("Expected Ayat al-Kursi shortcut")
        }
    }

    func testCanonical21TajweedRulesReadingThemesAndHighlights() {
        // 20 canonical Hafs Tajweed rules + 1 non-Hafs Silah (`#8A4FFF`) = 21 canonical entries
        XCTAssertEqual(TajweedRule.allCases.count, 21)
        XCTAssertEqual(TajweedRule.hafsRules.count, 20)
        XCTAssertEqual(TajweedRule.silah.lightColorHex & 0x00FF_FFFF, 0x8A4FFF)
        for rule in TajweedRule.allCases {
            XCTAssertNotNil(TajweedRule.fromRuleKey(rule.rawValue))
            _ = rule.color(isDarkMode: false)
            _ = rule.color(isDarkMode: true)
        }

        // 14 Reading themes (7 Light + 7 Dark), 4 Allah-name palettes, 5 Pastel highlight swatches + Bookmark teal
        XCTAssertEqual(ReadingThemeId.allCases.count, 14)
        XCTAssertEqual(ReadingThemeId.lightThemes.count, 7)
        XCTAssertEqual(ReadingThemeId.darkThemes.count, 7)
        XCTAssertEqual(AllahNameHighlightPalette.allCases.count, 4)
        XCTAssertEqual(BayaanHighlightPalette.swatches.count, 5)
        XCTAssertEqual(BayaanHighlightPalette.bookmarkTealArgb, 0x5740BEBE)
    }

    @MainActor
    func testRewayahTaxonomyEightBundledIndoPakAndTajweedHafsOnlyGating() throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 1)

        // 1. All 20 canonical taxonomy entries: 8 bundled (hasTextData) + 12 taxonomy-only
        let taxonomy = adapter.rewayahTaxonomy()
        XCTAssertEqual(taxonomy.count, 20)
        XCTAssertEqual(taxonomy.filter(\.hasTextData).count, 8)
        XCTAssertEqual(taxonomy.filter { !$0.hasTextData }.count, 12)
        XCTAssertEqual(adapter.resolveRewayahSlug("al-susi")?.bundledId, .susi)
        XCTAssertNil(adapter.resolveRewayahSlug("hisham")?.bundledId)
        XCTAssertEqual(adapter.allahNameHighlightOptions().count, 4)
        XCTAssertEqual(adapter.verseHighlightPalette().count, 6) // 5 verse colors + 1 bookmark tint

        // 2. IndoPak (`dk_indopak`) strictly Hafs-only gated
        XCTAssertEqual(store.rewayah, .hafs)
        XCTAssertTrue(store.setRenderer(.dkIndopak))
        XCTAssertEqual(store.renderer, .dkIndopak)

        // Switching from Hafs + IndoPak -> Warsh MUST auto-switch renderer to `dk_v2` (Madani 1421) with toast
        store.setRewayah(.warsh)
        XCTAssertEqual(store.rewayah, .warsh)
        XCTAssertEqual(store.renderer, .dkV2)
        XCTAssertNotNil(store.activeToast)

        // Attempting to pick IndoPak while on Warsh MUST be refused with toast & leave renderer unchanged
        store.dismissToast()
        XCTAssertFalse(store.setRenderer(.dkIndopak))
        XCTAssertEqual(store.renderer, .dkV2)
        XCTAssertNotNil(store.activeToast)

        // 3. Tajweed is strictly Hafs-only gated
        store.setTajweedEnabled(true)
        XCTAssertFalse(store.effectiveTajweedEnabled, "Tajweed must be disabled on non-Hafs rewayat (Warsh)")
        XCTAssertTrue(store.effectiveRewayahDiffsEnabled, "Rewayah diffs apply on non-Hafs rewayat")

        // 4. QCF 1440 (`qcf_v2`) falls back transparently to DK Madani 1421 on non-Hafs and returns to QCF on Hafs
        XCTAssertTrue(store.setRenderer(.qcfV2))
        XCTAssertTrue(store.rendererResolution.usesDkFallback)
        XCTAssertFalse(store.rendererResolution.usesQcfGlyphs)

        store.setRewayah(.hafs)
        XCTAssertEqual(store.renderer, .qcfV2)
        XCTAssertTrue(store.rendererResolution.usesQcfGlyphs)
        XCTAssertFalse(store.rendererResolution.usesDkFallback)
        XCTAssertTrue(store.effectiveTajweedEnabled, "Tajweed becomes active again when returning to Hafs")
        XCTAssertFalse(store.effectiveRewayahDiffsEnabled, "Rewayah diffs are inactive on Hafs")
    }

    @MainActor
    func testWbwWordOnlyAudioUrl2_2RegressionAndStudyStore() throws {
        // 1. Direct Rust FFI wordAudioUrl (1-based word-only, never DB total-token audio_url)
        XCTAssertEqual(
            try BayaanFFI.wordAudioUrl(surah: 2, ayah: 2, wordPosition: 5),
            "https://audio.qurancdn.com/wbw/002_002_005.mp3"
        )
        XCTAssertEqual(
            try BayaanFFI.wordAudioUrl(surah: 2, ayah: 2, wordPosition: 6),
            "https://audio.qurancdn.com/wbw/002_002_006.mp3"
        )
        XCTAssertEqual(
            try BayaanFFI.wordAudioUrl(surah: 2, ayah: 2, wordPosition: 7),
            "https://audio.qurancdn.com/wbw/002_002_007.mp3"
        )
        XCTAssertEqual(
            try BayaanFFI.wordAudioUrl(surah: 114, ayah: 6, wordPosition: 3),
            "https://audio.qurancdn.com/wbw/114_006_003.mp3"
        )
        XCTAssertThrowsError(try BayaanFFI.wordAudioUrl(surah: 2, ayah: 2, wordPosition: 0))

        // 2. Real assets verification for 2:2 (7 words; stops skipped!)
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live 2:2 WBW test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)

        let v2_2 = BayaanCoreModels.VerseKey(surah: 2, ayah: 2)
        let wbw = adapter.getWbwWords(verseKey: v2_2, language: .en)
        XCTAssertEqual(wbw.count, 7, "2:2 has 7 content words in wbw-en.db")

        let studyStore = VerseStudyStore(
            initialVerseKey: v2_2,
            initialWordPosition: 5,
            engine: rust,
            dataSource: adapter
        )
        studyStore.loadForVerse()
        XCTAssertEqual(studyStore.wbwWords.count, 7)

        for idx in 0..<7 {
            let expected = String(format: "https://audio.qurancdn.com/wbw/002_002_%03d.mp3", idx + 1)
            XCTAssertEqual(studyStore.wbwAudioUrl(for: studyStore.wbwWords[idx]), expected)
        }
        // Explicitly guard the notorious 2:2 mu'anaqah stop-mark words (5, 6, 7 — NEVER 006/008/009!)
        XCTAssertEqual(studyStore.wbwAudioUrl(for: studyStore.wbwWords[4]), "https://audio.qurancdn.com/wbw/002_002_005.mp3")
        XCTAssertEqual(studyStore.wbwAudioUrl(for: studyStore.wbwWords[5]), "https://audio.qurancdn.com/wbw/002_002_006.mp3")
        XCTAssertEqual(studyStore.wbwAudioUrl(for: studyStore.wbwWords[6]), "https://audio.qurancdn.com/wbw/002_002_007.mp3")
    }

    @MainActor
    func testDistinctSimilarVersesAndSharedPhrasesScreens() throws {
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live similar/phrases test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)

        // 1. 'similar' screen (`matching-ayah.db`) on 2:1
        let v2_1 = BayaanCoreModels.VerseKey(surah: 2, ayah: 1)
        XCTAssertTrue(adapter.hasSimilarVerses(verseKey: v2_1))
        let similarStore = VerseStudyStore(initialVerseKey: v2_1, engine: rust, dataSource: adapter)
        similarStore.loadForVerse()
        XCTAssertTrue(similarStore.hasSimilarVerses)
        similarStore.openScreen(.similarVerses)
        XCTAssertEqual(similarStore.activeScreen, .similarVerses)
        XCTAssertFalse(similarStore.similarVerseMatches.isEmpty, "'similar' screen must load matching-ayah matches")

        // 2. 'phrases' screen (`mutashabihat.db`) on 2:255 — completely distinct from 'similar'
        let v2_255 = BayaanCoreModels.VerseKey(surah: 2, ayah: 255)
        XCTAssertTrue(adapter.hasSharedPhrases(verseKey: v2_255))
        let phrasesStore = VerseStudyStore(initialVerseKey: v2_255, engine: rust, dataSource: adapter)
        phrasesStore.loadForVerse()
        XCTAssertTrue(phrasesStore.hasSharedPhrases)
        phrasesStore.openScreen(.sharedPhrases)
        XCTAssertEqual(phrasesStore.activeScreen, .sharedPhrases)
        XCTAssertFalse(phrasesStore.sharedPhraseGroups.isEmpty, "'phrases' screen must load mutashabihat groups")
        XCTAssertTrue(phrasesStore.sharedPhraseGroups.allSatisfy { $0.totalOccurrences >= 2 })
    }

    @MainActor
    // @ai-start
    func testWordStudyWordsAndBooksTabsRootsBackStackAndSharePresenter() async throws {
        // @ai-end
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live Word Study test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)

        let v1_1 = BayaanCoreModels.VerseKey(surah: 1, ayah: 1)
        let v2_2 = BayaanCoreModels.VerseKey(surah: 2, ayah: 2)
        let v2_255 = BayaanCoreModels.VerseKey(surah: 2, ayah: 255)

        // 1. Word Study 'words' tab + lazy 'books' (classical I'rab) tab across multiple verses
        let store = VerseStudyStore(
            initialVerseKey: v2_2,
            initialWordPosition: 1,
            initialScreen: .hub,
            hafsKeys: [v1_1, v2_255],
            rangeLabel: "1:1, 2:255",
            engine: rust,
            dataSource: adapter
        )
        store.loadForVerse()
        XCTAssertEqual(store.activeScreen, .menu)
        let wordsTab = try XCTUnwrap(store.wordStudyWordsTab)
        XCTAssertEqual(wordsTab.wbwWords.count, 7)
        XCTAssertFalse(wordsTab.irabWords.isEmpty, "Word Study 'words' tab must carry Rust I'rab words")
        XCTAssertFalse(wordsTab.transliteration.isEmpty, "Word Study 'words' tab must carry transliteration")
        XCTAssertFalse(adapter.getIrabBooks().isEmpty)
        XCTAssertFalse(store.gharibSources.isEmpty)
        XCTAssertFalse(store.rasmSources.isEmpty)

        // Lazy books tab loads classical I'rab books grouped across selected hafsKeys
        XCTAssertNil(store.wordStudyBooksTab)
        store.openScreen(.wordStudy)
        store.selectWordStudyTab(.books)
        XCTAssertNotNil(store.wordStudyBooksTab)
        XCTAssertFalse(store.wordStudyBooksTab?.books.isEmpty ?? true)
        XCTAssertTrue(store.wordStudyBooksTab?.books.allSatisfy { !$0.bookNameAr.isEmpty && !$0.passages.isEmpty } ?? false)

        // 2. Root Explorer backed by Rust `searchRoot` / `searchRootById` postings index
        let allRoots = adapter.searchAllRoots(query: nil)
        XCTAssertFalse(allRoots.isEmpty)
        let rhmRoot = try allRoots.first { $0.root == "ر ح م" } ?? XCTUnwrap(allRoots.first)
        store.openRootSearch(root: rhmRoot.root)
        // @ai-start
        await store.rootSearchTask?.value
        // @ai-end
        XCTAssertEqual(store.activeScreen, .rootSearch)
        XCTAssertEqual(store.matchedRoot?.root, rhmRoot.root)
        XCTAssertFalse(store.rootLemmas.isEmpty)
        XCTAssertFalse(store.rootSearchHits.isEmpty, "Rust root postings search MUST return non-empty morphological hits")
        let allHitsCount = store.rootSearchHits.count
        if let firstLemma = store.rootLemmas.first(where: { ($0.lemma ?? "").isEmpty == false }) {
            store.filterRootByLemmaId(firstLemma.id, lemmaText: firstLemma.lemma)
            // @ai-start
            await store.rootSearchTask?.value
            // @ai-end
            XCTAssertFalse(store.rootSearchHits.isEmpty, "Filtering by Rust lemma_id MUST return non-empty hits")
            XCTAssertLessThanOrEqual(store.rootSearchHits.count, allHitsCount)
            store.filterRootByLemmaId(nil, lemmaText: nil)
            // @ai-start
            await store.rootSearchTask?.value
            // @ai-end
            XCTAssertEqual(store.rootSearchHits.count, allHitsCount)
        }

        // 3. Exact origin/develop Back navigation stack:
        //    rootSearch -> wordStudy -> (hub OR wordByWord) -> dismiss (false)
        XCTAssertTrue(store.navigateBack())
        XCTAssertEqual(store.activeScreen, .wordStudy)
        XCTAssertTrue(store.navigateBack())
        XCTAssertEqual(store.activeScreen, .menu)
        XCTAssertFalse(store.navigateBack(), "Pressing Back on Hub dismisses sheet")

        // WBW -> Word Study -> Back returns to WBW
        store.openScreen(.wordByWord)
        store.openScreen(.wordStudy, wordPosition: 2, fromWbw: true)
        XCTAssertEqual(store.activeScreen, .wordStudy)
        XCTAssertEqual(store.selectedWordPosition, 2)
        XCTAssertTrue(store.navigateBack())
        XCTAssertEqual(store.activeScreen, .wordByWord)

        // RTL Word stepping stays bounded within 1...wbwWords.count (out-of-bounds returns nil without moving)
        XCTAssertNotNil(store.stepWord(delta: 1))
        XCTAssertEqual(store.selectedWordPosition, 3)
        XCTAssertNotNil(store.stepWord(delta: -1))
        XCTAssertEqual(store.selectedWordPosition, 2)
        XCTAssertNotNil(store.stepWord(delta: -1))
        XCTAssertEqual(store.selectedWordPosition, 1)
        XCTAssertNil(store.stepWord(delta: -1), "Stepping before first word must return nil")
        XCTAssertEqual(store.selectedWordPosition, 1)

        // wordStudyOnly mode (unnumbered Fatiha Basmala 1:0) opens directly on .wordStudy and Back dismisses
        let basmalaStore = VerseStudyStore(
            initialVerseKey: v1_1,
            initialWordPosition: 1,
            initialScreen: .words,
            wordStudyOnly: true,
            engine: rust,
            dataSource: adapter
        )
        XCTAssertEqual(basmalaStore.activeScreen, .wordStudy)
        XCTAssertTrue(basmalaStore.wordStudyOnly)
        XCTAssertFalse(basmalaStore.navigateBack(), "wordStudyOnly must dismiss immediately on Back without showing Hub")

        // 4. ShareCardPresenter handoff (M1 ShareCardPresenter protocol)
        let sharePresenter = CapturingShareCardPresenter()
        let request = store.makeShareCardRequest(readingThemeId: ReadingThemeId.trueBlackOled.rawValue)
        sharePresenter.presentShare(for: request)
        XCTAssertEqual(sharePresenter.capturedRequests.count, 1)
        XCTAssertEqual(sharePresenter.capturedRequests.first?.surahNumber, v1_1.surah)
        XCTAssertEqual(sharePresenter.capturedRequests.first?.ayahStart, v1_1.ayah)
        XCTAssertEqual(sharePresenter.capturedRequests.first?.readingThemeId, ReadingThemeId.trueBlackOled.rawValue)
        XCTAssertFalse(sharePresenter.capturedRequests.first?.arabicText.isEmpty ?? true)
        XCTAssertFalse(sharePresenter.formattedShareText(for: request).isEmpty)
    }

    func testQcfV4FontPathsLegacySweepPatchingLruAndOffMainThreadLayout() async throws {
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live QCF V4 test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)

        let docsDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan-m2-qcf-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: docsDir) }

        // 1. Canonical path `Documents/qcf-fonts/p{page}-v4.ttf` & CDN URL
        let p1Path = try XCTUnwrap(adapter.qcfFontPathForPage(documentsDir: docsDir.path, pageNumber: 1))
        XCTAssertTrue(p1Path.hasSuffix("/qcf-fonts/p1-v4.ttf"), "Expected canonical p1-v4.ttf path, got \(p1Path)")
        XCTAssertFalse(adapter.isQcfPageReady(documentsDir: docsDir.path, pageNumber: 1))

        let plan = try XCTUnwrap(adapter.planQcfPageDownload(documentsDir: docsDir.path, pageNumber: 1))
        let spec = try XCTUnwrap(plan.specs.first)
        XCTAssertEqual(spec.url, "https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p1.ttf")
        XCTAssertTrue(spec.finalPath.hasSuffix("/qcf-fonts/p1-v4.ttf"))

        // 2. Legacy `QCF2\d{3}.ttf(.download)?` sweep
        let fontsDir = docsDir.appendingPathComponent("qcf-fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: fontsDir, withIntermediateDirectories: true)
        let legacy1 = fontsDir.appendingPathComponent("QCF2001.ttf")
        let legacy2 = fontsDir.appendingPathComponent("QCF2002.ttf.download")
        try Data(repeating: 0xAB, count: 512).write(to: legacy1)
        try Data(repeating: 0xCD, count: 256).write(to: legacy2)

        let sweep = try XCTUnwrap(adapter.qcfSweepLegacyFonts(documentsDir: docsDir.path))
        XCTAssertEqual(sweep.removedLegacyFiles, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy1.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy2.path))

        // 3. Atomic `.part` staging + `qcfCommitStagedFont` + `v4-dark` / `v4-mono` patching
        let ttfBytes = buildMinimalValidQcfTtf()
        let stagedPart = URL(fileURLWithPath: p1Path + ".part")
        try ttfBytes.write(to: stagedPart)
        let committedPath = try XCTUnwrap(adapter.qcfCommitStagedFont(documentsDir: docsDir.path, pageNumber: 1))
        XCTAssertEqual(committedPath, p1Path)
        XCTAssertTrue(adapter.isQcfPageReady(documentsDir: docsDir.path, pageNumber: 1))

        let darkBytes = adapter.patchQcfFontVariant(ttfBytes: ttfBytes, variant: .v4Dark)
        let monoBytes = adapter.patchQcfFontVariant(ttfBytes: ttfBytes, variant: .v4Mono)
        XCTAssertEqual(darkBytes.count, ttfBytes.count)
        XCTAssertNotEqual(darkBytes, ttfBytes, "v4-dark must patch CPAL dark palette entries")
        XCTAssertNotEqual(monoBytes, ttfBytes, "v4-mono must patch COLR table tag")

        // 4. Shared 24-typeface LRU across `v4` / `v4-dark` / `v4-mono`
        for page in UInt16(1)...24 {
            let variant: QcfFontVariantKind = switch page % 3 {
            case 0: .v4Mono
            case 1: .v4
            default: .v4Dark
            }
            let res = try XCTUnwrap(adapter.qcfRecordTypefaceLoaded(pageNumber: page, variant: variant, byteSize: 120_000))
            XCTAssertNil(res.evictedPage)
            XCTAssertEqual(res.capacity, 24)
        }
        let res25 = try XCTUnwrap(adapter.qcfRecordTypefaceLoaded(pageNumber: 25, variant: .v4, byteSize: 120_000))
        XCTAssertEqual(res25.evictedPage, 1)
        XCTAssertEqual(res25.evictedVariant, "v4")
        XCTAssertEqual(res25.liveCount, 24)

        let stats = try XCTUnwrap(adapter.qcfCacheStats(documentsDir: docsDir.path))
        XCTAssertEqual(stats.loadedTypefaces, 24)
        XCTAssertEqual(stats.downloadedPagesOnDisk, 1)
        XCTAssertEqual(stats.evictions, 1)

        // 5. Off-main-thread `layoutQcfPageByNumber` + O(1) `hitTestQcfPage`
        let offMainResult: (wasOffMain: Bool, lines: [QcfPlacedLineModel], hit: QcfWordHitModel?) = await Task.detached(priority: .userInitiated) {
            let offMain = !isRunningOnMainThread()
            let lines = adapter.layoutQcfPageByNumber(
                pageNumber: 1,
                fontTtfBytes: ttfBytes,
                contentWidth: 350,
                contentHeight: 600,
                contentMarginLeft: 15,
                paddingTop: 20,
                baseLineHeight: 40,
                centerOpeningPages: true
            )
            var hit: QcfWordHitModel?
            if let firstLine = lines.first(where: { !$0.wordXs.isEmpty }) {
                let x = firstLine.wordXs[0] + firstLine.wordWidths[0] * 0.5
                let y = firstLine.yTop + firstLine.height * 0.5
                hit = adapter.hitTestQcfPage(pageNumber: 1, x: x, y: y)
            }
            return (offMain, lines, hit)
        }.value

        XCTAssertTrue(offMainResult.wasOffMain, "QCF layout must run off the main thread for 120 Hz scrolling")
        XCTAssertFalse(offMainResult.lines.isEmpty)
        XCTAssertEqual(offMainResult.hit?.wordIndex, 0)
    }

    @MainActor
    func testExactOriginDevelopGestureStateMachineAndFatiha1_0Rule() throws {
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live gesture state machine test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 1)

        // 1. Single tap toggles immersive mode ONLY — NEVER selects a verse
        XCTAssertTrue(store.isChromeVisible)
        XCTAssertNil(store.selectedHit)
        store.toggleImmersive()
        XCTAssertFalse(store.isChromeVisible)
        XCTAssertNil(store.selectedHit)
        store.toggleImmersive()
        XCTAssertTrue(store.isChromeVisible)

        // 2. Single tapping a recitation mistake mark opens mistake sheet (does NOT toggle chrome)
        let mark = RecitationMistakeSelection(
            surah: 1,
            ayah: 2,
            wordPosition: 1,
            arabicText: "ٱلْحَمْدُ",
            kind: .wrong
        )
        store.openRecitationMistake(mark)
        XCTAssertEqual(store.activeRecitationMistake?.verseKey, BayaanCoreModels.VerseKey(surah: 1, ayah: 2))
        XCTAssertNil(store.selectedHit)
        store.activeRecitationMistake = nil

        // 3. Pending verse units emits toast and refuses drag start
        store.isVerseUnitsPending = true
        XCTAssertFalse(store.handleDragSelectStart(pageNumber: 1, wordId: 1))
        XCTAssertNotNil(store.activeToast)
        store.dismissToast()
        store.isVerseUnitsPending = false

        // 4. Long-press + forward drag selects verse units & opens Actions Hub (`initialScreen == .hub`)
        let page1 = try XCTUnwrap(adapter.loadPageForRenderer(renderer: .dkV2, rewayah: .hafs, page: 1)?.layout)
        let ayahWords = page1.lines.filter { $0.lineType == .ayah }.flatMap(\.words)
        let firstWord = try XCTUnwrap(ayahWords.first)
        let verse2Word = try XCTUnwrap(ayahWords.first { $0.verseKey.ayah == 2 })

        XCTAssertTrue(store.handleDragSelectStart(pageNumber: 1, wordId: firstWord.id))
        XCTAssertEqual(store.activeDragSelection?.units.count, 1)
        store.handleDragSelectUpdate(pageNumber: 1, currentWordId: verse2Word.id)
        XCTAssertEqual(store.activeDragSelection?.units.count, 2)
        store.handleDragSelectEnd()

        XCTAssertNil(store.activeDragSelection)
        XCTAssertEqual(store.selectedHit?.initialScreen, .hub)
        XCTAssertEqual(store.selectedHit?.wordStudyOnly, false)
        XCTAssertEqual(store.selectedHit?.hafsKeys.count, 2)
        store.selectedHit = nil

        // 5. Unnumbered Fatiha Basmala (`1:0` in Warsh — stored on Hafs verseKey 1:1 in layout words):
        //    - Mushaf long-press selects NOTHING (`isUnnumberedFatihaBasmala == true`)
        //    - Reading List word tap opens Word Study with `wordStudyOnly == true`
        store.setRewayah(.warsh)
        let warshPage1 = try XCTUnwrap(adapter.loadPageForRenderer(renderer: .dkV2, rewayah: .warsh, page: 1)?.layout)
        let basmalaWord = try XCTUnwrap(
            warshPage1.lines
                .flatMap(\.words)
                .first { $0.verseKey == BayaanCoreModels.VerseKey(surah: 1, ayah: 1) }
        )
        XCTAssertFalse(
            store.handleDragSelectStart(pageNumber: 1, wordId: basmalaWord.id),
            "Unnumbered Fatiha Basmala (1:0) in Warsh MUST select nothing on Mushaf long-press"
        )
        XCTAssertNil(store.activeDragSelection)

        store.openWordStudyFromReadingList(
            verseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 0),
            wordPosition: 1,
            isUnnumberedBasmala: true
        )
        XCTAssertEqual(store.selectedHit?.initialScreen, .words)
        XCTAssertEqual(store.selectedHit?.wordStudyOnly, true)
        XCTAssertEqual(store.selectedHit?.verseKey, BayaanCoreModels.VerseKey(surah: 1, ayah: 1))
    }

    @MainActor
    func testLiveRustFfiMushafAndStudyIntegration() async throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        _ = try rust.importTranslationJson(
            editionId: "saheeh",
            json: #"{"1:1":{"t":"In the name of Allah, the Entirely Merciful, the Especially Merciful.","f":{}}}"#
        )
        _ = try rust.importTafseerChapterJson(
            editionId: "169",
            surah: 1,
            json: #"{"tafsirs":[{"verse_key":"1:1","text":"<h3>Meaning</h3><p>Beginning in Allah's name.</p>"}]}"#
        )

        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 416)
        await store.awaitPendingLoads()

        XCTAssertEqual(store.currentSpread.rightPage, 415)
        XCTAssertEqual(store.currentSpread.leftPage, 416)
        XCTAssertEqual(store.pageDecorations[416]?.pageNumber, 416)

        let studyStore = VerseStudyStore(
            initialVerseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 1),
            initialSelectedTranslationIds: ["saheeh"],
            engine: rust,
            dataSource: adapter
        )
        studyStore.loadForVerse()
        XCTAssertEqual(studyStore.translations.first?.text, "In the name of Allah, the Entirely Merciful, the Especially Merciful.")
        XCTAssertEqual(studyStore.tafseer?.plainText, "Meaning\n\nBeginning in Allah's name.")

        // Parallel translation toggle & reorder + flat 1-tap bookmark + highlights + clipboard presets
        studyStore.toggleTranslationEdition("clear-quran")
        XCTAssertEqual(studyStore.selectedTranslationIds, ["saheeh", "clear-quran"])
        studyStore.reorderTranslationEdition(fromIndex: 1, toIndex: 0)
        XCTAssertEqual(studyStore.selectedTranslationIds, ["clear-quran", "saheeh"])

        let blocks = TafseerTextFormatter.parseBlocks("<h2>Heading</h2><p>Body paragraph</p><blockquote>ٱللَّهُ</blockquote>")
        XCTAssertEqual(blocks.count, 3)

        studyStore.toggleBookmark(pageNumber: 1)
        XCTAssertTrue(studyStore.isBookmarked)
        studyStore.toggleBookmark(pageNumber: 1)
        XCTAssertFalse(studyStore.isBookmarked)
        studyStore.toggleBookmark(pageNumber: 1)
        XCTAssertTrue(studyStore.isBookmarked)
        studyStore.setHighlightColor("#B0D4FF", pageNumber: 1)
        XCTAssertEqual(studyStore.activeHighlight?.colorHex, "#B0D4FF")
        studyStore.noteDraft = "Opening with Bismillah"
        XCTAssertNotNil(studyStore.saveNote())
        // @ai-start
        // This engine has no mushaf, and the first selected translation is not installed.
        XCTAssertTrue(studyStore.formatForClipboard(preset: .bothWithCitation).hasSuffix("Quran 1:1"))
        // @ai-end

        XCTAssertEqual(
            VerseStudyStore.adjacentVerseKey(current: BayaanCoreModels.VerseKey(surah: 1, ayah: 7), delta: 1),
            BayaanCoreModels.VerseKey(surah: 2, ayah: 1)
        )
        XCTAssertEqual(
            VerseStudyStore.adjacentVerseKey(current: BayaanCoreModels.VerseKey(surah: 2, ayah: 1), delta: -1),
            BayaanCoreModels.VerseKey(surah: 1, ayah: 7)
        )

        // Live `assets-linked` Mushaf shaping, Rewayah diffs/Silah, Basmala, Allah spans & fonts
        if let repoAssets = locateRepoAssetsDir() {
            MushafFontLoader.shared.addSearchRoot(repoAssets)
            _ = MushafFontLoader.shared.font(for: .madani1421, rewayah: .hafs, pageNumber: 1, size: 22)
            _ = MushafFontLoader.shared.font(for: .indoPak, rewayah: .hafs, pageNumber: 1, size: 22)

            let liveRust = try UniFfiBayaanEngine.openAssetsDir(repoAssets.path)
            let liveAdapter = LiveRustMushafStudyAdapter(rust: liveRust)
            let liveDecorations = liveAdapter.getPageDecorationsForRewayah(script: .madani1421, rewayah: .hafs, page: 416)
            XCTAssertEqual(liveDecorations.pageNumber, 416)

            let shapedHafs = liveAdapter.shapeMushafPageForRenderer(
                renderer: .dkV2,
                rewayah: .hafs,
                page: 3,
                viewportWidth: 390,
                viewportHeight: 780,
                darkMode: true,
                tajweedEnabled: true,
                fontSizePx: nil
            )
            XCTAssertEqual(shapedHafs?.page.isShaped, true)
            XCTAssertEqual(shapedHafs?.page.lines.count, 15)
            XCTAssertTrue(shapedHafs?.page.lines.contains { !$0.tajweedSpans.isEmpty } == true)

            // Non-Hafs (Warsh) MUST have zero tajweed spans even when tajweedEnabled: true
            let shapedWarsh = liveAdapter.shapeMushafPageForRenderer(
                renderer: .dkV2,
                rewayah: .warsh,
                page: 3,
                viewportWidth: 390,
                viewportHeight: 780,
                darkMode: false,
                tajweedEnabled: true,
                fontSizePx: nil
            )
            XCTAssertEqual(shapedWarsh?.resolution.tajweedAllowed, false)
            XCTAssertTrue(shapedWarsh?.page.lines.allSatisfy { $0.tajweedSpans.isEmpty } == true)

            // Rewayah diffs + Silah + Al-Susi Surah 14 Basmala + Allah-name spans (valid colorKey + asserted colorHex)
            let diffsBazzi = liveAdapter.getPageRewayahDiffs(script: .madani1421, rewayah: .bazzi, page: 1)
            XCTAssertFalse(diffsBazzi.silahSpans.isEmpty, "Al-Bazzi page 1 must emit Silah spans (#8A4FFF)")
            XCTAssertEqual(diffsBazzi.silahColorArgb & 0x00FF_FFFF, 0x008A_4FFF)

            let susiBasmala = liveAdapter.getRewayahBasmalaText(rewayah: .susi, surah: 14)
            XCTAssertFalse(susiBasmala.isEmpty)

            let allahSpans = liveAdapter.getPageAllahNameSpans(
                script: .madani1421,
                rewayah: .hafs,
                page: 1,
                colorKey: "gold",
                darkMode: false
            )
            XCTAssertTrue(allahSpans.contains { !$0.spans.isEmpty })
            XCTAssertEqual(allahSpans.first?.colorHex.uppercased(), "#A86A00")

            let vbv = liveAdapter.getVerseByVersePage(
                script: .madani1421,
                rewayah: .hafs,
                page: 1,
                darkMode: false,
                tajweedEnabled: true
            )
            XCTAssertEqual(vbv.verses.count, 7)
        }
    }

    // MARK: - Gate 1 & Gate 2 Repair Regression Tests

    @MainActor
    func testIndoPakStrictly604pDefaultDkV1AndBasmalaOverrides() async throws {
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live 604p & Basmala test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 1)
        await store.awaitPendingLoads()

        // MINOR-1: Default renderer matches origin/develop dk_v1 (.madani1405)
        XCTAssertEqual(store.renderer, .dkV1)
        XCTAssertEqual(store.scriptOption, .madani1405)

        // BLOCKER-5: IndoPak (`dk_indopak`) strictly 604 pages across spreads, jump, decorations, drag-select & VBV
        XCTAssertTrue(store.setRenderer(.dkIndopak))
        XCTAssertEqual(store.totalPages, 604)
        XCTAssertEqual(store.script, .madani1421)
        XCTAssertEqual(store.currentSpread.totalSpreads, 302)
        store.jumpToVerse(BayaanCoreModels.VerseKey(surah: 2, ayah: 255))
        await store.awaitPendingLoads()
        XCTAssertEqual(store.currentPage, 42, "2:255 MUST land on 604p Page 42 under dk_indopak")
        XCTAssertEqual(store.pageDecorations[42]?.pageNumber, 42)
        store.setReadingMode(.verseByVerse)
        await store.awaitPendingLoads()
        XCTAssertTrue(store.verseByVerseItems.contains { $0.verseKey == BayaanCoreModels.VerseKey(surah: 2, ayah: 255) })

        // BLOCKER-3: pageBasmalaTexts populated & Al-Susi Surah 14 (Page 255) + line-1 Basmala (Page 77)
        store.setReadingMode(.classicPage)
        store.setRewayah(.susi)
        store.onPageSettled(255)
        await store.awaitPendingLoads()
        let susiPage255Decorations = adapter.getPageDecorationsForRewayah(script: .madani1421, rewayah: .susi, page: 255)
        let hafsBasmala = adapter.getRewayahBasmalaText(rewayah: .hafs, surah: 14)
        let susiBasmala14 = adapter.getRewayahBasmalaText(rewayah: .susi, surah: 14)
        XCTAssertNotEqual(susiBasmala14, hafsBasmala, "Al-Susi Surah 14 Basmala must differ from Hafs")
        XCTAssertTrue(
            susiPage255Decorations.basmalaMarkers.contains { $0.surahNumber == 14 && $0.text == susiBasmala14 },
            "Page 255 decorations must carry Al-Susi Surah 14 bySurah Basmala override"
        )
        XCTAssertEqual(store.pageBasmalaTexts[255], susiBasmala14, "MushafReaderStore.pageBasmalaTexts must be populated")

        // Line-1 Basmala page (Page 77 = Surah 4 Al-Nisa starts with Basmala on line 1)
        let page77Decorations = adapter.getPageDecorationsForRewayah(script: .madani1421, rewayah: .susi, page: 77)
        let line1Basmala = page77Decorations.basmalaMarkers.first { $0.lineNumber == 1 }
        XCTAssertNotNil(line1Basmala, "Line-1 Basmala page 77 must resolve its Basmala marker")
        XCTAssertEqual(line1Basmala?.surahNumber, 4)
    }

    @MainActor
    func testQcfAyahEndRustAllahWordKeysShaperFontScaleAndHafsNoSilah() throws {
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live QCF/Tajweed/shaper test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)

        // MAJOR-1: QCF compact page 1 must mark isAyahEnd == true on verse-end medallion tokens (e.g. 1:1 word 5)
        let qcfPage1 = try XCTUnwrap(adapter.qcfGetPage(pageNumber: 1))
        let allQcfWords = qcfPage1.lines.flatMap(\.words)
        XCTAssertTrue(allQcfWords.contains { $0.isAyahEnd }, "QCF compact page 1 must flag ayah-end medallion words")
        let ayah1End = allQcfWords.last { $0.surah == 1 && $0.ayah == 1 }
        XCTAssertEqual(ayah1End?.isAyahEnd, true)

        // MAJOR-1: Rust `getPageAllahNameWordKeys` drives QCF divine-name highlighting
        let allahKeys = adapter.getPageAllahNameWordKeys(script: .madani1421, rewayah: .hafs, page: 1)
        XCTAssertTrue(allahKeys.contains("1:1:2"), "1:1 word 2 (ٱللَّهِ) must be returned by Rust getPageAllahNameWordKeys")

        // MAJOR-5: `shapeMushafPageForRenderer` honors explicit `fontSizePx` scale change
        let smallPage = try XCTUnwrap(adapter.shapeMushafPageForRenderer(
            renderer: .dkV2,
            rewayah: .hafs,
            page: 3,
            viewportWidth: 390,
            viewportHeight: 780,
            darkMode: false,
            tajweedEnabled: true,
            fontSizePx: 18
        ))
        let largePage = try XCTUnwrap(adapter.shapeMushafPageForRenderer(
            renderer: .dkV2,
            rewayah: .hafs,
            page: 3,
            viewportWidth: 390,
            viewportHeight: 780,
            darkMode: false,
            tajweedEnabled: true,
            fontSizePx: 28
        ))
        let smallAyahLine = try XCTUnwrap(smallPage.page.lines.first { $0.lineType == .ayah })
        let largeAyahLine = try XCTUnwrap(largePage.page.lines.first { $0.lineType == .ayah })
        XCTAssertGreaterThan(largeAyahLine.fontSize, smallAyahLine.fontSize, "fontSizePx must be honored by Rust shaper")

        // MAJOR-6: Hafs verse containing U+06E5 (small waw) / U+06E6 (small yeh) MUST NEVER emit .silah (#8A4FFF)
        let hafsSmallWawText = "بِهِۦ وَمَا لَهُۥ"
        let spans = adapter.getVerseTajweedSpans(
            verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 26),
            text: hafsSmallWawText,
            darkMode: false
        )
        XCTAssertFalse(
            spans.contains { $0.ruleKey == TajweedRule.silah.rawValue || ($0.colorArgb & 0x00FF_FFFF) == 0x008A_4FFF },
            "Hafs small waw/yeh (U+06E5/U+06E6) MUST NEVER be tagged as non-Hafs .silah (#8A4FFF)"
        )
    }

    @MainActor
    func testReadingList2_2QulPositionsWarshPage1UnitsAndThemeZebra() async throws {
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live Reading List & theme zebra test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 2)
        await store.awaitPendingLoads()

        // MAJOR-2: Reading List 2:2 structured `readingWords` carry exact 1-based QUL positions (unaffected by ۛ stop marks)
        store.setReadingMode(.verseByVerse)
        await store.awaitPendingLoads()
        let row2_2 = try XCTUnwrap(store.verseByVerseItems.first { $0.verseKey == BayaanCoreModels.VerseKey(surah: 2, ayah: 2) })
        let contentWords = row2_2.readingWords.filter { !$0.isAyahEnd && $0.qulPosition > 0 }
        let qulPositions = contentWords.map(\.qulPosition)
        XCTAssertEqual(qulPositions, [1, 2, 3, 4, 5, 6, 7], "2:2 Reading List words must map strictly to QUL positions 1..7")

        // MAJOR-2: Warsh Page 1 Reading List projects authentic Rewayah VerseUnits (1:0 unnumbered + 1:1..1:7 split)
        store.setRewayah(.warsh)
        store.onPageSettled(1)
        await store.awaitPendingLoads()
        let basmalaRow = store.verseByVerseItems.first { $0.isUnnumberedBasmala }
        XCTAssertNotNil(basmalaRow, "Warsh Page 1 Reading List must render unnumbered Fatiha Basmala row")
        let numberedRows = store.verseByVerseItems.filter { !$0.isUnnumberedBasmala }
        XCTAssertEqual(numberedRows.count, 7, "Warsh Al-Fatiha has 7 numbered ayah units (splitting Hafs 1:7)")
        XCTAssertEqual(numberedRows.map { $0.rewayahAyah }, [1, 2, 3, 4, 5, 6, 7])

        // MAJOR-11: Layer 0 theme_zebra toggled via store.setShowThemes(true) backed by Rust `getPageThemeZebraEntries`
        store.setRewayah(.hafs)
        store.onPageSettled(2)
        await store.awaitPendingLoads()
        XCTAssertFalse(store.showThemes)
        XCTAssertTrue(store.pageThemeZebraVerseKeys[2]?.isEmpty ?? true)
        store.setShowThemes(true)
        await store.awaitPendingLoads()
        XCTAssertTrue(store.showThemes)
        let entries = adapter.getPageThemeZebraEntries(script: .madani1421, rewayah: .hafs, page: 2)
        let expectedEvenKeys = Set(entries.filter(\.isEvenTheme).map(\.verseKey))
        XCTAssertFalse(expectedEvenKeys.isEmpty, "Page 2 must contain even-index theme_zebra verses from Rust")
        XCTAssertEqual(store.pageThemeZebraVerseKeys[2], expectedEvenKeys)
    }

    @MainActor
    func testToolbarErrorCodesDisabledNumberingActiveReciterAndIsolatedWordChannel() throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let backend = NoOpAudioBackend()
        let player = BayaanAudioPlayer(engine: rust, backend: backend)
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 1)

        // MAJOR-8: Exact 5 canonical error codes matching origin/develop
        XCTAssertEqual(MushafPlaybackErrorCode.allCases.map(\.rawValue), [
            "TIMESTAMPS_UNAVAILABLE_ERROR",
            "TIMESTAMPS_LOAD_FAILED_ERROR",
            "AUDIO_LOAD_FAILED_ERROR",
            "VERSE_TIMING_UNAVAILABLE_ERROR",
            "RANGE_UNPLAYABLE_ERROR",
        ])
        XCTAssertFalse(MushafPlaybackErrorCode.timestampsUnavailable.isRetryable)
        XCTAssertTrue(MushafPlaybackErrorCode.audioLoadFailed.isRetryable)

        // MAJOR-8: numberingMode == .disabled must NEVER show S:0; displays verse tracking unavailable
        let disabledInfo = MushafPlaybackNoticeEvaluator.formatPlaybackInfo(
            surahName: "Al-Fatihah",
            verseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 0),
            numberingMode: .disabled
        )
        XCTAssertEqual(disabledInfo, "Al-Fatihah · Verse tracking unavailable")
        XCTAssertFalse(disabledInfo.contains(":0"))

        // MAJOR-8: playMushafFromVerse honors selected activeReciterId (tested against live Rust reciter catalog)
        if let assetsDir = locateRepoAssetsDir() {
            let liveRust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
            let liveAdapter = LiveRustMushafStudyAdapter(rust: liveRust)
            let livePlayer = BayaanAudioPlayer(engine: liveRust, backend: NoOpAudioBackend())
            let liveStore = MushafReaderStore(engine: liveRust, player: livePlayer, dataSource: liveAdapter, initialPage: 1)
            XCTAssertGreaterThanOrEqual(liveStore.availableReciters.count, 2, "Live reciter catalog must expose >= 2 reciters")
            let chosen = liveStore.availableReciters[1]
            liveStore.selectReciter(chosen.id)
            XCTAssertEqual(liveStore.activeReciterId, chosen.reciterId) // @ai
            liveStore.playMushafFromVerse(BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
            XCTAssertEqual(livePlayer.playbackState.activeSource, .mushaf)
            // @ai-start
            XCTAssertEqual(livePlayer.mushafState.reciterName, chosen.name)

            // MINOR-4: Playing a WBW word clip uses isolated `.word` channel and NEVER ends the reader's session!
            // @ai-end
            WordPronunciationPlayer.shared.playWord(
                verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 2),
                position: 5,
                url: "https://audio.qurancdn.com/wbw/002_002_005.mp3",
                engine: liveRust
            )
            // @ai-start
            XCTAssertTrue(livePlayer.mushafState.active)
            XCTAssertEqual(livePlayer.mushafState.currentSurah, 2)
            // @ai-end
            WordPronunciationPlayer.shared.stop(engine: liveRust)
        } else {
            store.playMushafFromVerse(BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
            WordPronunciationPlayer.shared.playWord(
                verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 2),
                position: 5,
                url: "https://audio.qurancdn.com/wbw/002_002_005.mp3",
                engine: rust
            )
            // @ai-start
            XCTAssertTrue(player.mushafState.active)
            XCTAssertEqual(player.mushafState.currentSurah, 2)
            // @ai-end
            WordPronunciationPlayer.shared.stop(engine: rust)
        }

        // BLOCKER-1 & MINOR-5: Multi-verse VerseSelectionPayload preserves unitKeys, hafsKeys, rewayah & wordStudyOnly;
        // RasmBasisModel preserves all 4 distinct values
        let payload = VerseSelectionPayload(
            verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
            rewayah: .warsh,
            unitKeys: ["2:1", "2:2", "2:3"],
            hafsKeys: [
                BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 2),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 3),
            ],
            rangeLabel: "2:1–3",
            initialScreen: .hub,
            wordStudyOnly: false
        )
        let studyStore = VerseStudyStore(payload: payload, engine: rust, dataSource: adapter)
        XCTAssertEqual(studyStore.rewayah, BayaanCoreModels.RewayahId.warsh)
        XCTAssertEqual(studyStore.unitKeys, ["2:1", "2:2", "2:3"])
        XCTAssertEqual(studyStore.hafsKeys.count, 3)
        XCTAssertEqual(studyStore.rangeLabel, "2:1–3")
        XCTAssertTrue(studyStore.isRange)

        XCTAssertEqual(RasmBasisModel.allCases.count, 4)
        XCTAssertTrue(RasmBasisModel.sign.isShown)
        XCTAssertTrue(RasmBasisModel.rule.isShown)
        XCTAssertTrue(RasmBasisModel.reviewed.isShown)
        XCTAssertFalse(RasmBasisModel.unconfirmed.isShown)
    }

    // MARK: - Gate 2 Round 2 Repair Regression Tests (MAJOR-1..4 & MINOR-1..2)

    @MainActor
    func testGate2R2Major1ExactQpcWordPositionTajweedAndMultiVersePreview() throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available for live QPC Tajweed word-position test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)

        // 1. Al-Fatihah 1:1 — exact per-word QPC alignment (word 1 = 0 rules; words 2..4 keep their real rules!)
        let v1_1 = BayaanCoreModels.VerseKey(surah: 1, ayah: 1)
        let study1_1 = VerseStudyStore(initialVerseKey: v1_1, engine: rust, dataSource: adapter)
        study1_1.loadForVerse()
        XCTAssertEqual(study1_1.wbwWords.count, 4)

        let map1_1 = study1_1.rustWordTajweedSpansByPosition(darkMode: false)
        XCTAssertEqual(map1_1[1]?.count ?? 0, 0, "1:1 word 1 (بِسْمِ) has 0 QPC Tajweed rules")

        let rules1_1_w2 = Set((map1_1[2] ?? []).map(\.ruleKey))
        XCTAssertTrue(rules1_1_w2.contains(TajweedRule.hamWasl.rawValue), "1:1 word 2 (ٱللَّهِ) MUST emit ham_wasl, got \(rules1_1_w2)")

        let rules1_1_w3 = Set((map1_1[3] ?? []).map(\.ruleKey))
        XCTAssertTrue(rules1_1_w3.contains(TajweedRule.hamWasl.rawValue), "1:1 word 3 (ٱلرَّحْمَـٰنِ) MUST emit ham_wasl")
        XCTAssertTrue(rules1_1_w3.contains(TajweedRule.laamShamsiyah.rawValue), "1:1 word 3 MUST emit laam_shamsiyah")
        XCTAssertTrue(rules1_1_w3.contains(TajweedRule.maddaNormal.rawValue), "1:1 word 3 MUST emit madda_normal")

        let rules1_1_w4 = Set((map1_1[4] ?? []).map(\.ruleKey))
        XCTAssertTrue(rules1_1_w4.contains(TajweedRule.hamWasl.rawValue), "1:1 word 4 (ٱلرَّحِيمِ) MUST emit ham_wasl")
        XCTAssertTrue(rules1_1_w4.contains(TajweedRule.laamShamsiyah.rawValue), "1:1 word 4 MUST emit laam_shamsiyah")
        XCTAssertTrue(rules1_1_w4.contains(TajweedRule.maddaPermissible.rawValue), "1:1 word 4 MUST emit madda_permissible")

        // 2. Al-Baqarah 2:2 — exact per-word QPC alignment (zero bogus madda_normal stamped from pos 1 onto words 2..7!)
        let v2_2 = BayaanCoreModels.VerseKey(surah: 2, ayah: 2)
        let study2_2 = VerseStudyStore(initialVerseKey: v2_2, engine: rust, dataSource: adapter)
        study2_2.loadForVerse()
        XCTAssertEqual(study2_2.wbwWords.count, 7)

        let map2_2 = study2_2.rustWordTajweedSpansByPosition(darkMode: false)
        let rules2_2_w2 = Set((map2_2[2] ?? []).map(\.ruleKey))
        XCTAssertTrue(rules2_2_w2.contains(TajweedRule.hamWasl.rawValue), "2:2 word 2 (ٱلْكِتَـٰبُ) MUST emit ham_wasl, got \(rules2_2_w2)")

        let rules2_2_w3 = Set((map2_2[3] ?? []).map(\.ruleKey))
        XCTAssertFalse(
            rules2_2_w3.contains(TajweedRule.maddaNormal.rawValue),
            "2:2 word 3 (لَا) MUST NOT inherit bogus madda_normal from pos 1 (ذَٰلِكَ), got \(rules2_2_w3)"
        )

        let rules2_2_w6 = Set((map2_2[6] ?? []).map(\.ruleKey))
        XCTAssertTrue(rules2_2_w6.contains(TajweedRule.idghamWoGhunnah.rawValue), "2:2 word 6 (هُدًى) MUST emit idgham_wo_ghunnah, got \(rules2_2_w6)")
        XCTAssertFalse(rules2_2_w6.contains(TajweedRule.maddaNormal.rawValue), "2:2 word 6 MUST NOT receive bogus madda_normal")

        let rules2_2_w7 = Set((map2_2[7] ?? []).map(\.ruleKey))
        XCTAssertTrue(rules2_2_w7.contains(TajweedRule.idghamWoGhunnah.rawValue), "2:2 word 7 (لِّلْمُتَّقِينَ) MUST emit idgham_wo_ghunnah")
        XCTAssertTrue(rules2_2_w7.contains(TajweedRule.maddaPermissible.rawValue), "2:2 word 7 MUST emit madda_permissible")

        // Single-word focusedWordCard helper matches exact position
        let w7 = try XCTUnwrap(study2_2.wbwWords.first { $0.position == 7 })
        let focusedW7 = study2_2.rustWordTajweedSpans(forText: w7.textUthmani, verseKey: v2_2, wordPosition: 7, darkMode: false)
        XCTAssertEqual(focusedW7, map2_2[7])

        // 3. Multi-verse preview (`2:1–3`) aligns each constituent verse against its own VerseKey with scalar offsets
        let payload2_1_3 = VerseSelectionPayload(
            verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
            rewayah: .hafs,
            unitKeys: ["2:1", "2:2", "2:3"],
            hafsKeys: [
                BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 2),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 3),
            ],
            rangeLabel: "2:1–3",
            initialScreen: .hub,
            wordStudyOnly: false
        )
        let studyRange = VerseStudyStore(payload: payload2_1_3, engine: rust, dataSource: adapter)
        studyRange.loadForVerse()
        let multiSpans = studyRange.rustSelectionArabicTajweedSpans(darkMode: false)
        let v1Len = UInt32((studyRange.verseArabicByKey[BayaanCoreModels.VerseKey(surah: 2, ayah: 1)] ?? "").unicodeScalars.count)
        let v2Len = UInt32((studyRange.verseArabicByKey[BayaanCoreModels.VerseKey(surah: 2, ayah: 2)] ?? "").unicodeScalars.count)
        XCTAssertTrue(multiSpans.contains { $0.startChar < v1Len }, "2:1–3 preview must contain Tajweed spans inside verse 2:1")
        XCTAssertTrue(
            multiSpans.contains { $0.startChar > v1Len && $0.endChar <= v1Len + 1 + v2Len && $0.ruleKey == TajweedRule.idghamWoGhunnah.rawValue },
            "2:1–3 preview must align verse 2:2 idgham_wo_ghunnah accurately after scalar offset"
        )
        XCTAssertTrue(
            multiSpans.contains { $0.startChar > v1Len + 1 + v2Len },
            "2:1–3 preview must contain Tajweed spans inside verse 2:3 after combined scalar offset"
        )
    }

    // @ai-start
    @MainActor
    func testSharedPhrasesShowTheWordsOfTheirSourceVerse() throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let study = VerseStudyStore(
            initialVerseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 107),
            engine: rust,
            dataSource: adapter
        )
        study.loadSharedPhrases()

        // Phrase 50 is words 15-17 of 2:23, not of the open verse 2:107.
        let source = adapter.getMushafWordSlots(verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 23), rewayah: .hafs)
        let expected = source.filter { (15...17).contains($0.position) }.map(\.text).joined(separator: " ")
        XCTAssertFalse(expected.isEmpty)
        XCTAssertEqual(study.sharedPhraseTexts[50], expected)
    }
    // @ai-end

    @MainActor
    func testGate2R2Major2PlaySelectionReciterAndRepeatMultiVerseRange() throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available for live reciter & range repeat test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 2)

        XCTAssertGreaterThanOrEqual(store.availableReciters.count, 2)
        let nonDefaultReciter = try XCTUnwrap(
            store.availableReciters.first { $0.reciterId != BayaanAudioPlayer.defaultReciterId } // @ai
        )
        store.selectReciter(nonDefaultReciter.id)

        // 1. Multi-verse payload (2:1–3): Actions Sheet Play Selection honors user-selected activeReciterId
        let rangePayload = VerseSelectionPayload(
            verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
            rewayah: .hafs,
            unitKeys: ["2:1", "2:2", "2:3"],
            hafsKeys: [
                BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 2),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 3),
            ],
            rangeLabel: "2:1–3",
            initialScreen: .hub,
            wordStudyOnly: false
        )
        let studyStore = VerseStudyStore(payload: rangePayload, engine: rust, dataSource: adapter)
        XCTAssertEqual(studyStore.selectionStartVerse, BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
        XCTAssertEqual(studyStore.selectionEndVerse, BayaanCoreModels.VerseKey(surah: 2, ayah: 3))

        store.playMushafSelection(
            startVerse: studyStore.selectionStartVerse,
            endVerse: studyStore.selectionEndVerse
        )
        XCTAssertEqual(player.playbackState.activeSource, .mushaf)
        XCTAssertEqual(player.mushafState.reciterName, nonDefaultReciter.name) // @ai
        XCTAssertEqual(store.repeatRangeStart, BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
        XCTAssertEqual(store.repeatRangeEnd, BayaanCoreModels.VerseKey(surah: 2, ayah: 3))
        XCTAssertFalse(store.hasActiveAbRepeat, "Play Selection must not force A-B repeat mode")

        // 2. Actions Sheet Repeat on 3-verse payload sets repeatRangeStart=2:1, repeatRangeEnd=2:3 & honors reciter
        store.configureAbRepeat(
            startVerse: studyStore.selectionStartVerse,
            endVerse: studyStore.selectionEndVerse,
            verseRepeatCount: studyStore.selectionStartVerse == studyStore.selectionEndVerse ? 0 : 1
        )
        XCTAssertTrue(store.hasActiveAbRepeat)
        XCTAssertEqual(store.repeatRangeStart, BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
        XCTAssertEqual(store.repeatRangeEnd, BayaanCoreModels.VerseKey(surah: 2, ayah: 3))
        // @ai-start
        XCTAssertTrue(player.mushafState.active)
        XCTAssertEqual(player.mushafState.currentAyah, 1)
        XCTAssertEqual(player.mushafState.verseRepeatCount, 1)
        XCTAssertEqual(player.mushafState.rangeRepeatCount, 0)
        XCTAssertEqual(player.mushafState.reciterName, nonDefaultReciter.name)
        // @ai-end

        // 3. Merged Warsh 2:1 (Hafs 2:1 + 2:2) Repeat covers both Hafs keys [2:1..2:2]
        let warshMergedPayload = VerseSelectionPayload(
            verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
            rewayah: .warsh,
            unitKeys: ["2:1"],
            hafsKeys: [
                BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 2),
            ],
            rangeLabel: "2:1",
            initialScreen: .hub,
            wordStudyOnly: false
        )
        let warshStudy = VerseStudyStore(payload: warshMergedPayload, engine: rust, dataSource: adapter)
        store.configureAbRepeat(
            startVerse: warshStudy.selectionStartVerse,
            endVerse: warshStudy.selectionEndVerse,
            verseRepeatCount: 1
        )
        XCTAssertEqual(store.repeatRangeStart, BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
        XCTAssertEqual(store.repeatRangeEnd, BayaanCoreModels.VerseKey(surah: 2, ayah: 2))
    }

    @MainActor
    func testGate2R2Major3MultiVerseAndMergedWarshTranslationsCopyShareAndReadingList() async throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available for live multi-verse translation/Reading List test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)

        // 1. Multi-verse drag selection (2:1–3): Translations, Copy (with rangeLabel citation), and Share Card
        let payload2_1_3 = VerseSelectionPayload(
            verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
            rewayah: .hafs,
            unitKeys: ["2:1", "2:2", "2:3"],
            hafsKeys: [
                BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 2),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 3),
            ],
            rangeLabel: "2:1-3",
            initialScreen: .hub,
            wordStudyOnly: false
        )
        let studyStore = VerseStudyStore(
            payload: payload2_1_3,
            initialSelectedTranslationIds: ["saheeh"],
            engine: rust,
            dataSource: adapter
        )
        studyStore.loadForVerse()

        let tr1 = adapter.getParallelTranslations(verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 1), editionIds: ["saheeh"]).first?.text ?? ""
        let tr2 = adapter.getParallelTranslations(verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 2), editionIds: ["saheeh"]).first?.text ?? ""
        let tr3 = adapter.getParallelTranslations(verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 3), editionIds: ["saheeh"]).first?.text ?? ""
        XCTAssertFalse(tr1.isEmpty)
        XCTAssertFalse(tr2.isEmpty)
        XCTAssertFalse(tr3.isEmpty)

        let combinedTr = try XCTUnwrap(studyStore.primaryTranslationText)
        XCTAssertTrue(combinedTr.contains(tr1.trimmingCharacters(in: .whitespacesAndNewlines)), "2:1-3 translation must contain 2:1")
        XCTAssertTrue(combinedTr.contains(tr2.trimmingCharacters(in: .whitespacesAndNewlines)), "2:1-3 translation must contain 2:2")
        XCTAssertTrue(combinedTr.contains(tr3.trimmingCharacters(in: .whitespacesAndNewlines)), "2:1-3 translation must contain 2:3")

        // @ai-start
        // Copy holds every verse's translation and cites the whole range, never its first verse alone.
        let copied = studyStore.formatForClipboard(preset: .bothWithCitation)
        XCTAssertTrue(copied.hasSuffix("\n\nQuran 2:1-3"), "Clipboard citation must use rangeLabel, got: \(copied)")
        XCTAssertTrue(copied.contains(VerseClipboardFormatter.plainTranslation(tr2)))
        XCTAssertTrue(copied.contains(VerseClipboardFormatter.plainTranslation(tr3)))
        // @ai-end

        // Share Card carries matching 3-verse ayahStart/ayahEnd AND 3-verse translationText
        let shareReq = studyStore.makeShareCardRequest(readingThemeId: ReadingThemeId.cream.rawValue)
        XCTAssertEqual(shareReq.ayahStart, 1)
        XCTAssertEqual(shareReq.ayahEnd, 3)
        // @ai-start
        // One verse per line, without footnote numbers.
        XCTAssertEqual(
            shareReq.translationText,
            [tr1, tr2, tr3].map(VerseClipboardFormatter.plainTranslation).joined(separator: "\n")
        )
        // @ai-end

        // Toggling another edition preserves aggregation across all 3 verses
        if let secondEdition = studyStore.availableTranslations.first(where: { $0.identifier != "saheeh" })?.identifier {
            studyStore.toggleTranslationEdition(secondEdition)
            let saheehAfterToggle = studyStore.translations.first { $0.editionId == "saheeh" }?.text ?? ""
            XCTAssertTrue(saheehAfterToggle.contains(tr3.trimmingCharacters(in: .whitespacesAndNewlines)))
        }

        // 2. Merged Warsh 2:1 (= Hafs 2:1 + 2:2) in Reading List joins translations AND concatenates WBW (1 + 7 = 8 words)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let readerStore = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 2)
        readerStore.setReadingMode(.verseByVerse)
        readerStore.setWbwInlineEnabled(true)
        readerStore.setRewayah(.warsh)
        await readerStore.awaitPendingLoads()

        let warshRow2_1 = try XCTUnwrap(
            readerStore.verseByVerseItems.first { $0.rewayahAyah == 1 && $0.verseKey.surah == 2 },
            "Warsh Page 2 Reading List must include merged verse 2:1"
        )
        XCTAssertEqual(
            warshRow2_1.hafsKeys,
            [BayaanCoreModels.VerseKey(surah: 2, ayah: 1), BayaanCoreModels.VerseKey(surah: 2, ayah: 2)]
        )
        let warshTr = try XCTUnwrap(warshRow2_1.translations.first?.text)
        XCTAssertTrue(warshTr.contains(tr1.trimmingCharacters(in: .whitespacesAndNewlines)), "Warsh 2:1 must include Hafs 2:1 translation")
        XCTAssertTrue(warshTr.contains(tr2.trimmingCharacters(in: .whitespacesAndNewlines)), "Warsh 2:1 must include Hafs 2:2 translation")
        XCTAssertEqual(warshRow2_1.wbwWords.count, 8, "Warsh 2:1 merged WBW must concatenate Hafs 2:1 (1) + 2:2 (7) = 8 words")
        XCTAssertEqual(warshRow2_1.wbwWords.first?.verseKey, BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
        XCTAssertEqual(warshRow2_1.wbwWords.last?.verseKey, BayaanCoreModels.VerseKey(surah: 2, ayah: 2))
    }

    @MainActor
    func testGate2R2Major4ReadingListTajweedThemeRefreshAndMinor1WordStudyOnlyHighlightAndMinor2Cancel() async throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available for live Reading List Tajweed/Theme/Cancel test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 1)
        await store.awaitPendingLoads()

        // MAJOR-4: Entering Reading List with default tajweedEnabled == false has empty tajweedSpans;
        // toggling setTajweedEnabled(true) immediately refreshes verseByVerseItems with non-empty Tajweed spans!
        store.setReadingMode(.verseByVerse)
        await store.awaitPendingLoads()
        XCTAssertFalse(store.tajweedEnabled)
        XCTAssertTrue(store.verseByVerseItems.allSatisfy { $0.tajweedSpans.isEmpty })

        store.setTajweedEnabled(true)
        await store.awaitPendingLoads()
        let lightSpans = store.verseByVerseItems.flatMap(\.tajweedSpans)
        XCTAssertFalse(lightSpans.isEmpty, "Toggling Tajweed ON in Reading List MUST immediately populate tajweedSpans")
        let lightPalette = Set(lightSpans.map(\.colorArgb))

        // Switching Light -> Dark in Reading List MUST immediately refresh tajweedSpans with dark palette ARGB colors!
        store.setReadingTheme(.darkNavy)
        await store.awaitPendingLoads()
        let darkSpans = store.verseByVerseItems.flatMap(\.tajweedSpans)
        XCTAssertFalse(darkSpans.isEmpty, "Dark theme switch in Reading List MUST retain non-empty tajweedSpans")
        let darkPalette = Set(darkSpans.map(\.colorArgb))
        XCTAssertNotEqual(lightPalette, darkPalette, "Light vs Dark theme switch in Reading List MUST update Tajweed ARGB palette colors")

        // MINOR-1: wordStudyOnly (Warsh Fatiha 1:0) MUST NOT highlight a verse on canvas or Reading List
        store.openWordStudyFromReadingList(
            verseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 0),
            wordPosition: 1,
            isUnnumberedBasmala: true
        )
        XCTAssertEqual(store.selectedHit?.wordStudyOnly, true)
        XCTAssertNil(store.selectedVerseForHighlight, "selectedVerseForHighlight MUST be nil for wordStudyOnly (Fatiha 1:0)")
        XCTAssertTrue(store.selectedVerseKeysOnCanvas.isEmpty, "selectedVerseKeysOnCanvas MUST be empty for wordStudyOnly")
        store.selectedHit = nil

        // MINOR-2: MushafOperationCanceller cancels cooperative FfiCancellationToken calls cleanly
        let preCancelled = MushafOperationCanceller()
        preCancelled.cancel()
        XCTAssertNil(
            adapter.shapeMushafPageForRenderer(
                renderer: .dkV2,
                rewayah: .hafs,
                page: 1,
                viewportWidth: 390,
                viewportHeight: 780,
                darkMode: false,
                tajweedEnabled: true,
                fontSizePx: nil,
                canceller: preCancelled
            )
        )
        XCTAssertTrue(
            adapter.getVerseByVersePageRange(
                script: .madani1421,
                rewayah: .hafs,
                startPage: 1,
                endPage: 1,
                darkMode: false,
                tajweedEnabled: true,
                canceller: preCancelled
            ).isEmpty
        )
    }

    // MARK: - Gate 2 Round 3 Repair Regression Tests (MAJOR-1, MAJOR-2, MINOR-1, MINOR-3, MINOR-4)

    @MainActor
    func testGate2R3Major1AbRepeatRangeAdvancesResetsStaleCountersAndClearsCrossSurah() throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let backend = NoOpAudioBackend()
        let player = BayaanAudioPlayer(engine: rust, backend: backend)
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 1)

        // @ai-start
        // Deterministic Surah 1 timestamps: 1:1 = 0..4000, ..., 1:7 = 24000..28000
        let fatihaEntries = (1...7).map { ayah in
            #"{"surah_number":1,"ayah_number":\#(ayah),"timestamp_from":\#((ayah - 1) * 4_000),"timestamp_to":\#(ayah * 4_000)}"#
        }
        let fatihaJson = "[\(fatihaEntries.joined(separator: ","))]"
        // The surah loads, and its first verse starts, once the timings have arrived.
        func provideFatihaTimings() {
            player.applyCdnTimestampsJson(rewayahId: player.mushafState.rewayatId, surah: 1, json: fatihaJson)
        }
        // @ai-end

        func hasSeekEffect(_ effects: [BayaanCoreModels.AudioEffect], toMs: UInt64? = nil) -> Bool {
            effects.contains { effect in
                if case let .seekToMs(_, pos) = effect {
                    return toMs == nil || pos == toMs
                }
                return false
            }
        }

        // 1. Seed a prior Full Player Repeat Studio session with verseRepeatCount = 3, rangeRepeatCount = 2
        //    so private activeVerseLoopRemaining (3) and activeRangeLoopRemaining (2) are non-trivial.
        player.startVerseRepeatStudio(
            VerseRepeatStudioConfig(
                surahNumber: 1,
                fromAyah: 1,
                toAyah: 3,
                verseRepeatCount: 3,
                rangeRepeatCount: 2,
                rate: 1.0,
                isActive: true
            )
        )
        XCTAssertEqual(player.repeatStudio.verseRepeatCount, 3)

        // 2. Call configureAbRepeat(1:1 -> 1:7) WITHOUT passing verseRepeatCount (exact Audio Options default):
        //    MUST default verseRepeatCount to 1 (NOT 0!) AND atomically reset stale loop counters!
        store.configureAbRepeat(
            startVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 1),
            endVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 7)
        )
        XCTAssertTrue(store.hasActiveAbRepeat)
        XCTAssertEqual(store.verseRepeatCount, 1, "Multi-verse A-B Repeat MUST default verseRepeatCount to 1, not 0")
        // @ai-start
        XCTAssertFalse(player.repeatStudio.isActive, "The reader's own player repeats, not the Repeat Studio")
        XCTAssertTrue(player.mushafState.active)
        XCTAssertEqual(player.mushafState.currentSurah, 1)
        XCTAssertEqual(player.mushafState.verseRepeatCount, 1)
        XCTAssertEqual(player.mushafState.rangeRepeatCount, 0)

        provideFatihaTimings()
        // @ai-end
        player.syncPositionMs(100)
        XCTAssertEqual(store.activePlayingVerse, BayaanCoreModels.VerseKey(surah: 1, ayah: 1))

        // Drive end-of-ayah ticks across 1:1 -> 1:2 -> ... -> 1:6: MUST advance cleanly with ZERO seek-back!
        for ayah in UInt16(1)...UInt16(6) {
            let startMs = UInt64(ayah - 1) * 4_000 + 200
            let nearEndMs = UInt64(ayah) * 4_000 - 50 // @ai
            backend.effects.removeAll()
            player.syncPositionMs(startMs)
            XCTAssertEqual(store.activePlayingVerse, BayaanCoreModels.VerseKey(surah: 1, ayah: ayah))

            backend.effects.removeAll()
            player.syncPositionMs(nearEndMs)
            XCTAssertFalse(
                hasSeekEffect(backend.effects) || hasSeekEffect(player.lastEffects),
                "A-B Repeat 1:1..1:7 must NOT trap or re-loop ayah 1:\(ayah) when verseRepeatCount == 1"
            )
        }

        // End of 1:7 (toAyah): MUST loop cleanly back to 1:1 (position 0 ms)!
        backend.effects.removeAll()
        player.syncPositionMs(24_200)
        XCTAssertEqual(store.activePlayingVerse, BayaanCoreModels.VerseKey(surah: 1, ayah: 7))
        backend.effects.removeAll()
        player.syncPositionMs(27_950) // @ai
        XCTAssertTrue(
            hasSeekEffect(backend.effects, toMs: 0) && hasSeekEffect(player.lastEffects, toMs: 0),
            "End of 1:7 in A-B Repeat 1:1..1:7 must seek back to 1:1 (0 ms)"
        )
        XCTAssertEqual(store.activePlayingVerse, BayaanCoreModels.VerseKey(surah: 1, ayah: 1))

        // 3. Explicit finite verseRepeatCount = 2, rangeRepeatCount = 1 on 1:1..1:2:
        //    Repeats 1:1 twice (even if an extra tick fires near end of pass 2), advances to 1:2,
        //    repeats 1:2 twice, then stops repeat studio & pauses.
        store.configureAbRepeat(
            startVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 1),
            endVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 2),
            verseRepeatCount: 2,
            rangeRepeatCount: 1
        )
        provideFatihaTimings() // @ai
        player.syncPositionMs(100)
        // End of 1:1 pass 1 -> seeks back to 0
        backend.effects.removeAll()
        player.syncPositionMs(3_950) // @ai
        XCTAssertTrue(hasSeekEffect(backend.effects, toMs: 0), "Pass 1 of 1:1 with verseRepeatCount=2 must loop back")
        // End of 1:1 pass 2 -> must advance without seeking (even on two ticks before boundary)
        // @ai-start
        player.syncPositionMs(100) // Two ticks inside the verse settle the seek.
        player.syncPositionMs(200)
        backend.effects.removeAll()
        player.syncPositionMs(3_950)
        // @ai-end
        XCTAssertFalse(hasSeekEffect(backend.effects), "Pass 2 of 1:1 must advance to 1:2")
        player.syncPositionMs(3_960)
        XCTAssertFalse(hasSeekEffect(backend.effects), "Stray tick at end of 1:1 pass 2 must not falsely re-loop 1:1")
        // Enter 1:2 -> pass 1 loops back to 4000, pass 2 finishes rangeRepeatCount=1 and pauses
        player.syncPositionMs(4_200)
        XCTAssertEqual(store.activePlayingVerse, BayaanCoreModels.VerseKey(surah: 1, ayah: 2))
        backend.effects.removeAll()
        player.syncPositionMs(7_950) // @ai
        XCTAssertTrue(hasSeekEffect(backend.effects, toMs: 4_000), "Pass 1 of 1:2 must loop back to 4000 ms")
        // @ai-start
        player.syncPositionMs(4_100)
        player.syncPositionMs(4_200)
        player.syncPositionMs(7_950)
        XCTAssertFalse(player.mushafState.active, "Completing finite rangeRepeatCount=1 must end the playback")
        // @ai-end

        // 4. Single-verse repeat (1:1 -> 1:1) defaults verseRepeatCount to 0 (infinite single-verse loop)
        store.configureAbRepeat(
            startVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 1),
            endVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 1)
        )
        XCTAssertEqual(player.mushafState.verseRepeatCount, 0) // @ai
        provideFatihaTimings() // @ai
        player.syncPositionMs(100)
        backend.effects.removeAll()
        player.syncPositionMs(3_950) // @ai
        XCTAssertTrue(hasSeekEffect(backend.effects, toMs: 0), "Single-verse repeat must loop 1:1 back to 0 ms")

        // 5. Cross-surah range (112:4 -> 113:1) MUST clear stale Surah 1 repeatStudio
        //    AND activate Rust cross-surah MushafPlaybackController A-B repeat (`D3-03`).
        store.configureAbRepeat(
            startVerse: BayaanCoreModels.VerseKey(surah: 112, ayah: 4),
            endVerse: BayaanCoreModels.VerseKey(surah: 113, ayah: 1),
            verseRepeatCount: 2,
            rangeRepeatCount: 3
        )
        XCTAssertFalse(player.repeatStudio.isActive, "Cross-surah A-B range must clear prior single-surah repeatStudio")
        XCTAssertTrue(store.hasActiveAbRepeat, "Cross-surah A-B range must remain active via Rust MushafPlaybackController")
        XCTAssertEqual(store.repeatRangeStart, BayaanCoreModels.VerseKey(surah: 112, ayah: 4))
        XCTAssertEqual(store.repeatRangeEnd, BayaanCoreModels.VerseKey(surah: 113, ayah: 1))
        XCTAssertEqual(store.verseRepeatCount, 2)
        XCTAssertEqual(store.rangeRepeatCount, 3)
        XCTAssertTrue(player.mushafState.active, "Cross-surah A-B repeat must activate Rust mushaf playback controller")
        XCTAssertEqual(player.mushafState.currentSurah, 112)
    }

    @MainActor
    func testGate2R3Major2SlidingWindowInvariantNoMountedEvictionAndNonBasmalaCacheHit() async throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available for live sliding-window & Basmala cache test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 42)
        await store.awaitPendingLoads()
        await store.awaitPendingShaping()

        // 1. Strict invariant across boundary and interior pages:
        //    Every page mounted by MushafReaderView.visiblePageWindow MUST be retained in store.activeWindowPages!
        for page in [UInt16(1), 2, 42, 300, 603, 604] {
            let mounted = Set(MushafReaderView.classicVisiblePageWindow(currentPage: page, totalPages: store.totalPages))
            let retained = store.activeWindowPages(centerPage: page)
            XCTAssertTrue(
                mounted.isSubset(of: retained),
                "Mounted classic TabView window \(mounted.sorted()) must be a subset of retained activeWindowPages \(retained.sorted()) on page \(page)"
            )
            XCTAssertEqual(mounted, retained)
        }

        // 2. Every mounted page around Page 42 ([41, 42, 43]) is loaded, decorated, and shaped — ZERO eviction!
        let mounted42 = MushafReaderView.classicVisiblePageWindow(currentPage: 42, totalPages: store.totalPages)
        XCTAssertEqual(mounted42, [41, 42, 43])
        for p in mounted42 {
            XCTAssertNotNil(store.loadedPages[p], "Mounted page \(p) must remain loaded (never evicted to ProgressView spinner)")
            XCTAssertNotNil(store.pageDecorations[p], "Mounted page \(p) must have cached decorations")
            XCTAssertNotNil(store.shapedPages[p], "Mounted page \(p) must be HarfBuzz-shaped")
        }
        XCTAssertNil(store.shapedPages[40], "Unmounted p-2 page 40 must NOT waste Phase 2 shaping CPU")
        XCTAssertNil(store.shapedPages[44], "Unmounted p+2 page 44 must NOT waste Phase 2 shaping CPU")

        // 3. Non-Basmala Page 42 (2:255) cache hit: repeated loadWindowAround(42) MUST NOT respawn hydration or shaping!
        XCTAssertNil(store.pageBasmalaTexts[42], "Page 42 (Al-Baqarah 2:253-256) has no Basmala line")
        let hydrationDispatchesBefore = store.windowHydrationDispatchCount
        let shapingDispatchesBefore = store.shapingDispatchCount

        store.loadWindowAround(42)
        XCTAssertEqual(
            store.windowHydrationDispatchCount,
            hydrationDispatchesBefore,
            "Repeated loadWindowAround(42) on non-Basmala page MUST hit cache in O(1) without respawning windowHydrationTask"
        )
        XCTAssertEqual(
            store.shapingDispatchCount,
            shapingDispatchesBefore,
            "Repeated loadWindowAround(42) MUST NOT respawn shapingTask when active window is already shaped"
        )

        // Switching theme (Light -> Dark) re-shapes colors but MUST STILL hit Phase 1 layout/decoration/basmala cache!
        store.setReadingTheme(.darkNavy)
        XCTAssertEqual(
            store.windowHydrationDispatchCount,
            hydrationDispatchesBefore,
            "Theme change on already-hydrated non-Basmala page MUST NOT respawn Phase 1 windowHydrationTask"
        )
        // Cancel background dark-mode shaping before exiting test so debug-build HarfBuzz doesn't linger.
        store.setReadingMode(.verseByVerse)
        await store.awaitPendingLoads()
    }

    @MainActor
    func testGate2R3Minor1Minor3Minor4ReadingListScrollSpreadGateQuickJumpAndBasmalaWbw() async throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available for live MINOR-1/3/4 test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(engine: rust, player: player, dataSource: adapter, initialPage: 2)
        store.setReadingMode(.verseByVerse)
        await store.awaitPendingLoads()

        // MINOR-1: Cross-page highlightSearchResult(2:255) from Page 2 -> Page 42 resolves target row once Page 42 rows load!
        let kursi = BayaanCoreModels.VerseKey(surah: 2, ayah: 255)
        let nonceBefore = store.searchHighlightNonce
        store.highlightSearchResult(verseKey: kursi)
        XCTAssertEqual(store.currentPage, 42)
        XCTAssertEqual(store.searchHighlightedVerse, kursi)
        XCTAssertEqual(store.searchHighlightNonce, nonceBefore + 1)
        // Before async load finishes, Page 2's rows do not contain 2:255
        XCTAssertNil(VerseByVerseView.targetRowId(for: kursi, in: store.verseByVerseItems))
        // After async Reading List hydration finishes, targetRowId resolves "2:255" so onChange(verseByVerseItems) scrolls to it!
        await store.awaitPendingLoads()
        XCTAssertEqual(VerseByVerseView.targetRowId(for: kursi, in: store.verseByVerseItems), "2:255")

        // MINOR-3a: Dual-Spread active-spread recitation gate handles BOTH odd right pages and even left pages!
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 1, currentPage: 2, totalPages: 604))
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 2, currentPage: 2, totalPages: 604))
        XCTAssertFalse(MushafSpreadView.isPageInActiveSpread(pageNumber: 3, currentPage: 2, totalPages: 604))
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 41, currentPage: 42, totalPages: 604))
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 42, currentPage: 42, totalPages: 604))
        XCTAssertFalse(MushafSpreadView.isPageInActiveSpread(pageNumber: 43, currentPage: 42, totalPages: 604))
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 1, currentPage: 1, totalPages: 604))
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 2, currentPage: 1, totalPages: 604))
        XCTAssertFalse(MushafSpreadView.isPageInActiveSpread(pageNumber: 3, currentPage: 1, totalPages: 604))

        // MINOR-4: Warsh Page 1 Reading List unnumbered Fatiha Basmala (1:0) has 4 Hafs 1:1 WBW words
        //          for inline HafsWordGridView AND preserves wordStudyOnly: true on word press!
        store.onPageSettled(1)
        store.setRewayah(.warsh)
        store.setWbwInlineEnabled(true)
        await store.awaitPendingLoads()

        let basmalaRow = try XCTUnwrap(
            store.verseByVerseItems.first(where: \.isUnnumberedBasmala),
            "Warsh Page 1 Reading List must contain unnumbered Fatiha Basmala row"
        )
        XCTAssertEqual(basmalaRow.wbwWords.count, 4, "Unnumbered Fatiha Basmala must carry 4 Hafs 1:1 WBW words for inline HafsWordGridView")
        let firstWbwWord = try XCTUnwrap(basmalaRow.wbwWords.first)
        store.openWordStudyFromReadingList(
            verseKey: firstWbwWord.verseKey,
            wordPosition: firstWbwWord.position,
            isUnnumberedBasmala: true
        )
        XCTAssertEqual(store.selectedHit?.wordStudyOnly, true)
        XCTAssertEqual(store.selectedHit?.initialScreen, .words)
        XCTAssertNil(store.selectedVerseForHighlight)
        XCTAssertTrue(store.selectedVerseKeysOnCanvas.isEmpty)
    }

    @MainActor
    func testMushafAndPlayerHonorDefaultReciterInsteadOfHardcodedMishary() async throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available for default-reciter Mushaf test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let catalog = try rust.searchReciters(query: nil, rewayahFilter: nil, styleFilter: nil, favoritesOnly: false)
        let hussary = try XCTUnwrap(
            catalog.first(where: {
                $0.id != BayaanAudioPlayer.defaultReciterId
                    && ($0.name.localizedCaseInsensitiveContains("hussary")
                        || $0.name.localizedCaseInsensitiveContains("husary")
                        || ($0.nameArabic?.contains("الحصري") == true))
                    && $0.rewayat.contains(where: { !$0.serverUrl.isEmpty })
            }) ?? catalog.first(where: {
                $0.id != BayaanAudioPlayer.defaultReciterId
                    && $0.rewayat.contains(where: { !$0.serverUrl.isEmpty })
            }),
            "Catalog must contain a non-Mishary reciter (e.g. Al-Hussary)"
        )
        let secondReciter = try XCTUnwrap(
            catalog.first(where: {
                $0.id != BayaanAudioPlayer.defaultReciterId
                    && $0.id != hussary.id
                    && $0.rewayat.contains(where: { !$0.serverUrl.isEmpty })
            }),
            "Catalog must contain a second distinct non-Mishary reciter"
        )

        // 1. User configures Al-Hussary as Default Reciter (without ever touching Mushaf picker).
        _ = try? rust.deletePreference(key: MushafReaderStore.reciterPrefKey)
        try rust.updateAppSettings(
            AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: hussary.id)
        )

        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(
            engine: rust,
            player: player,
            dataSource: adapter,
            initialPage: 1,
            deferInitialLoad: true
        )

        XCTAssertEqual(
            store.activeReciterId,
            hussary.id,
            "MushafReaderStore.init must honor saved defaultReciterId (Hussary) instead of forcing Mishary"
        )

        // 2. Playing from Mushaf plays Hussary (NOT Mishary).
        store.playMushafFromVerse(BayaanCoreModels.VerseKey(surah: 1, ayah: 1))
        XCTAssertEqual(
            player.mushafState.reciterId, // @ai
            hussary.id,
            "playMushafFromVerse must play user's default reciter (Hussary), never hardcoded Mishary"
        )
        store.stopPlayback() // @ai The reader's session hides the queue's track.

        // 3. Direct player.playVerse (e.g. VerseActionsSheet / Search 'Play from Here') plays Hussary.
        player.playVerse(BayaanCoreModels.VerseKey(surah: 2, ayah: 255), surahName: "Al-Baqarah")
        XCTAssertEqual(
            player.mushafState.reciterId,
            hussary.id,
            "BayaanAudioPlayer.playVerse with omitted reciter must honor user's default reciter (Hussary)"
        )

        // 4. Direct player.playSurah with omitted reciter plays Hussary.
        if let fatihah = try? rust.surah(number: 1) {
            player.playSurah(fatihah)
            XCTAssertEqual(
                player.playbackState.currentTrack?.reciterId,
                hussary.id,
                "BayaanAudioPlayer.playSurah with omitted reciter must honor user's default reciter (Hussary)"
            )
        }

        // 5. Explicit Mushaf reciter pick persists across fresh MushafReaderStore instances.
        store.selectReciter(secondReciter.id)
        let reopenedStore = MushafReaderStore(
            engine: rust,
            player: player,
            dataSource: adapter,
            initialPage: 1,
            deferInitialLoad: true
        )
        XCTAssertEqual(
            reopenedStore.activeReciterId,
            secondReciter.id,
            "Explicit Mushaf selectReciter must persist across reopening Mushaf"
        )

        // 6. Changing Default Reciter via AppSettingsStore syncs Mushaf back to Hussary.
        let settingsStore = AppSettingsStore(engine: rust)
        settingsStore.defaultReciterId = hussary.id
        reopenedStore.syncPreferredReciter()
        XCTAssertEqual(
            reopenedStore.activeReciterId,
            hussary.id,
            "Updating Settings -> Default Reciter must sync Mushaf's preferred reciter immediately"
        )
    }

    // MARK: - Swift Fix Batch 3A Regression Tests (D3-01, D1-02/03/08, D3-02/03/07/17/18, D4-03, D6-03/06)

    @MainActor
    func testRegressionD301CollidingGharibAndRasmSourceIdsDoNotCrashOrDrop() throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        // Independent gharib-v1.db and rasm-v1.db both start `sources.id` at 1, 2, ...
        let gharib = [
            WordStudySourceModel(id: 1, ord: 1, nameAr: "تفسير غريب القرآن", nameEn: "Gharib Source 1", authorAr: "ابن قتيبة", authorEn: "Ibn Qutaybah"),
            WordStudySourceModel(id: 2, ord: 2, nameAr: "المفردات في غريب القرآن", nameEn: "Gharib Source 2", authorAr: "الراغب الأصفهاني", authorEn: "Al-Raghib"),
        ]
        let rasm = [
            WordStudySourceModel(id: 1, ord: 1, nameAr: "المقنع في رسم مصاحف الأمصار", nameEn: "Rasm Source 1", authorAr: "أبو عمرو الداني", authorEn: "Al-Dani"),
            WordStudySourceModel(id: 2, ord: 2, nameAr: "مختصر التبيين لهجاء التنزيل", nameEn: "Rasm Source 2", authorAr: "أبو داود سليمان", authorEn: "Abu Dawud"),
        ]
        let adapter = LiveRustMushafStudyAdapter(
            rust: rust,
            stubGharibSources: gharib,
            stubRasmSources: rasm
        )
        let verse = BayaanCoreModels.VerseKey(surah: 1, ayah: 1)
        let studyStore = VerseStudyStore(
            initialVerseKey: verse,
            initialWordPosition: 1,
            engine: rust,
            dataSource: adapter
        )
        studyStore.loadForVerse(verse)

        // Separate collision-safe dictionaries MUST preserve BOTH Gharib & Rasm id=1/id=2 without trapping!
        XCTAssertEqual(studyStore.gharibSourcesById[1]?.nameEn, "Gharib Source 1")
        XCTAssertEqual(studyStore.gharibSourcesById[2]?.nameEn, "Gharib Source 2")
        XCTAssertEqual(studyStore.rasmSourcesById[1]?.nameEn, "Rasm Source 1")
        XCTAssertEqual(studyStore.rasmSourcesById[2]?.nameEn, "Rasm Source 2")

        // Combined WordStudyBundleModel.sources retains all 4 colliding entries (zero dropped Rasm citations).
        XCTAssertEqual(studyStore.wordStudy?.sources.count, 4)

        // Constructing GharibStudyView with combined colliding sources MUST NOT trap on Dictionary(uniqueKeysWithValues:).
        let gharibBundle = WordStudyBundleModel(
            verseKey: verse,
            gharibEntries: [
                GharibEntryModel(
                    verseKey: verse,
                    sourceId: 1,
                    ord: 1,
                    wordFrom: 1,
                    wordTo: 1,
                    tier: 1,
                    headword: "بِسْمِ",
                    gloss: "أبدأ باسم الله",
                    note: "",
                    part: "",
                    page: "1"
                ),
            ],
            sources: gharib + rasm
        )
        let view = GharibStudyView(
            bundle: gharibBundle,
            gharibSources: studyStore.gharibSources,
            themeSpec: MushafReadingThemeSpec.spec(for: .cream),
            fontScale: 1.0,
            engine: rust
        )
        _ = view.body
    }

    @MainActor
    func testRegressionD102D103D108MushafSettingsPersistenceAndScaling() throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(
            engine: rust,
            player: player,
            dataSource: adapter,
            initialPage: 1,
            deferInitialLoad: true
        )

        // 1. D1-02 / D3-P1-3: Scroll direction persists to BOTH app:settings:v1 and ui.mushafScrollDirection
        XCTAssertEqual(store.scrollDirection, "horizontal")
        XCTAssertFalse(store.isVerticalScroll)
        store.setScrollDirection("vertical")
        XCTAssertEqual(store.scrollDirection, "vertical")
        XCTAssertTrue(store.isVerticalScroll)
        XCTAssertEqual(try rust.getAppSettings().scrollDirection, "vertical")
        XCTAssertEqual(try rust.getPreference(key: MushafReaderStore.scrollDirectionPrefKey), "vertical")

        // 2. D1-03 / D3-04: Translation & Transliteration font size steppers persist & compute exact pt sizes
        //    Formula: `actualFontSize(forDisplayLevel: L) = 10 + (L - 1) * 4` (L=3 -> 18pt, L=7 -> 34pt, L=8 -> 38pt)
        store.setTranslationFontSizeLevel(8)
        XCTAssertEqual(store.translationFontSizeLevel, 8)
        XCTAssertEqual(store.translationFontSizePt, 38, accuracy: 0.01)
        XCTAssertEqual(try rust.getPreference(key: MushafReaderStore.translationFontSizePrefKey), "8")

        store.setTransliterationFontSizeLevel(7)
        XCTAssertEqual(store.transliterationFontSizeLevel, 7)
        XCTAssertEqual(store.transliterationFontSizePt, 34, accuracy: 0.01)
        XCTAssertEqual(try rust.getPreference(key: MushafReaderStore.transliterationFontSizePrefKey), "7")

        // 3. D1-08: keepScreenOn persists to app:settings:v1.keepScreenAwake
        store.keepScreenOn = false
        XCTAssertFalse(try rust.getAppSettings().keepScreenAwake)

        // 4. D3-05: appearanceMode persists to app:settings:v1.appearanceMode
        store.setAppearanceMode(.dark)
        XCTAssertEqual(store.appearanceMode, .dark)
        XCTAssertEqual(try rust.getAppSettings().appearanceMode, "dark")

        // 5. Reopening a fresh MushafReaderStore hydrates EVERY persisted setting accurately
        let reopened = MushafReaderStore(
            engine: rust,
            player: player,
            dataSource: adapter,
            initialPage: 1,
            deferInitialLoad: true
        )
        XCTAssertEqual(reopened.scrollDirection, "vertical")
        XCTAssertTrue(reopened.isVerticalScroll)
        XCTAssertEqual(reopened.translationFontSizeLevel, 8)
        XCTAssertEqual(reopened.transliterationFontSizeLevel, 7)
        XCTAssertFalse(reopened.keepScreenOn)
        XCTAssertEqual(reopened.appearanceMode, .dark)
    }

    @MainActor
    func testRegressionD302D303FiniteEndingVerseContinuousPlaybackAndAutoPageTurn() throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let backend = NoOpAudioBackend()
        let player = BayaanAudioPlayer(engine: rust, backend: backend)
        let store = MushafReaderStore(
            engine: rust,
            player: player,
            dataSource: adapter,
            initialPage: 1,
            deferInitialLoad: true
        )

        // 1. D3-03: 1x/1x finite same-surah selection (1:1 -> 1:3) MUST enforce ending verse 1:3!
        store.playMushafSelection(
            startVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 1),
            endVerse: BayaanCoreModels.VerseKey(surah: 1, ayah: 3)
        )
        // @ai-start
        // (ReaderStoreRegressionTests plays such a range to its end.)
        XCTAssertTrue(player.mushafState.active, "1x/1x finite range must run via Rust MushafPlaybackController")
        XCTAssertEqual(player.mushafState.currentSurah, 1)
        XCTAssertEqual(player.mushafState.verseRepeatCount, 1)
        XCTAssertEqual(player.mushafState.rangeRepeatCount, 1)
        // @ai-end
        XCTAssertEqual(store.repeatRangeStart, BayaanCoreModels.VerseKey(surah: 1, ayah: 1))
        XCTAssertEqual(store.repeatRangeEnd, BayaanCoreModels.VerseKey(surah: 1, ayah: 3))
        XCTAssertFalse(store.hasActiveAbRepeat, "1x/1x finite play must not falsely show repeat-active badge")

        // 2. D3-03: 1x/1x cross-surah selection (112:3 -> 113:2) routes through Rust MushafPlaybackController
        store.playMushafSelection(
            startVerse: BayaanCoreModels.VerseKey(surah: 112, ayah: 3),
            endVerse: BayaanCoreModels.VerseKey(surah: 113, ayah: 2)
        )
        XCTAssertTrue(player.mushafState.active, "Cross-surah 1x/1x range must run via Rust MushafPlaybackController")
        XCTAssertEqual(store.repeatRangeStart, BayaanCoreModels.VerseKey(surah: 112, ayah: 3))
        XCTAssertEqual(store.repeatRangeEnd, BayaanCoreModels.VerseKey(surah: 113, ayah: 2))
        XCTAssertFalse(store.hasActiveAbRepeat)

        // @ai-start
        // 3. D3-02: Continuous playMushafFromVerse has no end, so playback never stops dead at 1:7
        store.playMushafFromVerse(BayaanCoreModels.VerseKey(surah: 1, ayah: 1))
        XCTAssertNil(store.repeatRangeEnd)
        player.audioBackendDidFinishCurrentItem()
        XCTAssertTrue(player.mushafState.active)
        XCTAssertEqual(player.mushafState.currentSurah, 2, "After Surah 1 the reader goes on to Surah 2")
        // @ai-end

        // 4. D3-02: Auto-page-turn follows activePlayingVerse onto Page 42 (2:255) when enabled
        player.audioBackendDidBecomeReady(durationMs: 45_000)
        XCTAssertTrue(store.isAudioPlaying, "Mushaf audio must be actively playing once backend reports track ready")
        store.autoPageTurnEnabled = false
        let turnedWhileDisabled = store.followActivePlayingVersePageIfNeeded(
            BayaanCoreModels.VerseKey(surah: 2, ayah: 255)
        )
        XCTAssertFalse(turnedWhileDisabled)
        XCTAssertEqual(store.currentPage, 1)

        store.autoPageTurnEnabled = true
        let turnedWhileEnabled = store.followActivePlayingVersePageIfNeeded(
            BayaanCoreModels.VerseKey(surah: 2, ayah: 255)
        )
        XCTAssertTrue(turnedWhileEnabled)
        XCTAssertEqual(store.currentPage, 42, "Auto-page-turn must turn to Page 42 for Al-Baqarah 2:255")
    }

    @MainActor
    func testRegressionD307D317D403D606SpreadWindowThemesHydrationBulkNotesAndAnchorParsing() async throws {
        // 1. D4-03: 3-part "S:A:W" and 2-part "S:A" deep-link anchor parsing
        let threePart = MushafReaderView.parseAnchor("2:255:3")
        XCTAssertEqual(threePart?.verseKey, BayaanCoreModels.VerseKey(surah: 2, ayah: 255))
        XCTAssertEqual(threePart?.wordPosition, 3)

        let twoPart = MushafReaderView.parseAnchor("1:7")
        XCTAssertEqual(twoPart?.verseKey, BayaanCoreModels.VerseKey(surah: 1, ayah: 7))
        XCTAssertNil(twoPart?.wordPosition)

        XCTAssertNil(MushafReaderView.parseAnchor("2:255:0"))
        XCTAssertNil(MushafReaderView.parseAnchor("2:255:bad"))
        XCTAssertNil(MushafReaderView.parseAnchor("999:1"))
        XCTAssertNil(MushafReaderView.parseAnchor(""))

        // 2. D3-07: Effective iPad landscape dual-spread expands activeWindowPages to prevent facing-page eviction
        let rust = try UniFfiBayaanEngine.inMemory()
        let page1Stub = BayaanCoreModels.PageLayout(
            pageNumber: 1,
            script: .madani1421,
            rewayah: .hafs,
            juzNumber: 1,
            hizbNumber: 1,
            lines: [
                BayaanCoreModels.MushafLine(
                    lineNumber: 1,
                    lineType: .ayah,
                    isCentered: false,
                    surahNumber: 1,
                    words: [
                        BayaanCoreModels.MushafWord(id: 1, verseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 1), position: 1, text: "بِسْمِ", isAyahEnd: false),
                        BayaanCoreModels.MushafWord(id: 2, verseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 2), position: 1, text: "ٱلْحَمْدُ", isAyahEnd: false),
                        BayaanCoreModels.MushafWord(id: 3, verseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 3), position: 1, text: "ٱلرَّحْمَـٰنِ", isAyahEnd: false),
                    ]
                ),
            ]
        )
        let adapter = LiveRustMushafStudyAdapter(rust: rust, stubPageLayouts: [1: page1Stub])
        let player = BayaanAudioPlayer(engine: rust, backend: NoOpAudioBackend())
        let store = MushafReaderStore(
            engine: rust,
            player: player,
            dataSource: adapter,
            initialPage: 1,
            deferInitialLoad: true
        )

        XCTAssertEqual(store.activeWindowPages(centerPage: 10), Set([9, 10, 11]))
        store.setEffectiveDualSpread(true)
        // Page 10 sits on facing spread [10, 9]; 3-spread window covers prev [8, 7], current [10, 9], next [12, 11].
        XCTAssertEqual(store.activeWindowPages(centerPage: 10), Set([7, 8, 9, 10, 11, 12]))
        store.setEffectiveDualSpread(false)

        // 3. D6-06: Bulk refreshAnnotations() detects both single-verse & multi-verse notes without N+1 loop
        rust.upsertNote(
            BayaanCoreModels.VerseNote(
                id: "note-single-1-1",
                verseKey: BayaanCoreModels.VerseKey(surah: 1, ayah: 1),
                body: "Opening reflection",
                tags: [],
                updatedAtMs: 1_000
            )
        )
        try rust.addMultiVerseNote(
            MultiVerseNoteModel(
                id: "note-multi-1-2-3",
                verseKey: "1:2",
                surahNumber: 1,
                ayahNumber: 2,
                content: "Praise and mercy range reflection",
                verseKeys: ["1:2", "1:3"],
                tags: [],
                rewayahId: .hafs,
                createdAtMs: 2_000,
                updatedAtMs: 2_000
            )
        )
        store.loadWindowAround(1)
        await store.awaitPendingLoads()
        store.refreshAnnotations()
        XCTAssertTrue(store.notedVerses.contains(BayaanCoreModels.VerseKey(surah: 1, ayah: 1)))
        XCTAssertTrue(store.notedVerses.contains(BayaanCoreModels.VerseKey(surah: 1, ayah: 2)))
        XCTAssertTrue(store.notedVerses.contains(BayaanCoreModels.VerseKey(surah: 1, ayah: 3)))

        // 4. D3-17: Toggling showThemes while a hydration task is already in-flight on the exact
        //    same missing page set ([10, 9, 11]) MUST NOT be skipped by a colliding `hydrationKey`
        //    (which previously omitted `showThemes` & `drawsQcf`).
        store.onPageSettled(10)
        let dispatchesBefore = store.windowHydrationDispatchCount
        store.setShowThemes(true)
        await store.awaitPendingLoads()
        XCTAssertGreaterThan(
            store.windowHydrationDispatchCount,
            dispatchesBefore,
            "Toggling showThemes mid-hydration must invalidate hydrationKey and dispatch theme hydration"
        )
    }

    @MainActor
    func testRegressionD603D318HifzAudioMeterIsolationAndModelDownloadDeduplication() async throws {
        // 1. D6-03: HifzAudioMeterState updates waveform/micLevel independently of HifzUiState
        let meter = HifzAudioMeterState()
        let uiSnapshot = HifzUiState()
        meter.update(level: 0.72, isSpeech: true)
        XCTAssertEqual(meter.micLevel, 0.72, accuracy: 0.001)
        XCTAssertTrue(meter.isSpeechActive)
        XCTAssertEqual(meter.waveformBars.last ?? 0, 0.72, accuracy: 0.001)
        XCTAssertEqual(uiSnapshot.micLevel, 0, "Meter updates must remain isolated from HifzUiState")
        meter.reset()
        XCTAssertFalse(meter.isSpeechActive)
        XCTAssertEqual(meter.micLevel, 0)
        XCTAssertTrue(meter.waveformBars.allSatisfy { $0 == 0 })

        // 2. D3-18: Concurrent TilawaModelManager.ensureModels calls deduplicate onto one active task
        final class CountingSlowDownloader: ArtifactDownloading, @unchecked Sendable {
            private let lock = NSLock()
            private var calls: Int = 0
            var invocationCount: Int { lock.withLock { calls } }

            func download(
                from remoteURL: URL,
                to destinationPartURL: URL,
                expectedBytes: Int64,
                onProgress: @escaping @Sendable (_ downloaded: Int64, _ total: Int64) -> Void
            ) async throws {
                lock.withLock { calls += 1 }
                try await Task.sleep(nanoseconds: 60_000_000)
                throw TilawaDownloadError.cancelled
            }
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan-d318-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let downloader = CountingSlowDownloader()
        let manager = TilawaModelManager(
            documentsDirectory: tempDir,
            modelsDirectory: tempDir.appendingPathComponent("recitation", isDirectory: true),
            downloader: downloader
        )

        async let first = manager.ensureModels(includeJudge: true)
        async let second = manager.ensureModels(includeJudge: true)
        let (r1, r2) = await (first, second)
        if case .success = r1 { XCTFail("Expected stubbed cancellation failure") }
        if case .success = r2 { XCTFail("Expected stubbed cancellation failure") }
        XCTAssertEqual(
            downloader.invocationCount,
            1,
            "Concurrent ensureModels calls must await the single in-flight download task instead of racing on disk"
        )
    }

    @MainActor
    func testRegressionRC05RC08RC11RC12RC13RoundDMushafStudySpreadDeepLinkAndPolish() throws {
        // 1. RC-05: Compact phone landscape (874x402 w/ 59pt Dynamic Island insets) produces
        //    uncrushed, vertically scrollable 15-line metrics and trims short-page top slack on Page 2.
        let standardMetrics = MushafPageFrameView.computePhoneLandscapeMetrics(
            viewportSize: CGSize(width: 874, height: 402),
            safeTop: 0,
            safeBottom: 21,
            safeLeft: 59,
            safeRight: 59,
            pageNumber: 106,
            lineCount: 15
        )
        XCTAssertEqual(standardMetrics.pageWidth, 720, accuracy: 0.5)
        XCTAssertGreaterThan(standardMetrics.cardHeight, 1000, "15-line landscape canvas must scroll vertically rather than squeezing into 402pt")
        XCTAssertGreaterThanOrEqual(standardMetrics.baseLineHeight, 60, "Line height must stay well above glyph height to prevent overlapping calligraphy")
        XCTAssertEqual(standardMetrics.shortTopOffset, 0, accuracy: 0.01)

        let openingMetrics = MushafPageFrameView.computePhoneLandscapeMetrics(
            viewportSize: CGSize(width: 874, height: 402),
            safeTop: 0,
            safeBottom: 21,
            safeLeft: 59,
            safeRight: 59,
            pageNumber: 2,
            lineCount: 8
        )
        XCTAssertLessThan(openingMetrics.shortTopOffset, 0, "Opening pages 1-2 must trim blank top slack in scrollable landscape")
        XCTAssertLessThan(openingMetrics.cardHeight, standardMetrics.cardHeight)

        // 2. RC-08: Word Study placeholder resolution, WBW Arabic morph colon anchoring,
        //    Rasm LTR BiDi isolation, and Tanzil source citation formatting.
        let vk2_2 = BayaanCoreModels.VerseKey(surah: 2, ayah: 2)
        let verseWords: [BayaanCoreModels.WbwWord] = [
            .init(id: 1, verseKey: vk2_2, position: 1, textUthmani: "ذَٰلِكَ", translation: "That", transliteration: "dhalika"),
            .init(id: 2, verseKey: vk2_2, position: 2, textUthmani: "ٱلْكِتَٰبُ", translation: "the Book", transliteration: "al-kitabu"),
            .init(id: 3, verseKey: vk2_2, position: 3, textUthmani: "لَا", translation: "no", transliteration: "la"),
            .init(id: 4, verseKey: vk2_2, position: 4, textUthmani: "رَيْبَۛ", translation: "doubt", transliteration: "rayba"),
        ]
        let resolvedIrab = WordStudyTextFormatter.resolveWordRefPlaceholders(
            "بدل من {{1}}، والجملة {{3}} {{4}} خبر ثانٍ.",
            verseKey: vk2_2,
            verseWords: verseWords,
            engine: nil,
            language: .en
        )
        XCTAssertFalse(resolvedIrab.contains("{{"), "No raw {{N}} placeholders may survive formatting: \(resolvedIrab)")
        XCTAssertTrue(resolvedIrab.contains("«ذَٰلِكَ»"))
        XCTAssertTrue(resolvedIrab.contains("«لَا»"))
        XCTAssertTrue(resolvedIrab.contains("«رَيْبَ»"), "Waqf mark U+06DB must be stripped by quotableWord")

        let morphChip = WordStudyTextFormatter.formatMorphChipText(label: "الأصل المعجمي", value: "ذلك")
        XCTAssertTrue(morphChip.hasPrefix("\u{200F}الأصل المعجمي\u{200F}: "))
        XCTAssertTrue(morphChip.contains("\u{2068}ذلك\u{2069}"))

        let rasmLtr = WordStudyTextFormatter.formatRasmExplanation("ا is not written in the mushaf.", isRTL: false)
        XCTAssertTrue(rasmLtr.hasPrefix("\u{200E}\u{2068}ا\u{2069}"))
        XCTAssertTrue(rasmLtr.hasSuffix("in the mushaf."))

        let rasmSources = [
            WordStudySourceModel(id: 1, ord: 1, nameAr: "تنزيل", nameEn: "Tanzil", authorAr: "", authorEn: ""),
        ]
        let rasmCitation = WordStudyTextFormatter.formatRasmSourceCitation(sources: rasmSources, engine: nil, language: .en)
        XCTAssertNotNil(rasmCitation)
        XCTAssertTrue(rasmCitation?.contains("Tanzil") == true)

        // 3. RC-11: Dual-spread fixed-count RTL collection index bijection across all 302 spreads.
        let totalSpreads = 302
        for spread in [0, 1, 2, 150, 301] {
            let item = MushafSpreadView.collectionItemIndex(forSpreadIndex: spread, totalSpreads: totalSpreads)
            XCTAssertEqual(item, totalSpreads - 1 - spread)
            XCTAssertEqual(
                MushafSpreadView.spreadIndex(forCollectionItem: item, totalSpreads: totalSpreads),
                spread
            )
        }
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 5, currentPage: 5, totalPages: 604))
        XCTAssertTrue(MushafSpreadView.isPageInActiveSpread(pageNumber: 6, currentPage: 5, totalPages: 604))
        XCTAssertFalse(MushafSpreadView.isPageInActiveSpread(pageNumber: 4, currentPage: 5, totalPages: 604))

        // 4. RC-12: Transient deep-link ?theme=dark / ?theme=light resolves paired theme cleanly
        //    without mutating AppSettingsStore or persisted user.db!
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan-rc12-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = tmpDir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)
        let settings = AppSettingsStore(engine: engine)
        settings.readingTheme = .cream
        let beforeTheme = try engine.getPreference(key: "ui.activeReadingThemeId")

        let darkTransient = BayaanRootView.resolveTransientReadingTheme(
            for: .dark,
            currentPersisted: settings.readingTheme,
            engine: engine
        )
        XCTAssertTrue(darkTransient.isDark, "?theme=dark must resolve to a dark reading theme")
        XCTAssertEqual(settings.readingTheme, .cream, "Transient theme resolution must not mutate settingsStore")
        XCTAssertEqual(try engine.getPreference(key: "ui.activeReadingThemeId"), beforeTheme, "Transient theme resolution must not clobber user.db")

        let lightTransient = BayaanRootView.resolveTransientReadingTheme(
            for: .light,
            currentPersisted: .oled,
            engine: engine
        )
        XCTAssertFalse(lightTransient.isDark, "?theme=light from OLED must resolve to a light reading theme")

        // 5. RC-13: Deepened Light-mode active Surah title palette stops exist and are distinct.
        XCTAssertEqual(SurahActiveTitlePalette.lightColorsHex.count, 12)
        XCTAssertEqual(SurahActiveTitlePalette.lightPair(for: 1).count, 2)
    }

    func testRegressionRE01RE02RE06RE10RoundEIconIsolationJuzLookupMedallionGlueAndReciterFormatting() async {
        // 1. RE-01: BayaanIconView & BayaanExtendedIconView nonisolated Canvas builders execute safely
        //    off @MainActor (Task.detached) without hitting Swift 6 MainActor isolation assertions.
        let builtOffMain = await Task.detached(priority: .userInitiated) { () -> Bool in
            let primaryLayers = BayaanIcon.heart.resolvedPaths(filled: true)
            let primaryRenderer: @Sendable (inout GraphicsContext, CGSize) -> Void =
                BayaanIconView.makeLayerRenderer(
                    layers: primaryLayers,
                    rawScale: 1.0,
                    size: 22,
                    color: .primary,
                    secondaryColor: nil
                )
            _ = primaryRenderer
            _ = BayaanIconView.makeLayerCanvas(
                for: .heart,
                size: 22,
                color: .primary,
                secondaryColor: nil,
                filled: true
            )
            _ = BayaanIconView.makeLayerCanvas(
                for: .makkah,
                size: 20,
                color: .primary,
                secondaryColor: .secondary,
                filled: false
            )
            let extLayers = BayaanExtendedIcon.featherBookmark.resolvedPaths()
            _ = BayaanExtendedIconView.makeLayerCanvas(
                for: .featherBookmark,
                size: 20,
                color: .primary,
                secondaryColor: nil
            )
            return !primaryLayers.isEmpty && !extLayers.isEmpty
        }.value
        XCTAssertTrue(builtOffMain, "Icon Canvas builders must execute cleanly on background threads off @MainActor")

        // 2. RE-02: Canonical MushafMetadata Juz lookup never falls back to Juz 1 on mid-Mushaf pages.
        XCTAssertEqual(MushafMetadata.juzForPage(1), 1)
        XCTAssertEqual(MushafMetadata.juzForPage(50), 3)
        XCTAssertEqual(MushafMetadata.juzForPage(106), 6)
        XCTAssertEqual(MushafMetadata.juzForPage(50, script: .qcfV2), 3)
        XCTAssertEqual(MushafMetadata.juzForPage(106, script: .qcfV2), 6)
        XCTAssertEqual(MushafMetadata.juzForPage(604, script: .qcfV2), 30)

        // 3. RE-06: Reading List ayah-end medallion uses non-breaking joiner (\u{00A0}) and
        //    Page 2 (Al-Baqarah) disables wide basm=1 stretching while Pages 3+ enable it.
        XCTAssertTrue(VerseByVerseView.ayahMedallionJoiner.contains("\u{00A0}"))
        let glued = VerseByVerseView.joinedArabicVerseText(
            words: ["ذَٰلِكَ", "ٱلْكِتَٰبُ", "لَا", "رَيْبَ", "فِيهِ"],
            ayahMedallionText: "\u{06DD}٢"
        )
        XCTAssertTrue(
            glued.contains("فِيهِ\u{00A0}"),
            "Ayah-end medallion must be glued to the last word with NBSP to prevent orphan trailing lines: \(glued)"
        )
        XCTAssertFalse(
            glued.contains("فِيهِ \u{06DD}"),
            "Breakable ASCII space before ayah-end medallion must not be emitted"
        )
        XCTAssertFalse(VerseByVerseView.shouldUseBasmOpentypeFeature(pageNumber: 1, surahId: 1))
        XCTAssertFalse(VerseByVerseView.shouldUseBasmOpentypeFeature(pageNumber: 2, surahId: 2))
        XCTAssertTrue(VerseByVerseView.shouldUseBasmOpentypeFeature(pageNumber: 50, surahId: 3))
        XCTAssertTrue(VerseByVerseView.shouldUseBasmOpentypeFeature(pageNumber: 604, surahId: 112))

        // 4. RE-10: Reciters singular/plural formatting & unique rewayat count consistency.
        XCTAssertEqual(M5Formatting.recitersFoundLabel(1, engine: nil, language: .en), "1 reciter found")
        XCTAssertEqual(M5Formatting.recitersFoundLabel(0, engine: nil, language: .en), "0 reciters found")
        XCTAssertEqual(M5Formatting.recitersFoundLabel(2, engine: nil, language: .en), "2 reciters found")
        XCTAssertEqual(M5Formatting.recitersFoundLabel(1, engine: nil, language: .ar), "قارئ واحد")
        XCTAssertEqual(M5Formatting.recitersFoundLabel(2, engine: nil, language: .ar), "قارئان")
        XCTAssertEqual(M5Formatting.recitersFoundLabel(5, engine: nil, language: .ar), "5 قرّاء")

        let multiStyleHafsReciter = CatalogReciter(
            id: "rec-test",
            name: "Test Reciter",
            slug: "test-reciter",
            rewayat: [
                CatalogRewayatStream(id: "r1", reciterId: "rec-test", rawName: "Hafs A'n Assem", slug: "hafs", displayName: "Hafs", rawStyle: "murattal", style: .murattal, serverUrl: "https://example.com/1/"),
                CatalogRewayatStream(id: "r2", reciterId: "rec-test", rawName: "Hafs A'n Assem", slug: "hafs", displayName: "Hafs", rawStyle: "mojawwad", style: .mojawwad, serverUrl: "https://example.com/2/"),
                CatalogRewayatStream(id: "r3", reciterId: "rec-test", rawName: "Warsh A'n Nafi'", slug: "warsh", displayName: "Warsh", rawStyle: "murattal", style: .murattal, serverUrl: "https://example.com/3/"),
            ]
        )
        XCTAssertEqual(M5Formatting.countUniqueRewayat(for: multiStyleHafsReciter), 2)
        XCTAssertEqual(
            M5Formatting.browseReciterCardSubtitle(multiStyleHafsReciter, engine: nil, language: .en),
            "2 rewayat available"
        )
    }
}
