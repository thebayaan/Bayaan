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
    let rust: UniFfiBayaanEngine
    private let tajweedRulesById: [UInt8: BayaanCoreModels.TajweedRuleMeta]
    let stubGharibSources: [WordStudySourceModel]?
    let stubRasmSources: [WordStudySourceModel]?
    let stubPageLayouts: [UInt16: BayaanCoreModels.PageLayout]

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

    func mapShapedPage(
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
}

@MainActor
final class NoOpAudioBackend: AudioExecutionBackend {
    var effects: [BayaanCoreModels.AudioEffect] = []
    func execute(effect: BayaanCoreModels.AudioEffect) { effects.append(effect) }
    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}

@MainActor
final class CapturingShareCardPresenter: ShareCardPresenter, @unchecked Sendable {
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

func isRunningOnMainThread() -> Bool {
    Thread.isMainThread
}

func locateRepoAssetsDir() -> URL? {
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
func locateStagedIosBayaanDataDir() -> URL? {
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

/// Adds two reciters with verse timings. The bundled catalogue marks none (the live one does), and the
/// reader lists timed recordings only.
@MainActor
func addTimedReciters(to engine: UniFfiBayaanEngine) throws {
    let reciters = ["one", "two"].map { name in
        #"{"id":"timed-\#(name)","name":"Timed \#(name)","slug":"timed-\#(name)","rewayat":[{"id":"rw-timed-\#(name)","#
            + #""name":"Hafs A'n Assem","style":"murattal","server":"https://example.com/\#(name)","#
            + #""surah_total":114,"has_timestamps":true}]}"#
    }
    _ = try engine.loadRecitersJson("[\(reciters.joined(separator: ","))]")
}

/// Builds a minimal valid TrueType sfnt font with `head`, `hhea`, `maxp`, `cmap`, `hmtx`, `COLR`, `CPAL`
/// (matching Rust `bayaan-ffi` `m2_mushaf_study_ffi_tests.rs` for QCF V4 atomic commit & COLR/CPAL patching).
func buildMinimalValidQcfTtf() -> Data {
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
