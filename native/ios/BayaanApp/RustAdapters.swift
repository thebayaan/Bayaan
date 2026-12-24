import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import Foundation
import OSLog

// MARK: - Live Rust Hifz Engine Backend (Packed LE `Data`, Zero Swift DSP/Fallbacks)

/// Live production adapter wrapping Rust `BayaanFFI.FfiHifzEngine` directly for
/// Follow-Along, 2-pass `secondLook`, `drain_tail_windows`, Identify ("Which Ayah?"),
/// Practice, `RevealedThrough`, `markAtChar`, auto page-turn, and session lifecycle.
///
/// Zero Swift DSP/alignment fallbacks: all signal processing, CTC decoding, alignment,
/// 2-pass judge scoring, whole-Quran identification, and practice judging execute strictly in Rust.
public final class LiveRustHifzEngineBackend: HifzEngineBackend, @unchecked Sendable {
    private static let logger = Logger(subsystem: "com.bayaan.app", category: "HifzRustAdapter")

    private struct WordCoordKey: Hashable {
        let surah: UInt16
        let ayah: UInt16
        let wordInAyah: UInt16
    }

    private let lock = NSLock()
    private var rustEngine: BayaanFFI.FfiHifzEngine?
    /// Its own lock, because `lock` is held while the reference is parsed and the identify index is
    /// built, and the reader sets the page on the main actor.
    private let pageLock = NSLock()
    private var pendingMushafPage: UInt16?
    private var passageWords: [HifzPassageWord] = []
    private var passageTextByCoord: [WordCoordKey: String] = [:]
    private var _lastErrorMessage: String?

    public var lastErrorMessage: String? {
        lock.withLock { _lastErrorMessage }
    }

    public init() {}

    private func recordErrorLocked(_ operation: String, error: Error) {
        let message = "\(operation) failed: \(error.localizedDescription)"
        _lastErrorMessage = message
        Self.logger.error("\(message, privacy: .public)")
    }

    public func loadReference(path: String) -> Bool {
        lock.withLock {
            do {
                let engine = try BayaanFFI.FfiHifzEngine.newFromRefJson(path: path)
                self.rustEngine = engine
                self._lastErrorMessage = nil
                return true
            } catch {
                recordErrorLocked("loadReference(path:)", error: error)
                return false
            }
        }
    }

    @discardableResult
    public func loadReference(bytes: Data) -> Bool {
        lock.withLock {
            do {
                let engine = try BayaanFFI.FfiHifzEngine.newFromRefBytes(bytes: bytes)
                self.rustEngine = engine
                self._lastErrorMessage = nil
                return true
            } catch {
                recordErrorLocked("loadReference(bytes:)", error: error)
                return false
            }
        }
    }

    @discardableResult
    public func loadSecondLookAlternatives(json: String) -> UInt32 {
        lock.withLock {
            guard let engine = rustEngine else { return 0 }
            do {
                return try engine.loadSecondLookAlternativesJson(json: json)
            } catch {
                recordErrorLocked("loadSecondLookAlternativesJson", error: error)
                return 0
            }
        }
    }

    @discardableResult
    public func loadFollowerConstants(v1ConstantsJson: String, followerConstantsNplJson: String) -> Bool {
        lock.withLock {
            guard let engine = rustEngine else { return false }
            do {
                try engine.loadFollowerConstantsJson(
                    v1ConstantsJson: v1ConstantsJson,
                    followerConstantsNplJson: followerConstantsNplJson
                )
                return true
            } catch {
                recordErrorLocked("loadFollowerConstantsJson", error: error)
                return false
            }
        }
    }

    public func startFollowSessionV1(
        passageWords: [HifzPassageWord],
        hideText: Bool,
        enableSecondLook: Bool
    ) -> [HifzWordState] {
        startFollowSessionV1(
            passageWords: passageWords,
            hideText: hideText,
            enableSecondLook: enableSecondLook,
            checkMistakes: true
        )
    }

    public func startFollowSessionV1(
        passageWords: [HifzPassageWord],
        hideText: Bool,
        enableSecondLook: Bool,
        checkMistakes: Bool
    ) -> [HifzWordState] {
        lock.withLock {
            self.passageWords = passageWords
            var lookup: [WordCoordKey: String] = [:]
            lookup.reserveCapacity(passageWords.count)
            for w in passageWords {
                let key = WordCoordKey(surah: w.surah, ayah: w.ayah, wordInAyah: w.wordInAyah)
                if lookup[key] == nil || !w.arabicText.isEmpty {
                    lookup[key] = w.arabicText
                }
            }
            self.passageTextByCoord = lookup
            guard let engine = rustEngine,
                  let first = passageWords.first,
                  let last = passageWords.last
            else {
                return []
            }
            do {
                let states = try engine.startFollowSessionV1(
                    fromSurah: first.surah,
                    fromAyah: first.ayah,
                    toSurah: last.surah,
                    toAyah: last.ayah,
                    hideText: hideText,
                    enableSecondLook: enableSecondLook,
                    checkMistakes: checkMistakes
                )
                return states.map { Self.mapWordState($0, passageLookup: lookup) }
            } catch {
                recordErrorLocked("startFollowSessionV1", error: error)
                return []
            }
        }
    }

    public func startFreeFollowSessionV1(
        hint: BayaanCoreModels.VerseKey?,
        pageAyat: [BayaanCoreModels.VerseKey],
        hideText: Bool,
        enableSecondLook: Bool,
        checkMistakes: Bool
    ) -> [HifzWordState] {
        lock.withLock {
            self.passageWords = []
            self.passageTextByCoord = [:]
            guard let engine = rustEngine else { return [] }
            let ffiPageAyat = pageAyat.map { BayaanFFI.FfiHifzVerseRef(surah: $0.surah, ayah: $0.ayah) }
            do {
                let states = try engine.startFreeFollowSessionV1(
                    hintSurah: hint?.surah,
                    hintAyah: hint?.ayah,
                    pageAyat: ffiPageAyat,
                    hideText: hideText,
                    enableSecondLook: enableSecondLook,
                    checkMistakes: checkMistakes
                )
                return states.map { Self.mapWordState($0, passageLookup: [:]) }
            } catch {
                recordErrorLocked("startFreeFollowSessionV1", error: error)
                return []
            }
        }
    }

    public func isFollowLocked() -> Bool {
        lock.withLock {
            guard let engine = rustEngine else { return false }
            return (try? engine.isFollowLocked()) ?? false
        }
    }

    public func followSnapshot() -> [HifzWordState] {
        lock.withLock {
            guard let engine = rustEngine else { return [] }
            do {
                let states = try engine.snapshot()
                return states.map { Self.mapWordState($0, passageLookup: passageTextByCoord) }
            } catch {
                recordErrorLocked("snapshot", error: error)
                return []
            }
        }
    }

