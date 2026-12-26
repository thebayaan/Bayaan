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

    struct WordCoordKey: Hashable {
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

    public func takeWordStates() -> [HifzWordState] {
        lock.withLock {
            guard let engine = rustEngine else { return [] }
            do {
                let states = try engine.takeWordStates()
                return states.map { Self.mapWordState($0, passageLookup: passageTextByCoord) }
            } catch {
                recordErrorLocked("takeWordStates", error: error)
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

    public func setPageHint(hint: BayaanCoreModels.VerseKey?, pageAyat: [BayaanCoreModels.VerseKey]) {
        lock.withLock {
            guard let engine = rustEngine else { return }
            let ffiPageAyat = pageAyat.map { BayaanFFI.FfiHifzVerseRef(surah: $0.surah, ayah: $0.ayah) }
            do {
                try engine.setPageHint(hintSurah: hint?.surah, hintAyah: hint?.ayah, pageAyat: ffiPageAyat)
            } catch {
                recordErrorLocked("setPageHint", error: error)
            }
        }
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
}
