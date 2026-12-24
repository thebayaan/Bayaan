import BayaanCoreModels
import BayaanFFI
import BayaanUI
import Foundation

extension LiveRustMushafStudyDataSource {
    func mapReadingPageProjection(
        _ ffi: BayaanFFI.FfiReadingPageProjection,
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId
    ) -> ReadingPageProjectionModel {
        var surahBasmalas: [UInt16: String] = [:]
        var verses: [ReadingVerseProjectionModel] = []
        for entry in ffi.entries {
            switch entry {
            case let .surahHeader(banner, basmala):
                if let basmala, !basmala.text.isEmpty {
                    surahBasmalas[banner.surahNumber] = basmala.text
                }
            case let .verse(v):
                let vk = BayaanCoreModels.VerseKey(surah: v.verseKey.surah, ayah: v.verseKey.ayah)
                let readingWords: [ReadingWordProjectionModel] = v.words.map { w in
                    let wordVk = BayaanCoreModels.VerseKey(surah: w.verseKey.surah, ayah: w.verseKey.ayah)
                    return ReadingWordProjectionModel(
                        wordId: w.wordId,
                        verseKey: wordVk,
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
            pageNumber: ffi.pageNumber,
            script: script,
            rewayah: rewayah,
            juzNumber: ffi.juzNumber ?? MushafMetadata.juzForPage(ffi.pageNumber, script: script),
            hizbNumber: ffi.hizbNumber ?? MushafMetadata.hizbForPage(ffi.pageNumber, script: script),
            surahBasmalas: surahBasmalas,
            verses: verses
        )
    }

    // MARK: - Private Slim `FfiTajweedSpan` & M2 FFI Mappers

    func mapShapedPage(
        _ ffi: BayaanFFI.FfiShapedPage,
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId
    ) -> ShapedPageModel {
        let lines: [ShapedLineModel] = ffi.lines.map { line in
            let lineType: BayaanCoreModels.MushafLineType = switch line.lineType {
            case .surahName: .surahName
            case .basmallah: .basmallah
            case .ayah: .ayah
            }
            let alignment: BayaanCoreModels.LineAlignment = switch line.alignment {
            case .justifiedRtl: .justifiedRtl
            case .centeredRtl: .centeredRtl
            case .rightAlignedRtl: .rightAlignedRtl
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
                words: line.words.map { w in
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
                },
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

    static func toFfiRenderer(_ renderer: BayaanCoreModels.MushafRenderer) -> BayaanFFI.MushafRenderer {
        switch renderer {
        case .dkV1: return .dkV1
        case .dkV2: return .dkV2
        case .dkIndopak: return .dkIndopak
        case .qcfV2: return .qcfV2
        }
    }

    private static func fromFfiRenderer(_ renderer: BayaanFFI.MushafRenderer) -> BayaanCoreModels.MushafRenderer {
        switch renderer {
        case .dkV1: return .dkV1
        case .dkV2: return .dkV2
        case .dkIndopak: return .dkIndopak
        case .qcfV2: return .qcfV2
        }
    }

    static func toFfiScript(_ script: BayaanCoreModels.MushafScript) -> BayaanFFI.MushafScript {
        switch script {
        case .madani1405: return .madani1405
        case .madani1421: return .madani1421
        case .madani1441: return .madani1441
        case .indoPak: return .indoPak
        case .qcfV1: return .qcfV1
        case .qcfV2: return .qcfV2
        }
    }

    private static func fromFfiScript(_ script: BayaanFFI.MushafScript) -> BayaanCoreModels.MushafScript {
        switch script {
        case .madani1405: return .madani1405
        case .madani1421: return .madani1421
        case .madani1441: return .madani1441
        case .indoPak: return .indoPak
        case .qcfV1: return .qcfV1
        case .qcfV2: return .qcfV2
        }
    }

    static func toFfiRewayah(_ rewayah: BayaanCoreModels.RewayahId) -> BayaanFFI.RewayahId {
        switch rewayah {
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

    static func fromFfiRewayah(_ rewayah: BayaanFFI.RewayahId) -> BayaanCoreModels.RewayahId {
        switch rewayah {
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

    static func toFfiLanguage(_ lang: BayaanCoreModels.LanguageCode) -> BayaanFFI.LanguageCode {
        switch lang {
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

    static func mapRendererResolution(_ ffi: BayaanFFI.FfiRendererResolution) -> RendererResolutionModel {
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

    static func mapTaxonomyEntry(_ ffi: BayaanFFI.FfiRewayahTaxonomyEntry) -> RewayahTaxonomyEntryModel {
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

    static func mapPageLayout(_ ffi: BayaanFFI.PageLayout) -> BayaanCoreModels.PageLayout {
        let coreScript = fromFfiScript(ffi.script)
        return BayaanCoreModels.PageLayout(
            pageNumber: ffi.pageNumber,
            script: coreScript,
            rewayah: fromFfiRewayah(ffi.rewayah),
            juzNumber: ffi.juzNumber ?? MushafMetadata.juzForPage(ffi.pageNumber, script: coreScript),
            hizbNumber: ffi.hizbNumber ?? MushafMetadata.hizbForPage(ffi.pageNumber, script: coreScript),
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

    static func mapVerseUnitSelection(_ sel: BayaanFFI.FfiVerseUnitSelection) -> VerseUnitSelectionModel {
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

    static func mapQcfPlacedLine(_ m: BayaanFFI.FfiQcfPlacedLine) -> QcfPlacedLineModel {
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

    static func mapSimilarMatch(_ m: BayaanFFI.SimilarVerseMatch) -> SimilarVerseMatchModel {
        SimilarVerseMatchModel(
            matchedVerseKey: BayaanCoreModels.VerseKey(surah: m.matchedVerseKey.surah, ayah: m.matchedVerseKey.ayah),
            matchedWordsCount: m.matchedWordsCount,
            coverage: m.coverage,
            score: m.score,
            wordRanges: m.wordRanges.map { WordRangeModel(fromWord: $0.from, toWord: $0.to) }
        )
    }

    static func mapIrabBookPassages(_ bp: BayaanFFI.FfiIrabBookPassages) -> IrabBookPassagesModel {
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
}