    public func feedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzPcmStepLe() }
            do {
                let step = try engine.feedPcmChunkLe(pcmI16Le: pcmI16Le)
                return Self.mapPcmStepLe(step, passageLookup: passageTextByCoord)
            } catch {
                recordErrorLocked("feedPcmChunkLe", error: error)
                return HifzPcmStepLe()
            }
        }
    }

    public func feedPcmChunkLe(_ pcmI16Le: Data, nowMs: UInt64) -> HifzPcmStepLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzPcmStepLe() }
            do {
                let step = try engine.feedPcmChunkLeAt(pcmI16Le: pcmI16Le, nowMs: nowMs)
                return Self.mapPcmStepLe(step, passageLookup: passageTextByCoord)
            } catch {
                recordErrorLocked("feedPcmChunkLeAt", error: error)
                return HifzPcmStepLe()
            }
        }
    }

    public func drainTailWindows() -> HifzTailWindows {
        lock.withLock {
            guard let engine = rustEngine else { return HifzTailWindows() }
            do {
                let tail = try engine.drainTailWindows()
                return HifzTailWindows(
                    fbankWindowsF32Le: tail.fbankWindowsF32Le,
                    windowCount: Int(tail.windowCount)
                )
            } catch {
                recordErrorLocked("drainTailWindows", error: error)
                return HifzTailWindows()
            }
        }
    }

    public func feedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> HifzStepDiffLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzStepDiffLe() }
            do {
                let diff = try engine.feedCtcLogitsLe(logitsF32Le: logitsF32Le, frames: frames, vocab: vocab)
                return Self.mapStepDiffLe(diff, passageLookup: passageTextByCoord)
            } catch {
                recordErrorLocked("feedCtcLogitsLe", error: error)
                return HifzStepDiffLe()
            }
        }
    }

    public func feedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32, nowMs: UInt64) -> HifzStepDiffLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzStepDiffLe() }
            do {
                let diff = try engine.feedCtcLogitsLeAt(
                    logitsF32Le: logitsF32Le,
                    frames: frames,
                    vocab: vocab,
                    nowMs: nowMs
                )
                return Self.mapStepDiffLe(diff, passageLookup: passageTextByCoord)
            } catch {
                recordErrorLocked("feedCtcLogitsLeAt", error: error)
                return HifzStepDiffLe()
            }
        }
    }

    public func feedRecognizedText(_ arabicText: String) -> HifzStepDiffLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzStepDiffLe() }
            do {
                let diff = try engine.feedRecognizedText(arabicText: arabicText)
                return Self.mapStepDiffLegacy(diff, passageLookup: passageTextByCoord)
            } catch {
                recordErrorLocked("feedRecognizedText", error: error)
                return HifzStepDiffLe()
            }
        }
    }

    public func submitJudgeLogitsStepLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32) -> HifzJudgeStep {
        lock.withLock {
            guard let engine = rustEngine else { return HifzJudgeStep() }
            do {
                let step = try engine.submitJudgeLogitsStepLe(
                    wordIndex: wordIndex,
                    logProbsF32Le: logProbsF32Le,
                    frames: frames
                )
                return HifzJudgeStep(
                    diff: Self.mapStepDiffLe(step.diff, passageLookup: passageTextByCoord),
                    answer: Self.mapJudgeAnswer(step.answer),
                    perLetter: step.perLetter,
                    startFrame: step.startFrame,
                    endFrame: step.endFrame,
                    paddedRequest: step.paddedRequest.map(Self.mapJudgeRequestLe)
                )
            } catch {
                recordErrorLocked("submitJudgeLogitsStepLe", error: error)
                return HifzJudgeStep()
            }
        }
    }

    public func submitJudgeLogitsStepLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32, nowMs: UInt64) -> HifzJudgeStep {
        lock.withLock {
            guard let engine = rustEngine else { return HifzJudgeStep() }
            do {
                let step = try engine.submitJudgeLogitsStepLeAt(
                    wordIndex: wordIndex,
                    logProbsF32Le: logProbsF32Le,
                    frames: frames,
                    nowMs: nowMs
                )
                return HifzJudgeStep(
                    diff: Self.mapStepDiffLe(step.diff, passageLookup: passageTextByCoord),
                    answer: Self.mapJudgeAnswer(step.answer),
                    perLetter: step.perLetter,
                    startFrame: step.startFrame,
                    endFrame: step.endFrame,
                    paddedRequest: step.paddedRequest.map(Self.mapJudgeRequestLe)
                )
            } catch {
                recordErrorLocked("submitJudgeLogitsStepLeAt", error: error)
                return HifzJudgeStep()
            }
        }
    }

    public func submitJudgeLogitsStepForCheckLe(
        wordIndex: UInt32,
        checkId: UInt64,
        isAdded: Bool,
        logProbsF32Le: Data,
        frames: UInt32,
        nowMs: UInt64
    ) -> HifzJudgeStep {
        lock.withLock {
            guard let engine = rustEngine else { return HifzJudgeStep() }
            do {
                let step = try engine.submitJudgeLogitsStepForCheckLe(
                    wordIndex: wordIndex,
                    checkId: checkId,
                    isAdded: isAdded,
                    logProbsF32Le: logProbsF32Le,
                    frames: frames,
                    nowMs: nowMs
                )
                return HifzJudgeStep(
                    diff: Self.mapStepDiffLe(step.diff, passageLookup: passageTextByCoord),
                    answer: Self.mapJudgeAnswer(step.answer),
                    perLetter: step.perLetter,
                    startFrame: step.startFrame,
                    endFrame: step.endFrame,
                    paddedRequest: step.paddedRequest.map(Self.mapJudgeRequestLe)
                )
            } catch {
                recordErrorLocked("submitJudgeLogitsStepForCheckLe", error: error)
                return HifzJudgeStep()
            }
        }
    }

    public func submitPaddedJudgeLogitsLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32) -> HifzStepDiffLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzStepDiffLe() }
            do {
                let diff = try engine.submitPaddedJudgeLogitsLe(
                    wordIndex: wordIndex,
                    logProbsF32Le: logProbsF32Le,
                    frames: frames
                )
                return Self.mapStepDiffLe(diff, passageLookup: passageTextByCoord)
            } catch {
                recordErrorLocked("submitPaddedJudgeLogitsLe", error: error)
                return HifzStepDiffLe()
            }
        }
    }

    public func submitPaddedJudgeLogitsForCheckLe(
        wordIndex: UInt32,
        checkId: UInt64,
        logProbsF32Le: Data,
        frames: UInt32
    ) -> HifzStepDiffLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzStepDiffLe() }
            do {
                let diff = try engine.submitPaddedJudgeLogitsForCheckLe(
                    wordIndex: wordIndex,
                    checkId: checkId,
                    logProbsF32Le: logProbsF32Le,
                    frames: frames
                )
                return Self.mapStepDiffLe(diff, passageLookup: passageTextByCoord)
            } catch {
                recordErrorLocked("submitPaddedJudgeLogitsForCheckLe", error: error)
                return HifzStepDiffLe()
            }
        }
    }

    public func judgeFailOpenLe(wordIndex: UInt32) -> HifzStepDiffLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzStepDiffLe() }
            do {
                let diff = try engine.judgeFailOpenLe(wordIndex: wordIndex)
                return Self.mapStepDiffLe(diff, passageLookup: passageTextByCoord)
            } catch {
                recordErrorLocked("judgeFailOpenLe", error: error)
                return HifzStepDiffLe()
            }
        }
    }

    public func judgeFailOpenForCheckLe(wordIndex: UInt32, checkId: UInt64, isAdded: Bool) -> HifzStepDiffLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzStepDiffLe() }
            do {
                let diff = try engine.judgeFailOpenForCheckLe(
                    wordIndex: wordIndex,
                    checkId: checkId,
                    isAdded: isAdded
                )
                return Self.mapStepDiffLe(diff, passageLookup: passageTextByCoord)
            } catch {
                recordErrorLocked("judgeFailOpenForCheckLe", error: error)
                return HifzStepDiffLe()
            }
        }
    }

    public func tickJudgeTimeoutsLe(elapsedMs: UInt64) -> HifzStepDiffLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzStepDiffLe() }
            do {
                let diff = try engine.tickJudgeTimeoutsLe(elapsedMs: elapsedMs)
                return Self.mapStepDiffLe(diff, passageLookup: passageTextByCoord)
            } catch {
                recordErrorLocked("tickJudgeTimeoutsLe", error: error)
                return HifzStepDiffLe()
            }
        }
    }

    public func failOpenAllPendingJudgesLe() -> HifzStepDiffLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzStepDiffLe() }
            do {
                let diff = try engine.failOpenAllPendingJudgesLe()
                return Self.mapStepDiffLe(diff, passageLookup: passageTextByCoord)
            } catch {
                recordErrorLocked("failOpenAllPendingJudgesLe", error: error)
                return HifzStepDiffLe()
            }
        }
    }

    public func judgeStats() -> HifzJudgeStats {
        lock.withLock {
            guard let engine = rustEngine, let stats = try? engine.judgeStats() else {
                return HifzJudgeStats()
            }
            return HifzJudgeStats(
                wakes: stats.wakes,
                firstPasses: stats.firstPasses,
                paddedLooks: stats.paddedLooks,
                shown: stats.shown,
                cancelled: stats.cancelled,
                failedOpen: stats.failedOpen,
                timeouts: stats.timeouts,
                droppedQueueFull: stats.droppedQueueFull,
                pendingCount: stats.pendingCount
            )
        }
    }

    public func setHideText(_ hidden: Bool) -> [HifzWordState] {
        lock.withLock {
            guard let engine = rustEngine else { return [] }
            do {
                let states = try engine.setHideText(hidden: hidden)
                return states.map { Self.mapWordState($0, passageLookup: passageTextByCoord) }
            } catch {
                recordErrorLocked("setHideText", error: error)
                return []
            }
        }
    }

    public func peekNextWord() -> [HifzWordState] {
        lock.withLock {
            guard let engine = rustEngine else { return [] }
            do {
                let states = try engine.peekNextWord()
                return states.map { Self.mapWordState($0, passageLookup: passageTextByCoord) }
            } catch {
                recordErrorLocked("peekNextWord", error: error)
                return []
            }
        }
    }

    public func peekNextAyah() -> [HifzWordState] {
        lock.withLock {
            guard let engine = rustEngine else { return [] }
            do {
                let states = try engine.peekNextAyah()
                return states.map { Self.mapWordState($0, passageLookup: passageTextByCoord) }
            } catch {
                recordErrorLocked("peekNextAyah", error: error)
                return []
            }
        }
    }

    public func revealedThrough() -> HifzRevealedThrough? {
        lock.withLock {
            guard let engine = rustEngine, let r = try? engine.revealedThrough() else { return nil }
            return HifzRevealedThrough(surah: r.surah, ayah: r.ayah, position: r.position)
        }
    }

    public func isWordRevealed(surah: UInt16, ayah: UInt16, position1Based: UInt16) -> Bool {
        lock.withLock {
            guard let engine = rustEngine else { return true }
            return (try? engine.isWordRevealed(surah: surah, ayah: ayah, position1based: position1Based)) ?? true
        }
    }

    public func activeMarks() -> [HifzWordMark] {
        lock.withLock {
            guard let engine = rustEngine, let marks = try? engine.activeMarks() else { return [] }
            return marks.map(Self.mapWordMark)
        }
    }

    public func dismissMistake(wordIndex: UInt32) -> HifzStepDiffLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzStepDiffLe() }
            do {
                let diff = try engine.dismissMistake(wordIndex: wordIndex)
                return Self.mapStepDiffLe(diff, passageLookup: passageTextByCoord)
            } catch {
                recordErrorLocked("dismissMistake", error: error)
                return HifzStepDiffLe()
            }
        }
    }

    public func dismissMistake(wordIndex: UInt32, added: Bool) -> HifzStepDiffLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzStepDiffLe() }
            do {
                let diff = try engine.dismissMistakeWithKind(wordIndex: wordIndex, added: added)
                return Self.mapStepDiffLe(diff, passageLookup: passageTextByCoord)
            } catch {
                recordErrorLocked("dismissMistakeWithKind", error: error)
                return HifzStepDiffLe()
            }
        }
    }

    public func dismissedMistakes() -> [HifzMistakeEntry] {
        lock.withLock {
            guard let engine = rustEngine, let list = try? engine.dismissedMistakes() else { return [] }
            return list.map(Self.mapMistake)
        }
    }

    public func setCurrentMushafPage(_ page: UInt16) {
        pageLock.withLock { pendingMushafPage = page }
    }

    public func checkAutoPageTurn(script: BayaanCoreModels.MushafScript) -> HifzAutoPageTurn? {
        lock.withLock {
            guard let engine = rustEngine else { return nil }
            // The only Rust call that reads the page.
            let page: UInt16? = pageLock.withLock {
                defer { pendingMushafPage = nil }
                return pendingMushafPage
            }
            if let page {
                try? engine.setCurrentMushafPage(page: page)
            }
            guard let turn = try? engine.checkAutoPageTurn(script: Self.toFfiScript(script)) else {
                return nil
            }
            return HifzAutoPageTurn(
                fromPage: turn.fromPage,
                toPage: turn.toPage,
                surah: turn.surah,
                ayah: turn.ayah,
                wordInAyah: turn.wordInAyah
            )
        }
    }

    public func identicalAyatOf(surah: UInt16, ayah: UInt16) -> [BayaanCoreModels.VerseKey] {
        lock.withLock {
            guard let engine = rustEngine else { return [] }
            return engine.identicalAyatOf(surah: surah, ayah: ayah).map {
                BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah)
            }
        }
    }

    public func markAtChar(
        spans: [HifzLineWordCharSpan],
        charIndex: UInt32,
        marks: [HifzWordMark]
    ) -> HifzWordMark? {
        let ffiSpans = spans.map {
            BayaanFFI.FfiHifzLineWordCharSpan(
                startChar: $0.startChar,
                wordEndChar: $0.wordEndChar,
                surah: $0.surah,
                ayah: $0.ayah,
                wordPosition1based: $0.wordPosition1Based
            )
        }
        let ffiMarks = marks.map(Self.toFfiWordMark)
        return BayaanFFI.hifzMarkAtChar(spans: ffiSpans, charIndex: charIndex, marks: ffiMarks)
            .map(Self.mapWordMark)
    }

    public func finishSessionLe() -> HifzStepDiffLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzStepDiffLe() }
            do {
                let diff = try engine.finishSessionLe()
                return Self.mapStepDiffLe(diff, passageLookup: passageTextByCoord)
            } catch {
                recordErrorLocked("finishSessionLe", error: error)
                return HifzStepDiffLe()
            }
        }
    }

    @discardableResult
    public func onInterruptionBegan(nowMs: UInt64) -> Bool {
        lock.withLock {
            (try? rustEngine?.onInterruptionBegan(nowMs: nowMs)) ?? false
        }
    }

    public func onInterruptionEnded(nowMs: UInt64, micResumed: Bool) -> HifzStopReason? {
        lock.withLock {
            guard let reason = try? rustEngine?.onInterruptionEnded(nowMs: nowMs, micResumed: micResumed) else {
                return nil
            }
            return Self.mapStopReason(reason)
        }
    }

    @discardableResult
    public func holdSession() -> Bool {
        lock.withLock {
            (try? rustEngine?.holdSession()) ?? false
        }
    }

    @discardableResult
    public func releaseSession(nowMs: UInt64) -> Bool {
        lock.withLock {
            (try? rustEngine?.releaseSession(nowMs: nowMs)) ?? false
        }
    }

    public func checkWatchdog(nowMs: UInt64) -> HifzStopReason? {
        lock.withLock {
            guard let reason = try? rustEngine?.checkWatchdog(nowMs: nowMs) else { return nil }
            return Self.mapStopReason(reason)
        }
    }

    public func sessionLifecycleState() -> HifzLifecycleState {
        lock.withLock {
            guard let state = try? rustEngine?.sessionLifecycleState() else { return .idle }
            return Self.mapLifecycleState(state)
        }
    }

    // MARK: - Identify ("Which Ayah?")

    public func startIdentifySession(
        hintSurah: UInt16?,
        hintAyah: UInt16?,
        timeoutMs: UInt64,
        engineVersion: TilawaEngineVersion
    ) -> Bool {
        lock.withLock {
            guard let engine = rustEngine else { return false }
            let config = BayaanFFI.FfiIdentifyConfig(
                hintSurah: hintSurah,
                hintAyah: hintAyah,
                timeoutMs: timeoutMs,
                engineVersion: Self.toFfiEngineVersion(engineVersion)
            )
            do {
                try engine.startIdentifySession(config: config)
                return true
            } catch {
                recordErrorLocked("startIdentifySession", error: error)
                return false
            }
        }
    }

    public func identifyFeedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzPcmStepLe() }
            do {
                let step = try engine.identifyFeedPcmChunkLe(pcmI16Le: pcmI16Le)
                return Self.mapPcmStepLe(step, passageLookup: [:])
            } catch {
                recordErrorLocked("identifyFeedPcmChunkLe", error: error)
                return HifzPcmStepLe()
            }
        }
    }

    public func identifyFeedPcmChunkLe(_ pcmI16Le: Data, nowMs: UInt64) -> HifzPcmStepLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzPcmStepLe() }
            do {
                let step = try engine.identifyFeedPcmChunkLeAt(pcmI16Le: pcmI16Le, nowMs: nowMs)
                return Self.mapPcmStepLe(step, passageLookup: [:])
            } catch {
                recordErrorLocked("identifyFeedPcmChunkLeAt", error: error)
                return HifzPcmStepLe()
            }
        }
    }

    public func identifyDrainTailWindows() -> HifzTailWindows {
        lock.withLock {
            guard let engine = rustEngine else { return HifzTailWindows() }
            do {
                let tail = try engine.identifyDrainTailWindows()
                return HifzTailWindows(
                    fbankWindowsF32Le: tail.fbankWindowsF32Le,
                    windowCount: Int(tail.windowCount)
                )
            } catch {
                recordErrorLocked("identifyDrainTailWindows", error: error)
                return HifzTailWindows()
            }
        }
    }

    public func identifyFeedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> IdentifyUpdateModel {
        lock.withLock {
            guard let engine = rustEngine else { return IdentifyUpdateModel() }
            do {
                let u = try engine.identifyFeedCtcLogitsLe(logitsF32Le: logitsF32Le, frames: frames, vocab: vocab)
                return IdentifyUpdateModel(
                    status: Self.mapIdentifyStatus(u.status),
                    verseCandidates: u.verseCandidates.map(Self.mapIdentifyCandidate),
                    wordProgress: u.wordProgress.map(Self.mapIdentifyWordProgress),
                    matched: u.matched.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
                    current: u.current.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
                    twins: u.twins.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
                    elapsedMs: u.elapsedMs
                )
            } catch {
                recordErrorLocked("identifyFeedCtcLogitsLe", error: error)
                return IdentifyUpdateModel()
            }
        }
    }

    public func finishIdentifySession() -> IdentifySummaryModel {
        lock.withLock {
            guard let engine = rustEngine else { return IdentifySummaryModel() }
            do {
                let s = try engine.finishIdentifySession()
                return IdentifySummaryModel(
                    status: Self.mapIdentifyStatus(s.status),
                    matched: s.matched.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
                    current: s.current.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
                    twins: s.twins.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
                    candidates: s.candidates.map(Self.mapIdentifyCandidate),
                    recitedAyat: s.recitedAyat.map {
                        RecitationTakeAyahModel(surah: $0.surah, ayah: $0.ayah, confidence: Double($0.confidence))
                    },
                    timeToMatchMs: s.timeToMatchMs,
                    listenedMs: s.listenedMs,
                    engineVersion: Self.mapEngineVersion(s.engineVersion)
                )
            } catch {
                recordErrorLocked("finishIdentifySession", error: error)
                return IdentifySummaryModel()
            }
        }
    }

    // MARK: - Practice (`PracticeService.ts`)

    public func startPracticeSession(target: PracticeTargetModel) -> [HifzWordState] {
        lock.withLock {
            guard let engine = rustEngine else { return [] }
            let ffiTarget = BayaanFFI.FfiPracticeTarget(
                fromSurah: target.fromSurah,
                fromAyah: target.fromAyah,
                toSurah: target.toSurah,
                toAyah: target.toAyah,
                mode: target.mode == .correction ? .correction : .tracking,
                accept: target.accept.map { BayaanFFI.FfiHifzVerseRef(surah: $0.surah, ayah: $0.ayah) },
                timeoutMs: target.timeoutMs,
                dismissedFlagKeys: target.dismissedFlagKeys,
                engineVersion: Self.toFfiEngineVersion(target.engineVersion)
            )
            do {
                let snap = try engine.startPracticeSession(target: ffiTarget)
                return snap.map { Self.mapWordState($0, passageLookup: [:]) }
            } catch {
                recordErrorLocked("startPracticeSession", error: error)
                return []
            }
        }
    }

    public func practiceFeedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzPcmStepLe() }
            do {
                let step = try engine.practiceFeedPcmChunkLe(pcmI16Le: pcmI16Le)
                return Self.mapPcmStepLe(step, passageLookup: [:])
            } catch {
                recordErrorLocked("practiceFeedPcmChunkLe", error: error)
                return HifzPcmStepLe()
            }
        }
    }

    public func practiceFeedPcmChunkLe(_ pcmI16Le: Data, nowMs: UInt64) -> HifzPcmStepLe {
        lock.withLock {
            guard let engine = rustEngine else { return HifzPcmStepLe() }
            do {
                let step = try engine.practiceFeedPcmChunkLeAt(pcmI16Le: pcmI16Le, nowMs: nowMs)
                return Self.mapPcmStepLe(step, passageLookup: [:])
            } catch {
                recordErrorLocked("practiceFeedPcmChunkLeAt", error: error)
                return HifzPcmStepLe()
            }
        }
    }

    public func practiceDrainTailWindows() -> HifzTailWindows {
        lock.withLock {
            guard let engine = rustEngine else { return HifzTailWindows() }
            do {
                let tail = try engine.practiceDrainTailWindows()
                return HifzTailWindows(
                    fbankWindowsF32Le: tail.fbankWindowsF32Le,
                    windowCount: Int(tail.windowCount)
                )
            } catch {
                recordErrorLocked("practiceDrainTailWindows", error: error)
                return HifzTailWindows()
            }
        }
    }

    public func practiceFeedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> PracticeUpdateModel {
        lock.withLock {
            guard let engine = rustEngine else { return PracticeUpdateModel() }
            do {
                let u = try engine.practiceFeedCtcLogitsLe(logitsF32Le: logitsF32Le, frames: frames, vocab: vocab)
                return PracticeUpdateModel(
                    wordUpdates: u.wordUpdates.map { Self.mapWordState($0, passageLookup: [:]) },
                    current: u.current.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
                    wordProgress: u.wordProgress.map(Self.mapIdentifyWordProgress),
                    verseMatches: u.verseMatches.map {
                        RecitationTakeAyahModel(surah: $0.surah, ayah: $0.ayah, confidence: Double($0.confidence))
                    },
                    newFlags: u.newFlags.map(Self.mapPracticeFlag),
                    attempt: u.attempt,
                    completedGraceStarted: u.completedGraceStarted,
                    shouldStopReason: u.shouldStopReason.map(Self.mapPracticeStopReason),
                    elapsedMs: u.elapsedMs
                )
            } catch {
                recordErrorLocked("practiceFeedCtcLogitsLe", error: error)
                return PracticeUpdateModel()
            }
        }
    }

    public func practiceRetryAttempt() -> [HifzWordState] {
        lock.withLock {
            guard let engine = rustEngine else { return [] }
            do {
                return try engine.practiceRetryAttempt().map { Self.mapWordState($0, passageLookup: [:]) }
            } catch {
                recordErrorLocked("practiceRetryAttempt", error: error)
                return []
            }
        }
    }

    public func retryPracticeAttempt() -> (words: [HifzWordState], attempt: UInt32)? {
        lock.withLock {
            guard let engine = rustEngine else { return nil }
            do {
                let words = try engine.practiceRetryAttempt().map { Self.mapWordState($0, passageLookup: [:]) }
                let attempt = (try? engine.practiceAttempt()) ?? 1
                return (words, max(1, attempt))
            } catch {
                recordErrorLocked("retryPracticeAttempt", error: error)
                return nil
            }
        }
    }

    public func practiceAttempt() -> UInt32? {
        lock.withLock {
            guard let engine = rustEngine else { return nil }
            return try? engine.practiceAttempt()
        }
    }

    public func finishPracticeSession() -> PracticeSummaryModel {
        lock.withLock {
            guard let engine = rustEngine else { return PracticeSummaryModel() }
            do {
                let s = try engine.finishPracticeSession()
                return PracticeSummaryModel(
                    outcome: Self.mapPracticeOutcome(s.outcome),
                    flags: s.flags.map(Self.mapPracticeFlag),
                    recited: s.recited.map {
                        RecitationTakeAyahModel(surah: $0.surah, ayah: $0.ayah, confidence: Double($0.confidence))
                    },
                    attempt: s.attempt,
                    totalWords: s.totalWords,
                    correctWords: s.correctWords,
                    accuracyPercent: s.accuracyPercent,
                    listenedMs: s.listenedMs,
                    engineVersion: Self.mapEngineVersion(s.engineVersion)
                )
            } catch {
                recordErrorLocked("finishPracticeSession", error: error)
                return PracticeSummaryModel()
            }
        }
    }

    // MARK: - Private Rust -> BayaanUI Hifz Mappers

    private static func toFfiScript(_ script: BayaanCoreModels.MushafScript) -> BayaanFFI.MushafScript {
        switch script {
        case .madani1405: return .madani1405
        case .madani1421: return .madani1421
        case .madani1441: return .madani1441
        case .indoPak: return .indoPak
        case .qcfV1: return .qcfV1
        case .qcfV2: return .qcfV2
        }
    }

    private static func toFfiEngineVersion(_ v: TilawaEngineVersion) -> BayaanFFI.FfiTilawaEngineVersion {
        v == .v0 ? .v0 : .v1
    }

    private static func mapEngineVersion(_ v: BayaanFFI.FfiTilawaEngineVersion) -> TilawaEngineVersion {
        v == .v0 ? .v0 : .v1
    }

    private static func mapWordState(
        _ word: BayaanFFI.FfiHifzWordState,
        passageLookup: [WordCoordKey: String]
    ) -> HifzWordState {
        let index = Int(word.index)
        let status: HifzWordStatus = switch word.status {
        case .pending: .pending
        case .revealed: .revealed
        case .current: .current
        case .mistake: .mistake
        case .skipped: .skipped
        }
        let visibility: HifzWordVisibility = switch word.visibility {
        case .hidden: .hidden
        case .blurred: .blurred
        case .visible: .visible
        }
        let key = WordCoordKey(surah: word.surah, ayah: word.ayah, wordInAyah: word.wordInAyah)
        let text = passageLookup[key] ?? ""
        return HifzWordState(
            index: index,
            surah: word.surah,
            ayah: word.ayah,
            wordInAyah: word.wordInAyah,
            arabicText: text,
            status: status,
            visibility: visibility,
            peeked: word.peeked
        )
    }

    private static func mapJudgeRequestLe(_ req: BayaanFFI.FfiHifzJudgeRequestLe) -> HifzJudgeRequestLe {
        HifzJudgeRequestLe(
            pass: req.pass == .paddedWord ? .paddedWord : .firstPass,
            wordIndex: Int(req.wordIndex),
            surah: req.surah,
            ayah: req.ayah,
            wordInAyah: req.wordInAyah,
            fbankF32Le: req.fbankF32Le,
            fbankFrames: Int(req.fbankFrames),
            timeoutMs: req.timeoutMs,
            checkId: req.checkId,
            isAdded: req.isAdded
        )
    }

    private static func mapJudgeAnswer(_ a: BayaanFFI.FfiHifzJudgeAnswer) -> HifzJudgeAnswer {
        switch a {
        case .fits: return .fits
        case .wrong: return .wrong
        case .absent: return .absent
        case .neither: return .neither
        }
    }

    private static func mapPcmStepLe(
        _ step: BayaanFFI.FfiHifzPcmStepLe,
        passageLookup: [WordCoordKey: String]
    ) -> HifzPcmStepLe {
        HifzPcmStepLe(
            level: step.level,
            isSpeech: step.isSpeech,
            snrDb: step.snrDb,
            fbankWindowsF32Le: step.fbankWindowsF32Le,
            windowCount: Int(step.windowCount),
            wordUpdates: step.wordUpdates.map { mapWordState($0, passageLookup: passageLookup) },
            judgeRequests: step.judgeRequests.map(mapJudgeRequestLe)
        )
    }

    private static func mapMistake(_ m: BayaanFFI.FfiHifzMistakeLogEntry) -> HifzMistakeEntry {
        let kind: HifzMistakeKind = switch m.kind {
        case .omitted: .omitted
        case .added: .added
        case .wrong: .wrong
        }
        return HifzMistakeEntry(
            surah: m.surah,
            ayah: m.ayah,
            wordInAyah: m.wordInAyah,
            index: Int(m.index),
            kind: kind,
            confidence: m.confidence,
            resolved: m.resolved,
            dismissed: m.dismissed
        )
    }

    private static func mapSummary(_ s: BayaanFFI.FfiHifzSessionSummary) -> HifzSessionSummary {
        HifzSessionSummary(
            totalWords: Int(s.totalWords),
            attempted: Int(s.attempted),
            correct: Int(s.correct),
            wrong: Int(s.wrong),
            skipped: Int(s.skipped),
            peeks: Int(s.peeks),
            accuracyPercent: s.accuracyPercent,
            progress: s.progress,
            ayahs: s.ayahs.map { a in
                HifzAyahSummary(
                    surah: a.surah,
                    ayah: a.ayah,
                    words: Int(a.words),
                    correct: Int(a.correct),
                    mistakes: Int(a.mistakes),
                    peeked: Int(a.peeked)
                )
            },
            mistakeLog: s.mistakeLog.map(mapMistake)
        )
    }

    private static func mapStepDiffLe(
        _ diff: BayaanFFI.FfiHifzStepDiffLe,
        passageLookup: [WordCoordKey: String]
    ) -> HifzStepDiffLe {
        HifzStepDiffLe(
            wordUpdates: diff.wordUpdates.map { mapWordState($0, passageLookup: passageLookup) },
            newMistakes: diff.newMistakes.map(mapMistake),
            judgeRequests: diff.judgeRequests.map(mapJudgeRequestLe),
            restartedAt: diff.restartedAt.map { Int($0) },
            summary: mapSummary(diff.summary)
        )
    }

    private static func mapStepDiffLegacy(
        _ diff: BayaanFFI.FfiHifzStepDiff,
        passageLookup: [WordCoordKey: String]
    ) -> HifzStepDiffLe {
        HifzStepDiffLe(
            wordUpdates: diff.wordUpdates.map { mapWordState($0, passageLookup: passageLookup) },
            newMistakes: diff.newMistakes.map(mapMistake),
            judgeRequests: [],
            restartedAt: diff.restartedAt.map { Int($0) },
            summary: mapSummary(diff.summary)
        )
    }

    private static func mapWordMark(_ m: BayaanFFI.FfiHifzWordMark) -> HifzWordMark {
        let kind: RecitationMarkKind = switch m.kind {
        case .missed: .missed
        case .wrong: .wrong
        case .added: .added
        }
        let status: RecitationWordMarkStatusKind = switch m.status {
        case .suspect: .suspect
        case .checking: .checking
        case .mistake: .mistake
        case .corrected: .corrected
        case .noted: .noted
        }
        return HifzWordMark(
            surah: m.surah,
            ayah: m.ayah,
            word: m.word,
            totalWords: m.totalWords,
            kind: kind,
            status: status,
            sinceMs: m.sinceMs
        )
    }

    private static func toFfiWordMark(_ m: HifzWordMark) -> BayaanFFI.FfiHifzWordMark {
        let kind: BayaanFFI.FfiHifzWordMarkKind = switch m.kind {
        case .missed: .missed
        case .wrong: .wrong
        case .added: .added
        }
        let status: BayaanFFI.FfiHifzWordMarkStatus = switch m.status {
        case .suspect: .suspect
        case .checking: .checking
        case .mistake: .mistake
        case .corrected: .corrected
        case .noted: .noted
        }
        return BayaanFFI.FfiHifzWordMark(
            surah: m.surah,
            ayah: m.ayah,
            word: m.word,
            totalWords: m.totalWords,
            kind: kind,
            status: status,
            sinceMs: m.sinceMs
        )
    }

    private static func mapStopReason(_ r: BayaanFFI.FfiHifzStopReason) -> HifzStopReason {
        switch r {
        case .user: return .user
        case .completed: return .completed
        case .notFound: return .notFound
        case .micSilent: return .micSilent
        case .interruption: return .interruption
        case .background: return .background
        case .superseded: return .superseded
        case .modelRemoved: return .modelRemoved
        }
    }

    private static func mapLifecycleState(_ s: BayaanFFI.FfiHifzLifecycleState) -> HifzLifecycleState {
        switch s {
        case .idle: return .idle
        case .downloading: return .downloading
        case .loading: return .loading
        case .listening: return .listening
        case .paused: return .paused
        case .held: return .held
        case .stopping: return .stopping
        case .error: return .error
        }
    }

    private static func mapIdentifyStatus(_ s: BayaanFFI.FfiIdentifyStatus) -> IdentifyStatusKind {
        switch s {
        case .listening: return .listening
        case .found: return .found
        case .notFound: return .notFound
        case .stopped: return .stopped
        }
    }

    private static func mapIdentifyCandidate(_ c: BayaanFFI.FfiIdentifyCandidate) -> IdentifyCandidateModel {
        IdentifyCandidateModel(
            surah: c.surah,
            ayah: c.ayah,
            confidence: c.confidence,
            matchedWords: c.matchedWords,
            totalWords: c.totalWords,
            twins: c.twins.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) }
        )
    }

    private static func mapIdentifyWordProgress(_ wp: BayaanFFI.FfiIdentifyWordProgress) -> IdentifyWordProgressModel {
        IdentifyWordProgressModel(
            surah: wp.surah,
            ayah: wp.ayah,
            wordIndex: wp.wordIndex,
            totalWords: wp.totalWords,
            matchedIndices: wp.matchedIndices
        )
    }

    private static func mapPracticeFlag(_ f: BayaanFFI.FfiPracticeCorrectionFlag) -> PracticeCorrectionFlagModel {
        let kind: PracticeCorrectionKind = switch f.kind {
        case .possibleSkippedAyah: .possibleSkippedAyah
        case .possibleOmission: .possibleOmission
        case .possibleSubstitution: .possibleSubstitution
        }
        let source: PracticeCorrectionSourceKind = switch f.source {
        case .ayahOrder: .ayahOrder
        case .similarVerse: .similarVerse
        case .word: .word
        }
        return PracticeCorrectionFlagModel(
            kind: kind,
            shownKind: f.shownKind,
            surah: f.surah,
            ayah: f.ayah,
            word: f.word,
            totalWords: f.totalWords,
            source: source,
            key: f.key
        )
    }

    private static func mapPracticeOutcome(_ o: BayaanFFI.FfiPracticeOutcome) -> PracticeOutcomeKind {
        switch o {
        case .clean: return .clean
        case .flagged: return .flagged
        case .partial: return .partial
        case .other: return .other
        case .nothing: return .nothing
        }
    }

    private static func mapPracticeStopReason(_ r: BayaanFFI.FfiPracticeStopReason) -> PracticeStopReasonKind {
        switch r {
        case .notFound: return .notFound
        case .completed: return .completed
        case .user: return .user
        }
    }
}

