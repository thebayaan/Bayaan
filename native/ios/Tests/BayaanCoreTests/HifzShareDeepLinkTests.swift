import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import CoreGraphics
import Foundation
import ImageIO
import XCTest

// MARK: - Live Rust Adapters for BayaanCoreTests (Zero Swift Fallbacks)

private final class TestLiveRustHifzBackend: HifzEngineBackend, @unchecked Sendable {
    private struct WordCoordKey: Hashable {
        let surah: UInt16
        let ayah: UInt16
        let wordInAyah: UInt16
    }

    private let lock = NSLock()
    private var engine: BayaanFFI.FfiHifzEngine
    private var passage: [HifzPassageWord] = []
    private var passageLookup: [WordCoordKey: String] = [:]
    private(set) var lastEnableSecondLook: Bool? = nil
    private(set) var lastCheckMistakes: Bool? = nil

    init(refBytes: Data) throws {
        self.engine = try BayaanFFI.FfiHifzEngine.newFromRefBytes(bytes: refBytes)
    }

    var rawEngine: BayaanFFI.FfiHifzEngine {
        lock.withLock { engine }
    }

    func referenceResidentBytes() -> UInt64 {
        lock.withLock { engine.referenceResidentBytes() }
    }

    func loadReference(path: String) -> Bool { true }

    @discardableResult
    func loadReference(bytes: Data) -> Bool {
        lock.withLock {
            guard let next = try? BayaanFFI.FfiHifzEngine.newFromRefBytes(bytes: bytes) else { return false }
            engine = next
            return true
        }
    }

    @discardableResult
    func loadSecondLookAlternatives(json: String) -> UInt32 {
        lock.withLock { (try? engine.loadSecondLookAlternativesJson(json: json)) ?? 0 }
    }

    @discardableResult
    func loadFollowerConstants(v1ConstantsJson: String, followerConstantsNplJson: String) -> Bool {
        lock.withLock {
            (try? engine.loadFollowerConstantsJson(
                v1ConstantsJson: v1ConstantsJson,
                followerConstantsNplJson: followerConstantsNplJson
            )) != nil
        }
    }

    func startFollowSessionV1(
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

    func startFollowSessionV1(
        passageWords: [HifzPassageWord],
        hideText: Bool,
        enableSecondLook: Bool,
        checkMistakes: Bool
    ) -> [HifzWordState] {
        lock.withLock {
            self.passage = passageWords
            self.lastEnableSecondLook = enableSecondLook
            self.lastCheckMistakes = checkMistakes
            var lookup: [WordCoordKey: String] = [:]
            for w in passageWords {
                lookup[WordCoordKey(surah: w.surah, ayah: w.ayah, wordInAyah: w.wordInAyah)] = w.arabicText
            }
            self.passageLookup = lookup
            guard let first = passageWords.first, let last = passageWords.last else { return [] }
            let states = (try? engine.startFollowSessionV1(
                fromSurah: first.surah,
                fromAyah: first.ayah,
                toSurah: last.surah,
                toAyah: last.ayah,
                hideText: hideText,
                enableSecondLook: enableSecondLook,
                checkMistakes: checkMistakes
            )) ?? []
            return states.map { mapWord($0) }
        }
    }

    func startFreeFollowSessionV1(
        hint: BayaanCoreModels.VerseKey?,
        pageAyat: [BayaanCoreModels.VerseKey],
        hideText: Bool,
        enableSecondLook: Bool,
        checkMistakes: Bool
    ) -> [HifzWordState] {
        lock.withLock {
            self.passage = []
            self.passageLookup = [:]
            self.lastEnableSecondLook = enableSecondLook
            self.lastCheckMistakes = checkMistakes
            let ffiAyat = pageAyat.map { BayaanFFI.FfiHifzVerseRef(surah: $0.surah, ayah: $0.ayah) }
            let states = (try? engine.startFreeFollowSessionV1(
                hintSurah: hint?.surah,
                hintAyah: hint?.ayah,
                pageAyat: ffiAyat,
                hideText: hideText,
                enableSecondLook: enableSecondLook,
                checkMistakes: checkMistakes
            )) ?? []
            return states.map { mapWord($0) }
        }
    }

    func isFollowLocked() -> Bool {
        lock.withLock { (try? engine.isFollowLocked()) ?? false }
    }

    func followSnapshot() -> [HifzWordState] {
        lock.withLock {
            let states = (try? engine.snapshot()) ?? []
            return states.map { mapWord($0) }
        }
    }

    func feedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe {
        lock.withLock {
            guard let step = try? engine.feedPcmChunkLe(pcmI16Le: pcmI16Le) else { return HifzPcmStepLe() }
            return mapPcmStep(step)
        }
    }

    func feedPcmChunkLe(_ pcmI16Le: Data, nowMs: UInt64) -> HifzPcmStepLe {
        lock.withLock {
            guard let step = try? engine.feedPcmChunkLeAt(pcmI16Le: pcmI16Le, nowMs: nowMs) else { return HifzPcmStepLe() }
            return mapPcmStep(step)
        }
    }

    func drainTailWindows() -> HifzTailWindows {
        lock.withLock {
            guard let tail = try? engine.drainTailWindows() else { return HifzTailWindows() }
            return HifzTailWindows(fbankWindowsF32Le: tail.fbankWindowsF32Le, windowCount: Int(tail.windowCount))
        }
    }

    func feedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> HifzStepDiffLe {
        lock.withLock {
            guard let diff = try? engine.feedCtcLogitsLe(logitsF32Le: logitsF32Le, frames: frames, vocab: vocab) else {
                return HifzStepDiffLe()
            }
            return mapDiffLe(diff)
        }
    }

    func feedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32, nowMs: UInt64) -> HifzStepDiffLe {
        lock.withLock {
            guard let diff = try? engine.feedCtcLogitsLeAt(logitsF32Le: logitsF32Le, frames: frames, vocab: vocab, nowMs: nowMs) else {
                return HifzStepDiffLe()
            }
            return mapDiffLe(diff)
        }
    }

    func feedRecognizedText(_ arabicText: String) -> HifzStepDiffLe {
        lock.withLock {
            guard let diff = try? engine.feedRecognizedText(arabicText: arabicText) else {
                return HifzStepDiffLe()
            }
            return mapDiffLegacy(diff)
        }
    }

    func submitJudgeLogitsStepLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32) -> HifzJudgeStep {
        lock.withLock {
            guard let step = try? engine.submitJudgeLogitsStepLe(
                wordIndex: wordIndex,
                logProbsF32Le: logProbsF32Le,
                frames: frames
            ) else {
                return HifzJudgeStep()
            }
            let ans: HifzJudgeAnswer = switch step.answer {
            case .fits: .fits
            case .wrong: .wrong
            case .absent: .absent
            case .neither: .neither
            }
            return HifzJudgeStep(
                diff: mapDiffLe(step.diff),
                answer: ans,
                perLetter: step.perLetter,
                startFrame: step.startFrame,
                endFrame: step.endFrame,
                paddedRequest: step.paddedRequest.map(mapJudgeReq)
            )
        }
    }

    func submitJudgeLogitsStepLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32, nowMs: UInt64) -> HifzJudgeStep {
        lock.withLock {
            guard let step = try? engine.submitJudgeLogitsStepLeAt(
                wordIndex: wordIndex,
                logProbsF32Le: logProbsF32Le,
                frames: frames,
                nowMs: nowMs
            ) else {
                return HifzJudgeStep()
            }
            let ans: HifzJudgeAnswer = switch step.answer {
            case .fits: .fits
            case .wrong: .wrong
            case .absent: .absent
            case .neither: .neither
            }
            return HifzJudgeStep(
                diff: mapDiffLe(step.diff),
                answer: ans,
                perLetter: step.perLetter,
                startFrame: step.startFrame,
                endFrame: step.endFrame,
                paddedRequest: step.paddedRequest.map(mapJudgeReq)
            )
        }
    }

    func submitJudgeLogitsStepForCheckLe(
        wordIndex: UInt32,
        checkId: UInt64,
        isAdded: Bool,
        logProbsF32Le: Data,
        frames: UInt32,
        nowMs: UInt64
    ) -> HifzJudgeStep {
        lock.withLock {
            guard let step = try? engine.submitJudgeLogitsStepForCheckLe(
                wordIndex: wordIndex,
                checkId: checkId,
                isAdded: isAdded,
                logProbsF32Le: logProbsF32Le,
                frames: frames,
                nowMs: nowMs
            ) else {
                return HifzJudgeStep()
            }
            let ans: HifzJudgeAnswer = switch step.answer {
            case .fits: .fits
            case .wrong: .wrong
            case .absent: .absent
            case .neither: .neither
            }
            return HifzJudgeStep(
                diff: mapDiffLe(step.diff),
                answer: ans,
                perLetter: step.perLetter,
                startFrame: step.startFrame,
                endFrame: step.endFrame,
                paddedRequest: step.paddedRequest.map(mapJudgeReq)
            )
        }
    }

    func submitPaddedJudgeLogitsLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32) -> HifzStepDiffLe {
        lock.withLock {
            guard let diff = try? engine.submitPaddedJudgeLogitsLe(
                wordIndex: wordIndex,
                logProbsF32Le: logProbsF32Le,
                frames: frames
            ) else {
                return HifzStepDiffLe()
            }
            return mapDiffLe(diff)
        }
    }

    func submitPaddedJudgeLogitsForCheckLe(
        wordIndex: UInt32,
        checkId: UInt64,
        logProbsF32Le: Data,
        frames: UInt32
    ) -> HifzStepDiffLe {
        lock.withLock {
            guard let diff = try? engine.submitPaddedJudgeLogitsForCheckLe(
                wordIndex: wordIndex,
                checkId: checkId,
                logProbsF32Le: logProbsF32Le,
                frames: frames
            ) else {
                return HifzStepDiffLe()
            }
            return mapDiffLe(diff)
        }
    }

    func judgeFailOpenLe(wordIndex: UInt32) -> HifzStepDiffLe {
        lock.withLock {
            guard let diff = try? engine.judgeFailOpenLe(wordIndex: wordIndex) else { return HifzStepDiffLe() }
            return mapDiffLe(diff)
        }
    }

    func judgeFailOpenForCheckLe(wordIndex: UInt32, checkId: UInt64, isAdded: Bool) -> HifzStepDiffLe {
        lock.withLock {
            guard let diff = try? engine.judgeFailOpenForCheckLe(
                wordIndex: wordIndex,
                checkId: checkId,
                isAdded: isAdded
            ) else {
                return HifzStepDiffLe()
            }
            return mapDiffLe(diff)
        }
    }

    func tickJudgeTimeoutsLe(elapsedMs: UInt64) -> HifzStepDiffLe {
        lock.withLock {
            guard let diff = try? engine.tickJudgeTimeoutsLe(elapsedMs: elapsedMs) else { return HifzStepDiffLe() }
            return mapDiffLe(diff)
        }
    }

    func failOpenAllPendingJudgesLe() -> HifzStepDiffLe {
        lock.withLock {
            guard let diff = try? engine.failOpenAllPendingJudgesLe() else { return HifzStepDiffLe() }
            return mapDiffLe(diff)
        }
    }

    func judgeStats() -> HifzJudgeStats {
        lock.withLock {
            guard let s = try? engine.judgeStats() else { return HifzJudgeStats() }
            return HifzJudgeStats(
                wakes: s.wakes,
                firstPasses: s.firstPasses,
                paddedLooks: s.paddedLooks,
                shown: s.shown,
                cancelled: s.cancelled,
                failedOpen: s.failedOpen,
                timeouts: s.timeouts,
                droppedQueueFull: s.droppedQueueFull,
                pendingCount: s.pendingCount
            )
        }
    }

    func setHideText(_ hidden: Bool) -> [HifzWordState] {
        lock.withLock { (try? engine.setHideText(hidden: hidden).map(mapWord)) ?? [] }
    }

    func peekNextWord() -> [HifzWordState] {
        lock.withLock { (try? engine.peekNextWord().map(mapWord)) ?? [] }
    }

    func peekNextAyah() -> [HifzWordState] {
        lock.withLock { (try? engine.peekNextAyah().map(mapWord)) ?? [] }
    }

    func revealedThrough() -> HifzRevealedThrough? {
        lock.withLock {
            guard let r = try? engine.revealedThrough() else { return nil }
            return HifzRevealedThrough(surah: r.surah, ayah: r.ayah, position: r.position)
        }
    }

    func isWordRevealed(surah: UInt16, ayah: UInt16, position1Based: UInt16) -> Bool {
        lock.withLock {
            (try? engine.isWordRevealed(surah: surah, ayah: ayah, position1based: position1Based)) ?? true
        }
    }

    func activeMarks() -> [HifzWordMark] {
        lock.withLock { (try? engine.activeMarks().map(mapMark)) ?? [] }
    }

    func dismissMistake(wordIndex: UInt32) -> HifzStepDiffLe {
        lock.withLock {
            guard let diff = try? engine.dismissMistake(wordIndex: wordIndex) else { return HifzStepDiffLe() }
            return mapDiffLe(diff)
        }
    }

    func dismissMistake(wordIndex: UInt32, added: Bool) -> HifzStepDiffLe {
        lock.withLock {
            guard let diff = try? engine.dismissMistakeWithKind(wordIndex: wordIndex, added: added) else {
                return HifzStepDiffLe()
            }
            return mapDiffLe(diff)
        }
    }

    func dismissedMistakes() -> [HifzMistakeEntry] {
        lock.withLock { (try? engine.dismissedMistakes().map(mapMistake)) ?? [] }
    }

    func setCurrentMushafPage(_ page: UInt16) {
        lock.withLock { try? engine.setCurrentMushafPage(page: page) }
    }

    func checkAutoPageTurn(script: BayaanCoreModels.MushafScript) -> HifzAutoPageTurn? {
        lock.withLock {
            guard let turn = try? engine.checkAutoPageTurn(script: .madani1421) else { return nil }
            return HifzAutoPageTurn(
                fromPage: turn.fromPage,
                toPage: turn.toPage,
                surah: turn.surah,
                ayah: turn.ayah,
                wordInAyah: turn.wordInAyah
            )
        }
    }

    func identicalAyatOf(surah: UInt16, ayah: UInt16) -> [BayaanCoreModels.VerseKey] {
        lock.withLock {
            engine.identicalAyatOf(surah: surah, ayah: ayah).map {
                BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah)
            }
        }
    }

    func markAtChar(spans: [HifzLineWordCharSpan], charIndex: UInt32, marks: [HifzWordMark]) -> HifzWordMark? {
        let ffiSpans = spans.map {
            BayaanFFI.FfiHifzLineWordCharSpan(
                startChar: $0.startChar,
                wordEndChar: $0.wordEndChar,
                surah: $0.surah,
                ayah: $0.ayah,
                wordPosition1based: $0.wordPosition1Based
            )
        }
        let ffiMarks = marks.map { m -> BayaanFFI.FfiHifzWordMark in
            let k: BayaanFFI.FfiHifzWordMarkKind = switch m.kind {
            case .missed: .missed
            case .wrong: .wrong
            case .added: .added
            }
            let st: BayaanFFI.FfiHifzWordMarkStatus = switch m.status {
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
                kind: k,
                status: st,
                sinceMs: m.sinceMs
            )
        }
        return BayaanFFI.hifzMarkAtChar(spans: ffiSpans, charIndex: charIndex, marks: ffiMarks).map(mapMark)
    }

    func finishSessionLe() -> HifzStepDiffLe {
        lock.withLock {
            guard let diff = try? engine.finishSessionLe() else { return HifzStepDiffLe() }
            return mapDiffLe(diff)
        }
    }

    func onInterruptionBegan(nowMs: UInt64) -> Bool {
        lock.withLock { (try? engine.onInterruptionBegan(nowMs: nowMs)) ?? false }
    }

    func onInterruptionEnded(nowMs: UInt64, micResumed: Bool) -> HifzStopReason? {
        lock.withLock {
            guard let r = try? engine.onInterruptionEnded(nowMs: nowMs, micResumed: micResumed) else { return nil }
            return mapStopReason(r)
        }
    }

    func holdSession() -> Bool {
        lock.withLock { (try? engine.holdSession()) ?? false }
    }

    func releaseSession(nowMs: UInt64) -> Bool {
        lock.withLock { (try? engine.releaseSession(nowMs: nowMs)) ?? false }
    }

    func checkWatchdog(nowMs: UInt64) -> HifzStopReason? {
        lock.withLock {
            guard let r = try? engine.checkWatchdog(nowMs: nowMs) else { return nil }
            return mapStopReason(r)
        }
    }

    func sessionLifecycleState() -> HifzLifecycleState {
        lock.withLock {
            guard let st = try? engine.sessionLifecycleState() else { return .idle }
            switch st {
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
    }

    func startIdentifySession(
        hintSurah: UInt16?,
        hintAyah: UInt16?,
        timeoutMs: UInt64,
        engineVersion: TilawaEngineVersion
    ) -> Bool {
        lock.withLock {
            let cfg = BayaanFFI.FfiIdentifyConfig(
                hintSurah: hintSurah,
                hintAyah: hintAyah,
                timeoutMs: timeoutMs,
                engineVersion: engineVersion == .v0 ? .v0 : .v1
            )
            return (try? engine.startIdentifySession(config: cfg)) != nil
        }
    }

    func identifyFeedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe {
        lock.withLock {
            guard let step = try? engine.identifyFeedPcmChunkLe(pcmI16Le: pcmI16Le) else { return HifzPcmStepLe() }
            return mapPcmStep(step)
        }
    }

    func identifyFeedPcmChunkLe(_ pcmI16Le: Data, nowMs: UInt64) -> HifzPcmStepLe {
        lock.withLock {
            guard let step = try? engine.identifyFeedPcmChunkLeAt(pcmI16Le: pcmI16Le, nowMs: nowMs) else { return HifzPcmStepLe() }
            return mapPcmStep(step)
        }
    }

    func identifyDrainTailWindows() -> HifzTailWindows {
        lock.withLock {
            guard let tail = try? engine.identifyDrainTailWindows() else { return HifzTailWindows() }
            return HifzTailWindows(fbankWindowsF32Le: tail.fbankWindowsF32Le, windowCount: Int(tail.windowCount))
        }
    }

    func identifyFeedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> IdentifyUpdateModel {
        lock.withLock {
            guard let u = try? engine.identifyFeedCtcLogitsLe(logitsF32Le: logitsF32Le, frames: frames, vocab: vocab) else {
                return IdentifyUpdateModel()
            }
            return IdentifyUpdateModel(
                status: mapIdentifyStatus(u.status),
                verseCandidates: u.verseCandidates.map {
                    IdentifyCandidateModel(
                        surah: $0.surah,
                        ayah: $0.ayah,
                        confidence: $0.confidence,
                        matchedWords: $0.matchedWords,
                        totalWords: $0.totalWords,
                        twins: $0.twins.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) }
                    )
                },
                wordProgress: u.wordProgress.map {
                    IdentifyWordProgressModel(
                        surah: $0.surah,
                        ayah: $0.ayah,
                        wordIndex: $0.wordIndex,
                        totalWords: $0.totalWords,
                        matchedIndices: $0.matchedIndices
                    )
                },
                matched: u.matched.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
                current: u.current.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
                twins: u.twins.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
                elapsedMs: u.elapsedMs
            )
        }
    }

    func finishIdentifySession() -> IdentifySummaryModel {
        lock.withLock {
            guard let s = try? engine.finishIdentifySession() else { return IdentifySummaryModel() }
            return IdentifySummaryModel(
                status: mapIdentifyStatus(s.status),
                matched: s.matched.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
                current: s.current.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
                twins: s.twins.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
                candidates: [],
                recitedAyat: s.recitedAyat.map { RecitationTakeAyahModel(surah: $0.surah, ayah: $0.ayah, confidence: Double($0.confidence)) },
                timeToMatchMs: s.timeToMatchMs,
                listenedMs: s.listenedMs,
                engineVersion: s.engineVersion == .v0 ? .v0 : .v1
            )
        }
    }

    func startPracticeSession(target: PracticeTargetModel) -> [HifzWordState] {
        lock.withLock {
            let ffiTarget = BayaanFFI.FfiPracticeTarget(
                fromSurah: target.fromSurah,
                fromAyah: target.fromAyah,
                toSurah: target.toSurah,
                toAyah: target.toAyah,
                mode: target.mode == .correction ? .correction : .tracking,
                accept: target.accept.map { BayaanFFI.FfiHifzVerseRef(surah: $0.surah, ayah: $0.ayah) },
                timeoutMs: target.timeoutMs,
                dismissedFlagKeys: target.dismissedFlagKeys,
                engineVersion: target.engineVersion == .v0 ? .v0 : .v1
            )
            return (try? engine.startPracticeSession(target: ffiTarget).map(mapWord)) ?? []
        }
    }

    func practiceFeedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe {
        lock.withLock {
            guard let step = try? engine.practiceFeedPcmChunkLe(pcmI16Le: pcmI16Le) else { return HifzPcmStepLe() }
            return mapPcmStep(step)
        }
    }

    func practiceFeedPcmChunkLe(_ pcmI16Le: Data, nowMs: UInt64) -> HifzPcmStepLe {
        lock.withLock {
            guard let step = try? engine.practiceFeedPcmChunkLeAt(pcmI16Le: pcmI16Le, nowMs: nowMs) else { return HifzPcmStepLe() }
            return mapPcmStep(step)
        }
    }

    func practiceDrainTailWindows() -> HifzTailWindows {
        lock.withLock {
            guard let tail = try? engine.practiceDrainTailWindows() else { return HifzTailWindows() }
            return HifzTailWindows(fbankWindowsF32Le: tail.fbankWindowsF32Le, windowCount: Int(tail.windowCount))
        }
    }

    func practiceFeedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> PracticeUpdateModel {
        lock.withLock {
            guard let u = try? engine.practiceFeedCtcLogitsLe(logitsF32Le: logitsF32Le, frames: frames, vocab: vocab) else {
                return PracticeUpdateModel()
            }
            return PracticeUpdateModel(
                wordUpdates: u.wordUpdates.map(mapWord),
                current: u.current.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) },
                wordProgress: nil,
                verseMatches: u.verseMatches.map { RecitationTakeAyahModel(surah: $0.surah, ayah: $0.ayah, confidence: Double($0.confidence)) },
                newFlags: [],
                attempt: u.attempt,
                completedGraceStarted: u.completedGraceStarted,
                shouldStopReason: nil,
                elapsedMs: u.elapsedMs
            )
        }
    }

    func practiceRetryAttempt() -> [HifzWordState] {
        lock.withLock { (try? engine.practiceRetryAttempt().map(mapWord)) ?? [] }
    }

    func retryPracticeAttempt() -> (words: [HifzWordState], attempt: UInt32)? {
        lock.withLock {
            guard let words = try? engine.practiceRetryAttempt().map(mapWord) else { return nil }
            let attempt = (try? engine.practiceAttempt()) ?? 1
            return (words, max(1, attempt))
        }
    }

    func practiceAttempt() -> UInt32? {
        lock.withLock { try? engine.practiceAttempt() }
    }

    func finishPracticeSession() -> PracticeSummaryModel {
        lock.withLock {
            guard let s = try? engine.finishPracticeSession() else { return PracticeSummaryModel() }
            let outcome: PracticeOutcomeKind = switch s.outcome {
            case .clean: .clean
            case .flagged: .flagged
            case .partial: .partial
            case .other: .other
            case .nothing: .nothing
            }
            return PracticeSummaryModel(
                outcome: outcome,
                flags: [],
                recited: s.recited.map { RecitationTakeAyahModel(surah: $0.surah, ayah: $0.ayah, confidence: Double($0.confidence)) },
                attempt: s.attempt,
                totalWords: s.totalWords,
                correctWords: s.correctWords,
                accuracyPercent: s.accuracyPercent,
                listenedMs: s.listenedMs,
                engineVersion: s.engineVersion == .v0 ? .v0 : .v1
            )
        }
    }

    // Mappers
    private func mapWord(_ w: BayaanFFI.FfiHifzWordState) -> HifzWordState {
        let idx = Int(w.index)
        let key = WordCoordKey(surah: w.surah, ayah: w.ayah, wordInAyah: w.wordInAyah)
        let text = passageLookup[key] ?? ""
        let status: HifzWordStatus = switch w.status {
        case .pending: .pending
        case .revealed: .revealed
        case .current: .current
        case .mistake: .mistake
        case .skipped: .skipped
        }
        let visibility: HifzWordVisibility = switch w.visibility {
        case .visible: .visible
        case .hidden: .hidden
        case .blurred: .blurred
        }
        return HifzWordState(index: idx, surah: w.surah, ayah: w.ayah, wordInAyah: w.wordInAyah, arabicText: text, status: status, visibility: visibility, peeked: w.peeked)
    }

    private func mapMistake(_ m: BayaanFFI.FfiHifzMistakeLogEntry) -> HifzMistakeEntry {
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

    private func mapJudgeReq(_ r: BayaanFFI.FfiHifzJudgeRequestLe) -> HifzJudgeRequestLe {
        HifzJudgeRequestLe(
            pass: r.pass == .paddedWord ? .paddedWord : .firstPass,
            wordIndex: Int(r.wordIndex),
            surah: r.surah,
            ayah: r.ayah,
            wordInAyah: r.wordInAyah,
            fbankF32Le: r.fbankF32Le,
            fbankFrames: Int(r.fbankFrames),
            timeoutMs: r.timeoutMs,
            checkId: r.checkId,
            isAdded: r.isAdded
        )
    }

    private func mapPcmStep(_ step: BayaanFFI.FfiHifzPcmStepLe) -> HifzPcmStepLe {
        HifzPcmStepLe(
            level: step.level,
            isSpeech: step.isSpeech,
            snrDb: step.snrDb,
            fbankWindowsF32Le: step.fbankWindowsF32Le,
            windowCount: Int(step.windowCount),
            wordUpdates: step.wordUpdates.map(mapWord),
            judgeRequests: step.judgeRequests.map(mapJudgeReq)
        )
    }

    private func mapSummary(_ s: BayaanFFI.FfiHifzSessionSummary) -> HifzSessionSummary {
        HifzSessionSummary(
            totalWords: Int(s.totalWords),
            attempted: Int(s.attempted),
            correct: Int(s.correct),
            wrong: Int(s.wrong),
            skipped: Int(s.skipped),
            peeks: Int(s.peeks),
            accuracyPercent: s.accuracyPercent,
            progress: s.progress,
            ayahs: s.ayahs.map { HifzAyahSummary(surah: $0.surah, ayah: $0.ayah, words: Int($0.words), correct: Int($0.correct), mistakes: Int($0.mistakes), peeked: Int($0.peeked)) },
            mistakeLog: s.mistakeLog.map(mapMistake)
        )
    }

    private func mapDiffLe(_ diff: BayaanFFI.FfiHifzStepDiffLe) -> HifzStepDiffLe {
        HifzStepDiffLe(
            wordUpdates: diff.wordUpdates.map(mapWord),
            newMistakes: diff.newMistakes.map(mapMistake),
            judgeRequests: diff.judgeRequests.map(mapJudgeReq),
            restartedAt: diff.restartedAt.map { Int($0) },
            summary: mapSummary(diff.summary)
        )
    }

    private func mapDiffLegacy(_ diff: BayaanFFI.FfiHifzStepDiff) -> HifzStepDiffLe {
        HifzStepDiffLe(
            wordUpdates: diff.wordUpdates.map(mapWord),
            newMistakes: diff.newMistakes.map(mapMistake),
            judgeRequests: [],
            restartedAt: diff.restartedAt.map { Int($0) },
            summary: mapSummary(diff.summary)
        )
    }

    private func mapMark(_ m: BayaanFFI.FfiHifzWordMark) -> HifzWordMark {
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
        return HifzWordMark(surah: m.surah, ayah: m.ayah, word: m.word, totalWords: m.totalWords, kind: kind, status: status, sinceMs: m.sinceMs)
    }

    private func mapStopReason(_ r: BayaanFFI.FfiHifzStopReason) -> HifzStopReason {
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

    private func mapIdentifyStatus(_ s: BayaanFFI.FfiIdentifyStatus) -> IdentifyStatusKind {
        switch s {
        case .listening: return .listening
        case .found: return .found
        case .notFound: return .notFound
        case .stopped: return .stopped
        }
    }
}

/// Dual-mutex test inference backend verifying non-blocking concurrency between Tilawa and Judge mutexes.
private final class DualMutexMockInferenceBackend: RecitationInferenceBackend, @unchecked Sendable {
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

private final class MockAudioCaptureSource: AudioCaptureSource, @unchecked Sendable {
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
private final class RecordingAudioExecutionBackend: AudioExecutionBackend {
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

private final class TestRecitationLogAdapter: RecitationLogDataSource, @unchecked Sendable {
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

private struct TestLiveRustShareCardPlanner: ShareCardPlanning {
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

private final class MockArtifactDownloader: ArtifactDownloading, @unchecked Sendable {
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

// MARK: - Test Suite

final class HifzShareDeepLinkTests: XCTestCase {
    private let pngMagicHeader: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    private var iosRootURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // BayaanCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // ios
    }

    private var sampleCrossSurahRefJson: String {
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

    private func packInt16Le(_ samples: [Int16]) -> Data {
        var data = Data(capacity: samples.count * 2)
        for s in samples {
            var le = s.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        return data
    }

    private func packFloat32Le(_ values: [Float]) -> Data {
        var data = Data(capacity: values.count * 4)
        for v in values {
            var le = v.bitPattern.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        return data
    }

    private func ambientSilenceLe(ms: Int) -> Data {
        let count = (16_000 * ms) / 1_000
        return Data(repeating: 0, count: count * 2)
    }

    private func speechPcmLe(ms: Int) -> Data {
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
    private func syntheticTilawaLogitsLe(compactPhonemes: String) -> (Data, UInt32) {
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
    private func syntheticJudgeLogProbsLe(letters: String) -> (Data, UInt32) {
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

    // 1. Live Rust FfiHifzEngine Packed-LE Streaming, `drain_tail_windows`, HideText & Cross-Surah Auto-Turn
    func testLiveRustPackedLeStreamingDrainTailHideTextAndAutoPageTurn() throws {
        let engine = try BayaanFFI.FfiHifzEngine.newFromRefBytes(bytes: Data(sampleCrossSurahRefJson.utf8))
        XCTAssertGreaterThan(engine.referenceResidentBytes(), 0)

        // Load real bundled `secondLook/alternatives.json` (1,364,715 B), `v1/constants.json`, `followerConstants.npl.json`
        let dataRoot = iosRootURL.appendingPathComponent("BayaanApp/Resources/bayaan_data/data", isDirectory: true)
        let altJson = try String(contentsOf: dataRoot.appendingPathComponent("secondLook/alternatives.json"), encoding: .utf8)
        let v1Json = try String(contentsOf: dataRoot.appendingPathComponent("v1/constants.json"), encoding: .utf8)
        let nplJson = try String(contentsOf: dataRoot.appendingPathComponent("followerConstants.npl.json"), encoding: .utf8)

        let slotCount = try engine.loadSecondLookAlternativesJson(json: altJson)
        XCTAssertGreaterThan(slotCount, 70_000)
        try engine.loadFollowerConstantsJson(v1ConstantsJson: v1Json, followerConstantsNplJson: nplJson)

        // Start cross-surah follow session (1:1..=2:1) with single `hideText: true` boolean
        let snap = try engine.startFollowSessionV1(
            fromSurah: 1,
            fromAyah: 1,
            toSurah: 2,
            toAyah: 1,
            hideText: true,
            enableSecondLook: true
        )
        XCTAssertGreaterThanOrEqual(snap.count, 13)
        XCTAssertTrue(snap.allSatisfy { $0.visibility == .hidden })

        // Odd-byte packed LE PCM must return InvalidArgument (no panic!)
        XCTAssertThrowsError(try engine.feedPcmChunkLe(pcmI16Le: Data([0x01, 0x02, 0x03])))

        // Calibrate VAD noise floor with 400ms ambient silence, then feed 800ms speech + 360ms tail speech
        let quietStep = try engine.feedPcmChunkLe(pcmI16Le: ambientSilenceLe(ms: 400))
        XCTAssertEqual(quietStep.windowCount, 0)
        let pcmStep = try engine.feedPcmChunkLe(pcmI16Le: speechPcmLe(ms: 800))
        XCTAssertTrue(pcmStep.isSpeech)
        XCTAssertGreaterThan(pcmStep.windowCount, 0)
        XCTAssertEqual(pcmStep.fbankWindowsF32Le.count, Int(pcmStep.windowCount) * 45 * 80 * 4)

        _ = try engine.feedPcmChunkLe(pcmI16Le: speechPcmLe(ms: 360))

        // `drain_tail_windows` drains final ~320–450 ms and is strictly idempotent on repeat call
        let tail1 = try engine.drainTailWindows()
        XCTAssertGreaterThan(tail1.windowCount, 0)
        XCTAssertEqual(tail1.fbankWindowsF32Le.count, Int(tail1.windowCount) * 45 * 80 * 4)
        let tail2 = try engine.drainTailWindows()
        XCTAssertEqual(tail2.windowCount, 0)
        XCTAssertTrue(tail2.fbankWindowsF32Le.isEmpty)

        // Single boolean `setHideText(false)` reveals EVERY word immediately; `true` re-masks unrevealed words
        let unhidden = try engine.setHideText(hidden: false)
        XCTAssertTrue(unhidden.allSatisfy { $0.visibility == .visible })
        _ = try engine.setHideText(hidden: true)

        // Monotonic `RevealedThrough` + `peekNextWord` / `peekNextAyah`
        let peekWord = try engine.peekNextWord()
        XCTAssertFalse(peekWord.isEmpty)
        XCTAssertTrue(try engine.isWordRevealed(surah: 1, ayah: 1, position1based: 1))
        let peekAyah = try engine.peekNextAyah()
        XCTAssertFalse(peekAyah.isEmpty)
        let revealed = try XCTUnwrap(try engine.revealedThrough())
        XCTAssertEqual(revealed.surah, 1)
        XCTAssertEqual(revealed.ayah, 1)

        // Cross-page auto page-turn detection (`page 1` -> `page 2` on 2:1)
        try engine.setCurrentMushafPage(page: 1)
        _ = try engine.feedRecognizedText(arabicText: "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ")
        XCTAssertNil(try engine.checkAutoPageTurn(script: .madani1421))

        // Session lifecycle: hold / release / interruption / watchdog
        XCTAssertTrue(try engine.holdSession())
        XCTAssertEqual(try engine.sessionLifecycleState(), .held)
        XCTAssertTrue(try engine.releaseSession(nowMs: 1_000))
        XCTAssertEqual(try engine.sessionLifecycleState(), .listening)
        XCTAssertTrue(try engine.onInterruptionBegan(nowMs: 2_000))
        XCTAssertEqual(try engine.sessionLifecycleState(), .paused)
        XCTAssertNil(try engine.onInterruptionEnded(nowMs: 3_000, micResumed: true))
        XCTAssertEqual(try engine.sessionLifecycleState(), .listening)

        // `hifzMarkAtChar` (`recitationTap.ts`) hits non-added and added marks cleanly
        let spans = [
            BayaanFFI.FfiHifzLineWordCharSpan(startChar: 0, wordEndChar: 5, surah: 1, ayah: 1, wordPosition1based: 1),
            BayaanFFI.FfiHifzLineWordCharSpan(startChar: 6, wordEndChar: 11, surah: 1, ayah: 1, wordPosition1based: 2),
        ]
        let marks = [
            BayaanFFI.FfiHifzWordMark(surah: 1, ayah: 1, word: 1, totalWords: 4, kind: .wrong, status: .mistake, sinceMs: 0),
        ]
        let hit = BayaanFFI.hifzMarkAtChar(spans: spans, charIndex: 8, marks: marks)
        XCTAssertEqual(hit?.word, 1)
        XCTAssertEqual(hit?.kind, .wrong)

        let finalDiff = try engine.finishSessionLe()
        XCTAssertEqual(finalDiff.summary.totalWords, UInt32(snap.count))
    }

    // 2. Full 2-Pass `secondLook` Judge (Pass-1 `word_span` -> Pass-2 `paddedRequest` -> `inner_gap <= -3.34` & Fail-Open)
    func testLiveRustTwoPassSecondLookAndFailOpen() throws {
        let engine = try BayaanFFI.FfiHifzEngine.newFromRefBytes(bytes: Data(sampleCrossSurahRefJson.utf8))
        let dataRoot = iosRootURL.appendingPathComponent("BayaanApp/Resources/bayaan_data/data", isDirectory: true)
        let altJson = try String(contentsOf: dataRoot.appendingPathComponent("secondLook/alternatives.json"), encoding: .utf8)
        let v1Json = try String(contentsOf: dataRoot.appendingPathComponent("v1/constants.json"), encoding: .utf8)
        let nplJson = try String(contentsOf: dataRoot.appendingPathComponent("followerConstants.npl.json"), encoding: .utf8)
        _ = try engine.loadSecondLookAlternativesJson(json: altJson)
        try engine.loadFollowerConstantsJson(v1ConstantsJson: v1Json, followerConstantsNplJson: nplJson)

        _ = try engine.startFollowSessionV1(
            fromSurah: 1,
            fromAyah: 1,
            toSurah: 1,
            toAyah: 2,
            hideText: false,
            enableSecondLook: true
        )

        // Calibrate VAD + fill 4.6s of voiced PCM, enough for every word fed below, so Pass-1/Pass-2 slices have audio
        _ = try engine.feedPcmChunkLe(pcmI16Le: ambientSilenceLe(ms: 400))
        _ = try engine.feedPcmChunkLe(pcmI16Le: speechPcmLe(ms: 4_600))

        // Substitute word 2 (`الرحمن`) with `الحمد` so the aligner holds word 2 and emits a real Pass-1 `judgeRequest`!
        let (wrongLogits, _) = syntheticTilawaLogitsLe(compactPhonemes: "بiسمi|لAهi|ءaلحaمدu|رaحIم|ءaلحaمدu|لiلAهi|رaبi|عAلaمIن")
        let chunkBytes = 38 * 8 * 4
        var pass1Req: BayaanFFI.FfiHifzJudgeRequestLe?
        var offset = 0
        while offset < wrongLogits.count {
            let end = min(offset + chunkBytes, wrongLogits.count)
            let slice = Data(wrongLogits[offset..<end])
            let chunkFrames = UInt32(slice.count / (38 * 4))
            let diff = try engine.feedCtcLogitsLe(logitsF32Le: slice, frames: chunkFrames, vocab: 38)
            if let req = diff.judgeRequests.first(where: { $0.wordIndex == 2 }) {
                pass1Req = req
            }
            offset = end
        }
        let req1 = try XCTUnwrap(pass1Req, "Substituting word 2 must emit a Pass-1 judge request.")
        XCTAssertEqual(req1.pass, .firstPass)
        XCTAssertEqual(req1.timeoutMs, 2_000)
        XCTAssertGreaterThanOrEqual(req1.fbankFrames, 16)
        XCTAssertEqual(req1.fbankF32Le.count, Int(req1.fbankFrames) * 80 * 4)

        // Pass 1 judge logits perturb ONE inner letter of `الرحمن` (`الربمن`) -> per_letter > -6.0 -> MUST trigger Pass 2 `paddedWord`!
        let (p1LogProbs, p1Frames) = syntheticJudgeLogProbsLe(letters: "بسم الله الربمن الرحيم")
        let step1 = try engine.submitJudgeLogitsStepLe(
            wordIndex: 2,
            logProbsF32Le: p1LogProbs,
            frames: p1Frames
        )
        let req2 = try XCTUnwrap(step1.paddedRequest, "Pass-1 with per_letter > -6.0 on >=3-letter word must emit Pass-2 paddedRequest.")
        XCTAssertEqual(req2.pass, .paddedWord)
        XCTAssertEqual(req2.wordIndex, 2)
        XCTAssertGreaterThanOrEqual(req2.fbankFrames, 16)
        XCTAssertEqual(req2.fbankF32Le.count, Int(req2.fbankFrames) * 80 * 4)

        // Pass 2 padded logits say the exact expected word (`الرحمن`) -> cancels false-positive mark!
        let (p2LogProbs, p2Frames) = syntheticJudgeLogProbsLe(letters: " الرحمن ")
        let diff2 = try engine.submitPaddedJudgeLogitsLe(wordIndex: 2, logProbsF32Le: p2LogProbs, frames: p2Frames)
        XCTAssertEqual(diff2.summary.wrong, 0)

        let stats = try engine.judgeStats()
        XCTAssertGreaterThanOrEqual(stats.firstPasses, 1)
        XCTAssertGreaterThanOrEqual(stats.paddedLooks, 1)
        XCTAssertGreaterThanOrEqual(stats.cancelled, 1)
        XCTAssertEqual(stats.pendingCount, 0)

        // Corrupt NaN output fails open cleanly without panic
        let nanLogProbs = packFloat32Le([Float](repeating: Float.nan, count: 10 * 31))
        let failOpenStep = try engine.submitJudgeLogitsStepLe(
            wordIndex: 2,
            logProbsF32Le: nanLogProbs,
            frames: 10
        )
        XCTAssertNil(failOpenStep.paddedRequest)
        _ = try engine.tickJudgeTimeoutsLe(elapsedMs: 5_000)
        _ = try engine.failOpenAllPendingJudgesLe()
    }

    // 3. Whole-Quran Identify ("Which Ayah?") & Targeted Practice (`Correction` + retry loop)
    func testLiveRustIdentifyAndPracticeStreaming() throws {
        let engine = try BayaanFFI.FfiHifzEngine.newFromRefBytes(bytes: Data(sampleCrossSurahRefJson.utf8))

        // Identical ayat lookup (`55:13` <-> `55:16` in fixture)
        let twins = engine.identicalAyatOf(surah: 55, ayah: 13)
        XCTAssertEqual(twins.count, 1)
        XCTAssertEqual(twins.first?.surah, 55)
        XCTAssertEqual(twins.first?.ayah, 16)

        // Which Ayah Identify session (V1 default)
        try engine.startIdentifySession(
            config: BayaanFFI.FfiIdentifyConfig(
                hintSurah: nil,
                hintAyah: nil,
                timeoutMs: 20_000,
                engineVersion: .v1
            )
        )
        _ = try engine.identifyFeedPcmChunkLe(pcmI16Le: ambientSilenceLe(ms: 400))
        let idPcmStep = try engine.identifyFeedPcmChunkLe(pcmI16Le: speechPcmLe(ms: 800))
        XCTAssertGreaterThan(idPcmStep.windowCount, 0)
        _ = try engine.identifyFeedPcmChunkLe(pcmI16Le: speechPcmLe(ms: 360))
        let idTail = try engine.identifyDrainTailWindows()
        XCTAssertGreaterThan(idTail.windowCount, 0)

        let (fatihaLogits, fatihaFrames) = syntheticTilawaLogitsLe(compactPhonemes: "بiسمi|لAهi|رaحمAنi|رaحIم")
        let idUpdate = try engine.identifyFeedCtcLogitsLe(logitsF32Le: fatihaLogits, frames: fatihaFrames, vocab: 38)
        XCTAssertFalse(idUpdate.verseCandidates.isEmpty)
        XCTAssertEqual(idUpdate.verseCandidates.first?.surah, 1)
        XCTAssertEqual(idUpdate.verseCandidates.first?.ayah, 1)

        let idSummary = try engine.finishIdentifySession()
        XCTAssertEqual(idSummary.engineVersion, .v1)
        XCTAssertEqual(idSummary.matched?.surah ?? idSummary.candidates.first?.surah, 1)

        // Targeted Practice session (`Correction` mode + retry loop)
        let target = BayaanFFI.FfiPracticeTarget(
            fromSurah: 1,
            fromAyah: 1,
            toSurah: 1,
            toAyah: 1,
            mode: .correction,
            accept: [],
            timeoutMs: 25_000,
            dismissedFlagKeys: [],
            engineVersion: .v1
        )
        let practiceSnap = try engine.startPracticeSession(target: target)
        XCTAssertEqual(practiceSnap.count, 4)
        _ = try engine.practiceFeedPcmChunkLe(pcmI16Le: ambientSilenceLe(ms: 400))
        let pStep = try engine.practiceFeedPcmChunkLe(pcmI16Le: speechPcmLe(ms: 800))
        XCTAssertGreaterThan(pStep.windowCount, 0)
        _ = try engine.practiceFeedPcmChunkLe(pcmI16Le: speechPcmLe(ms: 360))
        let pTail = try engine.practiceDrainTailWindows()
        XCTAssertGreaterThan(pTail.windowCount, 0)

        let pUpdate = try engine.practiceFeedCtcLogitsLe(logitsF32Le: fatihaLogits, frames: fatihaFrames, vocab: 38)
        XCTAssertEqual(pUpdate.attempt, 1)
        let pSummary = try engine.finishPracticeSession()
        XCTAssertEqual(pSummary.attempt, 1)
        XCTAssertEqual(pSummary.totalWords, 4)

        // Retry loop increments attempt cleanly
        let retrySnap = try engine.practiceRetryAttempt()
        XCTAssertEqual(retrySnap.count, 4)
        let retrySummary = try engine.finishPracticeSession()
        XCTAssertEqual(retrySummary.attempt, 2)
    }

    // 4. `RecitationLog` v4 Exact `PRIMARY KEY (take_id, surah, ayah, word, added)` Independent Dismissal
    func testLiveRustRecitationLogV4AddedPrimaryKeyDismissalAndHistory() throws {
        let rustEngine = try UniFfiBayaanEngine.inMemory()
        let raw = rustEngine.rawEngine

        let takeId = "take-pk-test-1"
        let nowMs: Int64 = 1_765_000_000_000
        let record = BayaanFFI.RecitationTakeRecord(
            id: takeId,
            purpose: .follow,
            startedAtMs: nowMs,
            endedAtMs: nowMs + 12_000,
            hidden: true,
            stopReason: "user",
            expectedJson: nil,
            ayat: [BayaanFFI.RecitationTakeAyah(surah: 1, ayah: 1, confidence: 0.95)],
            flags: [],
            peeks: [BayaanFFI.RecitationTakePeek(surah: 1, ayah: 1, kind: "word", atMs: nowMs + 2_000)],
            stalls: [],
            words: [
                // Coexisting regular mistake AND `added: true` mistake at the exact same (1, 1, word: 2)!
                BayaanFFI.RecitationWordResult(
                    takeId: takeId,
                    surah: 1,
                    ayah: 1,
                    word: 2,
                    result: .mistake,
                    kind: .wrong,
                    hidden: true,
                    atMs: nowMs + 4_000,
                    added: false
                ),
                BayaanFFI.RecitationWordResult(
                    takeId: takeId,
                    surah: 1,
                    ayah: 1,
                    word: 2,
                    result: .mistake,
                    kind: .added,
                    hidden: true,
                    atMs: nowMs + 4_100,
                    added: true
                ),
            ]
        )

        XCTAssertTrue(try raw.logRecitationTakeV4(take: record))

        let takes = try raw.listRecitationTakes(limit: 10, offset: 0)
        XCTAssertEqual(takes.count, 1)
        XCTAssertEqual(takes.first?.id, takeId)

        let beforeRows = try raw.getWordResults(surah: 1, ayah: 1)
        XCTAssertEqual(beforeRows.count, 2, "Both added=false and added=true rows must coexist on PRIMARY KEY (take_id, surah, ayah, word, added).")

        // Dismiss ONLY `added: true` — `added: false` MUST remain `.mistake`!
        XCTAssertTrue(try raw.dismissRecitationWord(takeId: takeId, surah: 1, ayah: 1, word: 2, added: true))

        let afterRows = try raw.getWordResults(surah: 1, ayah: 1)
        let regularRow = try XCTUnwrap(afterRows.first(where: { !$0.added }))
        let addedRow = try XCTUnwrap(afterRows.first(where: { $0.added }))
        XCTAssertEqual(regularRow.result, .mistake, "Dismissing added=true must NOT dismiss added=false row.")
        XCTAssertEqual(addedRow.result, .dismissed, "Dismissing added=true must mark added=true row dismissed.")

        // Verify persisted payload JSON was also mutated atomically in SQLite transaction
        let reloaded = try XCTUnwrap(try raw.getRecitationTake(takeId: takeId))
        XCTAssertEqual(reloaded.words.first(where: { !$0.added })?.result, .mistake)
        XCTAssertEqual(reloaded.words.first(where: { $0.added })?.result, .dismissed)

        // Analytics summary & flag dismissal
        let summary = try raw.getRecitationAnalyticsSummary(sinceUnixMs: nil)
        XCTAssertEqual(summary.totalTakes, 1)
        XCTAssertEqual(summary.dismissedWords, 1)
        XCTAssertEqual(summary.mistakeWords, 1)

        try raw.dismissRecitationFlag(
            flag: BayaanFFI.RecitationShownFlag(
                key: "skippedWord:1:1:2",
                kind: "skippedWord",
                surah: 1,
                ayah: 1,
                word: 2,
                totalWords: 4
            )
        )
        XCTAssertEqual(try raw.listDismissedRecitationFlags(), ["skippedWord:1:1:2"])

        try raw.clearRecitationHistory()
        XCTAssertTrue(try raw.listRecitationTakes(limit: 10, offset: 0).isEmpty)
        XCTAssertTrue(try raw.listDismissedRecitationFlags().isEmpty)
    }

    // 5. Dual-Mutex Non-Blocking Concurrency & Strict ORT / Privacy / No-CoreML-Fallback Verification
    func testDualMutexNonBlockingConcurrencyAndStrictOfflinePrivacyContracts() throws {
        // A. Verify dual-mutex non-blocking concurrency (slow 150ms Judge never blocks Tilawa)
        let dualBackend = DualMutexMockInferenceBackend(judgeDelayMs: 150)
        let fbankTile = Data(repeating: 0, count: 45 * 80 * 4)
        let judgeFeatures = Data(repeating: 0, count: 100 * 80 * 4)

        let judgeStarted = expectation(description: "Judge started holding _judgeMutex")
        let judgeDone = expectation(description: "Judge finished")
        DispatchQueue.global(qos: .utility).async {
            judgeStarted.fulfill()
            _ = dualBackend.inferJudgeLe(fbankFeaturesLe: judgeFeatures, frames: 100)
            judgeDone.fulfill()
        }

        wait(for: [judgeStarted], timeout: 1.0)
        // Give judge 10ms to enter its mutex, then run 5 Tilawa windows and confirm < 80ms wall time!
        usleep(10_000)
        let t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0..<5 {
            let out = dualBackend.inferTilawaLe(fbankWindowsLe: fbankTile, windowCount: 1)
            XCTAssertNotNil(out)
        }
        let tilawaElapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        XCTAssertLessThan(tilawaElapsedMs, 80.0, "Tilawa inference must NEVER block on slow Judge mutex.")
        wait(for: [judgeDone], timeout: 2.0)

        // B. Memory warning unloads both sessions cleanly
        dualBackend.handleMemoryWarning()
        XCTAssertFalse(dualBackend.isTilawaLoaded)
        XCTAssertFalse(dualBackend.isJudgeLoaded)

        // C. Verify architectural invariants directly on source files:
        //    - `IosRecitationInference.swift` is DELETED
        //    - `OnnxIosInferenceBackend.swift` has ZERO `coreMLFallback`
        //    - `BayaanOrtBridge.mm` splits `_tilawaMutex` & `_judgeMutex`, pins Judge to CPU EP 1-thread
        //      with DisableCpuMemArena/DisableMemPattern, and implements 5-min idle unload + memory warning
        let deletedFallbackURL = iosRootURL.appendingPathComponent("Sources/BayaanUI/Hifz/IosRecitationInference.swift")
        XCTAssertFalse(FileManager.default.fileExists(atPath: deletedFallbackURL.path), "IosRecitationInference.swift MUST be deleted.")

        let onnxSwift = try String(contentsOf: iosRootURL.appendingPathComponent("BayaanApp/OnnxIosInferenceBackend.swift"), encoding: .utf8)
        XCTAssertFalse(onnxSwift.contains("coreMLFallback"))
        XCTAssertFalse(onnxSwift.contains("IosRecitationInference"))

        let ortMm = try String(contentsOf: iosRootURL.appendingPathComponent("BayaanApp/BayaanOrtBridge.mm"), encoding: .utf8)
        XCTAssertTrue(ortMm.contains("std::mutex _tilawaMutex;"))
        XCTAssertTrue(ortMm.contains("std::mutex _judgeMutex;"))
        XCTAssertTrue(ortMm.contains("std::mutex _timerMutex;"))
        XCTAssertFalse(ortMm.contains("dispatch_sync(_lifecycleQueue"), "MAJOR-2: -dealloc MUST NEVER call dispatch_sync(_lifecycleQueue).")
        XCTAssertTrue(ortMm.contains("scheduleIdleUnloadAfterSeconds:"))
        XCTAssertTrue(ortMm.contains("SetIntraOpNumThreads(opts, 1)"))
        XCTAssertTrue(ortMm.contains("SetInterOpNumThreads(opts, 1)"))
        XCTAssertTrue(ortMm.contains("DisableCpuMemArena(opts)"))
        XCTAssertTrue(ortMm.contains("DisableMemPattern(opts)"))
        XCTAssertTrue(ortMm.contains("UIApplicationDidReceiveMemoryWarningNotification"))
        XCTAssertTrue(ortMm.contains("kDefaultIdleUnloadSeconds = 300.0"))

        // D. Strict Offline Privacy Guarantee: zero URLSession/HTTP uploads in HifzAudioCapture & RecitationController
        let captureSwift = try String(contentsOf: iosRootURL.appendingPathComponent("Sources/BayaanUI/Hifz/HifzAudioCapture.swift"), encoding: .utf8)
        let controllerSwift = try String(contentsOf: iosRootURL.appendingPathComponent("Sources/BayaanUI/Hifz/RecitationController.swift"), encoding: .utf8)
        XCTAssertFalse(captureSwift.contains("URLSession"))
        XCTAssertFalse(captureSwift.contains("http://"))
        XCTAssertFalse(captureSwift.contains("https://"))
        XCTAssertFalse(controllerSwift.contains("URLSession"))
        XCTAssertFalse(controllerSwift.contains("uploadTask"))
    }

    // 6. Live Rust planShareCard + CoreGraphics PNG Renderer across aspects & 14 themes
    func testLiveRustPlanShareCardRendersRealPngBytesAcrossAspectsAndThemes() throws {
        let rustPlanner = TestLiveRustShareCardPlanner()
        XCTAssertEqual(rustPlanner.readingThemes().count, 14)

        let svgPath = ShareCardRenderer.parseSVGPath(rustPlanner.starburstPathData())
        XCTAssertNotNil(svgPath)
        XCTAssertFalse(svgPath?.boundingBox.isEmpty ?? true)

        let renderer = ShareCardRenderer(planner: rustPlanner)
        let content = ShareCardContent(
            surahNumber: 2,
            surahName: "Al-Baqarah",
            ayahStart: 255,
            ayahEnd: 255,
            arabicText: "ٱللَّهُ لَا إِلَٰهَ إِلَّا هُوَ ٱلْحَىُّ ٱلْقَيُّومُ",
            translations: [
                ShareTranslation(text: "Allah - there is no deity except Him, the Ever-Living, the Sustainer of all existence.")
            ],
            basmallahText: "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ"
        )

        for aspect in ShareAspect.allCases {
            let result = renderer.renderPlanAndPNG(
                content: content,
                options: ShareCardOptions(aspect: aspect, theme: .classic(mode: .dark))
            )
            let unwrapped = try XCTUnwrap(result)
            XCTAssertEqual(Array(unwrapped.pngData.prefix(8)), pngMagicHeader)
            XCTAssertEqual(unwrapped.plan.width, aspect.width)
            XCTAssertEqual(unwrapped.plan.height, aspect.height)

            let imageSource = try XCTUnwrap(CGImageSourceCreateWithData(unwrapped.pngData as CFData, nil))
            let cgImage = try XCTUnwrap(CGImageSourceCreateImageAtIndex(imageSource, 0, nil))
            XCTAssertEqual(cgImage.width, aspect.width)
            XCTAssertEqual(cgImage.height, aspect.height)
        }

        for theme in rustPlanner.readingThemes() {
            let png = renderer.renderPNGData(
                content: content,
                options: ShareCardOptions(aspect: .square1x1, theme: .reading(themeId: theme.id), outputScale: 0.25)
            )
            let data = try XCTUnwrap(png)
            XCTAssertEqual(Array(data.prefix(8)), pngMagicHeader)
        }

        for preset in ShareThemes.gradientPresets {
            let png = renderer.renderPNGData(
                content: content,
                options: ShareCardOptions(aspect: .story9x16, theme: preset.theme, outputScale: 0.25)
            )
            let data = try XCTUnwrap(png)
            XCTAssertEqual(Array(data.prefix(8)), pngMagicHeader)
        }
    }

    // 7. Universal Links & Custom Scheme Deep Link Router Parity (Rust Single Source of Truth)
    func testBayaanDeepLinkRouterParsingAndRoundTrips() throws {
        let engine: any BayaanCoreModels.BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()

        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://home", engine: engine), .home)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("https://app.thebayaan.com/", engine: engine), .home)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://surahs", engine: engine), .surahs)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://search", engine: engine), .search)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://collection", engine: engine), .collection)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://collection/downloads", engine: engine), .collectionDownloads)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://collection/playlists", engine: engine), .collectionPlaylists)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://settings", engine: engine), .settings)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://player", engine: engine), .player)

        // Forbidden routes (Hifz tab & Khatmah) MUST be rejected cleanly by Rust.
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("bayaan://hifz/goals", engine: engine),
            .unknown(raw: "bayaan://hifz/goals")
        )
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("bayaan://khatmah", engine: engine),
            .unknown(raw: "bayaan://khatmah")
        )

        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("https://app.thebayaan.com/reciter/mishary-alafasy/2?rewayah=hafs", engine: engine),
            .reciter(slug: "mishary-alafasy", surah: 2, rewayah: "hafs", timestampSec: nil)
        )
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("https://app.thebayaan.com/reciter/yaser-salamah/18?rewayah=hafs&t=45", engine: engine),
            .reciter(slug: "yaser-salamah", surah: 18, rewayah: "hafs", timestampSec: 45)
        )
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://adhkar-playing", engine: engine), .adhkarPlaying)
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("bayaan://adhkar/morning-adhkar?dhikr=75", engine: engine),
            .adhkar(category: "morning-adhkar", dhikrId: "75")
        )
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("bayaan://dataUrl=bayaanShareKey?nonce=abc123#media", engine: engine),
            .shareExtensionHandoff(rawUrl: "bayaan://dataUrl=bayaanShareKey?nonce=abc123#media")
        )
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://quran/2/255", engine: engine), .quran(surah: 2, ayah: 255))
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://quran/2?ayah=255", engine: engine), .quran(surah: 2, ayah: 255))
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("bayaan://quran/999", engine: engine),
            .unknown(raw: "bayaan://quran/999")
        )
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://mushaf/42", engine: engine), .mushaf(page: 42, edition: nil))
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://mushaf?surah=18&ayah=10", engine: engine), .quran(surah: 18, ayah: 10))
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("bayaan://mushaf/999", engine: engine),
            .unknown(raw: "bayaan://mushaf/999")
        )
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("https://app.thebayaan.com/adhkar/morning-adhkar/d1", engine: engine),
            .adhkar(category: "morning-adhkar", dhikrId: "d1")
        )
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("https://evil.example.com/quran/1/1", engine: engine),
            .unknown(raw: "https://evil.example.com/quran/1/1")
        )

        // Full Rust metadata preservation (`themeHint`, `rewayahHint`, `focusWord`).
        let detailed = BayaanDeepLinkRouter.parseDetailed(
            "https://app.thebayaan.com/quran/2/255?rewayah=warsh&word=3&theme=dark",
            engine: engine
        )
        XCTAssertEqual(detailed.destination, .quran(surah: 2, ayah: 255))
        XCTAssertEqual(detailed.rewayahHint, .warsh)
        XCTAssertEqual(detailed.focusWord, 3)
        XCTAssertEqual(detailed.themeHint, .dark)

        // Canonical Rust URL builder round-trips.
        let roundTrips: [(DeepLinkRouteModel, BayaanDeepLinkDestination)] = [
            (.player, .player),
            (.adhkarPlaying, .adhkarPlaying),
            (.collectionDownloads, .collectionDownloads),
            (.collectionPlaylists, .collectionPlaylists),
            (.reciterRecitation(slug: "alafasy", surah: 18, rewayahId: "hafs", startSeconds: 45),
             .reciter(slug: "alafasy", surah: 18, rewayah: "hafs", timestampSec: 45)),
            (.quranVerse(surah: 2, ayah: 255, rewayah: nil, word: nil, theme: nil),
             .quran(surah: 2, ayah: 255)),
            (.mushafPage(page: 604, theme: nil),
             .mushaf(page: 604, edition: nil)),
            (.adhkarReader(superId: "evening-adhkar", dhikrId: "d2"),
             .adhkar(category: "evening-adhkar", dhikrId: "d2")),
        ]
        for (route, expectedDest) in roundTrips {
            let url = try XCTUnwrap(BayaanDeepLinkRouter.toURL(route, engine: engine))
            XCTAssertEqual(BayaanDeepLinkRouter.parse(url, engine: engine), expectedDest)
            if let univ = BayaanDeepLinkRouter.toUniversalURL(route, engine: engine) {
                XCTAssertEqual(BayaanDeepLinkRouter.parse(univ, engine: engine), expectedDest)
            }
        }
    }

    // 8. TilawaModelManager Manifest, Backup Exclusion (`isExcludedFromBackup = true`) & Streaming SHA-256
    @MainActor
    func testTilawaModelManifestBackupExclusionAndStreamingSha256Verification() async throws {
        XCTAssertEqual(HifzModelArtifact.tilawaV2Full.fileName, "tilawa-v2-full-c16-l128-int8-1.onnx")
        XCTAssertEqual(HifzModelArtifact.tilawaV2Full.expectedBytes, 67_805_289)
        XCTAssertEqual(
            HifzModelArtifact.tilawaV2Full.sha256Hex,
            "755f72bd74d7a1867823ad1a5849c04439454a0fbf571713a49168a01c157f8a"
        )
        XCTAssertEqual(HifzModelArtifact.tilawaV2Reference.fileName, "ref-v3.json")
        XCTAssertEqual(HifzModelArtifact.tilawaV2Reference.expectedBytes, 8_517_218)
        XCTAssertEqual(
            HifzModelArtifact.tilawaV2Reference.sha256Hex,
            "e99a307aec4fd5d5d5bf8f3ad0d9dcb7f6f92c92f3e98c56a0ece874482d1c37"
        )
        XCTAssertEqual(HifzModelArtifact.secondLookJudge.fileName, "quran-asr-small.int8.onnx")
        XCTAssertEqual(HifzModelArtifact.secondLookJudge.expectedBytes, 36_081_762)
        XCTAssertEqual(
            HifzModelArtifact.secondLookJudge.sha256Hex,
            "88f9df290d57b8890275d79187b77515aeeb12626a42bc76cbd0f8bfcaff00f0"
        )

        let tempDocs = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_tilawa_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDocs, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDocs) }

        let rustEngine = try UniFfiBayaanEngine.inMemory()
        let urlRef = try XCTUnwrap(HifzModelArtifact.tilawaV2Reference.downloadURL)
        let manager = TilawaModelManager(
            engine: rustEngine,
            documentsDirectory: tempDocs,
            downloader: MockArtifactDownloader(payloadByURL: [urlRef: Data([1, 2, 3])])
        )

        // Verify `isExcludedFromBackup = true` on model directory!
        let recDir = try manager.ensureBackupExcludedDirectories()
        let resourceValues = try recDir.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(resourceValues.isExcludedFromBackup, true, "Recitation model directory MUST be excluded from iCloud backup.")

        // Multi-chunk (> 64 KB) streaming SHA-256 verification
        let samplePayload = Data(repeating: 0x42, count: 160_000)
        let sampleFile = tempDocs.appendingPathComponent("chunk_test.bin")
        try samplePayload.write(to: sampleFile)
        XCTAssertEqual(
            try ModelVerifier.sha256Hex(fileURL: sampleFile),
            ModelVerifier.sha256Hex(data: samplePayload)
        )

        XCTAssertEqual(
            ModelVerifier.verify(fileURL: tempDocs.appendingPathComponent("missing.onnx"), artifact: .tilawaV2Full),
            .missing
        )
        XCTAssertEqual(
            ModelVerifier.verify(fileURL: sampleFile, artifact: .tilawaV2Reference),
            .sizeMismatch(actualBytes: 160_000, expectedBytes: 8_517_218)
        )

        let result = await manager.ensureModels(includeJudge: false)
        if case .success = result {
            XCTFail("Expected verification failure for mismatched size/hash")
        }
        XCTAssertFalse(manager.state.isCoreReady)
        XCTAssertTrue(manager.needsDownload(includeSecondLook: true))
    }

    // 9. Widget Logic, Tasbeeh Pending Queue & Adhkar Session Verification against real BayaanWidgets sources
    func testWidgetDayMathAndAppGroupStoreLogic() throws {
        let snapshotFile = iosRootURL.appendingPathComponent("BayaanWidgets/_shared/WidgetSnapshot.swift")
        let modelsFile = iosRootURL.appendingPathComponent("BayaanWidgets/Support/WidgetModels.swift")
        let logicFile = iosRootURL.appendingPathComponent("BayaanWidgets/Support/WidgetLogic.swift")
        let adhkarLogicFile = iosRootURL.appendingPathComponent("BayaanWidgets/Support/AdhkarSessionLogic.swift")
        XCTAssertTrue(FileManager.default.fileExists(atPath: snapshotFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: modelsFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: logicFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: adhkarLogicFile.path))

        let driver = """
        let utc = TimeZone(secondsFromGMT: 0)!
        let jan1 = Date(timeIntervalSince1970: 0)
        let jan2 = Date(timeIntervalSince1970: 86_400)
        assert(WidgetLogic.dayNumber(jan1, timeZone: utc) == 0)
        assert(WidgetLogic.dayNumber(jan2, timeZone: utc) == 1)
        assert(WidgetLogic.localDayKey(jan1, timeZone: utc) == "1970-01-01")
        assert(WidgetLogic.ayahIndex(jan1, count: 0, timeZone: utc) == -1)
        assert(WidgetLogic.ayahIndex(jan2, count: 7, timeZone: utc) == 1)
        let pending1 = WidgetLogic.appendPending([], dhikrId: "91", day: "2026-12-11", reset: false)
        let pending2 = WidgetLogic.appendPending(pending1, dhikrId: "91", day: "2026-12-11", reset: false)
        assert(pending2.count == 1 && pending2[0].count == 2)
        assert(WidgetLogic.tasbeehDisplayCount(entry: nil, pending: pending2, dhikrId: "91", today: "2026-12-11") == 2)
        let session0 = AdhkarSessionLogic.fresh(period: "morning", day: "2026-12-11", repeatCounts: [1, 3])
        let session1 = AdhkarSessionLogic.apply(.count, to: session0, repeatCounts: [1, 3], nowMs: 1000)
        assert(session1.index == 1 && session1.remaining == 3 && !session1.completed)
        print("WIDGET_LOGIC_OK")
        """

        let tempScript = FileManager.default.temporaryDirectory
            .appendingPathComponent("widget_test_driver_\(UUID().uuidString).swift")
        defer { try? FileManager.default.removeItem(at: tempScript) }

        let combined = "import Foundation\n"
            + [snapshotFile, modelsFile, logicFile, adhkarLogicFile].map { url in
                ((try? String(contentsOf: url, encoding: .utf8)) ?? "")
                    .replacingOccurrences(of: "import Foundation", with: "")
            }.joined(separator: "\n")
            + "\n"
            + driver
        try combined.write(to: tempScript, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
        process.arguments = [tempScript.path]
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = outPipe
        try process.run()
        process.waitUntilExit()

        let output = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        XCTAssertEqual(process.terminationStatus, 0, "Widget logic test failed:\n\(output)")
        XCTAssertTrue(output.contains("WIDGET_LOGIC_OK"), output)
    }

    // MARK: - M3 Repair Round 1 Regression Tests (BLOCKER-1..6, MAJOR-2/4/5/6/7, MINOR-3/5)

    @MainActor
    private func makeInstalledV1BundleModelManager(includeJudge: Bool = true) throws -> (TilawaModelManager, URL) {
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

    // BLOCKER-1: Cold-start & post-memory-warning slow loadJudge MUST complete before startFollowSessionV1
    @MainActor
    func testColdStartAndPostMemoryWarningAsyncJudgeLoadEnablesSecondLook() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let inference = DualMutexMockInferenceBackend(judgeDelayMs: 10, loadJudgeDelayMs: 120, initiallyLoaded: false)
        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference
        )
        let passage = [
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 2, arabicText: "ٱلرَّحْمَـٰنِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 3, arabicText: "ٱلرَّحِيمِ"),
        ]
        controller.preparePassage(title: "Al-Fatihah 1:1", passageWords: passage, hideText: false)

        // 1. Cold start: inference starts unloaded and takes 120ms to loadJudge -> MUST await and enable secondLook!
        XCTAssertFalse(inference.isJudgeLoaded)
        controller.startRecitation()
        for _ in 0..<40 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(controller.uiState.phase, .listening)
        XCTAssertTrue(inference.isJudgeLoaded, "BLOCKER-1: Judge must be loaded before follow session begins.")
        XCTAssertTrue(controller.uiState.isJudgeEnabled, "BLOCKER-1: uiState.isJudgeEnabled must be true on cold start.")
        XCTAssertEqual(backend.lastEnableSecondLook, true, "BLOCKER-1: startFollowSessionV1 must receive enableSecondLook == true.")

        await controller.stopFollowAlongAsync(reason: .user)

        // 2. After memory warning unloads both sessions -> next take MUST reload judge and re-enable secondLook!
        controller.handleMemoryPressure()
        XCTAssertFalse(inference.isJudgeLoaded)
        XCTAssertFalse(inference.isTilawaLoaded)

        controller.preparePassage(title: "Al-Fatihah 1:1", passageWords: passage, hideText: false)
        controller.startRecitation()
        for _ in 0..<40 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(controller.uiState.phase, .listening)
        XCTAssertTrue(inference.isJudgeLoaded)
        XCTAssertTrue(controller.uiState.isJudgeEnabled, "BLOCKER-1: secondLook must remain enabled after memory warning reload.")
        XCTAssertEqual(backend.lastEnableSecondLook, true)
        await controller.stopFollowAlongAsync(reason: .user)
    }

    // BLOCKER-2: Unified monotonic wall clock prevents false MicSilent & instant judge timeouts after a >= 3.5s hold
    func testUnifiedWallClockPreventsFalseMicSilentAndPrematureJudgeTimeoutAfterHold() throws {
        let engine = try BayaanFFI.FfiHifzEngine.newFromRefBytes(bytes: Data(sampleCrossSurahRefJson.utf8))
        let dataRoot = iosRootURL.appendingPathComponent("BayaanApp/Resources/bayaan_data/data", isDirectory: true)
        let altJson = try String(contentsOf: dataRoot.appendingPathComponent("secondLook/alternatives.json"), encoding: .utf8)
        let v1Json = try String(contentsOf: dataRoot.appendingPathComponent("v1/constants.json"), encoding: .utf8)
        let nplJson = try String(contentsOf: dataRoot.appendingPathComponent("followerConstants.npl.json"), encoding: .utf8)
        _ = try engine.loadSecondLookAlternativesJson(json: altJson)
        try engine.loadFollowerConstantsJson(v1ConstantsJson: v1Json, followerConstantsNplJson: nplJson)

        _ = try engine.startFollowSessionV1(
            fromSurah: 1,
            fromAyah: 1,
            toSurah: 1,
            toAyah: 2,
            hideText: false,
            enableSecondLook: true
        )

        // Enough audio for every word fed below; the wall clock is 1600ms
        _ = try engine.feedPcmChunkLeAt(pcmI16Le: ambientSilenceLe(ms: 400), nowMs: 400)
        _ = try engine.feedPcmChunkLeAt(pcmI16Le: speechPcmLe(ms: 4_600), nowMs: 1_600)
        XCTAssertNil(try engine.checkWatchdog(nowMs: 1_800))

        // Hold for 4.0s (opening RecitationMistakeSheet) -> release at 5_800ms -> resumed PCM at 5_900ms!
        XCTAssertTrue(try engine.holdSession())
        XCTAssertNil(try engine.checkWatchdog(nowMs: 5_500))
        XCTAssertTrue(try engine.releaseSession(nowMs: 5_800))
        _ = try engine.feedPcmChunkLeAt(pcmI16Le: speechPcmLe(ms: 200), nowMs: 5_900)

        // Watchdog at 6_200ms MUST NOT fire false `.micSilent` (5900 -> 6200 is only 300ms, NOT 6200 - 1800 = 4400ms)!
        XCTAssertNil(
            try engine.checkWatchdog(nowMs: 6_200),
            "BLOCKER-2: Resumed PCM after 4s hold must stamp wall clock and NEVER trigger false MicSilent."
        )

        // Subsequent mistake submitted at wall_ms = 6_300 MUST NOT immediately time out at 6_500 (200ms < 2000ms)!
        let (wrongLogits, _) = syntheticTilawaLogitsLe(compactPhonemes: "بiسمi|لAهi|ءaلحaمدu|رaحIم|ءaلحaمدu|لiلAهi|رaبi|عAلaمIن")
        let chunkBytes = 38 * 8 * 4
        var emitted = false
        var offset = 0
        while offset < wrongLogits.count {
            let end = min(offset + chunkBytes, wrongLogits.count)
            let slice = Data(wrongLogits[offset..<end])
            let diff = try engine.feedCtcLogitsLeAt(logitsF32Le: slice, frames: UInt32(slice.count / (38 * 4)), vocab: 38, nowMs: 6_300)
            if !diff.judgeRequests.isEmpty { emitted = true }
            offset = end
        }
        XCTAssertTrue(emitted)
        let beforeTimeout = try engine.tickJudgeTimeoutsLe(elapsedMs: 6_500)
        XCTAssertTrue(
            beforeTimeout.newMistakes.isEmpty,
            "BLOCKER-2: Judge check requested at wall_ms=6300 must NOT time out at 6500."
        )
        let statsBefore = try engine.judgeStats()
        XCTAssertEqual(statsBefore.timeouts, 0)
    }

    // BLOCKER-3: Identify MUST NOT lock prematurely on low-confidence `verseCandidates.first`
    @MainActor
    func testIdentifyLowConfidenceCandidatesNeverPrematurelyLock() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        // Return noisy/unrelated phonemes so Rust emits low-confidence candidates with `matched == nil, current == nil`
        let (noisyLogits, noisyFrames) = syntheticTilawaLogitsLe(compactPhonemes: "قuل|زaيد|كaتaب")
        let inference = DualMutexMockInferenceBackend(
            judgeDelayMs: 0,
            initiallyLoaded: true,
            tilawaHandler: { _, _ in (noisyLogits, Int(noisyFrames)) }
        )

        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference
        )
        controller.startWhichAyah()
        for _ in 0..<30 where controller.identifyState.status != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(controller.identifyState.status, .listening)

        capture.pushPcmLe(ambientSilenceLe(ms: 400))
        capture.pushPcmLe(speechPcmLe(ms: 800))
        try await Task.sleep(nanoseconds: 120_000_000)

        XCTAssertNil(controller.identifyState.match, "BLOCKER-3: Unconfirmed low-confidence candidates must NOT lock as match.")
        XCTAssertEqual(controller.identifyState.status, .listening, "BLOCKER-3: Identify must stay .listening until Rust locks >= 0.62.")

        // MINOR-3: Background stop must record stopReason = .background
        controller.handleAppDidEnterBackground()
        try await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertEqual(controller.activeMode, .none)
    }

    // BLOCKER-4: setMicActive(true) MUST pause active BayaanAudioPlayer, clear lock screen, and pause AmbientSoundsMixer
    @MainActor
    func testSetMicActivePausesActivePlaybackClearsLockScreenAndPausesAmbientMixer() throws {
        let rustEngine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingAudioExecutionBackend()
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: rustEngine,
            backend: backend,
            ambientMixer: mixer,
            audioSessionCoordinator: coord
        )

        // Start active playback and ambient rain
        let track = BayaanCoreModels.AudioTrack(
            id: "test-1",
            source: .main,
            title: "Al-Fatihah",
            subtitle: "الفاتحة",
            artist: "Mishary Alafasi",
            url: "https://example.invalid/001.mp3",
            durationMs: 30_000,
            surah: 1,
            ayah: 1
        )
        player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
        player.dispatch(.play)
        mixer.setTrackEnabled(.rain, enabled: true)
        _ = try? rustEngine.audioSetAmbient(soundId: .rain, volume: 0.6, enabled: true)
        XCTAssertTrue(player.isActivelyPlaying)
        XCTAssertTrue(mixer.isMasterEnabled)
        backend.executedEffects.removeAll()

        // Enter exclusive mic capture via Rust `setMicActive(true)`
        let transition = try coord.setMicActive(true, engine: rustEngine)
        XCTAssertTrue(transition.micActive)
        XCTAssertEqual(coord.currentMode, .micCapture)
        XCTAssertFalse(player.isActivelyPlaying, "BLOCKER-4: Active playback must pause when mic capture begins.")
        XCTAssertTrue(mixer.isPausedForMic, "BLOCKER-4: Ambient mixer must pause for mic when mic capture begins.")
        XCTAssertFalse(mixer.isAudible, "BLOCKER-4: Ambient mixer must be silent when mic capture begins.")
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0, "BLOCKER-4: Ambient gain must drop to 0 when mic capture begins.")
        XCTAssertTrue(
            backend.executedEffects.contains(where: {
                if case .pause = $0 { return true }
                return false
            }),
            "BLOCKER-4: AVPlayer backend must execute .pause effect on setMicActive(true)."
        )
        XCTAssertTrue(
            backend.executedEffects.contains(where: {
                if case .clearLockScreen = $0 { return true }
                return false
            }),
            "BLOCKER-4: Lock Screen / Now Playing must clear on setMicActive(true)."
        )
    }

    // BLOCKER-5: stopFollowAlongAsync runs finishSessionLe() BEFORE failOpenAllPendingJudgesLe() so final-word suspects are NEVER dropped
    @MainActor
    func testStopFollowAlongSettlesAndFailsOpenFinalWordSuspectAfterFinish() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let rustDb = try UniFfiBayaanEngine.inMemory()
        let logAdapter = TestRecitationLogAdapter(engine: rustDb)
        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()

        // Feed completely unrelated final word (`تُكَذِّبَانِ` instead of `ٱلرَّحِيمِ` at word 3 of 1:1)
        // and simulate judge returning nil (unavailable/timeout) so fail-open MUST rescue the finish()-settled suspect!
        let (wrongFinalLogits, wrongFinalFrames) = syntheticTilawaLogitsLe(compactPhonemes: "بiسمi|لAهi|رaحمAنi|تuكaذiبAن")
        let (silentTailLogits, silentTailFrames) = syntheticTilawaLogitsLe(compactPhonemes: "")
        final class OnceFlag: @unchecked Sendable {
            private let lock = NSLock()
            private var fired = false
            func claim() -> Bool {
                lock.withLock {
                    if !fired { fired = true; return true }
                    return false
                }
            }
        }
        let once = OnceFlag()
        let inference = DualMutexMockInferenceBackend(
            judgeDelayMs: 5,
            initiallyLoaded: true,
            tilawaHandler: { _, _ in
                if once.claim() {
                    return (wrongFinalLogits, Int(wrongFinalFrames))
                }
                return (silentTailLogits, Int(silentTailFrames))
            },
            judgeHandler: { _, _ in nil }
        )

        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference,
            recitationLog: logAdapter
        )
        let passage = [
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 2, arabicText: "ٱلرَّحْمَـٰنِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 3, arabicText: "ٱلرَّحِيمِ"),
        ]
        controller.preparePassage(title: "Al-Fatihah 1:1", passageWords: passage, hideText: false)
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }

        capture.pushPcmLe(ambientSilenceLe(ms: 400))
        capture.pushPcmLe(speechPcmLe(ms: 2_000))
        try await Task.sleep(nanoseconds: 150_000_000)

        await controller.stopFollowAlongAsync(reason: .user)

        let hasFinalWordMark = controller.uiState.activeMarks.contains { $0.surah == 1 && $0.ayah == 1 && $0.wordPosition1Based == 4 }
            || (controller.uiState.summaryPayload?.marks.contains { $0.surah == 1 && $0.ayah == 1 && $0.wordPosition1Based == 4 } ?? false)
        XCTAssertTrue(
            hasFinalWordMark,
            "BLOCKER-5: Wrong final word settled by finishSessionLe() under hold_for_judge=true MUST NOT be silently dropped on stop."
        )
    }

    // BLOCKER-6 + MAJOR-5 + MAJOR-6: HideText never leaks `.current`, Passage Builder extends past >=10-ayah pages & skips pause marks & split ayahs
    func testHideTextNeverLeaksCurrentWordAndPassageBuilderAndMarkHitParity() throws {
        // 1. BLOCKER-6: `computeRecitationRevealedWords` MUST NOT reveal unrecited `.current` word 0!
        let hiddenWords = [
            HifzWordState(index: 0, surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ", status: .current, visibility: .hidden, peeked: false),
            HifzWordState(index: 1, surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ", status: .pending, visibility: .hidden, peeked: false),
            HifzWordState(index: 2, surah: 1, ayah: 1, wordInAyah: 2, arabicText: "ٱلرَّحْمَـٰنِ", status: .revealed, visibility: .visible, peeked: false),
        ]
        let revealedSet = MushafReaderView.computeRecitationRevealedWords(words: hiddenWords, revealedThrough: nil)
        XCTAssertFalse(revealedSet.contains("1:1:1"), "BLOCKER-6: Unrecited .current word MUST stay hidden when hideText == true.")
        XCTAssertFalse(revealedSet.contains("1:1:2"), "BLOCKER-6: Pending word MUST stay hidden.")
        XCTAssertTrue(revealedSet.contains("1:1:3"), "Revealed word must be visible.")

        // 2. MAJOR-5a: Pause marks (`ۖ`, `ۗ`, `ۘ`, `ۙ`, `ۚ`, `ۛ`, `ۜ`) are NEVER counted as Quran words
        let tokenized = MushafReaderView.tokenizeQuranWords("ذَٰلِكَ ٱلْكِتَـٰبُ لَا رَيْبَ ۛ فِيهِ ۛ هُدًى ۖ لِّلْمُتَّقِينَ ۝٢")
        XCTAssertEqual(tokenized, ["ذَٰلِكَ", "ٱلْكِتَـٰبُ", "لَا", "رَيْبَ", "فِيهِ", "هُدًى", "لِّلْمُتَّقِينَ"])

        // 3. MAJOR-5b: Page with 12 ayahs STILL extends 10 additional ayahs beyond the page (crossing surah boundary!)
        var twelveAyahPage: [(verseKey: BayaanCoreModels.VerseKey, position: UInt16, text: String)] = []
        for a in UInt16(1)...9 {
            twelveAyahPage.append((BayaanCoreModels.VerseKey(surah: 104, ayah: a), 1, "كَلَّا"))
        }
        for a in UInt16(1)...3 {
            twelveAyahPage.append((BayaanCoreModels.VerseKey(surah: 105, ayah: a), 1, "أَلَمْ"))
        }
        let extended = MushafReaderView.buildFollowAlongPassage(
            pageWords: twelveAyahPage,
            extensionAyat: 10
        ) { vk in
            ["كَلِمَةُ", "ۖ", "\(vk.surah):\(vk.ayah)"]
        }
        let uniqueAyat = Set(extended.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) })
        XCTAssertEqual(uniqueAyat.count, 22, "MAJOR-5: A 12-ayah page MUST still extend 10 ayahs beyond the page (12 + 10 = 22).")
        XCTAssertTrue(uniqueAyat.contains(BayaanCoreModels.VerseKey(surah: 106, ayah: 1)), "MAJOR-5: Extension must cross surah boundary 105 -> 106.")

        // 4. MAJOR-5c: Split ayah at top of page (`firstWord.position == 5`) prepends positions 1..4 so wordInAyah aligns!
        let splitPage: [(verseKey: BayaanCoreModels.VerseKey, position: UInt16, text: String)] = [
            (BayaanCoreModels.VerseKey(surah: 2, ayah: 255), 5, "ٱلْحَىُّ"),
            (BayaanCoreModels.VerseKey(surah: 2, ayah: 255), 6, "ٱلْقَيُّومُ"),
        ]
        let splitPassage = MushafReaderView.buildFollowAlongPassage(
            pageWords: splitPage,
            extensionAyat: 1
        ) { vk in
            if vk == BayaanCoreModels.VerseKey(surah: 2, ayah: 255) {
                return ["ٱللَّهُ", "لَا", "إِلَـٰهَ", "إِلَّا", "ٱلْحَىُّ", "ٱلْقَيُّومُ"]
            }
            return ["لَا", "إِكْرَاهَ"]
        }
        XCTAssertEqual(splitPassage.first?.wordInAyah, 0)
        XCTAssertEqual(splitPassage.first?.arabicText, "ٱللَّهُ")
        XCTAssertEqual(splitPassage.first(where: { $0.surah == 2 && $0.ayah == 255 && $0.wordInAyah == 4 })?.arabicText, "ٱلْحَىُّ")

        // 5. MAJOR-6: Rust `hifzMarkAtChar` matches `.added` mark on word body when no non-added mark exists,
        //    and prioritizes non-added ("Red letters come first") when both coexist on the same word.
        let spans = [
            BayaanFFI.FfiHifzLineWordCharSpan(startChar: 0, wordEndChar: 5, surah: 1, ayah: 1, wordPosition1based: 1),
            BayaanFFI.FfiHifzLineWordCharSpan(startChar: 6, wordEndChar: 11, surah: 1, ayah: 1, wordPosition1based: 2),
        ]
        let addedOnly = [
            BayaanFFI.FfiHifzWordMark(surah: 1, ayah: 1, word: 1, totalWords: 4, kind: .added, status: .mistake, sinceMs: 0),
        ]
        let bodyAddedHit = BayaanFFI.hifzMarkAtChar(spans: spans, charIndex: 8, marks: addedOnly)
        XCTAssertEqual(bodyAddedHit?.kind, .added, "MAJOR-6: Tapping word body must match .added mark.")

        let bothMarks = [
            BayaanFFI.FfiHifzWordMark(surah: 1, ayah: 1, word: 1, totalWords: 4, kind: .added, status: .mistake, sinceMs: 0),
            BayaanFFI.FfiHifzWordMark(surah: 1, ayah: 1, word: 1, totalWords: 4, kind: .wrong, status: .mistake, sinceMs: 0),
        ]
        let redFirstHit = BayaanFFI.hifzMarkAtChar(spans: spans, charIndex: 8, marks: bothMarks)
        XCTAssertEqual(redFirstHit?.kind, .wrong, "MAJOR-6: Non-added mark must take priority over .added on word body.")
    }

    // MAJOR-4: Live dismissal separates `added: Bool`, never resurrects as `.corrected` in Summary,
    // never logs unrecited `.current` as `.correct`, and persists peek-only takes + `.dismissed` rows!
    @MainActor
    func testLiveDismissalAddedPkNoResurrectionCurrentNotLoggedAndPeekOnlyTakePersistence() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let rustDb = try UniFfiBayaanEngine.inMemory()
        let logAdapter = TestRecitationLogAdapter(engine: rustDb)
        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let inference = DualMutexMockInferenceBackend(judgeDelayMs: 0, initiallyLoaded: true)

        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference,
            recitationLog: logAdapter
        )
        let passage = [
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 2, arabicText: "ٱلرَّحْمَـٰنِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 3, arabicText: "ٱلرَّحِيمِ"),
        ]

        // A. Peek-only take: user hides text, peeks word 0, stops without reciting anything ->
        //    MUST persist take with peek row AND MUST NOT log unrecited `.current` word 0 as `.correct`!
        controller.preparePassage(title: "Al-Fatihah 1:1", passageWords: passage, hideText: true)
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        controller.peekNextWord()
        await controller.stopFollowAlongAsync(reason: .user)

        let peekTakeId = try XCTUnwrap(controller.uiState.lastTakeId, "MAJOR-4: Peek-only take MUST be persisted.")
        let peekTake = try XCTUnwrap(try logAdapter.getRecitationTake(takeId: peekTakeId))
        XCTAssertEqual(peekTake.peeks.count, 1)
        XCTAssertTrue(
            peekTake.words.allSatisfy { $0.result != .correct },
            "MAJOR-4: Unrecited .current word MUST NEVER be logged as .correct."
        )

        // B. Live dismissal: make a wrong word mistake on word 1 with checking ON (and judge
        //    unavailable so `enableSecondLook == false` finalizes mistakes immediately without
        //    misusing `checkMistakesEnabled = false`), dismiss live ->
        //    MUST NOT resurrect as `.corrected` in RecitationSummarySheet AND MUST persist as `.dismissed`!
        let failOpenInference = DualMutexMockInferenceBackend(
            judgeDelayMs: 0,
            initiallyLoaded: false,
            tilawaLoadSucceeds: true,
            judgeLoadSucceeds: false
        )
        let dismissalController = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: failOpenInference,
            recitationLog: logAdapter
        )
        dismissalController.preparePassage(title: "Al-Fatihah 1:1", passageWords: passage, hideText: false)
        dismissalController.setCheckMistakesEnabled(true)
        dismissalController.startRecitation()
        for _ in 0..<30 where dismissalController.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(backend.lastCheckMistakes, true)
        XCTAssertEqual(backend.lastEnableSecondLook, false)
        dismissalController.feedRecognizedText("بِسْمِ الحمد ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ")

        let wrongMark = RecitationMistakeSelection(
            surah: 1,
            ayah: 1,
            wordPosition: 2,
            arabicText: "ٱللَّهِ",
            kind: .wrong,
            status: .mistake,
            wordIndex: 1
        )
        dismissalController.dismissRecitationMark(wrongMark)
        await dismissalController.stopFollowAlongAsync(reason: .user)

        let summaryMarks = dismissalController.uiState.summaryPayload?.marks ?? []
        XCTAssertFalse(
            summaryMarks.contains(where: { $0.surah == 1 && $0.ayah == 1 && $0.wordPosition1Based == 2 && $0.kind == .wrong }),
            "MAJOR-4: Live-dismissed mark MUST NOT resurrect (or appear as .corrected) in RecitationSummarySheet."
        )
        let take2Id = try XCTUnwrap(dismissalController.uiState.lastTakeId)
        let take2 = try XCTUnwrap(try logAdapter.getRecitationTake(takeId: take2Id))
        let dismissedRow = take2.words.first(where: { $0.surah == 1 && $0.ayah == 1 && $0.word == 2 && !$0.added })
        XCTAssertEqual(dismissedRow?.result, .dismissed, "MAJOR-4: Live-dismissed mark MUST persist with result == .dismissed.")
    }

    // MAJOR-7 + MINOR-3 + MINOR-5: Practice `.tracking` retry preserves attempt == 2, 3-file v1 bundle gate,
    // `SUMMARY_REASONS` excludes `.completed`, and 60s `LEAVE_MUSHAF_UNLOAD_MS` hook fires cleanly!
    @MainActor
    func testPracticeTrackingRetryV1BundleGatingSummaryReasonsAndLeaveMushafUnload() async throws {
        // 1. MAJOR-7a: Only 2 core files installed (missing secondLook judge) -> startRecitation MUST request download!
        let (partialManager, partialRoot) = try makeInstalledV1BundleModelManager(includeJudge: false)
        defer { try? FileManager.default.removeItem(atPath: partialRoot.path) }
        XCTAssertTrue(partialManager.state.isCoreReady)
        XCTAssertFalse(partialManager.state.isV1BundleReady)
        XCTAssertTrue(partialManager.needsDownload(includeSecondLook: true))

        let backendPartial = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let partialCtrl = IosRecitationController(
            modelManager: partialManager,
            audioCapture: MockAudioCaptureSource(),
            engine: backendPartial,
            inference: DualMutexMockInferenceBackend(judgeDelayMs: 0, initiallyLoaded: true)
        )
        partialCtrl.preparePassage(
            title: "Test",
            passageWords: [HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ")]
        )
        partialCtrl.startRecitation()
        XCTAssertEqual(partialCtrl.uiState.phase, .modelsRequired, "MAJOR-7: Follow-along must require full 3-file v1 bundle.")
        XCTAssertTrue(partialCtrl.uiState.showModelDownloadSheet)

        // 2. MAJOR-7b: Practice `.tracking` retry MUST increment BOTH Rust and Swift attempt to 2 without resetting!
        let (fullManager, fullRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: fullRoot.path) }
        let backendFull = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let inferenceFull = DualMutexMockInferenceBackend(judgeDelayMs: 0, initiallyLoaded: true)
        let ctrl = IosRecitationController(
            modelManager: fullManager,
            audioCapture: MockAudioCaptureSource(),
            engine: backendFull,
            inference: inferenceFull
        )
        let trackingTarget = PracticeTargetModel(
            fromSurah: 1,
            fromAyah: 1,
            toSurah: 1,
            toAyah: 1,
            mode: .tracking,
            accept: [BayaanCoreModels.VerseKey(surah: 1, ayah: 1)]
        )
        ctrl.startPractice(target: trackingTarget)
        for _ in 0..<30 where ctrl.practiceState.status != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(ctrl.practiceState.attempt, 1)
        XCTAssertEqual(backendFull.practiceAttempt(), 1)

        await ctrl.stopPracticeAsync(reason: .user)
        ctrl.retryPractice()
        for _ in 0..<30 where ctrl.practiceState.status != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(ctrl.practiceState.attempt, 2, "MAJOR-7: Swift tracking retry attempt must be 2.")
        XCTAssertEqual(backendFull.practiceAttempt(), 2, "MAJOR-7: Rust tracking retry attempt must be 2 (NOT reset to 1!).")
        await ctrl.stopPracticeAsync(reason: .user)

        // 3. MINOR-3: SUMMARY_REASONS strictly matches origin/develop (`user`, `mic_silent`, `interruption` only)
        XCTAssertTrue(HifzStopReason.user.triggersSummary)
        XCTAssertTrue(HifzStopReason.micSilent.triggersSummary)
        XCTAssertTrue(HifzStopReason.interruption.triggersSummary)
        XCTAssertFalse(HifzStopReason.completed.triggersSummary, "MINOR-3: .completed must NOT trigger summary per origin/develop.")
        XCTAssertFalse(HifzStopReason.background.triggersSummary)
        XCTAssertFalse(HifzStopReason.superseded.triggersSummary)

        // 4. MINOR-5: Leaving Mushaf schedules 60s (`LEAVE_MUSHAF_UNLOAD_MS`) unload; entering restores 300s!
        ctrl.handleDidLeaveMushaf()
        XCTAssertEqual(inferenceFull.lastScheduledIdleUnloadSeconds, 60.0, "MINOR-5: Leaving Mushaf must schedule 60s unload.")
        ctrl.handleDidEnterMushaf()
        XCTAssertEqual(inferenceFull.lastScheduledIdleUnloadSeconds, 300.0, "Returning to Mushaf must restore 300s idle timer.")
    }

    // MARK: - Round 2 Gate 2 Regression Tests (MAJOR-1..5 & MINOR-2)

    // MAJOR-1: `recitationCheckMistakes == false` MUST still track/reveal words, emit ZERO mistakes/marks/banners,
    // and NEVER open `RecitationSummarySheet` (while `checkMistakesEnabled == true` marks and opens summary).
    @MainActor
    func testCheckMistakesDisabledEmitsZeroMarksTracksWordsAndSuppressesSummarySheet() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let inference = DualMutexMockInferenceBackend(
            judgeDelayMs: 0,
            initiallyLoaded: false,
            tilawaLoadSucceeds: true,
            judgeLoadSucceeds: false
        )
        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference
        )
        let passage = [
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 2, arabicText: "ٱلرَّحْمَـٰنِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 3, arabicText: "ٱلرَّحِيمِ"),
        ]

        // 1. Checking OFF: words advance/reveal, ZERO mistake statuses, ZERO activeMarks, ZERO banner, NO summary sheet.
        controller.setCheckMistakesEnabled(false)
        controller.preparePassage(title: "Al-Fatihah 1:1", passageWords: passage, hideText: false)
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(backend.lastCheckMistakes, false, "MAJOR-1: Rust must receive checkMistakes == false.")
        XCTAssertEqual(backend.lastEnableSecondLook, false, "MAJOR-1: Judge must not run when checking is OFF.")
        XCTAssertFalse(controller.uiState.activeTakeChecksMistakes)

        controller.feedRecognizedText("بِسْمِ الحمد ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ")

        XCTAssertTrue(
            controller.uiState.words.contains(where: { $0.status == .revealed }),
            "MAJOR-1: Words must still track/reveal when checkMistakes is OFF."
        )
        XCTAssertTrue(
            controller.uiState.words.allSatisfy { $0.status != .mistake && $0.status != .skipped },
            "MAJOR-1: Zero .mistake/.skipped statuses may appear when checkMistakes is OFF."
        )
        XCTAssertTrue(controller.uiState.activeMarks.isEmpty, "MAJOR-1: Zero marks may be emitted when checkMistakes is OFF.")
        XCTAssertNil(controller.uiState.activeBanner, "MAJOR-1: No mistake banner may appear when checkMistakes is OFF.")

        await controller.stopFollowAlongAsync(reason: .user)
        XCTAssertTrue(controller.uiState.activeMarks.isEmpty, "MAJOR-1: Stop must keep activeMarks empty when checking is OFF.")
        XCTAssertTrue(
            controller.uiState.summaryPayload?.marks.isEmpty ?? true,
            "MAJOR-1: Summary payload marks must stay empty when checking is OFF."
        )
        XCTAssertFalse(
            controller.uiState.showSummarySheet,
            "MAJOR-1: RecitationSummarySheet MUST NOT open when recitationCheckMistakes == false."
        )

        // 2. Checking ON: same mismatch emits a mistake mark and DOES open RecitationSummarySheet on .user stop.
        controller.setCheckMistakesEnabled(true)
        controller.preparePassage(title: "Al-Fatihah 1:1", passageWords: passage, hideText: false)
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(backend.lastCheckMistakes, true)
        XCTAssertTrue(controller.uiState.activeTakeChecksMistakes)
        controller.feedRecognizedText("بِسْمِ الحمد ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ")
        XCTAssertFalse(controller.uiState.activeMarks.isEmpty, "MAJOR-1: Checking ON must emit mistake marks.")

        await controller.stopFollowAlongAsync(reason: .user)
        XCTAssertTrue(controller.uiState.showSummarySheet, "MAJOR-1: Checking ON + .user stop must open RecitationSummarySheet.")
    }

    // MAJOR-2: `.interruptionEnded(shouldResume: true)` while `micCapture` is active (or while playback was paused)
    // MUST NOT dispatch `.play`, MUST NOT emit `.stopRecitation`, and MUST NOT blast previously-paused Quran audio;
    // when Quran audio WAS actively playing before the interruption, `.interruptionEnded(shouldResume: true)` resumes it.
    @MainActor
    func testAudioInterruptionEndedDuringMicCaptureDoesNotResumePlaybackOrStopRecitation() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let appEngine = try UniFfiBayaanEngine.inMemory()
        let avBackend = AVFoundationAudioBackend(audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: appEngine,
            backend: avBackend,
            audioSessionCoordinator: coord
        )

        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let inference = DualMutexMockInferenceBackend(judgeDelayMs: 0, initiallyLoaded: true)
        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference,
            appEngine: appEngine,
            audioSessionCoordinator: coord
        )

        final class StopRecitationObserver: BayaanCoreModels.EngineObserver, @unchecked Sendable {
            private let lock = NSLock()
            private var _sawStopRecitation = false
            var sawStopRecitation: Bool { lock.withLock { _sawStopRecitation } }
            func onEngineEvent(_ event: BayaanCoreModels.EngineEvent) {
                if case let .audioTransition(transition) = event,
                   transition.effects.contains(where: {
                       if case .stopRecitation = $0 { return true }
                       return false
                   }) {
                    lock.withLock { _sawStopRecitation = true }
                }
            }
        }

        let engineObserver = StopRecitationObserver()
        try appEngine.setObserver(engineObserver)
        defer { try? appEngine.clearObserver() }

        var sawCoordStopRecitation = false
        let token = coord.addTransitionListener { transition in
            if transition.effects.contains(where: {
                if case .stopRecitation = $0 { return true }
                return false
            }) {
                sawCoordStopRecitation = true
            }
        }
        defer { coord.removeTransitionListener(token) }

        // 1. Load a Quran track (local dummy URL so AVPlayer never touches the network) and play it.
        let track = BayaanCoreModels.AudioTrack(
            id: "test-fatiha",
            source: .main,
            title: "Al-Fatihah",
            subtitle: "الفاتحة",
            artist: "Mishary Alafasi",
            url: "file:///tmp/bayaan-test-fatiha.mp3",
            durationMs: 42_000,
            surah: 1,
            ayah: 1
        )
        player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
        player.dispatch(.play)
        XCTAssertEqual(player.playbackState.status, .playing)
        XCTAssertEqual(coord.currentMode, .playback)

        // 2. Start Tilawa follow-along (`setMicActive(true)` pauses playback & sets `.micCapture`).
        controller.preparePassage(
            title: "Al-Fatihah 1:1",
            passageWords: [
                HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
                HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            ],
            hideText: false
        )
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(coord.currentMode, .micCapture)
        XCTAssertEqual(player.playbackState.status, .paused)
        XCTAssertEqual(controller.activeMode, .followAlong)

        // 3. Simulate phone call/Siri interruption ending with `shouldResume: true` during active mic capture.
        coord.handleSystemEvent(.interruptionBegan)
        coord.handleSystemEvent(.interruptionEnded(shouldResume: true))
        try await Task.sleep(nanoseconds: 30_000_000)

        XCTAssertFalse(sawCoordStopRecitation, "MAJOR-2: Coordinator must NOT receive .stopRecitation on interruption end.")
        XCTAssertFalse(engineObserver.sawStopRecitation, "MAJOR-2: Rust UnifiedAudioState must NOT emit .stopRecitation on interruption end.")
        XCTAssertEqual(coord.currentMode, .micCapture, "MAJOR-2: Audio session must stay in .micCapture.")
        XCTAssertEqual(controller.activeMode, .followAlong, "MAJOR-2: Active Tilawa recitation must NOT be aborted.")
        XCTAssertEqual(controller.uiState.phase, .listening, "MAJOR-2: Recitation phase must remain listening.")
        XCTAssertNotEqual(player.playbackState.status, .playing, "MAJOR-2: Previously-paused Quran audio MUST NOT resume.")

        await controller.stopFollowAlongAsync(reason: .user)

        // 4. When Quran playback is explicitly paused (no mic capture), interruption end MUST NOT blast audio.
        coord.apply(mode: .playback)
        player.dispatch(.pause)
        XCTAssertNotEqual(player.playbackState.status, .playing)
        coord.handleSystemEvent(.interruptionBegan)
        coord.handleSystemEvent(.interruptionEnded(shouldResume: true))
        XCTAssertNotEqual(player.playbackState.status, .playing, "MAJOR-2: Paused Quran playback must remain paused after interruption.")

        // 5. When Quran playback WAS actively playing, interruption pauses it and `.interruptionEnded(shouldResume: true)` resumes it.
        player.dispatch(.play)
        XCTAssertEqual(player.playbackState.status, .playing)
        coord.handleSystemEvent(.interruptionBegan)
        XCTAssertNotEqual(player.playbackState.status, .playing)
        coord.handleSystemEvent(.interruptionEnded(shouldResume: true))
        XCTAssertEqual(player.playbackState.status, .playing, "MAJOR-2: Actively playing Quran audio must resume when shouldResume == true.")
    }

    // MAJOR-3: First-run `startModelDownload(..., onSuccess:)` invokes caller dismissal + auto-start callback
    // even when `activePassage` wasn't populated before presenting the intro sheet.
    @MainActor
    func testModelDownloadOnSuccessCallbackAutoDismissesAndStartsFollowAlong() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let inference = DualMutexMockInferenceBackend(judgeDelayMs: 0, initiallyLoaded: true)
        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference
        )

        var localSheetPresented = true
        var callbackCount = 0
        controller.openModelDownloadSheet()
        XCTAssertTrue(controller.uiState.showModelDownloadSheet)

        // Notice `activePassage` is intentionally empty (mirrors MushafReaderView Mic tap before download).
        controller.startModelDownload(includeJudge: true, autoStartAfter: true) {
            callbackCount += 1
            localSheetPresented = false
            controller.preparePassage(
                title: "Al-Fatihah 1:1",
                passageWords: [
                    HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
                    HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
                ],
                hideText: false
            )
            controller.startRecitation()
        }

        for _ in 0..<40 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(callbackCount, 1, "MAJOR-3: onSuccess callback must fire once after bundle verification.")
        XCTAssertFalse(localSheetPresented, "MAJOR-3: Sheet binding must auto-dismiss on download completion.")
        XCTAssertFalse(controller.uiState.showModelDownloadSheet)
        XCTAssertEqual(controller.uiState.phase, .listening, "MAJOR-3: Follow-along must auto-start after download.")
        await controller.stopFollowAlongAsync(reason: .user)
    }

    // MAJOR-4: Live FFI discriminator-aware judge submission & stale post-dismissal/post-timeout no-op guard.
    func testDiscriminatorAwareJudgeSubmissionsAndStaleReplyNoOpViaLiveFfi() throws {
        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let dataRoot = iosRootURL.appendingPathComponent("BayaanApp/Resources/bayaan_data/data", isDirectory: true)
        let altJson = try String(contentsOf: dataRoot.appendingPathComponent("secondLook/alternatives.json"), encoding: .utf8)
        let v1Json = try String(contentsOf: dataRoot.appendingPathComponent("v1/constants.json"), encoding: .utf8)
        let nplJson = try String(contentsOf: dataRoot.appendingPathComponent("followerConstants.npl.json"), encoding: .utf8)
        _ = backend.loadSecondLookAlternatives(json: altJson)
        _ = backend.loadFollowerConstants(v1ConstantsJson: v1Json, followerConstantsNplJson: nplJson)

        let passage = [
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 2, arabicText: "ٱلرَّحْمَـٰنِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 3, arabicText: "ٱلرَّحِيمِ"),
        ]
        _ = backend.startFollowSessionV1(
            passageWords: passage,
            hideText: false,
            enableSecondLook: true,
            checkMistakes: true
        )

        // Submit a stale Pass-1 and stale Pass-2 reply for a non-existent `(wordIndex, checkId)` ->
        // MUST return clean no-op with zero mutations and zero phantom Pass-2 requests!
        let dummyLogProbs = Data(repeating: 0, count: 10 * 31 * MemoryLayout<Float>.size)
        let stalePass1 = backend.submitJudgeLogitsStepForCheckLe(
            wordIndex: 1,
            checkId: 99_999,
            isAdded: false,
            logProbsF32Le: dummyLogProbs,
            frames: 10,
            nowMs: 500
        )
        XCTAssertNil(stalePass1.paddedRequest, "MAJOR-4: Stale Pass-1 reply must NEVER enqueue a phantom Pass-2 request.")
        XCTAssertTrue(stalePass1.diff.wordUpdates.isEmpty, "MAJOR-4: Stale Pass-1 reply must emit zero word updates.")
        XCTAssertTrue(stalePass1.diff.newMistakes.isEmpty, "MAJOR-4: Stale Pass-1 reply must emit zero mistakes.")

        let stalePass2 = backend.submitPaddedJudgeLogitsForCheckLe(
            wordIndex: 1,
            checkId: 99_999,
            logProbsF32Le: dummyLogProbs,
            frames: 10
        )
        XCTAssertTrue(stalePass2.wordUpdates.isEmpty, "MAJOR-4: Stale Pass-2 reply must emit zero word updates.")
        XCTAssertTrue(stalePass2.newMistakes.isEmpty, "MAJOR-4: Stale Pass-2 reply must emit zero mistakes.")

        let staleFailOpen = backend.judgeFailOpenForCheckLe(wordIndex: 1, checkId: 99_999, isAdded: true)
        XCTAssertTrue(staleFailOpen.newMistakes.isEmpty, "MAJOR-4: Non-matching checkId fail-open must be a no-op.")

        let stats = backend.judgeStats()
        XCTAssertEqual(stats.firstPasses, 0, "MAJOR-4: Stale Pass-1 must not increment firstPasses.")
        XCTAssertEqual(stats.paddedLooks, 0, "MAJOR-4: Stale Pass-2 must not increment paddedLooks.")
        XCTAssertEqual(stats.pendingCount, 0, "MAJOR-4: Stale replies must not push phantom pending checks.")
    }

    // MAJOR-5: When `inference.loadTilawa(...)` returns `false`, Follow-Along, Identify, and Practice MUST
    // transition explicitly to `.error` and NEVER acquire the microphone.
    @MainActor
    func testLoadTilawaFailureTransitionsAllThreeFlowsToErrorWithoutAcquiringMic() async throws {
        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let backend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let failingInference = DualMutexMockInferenceBackend(
            judgeDelayMs: 0,
            initiallyLoaded: false,
            tilawaLoadSucceeds: false,
            judgeLoadSucceeds: true
        )
        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: failingInference
        )

        // 1. Follow-Along
        controller.preparePassage(
            title: "Al-Fatihah 1:1",
            passageWords: [HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ")],
            hideText: false
        )
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .error {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(controller.uiState.phase, .error, "MAJOR-5: Follow-Along must enter .error when loadTilawa fails.")
        XCTAssertEqual(controller.uiState.lifecycleState, .error)
        XCTAssertEqual(controller.activeMode, .none)
        XCTAssertEqual(capture.startCaptureCallCount, 0, "MAJOR-5: Mic must NEVER be acquired when loadTilawa fails.")

        // 2. Which Ayah (Identify)
        controller.startWhichAyah()
        for _ in 0..<30 where controller.identifyState.status != .error {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(controller.identifyState.status, .error, "MAJOR-5: Identify must enter .error when loadTilawa fails.")
        XCTAssertEqual(controller.identifyState.errorCode, .other)
        XCTAssertFalse(controller.identifyState.micOn)
        XCTAssertEqual(capture.startCaptureCallCount, 0, "MAJOR-5: Identify must NEVER acquire mic when loadTilawa fails.")

        // 3. Ayah Practice
        controller.startPractice(
            target: PracticeTargetModel(
                fromSurah: 1,
                fromAyah: 1,
                toSurah: 1,
                toAyah: 1,
                mode: .correction
            )
        )
        for _ in 0..<30 where controller.practiceState.status != .error {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(controller.practiceState.status, .error, "MAJOR-5: Practice must enter .error when loadTilawa fails.")
        XCTAssertEqual(controller.practiceState.errorCode, .other)
        XCTAssertEqual(capture.startCaptureCallCount, 0, "MAJOR-5: Practice must NEVER acquire mic when loadTilawa fails.")
    }

    // MINOR-2: `recitationCheckMistakes` and `recitationMistakeHaptics` persist via Rust `AppSettings` / `UserDb`
    // across `MushafReaderStore` recreations and stay decoupled from general `hapticsEnabled`.
    @MainActor
    func testRecitationSettingsPersistAcrossMushafReaderStoreRecreations() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingAudioExecutionBackend(),
            audioSessionCoordinator: coord
        )

        let store1 = MushafReaderStore(engine: engine, player: player)
        XCTAssertTrue(store1.recitationCheckMistakes)
        XCTAssertTrue(store1.recitationMistakeHaptics)

        // Toggle both OFF while global `hapticsEnabled` remains ON in Rust UserDb.
        store1.recitationCheckMistakes = false
        store1.recitationMistakeHaptics = false
        let persisted1 = try engine.getAppSettings()
        XCTAssertFalse(persisted1.recitationCheckMistakes, "MINOR-2: recitationCheckMistakes must persist to Rust AppSettings.")
        XCTAssertFalse(persisted1.recitationMistakeHaptics, "MINOR-2: recitationMistakeHaptics must persist to Rust AppSettings.")
        XCTAssertTrue(persisted1.hapticsEnabled, "MINOR-2: Global hapticsEnabled must remain untouched.")

        // Recreate store -> MUST hydrate false/false from Rust UserDb (NOT reset to true!).
        let store2 = MushafReaderStore(engine: engine, player: player)
        XCTAssertFalse(store2.recitationCheckMistakes, "MINOR-2: Recreated MushafReaderStore must hydrate recitationCheckMistakes.")
        XCTAssertFalse(store2.recitationMistakeHaptics, "MINOR-2: Recreated MushafReaderStore must hydrate recitationMistakeHaptics.")

        // Disable global hapticsEnabled while enabling recitationMistakeHaptics -> must stay independent!
        _ = try engine.updateAppSettings(AppSettingsPatchModel(hapticsEnabled: false))
        store2.recitationMistakeHaptics = true
        let store3 = MushafReaderStore(engine: engine, player: player)
        XCTAssertTrue(
            store3.recitationMistakeHaptics,
            "MINOR-2: recitationMistakeHaptics must hydrate from its own setting, not global hapticsEnabled."
        )
    }

    // MARK: - Round 3 Gate 2 Regression Tests (BLOCKER-1, MAJOR-1, MAJOR-2, MINOR-1)

    // BLOCKER-1: `recitationHideText` persisted in UserDb MUST NEVER blank out Mushaf pages when idle,
    // after stopping a take, across app relaunches, or on non-Hafs rewayat — AND during an active
    // hidden-text take, adjacent already-recited pages (and facing dual-spread pages) MUST retain
    // their revealed words across page turns.
    @MainActor
    func testRecitationHideTextGatedOnActiveHafsTakeAndPreservesAdjacentRecitedPages() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingAudioExecutionBackend(),
            audioSessionCoordinator: coord
        )

        // 1. User enables Hide Text during a take -> persisted to Rust UserDb.
        let store1 = MushafReaderStore(engine: engine, player: player, initialRewayah: .hafs)
        XCTAssertFalse(store1.recitationHideText)
        store1.toggleRecitationHideText()
        XCTAssertTrue(store1.recitationHideText)

        // 2. App relaunches -> MushafReaderStore hydrates `recitationHideText == true`, while idle (`phase: .idle` / `nil`).
        let relaunchedStore = MushafReaderStore(engine: engine, player: player, initialRewayah: .hafs)
        XCTAssertTrue(relaunchedStore.recitationHideText, "Persisted recitationHideText preference must hydrate across launch.")

        for inactivePhase: HifzRecitationPhase? in [nil, .idle, .completed, .error, .modelsRequired, .downloading] {
            let mask = MushafReaderView.resolveCanvasRecitationMask(
                hideTextSetting: relaunchedStore.recitationHideText,
                phase: inactivePhase,
                isRecitationAvailable: true,
                revealedWords: [],
                revealedThrough: nil
            )
            XCTAssertFalse(
                mask.hideText,
                "BLOCKER-1: Idle/stopped/relaunch Mushaf (phase=\(String(describing: inactivePhase))) MUST NOT hide text."
            )
            XCTAssertFalse(
                MushafPageCanvasView.isWordHiddenDuringRecitation(
                    hideText: mask.hideText,
                    isAyahEnd: false,
                    surah: 1,
                    ayah: 1,
                    position1Based: 1,
                    revealedWords: mask.revealedWords,
                    revealedThrough: mask.revealedThrough,
                    wordStatus: .pending
                ),
                "BLOCKER-1: Unrecited words must render visible when no take is active."
            )
        }

        // 3. Switching to any non-Hafs rewayah (e.g. Warsh) MUST NEVER blank out Mushaf text — even if
        //    `recitationHideText == true` is persisted and even in Digital Khatt render models!
        relaunchedStore.setRewayah(.warsh)
        XCTAssertEqual(relaunchedStore.rewayah, .warsh)
        XCTAssertFalse(relaunchedStore.isRecitationAvailable, "BLOCKER-1: Warsh must never report recitation available.")
        XCTAssertFalse(relaunchedStore.effectiveRecitationHideText(isRecitationActive: true))

        let warshMask = MushafReaderView.resolveCanvasRecitationMask(
            hideTextSetting: relaunchedStore.recitationHideText,
            phase: .listening,
            isRecitationAvailable: relaunchedStore.isRecitationAvailable,
            revealedWords: [],
            revealedThrough: nil
        )
        XCTAssertFalse(warshMask.hideText, "BLOCKER-1: Non-Hafs rewayah must NEVER hide Mushaf text.")

        let dummyShaped = ShapedPageModel(
            pageNumber: 1,
            script: .madani1421,
            rewayah: .warsh,
            isShaped: true,
            lines: []
        )
        let warshDkModel = DKMushafRenderModel(
            shapedPage: dummyShaped,
            renderer: .dkV2,
            rewayah: .warsh,
            themeSpec: .spec(for: .parchment),
            tajweedEnabled: false,
            activePlayingVerse: nil,
            activeWordPosition: nil,
            selectedVerse: nil,
            highlightsByVerse: [:],
            bookmarkedVerses: [],
            arabicTextWeight: .normal,
            pagePaddingTop: 8,
            pagePaddingBottom: 8,
            pagePaddingHorizontal: 10,
            contentMarginLeft: 0,
            isBookLayout: true,
            headerSurahName: "",
            headerJuzLabel: "",
            recitationHideText: true
        )
        XCTAssertFalse(
            warshDkModel.effectiveRecitationHideText,
            "BLOCKER-1: DKMushafRenderModel must refuse to hide text on non-Hafs rewayah."
        )

        // 4. Active Hafs hidden-text take across page turn (Page 1 -> Page 2) & dual-page spread:
        //    Adjacent Page 1 (all words strictly before `revealedThrough = 2:1:2`) MUST stay visible!
        relaunchedStore.setRewayah(.hafs)
        let activeThrough = HifzRevealedThrough(surah: 2, ayah: 1, position: 2)
        let activeMask = MushafReaderView.resolveCanvasRecitationMask(
            hideTextSetting: relaunchedStore.recitationHideText,
            phase: .listening,
            isRecitationAvailable: true,
            revealedWords: ["2:1:1", "2:1:2"],
            revealedThrough: activeThrough
        )
        XCTAssertTrue(activeMask.hideText, "Active Hafs take with hideText=true must mask unrevealed words.")
        XCTAssertEqual(activeMask.revealedThrough, activeThrough)

        // Page 1 (adjacent page `p-1` or right spread page) — words NOT in `revealedWords` set,
        // yet behind `revealedThrough = 2:1:2` -> MUST stay visible!
        XCTAssertFalse(
            MushafPageCanvasView.isWordHiddenDuringRecitation(
                hideText: activeMask.hideText,
                isAyahEnd: false,
                surah: 1,
                ayah: 1,
                position1Based: 1,
                revealedWords: activeMask.revealedWords,
                revealedThrough: activeMask.revealedThrough,
                wordStatus: nil
            ),
            "BLOCKER-1: Adjacent Page 1 word (1:1:1) behind revealedThrough (2:1:2) MUST stay visible."
        )
        XCTAssertFalse(
            MushafPageCanvasView.isWordHiddenDuringRecitation(
                hideText: activeMask.hideText,
                isAyahEnd: false,
                surah: 1,
                ayah: 7,
                position1Based: 9,
                revealedWords: activeMask.revealedWords,
                revealedThrough: activeMask.revealedThrough,
                wordStatus: nil
            ),
            "BLOCKER-1: Adjacent Page 1 final word (1:7:9) behind revealedThrough (2:1:2) MUST stay visible."
        )

        // Page 2 (current page): words <= 2 visible, unrecited `.current` word 3 hidden, ayah-end visible.
        XCTAssertFalse(
            MushafPageCanvasView.isWordHiddenDuringRecitation(
                hideText: activeMask.hideText,
                isAyahEnd: false,
                surah: 2,
                ayah: 1,
                position1Based: 2,
                revealedWords: activeMask.revealedWords,
                revealedThrough: activeMask.revealedThrough,
                wordStatus: .revealed
            )
        )
        XCTAssertTrue(
            MushafPageCanvasView.isWordHiddenDuringRecitation(
                hideText: activeMask.hideText,
                isAyahEnd: false,
                surah: 2,
                ayah: 1,
                position1Based: 3,
                revealedWords: activeMask.revealedWords,
                revealedThrough: activeMask.revealedThrough,
                wordStatus: .current
            ),
            "Unrecited .current word ahead of revealedThrough must remain hidden."
        )
        XCTAssertFalse(
            MushafPageCanvasView.isWordHiddenDuringRecitation(
                hideText: activeMask.hideText,
                isAyahEnd: true,
                surah: 2,
                ayah: 1,
                position1Based: 4,
                revealedWords: activeMask.revealedWords,
                revealedThrough: activeMask.revealedThrough,
                wordStatus: .pending
            ),
            "Ayah-end medallions must remain visible while hiding text."
        )

        // Page 3 (adjacent page `p+1` ahead of revealedThrough): stays hidden during active take.
        XCTAssertTrue(
            MushafPageCanvasView.isWordHiddenDuringRecitation(
                hideText: activeMask.hideText,
                isAyahEnd: false,
                surah: 2,
                ayah: 6,
                position1Based: 1,
                revealedWords: activeMask.revealedWords,
                revealedThrough: activeMask.revealedThrough,
                wordStatus: nil
            ),
            "Future Page 3 words ahead of revealedThrough must remain hidden during an active hidden-text take."
        )

        // Stopping the take (`phase: .completed`) IMMEDIATELY unhides every page.
        let postStopMask = MushafReaderView.resolveCanvasRecitationMask(
            hideTextSetting: relaunchedStore.recitationHideText,
            phase: .completed,
            isRecitationAvailable: true,
            revealedWords: activeMask.revealedWords,
            revealedThrough: activeThrough
        )
        XCTAssertFalse(postStopMask.hideText, "BLOCKER-1: Stopping a hidden-text take MUST restore full Mushaf text.")
        XCTAssertFalse(
            MushafPageCanvasView.isWordHiddenDuringRecitation(
                hideText: postStopMask.hideText,
                isAyahEnd: false,
                surah: 2,
                ayah: 6,
                position1Based: 1,
                revealedWords: postStopMask.revealedWords,
                revealedThrough: postStopMask.revealedThrough,
                wordStatus: nil
            )
        )
    }

    // MAJOR-1: Consecutive multi-tap `peekNextWord()` and `peekNextAyah()` MUST advance monotonically
    // across words, ayahs, surah boundaries (`1:7` -> `2:1`), and even beyond the local passage slice,
    // recording every advance in `controller.recordedPeeks` and persisting every peek in `RecitationLog` v4!
    @MainActor
    func testMultiTapPeekNextWordAndAyahAcrossAyahAndSurahBoundariesViaLiveFfi() async throws {
        let contiguousRefJson = #"""
        {
          "version": "ref-v3",
          "inventory": {"id": "tilawa-atomic-v3", "size": 38, "compact_tokens": "|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~"},
          "ayahs": [
            {"s": 1, "a": 1, "w": ["بِسْمِ","ٱللَّهِ","ٱلرَّحْمَـٰنِ","ٱلرَّحِيمِ"], "p": "بiسمi|لAهi|رaحمAنi|رaحIم", "o": [0, 6, 11, 19]},
            {"s": 1, "a": 2, "w": ["ٱلْحَمْدُ","لِلَّهِ","رَبِّ","ٱلْعَـٰلَمِينَ"], "p": "ءaلحaمدu|لiلAهi|رaبi|عAلaمIن", "o": [0, 8, 14, 19]},
            {"s": 1, "a": 3, "w": ["ٱلرَّحْمَـٰنِ","ٱلرَّحِيمِ"], "p": "رaحمAنi|رaحIم", "o": [0, 8]},
            {"s": 1, "a": 4, "w": ["مَـٰلِكِ","يَوْمِ","ٱلدِّينِ"], "p": "مAلiكi|يaومi|دIن", "o": [0, 7, 12]},
            {"s": 1, "a": 5, "w": ["إِيَّاكَ","نَعْبُدُ"], "p": "ءiيAكa|نaعبuدu", "o": [0, 7]},
            {"s": 1, "a": 6, "w": ["ٱهْدِنَا","ٱلصِّرَٰطَ"], "p": "ءiهدiنA|صiرAطa", "o": [0, 8]},
            {"s": 1, "a": 7, "w": ["صِرَٰطَ","ٱلَّذِينَ"], "p": "صiرAطa|لaذIنa", "o": [0, 6]},
            {"s": 2, "a": 1, "w": ["الٓمٓ"], "p": "ءaلiف|لAم|مIم", "o": [0]},
            {"s": 2, "a": 2, "w": ["ذَٰلِكَ","ٱلْكِتَـٰبُ"], "p": "ذAلiكa|كiتAبu", "o": [0, 7]}
          ]
        }
        """#

        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let rustDb = try UniFfiBayaanEngine.inMemory()
        let logAdapter = TestRecitationLogAdapter(engine: rustDb)
        let backend = try TestLiveRustHifzBackend(refBytes: Data(contiguousRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let inference = DualMutexMockInferenceBackend(judgeDelayMs: 0, initiallyLoaded: true)
        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: backend,
            inference: inference,
            recitationLog: logAdapter
        )

        // Passage spans 1:1..1:7 + 2:1 (leaving 2:2 beyond the local passage to prove reference-backed peek!).
        let passage: [HifzPassageWord] = [
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 2, arabicText: "ٱلرَّحْمَـٰنِ"),
            HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 3, arabicText: "ٱلرَّحِيمِ"),
            HifzPassageWord(surah: 1, ayah: 2, wordInAyah: 0, arabicText: "ٱلْحَمْدُ"),
            HifzPassageWord(surah: 1, ayah: 2, wordInAyah: 1, arabicText: "لِلَّهِ"),
            HifzPassageWord(surah: 1, ayah: 2, wordInAyah: 2, arabicText: "رَبِّ"),
            HifzPassageWord(surah: 1, ayah: 2, wordInAyah: 3, arabicText: "ٱلْعَـٰلَمِينَ"),
            HifzPassageWord(surah: 1, ayah: 3, wordInAyah: 0, arabicText: "ٱلرَّحْمَـٰنِ"),
            HifzPassageWord(surah: 1, ayah: 3, wordInAyah: 1, arabicText: "ٱلرَّحِيمِ"),
            HifzPassageWord(surah: 1, ayah: 4, wordInAyah: 0, arabicText: "مَـٰلِكِ"),
            HifzPassageWord(surah: 1, ayah: 4, wordInAyah: 1, arabicText: "يَوْمِ"),
            HifzPassageWord(surah: 1, ayah: 4, wordInAyah: 2, arabicText: "ٱلدِّينِ"),
            HifzPassageWord(surah: 1, ayah: 5, wordInAyah: 0, arabicText: "إِيَّاكَ"),
            HifzPassageWord(surah: 1, ayah: 5, wordInAyah: 1, arabicText: "نَعْبُدُ"),
            HifzPassageWord(surah: 1, ayah: 6, wordInAyah: 0, arabicText: "ٱهْدِنَا"),
            HifzPassageWord(surah: 1, ayah: 6, wordInAyah: 1, arabicText: "ٱلصِّرَٰطَ"),
            HifzPassageWord(surah: 1, ayah: 7, wordInAyah: 0, arabicText: "صِرَٰطَ"),
            HifzPassageWord(surah: 1, ayah: 7, wordInAyah: 1, arabicText: "ٱلَّذِينَ"),
            HifzPassageWord(surah: 2, ayah: 1, wordInAyah: 0, arabicText: "الٓمٓ"),
        ]

        controller.preparePassage(title: "Al-Fatihah -> Al-Baqarah", passageWords: passage, hideText: true)
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(controller.uiState.phase, .listening, "Follow-along session must enter .listening before peeking.")

        // 1. Consecutive multi-tap `peekNextWord()` through 1:1 (words 1..4) and across ayah boundary to 1:2:1.
        controller.peekNextWord()
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 1, position: 1))
        controller.peekNextWord()
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 1, position: 2))
        controller.peekNextWord()
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 1, position: 3))
        controller.peekNextWord()
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 1, position: 4))
        controller.peekNextWord()
        XCTAssertEqual(
            controller.uiState.revealedThrough,
            HifzRevealedThrough(surah: 1, ayah: 2, position: 1),
            "MAJOR-1: 5th peekNextWord must advance across ayah boundary from 1:1:4 -> 1:2:1."
        )

        // 2. Consecutive multi-tap `peekNextAyah()` finishes 1:2, then advances 1:3 -> 1:4.
        controller.peekNextAyah()
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 2, position: UInt16.max))
        controller.peekNextAyah()
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 3, position: UInt16.max))
        controller.peekNextAyah()
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 4, position: UInt16.max))

        // 3. `peekNextWord()` immediately after `peekNextAyah()` advances to word 1 of the NEXT ayah (1:5:1).
        controller.peekNextWord()
        XCTAssertEqual(
            controller.uiState.revealedThrough,
            HifzRevealedThrough(surah: 1, ayah: 5, position: 1),
            "MAJOR-1: peekNextWord after peekNextAyah must reveal word 1 of the next ayah (1:5:1)."
        )

        // 4. Advance across the Surah 1 -> Surah 2 boundary (`1:7` -> `2:1`) and beyond the local passage (`2:2`).
        controller.peekNextAyah() // finishes 1:5
        controller.peekNextAyah() // reveals 1:6
        controller.peekNextAyah() // reveals 1:7
        XCTAssertEqual(controller.uiState.revealedThrough, HifzRevealedThrough(surah: 1, ayah: 7, position: UInt16.max))

        controller.peekNextWord() // crosses surah boundary -> 2:1:1!
        XCTAssertEqual(
            controller.uiState.revealedThrough,
            HifzRevealedThrough(surah: 2, ayah: 1, position: 1),
            "MAJOR-1: peekNextWord after 1:7 must cross surah boundary to 2:1:1."
        )

        controller.peekNextAyah() // extends beyond local passage (2:1) into 2:2 via ReferenceIndex!
        XCTAssertEqual(
            controller.uiState.revealedThrough,
            HifzRevealedThrough(surah: 2, ayah: 2, position: UInt16.max),
            "MAJOR-1: peekNextAyah after 2:1 must advance into 2:2 even past the local passage slice."
        )

        // Every single advance (14 taps total) MUST have been logged in `controller.recordedPeeks`!
        XCTAssertEqual(controller.recordedPeeks.count, 14, "MAJOR-1: Every advancing peek tap must be recorded.")
        XCTAssertEqual(controller.recordedPeeks[4].surah, 1)
        XCTAssertEqual(controller.recordedPeeks[4].ayah, 2)
        XCTAssertEqual(controller.recordedPeeks[4].kind, "word")
        XCTAssertEqual(controller.recordedPeeks[12].surah, 2)
        XCTAssertEqual(controller.recordedPeeks[12].ayah, 1)
        XCTAssertEqual(controller.recordedPeeks[12].kind, "word")
        XCTAssertEqual(controller.recordedPeeks[13].surah, 2)
        XCTAssertEqual(controller.recordedPeeks[13].ayah, 2)
        XCTAssertEqual(controller.recordedPeeks[13].kind, "ayah")

        // Verify all 14 peeks persist cleanly to Rust `RecitationLog` v4 on stop.
        await controller.stopFollowAlongAsync(reason: .user)
        let takeId = try XCTUnwrap(controller.uiState.lastTakeId)
        let savedTake = try XCTUnwrap(try logAdapter.getRecitationTake(takeId: takeId))
        XCTAssertEqual(savedTake.peeks.count, 14, "MAJOR-1: All 14 multi-tap peeks must persist in RecitationLog v4.")
    }

    // MAJOR-2: With an observer mirroring `BayaanAppMain.CoordinatorEngineObserver`:
    // (a) `playSurah` / `playVerse` / `loadQueue` executes `backend.execute(.loadAndPlay)` EXACTLY ONCE
    //     and preserves subsequent `seekToAyah` positions without async echo overwrite;
    // (b) starting playback while Tilawa follow-along is listening dispatches `.stopRecitation` and
    //     synchronously stops `audioCapture` BEFORE `AVAudioSession` switches to `.playback` and playback starts!
    @MainActor
    func testAudioPlayerExecutesLoadAndPlayOnceWithObserverAndStopsRecitationBeforeSessionSwitch() async throws {
        final class MirrorCoordinatorObserver: BayaanCoreModels.EngineObserver, @unchecked Sendable {
            let coordinator: BayaanAudioSessionCoordinator
            init(coordinator: BayaanAudioSessionCoordinator) {
                self.coordinator = coordinator
            }
            func onEngineEvent(_ event: BayaanCoreModels.EngineEvent) {
                if case let .audioTransition(transition) = event {
                    Task { @MainActor [coordinator] in
                        coordinator.applyEffects(from: transition)
                    }
                }
            }
        }

        let (manager, tempRoot) = try makeInstalledV1BundleModelManager(includeJudge: true)
        defer { try? FileManager.default.removeItem(atPath: tempRoot.path) }

        let appEngine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let observer = MirrorCoordinatorObserver(coordinator: coord)
        try appEngine.setObserver(observer)
        defer { try? appEngine.clearObserver() }

        let audioBackend = RecordingAudioExecutionBackend()
        let player = BayaanAudioPlayer(
            engine: appEngine,
            backend: audioBackend,
            audioSessionCoordinator: coord
        )

        let hifzBackend = try TestLiveRustHifzBackend(refBytes: Data(sampleCrossSurahRefJson.utf8))
        let capture = MockAudioCaptureSource()
        let inference = DualMutexMockInferenceBackend(judgeDelayMs: 0, initiallyLoaded: true)
        let controller = IosRecitationController(
            modelManager: manager,
            audioCapture: capture,
            engine: hifzBackend,
            inference: inference,
            appEngine: appEngine,
            audioSessionCoordinator: coord
        )

        // 1. Start active Tilawa follow-along (`coord.currentMode == .micCapture`, `capture.isCapturing == true`).
        controller.preparePassage(
            title: "Al-Fatihah 1:1",
            passageWords: [
                HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "بِسْمِ"),
                HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 1, arabicText: "ٱللَّهِ"),
            ],
            hideText: false
        )
        controller.startRecitation()
        for _ in 0..<30 where controller.uiState.phase != .listening {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(controller.activeMode, .followAlong)
        XCTAssertEqual(coord.currentMode, .micCapture)
        XCTAssertTrue(capture.isCapturing)

        // 2. Instrument strict ordering timeline across capture teardown, AVAudioSession switch, and `.loadAndPlay`.
        var timeline: [String] = []
        capture.setOnStopCapture {
            MainActor.assumeIsolated {
                timeline.append("stopCapture:mode=\(coord.currentMode.rawValue)")
            }
        }
        audioBackend.onExecute = { effect in
            if case .loadAndPlay = effect {
                timeline.append("loadAndPlay:mode=\(coord.currentMode.rawValue):capturing=\(capture.isCapturing)")
            }
        }
        audioBackend.executedEffects.removeAll()

        // 3. Start Quran surah playback while Tilawa follow-along is listening.
        let fatiha = BayaanCoreModels.SurahMeta(
            id: 1,
            name: "Al-Fatihah",
            nameArabic: "الفاتحة",
            translatedNameEnglish: "The Opener",
            revelationPlace: .makkah,
            versesCount: 7,
            startPage: 1,
            endPage: 1,
            juzStart: 1
        )
        player.playSurah(fatiha)

        // Wait for async `MirrorCoordinatorObserver` tasks + follow-along async stop cleanup to settle.
        try await Task.sleep(nanoseconds: 100_000_000)

        let loadAndPlayCount1 = audioBackend.executedEffects.filter {
            if case .loadAndPlay = $0 { return true }
            return false
        }.count
        XCTAssertEqual(
            loadAndPlayCount1,
            1,
            "MAJOR-2: playSurah with CoordinatorEngineObserver MUST execute .loadAndPlay EXACTLY ONCE (not twice!)."
        )
        XCTAssertEqual(
            timeline.first,
            "stopCapture:mode=micCapture",
            "MAJOR-2: .stopRecitation MUST stop AVAudioEngine BEFORE AVAudioSession transitions from .micCapture to .playback."
        )
        XCTAssertTrue(
            timeline.contains("loadAndPlay:mode=playback:capturing=false"),
            "MAJOR-2: .loadAndPlay MUST execute AFTER capture stopped and AFTER session transitioned to .playback. Timeline=\(timeline)"
        )
        XCTAssertEqual(controller.activeMode, .none, "MAJOR-2: Active Tilawa follow-along must be stopped when playback starts.")
        XCTAssertEqual(coord.currentMode, .playback)

        // 4. Verify `playVerse` + immediate `seekToAyah` executes `.loadAndPlay` EXACTLY ONCE and
        //    preserves the sought position even after the async observer echo arrives!
        audioBackend.executedEffects.removeAll()
        // @ai-start
        player.loadQueue(
            source: .mushaf,
            tracks: [
                BayaanCoreModels.AudioTrack(
                    id: "mushaf-echo-1", source: .mushaf, title: "Al-Fatihah 1:4", subtitle: "R", artist: "R",
                    url: "https://example.com/001.mp3", surah: 1, ayah: 4
                ),
            ],
            autoPlay: true
        )
        // @ai-end
        player.setTimestamps([
            AyahTimestamp(surahNumber: 1, ayahNumber: 1, timestampFromMs: 0, timestampToMs: 5_000),
            AyahTimestamp(surahNumber: 1, ayahNumber: 2, timestampFromMs: 5_000, timestampToMs: 10_000),
            AyahTimestamp(surahNumber: 1, ayahNumber: 3, timestampFromMs: 10_000, timestampToMs: 15_000),
            AyahTimestamp(surahNumber: 1, ayahNumber: 4, timestampFromMs: 15_000, timestampToMs: 21_000),
        ])
        player.seekToAyah(4)
        XCTAssertEqual(player.playbackState.positionMs, 15_000)

        try await Task.sleep(nanoseconds: 100_000_000)

        let loadAndPlayCount2 = audioBackend.executedEffects.filter {
            if case .loadAndPlay = $0 { return true }
            return false
        }.count
        XCTAssertEqual(
            loadAndPlayCount2,
            1,
            "MAJOR-2: playVerse with CoordinatorEngineObserver MUST execute .loadAndPlay EXACTLY ONCE."
        )
        XCTAssertEqual(
            player.playbackState.positionMs,
            15_000,
            "MAJOR-2: Async observer echo MUST NOT overwrite post-timestamp ayah seek back to 0 ms."
        )
    }

    // MINOR-1: `RecitationPracticeSheetView` MUST prompt an actionable model-download CTA when
    // `!isV1BundleReady` rather than stalling indefinitely on an `.idle` spinner ("Getting ready…").
    @MainActor
    func testPracticeSheetPromptsDownloadWhenOfflineModelsMissingAndAutoStartsWhenReady() throws {
        XCTAssertEqual(
            RecitationPracticeSheetView.resolveInitialAction(autoStart: true, isV1BundleReady: false),
            .promptDownloadModel,
            "MINOR-1: Missing offline models must present download CTA instead of indefinite idle spinner."
        )
        XCTAssertEqual(
            RecitationPracticeSheetView.resolveInitialAction(autoStart: false, isV1BundleReady: false),
            .promptDownloadModel,
            "MINOR-1: Even with autoStart=false, missing offline models must prompt model download."
        )
        XCTAssertEqual(
            RecitationPracticeSheetView.resolveInitialAction(autoStart: true, isV1BundleReady: true),
            .autoStartListening,
            "Installed v1 bundle with autoStart=true must begin practice immediately."
        )
        XCTAssertEqual(
            RecitationPracticeSheetView.resolveInitialAction(autoStart: false, isV1BundleReady: true),
            .readyToStartManually,
            "Installed v1 bundle with autoStart=false must present manual Start practice CTA instead of idle spinner."
        )
    }

    // Wave 5: Whole-Quran Free-Recitation Acquire -> Lock -> Auto Page-Turn (Page 531 -> Page 1)
    func testFreeRecitationAcquireLockAndAutoPageTurnFromOtherPage() throws {
        let refBytes = Data(sampleCrossSurahRefJson.utf8)
        let backend = try TestLiveRustHifzBackend(refBytes: refBytes)
        // Open Mushaf on Page 531 (Surah 55 Ar-Rahman) with soft page hint `(55, 13..=16)`.
        backend.setCurrentMushafPage(531)
        let initial = backend.startFreeFollowSessionV1(
            hint: BayaanCoreModels.VerseKey(surah: 55, ayah: 13),
            pageAyat: [
                BayaanCoreModels.VerseKey(surah: 55, ayah: 13),
                BayaanCoreModels.VerseKey(surah: 55, ayah: 16),
            ],
            hideText: false,
            enableSecondLook: false,
            checkMistakes: true
        )
        XCTAssertTrue(initial.isEmpty, "Free recitation must start unlocked with empty snapshot")
        XCTAssertFalse(backend.isFollowLocked(), "Must start unlocked (Finding your place...)")
        XCTAssertNil(backend.checkAutoPageTurn(script: .madani1421), "Must not turn page before lock")

        // User recites Al-Fatihah 1:1 + 1:2 while opened on Page 531!
        let fatihahPh = "بiسمi|لAهi|رaحمAنi|رaحIم|ءaلحaمدu|لiلAهi|رaبi|عAلaمIن"
        let (logitsLe, frames) = syntheticTilawaLogitsLe(compactPhonemes: fatihahPh)
        let diff = backend.feedCtcLogitsLe(logitsLe, frames: frames, vocab: 38, nowMs: 1_500)

        XCTAssertTrue(backend.isFollowLocked(), "Must lock onto Al-Fatihah once recited")
        XCTAssertTrue(diff.newMistakes.isEmpty, "Must emit ZERO false mistakes on Page 531 while acquiring Al-Fatihah")
        XCTAssertTrue(backend.activeMarks().isEmpty)

        let snap = backend.followSnapshot()
        XCTAssertFalse(snap.isEmpty)
        XCTAssertEqual(snap.first?.surah, 1)
        XCTAssertEqual(snap.first?.ayah, 1)

        let turn = backend.checkAutoPageTurn(script: .madani1421)
        XCTAssertEqual(turn?.fromPage, 531)
        XCTAssertEqual(turn?.toPage, 1, "Must automatically turn Mushaf from Page 531 to Page 1 (Al-Fatihah)")
    }

    // Wave 6: Bare Basmala + breath pause MUST NEVER false-lock onto Al-Fatihah; mid-take Basmala
    // drops lock cleanly and relocates to another Surah with auto page-turn and ZERO false mistakes.
    func testFreeRecitationBasmalaPauseNeverFalseLocksFatihahAndRelocatesCleanly() throws {
        let refBytes = Data(sampleCrossSurahRefJson.utf8)
        let backend = try TestLiveRustHifzBackend(refBytes: refBytes)
        backend.setCurrentMushafPage(531)
        let initial = backend.startFreeFollowSessionV1(
            hint: BayaanCoreModels.VerseKey(surah: 55, ayah: 13),
            pageAyat: [
                BayaanCoreModels.VerseKey(surah: 55, ayah: 13),
                BayaanCoreModels.VerseKey(surah: 55, ayah: 16),
            ],
            hideText: false,
            enableSecondLook: false,
            checkMistakes: true
        )
        XCTAssertTrue(initial.isEmpty)
        XCTAssertFalse(backend.isFollowLocked())

        // 1. Reader says bare Basmala then takes a 2.0s breath pause -> MUST stay unlocked!
        let basmalaPh = "بiسمi|لAهi|رaحمAنi|رaحIم"
        let (basmalaLogits, basmalaFrames) = syntheticTilawaLogitsLe(compactPhonemes: basmalaPh)
        let basDiff = backend.feedCtcLogitsLe(basmalaLogits, frames: basmalaFrames, vocab: 38, nowMs: 1_000)
        XCTAssertFalse(backend.isFollowLocked(), "Bare Basmala must NEVER false-lock onto Al-Fatihah 1:1")
        XCTAssertTrue(basDiff.newMistakes.isEmpty)

        let pauseStep = backend.feedPcmChunkLe(ambientSilenceLe(ms: 2_000), nowMs: 3_000)
        XCTAssertFalse(backend.isFollowLocked(), "Breath pause after bare Basmala must NEVER false-lock onto Al-Fatihah 1:1")
        XCTAssertTrue(pauseStep.wordUpdates.isEmpty)

        // 2. Reader recites Surah 55:13 -> locks cleanly onto 55:13 with 0 false mistakes!
        let rahmanPh = "فaبiءaيi|ءAلAءi|رaبiكuمA|تuكaذiبAن"
        let (rahLogits, rahFrames) = syntheticTilawaLogitsLe(compactPhonemes: rahmanPh)
        let rahDiff = backend.feedCtcLogitsLe(rahLogits, frames: rahFrames, vocab: 38, nowMs: 4_500)
        XCTAssertTrue(backend.isFollowLocked())
        XCTAssertEqual(backend.followSnapshot().first?.surah, 55)
        XCTAssertTrue(rahDiff.newMistakes.isEmpty)
        XCTAssertTrue(backend.activeMarks().isEmpty)

        // 3. Mid-take Basmala while locked on 55:13 drops lock cleanly (no false mistakes), then
        //    Al-Fatihah 1:2 re-locks onto 1:1 and triggers auto page-turn 531 -> 1!
        let midBasDiff = backend.feedCtcLogitsLe(basmalaLogits, frames: basmalaFrames, vocab: 38, nowMs: 6_000)
        XCTAssertFalse(backend.isFollowLocked(), "Mid-take Basmala must drop lock cleanly to acquire next Surah")
        XCTAssertTrue(midBasDiff.newMistakes.isEmpty)

        let fatihah2Ph = "ءaلحaمدu|لiلAهi|رaبi|عAلaمIن"
        let (f2Logits, f2Frames) = syntheticTilawaLogitsLe(compactPhonemes: fatihah2Ph)
        let f2Diff = backend.feedCtcLogitsLe(f2Logits, frames: f2Frames, vocab: 38, nowMs: 7_500)
        XCTAssertTrue(backend.isFollowLocked())
        XCTAssertEqual(backend.followSnapshot().first?.surah, 1)
        XCTAssertTrue(f2Diff.newMistakes.isEmpty)
        XCTAssertTrue(backend.activeMarks().isEmpty)

        let turn = backend.checkAutoPageTurn(script: .madani1421)
        XCTAssertEqual(turn?.fromPage, 531)
        XCTAssertEqual(turn?.toPage, 1, "Relocating from Surah 55 to Al-Fatihah must trigger auto page-turn 531 -> 1")
    }
}
