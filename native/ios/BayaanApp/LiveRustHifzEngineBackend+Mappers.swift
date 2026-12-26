import BayaanCoreModels
import BayaanFFI
import BayaanUI
import Foundation

extension LiveRustHifzEngineBackend {
    // MARK: - Private Rust -> BayaanUI Hifz Mappers

    static func toFfiScript(_ script: BayaanCoreModels.MushafScript) -> BayaanFFI.MushafScript {
        switch script {
        case .madani1405: return .madani1405
        case .madani1421: return .madani1421
        case .madani1441: return .madani1441
        case .indoPak: return .indoPak
        case .qcfV1: return .qcfV1
        case .qcfV2: return .qcfV2
        }
    }

    static func toFfiEngineVersion(_ v: TilawaEngineVersion) -> BayaanFFI.FfiTilawaEngineVersion {
        v == .v0 ? .v0 : .v1
    }

    static func mapEngineVersion(_ v: BayaanFFI.FfiTilawaEngineVersion) -> TilawaEngineVersion {
        v == .v0 ? .v0 : .v1
    }

    static func mapWordState(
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

    static func mapJudgeRequestLe(_ req: BayaanFFI.FfiHifzJudgeRequestLe) -> HifzJudgeRequestLe {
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

    static func mapJudgeAnswer(_ a: BayaanFFI.FfiHifzJudgeAnswer) -> HifzJudgeAnswer {
        switch a {
        case .fits: return .fits
        case .wrong: return .wrong
        case .absent: return .absent
        case .neither: return .neither
        }
    }

    static func mapPcmStepLe(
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
            judgeRequests: step.judgeRequests.map(mapJudgeRequestLe),
            shouldStopReason: step.shouldStopReason.map(mapPracticeStopReason)
        )
    }

    static func mapMistake(_ m: BayaanFFI.FfiHifzMistakeLogEntry) -> HifzMistakeEntry {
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

    static func mapStepDiffLe(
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

    static func mapStepDiffLegacy(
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

    static func mapWordMark(_ m: BayaanFFI.FfiHifzWordMark) -> HifzWordMark {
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

    static func toFfiWordMark(_ m: HifzWordMark) -> BayaanFFI.FfiHifzWordMark {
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

    static func mapStopReason(_ r: BayaanFFI.FfiHifzStopReason) -> HifzStopReason {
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

    static func mapLifecycleState(_ s: BayaanFFI.FfiHifzLifecycleState) -> HifzLifecycleState {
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

    static func mapIdentifyStatus(_ s: BayaanFFI.FfiIdentifyStatus) -> IdentifyStatusKind {
        switch s {
        case .listening: return .listening
        case .found: return .found
        case .notFound: return .notFound
        case .stopped: return .stopped
        }
    }

    static func mapIdentifyCandidate(_ c: BayaanFFI.FfiIdentifyCandidate) -> IdentifyCandidateModel {
        IdentifyCandidateModel(
            surah: c.surah,
            ayah: c.ayah,
            confidence: c.confidence,
            matchedWords: c.matchedWords,
            totalWords: c.totalWords,
            twins: c.twins.map { BayaanCoreModels.VerseKey(surah: $0.surah, ayah: $0.ayah) }
        )
    }

    static func mapIdentifyWordProgress(_ wp: BayaanFFI.FfiIdentifyWordProgress) -> IdentifyWordProgressModel {
        IdentifyWordProgressModel(
            surah: wp.surah,
            ayah: wp.ayah,
            wordIndex: wp.wordIndex,
            totalWords: wp.totalWords,
            matchedIndices: wp.matchedIndices
        )
    }

    static func mapPracticeFlag(_ f: BayaanFFI.FfiPracticeCorrectionFlag) -> PracticeCorrectionFlagModel {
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

    static func mapPracticeOutcome(_ o: BayaanFFI.FfiPracticeOutcome) -> PracticeOutcomeKind {
        switch o {
        case .clean: return .clean
        case .flagged: return .flagged
        case .partial: return .partial
        case .other: return .other
        case .nothing: return .nothing
        }
    }

    static func mapPracticeStopReason(_ r: BayaanFFI.FfiPracticeStopReason) -> PracticeStopReasonKind {
        switch r {
        case .notFound: return .notFound
        case .completed: return .completed
        case .user: return .user
        }
    }
}