// MARK: - Live Rust RecitationLog v4 Backend (`BayaanEngine` `user_db`)

/// Live production `RecitationLog` v4 adapter wrapping `UniFfiBayaanEngine.rawEngine`.
/// Supports exact `PRIMARY KEY (take_id, surah, ayah, word, added)` dismissal, takes,
/// mistakes, word results, analytics summaries, and history clearing directly in Rust `UserDb`.
public final class LiveRustRecitationLogBackend: RecitationLogDataSource, @unchecked Sendable {
    private let rustEngine: UniFfiBayaanEngine

    public init(rustEngine: UniFfiBayaanEngine) {
        self.rustEngine = rustEngine
    }

    @discardableResult
    public func logRecitationTakeV4(_ take: RecitationTakeRecordModel) throws -> Bool {
        try rustEngine.rawEngine.logRecitationTakeV4(take: Self.toFfiTakeRecord(take))
    }

    public func listRecitationTakes(limit: UInt32, offset: UInt32) throws -> [RecitationTakeSummaryModel] {
        try rustEngine.rawEngine.listRecitationTakes(limit: limit, offset: offset).map(Self.mapTakeSummary)
    }

    public func getRecitationTake(takeId: String) throws -> RecitationTakeRecordModel? {
        try rustEngine.rawEngine.getRecitationTake(takeId: takeId).map(Self.mapTakeRecord)
    }

