import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import Foundation

extension LiveRustMushafStudyDataSource {
    public func shapeMushafPage(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        widthPx: Float,
        fontSizePx: Float,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> ShapedPageModel? {
        guard let ffi = try? rustEngine.shapeMushafPage(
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
            let words = line.words.map { w in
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
            let glyphs = line.glyphs.map { g in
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
            }
            let tajweed = line.tajweedSpans.map(mapTajweedSpan)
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
                words: words,
                glyphs: glyphs,
                tajweedSpans: tajweed,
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

    public func getPageDecorations(script: BayaanCoreModels.MushafScript, page: UInt16) -> PageDecorationsModel {
        getPageDecorationsForRewayah(script: script, rewayah: .hafs, page: page)
    }

    public func getPageDecorationsForRewayah(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16
    ) -> PageDecorationsModel {
        let numbering: BayaanFFI.NumberingSystem = rustEngine.currentLanguage() == .ar ? .arab : .latn
        let fallbackJuz = MushafMetadata.juzForPage(page, script: script)
        let fallbackHizb = MushafMetadata.hizbForPage(page, script: script)
        guard let ffi = try? rustEngine.rawEngine.getPageDecorationsForRewayah(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            page: page,
            numbering: numbering
        ) else {
            return PageDecorationsModel(
                pageNumber: page,
                script: script,
                pageNumberLocalized: rustEngine.formatNumber(Int64(page)),
                juzNumber: fallbackJuz,
                hizbNumber: fallbackHizb,
                rubNumber: 0,
                juzLabelEn: "Juz \(fallbackJuz)",
                hizbLabelEn: "Hizb \(fallbackHizb)",
                primarySurahNumber: nil,
                primarySurahNameAr: nil,
                primarySurahNameEn: nil,
                surahBanners: [],
                basmalaMarkers: [],
                isHizbBoundary: false
            )
        }
        let juzNum: UInt8 = ffi.juzNumber ?? fallbackJuz
        let hizbNum: UInt8 = ffi.hizbNumber ?? fallbackHizb
        let rubNum: UInt8 = ffi.rubNumber ?? 0
        let banners: [SurahBannerDescriptorModel] = ffi.surahBanners.map { b in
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
                bismillahPre: b.bismillahPre
            )
        }
        let basmalas: [BasmalaMarkerModel] = ffi.basmalaMarkers.map { m in
            BasmalaMarkerModel(
                lineNumber: m.lineNumber,
                surahNumber: m.surahNumber,
                text: m.text,
                useBasmOpentypeFeature: m.useBasmOpentypeFeature
            )
        }
        return PageDecorationsModel(
            pageNumber: ffi.pageNumber,
            script: script,
            pageNumberLocalized: ffi.pageNumberLocalized,
            juzNumber: juzNum,
            hizbNumber: hizbNum,
            rubNumber: rubNum,
            juzLabelEn: ffi.juzLabelEn ?? "Juz \(juzNum)",
            hizbLabelEn: ffi.hizbLabelEn ?? "Hizb \(hizbNum)",
            primarySurahNumber: ffi.primarySurahNumber,
            primarySurahNameAr: ffi.primarySurahNameAr,
            primarySurahNameEn: ffi.primarySurahNameEn,
            surahBanners: banners,
            basmalaMarkers: basmalas,
            isHizbBoundary: !ffi.divisionMarkers.isEmpty
        )
    }

    public func getPageTajweedSpans(script: BayaanCoreModels.MushafScript, page: UInt16, darkMode: Bool) -> [LineTajweedSpansModel] {
        getPageTajweedSpansForRewayah(script: script, rewayah: .hafs, page: page, darkMode: darkMode)
    }

    public func getPageTajweedSpansForRewayah(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        darkMode: Bool
    ) -> [LineTajweedSpansModel] {
        guard let ffi = try? rustEngine.rawEngine.getPageTajweedSpansForRewayah(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            page: page,
            darkMode: darkMode
        ) else {
            return []
        }
        return ffi.map { line in
            LineTajweedSpansModel(
                lineNumber: line.lineNumber,
                spans: line.spans.map(mapTajweedSpan)
            )
        }
    }

    public func getVerseTajweedSpans(
        verseKey: BayaanCoreModels.VerseKey,
        text: String,
        darkMode: Bool
    ) -> [LineTajweedSpanModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let spans = try? rustEngine.rawEngine.getVerseTajweedSpans(
            verseKey: ffiKey,
            text: text,
            darkMode: darkMode
        ) else {
            return []
        }
        return spans.map(mapTajweedSpan)
    }

    public func getWordTajweedSpans(
        verseKey: BayaanCoreModels.VerseKey,
        wordPosition: UInt16,
        text: String,
        darkMode: Bool
    ) -> [LineTajweedSpanModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let spans = try? rustEngine.rawEngine.getWordTajweedSpans(
            verseKey: ffiKey,
            wordPosition: wordPosition,
            text: text,
            darkMode: darkMode
        ) else {
            return []
        }
        return spans.map(mapTajweedSpan)
    }

    public func getPageSpread(script: BayaanCoreModels.MushafScript, page: UInt16) -> PageSpreadModel {
        guard let ffi = try? rustEngine.getPageSpread(script: script, page: page) else {
            return PageSpreadModel(
                script: script,
                spreadIndex: 0,
                totalSpreads: script.totalPages / 2,
                rightPage: page,
                leftPage: nil,
                activePage: page
            )
        }
        return PageSpreadModel(
            script: script,
            spreadIndex: ffi.spreadIndex,
            totalSpreads: ffi.totalSpreads,
            rightPage: ffi.rightPage,
            leftPage: ffi.leftPage,
            activePage: ffi.activePage,
            facingGap: ffi.facingGap
        )
    }

    public func getVerseByVersePage(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> ReadingPageProjectionModel {
        let numbering: BayaanFFI.NumberingSystem = rustEngine.currentLanguage() == .ar ? .arab : .latn
        guard let ffi = try? rustEngine.rawEngine.getVerseByVersePageForRewayah(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            page: page,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled,
            numbering: numbering
        ) else {
            return ReadingPageProjectionModel(
                pageNumber: page,
                script: script,
                rewayah: rewayah,
                juzNumber: MushafMetadata.juzForPage(page, script: script),
                hizbNumber: MushafMetadata.hizbForPage(page, script: script),
                verses: []
            )
        }
        return mapReadingPageProjection(ffi, script: script, rewayah: rewayah)
    }
}
