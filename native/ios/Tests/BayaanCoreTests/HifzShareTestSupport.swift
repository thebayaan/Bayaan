import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import CoreGraphics
import Foundation
import ImageIO
import XCTest

/// Dual-mutex test inference backend verifying non-blocking concurrency between Tilawa and Judge mutexes.
final class DualMutexMockInferenceBackend: RecitationInferenceBackend, @unchecked Sendable {
    private let tilawaLock = NSLock()
    private let judgeLock = NSLock()
    private let metaLock = NSLock()
    private let judgeDelayNs: UInt64
    private let loadJudgeDelayNs: UInt64
    private let tilawaLoadSucceeds: Bool
    private let judgeLoadSucceeds: Bool
    private var tilawaLoaded: Bool
    private var judgeLoaded: Bool
    private var _lastScheduledIdleUnloadSeconds: TimeInterval?
    private var tilawaHandler: (@Sendable (Data, Int) -> (logitsLe: Data, frames: Int)?)?
    private var judgeHandler: (@Sendable (Data, Int) -> (logProbsLe: Data, outputFrames: Int)?)?

    init(
        judgeDelayMs: UInt64 = 150,
        loadJudgeDelayMs: UInt64 = 0,
        initiallyLoaded: Bool = true,
        tilawaLoadSucceeds: Bool = true,
        judgeLoadSucceeds: Bool = true,
        tilawaHandler: (@Sendable (Data, Int) -> (logitsLe: Data, frames: Int)?)? = nil,
        judgeHandler: (@Sendable (Data, Int) -> (logProbsLe: Data, outputFrames: Int)?)? = nil
    ) {
        self.judgeDelayNs = judgeDelayMs * 1_000_000
        self.loadJudgeDelayNs = loadJudgeDelayMs * 1_000_000
        self.tilawaLoadSucceeds = tilawaLoadSucceeds
        self.judgeLoadSucceeds = judgeLoadSucceeds
        self.tilawaLoaded = initiallyLoaded && tilawaLoadSucceeds
        self.judgeLoaded = initiallyLoaded && judgeLoadSucceeds
        self.tilawaHandler = tilawaHandler
        self.judgeHandler = judgeHandler
    }

    var isAvailable: Bool { true }
    var isTilawaLoaded: Bool { tilawaLock.withLock { tilawaLoaded } }
    var isJudgeLoaded: Bool { judgeLock.withLock { judgeLoaded } }
    var lastScheduledIdleUnloadSeconds: TimeInterval? { metaLock.withLock { _lastScheduledIdleUnloadSeconds } }

    func loadTilawa(modelURL: URL, config: OnnxInferenceConfig) -> Bool {
        tilawaLock.withLock {
            tilawaLoaded = tilawaLoadSucceeds
            return tilawaLoadSucceeds
        }
    }

    func resetTilawaStates() {}

    func inferTilawaLe(fbankWindowsLe: Data, windowCount: Int) -> (logitsLe: Data, frames: Int)? {
        tilawaLock.withLock {
            guard tilawaLoaded, windowCount > 0 else { return nil }
            if let handler = tilawaHandler {
                return handler(fbankWindowsLe, windowCount)
            }
            let frames = windowCount * 8
            let bytes = Data(repeating: 0, count: frames * 38 * MemoryLayout<Float>.size)
            return (bytes, frames)
        }
    }

    func loadJudge(modelURL: URL) -> Bool {
        judgeLock.withLock {
            if loadJudgeDelayNs > 0 {
                usleep(useconds_t(loadJudgeDelayNs / 1_000))
            }
            judgeLoaded = judgeLoadSucceeds
            return judgeLoadSucceeds
        }
    }

    func inferJudgeLe(fbankFeaturesLe: Data, frames: Int) -> (logProbsLe: Data, outputFrames: Int)? {
        judgeLock.withLock {
            guard judgeLoaded, frames > 0 else { return nil }
            if judgeDelayNs > 0 {
                usleep(useconds_t(judgeDelayNs / 1_000))
            }
            if let handler = judgeHandler {
                return handler(fbankFeaturesLe, frames)
            }
            let outFrames = max(1, frames / 4)
            let bytes = Data(repeating: 0, count: outFrames * 31 * MemoryLayout<Float>.size)
            return (bytes, outFrames)
        }
    }

