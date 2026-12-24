import BayaanCoreModels
import CoreGraphics
import CoreText
import Foundation

/// Off-main-thread QCF layout & CoreText glyph builder (`bayaan-mushaf::layout_qcf_page_from_font_file`).
public enum QCFPreparedLayoutBuilder {
    public static let qcfLineWidthRatio: CGFloat = 16200.0 / 17000.0

    public static func cacheKey(
        pageNumber: UInt16,
        variant: QcfFontVariantKind,
        needsMono: Bool,
        viewportSize: CGSize,
        padTop: CGFloat,
        padBottom: CGFloat,
        padH: CGFloat,
        marginLeft: CGFloat,
        centerOpeningPages: Bool
    ) -> String {
        let w = Int(viewportSize.width.rounded())
        let h = Int(viewportSize.height.rounded())
        let pt = Int(padTop.rounded())
        let pb = Int(padBottom.rounded())
        let ph = Int(padH.rounded())
        let ml = Int(marginLeft.rounded())
        return "p\(pageNumber)|\(variant.rawValue)|m\(needsMono ? 1 : 0)|\(w)x\(h)|\(pt),\(pb),\(ph),\(ml)|c\(centerOpeningPages ? 1 : 0)"
    }

    /// Executes 100% OFF the main thread: ensures QCF V4 font(s), runs Rust single-parse `ttf-parser`
    /// layout, and pre-resolves every `CTFont`, `CGGlyph`, and RTL `CGPoint` so `draw(_:)` is pure GPU/CG blitting.
    public static func prepareOffMain(
        pageNumber: UInt16,
        variant: QcfFontVariantKind,
        needsMonoOverride: Bool,
        viewportSize: CGSize,
        padTop: CGFloat,
        padBottom: CGFloat,
        padH: CGFloat,
        marginLeft: CGFloat,
        centerOpeningPages: Bool,
        dataSource: (any MushafStudyDataSource)?,
        downloadExecutor: BayaanDownloadExecutor?
    ) async throws -> QCFPreparedPageSnapshot {
        let key = cacheKey(
            pageNumber: pageNumber,
            variant: variant,
            needsMono: needsMonoOverride,
            viewportSize: viewportSize,
            padTop: padTop,
            padBottom: padBottom,
            padH: padH,
            marginLeft: marginLeft,
            centerOpeningPages: centerOpeningPages
        )
        if let cached = QCFPreparedLayoutCache.shared.get(key) {
            return cached
        }

        // 1. Ensure primary typeface (downloads `Documents/qcf-fonts/p{page}-v4.ttf` via M1 executor if needed).
        let primaryHandle = try await QCFV4FontCache.shared.ensureTypeface(
            page: pageNumber,
            variant: variant,
            dataSource: dataSource,
            downloadExecutor: downloadExecutor
        )

        // 2. Optionally load `v4-mono` alongside `v4`/`v4-dark` when Allah/Rabb or mistake color overrides exist.
        var monoHandle: QCFTypefaceHandle? = nil
        if needsMonoOverride && variant != .v4Mono {
            monoHandle = try? await QCFV4FontCache.shared.ensureTypeface(
                page: pageNumber,
                variant: .v4Mono,
                dataSource: dataSource,
                downloadExecutor: downloadExecutor
            )
        }

        // 3. Kick off neighbor prefetch `[+1, -1, +2, -2, +3, -3]` at `.utility` priority.
        QCFV4FontCache.shared.prefetchNeighbors(
            around: pageNumber,
            variant: variant,
            dataSource: dataSource,
            downloadExecutor: downloadExecutor
        )

        // 4. Perform Rust layout + CoreText glyph resolution strictly on a detached worker thread.
        let snapshot: QCFPreparedPageSnapshot = try await Task.detached(priority: .userInitiated) {
            guard let pageData = dataSource?.qcfGetPage(pageNumber: pageNumber) else {
                throw QCFV4FontError.downloadFailed("QCF page \(pageNumber) metadata unavailable")
            }

            let contentWidth = max(1, viewportSize.width - padH * 2)
            let contentHeight = max(1, viewportSize.height - padTop - padBottom)
            let contentMarginLeft = padH + marginLeft
            let baseLineHeight = contentHeight / 15.0
            let lineWidth = contentWidth * qcfLineWidthRatio
            let lineLeft = contentMarginLeft + (contentWidth - lineWidth) * 0.5

            // Single-parse Rust `ttf-parser` hmtx layout (zero CoreText font measurement round-trips!)
            var placedLines = dataSource?.layoutQcfPageFromFontFile(
                pageNumber: pageNumber,
                fontPath: primaryHandle.localFilePath,
                contentWidth: Float(contentWidth),
                contentHeight: Float(contentHeight),
                contentMarginLeft: Float(contentMarginLeft),
                paddingTop: Float(padTop),
                baseLineHeight: Float(baseLineHeight),
                centerOpeningPages: centerOpeningPages
            ) ?? []

            if placedLines.isEmpty {
                let rawBytes = try? Data(contentsOf: URL(fileURLWithPath: primaryHandle.localFilePath))
                placedLines = dataSource?.layoutQcfPageByNumber(
                    pageNumber: pageNumber,
                    fontTtfBytes: rawBytes,
                    contentWidth: Float(contentWidth),
                    contentHeight: Float(contentHeight),
                    contentMarginLeft: Float(contentMarginLeft),
                    paddingTop: Float(padTop),
                    baseLineHeight: Float(baseLineHeight),
                    centerOpeningPages: centerOpeningPages
                ) ?? []
            }

            let refCTFont = CTFontCreateWithGraphicsFont(primaryHandle.cgFont, 1000.0, nil, nil)
            var preparedLines: [QCFPreparedLine] = []
            preparedLines.reserveCapacity(placedLines.count)

            for placed in placedLines {
                let idx = Int(placed.lineIndex)
                guard idx >= 0, idx < pageData.lines.count else { continue }
                let line = pageData.lines[idx]
                let yTop = CGFloat(placed.yTop)
                let height = CGFloat(placed.height)
                let baseline = CGFloat(placed.baseline)
                let fontSize = CGFloat(max(8, placed.fontSize))

                if placed.lineType == .surahName || placed.lineType == .basmallah {
                    let surahNum = placed.surahNumber ?? line.surahNumber
                    let banner: QCFPreparedSurahBanner? = placed.lineType == .surahName
                        ? Self.prepareSurahBannerOffMain(
                            surahNumber: surahNum ?? 1,
                            lineWidth: lineWidth,
                            lineHeight: height,
                            yInContent: yTop - padTop
                        )
                        : nil
                    preparedLines.append(
                        QCFPreparedLine(
                            lineIndex: idx,
                            lineNumber: placed.lineNumber,
                            lineType: placed.lineType,
                            surahNumber: surahNum,
                            yTop: yTop,
                            height: height,
                            baseline: baseline,
                            fontSize: fontSize,
                            primaryDrawFont: nil,
                            monoDrawFont: nil,
                            preparedBanner: banner,
                            words: []
                        )
                    )
                    continue
                }

                let primaryDrawFont = CTFontCreateWithGraphicsFont(primaryHandle.cgFont, fontSize, nil, nil)
                let monoDrawFont = monoHandle.map { CTFontCreateWithGraphicsFont($0.cgFont, fontSize, nil, nil) }

                var preparedWords: [QCFPreparedWord] = []
                preparedWords.reserveCapacity(line.words.count)

                for (wIdx, word) in line.words.enumerated() {
                    guard wIdx < placed.wordXs.count, wIdx < placed.wordWidths.count else { continue }
                    let wLeft = CGFloat(placed.wordXs[wIdx])
                    let wWidth = CGFloat(placed.wordWidths[wIdx])

                    let utf16 = Array(word.glyph.utf16)
                    guard !utf16.isEmpty else { continue }

                    var gids = [CGGlyph](repeating: 0, count: utf16.count)
                    CTFontGetGlyphsForCharacters(refCTFont, utf16, &gids, utf16.count)
                    var advs = [CGSize](repeating: .zero, count: utf16.count)
                    CTFontGetAdvancesForGlyphs(refCTFont, .horizontal, gids, &advs, utf16.count)

                    // Build RTL visual glyph order starting at `wLeft` (exact `QCFPageLayout.ts` parity).
                    var orderedGlyphs: [CGGlyph] = []
                    var orderedPositions: [CGPoint] = []
                    orderedGlyphs.reserveCapacity(gids.count)
                    orderedPositions.reserveCapacity(gids.count)
                    var gx = wLeft
                    for k in stride(from: gids.count - 1, through: 0, by: -1) {
                        orderedGlyphs.append(gids[k])
                        orderedPositions.append(CGPoint(x: gx, y: 0))
                        gx += (advs[k].width / 1000.0) * fontSize
                    }

                    preparedWords.append(
                        QCFPreparedWord(
                            word: word,
                            x: wLeft,
                            width: wWidth,
                            glyphs: orderedGlyphs,
                            positions: orderedPositions
                        )
                    )
                }

                preparedLines.append(
                    QCFPreparedLine(
                        lineIndex: idx,
                        lineNumber: placed.lineNumber,
                        lineType: placed.lineType,
                        surahNumber: placed.surahNumber ?? line.surahNumber,
                        yTop: yTop,
                        height: height,
                        baseline: baseline,
                        fontSize: fontSize,
                        primaryDrawFont: primaryDrawFont,
                        monoDrawFont: monoDrawFont,
                        preparedBanner: nil,
                        words: preparedWords
                    )
                )
            }

            let snap = QCFPreparedPageSnapshot(
                cacheKey: key,
                pageNumber: pageNumber,
                variant: variant,
                hasMonoOverrideFont: monoHandle != nil,
                contentWidth: contentWidth,
                contentHeight: contentHeight,
                lineLeft: lineLeft,
                lineWidth: lineWidth,
                lines: preparedLines
            )
            QCFPreparedLayoutCache.shared.put(snap)
            return snap
        }.value

        return snapshot
    }

