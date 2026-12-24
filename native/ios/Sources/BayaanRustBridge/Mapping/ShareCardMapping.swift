import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiStudioCardColors {
    func toCoreModel() -> BayaanCoreModels.StudioCardColorsModel {
        BayaanCoreModels.StudioCardColorsModel(
            mode: mode == .dark ? .dark : .light,
            isDarkMode: isDarkMode,
            background: background,
            text: text,
            secondary: secondary,
            divider: divider,
            backgroundHex: backgroundHex,
            textHex: textHex,
            secondaryHex: secondaryHex,
            dividerHex: dividerHex
        )
    }
}

extension BayaanCoreModels.StudioShareCardRequestModel {
    func toFfi() -> BayaanFFI.FfiStudioShareCardRequest {
        BayaanFFI.FfiStudioShareCardRequest(
            verses: verses.map {
                BayaanFFI.FfiStudioVerseEntry(
                    surahNumber: $0.surahNumber,
                    verseKey: $0.verseKey,
                    text: $0.text,
                    basmallahText: $0.basmallahText
                )
            },
            canvasWidth: canvasWidth,
            isDarkMode: isDarkMode,
            showWatermark: showWatermark,
            showBasmallah: showBasmallah,
            rewayahSlug: rewayahSlug,
            rewayahShortLabel: rewayahShortLabel,
            watermarkText: watermarkText,
            metrics: BayaanFFI.FfiStudioHostMetrics(
                dividerGlyphWidthAt100: metrics.dividerGlyphWidthAt100,
                dividerHeight: metrics.dividerHeight,
                nameHeight: metrics.nameHeight,
                sectionBasmallahHeights: metrics.sectionBasmallahHeights,
                sectionVerseHeights: metrics.sectionVerseHeights,
                sectionVerseMeasures: metrics.sectionVerseMeasures.map {
                    BayaanFFI.FfiShareTextMeasure(
                        wordWidths: $0.wordWidths,
                        spaceWidth: $0.spaceWidth
                    )
                },
                rewayahLabelHeight: metrics.rewayahLabelHeight,
                watermarkTextWidth: metrics.watermarkTextWidth,
                watermarkTextHeight: metrics.watermarkTextHeight
            )
        )
    }
}

extension BayaanFFI.FfiStudioShareCardPlan {
    func toCoreModel() -> BayaanCoreModels.StudioShareCardPlanModel {
        BayaanCoreModels.StudioShareCardPlanModel(
            width: width,
            totalHeight: totalHeight,
            padding: padding,
            contentWidth: contentWidth,
            scale: scale,
            isDarkMode: isDarkMode,
            colors: colors.toCoreModel(),
            sections: sections.map { s in
                BayaanCoreModels.StudioSurahSectionPlanModel(
                    surahNumber: s.surahNumber,
                    verseKeys: s.verseKeys,
                    dividerChar: s.dividerChar,
                    dividerFontSize: s.dividerFontSize,
                    dividerRect: s.dividerRect.toMushafRect(),
                    qcfSurahChar: s.qcfSurahChar,
                    nameFontSize: s.nameFontSize,
                    nameRect: s.nameRect.toMushafRect(),
                    nameRecolorSrcIn: s.nameRecolorSrcIn,
                    basmallah: s.basmallah.map {
                        BayaanCoreModels.StudioBasmallahPlanModel(
                            text: $0.text,
                            fontSize: $0.fontSize,
                            opentypeBasmFeature: $0.opentypeBasmFeature,
                            rect: $0.rect.toMushafRect()
                        )
                    },
                    verseText: s.verseText,
                    verseRuns: s.verseRuns.map {
                        BayaanCoreModels.StudioVerseTextRunModel(
                            text: $0.text,
                            letterSpacing: $0.letterSpacing,
                            isAyahSpace: $0.isAyahSpace
                        )
                    },
                    verseFontSize: s.verseFontSize,
                    verseLineHeight: s.verseLineHeight,
                    verseRect: s.verseRect.toMushafRect(),
                    verseLines: s.verseLines.map {
                        BayaanCoreModels.StudioLineBreakModel(
                            start: $0.start,
                            end: $0.end,
                            width: $0.width
                        )
                    }
                )
            },
            rewayahLabel: rewayahLabel.map {
                BayaanCoreModels.StudioRewayahLabelPlanModel(
                    text: $0.text,
                    fontSize: $0.fontSize,
                    rect: $0.rect.toMushafRect()
                )
            },
            watermark: watermark.map {
                BayaanCoreModels.StudioWatermarkPlanModel(
                    icon: BayaanCoreModels.StudioStarburstPlacementModel(
                        x: $0.icon.x,
                        y: $0.icon.y,
                        scale: $0.icon.scale,
                        width: $0.icon.width,
                        height: $0.icon.height
                    ),
                    text: $0.text,
                    textFontSize: $0.textFontSize,
                    textRect: $0.textRect.toMushafRect(),
                    blockHeight: $0.blockHeight,
                    gap: $0.gap
                )
            }
        )
    }
}

extension BayaanFFI.FfiShareUrlContentType {
    func toCoreModel() -> BayaanCoreModels.ShareUrlContentTypeKind {
        switch self {
        case .verse: return .verse
        case .surah: return .surah
        case .mushaf: return .mushaf
        case .reciter: return .reciter
        case .adhkar: return .adhkar
        }
    }
}