    func scheduleIdleUnload(afterSeconds seconds: TimeInterval) {
        metaLock.withLock { _lastScheduledIdleUnloadSeconds = seconds }
    }

    func handleMemoryWarning() {
        tilawaLock.withLock { tilawaLoaded = false }
        judgeLock.withLock { judgeLoaded = false }
    }

    func close() {
        handleMemoryWarning()
    }
}

final class MockAudioCaptureSource: AudioCaptureSource, @unchecked Sendable {
    private let lock = NSLock()
    private var chunkHandler: (@Sendable (Data) -> Void)?
    private var eventHandler: (@Sendable (AudioCaptureEvent) -> Void)?
    private var capturing = false
    private var _startCaptureCallCount = 0
    private var _stopCaptureCallCount = 0
    private var _onStopCapture: (@Sendable () -> Void)?

    var startCaptureCallCount: Int { lock.withLock { _startCaptureCallCount } }
    var stopCaptureCallCount: Int { lock.withLock { _stopCaptureCallCount } }
    var isCapturing: Bool { lock.withLock { capturing } }

    func setOnStopCapture(_ handler: (@Sendable () -> Void)?) {
        lock.withLock { _onStopCapture = handler }
    }

    func hasPermission() -> Bool { true }
    func requestPermission() async -> Bool { true }

    func startCapture(
        onChunkLe: @escaping @Sendable (Data) -> Void,
        onEvent: @escaping @Sendable (AudioCaptureEvent) -> Void
    ) throws {
        lock.withLock {
            self._startCaptureCallCount += 1
            self.chunkHandler = onChunkLe
            self.eventHandler = onEvent
            self.capturing = true
        }
    }

    func stopCapture() {
        let cb: (@Sendable () -> Void)? = lock.withLock {
            self._stopCaptureCallCount += 1
            self.capturing = false
            self.chunkHandler = nil
            self.eventHandler = nil
            return self._onStopCapture
        }
        cb?()
    }

    func pushPcmLe(_ data: Data) {
        let handler = lock.withLock { capturing ? chunkHandler : nil }
        handler?(data)
    }

    func emitEvent(_ event: AudioCaptureEvent) {
        let handler = lock.withLock { eventHandler }
        handler?(event)
    }
}

@MainActor
final class RecordingAudioExecutionBackend: AudioExecutionBackend {
    var executedEffects: [BayaanCoreModels.AudioEffect] = []
    var onExecute: ((BayaanCoreModels.AudioEffect) -> Void)?