    private static func prepareSurahBannerOffMain(
        surahNumber: UInt16,
        lineWidth: CGFloat,
        lineHeight: CGFloat,
        yInContent: CGFloat
    ) -> QCFPreparedSurahBanner {
        let topInset = MushafPageGeometry.surahHeaderTopInset(yInContent: yInContent, lineHeight: lineHeight)
        let resolver = BayaanAssetResolver.shared
        var scaledDivider = lineHeight
        var dividerFont: CTFont?
        var dividerGlyph: CGGlyph = 0
        var dividerOffset = CGPoint.zero

        if let probe = resolver.ctFont(filename: "quran-common.ttf", size: 100) {
            var ch = BayaanSurahHeaderGlyphs.dividerChar
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(probe, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(probe, .horizontal, &gid, &adv, 1)
                if adv.width > 0 {
                    scaledDivider = 100.0 * (lineWidth / adv.width)
                }
                if let f = resolver.ctFont(filename: "quran-common.ttf", size: scaledDivider) {
                    var scaledAdvance = CGSize.zero
                    CTFontGetAdvancesForGlyphs(f, .horizontal, &gid, &scaledAdvance, 1)
                    let baseline = MushafPageGeometry.surahHeaderBaseline(
                        topInset: topInset,
                        lineHeight: lineHeight,
                        ascent: CTFontGetAscent(f),
                        descent: CTFontGetDescent(f)
                    )
                    dividerFont = f
                    dividerGlyph = gid
                    // From the centre of the inset slot, y up.
                    dividerOffset = CGPoint(x: -scaledAdvance.width * 0.5, y: (topInset + lineHeight) * 0.5 - baseline)
                }
            }
        }

        var nameFont: CTFont?
        var nameGlyph: CGGlyph = 0
        var nameOffset = CGPoint.zero
        if let scalar = BayaanSurahHeaderGlyphs.qcfScalar(for: max(1, min(114, surahNumber))),
           let qcf = resolver.ctFont(filename: "surah-name-qcf.ttf", size: scaledDivider * 0.40) {
            var ch = UniChar(scalar.value)
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(qcf, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(qcf, .horizontal, &gid, &adv, 1)
                let qAsc = CTFontGetAscent(qcf)
                let qDesc = CTFontGetDescent(qcf)
                nameFont = qcf
                nameGlyph = gid
                nameOffset = CGPoint(x: -adv.width * 0.5, y: -(qAsc - qDesc) * 0.5)
            }
        }

        return QCFPreparedSurahBanner(
            topInset: topInset,
            dividerFont: dividerFont,
            dividerGlyph: dividerGlyph,
            dividerOffset: dividerOffset,
            nameFont: nameFont,
            nameGlyph: nameGlyph,
            nameOffset: nameOffset
        )
    }
}