    public func recitationTakesSince(sinceUnixMs: Int64) throws -> [RecitationTakeRecordModel] {
        try rustEngine.rawEngine.recitationTakesSince(sinceUnixMs: sinceUnixMs).map(Self.mapTakeRecord)
    }

    public func getAyahHistory(surah: UInt16, ayah: UInt16, limit: UInt32) throws -> [RecitationAyahHistoryRowModel] {
        try rustEngine.rawEngine.getAyahHistory(surah: surah, ayah: ayah, limit: limit).map { row in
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

    public func listRecitationMistakes(includeCorrected: Bool, limit: UInt32?) throws -> [RecitationWordResultModel] {
        try rustEngine.rawEngine.listRecitationMistakes(includeCorrected: includeCorrected, limit: limit)
            .map(Self.mapWordResult)
    }

    public func getWordResults(surah: UInt16, ayah: UInt16) throws -> [RecitationWordResultModel] {
        try rustEngine.rawEngine.getWordResults(surah: surah, ayah: ayah).map(Self.mapWordResult)
    }

    @discardableResult
    public func dismissRecitationWord(takeId: String, surah: UInt16, ayah: UInt16, word: UInt16, added: Bool) throws -> Bool {
        try rustEngine.rawEngine.dismissRecitationWord(
            takeId: takeId,
            surah: surah,
            ayah: ayah,
            word: word,
            added: added
        )
    }

    public func dismissRecitationFlag(_ flag: RecitationShownFlagModel) throws {
        try rustEngine.rawEngine.dismissRecitationFlag(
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

    public func listDismissedRecitationFlags() throws -> [String] {
        try rustEngine.rawEngine.listDismissedRecitationFlags()
    }

    public func getRecitationAnalyticsSummary(sinceUnixMs: Int64?) throws -> RecitationAnalyticsSummaryModel {
        let s = try rustEngine.rawEngine.getRecitationAnalyticsSummary(sinceUnixMs: sinceUnixMs)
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

    public func clearRecitationHistory() throws {
        try rustEngine.rawEngine.clearRecitationHistory()
    }

    // MARK: - Private Mappers

    private static func toFfiPurpose(_ p: RecitationPurposeKind) -> BayaanFFI.RecitationPurpose {
        switch p {
        case .follow: return .follow
        case .identify: return .identify
        case .practice: return .practice
        }
    }

    private static func mapPurpose(_ p: BayaanFFI.RecitationPurpose) -> RecitationPurposeKind {
        switch p {
        case .follow: return .follow
        case .identify: return .identify
        case .practice: return .practice
        }
    }

    private static func toFfiWordResultKind(_ k: RecitationWordResultKindModel) -> BayaanFFI.RecitationWordResultKind {
        switch k {
        case .correct: return .correct
        case .unclear: return .unclear
        case .mistake: return .mistake
        case .corrected: return .corrected
        case .dismissed: return .dismissed
        }
    }

    private static func mapWordResultKind(_ k: BayaanFFI.RecitationWordResultKind) -> RecitationWordResultKindModel {
        switch k {
        case .correct: return .correct
        case .unclear: return .unclear
        case .mistake: return .mistake
        case .corrected: return .corrected
        case .dismissed: return .dismissed
        }
    }

    private static func toFfiMistakeKind(_ k: RecitationMarkKind) -> BayaanFFI.RecitationMistakeKind {
        switch k {
        case .missed: return .missed
        case .wrong: return .wrong
        case .added: return .added
        }
    }

    private static func mapMistakeKind(_ k: BayaanFFI.RecitationMistakeKind) -> RecitationMarkKind {
        switch k {
        case .missed: return .missed
        case .wrong: return .wrong
        case .added: return .added
        }
    }

    private static func toFfiTakeRecord(_ t: RecitationTakeRecordModel) -> BayaanFFI.RecitationTakeRecord {
        BayaanFFI.RecitationTakeRecord(
            id: t.id,
            purpose: toFfiPurpose(t.purpose),
            startedAtMs: t.startedAtMs,
            endedAtMs: t.endedAtMs,
            hidden: t.hidden,
            stopReason: t.stopReason,
            expectedJson: t.expectedJson,
            ayat: t.ayat.map {
                BayaanFFI.RecitationTakeAyah(surah: $0.surah, ayah: $0.ayah, confidence: $0.confidence)
            },
            flags: t.flags.map {
                BayaanFFI.RecitationTakeFlag(
                    kind: $0.kind,
                    surah: $0.surah,
                    ayah: $0.ayah,
                    word: $0.word,
                    source: $0.source
                )
            },
            peeks: t.peeks.map {
                BayaanFFI.RecitationTakePeek(surah: $0.surah, ayah: $0.ayah, kind: $0.kind, atMs: $0.atMs)
            },
            stalls: t.stalls.map {
                BayaanFFI.RecitationTakeStall(
                    surah: $0.surah,
                    ayah: $0.ayah,
                    wordIndex: $0.wordIndex,
                    durationMs: $0.durationMs,
                    atMs: $0.atMs
                )
            },
            words: t.words.map { w in
                BayaanFFI.RecitationWordResult(
                    takeId: w.takeId,
                    surah: w.surah,
                    ayah: w.ayah,
                    word: w.word,
                    result: toFfiWordResultKind(w.result),
                    kind: w.kind.map(toFfiMistakeKind),
                    hidden: w.hidden,
                    atMs: w.atMs,
                    added: w.added
                )
            }
        )
    }

    private static func mapTakeRecord(_ t: BayaanFFI.RecitationTakeRecord) -> RecitationTakeRecordModel {
        RecitationTakeRecordModel(
            id: t.id,
            purpose: mapPurpose(t.purpose),
            startedAtMs: t.startedAtMs,
            endedAtMs: t.endedAtMs,
            hidden: t.hidden,
            stopReason: t.stopReason,
            expectedJson: t.expectedJson,
            ayat: t.ayat.map {
                RecitationTakeAyahModel(surah: $0.surah, ayah: $0.ayah, confidence: $0.confidence)
            },
            flags: t.flags.map {
                RecitationTakeFlagModel(
                    kind: $0.kind,
                    surah: $0.surah,
                    ayah: $0.ayah,
                    word: $0.word,
                    source: $0.source
                )
            },
            peeks: t.peeks.map {
                RecitationTakePeekModel(surah: $0.surah, ayah: $0.ayah, kind: $0.kind, atMs: $0.atMs)
            },
            stalls: t.stalls.map {
                RecitationTakeStallModel(
                    surah: $0.surah,
                    ayah: $0.ayah,
                    wordIndex: $0.wordIndex,
                    durationMs: $0.durationMs,
                    atMs: $0.atMs
                )
            },
            words: t.words.map(mapWordResult)
        )
    }

    private static func mapTakeSummary(_ s: BayaanFFI.RecitationTakeSummary) -> RecitationTakeSummaryModel {
        RecitationTakeSummaryModel(
            id: s.id,
            purpose: mapPurpose(s.purpose),
            startedAtMs: s.startedAtMs,
            endedAtMs: s.endedAtMs,
            hidden: s.hidden,
            ayatCount: s.ayatCount,
            flagCount: s.flagCount,
            peekCount: s.peekCount,
            stallCount: s.stallCount
        )
    }

    private static func mapWordResult(_ w: BayaanFFI.RecitationWordResult) -> RecitationWordResultModel {
        RecitationWordResultModel(
            takeId: w.takeId,
            surah: w.surah,
            ayah: w.ayah,
            word: w.word,
            result: mapWordResultKind(w.result),
            kind: w.kind.map(mapMistakeKind),
            hidden: w.hidden,
            atMs: w.atMs,
            added: w.added
        )
    }
}

// MARK: - Live Rust Share Card Planner

/// Live production Share Card planner calling Rust `UniFfiShareCardPlanner`
/// (`planShareCard`, `wrapShareWords`, `listShareReadingThemes`, `shareStarburstPathData`).
public struct LiveRustShareCardPlanner: ShareCardPlanning {
    public init() {}

    public func readingThemes() -> [ShareReadingTheme] {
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

    public func starburstPathData() -> String {
        UniFfiShareCardPlanner.starburstPathData()
    }

    public func wrapWords(advanceWidths: [Float], spaceWidth: Float, maxWidth: Float) -> [ShareLineBreak] {
        UniFfiShareCardPlanner.wrapWords(
            advanceWidths: advanceWidths,
            spaceWidth: spaceWidth,
            maxWidth: maxWidth
        ).map { ShareLineBreak(start: Int($0.start), end: Int($0.end), width: $0.width) }
    }

    public func planCard(_ request: ShareCardRequest) -> ShareCardPlan {
        let aspect: BayaanFFI.FfiShareCardAspect = switch request.aspect {
        case .square1x1: .square1x1
        case .story9x16: .story9x16
        case .landscape16x9: .landscape16x9
        }
        let theme: BayaanFFI.FfiShareCardTheme = switch request.theme {
        case let .classic(mode): .classic(mode: mode == .dark ? .dark : .light)
        case let .reading(themeId): .reading(themeId: themeId)
        case let .customGradient(fromARGB, toARGB, angleDeg):
            .customGradient(from: fromARGB, to: toARGB, angleDeg: angleDeg)
        }
        let ffiRequest = FfiShareCardRequest(
            aspect: aspect,
            theme: theme,
            surahNumber: UInt32(request.surahNumber),
            surahName: request.surahName,
            ayahStart: UInt32(request.ayahStart),
            ayahEnd: UInt32(request.ayahEnd),
            verse: FfiShareTextMeasure(wordWidths: request.verse.wordWidths, spaceWidth: request.verse.spaceWidth),
            translations: request.translations.map { FfiShareTextMeasure(wordWidths: $0.wordWidths, spaceWidth: $0.spaceWidth) },
            basmallahWidth: request.basmallahWidth,
            surahNameWidth: request.surahNameWidth,
            showWatermark: request.showWatermark,
            watermarkTextWidth: request.watermarkTextWidth
        )

        let plan: FfiShareCardPlan = UniFfiShareCardPlanner.planCard(ffiRequest)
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
            contentRect: ShareRect(
                x: plan.contentRect.x,
                y: plan.contentRect.y,
                width: plan.contentRect.width,
                height: plan.contentRect.height
            ),
            background: bg,
            palette: pal,
            citation: plan.citation,
            header: ShareHeaderPlan(
                citationFontSize: plan.header.citationFontSize,
                citationRect: ShareRect(
                    x: plan.header.citationRect.x,
                    y: plan.header.citationRect.y,
                    width: plan.header.citationRect.width,
                    height: plan.header.citationRect.height
                ),
                ruleRect: ShareRect(
                    x: plan.header.ruleRect.x,
                    y: plan.header.ruleRect.y,
                    width: plan.header.ruleRect.width,
                    height: plan.header.ruleRect.height
                )
            ),
            basmallah: plan.basmallah.map { b in
                ShareBasmallahPlan(
                    fontSize: b.fontSize,
                    rect: ShareRect(x: b.rect.x, y: b.rect.y, width: b.rect.width, height: b.rect.height)
                )
            },
            verse: ShareTextBlockPlan(
                fontSize: plan.verse.fontSize,
                lineHeight: plan.verse.lineHeight,
                rect: ShareRect(
                    x: plan.verse.rect.x,
                    y: plan.verse.rect.y,
                    width: plan.verse.rect.width,
                    height: plan.verse.rect.height
                ),
                lines: plan.verse.lines.map { ShareLineBreak(start: Int($0.start), end: Int($0.end), width: $0.width) }
            ),
            translations: plan.translations.map { block in
                ShareTextBlockPlan(
                    fontSize: block.fontSize,
                    lineHeight: block.lineHeight,
                    rect: ShareRect(
                        x: block.rect.x,
                        y: block.rect.y,
                        width: block.rect.width,
                        height: block.rect.height
                    ),
                    lines: block.lines.map { ShareLineBreak(start: Int($0.start), end: Int($0.end), width: $0.width) }
                )
            },
            watermark: plan.watermark.map { wm in
                ShareWatermarkPlan(
                    icon: ShareStarburstPlacement(
                        x: wm.icon.x,
                        y: wm.icon.y,
                        scale: wm.icon.scale,
                        width: wm.icon.width,
                        height: wm.icon.height
                    ),
                    textFontSize: wm.textFontSize,
                    textRect: ShareRect(
                        x: wm.textRect.x,
                        y: wm.textRect.y,
                        width: wm.textRect.width,
                        height: wm.textRect.height
                    )
                )
            },
            backdrop: ShareStarburstPlacement(
                x: plan.backdrop.x,
                y: plan.backdrop.y,
                scale: plan.backdrop.scale,
                width: plan.backdrop.width,
                height: plan.backdrop.height
            ),
            backdropAlpha: plan.backdropAlpha,
            overflow: plan.overflow
        )
    }
}

// MARK: - Live Rust Mushaf & Study Data Source (Zero Swift Fallbacks)

/// Live production `MushafStudyDataSource` backed 100% by Rust `bayaan-mushaf`
/// (slim `FfiShapedPage`, non-blocking reads, 20 Tajweed rules + Silah), `bayaan-content`,
/// and `bayaan-db` (`UserDb` + Study DBs).
public final class LiveRustMushafStudyDataSource: MushafStudyDataSource, @unchecked Sendable {
    private let rustEngine: UniFfiBayaanEngine
    private let tajweedRulesById: [UInt8: BayaanCoreModels.TajweedRuleMeta]

    public init(rustEngine: UniFfiBayaanEngine) {
        self.rustEngine = rustEngine
        let rules = rustEngine.tajweedRuleDefinitions()
        self.tajweedRulesById = Dictionary(uniqueKeysWithValues: rules.map { ($0.ruleId, $0) })
    }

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
                tajweedSpans: tajweed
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

    private static func isReadable(_ state: BayaanFFI.FfiEditionInstallState) -> Bool {
        state == .bundled || state == .installed
    }

    public func getAvailableTranslations() -> [TranslationEditionModel] {
        guard let catalog = try? rustEngine.rawEngine.listTranslationCatalog(lang: nil) else {
            return []
        }
        return catalog.filter { Self.isReadable($0.installState) }.map { entry in
            TranslationEditionModel(
                identifier: entry.identifier,
                name: entry.name,
                englishName: entry.englishName,
                language: entry.language,
                direction: entry.direction == .rtl ? .rtl : .ltr
            )
        }
    }

    public func getAvailableTafaseer() -> [TafseerEditionModel] {
        guard let catalog = try? rustEngine.rawEngine.listTafseerCatalog(lang: nil) else {
            return []
        }
        return catalog.filter { Self.isReadable($0.installState) }.map { entry in
            TafseerEditionModel(
                identifier: entry.identifier,
                name: entry.name,
                englishName: entry.englishName,
                authorName: entry.authorName,
                language: entry.language,
                direction: entry.direction == .rtl ? .rtl : .ltr
            )
        }
    }

    public func getParallelTranslations(verseKey: BayaanCoreModels.VerseKey, editionIds: [String]) -> [VerseTranslationModel] {
        guard let ffi = try? rustEngine.getVerseTranslations(
            surah: verseKey.surah,
            ayah: verseKey.ayah,
            editionIds: editionIds
        ) else {
            return []
        }
        return ffi.map { tr in
            VerseTranslationModel(
                editionId: tr.editionId,
                editionName: tr.editionName,
                language: tr.language,
                direction: tr.direction == .rtl ? .rtl : .ltr,
                verseKey: BayaanCoreModels.VerseKey(surah: tr.verseKey.surah, ayah: tr.verseKey.ayah),
                text: tr.text,
                footnotes: tr.footnotes
            )
        }
    }

    public func getVerseTafseer(verseKey: BayaanCoreModels.VerseKey, editionId: String) -> VerseTafseerModel {
        if let first = try? rustEngine.getVerseTafaseer(
            surah: verseKey.surah,
            ayah: verseKey.ayah,
            editionIds: [editionId]
        ).first {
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
                sections: first.sections.map { sec in
                    switch sec {
                    case let .heading(_, text): return .heading(text: text)
                    case let .paragraph(spans): return .paragraph(text: spans.map(\.text).joined())
                    }
                }
            )
        }
        return VerseTafseerModel(
            editionId: editionId,
            editionName: "",
            authorName: nil,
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

    public func getWbwWords(verseKey: BayaanCoreModels.VerseKey, language: BayaanCoreModels.LanguageCode) -> [BayaanCoreModels.WbwWord] {
        rustEngine.wbwForVerse(verseKey: verseKey, language: language)
    }

    public func getWordStudy(verseKey: BayaanCoreModels.VerseKey) -> WordStudyBundleModel {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        let irabWords: [IrabWordModel] = ((try? rustEngine.rawEngine.irabForVerse(verseKey: ffiKey)) ?? []).map { w in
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
        }
        let irabPassages: [IrabPassageModel] = ((try? rustEngine.rawEngine.irabPassagesForVerse(verseKey: ffiKey)) ?? []).map { p in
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
        let gharib: [GharibEntryModel] = ((try? rustEngine.rawEngine.gharibForVerse(verseKey: ffiKey)) ?? []).map { g in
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
        }
        let rasm: [RasmNoteModel] = ((try? rustEngine.rawEngine.rasmForVerse(verseKey: ffiKey)) ?? []).map { r in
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
        }
        // Populate classical I'rab, Gharib, and Rasm source citations directly from Rust DBs.
        // Each SQLite DB (`gharib-v1.db`, `rasm-v1.db`, `irab-v1.db`) has its own independent
        // `id` sequence starting at 1, so deduplicate strictly per `(sourceKind, id)` so no
        // Rasm or I'rab source citation is ever silently dropped on ID collision with Gharib.
        // Keep Gharib sources first so any legacy ID-only lookup resolves Gharib deterministically.
        struct SourceDedupKey: Hashable {
            let kind: UInt8
            let id: UInt32
        }
        var seenKeys: Set<SourceDedupKey> = []
        var sources: [WordStudySourceModel] = []
        for s in getGharibSources() where seenKeys.insert(SourceDedupKey(kind: 0, id: s.id)).inserted {
            sources.append(s)
        }
        for s in getRasmSources() where seenKeys.insert(SourceDedupKey(kind: 1, id: s.id)).inserted {
            sources.append(s)
        }
        for (idx, passage) in irabPassages.enumerated() where seenKeys.insert(SourceDedupKey(kind: 2, id: passage.bookId)).inserted {
            sources.append(
                WordStudySourceModel(
                    id: passage.bookId,
                    ord: UInt32(idx),
                    nameAr: passage.bookNameAr,
                    nameEn: passage.bookNameAr,
                    authorAr: passage.authorAr,
                    authorEn: passage.authorAr
                )
            )
        }
        return WordStudyBundleModel(
            verseKey: verseKey,
            irabWords: irabWords,
            irabPassages: irabPassages,
            gharibEntries: gharib,
            rasmNotes: rasm,
            sources: sources
        )
    }

    public func getSimilarVerses(verseKey: BayaanCoreModels.VerseKey) -> [SimilarVerseGroupModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let groups = try? rustEngine.rawEngine.similarVerses(verseKey: ffiKey) else {
            return []
        }
        return groups.map { g in
            SimilarVerseGroupModel(
                sourceVerseKey: BayaanCoreModels.VerseKey(surah: g.sourceVerseKey.surah, ayah: g.sourceVerseKey.ayah),
                phraseId: g.phraseId,
                sourceFrom: g.sourceFrom,
                sourceTo: g.sourceTo,
                surahsCount: g.surahsCount,
                ayahsCount: g.ayahsCount,
                matches: g.matches.map { m in
                    SimilarVerseMatchModel(
                        matchedVerseKey: BayaanCoreModels.VerseKey(surah: m.matchedVerseKey.surah, ayah: m.matchedVerseKey.ayah),
                        matchedWordsCount: m.matchedWordsCount,
                        coverage: m.coverage,
                        score: m.score,
                        wordRanges: m.wordRanges.map { WordRangeModel(fromWord: $0.from, toWord: $0.to) }
                    )
                }
            )
        }
    }

    /// Arabic passage titles by the first verse of the passage; `FfiAyahTheme` carries only the English one.
    private static let arabicThemeTitles: [String: String] = {
        struct Catalog: Decodable {
            let themes: [String: String]
        }
        guard let url = Bundle.main.resourceURL?
            .appendingPathComponent("bayaan_data/data/quran-themes.ar.json"),
            let data = try? Data(contentsOf: url),
            let catalog = try? JSONDecoder().decode(Catalog.self, from: data)
        else {
            return [:]
        }
        return catalog.themes
    }()

    public func getAyahTheme(verseKey: BayaanCoreModels.VerseKey) -> AyahThemeInfo {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        if let first = try? rustEngine.rawEngine.themesForVerse(verseKey: ffiKey).first {
            let related: [BayaanCoreModels.VerseKey]
            if first.ayahFrom > 0 && first.ayahFrom <= first.ayahTo {
                let cappedEnd = min(first.ayahTo, UInt16(min(Int(UInt16.max), Int(first.ayahFrom) + 11)))
                related = (first.ayahFrom...cappedEnd).map {
                    BayaanCoreModels.VerseKey(surah: first.surahNumber, ayah: $0)
                }
            } else {
                related = [verseKey]
            }
            let arabicTitle = rustEngine.currentLanguage() == .ar
                ? Self.arabicThemeTitles["\(first.surahNumber):\(first.ayahFrom)"]
                : nil
            // The keywords exist in English only.
            let keywords = arabicTitle == nil ? first.keywords : []
            return AyahThemeInfo(
                verseKey: verseKey,
                themeTitle: arabicTitle ?? first.theme,
                summary: keywords.joined(separator: " · "),
                surahId: first.surahNumber,
                ayahFrom: first.ayahFrom,
                ayahTo: first.ayahTo,
                tags: keywords,
                relatedVerses: related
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
            relatedVerses: []
        )
    }

    public func getVerseArabicText(
        verseKey: BayaanCoreModels.VerseKey,
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId
    ) -> String {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        let ffiRewayah: BayaanFFI.RewayahId = switch rewayah {
        case .hafs: .hafs
        case .warsh: .warsh
        case .qalun: .qalun
        case .shubah: .shubah
        case .duri: .duri
        case .susi: .susi
        case .bazzi: .bazzi
        case .qunbul: .qunbul
        }
        if let text = try? rustEngine.rawEngine.getVerseArabicText(rewayah: ffiRewayah, verseKey: ffiKey),
           !text.isEmpty {
            return text
        }
        // The word-by-word rows hold Hafs text only.
        guard rewayah == .hafs else { return "" }
        return rustEngine.wbwForVerse(verseKey: verseKey, language: nil)
            .map(\.textUthmani)
            .joined(separator: " ")
    }

    /// Always constructs the canonical 1-based word-only Hafs WBW audio URL via Rust
    /// (`https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3` — ignoring DB total-token `explicitUrl`
    /// per `origin/develop` `services/wbw/wordAudio.ts:6-31` & ADR-004).
    public func buildWbwAudioUrl(
        verseKey: BayaanCoreModels.VerseKey,
        wordPosition: UInt16,
        explicitUrl: String?
    ) -> String {
        (try? rustEngine.buildWbwWordAudioUrl(surah: verseKey.surah, ayah: verseKey.ayah, position: wordPosition)) ?? ""
    }

    public func setVerseHighlight(
        verseKey: BayaanCoreModels.VerseKey,
        swatchKeyOrHex: String,
        pageNumber: UInt16?
    ) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let color: BayaanFFI.FfiHighlightColor = switch swatchKeyOrHex.lowercased() {
        case "green", "#b8f0c0": .green
        case "blue", "#b0d4ff": .blue
        case "orange", "#ffd4b0": .orange
        case "purple", "#d4b0ff": .purple
        default: .yellow
        }
        _ = try? rustEngine.setVerseHighlightColor(
            id: "hl-\(verseKey.keyString)",
            verseKey: verseKey,
            color: color,
            pageNumber: pageNumber,
            nowMs: nowMs
        )
    }

    public func removeHighlight(verseKey: BayaanCoreModels.VerseKey) {
        _ = try? rustEngine.deleteHighlightsForVerse(verseKey: verseKey)
    }

    public func getAvailableReciters() -> [ReciterOptionModel] {
        guard let list = try? rustEngine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        ) else {
            return []
        }
        let isArabic = rustEngine.currentLanguage() == .ar
        return list.compactMap { r -> ReciterOptionModel? in
            // The mushaf plays a verse by its timings, so as in RN only timed recordings are offered.
            guard let stream = r.rewayat.first(where: \.hasTimestamps) else { return nil }
            let displayName: String = {
                if let resolved = try? rustEngine.reciterDisplayName(reciterId: r.id, arabic: isArabic) {
                    let trimmed = resolved.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        return trimmed
                    }
                }
                if isArabic,
                   let ar = r.nameArabic?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !ar.isEmpty {
                    return ar
                }
                return r.name
            }()
            return ReciterOptionModel(
                id: r.id,
                name: displayName,
                style: stream.rawStyle,
                rewayahId: stream.id,
                audioServerUrl: stream.serverUrl,
                hasTimestamps: true
            )
        }
    }

    // MARK: - M2 4-Renderer Resolution, 20-Rewayah Taxonomy, Overlays & Drag Selection

    public func resolveMushafRenderer(
        renderer: BayaanCoreModels.MushafRenderer,
        rewayah: BayaanCoreModels.RewayahId
    ) -> RendererResolutionModel {
        let ffi = rustEngine.rawEngine.resolveMushafRenderer(
            renderer: Self.toFfiRenderer(renderer),
            rewayah: Self.toFfiRewayah(rewayah)
        )
        return Self.mapRendererResolution(ffi)
    }

    public func rewayahTaxonomy() -> [RewayahTaxonomyEntryModel] {
        rustEngine.rawEngine.rewayahTaxonomy().map(Self.mapTaxonomyEntry)
    }

    public func resolveRewayahSlug(_ input: String) -> RewayahTaxonomyEntryModel? {
        if let entry = rustEngine.rawEngine.resolveRewayahSlug(input: input) {
            return Self.mapTaxonomyEntry(entry)
        }
        // A reciter option carries the catalogue id of the recording instead of a slug.
        let reciters = try? rustEngine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        )
        guard let recording = reciters?.flatMap(\.rewayat).first(where: { $0.id == input }),
              let slug = rustEngine.resolveRewayatTeacherStudent(rawName: recording.rawName)?.canonicalRewayahId
        else {
            return nil
        }
        return rustEngine.rawEngine.resolveRewayahSlug(input: slug).map(Self.mapTaxonomyEntry)
    }

    public func loadPageForRenderer(
        renderer: BayaanCoreModels.MushafRenderer,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16
    ) -> (layout: BayaanCoreModels.PageLayout, resolution: RendererResolutionModel)? {
        guard let bundle = try? rustEngine.rawEngine.loadPageForRenderer(
            renderer: Self.toFfiRenderer(renderer),
            rewayah: Self.toFfiRewayah(rewayah),
            pageNumber: page
        ) else {
            return nil
        }
        return (Self.mapPageLayout(bundle.layout), Self.mapRendererResolution(bundle.resolution))
    }

    public func shapeMushafPageForRenderer(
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

    public func shapeMushafPageForRenderer(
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
        guard let bundle = try? rustEngine.rawEngine.shapeMushafPageForRenderer(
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

    public func getPageRewayahDiffs(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16
    ) -> PageRewayahDiffsModel {
        guard let ffi = try? rustEngine.rawEngine.getPageRewayahDiffs(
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

    public func getRewayahBasmalaText(rewayah: BayaanCoreModels.RewayahId, surah: UInt16?) -> String {
        (try? rustEngine.rawEngine.getRewayahBasmalaText(rewayah: Self.toFfiRewayah(rewayah), surah: surah))
            ?? "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ"
    }

    public func getPageAllahNameSpans(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        colorKey: String,
        darkMode: Bool
    ) -> [LineAllahNameSpansModel] {
        guard let lines = try? rustEngine.rawEngine.getPageAllahNameSpansColored(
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

    public func getPageAllahNameWordKeys(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16
    ) -> Set<String> {
        guard let keys = try? rustEngine.rawEngine.getPageAllahNameWordKeys(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            page: page
        ) else {
            return []
        }
        return Set(keys)
    }

    public func getPageThemeZebraEntries(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16
    ) -> [PageThemeZebraEntryModel] {
        guard let entries = try? rustEngine.rawEngine.getPageThemeZebraEntries(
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

    public func allahNameHighlightOptions() -> [AllahNameHighlightOptionModel] {
        rustEngine.rawEngine.allahNameHighlightOptions().map { opt in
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

    public func verseHighlightPalette() -> [VerseHighlightColorSpecModel] {
        rustEngine.rawEngine.verseHighlightPalette().map { spec in
            VerseHighlightColorSpecModel(
                id: spec.id,
                rgbaCss: spec.rgbaCss,
                rgbHex: spec.rgbHex,
                argb: spec.argb,
                isBookmarkTint: spec.isBookmarkTint
            )
        }
    }

    public func hitTestDetailed(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        viewportWidth: Float,
        viewportHeight: Float,
        x: Float,
        y: Float
    ) -> MushafTapHitModel? {
        guard let hit = try? rustEngine.rawEngine.hitTestDetailed(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            pageNumber: page,
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight,
            x: x,
            y: y
        ) else {
            return nil
        }
        return MushafTapHitModel(
            wordId: hit.wordId,
            verseKey: BayaanCoreModels.VerseKey(surah: hit.verseKey.surah, ayah: hit.verseKey.ayah),
            position: hit.position,
            lineIndex: hit.lineIndex,
            lineNumber: hit.lineNumber,
            wordIndexInLine: hit.wordIndexInLine,
            charStart: hit.charStart,
            charEnd: hit.charEnd,
            charIndex: hit.charIndex,
            isAyahEnd: hit.isAyahEnd,
            isUnnumberedFatihaBasmala: hit.isUnnumberedFatihaBasmala,
            unitKey: hit.unitKey,
            rect: MushafRect(x: hit.rect.x, y: hit.rect.y, width: hit.rect.width, height: hit.rect.height)
        )
    }

    public func selectVerseUnitsInRange(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        startWordId: UInt32,
        currentWordId: UInt32?
    ) -> VerseUnitSelectionModel? {
        guard let sel = try? rustEngine.rawEngine.selectVerseUnitsInRange(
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

    public func selectVerseUnitsByPoints(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        page: UInt16,
        viewportWidth: Float,
        viewportHeight: Float,
        startX: Float,
        startY: Float,
        currentX: Float,
        currentY: Float
    ) -> VerseUnitSelectionModel? {
        guard let sel = try? rustEngine.rawEngine.selectVerseUnitsByPoints(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            pageNumber: page,
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight,
            startX: startX,
            startY: startY,
            currentX: currentX,
            currentY: currentY
        ) else {
            return nil
        }
        return Self.mapVerseUnitSelection(sel)
    }

    public func getVerseByVersePageRange(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        startPage: UInt16,
        endPage: UInt16,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> [ReadingPageProjectionModel] {
        getVerseByVersePageRange(
            script: script,
            rewayah: rewayah,
            startPage: startPage,
            endPage: endPage,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled,
            canceller: nil
        )
    }

    public func getVerseByVersePageRange(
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
        let numbering: BayaanFFI.NumberingSystem = rustEngine.currentLanguage() == .ar ? .arab : .latn
        guard let pages = try? rustEngine.rawEngine.getVerseByVersePageRange(
            script: Self.toFfiScript(script),
            rewayah: Self.toFfiRewayah(rewayah),
            startPage: startPage,
            endPage: endPage,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled,
            numbering: numbering,
            cancel: token
        ) else {
            return []
        }
        return pages.map { ffi in
            mapReadingPageProjection(ffi, script: script, rewayah: rewayah)
        }
    }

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

    // MARK: - M2 Separate 'similar' & 'phrases', Word Study 'words'/'books', Readings & Roots

    public func getSimilarVerseMatches(verseKey: BayaanCoreModels.VerseKey, minScore: UInt16) -> [SimilarVerseMatchModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let matches = try? rustEngine.rawEngine.studySimilarVerses(verseKey: ffiKey, minScore: minScore) else {
            return []
        }
        return matches.map(Self.mapSimilarMatch)
    }

    public func getSharedPhrases(verseKey: BayaanCoreModels.VerseKey) -> [SharedPhraseGroupModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let groups = try? rustEngine.rawEngine.studySharedPhrases(verseKey: ffiKey) else {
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

    public func getMushafWordSlots(
        verseKey: BayaanCoreModels.VerseKey,
        rewayah: BayaanCoreModels.RewayahId
    ) -> [SharedPhraseText.Slot] {
        let words = try? rustEngine.rawEngine.mushafVerseWords(
            script: .madani1421,
            rewayah: Self.toFfiRewayah(rewayah),
            verseKey: BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        )
        return (words ?? []).map { SharedPhraseText.Slot(position: $0.position, text: $0.text) }
    }

    public func hasSimilarVerses(verseKey: BayaanCoreModels.VerseKey) -> Bool {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        return (try? rustEngine.rawEngine.studyHasSimilarVerses(verseKey: ffiKey)) ?? false
    }

    public func hasSharedPhrases(verseKey: BayaanCoreModels.VerseKey) -> Bool {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        return (try? rustEngine.rawEngine.studyHasSharedPhrases(verseKey: ffiKey)) ?? false
    }

    public func getIrabBooks() -> [IrabBookInfoModel] {
        guard let books = try? rustEngine.rawEngine.irabBooks() else { return [] }
        return books.map { IrabBookInfoModel(id: $0.id, nameAr: $0.nameAr, authorAr: $0.authorAr) }
    }

    public func getIrabBookPassages(verseKeys: [BayaanCoreModels.VerseKey]) -> [IrabBookPassagesModel] {
        let ffiKeys = verseKeys.map { BayaanFFI.VerseKey(surah: $0.surah, ayah: $0.ayah) }
        guard let list = try? rustEngine.rawEngine.irabBookPassagesForVerses(verseKeys: ffiKeys) else {
            return []
        }
        return list.map(Self.mapIrabBookPassages)
    }

    public func getGharibSources() -> [WordStudySourceModel] {
        guard let sources = try? rustEngine.rawEngine.gharibSources() else { return [] }
        return sources.map(Self.mapWordStudySource)
    }

    public func getRasmSources() -> [WordStudySourceModel] {
        guard let sources = try? rustEngine.rawEngine.rasmSources() else { return [] }
        return sources.map(Self.mapWordStudySource)
    }

    public func getVerseReadings(verseKey: BayaanCoreModels.VerseKey) -> [WordReadingSlotModel] {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let slots = try? rustEngine.rawEngine.mushafVerseReadings(verseKey: ffiKey) else {
            return []
        }
        return slots.map(Self.mapWordReadingSlot)
    }

    public func getVerseTransliteration(verseKey: BayaanCoreModels.VerseKey) -> String {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        return (try? rustEngine.rawEngine.getVerseTransliteration(verseKey: ffiKey)) ?? ""
    }

    public func getWordStudyWordsTab(
        verseKey: BayaanCoreModels.VerseKey,
        language: BayaanCoreModels.LanguageCode?
    ) -> WordStudyWordsTabModel {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        let ffiLang = language.map(Self.toFfiLanguage)
        guard let tab = try? rustEngine.rawEngine.getWordStudyWordsTab(verseKey: ffiKey, language: ffiLang) else {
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

    public func getWordStudyBooksTab(verseKeys: [BayaanCoreModels.VerseKey]) -> WordStudyBooksTabModel {
        let ffiKeys = verseKeys.map { BayaanFFI.VerseKey(surah: $0.surah, ayah: $0.ayah) }
        guard let tab = try? rustEngine.rawEngine.getWordStudyBooksTab(verseKeys: ffiKeys) else {
            return WordStudyBooksTabModel(verseKeys: verseKeys, books: [])
        }
        return WordStudyBooksTabModel(
            verseKeys: tab.verseKeys.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
            books: tab.books.map(Self.mapIrabBookPassages)
        )
    }

    public func searchAllRoots(query: String?) -> [QuranRootModel] {
        guard let all = try? rustEngine.rawEngine.searchAllRoots() else { return [] }
        let trimmed = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let filtered = trimmed.isEmpty ? all : all.filter { $0.root.contains(trimmed) }
        return filtered.map { QuranRootModel(id: $0.id, root: $0.root, words: $0.words, ayahs: $0.ayahs) }
    }

    public func searchRootLemmas(rootId: UInt32) -> [QuranRootLemmaModel] {
        guard let lemmas = try? rustEngine.rawEngine.searchRootLemmas(rootId: rootId) else { return [] }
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

    public func searchRootById(rootId: UInt32, lemmaId: UInt32?) -> RootSearchHitsModel? {
        guard let ffi = try? rustEngine.rawEngine.searchRootById(rootId: rootId, lemmaId: lemmaId) else {
            return nil
        }
        return mapRootSearchHits(ffi)
    }

    public func searchRoot(rootText: String) -> RootSearchHitsModel? {
        guard let ffi = try? rustEngine.rawEngine.searchRoot(rootText: rootText) else {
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
            return BayaanCoreModels.SearchHit(
                verseKey: vk,
                arabicSnippet: h.snippet ?? "",
                translationSnippet: "",
                // Not read on the root screen, and one root can have well over a thousand hits.
                pageNumber: 1,
                score: h.score,
                matches: h.matches.map {
                    BayaanCoreModels.SearchMatchSpanModel(position: $0.position, length: $0.length)
                }
            )
        }
        return RootSearchHitsModel(root: root, lemmas: lemmas, hits: hits)
    }

    private func mapReadingPageProjection(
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

    private func mapTajweedSpan(_ span: BayaanFFI.FfiTajweedSpan) -> LineTajweedSpanModel {
        let meta = tajweedRulesById[span.ruleId]
        let ruleKey = meta?.key ?? "rule_\(span.ruleId)"
        let colorHex = meta?.colorHex ?? String(format: "#%06X", span.colorArgb & 0x00FF_FFFF)
        return LineTajweedSpanModel(
            ruleKey: ruleKey,
            colorHex: colorHex,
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
                tajweedSpans: line.tajweedSpans.map(mapTajweedSpan)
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

    private static func toFfiRenderer(_ renderer: BayaanCoreModels.MushafRenderer) -> BayaanFFI.MushafRenderer {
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

    private static func toFfiScript(_ script: BayaanCoreModels.MushafScript) -> BayaanFFI.MushafScript {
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

    private static func toFfiRewayah(_ rewayah: BayaanCoreModels.RewayahId) -> BayaanFFI.RewayahId {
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

    private static func fromFfiRewayah(_ rewayah: BayaanFFI.RewayahId) -> BayaanCoreModels.RewayahId {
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

    private static func toFfiLanguage(_ lang: BayaanCoreModels.LanguageCode) -> BayaanFFI.LanguageCode {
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
            authorEn: s.authorEn.isEmpty ? s.authorAr : s.authorEn,
            viaAr: s.viaAr,
            viaEn: s.viaEn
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

extension LiveRustMushafStudyDataSource: VerseTextAllahNameSource {
    public func allahNameSpans(inText text: String) -> [BayaanCoreModels.AllahNameSpanModel] {
        rustEngine.allahNameSpans(in: text)
    }
}

extension LiveRustMushafStudyDataSource: ReadableWordReadingsSource {
    public func readableVerseReadings(verseKey: BayaanCoreModels.VerseKey) -> [WordReadingSlotModel]? {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let slots = try? rustEngine.rawEngine.mushafVerseReadings(verseKey: ffiKey) else { return nil }
        // An unopened mushaf database answers an empty list instead of an error.
        if slots.isEmpty,
           ((try? rustEngine.rawEngine.mushafVerseWords(script: .madani1421, rewayah: .hafs, verseKey: ffiKey)) ?? [])
               .isEmpty
        {
            return nil
        }
        return slots.map(Self.mapWordReadingSlot)
    }
}
