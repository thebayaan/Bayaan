import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import Foundation

extension LiveRustMushafStudyDataSource {
    // MARK: - M2 QCF 1440 (`qcf_v2`) Off-Main-Thread Layout, Hit-Test & V4 Font Manager

    public func qcfGetPage(pageNumber: UInt16) -> QcfPageModel? {
        guard let ffi = rustEngine.rawEngine.qcfGetPage(pageNumber: pageNumber) else {
            return nil
        }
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

    public func qcfLineCount(pageNumber: UInt16) -> UInt8 {
        rustEngine.rawEngine.qcfLineCount(pageNumber: pageNumber)
    }

    public func patchQcfFontVariant(ttfBytes: Data, variant: QcfFontVariantKind) -> Data {
        guard variant != .v4 else { return ttfBytes }
        return BayaanFFI.patchQcfFontVariant(ttfBytes: ttfBytes, variant: variant.rawValue)
    }

    public func layoutQcfPageByNumber(
        pageNumber: UInt16,
        fontTtfBytes: Data?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Bool
    ) -> [QcfPlacedLineModel] {
        guard let lines = try? rustEngine.rawEngine.layoutQcfPageByNumber(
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

    public func layoutQcfPageFromFontFile(
        pageNumber: UInt16,
        fontPath: String?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Bool
    ) -> [QcfPlacedLineModel] {
        guard let lines = try? rustEngine.rawEngine.layoutQcfPageFromFontFile(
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

    public func hitTestQcfPage(pageNumber: UInt16, x: Float, y: Float) -> QcfWordHitModel? {
        guard let hit = try? rustEngine.rawEngine.hitTestQcfPage(pageNumber: pageNumber, x: x, y: y) else {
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

    public func isQcfPageReady(documentsDir: String, pageNumber: UInt16) -> Bool {
        (try? rustEngine.rawEngine.isQcfPageReady(documentsDir: documentsDir, pageNumber: pageNumber)) ?? false
    }

    public func qcfFontPathForPage(documentsDir: String, pageNumber: UInt16) -> String? {
        try? rustEngine.rawEngine.qcfFontPathForPage(documentsDir: documentsDir, pageNumber: pageNumber)
    }

    public func planQcfPageDownload(documentsDir: String, pageNumber: UInt16) -> DownloadPlanModel? {
        try? rustEngine.downloadPlanQcfFont(page: pageNumber, documentsDir: documentsDir)
    }

    public func qcfCommitStagedFont(documentsDir: String, pageNumber: UInt16) -> String? {
        try? rustEngine.rawEngine.qcfCommitStagedFont(documentsDir: documentsDir, pageNumber: pageNumber)
    }

    public func qcfRecordTypefaceLoaded(
        pageNumber: UInt16,
        variant: QcfFontVariantKind,
        byteSize: UInt64
    ) -> QcfTypefaceInsertResultModel? {
        guard let res = try? rustEngine.rawEngine.qcfRecordTypefaceLoaded(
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

    public func qcfCacheStats(documentsDir: String) -> QcfCacheStatsModel? {
        guard let stats = try? rustEngine.rawEngine.qcfCacheStats(documentsDir: documentsDir) else {
            return nil
        }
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

    public func qcfSweepLegacyFonts(documentsDir: String) -> QcfLegacyCleanupReportModel? {
        guard let report = try? rustEngine.rawEngine.qcfSweepLegacyFonts(documentsDir: documentsDir) else {
            return nil
        }
        return QcfLegacyCleanupReportModel(
            removedLegacyFiles: report.removedLegacyFiles,
            removedStaleParts: report.removedStaleParts,
            freedBytes: report.freedBytes
        )
    }
}