    func execute(effect: BayaanCoreModels.AudioEffect) {
        executedEffects.append(effect)
        onExecute?(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {
        _ = handler
    }

    func currentPositionMs() -> UInt64 { 0 }
}

final class TestRecitationLogAdapter: RecitationLogDataSource, @unchecked Sendable {
    private let raw: BayaanFFI.BayaanEngine

    init(engine: UniFfiBayaanEngine) {
        self.raw = engine.rawEngine
    }

    @discardableResult
    func logRecitationTakeV4(_ take: RecitationTakeRecordModel) throws -> Bool {
        let ffiPurpose: BayaanFFI.RecitationPurpose = switch take.purpose {
        case .follow: .follow
        case .identify: .identify
        case .practice: .practice
        }
        let ffi = BayaanFFI.RecitationTakeRecord(
            id: take.id,
            purpose: ffiPurpose,
            startedAtMs: take.startedAtMs,
            endedAtMs: take.endedAtMs,
            hidden: take.hidden,
            stopReason: take.stopReason,
            expectedJson: take.expectedJson,
            ayat: take.ayat.map { BayaanFFI.RecitationTakeAyah(surah: $0.surah, ayah: $0.ayah, confidence: $0.confidence) },
            flags: take.flags.map { BayaanFFI.RecitationTakeFlag(kind: $0.kind, surah: $0.surah, ayah: $0.ayah, word: $0.word, source: $0.source) },
            peeks: take.peeks.map { BayaanFFI.RecitationTakePeek(surah: $0.surah, ayah: $0.ayah, kind: $0.kind, atMs: $0.atMs) },
            stalls: take.stalls.map { BayaanFFI.RecitationTakeStall(surah: $0.surah, ayah: $0.ayah, wordIndex: $0.wordIndex, durationMs: $0.durationMs, atMs: $0.atMs) },
            words: take.words.map { w in
                let res: BayaanFFI.RecitationWordResultKind = switch w.result {
                case .correct: .correct
                case .unclear: .unclear
                case .mistake: .mistake
                case .corrected: .corrected
                case .dismissed: .dismissed
                }
                let kind: BayaanFFI.RecitationMistakeKind? = w.kind.map { k in
                    switch k {
                    case .missed: return .missed
                    case .wrong: return .wrong
                    case .added: return .added
                    }
                }
                return BayaanFFI.RecitationWordResult(
                    takeId: w.takeId,
                    surah: w.surah,
                    ayah: w.ayah,
                    word: w.word,
                    result: res,
                    kind: kind,
                    hidden: w.hidden,
                    atMs: w.atMs,
                    added: w.added
                )
            }
        )
        return try raw.logRecitationTakeV4(take: ffi)
    }

    func listRecitationTakes(limit: UInt32, offset: UInt32) throws -> [RecitationTakeSummaryModel] {
        try raw.listRecitationTakes(limit: limit, offset: offset).map { s in
            let p: RecitationPurposeKind = switch s.purpose {
            case .follow: .follow
            case .identify: .identify
            case .practice: .practice
            }
            return RecitationTakeSummaryModel(
                id: s.id,
                purpose: p,
                startedAtMs: s.startedAtMs,
                endedAtMs: s.endedAtMs,
                hidden: s.hidden,
                ayatCount: s.ayatCount,
                flagCount: s.flagCount,
                peekCount: s.peekCount,
                stallCount: s.stallCount
            )
        }
    }

    func getRecitationTake(takeId: String) throws -> RecitationTakeRecordModel? {
        guard let r = try raw.getRecitationTake(takeId: takeId) else { return nil }
        return Self.mapRecord(r)
    }

    func recitationTakesSince(sinceUnixMs: Int64) throws -> [RecitationTakeRecordModel] {
        try raw.recitationTakesSince(sinceUnixMs: sinceUnixMs).map(Self.mapRecord)
    }

    func getAyahHistory(surah: UInt16, ayah: UInt16, limit: UInt32) throws -> [RecitationAyahHistoryRowModel] {
        try raw.getAyahHistory(surah: surah, ayah: ayah, limit: limit).map { row in
            RecitationAyahHistoryRowModel(
                takeId: row.takeId,
                recitedAtMs: row.recitedAtMs,
                recited: row.recited,
                hidden: row.hidden,
                flags: row.flags,
                peeks: row.peeks,
                stalls: row.stalls
            )
        }
    }

    func listRecitationMistakes(includeCorrected: Bool, limit: UInt32?) throws -> [RecitationWordResultModel] {
        try raw.listRecitationMistakes(includeCorrected: includeCorrected, limit: limit).map(Self.mapWordResult)
    }

    func getWordResults(surah: UInt16, ayah: UInt16) throws -> [RecitationWordResultModel] {
        try raw.getWordResults(surah: surah, ayah: ayah).map(Self.mapWordResult)
    }

    func dismissRecitationWord(takeId: String, surah: UInt16, ayah: UInt16, word: UInt16, added: Bool) throws -> Bool {
        try raw.dismissRecitationWord(takeId: takeId, surah: surah, ayah: ayah, word: word, added: added)
    }

    func dismissRecitationFlag(_ flag: RecitationShownFlagModel) throws {
        try raw.dismissRecitationFlag(
            flag: BayaanFFI.RecitationShownFlag(
                key: flag.key,
                kind: flag.kind,
                surah: flag.surah,
                ayah: flag.ayah,
                word: flag.word,
                totalWords: flag.totalWords
            )
        )
    }

    func listDismissedRecitationFlags() throws -> [String] {
        try raw.listDismissedRecitationFlags()
    }

    func getRecitationAnalyticsSummary(sinceUnixMs: Int64?) throws -> RecitationAnalyticsSummaryModel {
        let s = try raw.getRecitationAnalyticsSummary(sinceUnixMs: sinceUnixMs)
        return RecitationAnalyticsSummaryModel(
            totalTakes: s.totalTakes,
            followTakes: s.followTakes,
            identifyTakes: s.identifyTakes,
            practiceTakes: s.practiceTakes,
            totalDurationMs: s.totalDurationMs,
            totalAyatRecited: s.totalAyatRecited,
            uniqueAyatRecited: s.uniqueAyatRecited,
            totalWordsJudged: s.totalWordsJudged,
            correctWords: s.correctWords,
            mistakeWords: s.mistakeWords,
            correctedWords: s.correctedWords,
            dismissedWords: s.dismissedWords,
            addedWordMistakes: s.addedWordMistakes,
            accuracyPercent: s.accuracyPercent,
            totalPeeks: s.totalPeeks,
            totalStalls: s.totalStalls,
            dismissedFlagsCount: s.dismissedFlagsCount
        )
    }

    func clearRecitationHistory() throws {
        try raw.clearRecitationHistory()
    }

    private static func mapWordResult(_ w: BayaanFFI.RecitationWordResult) -> RecitationWordResultModel {
        let res: RecitationWordResultKindModel = switch w.result {
        case .correct: .correct
        case .unclear: .unclear
        case .mistake: .mistake
        case .corrected: .corrected
        case .dismissed: .dismissed
        }
        let kind: RecitationMarkKind? = w.kind.map { k in
            switch k {
            case .missed: return .missed
            case .wrong: return .wrong
            case .added: return .added
            }
        }
        return RecitationWordResultModel(
            takeId: w.takeId,
            surah: w.surah,
            ayah: w.ayah,
            word: w.word,
            result: res,
            kind: kind,
            hidden: w.hidden,
            atMs: w.atMs,
            added: w.added
        )
    }

    private static func mapRecord(_ r: BayaanFFI.RecitationTakeRecord) -> RecitationTakeRecordModel {
        let p: RecitationPurposeKind = switch r.purpose {
        case .follow: .follow
        case .identify: .identify
        case .practice: .practice
        }
        return RecitationTakeRecordModel(
            id: r.id,
            purpose: p,
            startedAtMs: r.startedAtMs,
            endedAtMs: r.endedAtMs,
            hidden: r.hidden,
            stopReason: r.stopReason,
            expectedJson: r.expectedJson,
            ayat: r.ayat.map { RecitationTakeAyahModel(surah: $0.surah, ayah: $0.ayah, confidence: $0.confidence) },
            flags: r.flags.map { RecitationTakeFlagModel(kind: $0.kind, surah: $0.surah, ayah: $0.ayah, word: $0.word, source: $0.source) },
            peeks: r.peeks.map { RecitationTakePeekModel(surah: $0.surah, ayah: $0.ayah, kind: $0.kind, atMs: $0.atMs) },
            stalls: r.stalls.map { RecitationTakeStallModel(surah: $0.surah, ayah: $0.ayah, wordIndex: $0.wordIndex, durationMs: $0.durationMs, atMs: $0.atMs) },
            words: r.words.map(mapWordResult)
        )
    }
}

struct TestLiveRustShareCardPlanner: ShareCardPlanning {
    func readingThemes() -> [ShareReadingTheme] {
        UniFfiShareCardPlanner.readingThemes().map { t in
            ShareReadingTheme(
                id: t.id,
                name: t.name,
                mode: t.mode == .dark ? .dark : .light,
                backgroundARGB: t.background,
                backgroundSecondaryARGB: t.backgroundSecondary,
                textARGB: t.text,
                textSecondaryARGB: t.textSecondary,
                cardARGB: t.card
            )
        }
    }

    func starburstPathData() -> String {
        UniFfiShareCardPlanner.starburstPathData()
    }

    func wrapWords(advanceWidths: [Float], spaceWidth: Float, maxWidth: Float) -> [ShareLineBreak] {
        UniFfiShareCardPlanner.wrapWords(
            advanceWidths: advanceWidths,
            spaceWidth: spaceWidth,
            maxWidth: maxWidth
        ).map { ShareLineBreak(start: Int($0.start), end: Int($0.end), width: $0.width) }
    }

    func planCard(_ request: ShareCardRequest) -> ShareCardPlan {
        let verse = FfiShareTextMeasure(wordWidths: request.verse.wordWidths, spaceWidth: request.verse.spaceWidth)
        let trans = request.translations.map { FfiShareTextMeasure(wordWidths: $0.wordWidths, spaceWidth: $0.spaceWidth) }
        let surah = UInt32(request.surahNumber)
        let ayahStart = UInt32(request.ayahStart)
        let ayahEnd = UInt32(request.ayahEnd)
        let ffiAspect: FfiShareCardAspect = switch request.aspect {
        case .square1x1: .square1x1
        case .story9x16: .story9x16
        case .landscape16x9: .landscape16x9
        }
        let ffiTheme: FfiShareCardTheme = switch request.theme {
        case let .classic(mode): .classic(mode: mode == .dark ? .dark : .light)
        case let .reading(themeId): .reading(themeId: themeId)
        case let .customGradient(fromARGB, toARGB, angleDeg):
            .customGradient(from: fromARGB, to: toARGB, angleDeg: angleDeg)
        }
        let ffiReq = FfiShareCardRequest(
            aspect: ffiAspect,
            theme: ffiTheme,
            surahNumber: surah,
            surahName: request.surahName,
            ayahStart: ayahStart,
            ayahEnd: ayahEnd,
            verse: verse,
            translations: trans,
            basmallahWidth: request.basmallahWidth,
            surahNameWidth: request.surahNameWidth,
            showWatermark: request.showWatermark,
            watermarkTextWidth: request.watermarkTextWidth
        )
        let plan = UniFfiShareCardPlanner.planCard(ffiReq)
        let bg: ShareCardBackground = switch plan.background {
        case let .solid(color): .solid(argb: color)
        case let .linear(from, to, angleDeg): .linear(fromARGB: from, toARGB: to, angleDeg: angleDeg)
        }
        let pal = ShareCardPalette(
            mode: plan.palette.mode == .dark ? .dark : .light,
            textARGB: plan.palette.text,
            secondaryARGB: plan.palette.secondary,
            dividerARGB: plan.palette.divider
        )

        return ShareCardPlan(
            width: Int(plan.width),
            height: Int(plan.height),
            padding: plan.padding,
            contentRect: ShareRect(x: plan.contentRect.x, y: plan.contentRect.y, width: plan.contentRect.width, height: plan.contentRect.height),
            background: bg,
            palette: pal,
            citation: plan.citation,
            header: ShareHeaderPlan(
                citationFontSize: plan.header.citationFontSize,
                citationRect: ShareRect(x: plan.header.citationRect.x, y: plan.header.citationRect.y, width: plan.header.citationRect.width, height: plan.header.citationRect.height),
                ruleRect: ShareRect(x: plan.header.ruleRect.x, y: plan.header.ruleRect.y, width: plan.header.ruleRect.width, height: plan.header.ruleRect.height)
            ),
            basmallah: plan.basmallah.map { b in
                ShareBasmallahPlan(fontSize: b.fontSize, rect: ShareRect(x: b.rect.x, y: b.rect.y, width: b.rect.width, height: b.rect.height))
            },
            verse: ShareTextBlockPlan(
                fontSize: plan.verse.fontSize,
                lineHeight: plan.verse.lineHeight,
                rect: ShareRect(x: plan.verse.rect.x, y: plan.verse.rect.y, width: plan.verse.rect.width, height: plan.verse.rect.height),
                lines: plan.verse.lines.map { ShareLineBreak(start: Int($0.start), end: Int($0.end), width: $0.width) }
            ),
            translations: plan.translations.map { block in
                ShareTextBlockPlan(
                    fontSize: block.fontSize,
                    lineHeight: block.lineHeight,
                    rect: ShareRect(x: block.rect.x, y: block.rect.y, width: block.rect.width, height: block.rect.height),
                    lines: block.lines.map { ShareLineBreak(start: Int($0.start), end: Int($0.end), width: $0.width) }
                )
            },
            watermark: plan.watermark.map { wm in
                ShareWatermarkPlan(
                    icon: ShareStarburstPlacement(x: wm.icon.x, y: wm.icon.y, scale: wm.icon.scale, width: wm.icon.width, height: wm.icon.height),
                    textFontSize: wm.textFontSize,
                    textRect: ShareRect(x: wm.textRect.x, y: wm.textRect.y, width: wm.textRect.width, height: wm.textRect.height)
                )
            },
            backdrop: ShareStarburstPlacement(x: plan.backdrop.x, y: plan.backdrop.y, scale: plan.backdrop.scale, width: plan.backdrop.width, height: plan.backdrop.height),
            backdropAlpha: plan.backdropAlpha,
            overflow: plan.overflow
        )
    }
}

final class MockArtifactDownloader: ArtifactDownloading, @unchecked Sendable {
    let payloadByURL: [URL: Data]
    init(payloadByURL: [URL: Data]) { self.payloadByURL = payloadByURL }

    func download(
        from remoteURL: URL,
        to destinationPartURL: URL,
        expectedBytes: Int64,
        onProgress: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws {
        guard let data = payloadByURL[remoteURL] else {
            throw TilawaDownloadError.httpStatus(404)
        }
        try FileManager.default.createDirectory(at: destinationPartURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destinationPartURL, options: .atomic)
        onProgress(Int64(data.count), Int64(data.count))
    }
}

extension XCTestCase {
    var iosRootURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // BayaanCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // ios
    }

    var sampleCrossSurahRefJson: String {
        #"""
        {
          "version": "ref-v3",
          "inventory": {"id": "tilawa-atomic-v3", "size": 38, "compact_tokens": "|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~"},
          "ayahs": [
            {"s": 1, "a": 1, "w": ["بِسْمِ","ٱللَّهِ","ٱلرَّحْمَـٰنِ","ٱلرَّحِيمِ"], "p": "بiسمi|لAهi|رaحمAنi|رaحIم", "o": [0, 6, 11, 19]},
            {"s": 1, "a": 2, "w": ["ٱلْحَمْدُ","لِلَّهِ","رَبِّ","ٱلْعَـٰلَمِينَ"], "p": "ءaلحaمدu|لiلAهi|رaبi|عAلaمIن", "o": [0, 8, 14, 19]},
            {"s": 1, "a": 7, "w": ["صِرَٰطَ","ٱلَّذِينَ","أَنْعَمْتَ","عَلَيْهِمْ"], "p": "صiرAطa|لaذIنa|ءaنعaمتa|عaلaيهiم", "o": [0, 6, 13, 21]},
            {"s": 2, "a": 1, "w": ["الٓمٓ"], "p": "ءaلiف|لAم|مIم", "o": [0]},
            {"s": 55, "a": 13, "w": ["فَبِأَىِّ","ءَالَاءِ","رَبِّكُمَا","تُكَذِّبَانِ"], "p": "فaبiءaيi|ءAلAءi|رaبiكuمA|تuكaذiبAن", "o": [0, 8, 15, 24]},
            {"s": 55, "a": 16, "w": ["فَبِأَىِّ","ءَالَاءِ","رَبِّكُمَا","تُكَذِّبَانِ"], "p": "فaبiءaيi|ءAلAءi|رaبiكuمA|تuكaذiبAن", "o": [0, 8, 15, 24]}
          ]
        }
        """#
    }

    func packInt16Le(_ samples: [Int16]) -> Data {
        var data = Data(capacity: samples.count * 2)
        for s in samples {
            var le = s.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        return data
    }

    func packFloat32Le(_ values: [Float]) -> Data {
        var data = Data(capacity: values.count * 4)
        for v in values {
            var le = v.bitPattern.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        return data
    }

    func ambientSilenceLe(ms: Int) -> Data {
        let count = (16_000 * ms) / 1_000
        return Data(repeating: 0, count: count * 2)
    }

    func speechPcmLe(ms: Int) -> Data {
        let count = (16_000 * ms) / 1_000
        var samples: [Int16] = []
        samples.reserveCapacity(count)
        for i in 0..<count {
            let t = Double(i) / 16_000.0
            let wave = 0.25 * sin(2.0 * Double.pi * 240.0 * t)
                + 0.10 * sin(2.0 * Double.pi * 720.0 * t)
            samples.append(Int16(wave * 32_767.0))
        }
        return packInt16Le(samples)
    }

    /// Generates synthetic Tilawa 38-vocab CTC log-probs for compact Tilawa phoneme string.
    /// Per `bayaan-hifz/src/tokens.rs`: blank = 0, compact token `i` = `i + 1`.
    func syntheticTilawaLogitsLe(compactPhonemes: String) -> (Data, UInt32) {
        let inventory = Array("|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~")
        var ids: [Int] = []
        for ch in compactPhonemes {
            if let idx = inventory.firstIndex(of: ch) {
                ids.append(idx + 1)
            }
        }
        let vocab = 38
        var seq: [Int] = [0, 0]
        for id in ids {
            seq.append(id)
            seq.append(id)
            seq.append(0)
        }
        seq.append(contentsOf: [0, 0])
        var floats: [Float] = []
        floats.reserveCapacity(seq.count * vocab)
        for tok in seq {
            var row = [Float](repeating: -12.0, count: vocab)
            row[tok] = -0.02
            floats.append(contentsOf: row)
        }
        return (packFloat32Le(floats), UInt32(seq.count))
    }

    /// Generates synthetic `quran-asr-small` 31-vocab judge log-probs speaking the given Arabic letters.
    /// Space (`" "`) encodes `JUDGE_WORD` = 30.
    func syntheticJudgeLogProbsLe(letters: String) -> (Data, UInt32) {
        let alphabet = Array("ءابتثجحخدذرزسشصضطظعغفقكلمنهوي")
        var tokens: [Int] = []
        for ch in letters {
            if ch == " " {
                tokens.append(30)
            } else if let pos = alphabet.firstIndex(of: ch) {
                tokens.append(pos + 1)
            }
        }
        let vocab = 31
        var frameTokens: [Int] = [0, 0, 0]
        for tok in tokens {
            frameTokens.append(tok)
            frameTokens.append(tok)
            frameTokens.append(0)
        }
        frameTokens.append(contentsOf: [0, 0, 0])

        var floats: [Float] = []
        floats.reserveCapacity(frameTokens.count * vocab)
        for said in frameTokens {
            for v in 0..<vocab {
                floats.append(v == said ? -0.01 : -12.0)
            }
        }
        return (packFloat32Le(floats), UInt32(frameTokens.count))
    }

    @MainActor
    func makeInstalledV1BundleModelManager(includeJudge: Bool = true) throws -> (TilawaModelManager, URL) {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("bayaan-v1-bundle-\(UUID().uuidString)", isDirectory: true)
        let recDir = tempRoot.appendingPathComponent("recitation", isDirectory: true)
        let v1Dir = recDir.appendingPathComponent("v1", isDirectory: true)
        try fm.createDirectory(at: v1Dir, withIntermediateDirectories: true)

        let artifacts: [HifzModelArtifact] = includeJudge ? HifzModelArtifact.v1BundleArtifacts : HifzModelArtifact.coreArtifacts
        for art in artifacts {
            let url = recDir.appendingPathComponent(art.pathInsideRecitationDir)
            fm.createFile(atPath: url.path, contents: nil)
            let fh = try FileHandle(forWritingTo: url)
            try fh.truncate(atOffset: UInt64(art.expectedBytes))
            try fh.close()
        }

        let dataRoot = iosRootURL.appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let manager = TilawaModelManager(
            documentsDirectory: tempRoot,
            modelsDirectory: recDir,
            bundledAssetsRoot: dataRoot
        )
        return (manager, tempRoot)
    }
}
