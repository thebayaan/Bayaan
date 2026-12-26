import BayaanCoreModels
import BayaanFFI
import Foundation

/// Live Swift 6 wrapper around Rust's streaming `FfiHifzEngine` (including packed LE `Data` hot paths).
public final class UniFfiHifzEngine: @unchecked Sendable {
    private let inner: BayaanFFI.FfiHifzEngine

    public init(refJsonPath: String) throws {
        do {
            self.inner = try BayaanFFI.FfiHifzEngine.newFromRefJson(path: refJsonPath)
        } catch let error as BayaanFFI.BayaanError {
            throw error.toCoreError()
        }
    }

    public init(refBytes: Data) throws {
        do {
            self.inner = try BayaanFFI.FfiHifzEngine.newFromRefBytes(bytes: refBytes)
        } catch let error as BayaanFFI.BayaanError {
            throw error.toCoreError()
        }
    }

    public func referenceResidentBytes() -> UInt64 {
        inner.referenceResidentBytes()
    }

    @discardableResult
    public func startSession(
        surah: UInt16,
        startAyah: UInt16,
        endAyah: UInt16,
        mode: BayaanFFI.FfiHifzMode = .hideAll
    ) throws -> [BayaanFFI.FfiHifzWordState] {
        try inner.startSession(surah: surah, startAyah: startAyah, endAyah: endAyah, mode: mode)
    }

    @discardableResult
    public func startSessionRange(
        fromSurah: UInt16,
        fromAyah: UInt16,
        toSurah: UInt16,
        toAyah: UInt16,
        config: BayaanFFI.FfiHifzPipelineConfig
    ) throws -> [BayaanFFI.FfiHifzWordState] {
        try inner.startSessionRange(
            fromSurah: fromSurah,
            fromAyah: fromAyah,
            toSurah: toSurah,
            toAyah: toAyah,
            config: config
        )
    }

    public func feedPcmChunk(_ pcmI16: [Int16]) throws -> BayaanFFI.FfiHifzPcmStep {
        try inner.feedPcmChunk(pcmI16: pcmI16)
    }

    public func feedPcmChunkLe(_ pcmI16Le: Data) throws -> BayaanFFI.FfiHifzPcmStepLe {
        try inner.feedPcmChunkLe(pcmI16Le: pcmI16Le)
    }

    public func drainTailWindows() throws -> BayaanFFI.FfiHifzTailWindows {
        try inner.drainTailWindows()
    }

    public func feedCtcLogits(_ logits: [Float], frames: UInt32, vocab: UInt32 = 38) throws -> BayaanFFI.FfiHifzStepDiff {
        try inner.feedCtcLogits(logits: logits, frames: frames, vocab: vocab)
    }

    public func feedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32 = 38) throws -> BayaanFFI.FfiHifzStepDiffLe {
        try inner.feedCtcLogitsLe(logitsF32Le: logitsF32Le, frames: frames, vocab: vocab)
    }

    @discardableResult
    public func feedRecognizedText(_ arabicText: String) throws -> BayaanFFI.FfiHifzStepDiff {
        try inner.feedRecognizedText(arabicText: arabicText)
    }

    public func submitJudgeLogits(wordIndex: UInt32, logProbs: [Float], frames: UInt32) throws -> BayaanFFI.FfiHifzStepDiff {
        try inner.submitJudgeLogits(wordIndex: wordIndex, logProbs: logProbs, frames: frames)
    }

    public func submitJudgeLogitsLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32) throws -> BayaanFFI.FfiHifzStepDiffLe {
        try inner.submitJudgeLogitsLe(wordIndex: wordIndex, logProbsF32Le: logProbsF32Le, frames: frames)
    }

    public func judgeFailOpen(wordIndex: UInt32) throws -> BayaanFFI.FfiHifzStepDiff {
        try inner.judgeFailOpen(wordIndex: wordIndex)
    }

    public func judgeFailOpenLe(wordIndex: UInt32) throws -> BayaanFFI.FfiHifzStepDiffLe {
        try inner.judgeFailOpenLe(wordIndex: wordIndex)
    }

    public func setHideText(_ hidden: Bool) throws -> [BayaanFFI.FfiHifzWordState] {
        try inner.setHideText(hidden: hidden)
    }

    public func setMode(_ mode: BayaanFFI.FfiHifzMode) throws -> [BayaanFFI.FfiHifzWordState] {
        try inner.setMode(mode: mode)
    }

    public func peekNextWord() throws -> [BayaanFFI.FfiHifzWordState] {
        try inner.peekNextWord()
    }

    public func peekNextAyah() throws -> [BayaanFFI.FfiHifzWordState] {
        try inner.peekNextAyah()
    }

    public func snapshot() throws -> [BayaanFFI.FfiHifzWordState] {
        try inner.snapshot()
    }

    public func summary() throws -> BayaanFFI.FfiHifzSessionSummary {
        try inner.summary()
    }

    public func finishSession() throws -> BayaanFFI.FfiHifzStepDiff {
        try inner.finishSession()
    }

    public func finishSessionLe() throws -> BayaanFFI.FfiHifzStepDiffLe {
        try inner.finishSessionLe()
    }
}
