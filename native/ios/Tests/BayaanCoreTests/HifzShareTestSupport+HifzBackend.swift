import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import CoreGraphics
import Foundation
import ImageIO
import XCTest

// MARK: - Live Rust Adapters for BayaanCoreTests (Zero Swift Fallbacks)

final class TestLiveRustHifzBackend: HifzEngineBackend, @unchecked Sendable {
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

    // @ai-start
    /// Marks at once what the second look would confirm, for a test that feeds text and has no audio for it.
    private let marksWithoutSecondLook: Bool

    init(refBytes: Data, marksWithoutSecondLook: Bool = false) throws {
        self.marksWithoutSecondLook = marksWithoutSecondLook
        // @ai-end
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
                enableSecondLook: enableSecondLook && !marksWithoutSecondLook,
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
