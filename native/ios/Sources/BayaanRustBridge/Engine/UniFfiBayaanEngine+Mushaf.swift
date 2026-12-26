import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func loadPage(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        pageNumber: UInt16
    ) throws -> BayaanCoreModels.PageLayout {
        try mapError {
            try engine.loadPage(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                pageNumber: pageNumber
            ).toCoreModel()
        }
    }

    public func hitTestNormalized(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        pageNumber: UInt16,
        normalizedX: Float,
        normalizedY: Float
    ) throws -> BayaanCoreModels.WordHit? {
        try mapError {
            try engine.hitTestNormalized(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                pageNumber: pageNumber,
                normalizedX: normalizedX,
                normalizedY: normalizedY
            )?.toCoreModel()
        }
    }

    public func prefetchPages(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        currentPage: UInt16
    ) throws -> [UInt16] {
        try mapError {
            try engine.prefetchPages(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                currentPage: currentPage
            )
        }
    }

    public func verseArabicText(
        rewayah: BayaanCoreModels.RewayahId,
        verseKey: BayaanCoreModels.VerseKey
    ) throws -> String {
        try mapError {
            try engine.getVerseArabicText(
                rewayah: rewayah.toFfi(),
                verseKey: BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
            )
        }
    }

    @discardableResult
    public func loadMushafFonts(fontsDir: String) throws -> UInt32 {
        try mapError { try engine.loadMushafFonts(fontsDir: fontsDir) }
    }

    public func loadQpcTajweedJson(path: String) throws {
        try mapError { try engine.loadQpcTajweedJson(path: path) }
    }

    public func shapeMushafPage(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId = .hafs,
        page: UInt16,
        widthPx: Float,
        fontSizePx: Float,
        darkMode: Bool,
        tajweedEnabled: Bool,
        cancel: BayaanFFI.FfiCancellationToken? = nil
    ) throws -> BayaanFFI.FfiShapedPage {
        try mapError {
            try engine.shapeMushafPageForRewayah(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                page: page,
                widthPx: widthPx,
                fontSizePx: fontSizePx,
                darkMode: darkMode,
                tajweedEnabled: tajweedEnabled,
                cancel: cancel
            )
        }
    }

    public func getPageDecorations(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId = .hafs,
        page: UInt16,
        numbering: BayaanFFI.NumberingSystem = .arab
    ) throws -> BayaanFFI.FfiPageDecorations {
        try mapError {
            try engine.getPageDecorationsForRewayah(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                page: page,
                numbering: numbering
            )
        }
    }

    public func getPageTajweedSpans(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId = .hafs,
        page: UInt16,
        darkMode: Bool
    ) throws -> [BayaanFFI.FfiLineTajweedSpans] {
        try mapError {
            try engine.getPageTajweedSpansForRewayah(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                page: page,
                darkMode: darkMode
            )
        }
    }

    public func getPageSpread(script: BayaanCoreModels.MushafScript, page: UInt16) throws -> BayaanFFI.FfiPageSpread {
        try mapError { try engine.getPageSpread(script: script.toFfi(), page: page) }
    }

    public func getVerseByVersePage(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId = .hafs,
        page: UInt16,
        darkMode: Bool,
        tajweedEnabled: Bool,
        numbering: BayaanFFI.NumberingSystem = .arab
    ) throws -> BayaanFFI.FfiReadingPageProjection {
        try mapError {
            try engine.getVerseByVersePageForRewayah(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                page: page,
                darkMode: darkMode,
                tajweedEnabled: tajweedEnabled,
                numbering: numbering
            )
        }
    }

    public func getAutoScrollPlan(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId = .hafs,
        page: UInt16,
        wpm: Float
    ) throws -> BayaanFFI.FfiAutoScrollPlan {
        try mapError {
            try engine.getAutoScrollPlanForRewayah(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                page: page,
                wpm: wpm
            )
        }
    }
}
