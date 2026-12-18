import BayaanCoreModels
import Foundation
import SwiftUI

/// Verbatim on-device Tilawa v5 (`@tilawa/core@2.5.1`) & legacy v2.1/`secondLook` model registry
/// matching `services/recitation/v1/assets.ts` and Rust `crates/bayaan-content/src/downloads.rs`.
public enum HifzModelArtifact: String, CaseIterable, Codable, Sendable, Identifiable {
    case tilawaV5Reference = "tilawa-v5-reference"
    case tilawaV3Full = "tilawa-v3-full"
    case tilawaV3Lite = "tilawa-v3-lite"
    case tilawaV5Verifier = "tilawa-v5-verifier"
    // Legacy v2.1 + secondLook artifacts kept for compatibility with existing tests & Identify/Practice fallback.
    case tilawaV2Reference = "tilawa-v1-reference"
    case tilawaV2Full = "tilawa-v1-model"
    case secondLookJudge = "tilawa-second-look"

    /// Canonical Tilawa v5 UI download sizes (`constants/recitation.ts`).
    public static let v5FullDownloadMB: Int = 79
    public static let v5LiteDownloadMB: Int = 36
    public static var v5DeviceDownloadMB: Int { TilawaV5Tier.resolve().downloadMB }

    /// Legacy v2.1 UI download size constants retained for compatibility.
    public static let v1FollowerMB: Int = 76
    public static let v1TotalDownloadMB: Int = 112

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .tilawaV5Reference: return "Quran Phonetic Reference (ref-v3)"
        case .tilawaV3Full: return "Tilawa v5 Recitation Model (Full)"
        case .tilawaV3Lite: return "Tilawa v5 Recitation Model (Lite)"
        case .tilawaV5Verifier: return "Tilawa v5 Pronunciation Verifier"
        case .tilawaV2Full: return "Tilawa v2.1 Recitation Model"
        case .tilawaV2Reference: return "Quran Phonetic Reference (ref-v3)"
        case .secondLookJudge: return "Second-Look Mistake Verifier"
        }
    }

    public var fileName: String {
        switch self {
        case .tilawaV5Reference: return "ref-v3.json"
        case .tilawaV3Full: return "tilawa-v3-full-c16-l256-int8-1.onnx"
        case .tilawaV3Lite: return "tilawa-v3-lite-c16-l256-int8-1.onnx"
        case .tilawaV5Verifier: return "tilawa-v5-word-microscope-int8-1.onnx"
        case .tilawaV2Full: return "tilawa-v2-full-c16-l128-int8-1.onnx"
        case .tilawaV2Reference: return "ref-v3.json"
        case .secondLookJudge: return "quran-asr-small.int8.onnx"
        }
    }

    /// Exact relative path under `Documents/` matching Rust `downloads.rs` & RN `v1/assets.ts`.
    public var relativePath: String {
        switch self {
        case .tilawaV5Reference: return "recitation/v1/ref-v3.json"
        case .tilawaV3Full: return "recitation/v1/tilawa-v3-full-c16-l256-int8-1.onnx"
        case .tilawaV3Lite: return "recitation/v1/tilawa-v3-lite-c16-l256-int8-1.onnx"
        case .tilawaV5Verifier: return "recitation/v1/tilawa-v5-word-microscope-int8-1.onnx"
        case .tilawaV2Full: return "recitation/v1/tilawa-v2-full-c16-l128-int8-1.onnx"
        case .tilawaV2Reference: return "recitation/v1/ref-v3.json"
        case .secondLookJudge: return "recitation/quran-asr-small.int8.onnx"
        }
    }

    /// Relative path inside the `recitation/` root directory.
    public var pathInsideRecitationDir: String {
        switch self {
        case .tilawaV5Reference: return "v1/ref-v3.json"
        case .tilawaV3Full: return "v1/tilawa-v3-full-c16-l256-int8-1.onnx"
        case .tilawaV3Lite: return "v1/tilawa-v3-lite-c16-l256-int8-1.onnx"
        case .tilawaV5Verifier: return "v1/tilawa-v5-word-microscope-int8-1.onnx"
        case .tilawaV2Full: return "v1/tilawa-v2-full-c16-l128-int8-1.onnx"
        case .tilawaV2Reference: return "v1/ref-v3.json"
        case .secondLookJudge: return "quran-asr-small.int8.onnx"
        }
    }

    public var downloadURL: URL? {
        switch self {
        case .tilawaV5Reference:
            return URL(string: "https://raw.githubusercontent.com/yazinsai/tilawa/v2.5.1/packages/tilawa-core/assets/ref-v3.json")
        case .tilawaV3Full:
            return URL(string: "https://github.com/yazinsai/tilawa/releases/download/models-v3/tilawa-v3-full-c16-l256-int8-1.onnx")
        case .tilawaV3Lite:
            return URL(string: "https://github.com/yazinsai/tilawa/releases/download/models-v3/tilawa-v3-lite-c16-l256-int8-1.onnx")
        case .tilawaV5Verifier:
            return URL(string: "https://github.com/yazinsai/tilawa/releases/download/models-v3/tilawa-v5-word-microscope-int8-1.onnx")
        case .tilawaV2Full:
            return URL(string: "https://github.com/yazinsai/tilawa/releases/download/models-v2/tilawa-v2-full-c16-l128-int8-1.onnx")
        case .tilawaV2Reference:
            return URL(string: "https://raw.githubusercontent.com/yazinsai/tilawa/v2.1.0/packages/tilawa-core/assets/ref-v3.json")
        case .secondLookJudge:
            return URL(string: "https://huggingface.co/Abdou/quran-asr-small/resolve/004f898639f3127a74eac1b898a2cb3ef0b5268d/model.int8.onnx")
        }
    }

    public var expectedBytes: Int64 {
        switch self {
        case .tilawaV5Reference: return 8_517_268
        case .tilawaV3Full: return 68_114_094
        case .tilawaV3Lite: return 24_869_045
        case .tilawaV5Verifier: return 2_293_351
        case .tilawaV2Full: return 67_805_289
        case .tilawaV2Reference: return 8_517_218
        case .secondLookJudge: return 36_081_762
        }
    }

    /// Expected lowercase hex SHA-256 digest.
    public var sha256Hex: String? {
        switch self {
        case .tilawaV5Reference:
            return "9e9cdfa8e6cf394306b0980d9a0db33040aa187fbb1ad2c797271eaf555ed077"
        case .tilawaV3Full:
            return "411d8e8b2767953c456bb0fe1daa937b7de8631f8e88e8fbed647c3b09c4f6b0"
        case .tilawaV3Lite:
            return "532f6195f75e4801ce4f99797de891debc5dc6bde27d9cfc4d9a8ab87409533a"
        case .tilawaV5Verifier:
            return "419d9d508b8898e015043e64611961d63cbcee956f963f965b62f63827058013"
        case .tilawaV2Full:
            return "755f72bd74d7a1867823ad1a5849c04439454a0fbf571713a49168a01c157f8a"
        case .tilawaV2Reference:
            return "e99a307aec4fd5d5d5bf8f3ad0d9dcb7f6f92c92f3e98c56a0ece874482d1c37"
        case .secondLookJudge:
            return "88f9df290d57b8890275d79187b77515aeeb12626a42bc76cbd0f8bfcaff00f0"
        }
    }

    public var isRequired: Bool { true }

    /// Tilawa v5 download order matching RN `services/recitation/v1/assets.ts` (zero `secondLook`).
    public static func v5BundleArtifacts(for tier: TilawaV5Tier = TilawaV5Tier.resolve()) -> [HifzModelArtifact] {
        [.tilawaV5Reference, tier.acousticArtifact, .tilawaV5Verifier]
    }

    public static func v5TotalBytes(for tier: TilawaV5Tier = TilawaV5Tier.resolve()) -> Int64 {
        v5BundleArtifacts(for: tier).reduce(0) { $0 + $1.expectedBytes }
    }

    /// Legacy v2.1 download lists retained for compatibility.
    public static let coreArtifacts: [HifzModelArtifact] = [.tilawaV2Reference, .tilawaV2Full]
    public static let v1BundleArtifacts: [HifzModelArtifact] = [.tilawaV2Reference, .tilawaV2Full, .secondLookJudge]
    public static let coreTotalBytes: Int64 = coreArtifacts.reduce(0) { $0 + $1.expectedBytes }
    public static let fullTotalBytes: Int64 = v1BundleArtifacts.reduce(0) { $0 + $1.expectedBytes }
}

/// Legacy compatibility enum retained only for existing `HifzEngineBackend` call sites;
/// production UI uses the single `origin/develop` `recitationHideText: Bool` toggle.
public enum HifzMaskMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case hideAll
    case blurWords
    case firstWordOnly
    case progressiveReveal

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .hideAll: return "Hide Text"
        case .blurWords: return "Blur"
        case .firstWordOnly: return "First Word"
        case .progressiveReveal: return "Show Text"
        }
    }
}

public enum HifzWordStatus: String, Codable, Sendable {
    case pending
    case revealed
    case current
    case mistake
    case skipped
}

public enum HifzWordVisibility: String, Codable, Sendable {
    case hidden
    case blurred
    case visible
}

public enum HifzMistakeKind: String, Codable, Sendable {
    case wrong
    case omitted
    case added

    public var toMarkKind: RecitationMarkKind {
        switch self {
        case .wrong: return .wrong
        case .omitted: return .missed
        case .added: return .added
        }
    }
}

public struct HifzWordState: Hashable, Codable, Sendable, Identifiable {
    public var id: Int { index }
    public let index: Int
    public let surah: UInt16
    public let ayah: UInt16
    /// 0-based word index inside `(surah, ayah)` as returned by `bayaan-hifz`.
    public let wordInAyah: UInt16
    public let arabicText: String
    public var status: HifzWordStatus
    public var visibility: HifzWordVisibility
    public var peeked: Bool

    /// 1-based Hafs word position matching Mushaf canvases & `RecitationLog` v4.
    public var wordPosition1Based: UInt16 {
        wordInAyah &+ 1
    }

    public init(
        index: Int,
        surah: UInt16,
        ayah: UInt16,
        wordInAyah: UInt16,
        arabicText: String,
        status: HifzWordStatus = .pending,
        visibility: HifzWordVisibility = .hidden,
        peeked: Bool = false
    ) {
        self.index = index
        self.surah = surah
        self.ayah = ayah
        self.wordInAyah = wordInAyah
        self.arabicText = arabicText
        self.status = status
        self.visibility = visibility
        self.peeked = peeked
    }
}

public struct HifzMistakeEntry: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(surah):\(ayah):\(wordInAyah):\(index):\(kind.rawValue)" }
    public let surah: UInt16
    public let ayah: UInt16
    /// 0-based word index inside `(surah, ayah)`.
    public let wordInAyah: UInt16
    public let index: Int
    public let kind: HifzMistakeKind
    public let confidence: Float
    public let resolved: Bool
    public let dismissed: Bool

    /// 1-based Hafs word position.
    public var wordPosition1Based: UInt16 {
        wordInAyah &+ 1
    }

    public init(
        surah: UInt16,
        ayah: UInt16,
        wordInAyah: UInt16,
        index: Int,
        kind: HifzMistakeKind,
        confidence: Float,
        resolved: Bool = false,
        dismissed: Bool = false
    ) {
        self.surah = surah
        self.ayah = ayah
        self.wordInAyah = wordInAyah
        self.index = index
        self.kind = kind
        self.confidence = confidence
        self.resolved = resolved
        self.dismissed = dismissed
    }
}

public struct HifzAyahSummary: Hashable, Codable, Sendable {
    public let surah: UInt16
    public let ayah: UInt16
    public let words: Int
    public let correct: Int
    public let mistakes: Int
    public let peeked: Int

    public init(surah: UInt16, ayah: UInt16, words: Int, correct: Int, mistakes: Int, peeked: Int) {
        self.surah = surah
        self.ayah = ayah
        self.words = words
        self.correct = correct
        self.mistakes = mistakes
        self.peeked = peeked
    }
}

public struct HifzSessionSummary: Hashable, Codable, Sendable {
    public let totalWords: Int
    public let attempted: Int
    public let correct: Int
    public let wrong: Int
    public let skipped: Int
    public let peeks: Int
    public let accuracyPercent: Float
    public let progress: Float
    public let ayahs: [HifzAyahSummary]
    public let mistakeLog: [HifzMistakeEntry]

    public init(
        totalWords: Int = 0,
        attempted: Int = 0,
        correct: Int = 0,
        wrong: Int = 0,
        skipped: Int = 0,
        peeks: Int = 0,
        accuracyPercent: Float = 0,
        progress: Float = 0,
        ayahs: [HifzAyahSummary] = [],
        mistakeLog: [HifzMistakeEntry] = []
    ) {
        self.totalWords = totalWords
        self.attempted = attempted
        self.correct = correct
        self.wrong = wrong
        self.skipped = skipped
        self.peeks = peeks
        self.accuracyPercent = accuracyPercent
        self.progress = progress
        self.ayahs = ayahs
        self.mistakeLog = mistakeLog
    }

    public init(
        totalWords: Int = 0,
        attempted: Int = 0,
        correct: Int = 0,
        wrong: Int = 0,
        skipped: Int = 0,
        peeks: Int = 0,
        accuracyPercent: Float = 0,
        progress: Float = 0,
        ayahs: [HifzAyahSummary] = [],
        mistakes: [HifzMistakeEntry]
    ) {
        self.init(
            totalWords: totalWords,
            attempted: attempted,
            correct: correct,
            wrong: wrong,
            skipped: skipped,
            peeks: peeks,
            accuracyPercent: accuracyPercent,
            progress: progress,
            ayahs: ayahs,
            mistakeLog: mistakes
        )
    }
}

// MARK: - Packed Little-Endian `secondLook` 2-Pass & Streaming Models

public enum HifzJudgePass: String, Hashable, Codable, Sendable {
    case firstPass
    case paddedWord
}

public enum HifzJudgeAnswer: String, Hashable, Codable, Sendable {
    case fits
    case wrong
    case absent
    case neither
}

public struct HifzJudgeRequestLe: Hashable, Sendable {
    public let pass: HifzJudgePass
    public let wordIndex: Int
    public let surah: UInt16
    public let ayah: UInt16
    public let wordInAyah: UInt16
    /// Contiguous packed Little-Endian `float32` `[fbankFrames, 80]` bytes.
    public let fbankF32Le: Data
    public let fbankFrames: Int
    public let timeoutMs: UInt64
    /// Monotonic pending-check discriminator emitted by Rust `HifzPipeline` (`MAJOR-4`).
    public let checkId: UInt64
    /// Distinguishes an `Added` gap suspect from a regular `Word` (`Wrong`/`Omitted`) suspect on the same word.
    public let isAdded: Bool

    public init(
        pass: HifzJudgePass = .firstPass,
        wordIndex: Int,
        surah: UInt16,
        ayah: UInt16,
        wordInAyah: UInt16,
        fbankF32Le: Data,
        fbankFrames: Int,
        timeoutMs: UInt64 = 2_000,
        checkId: UInt64 = 0,
        isAdded: Bool = false
    ) {
        self.pass = pass
        self.wordIndex = wordIndex
        self.surah = surah
        self.ayah = ayah
        self.wordInAyah = wordInAyah
        self.fbankF32Le = fbankF32Le
        self.fbankFrames = fbankFrames
        self.timeoutMs = timeoutMs
        self.checkId = checkId
        self.isAdded = isAdded
    }
}

public struct HifzJudgeStep: Hashable, Sendable {
    public let diff: HifzStepDiffLe
    public let answer: HifzJudgeAnswer
    public let perLetter: Double?
    public let startFrame: Int32?
    public let endFrame: Int32?
    public let paddedRequest: HifzJudgeRequestLe?

    public init(
        diff: HifzStepDiffLe = HifzStepDiffLe(),
        answer: HifzJudgeAnswer = .neither,
        perLetter: Double? = nil,
        startFrame: Int32? = nil,
        endFrame: Int32? = nil,
        paddedRequest: HifzJudgeRequestLe? = nil
    ) {
        self.diff = diff
        self.answer = answer
        self.perLetter = perLetter
        self.startFrame = startFrame
        self.endFrame = endFrame
        self.paddedRequest = paddedRequest
    }
}

public struct HifzJudgeStats: Hashable, Codable, Sendable {
    public let wakes: UInt32
    public let firstPasses: UInt32
    public let paddedLooks: UInt32
    public let shown: UInt32
    public let cancelled: UInt32
    public let failedOpen: UInt32
    public let timeouts: UInt32
    public let droppedQueueFull: UInt32
    public let pendingCount: UInt32

    public init(
        wakes: UInt32 = 0,
        firstPasses: UInt32 = 0,
        paddedLooks: UInt32 = 0,
        shown: UInt32 = 0,
        cancelled: UInt32 = 0,
        failedOpen: UInt32 = 0,
        timeouts: UInt32 = 0,
        droppedQueueFull: UInt32 = 0,
        pendingCount: UInt32 = 0
    ) {
        self.wakes = wakes
        self.firstPasses = firstPasses
        self.paddedLooks = paddedLooks
        self.shown = shown
        self.cancelled = cancelled
        self.failedOpen = failedOpen
        self.timeouts = timeouts
        self.droppedQueueFull = droppedQueueFull
        self.pendingCount = pendingCount
    }
}

public struct HifzPcmStepLe: Hashable, Sendable {
    public let level: Float
    public let isSpeech: Bool
    public let snrDb: Float
    /// Contiguous packed Little-Endian `float32` `[windowCount, 45, 80]` bytes.
    public let fbankWindowsF32Le: Data
    public let windowCount: Int
    public let wordUpdates: [HifzWordState]
    public let judgeRequests: [HifzJudgeRequestLe]

    public init(
        level: Float = 0,
        isSpeech: Bool = false,
        snrDb: Float = 0,
        fbankWindowsF32Le: Data = Data(),
        windowCount: Int = 0,
        wordUpdates: [HifzWordState] = [],
        judgeRequests: [HifzJudgeRequestLe] = []
    ) {
        self.level = level
        self.isSpeech = isSpeech
        self.snrDb = snrDb
        self.fbankWindowsF32Le = fbankWindowsF32Le
        self.windowCount = windowCount
        self.wordUpdates = wordUpdates
        self.judgeRequests = judgeRequests
    }
}

public struct HifzTailWindows: Hashable, Sendable {
    public let fbankWindowsF32Le: Data
    public let windowCount: Int

    public init(fbankWindowsF32Le: Data = Data(), windowCount: Int = 0) {
        self.fbankWindowsF32Le = fbankWindowsF32Le
        self.windowCount = windowCount
    }
}

public struct HifzStepDiffLe: Hashable, Sendable {
    public let wordUpdates: [HifzWordState]
    public let newMistakes: [HifzMistakeEntry]
    public let judgeRequests: [HifzJudgeRequestLe]
    public let restartedAt: Int?
    public let summary: HifzSessionSummary

    public init(
        wordUpdates: [HifzWordState] = [],
        newMistakes: [HifzMistakeEntry] = [],
        judgeRequests: [HifzJudgeRequestLe] = [],
        restartedAt: Int? = nil,
        summary: HifzSessionSummary = HifzSessionSummary()
    ) {
        self.wordUpdates = wordUpdates
        self.newMistakes = newMistakes
        self.judgeRequests = judgeRequests
        self.restartedAt = restartedAt
        self.summary = summary
    }
}

public struct HifzRevealedThrough: Hashable, Codable, Sendable {
    public let surah: UInt16
    public let ayah: UInt16
    /// Last 1-based word position revealed (`UInt16.max` = whole ayah).
    public let position: UInt16

    public init(surah: UInt16, ayah: UInt16, position: UInt16) {
        self.surah = surah
        self.ayah = ayah
        self.position = position
    }

    /// Returns `true` iff `(surah, ayah, position1Based)` is at or before this reveal cursor,
    /// matching `origin/develop` `services/recitation/reveal.ts::isRevealed`.
    public func reveals(surah: UInt16, ayah: UInt16, position1Based: UInt16) -> Bool {
        if surah != self.surah { return surah < self.surah }
        if ayah != self.ayah { return ayah < self.ayah }
        return position1Based <= self.position
    }
}

public struct HifzWordMark: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(surah):\(ayah):\(word):\(kind.rawValue)" }
    public let surah: UInt16
    public let ayah: UInt16
    /// 0-based Tilawa word index inside `(surah, ayah)`.
    public let word: UInt16
    public let totalWords: UInt16
    public let kind: RecitationMarkKind
    public let status: RecitationWordMarkStatusKind
    public let sinceMs: UInt64
    /// Tilawa v5 error class (e.g. `short_vowel`, `madd_natural`, `ghunna`).
    public let errorClass: String?
    /// Expected phonetic sequence (used for `short_vowel` omission text).
    public let expected: String?
    /// Observed phonetic sequence (never shown verbatim as Quran text).
    public let observed: String?

    /// 1-based Hafs word position.
    public var wordPosition1Based: UInt16 { word &+ 1 }

    public init(
        surah: UInt16,
        ayah: UInt16,
        word: UInt16,
        totalWords: UInt16,
        kind: RecitationMarkKind,
        status: RecitationWordMarkStatusKind,
        sinceMs: UInt64 = 0,
        errorClass: String? = nil,
        expected: String? = nil,
        observed: String? = nil
    ) {
        self.surah = surah
        self.ayah = ayah
        self.word = word
        self.totalWords = totalWords
        self.kind = kind
        self.status = status
        self.sinceMs = sinceMs
        self.errorClass = errorClass
        self.expected = expected
        self.observed = observed
    }
}

public struct HifzLineWordCharSpan: Hashable, Sendable {
    public let startChar: UInt32
    public let wordEndChar: UInt32
    public let surah: UInt16
    public let ayah: UInt16
    public let wordPosition1Based: UInt16

    public init(
        startChar: UInt32,
        wordEndChar: UInt32,
        surah: UInt16,
        ayah: UInt16,
        wordPosition1Based: UInt16
    ) {
        self.startChar = startChar
        self.wordEndChar = wordEndChar
        self.surah = surah
        self.ayah = ayah
        self.wordPosition1Based = wordPosition1Based
    }
}

public struct HifzAutoPageTurn: Hashable, Sendable {
    public let fromPage: UInt16
    public let toPage: UInt16
    public let surah: UInt16
    public let ayah: UInt16
    public let wordInAyah: UInt16

    public init(fromPage: UInt16, toPage: UInt16, surah: UInt16, ayah: UInt16, wordInAyah: UInt16) {
        self.fromPage = fromPage
        self.toPage = toPage
        self.surah = surah
        self.ayah = ayah
        self.wordInAyah = wordInAyah
    }
}

public enum HifzLifecycleState: String, Hashable, Codable, Sendable {
    case idle
    case downloading
    case loading
    case listening
    case paused
    case held
    case stopping
    case error
}

public enum HifzStopReason: String, Hashable, Codable, Sendable {
    case user
    case completed
    case notFound = "not_found"
    case micSilent = "mic_silent"
    case interruption
    case background
    case superseded
    case modelRemoved = "model_removed"

    /// `SUMMARY_REASONS` matching `origin/develop` `RecitationTrackingService.ts:172-176`.
    public var triggersSummary: Bool {
        switch self {
        case .user, .micSilent, .interruption:
            return true
        case .completed, .notFound, .background, .superseded, .modelRemoved:
            return false
        }
    }
}

public enum TilawaEngineVersion: String, Hashable, Codable, Sendable {
    case v1
    case v0
}

// MARK: - Whole-Quran "Which Ayah?" Identify Models (`AyahIdentifyService.ts`)

public enum IdentifyStatusKind: String, Hashable, Codable, Sendable {
    case idle
    case downloading
    case loading
    case listening
    case paused
    case found
    case notFound
    case stopped
    case error
}

public enum IdentifyErrorCode: String, Hashable, Codable, Sendable {
    case permission
    case download
    case mic
    case interrupted
    case other

    public var messageEnglish: String {
        switch self {
        case .permission:
            return "Allow microphone access for Bayaan in Settings."
        case .download:
            return "The recognition model didn't download. Check your connection and try again."
        case .mic:
            return "The microphone stopped."
        case .interrupted:
            return "Listening stopped because another app used audio."
        case .other:
            return "Something went wrong while starting to listen."
        }
    }
}

public struct IdentifyCandidateModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(surah):\(ayah)" }
    public let surah: UInt16
    public let ayah: UInt16
    public let confidence: Float
    public let matchedWords: UInt16
    public let totalWords: UInt16
    public let twins: [VerseKey]

    public var verseKey: VerseKey { VerseKey(surah: surah, ayah: ayah) }

    public init(
        surah: UInt16,
        ayah: UInt16,
        confidence: Float,
        matchedWords: UInt16,
        totalWords: UInt16,
        twins: [VerseKey] = []
    ) {
        self.surah = surah
        self.ayah = ayah
        self.confidence = confidence
        self.matchedWords = matchedWords
        self.totalWords = totalWords
        self.twins = twins
    }
}

public struct IdentifyWordProgressModel: Hashable, Codable, Sendable {
    public let surah: UInt16
    public let ayah: UInt16
    public let wordIndex: UInt16
    public let totalWords: UInt16
    public let matchedIndices: [UInt16]

    public init(
        surah: UInt16,
        ayah: UInt16,
        wordIndex: UInt16,
        totalWords: UInt16,
        matchedIndices: [UInt16] = []
    ) {
        self.surah = surah
        self.ayah = ayah
        self.wordIndex = wordIndex
        self.totalWords = totalWords
        self.matchedIndices = matchedIndices
    }
}

public struct IdentifyUpdateModel: Hashable, Sendable {
    public let status: IdentifyStatusKind
    public let verseCandidates: [IdentifyCandidateModel]
    public let wordProgress: IdentifyWordProgressModel?
    public let matched: VerseKey?
    public let current: VerseKey?
    public let twins: [VerseKey]
    public let elapsedMs: UInt64

    public init(
        status: IdentifyStatusKind = .listening,
        verseCandidates: [IdentifyCandidateModel] = [],
        wordProgress: IdentifyWordProgressModel? = nil,
        matched: VerseKey? = nil,
        current: VerseKey? = nil,
        twins: [VerseKey] = [],
        elapsedMs: UInt64 = 0
    ) {
        self.status = status
        self.verseCandidates = verseCandidates
        self.wordProgress = wordProgress
        self.matched = matched
        self.current = current
        self.twins = twins
        self.elapsedMs = elapsedMs
    }
}

public struct IdentifySummaryModel: Hashable, Sendable {
    public let status: IdentifyStatusKind
    public let matched: VerseKey?
    public let current: VerseKey?
    public let twins: [VerseKey]
    public let candidates: [IdentifyCandidateModel]
    public let recitedAyat: [RecitationTakeAyahModel]
    public let timeToMatchMs: UInt64?
    public let listenedMs: UInt64
    public let engineVersion: TilawaEngineVersion

    public init(
        status: IdentifyStatusKind = .stopped,
        matched: VerseKey? = nil,
        current: VerseKey? = nil,
        twins: [VerseKey] = [],
        candidates: [IdentifyCandidateModel] = [],
        recitedAyat: [RecitationTakeAyahModel] = [],
        timeToMatchMs: UInt64? = nil,
        listenedMs: UInt64 = 0,
        engineVersion: TilawaEngineVersion = .v1
    ) {
        self.status = status
        self.matched = matched
        self.current = current
        self.twins = twins
        self.candidates = candidates
        self.recitedAyat = recitedAyat
        self.timeToMatchMs = timeToMatchMs
        self.listenedMs = listenedMs
        self.engineVersion = engineVersion
    }
}

public struct IdentifyUiState: Equatable, Sendable {
    public var status: IdentifyStatusKind = .idle
    public var downloadProgress: Double = 0
    public var match: VerseKey?
    public var current: VerseKey?
    public var twins: [VerseKey] = []
    public var candidates: [IdentifyCandidateModel] = []
    public var wordProgress: IdentifyWordProgressModel?
    public var micOn: Bool = false
    public var errorCode: IdentifyErrorCode?

    public init() {}
}

// MARK: - Targeted Ayah Practice Models (`PracticeService.ts`)

public enum PracticeModeKind: String, Hashable, Codable, Sendable {
    case correction
    case tracking
}

public enum PracticeOutcomeKind: String, Hashable, Codable, Sendable {
    case clean
    case flagged
    case partial
    case other
    case nothing

    public var messageEnglish: String {
        switch self {
        case .clean: return "Clean this time."
        case .flagged: return "Still worth checking:"
        case .partial: return "You stopped before the end."
        case .other: return "That sounded like a different ayah."
        case .nothing: return "Bayaan didn't hear the ayah."
        }
    }
}

public enum PracticeStopReasonKind: String, Hashable, Codable, Sendable {
    case notFound
    case completed
    case user
}

public enum PracticeCorrectionSourceKind: String, Hashable, Codable, Sendable {
    case ayahOrder = "ayah_order"
    case similarVerse = "similar_verse"
    case word
}

public enum PracticeCorrectionKind: String, Hashable, Codable, Sendable {
    case possibleSkippedAyah = "possible_skipped_ayah"
    case possibleOmission = "possible_omission"
    case possibleSubstitution = "possible_substitution"
}

public struct PracticeCorrectionFlagModel: Identifiable, Hashable, Codable, Sendable {
    public var id: String { key }
    public let kind: PracticeCorrectionKind
    public let shownKind: String
    public let surah: UInt16
    public let ayah: UInt16
    public let word: UInt16
    public let totalWords: UInt16
    public let source: PracticeCorrectionSourceKind
    public let key: String

    public var toShownFlag: RecitationShownFlagModel {
        RecitationShownFlagModel(
            key: key,
            kind: shownKind,
            surah: surah,
            ayah: ayah,
            word: word,
            totalWords: totalWords > 0 ? totalWords : nil
        )
    }

    public init(
        kind: PracticeCorrectionKind,
        shownKind: String,
        surah: UInt16,
        ayah: UInt16,
        word: UInt16,
        totalWords: UInt16,
        source: PracticeCorrectionSourceKind,
        key: String
    ) {
        self.kind = kind
        self.shownKind = shownKind
        self.surah = surah
        self.ayah = ayah
        self.word = word
        self.totalWords = totalWords
        self.source = source
        self.key = key
    }
}

public struct PracticeTargetModel: Identifiable, Hashable, Codable, Sendable {
    public var id: String {
        "\(fromSurah ?? 0):\(fromAyah ?? 0)-\(toSurah ?? 0):\(toAyah ?? 0):\(mode.rawValue)"
    }
    public let fromSurah: UInt16?
    public let fromAyah: UInt16?
    public let toSurah: UInt16?
    public let toAyah: UInt16?
    public let mode: PracticeModeKind
    public let accept: [VerseKey]
    public let timeoutMs: UInt64
    public let dismissedFlagKeys: [String]
    public let engineVersion: TilawaEngineVersion

    public var firstExpectedVerse: VerseKey? {
        guard let s = fromSurah, let a = fromAyah else { return nil }
        return VerseKey(surah: s, ayah: a)
    }

    public init(
        fromSurah: UInt16?,
        fromAyah: UInt16?,
        toSurah: UInt16? = nil,
        toAyah: UInt16? = nil,
        mode: PracticeModeKind = .correction,
        accept: [VerseKey] = [],
        timeoutMs: UInt64 = 25_000,
        dismissedFlagKeys: [String] = [],
        engineVersion: TilawaEngineVersion = .v1
    ) {
        self.fromSurah = fromSurah
        self.fromAyah = fromAyah
        self.toSurah = toSurah ?? fromSurah
        self.toAyah = toAyah ?? fromAyah
        self.mode = mode
        self.accept = accept
        self.timeoutMs = timeoutMs
        self.dismissedFlagKeys = dismissedFlagKeys
        self.engineVersion = engineVersion
    }

    public static func singleAyah(_ verseKey: VerseKey, mode: PracticeModeKind = .correction) -> PracticeTargetModel {
        PracticeTargetModel(
            fromSurah: verseKey.surah,
            fromAyah: verseKey.ayah,
            toSurah: verseKey.surah,
            toAyah: verseKey.ayah,
            mode: mode
        )
    }
}

public struct PracticeUpdateModel: Hashable, Sendable {
    public let wordUpdates: [HifzWordState]
    public let current: VerseKey?
    public let wordProgress: IdentifyWordProgressModel?
    public let verseMatches: [RecitationTakeAyahModel]
    public let newFlags: [PracticeCorrectionFlagModel]
    public let attempt: UInt32
    public let completedGraceStarted: Bool
    public let shouldStopReason: PracticeStopReasonKind?
    public let elapsedMs: UInt64

    public init(
        wordUpdates: [HifzWordState] = [],
        current: VerseKey? = nil,
        wordProgress: IdentifyWordProgressModel? = nil,
        verseMatches: [RecitationTakeAyahModel] = [],
        newFlags: [PracticeCorrectionFlagModel] = [],
        attempt: UInt32 = 1,
        completedGraceStarted: Bool = false,
        shouldStopReason: PracticeStopReasonKind? = nil,
        elapsedMs: UInt64 = 0
    ) {
        self.wordUpdates = wordUpdates
        self.current = current
        self.wordProgress = wordProgress
        self.verseMatches = verseMatches
        self.newFlags = newFlags
        self.attempt = attempt
        self.completedGraceStarted = completedGraceStarted
        self.shouldStopReason = shouldStopReason
        self.elapsedMs = elapsedMs
    }
}

public struct PracticeSummaryModel: Hashable, Sendable {
    public let outcome: PracticeOutcomeKind
    public let flags: [PracticeCorrectionFlagModel]
    public let recited: [RecitationTakeAyahModel]
    public let attempt: UInt32
    public let totalWords: UInt32
    public let correctWords: UInt32
    public let accuracyPercent: Float
    public let listenedMs: UInt64
    public let engineVersion: TilawaEngineVersion

    public init(
        outcome: PracticeOutcomeKind = .nothing,
        flags: [PracticeCorrectionFlagModel] = [],
        recited: [RecitationTakeAyahModel] = [],
        attempt: UInt32 = 1,
        totalWords: UInt32 = 0,
        correctWords: UInt32 = 0,
        accuracyPercent: Float = 0,
        listenedMs: UInt64 = 0,
        engineVersion: TilawaEngineVersion = .v1
    ) {
        self.outcome = outcome
        self.flags = flags
        self.recited = recited
        self.attempt = attempt
        self.totalWords = totalWords
        self.correctWords = correctWords
        self.accuracyPercent = accuracyPercent
        self.listenedMs = listenedMs
        self.engineVersion = engineVersion
    }
}

public enum PracticeStatusKind: String, Hashable, Codable, Sendable {
    case idle
    case downloading
    case loading
    case listening
    case paused
    case done
    case error
}

public struct PracticeUiState: Equatable, Sendable {
    public var status: PracticeStatusKind = .idle
    public var downloadProgress: Double = 0
    public var target: PracticeTargetModel?
    public var attempt: UInt32 = 1
    public var verdict: PracticeSummaryModel?
    public var errorCode: IdentifyErrorCode?

    public init() {}
}

// MARK: - Recitation Summary Sheet Payload (`RecitationSummarySheet.tsx`)

public struct RecitationSummaryMarkItem: Identifiable, Hashable, Codable, Sendable {
    public var id: String { "\(surah):\(ayah):\(wordPosition1Based):\(kind.rawValue):\(status.rawValue)" }
    public let surah: UInt16
    public let ayah: UInt16
    /// 1-based Hafs word position within `(surah, ayah)`.
    public let wordPosition1Based: UInt16
    public let kind: RecitationMarkKind
    public let status: RecitationWordMarkStatusKind
    public let takeId: String?
    public let errorClass: String?
    public let expected: String?
    public let observed: String?

    public var isAddedMark: Bool { kind == .added }

    public var messageEnglish: String {
        if status == .corrected {
            return "You went back and recited it correctly."
        }
        if let explained = TilawaV5Pronunciation.explain(
            errorClass: errorClass,
            status: status,
            expected: expected,
            observed: observed,
            language: .en
        ) {
            return explained.text
        }
        switch kind {
        case .missed: return "You may have missed this word."
        case .wrong: return "You may have said a different word here."
        case .added: return "An extra word may have been heard here."
        case .tashkeel: return "A vowel or shadda may have sounded different here."
        case .tajweed: return "A tajweed rule or letter sound may have sounded off here."
        }
    }

    public init(
        surah: UInt16,
        ayah: UInt16,
        wordPosition1Based: UInt16,
        kind: RecitationMarkKind,
        status: RecitationWordMarkStatusKind = .mistake,
        takeId: String? = nil,
        errorClass: String? = nil,
        expected: String? = nil,
        observed: String? = nil
    ) {
        self.surah = surah
        self.ayah = ayah
        self.wordPosition1Based = wordPosition1Based
        self.kind = kind
        self.status = status
        self.takeId = takeId
        self.errorClass = errorClass
        self.expected = expected
        self.observed = observed
    }
}

public struct RecitationSummaryPayload: Identifiable, Hashable, Sendable {
    public let id: String
    public let ayat: [RecitationTakeAyahModel]
    public let marks: [RecitationSummaryMarkItem]
    public let flags: [RecitationShownFlagModel]
    public let totalWords: Int
    public let correctWords: Int
    public let peeks: Int
    public let accuracyPercent: Float
    public let stopReason: HifzStopReason

    public init(
        id: String = UUID().uuidString,
        ayat: [RecitationTakeAyahModel] = [],
        marks: [RecitationSummaryMarkItem] = [],
        flags: [RecitationShownFlagModel] = [],
        totalWords: Int = 0,
        correctWords: Int = 0,
        peeks: Int = 0,
        accuracyPercent: Float = 0,
        stopReason: HifzStopReason = .user
    ) {
        self.id = id
        self.ayat = ayat
        self.marks = marks
        self.flags = flags
        self.totalWords = totalWords
        self.correctWords = correctWords
        self.peeks = peeks
        self.accuracyPercent = accuracyPercent
        self.stopReason = stopReason
    }
}

public struct HifzPassageWord: Hashable, Codable, Sendable {
    public let surah: UInt16
    public let ayah: UInt16
    /// 0-based word index inside `(surah, ayah)`.
    public let wordInAyah: UInt16
    public let arabicText: String

    public init(surah: UInt16, ayah: UInt16, wordInAyah: UInt16, arabicText: String) {
        self.surah = surah
        self.ayah = ayah
        self.wordInAyah = wordInAyah
        self.arabicText = arabicText
    }
}

public enum HifzRecitationPhase: String, Sendable {
    case idle
    case modelsRequired
    case downloading
    case loadingEngine
    case listening
    case paused
    case completed
    case error

    /// `true` iff a live recitation take is actively in progress (`listening`, `paused`, or
    /// warming up in `loadingEngine`), matching `origin/develop` `isTakeActive`.
    public var isTakeActive: Bool {
        self == .listening || self == .paused || self == .loadingEngine
    }
}

public struct HifzMistakeBanner: Equatable, Sendable, Identifiable {
    public let id: UInt64
    public let surah: UInt16
    public let ayah: UInt16
    public let wordInAyah: UInt16
    public let arabicText: String
    public let kind: HifzMistakeKind

    public init(
        id: UInt64,
        surah: UInt16,
        ayah: UInt16,
        wordInAyah: UInt16,
        arabicText: String,
        kind: HifzMistakeKind
    ) {
        self.id = id
        self.surah = surah
        self.ayah = ayah
        self.wordInAyah = wordInAyah
        self.arabicText = arabicText
        self.kind = kind
    }
}

// MARK: - §1.6 Hifz Studio Monochrome + 4-Tier WCAG AA Heat Palette

public enum HifzHeatTier: String, CaseIterable, Sendable {
    case red
    case orange
    case yellow
    case green
}

public struct HifzHeatColors: Sendable {
    public let foreground: Color
    public let mushafInk: Color
    public let tint: Color
    public let band: Color
}

public struct HifzStudioPalette: Sendable {
    public let isDark: Bool
    public let canvas: Color
    public let surface: Color
    public let surfaceElevated: Color
    public let border: Color
    public let textPrimary: Color
    public let textSecondary: Color
    public let textMuted: Color
    public let ctaBackground: Color
    public let ctaForeground: Color
    public let pillFill: Color
    public let hiddenPillFill: Color
    public let blurMaskFill: Color
    public let accentTeal: Color
    public let liveMicRed: Color
    public let red: HifzHeatColors
    public let orange: HifzHeatColors
    public let yellow: HifzHeatColors
    public let green: HifzHeatColors
    public let activityHeatmap: [Color]

    public func heat(for tier: HifzHeatTier) -> HifzHeatColors {
        switch tier {
        case .red: return red
        case .orange: return orange
        case .yellow: return yellow
        case .green: return green
        }
    }

    public static func studio(isDark: Bool) -> HifzStudioPalette {
        let canvas = isDark
            ? Color(.sRGB, red: 5 / 255, green: 11 / 255, blue: 16 / 255, opacity: 1)
            : Color(.sRGB, red: 244 / 255, green: 243 / 255, blue: 236 / 255, opacity: 1)
        let ink = isDark ? Color.white : Color(.sRGB, red: 6 / 255, green: 21 / 255, blue: 28 / 255, opacity: 1)
        // Exact `styles/colorSchemes.ts` textSecondary (`#052c39` light / `#B0B0B0` dark)
        let textSecondary = isDark
            ? Color(hex: 0xB0B0B0)
            : Color(hex: 0x052C39)
        // Exact `origin/develop` sheet card surface (`Color(theme.colors.text).alpha(0.04)`)
        let surface = ink.opacity(0.04)
        let surfaceElevated = isDark
            ? Color(.sRGB, red: 27 / 255, green: 35 / 255, blue: 41 / 255, opacity: 1)
            : Color.white
        let accentTeal = Color(.sRGB, red: 13 / 255, green: 148 / 255, blue: 136 / 255, opacity: 1)
        let liveMicRed = Color(hex: 0xFF3B30)

        // Exact `useRecitationMarkColors.ts:14-16`: `#D32F2F` light / `#FF6B6B` dark
        let red: HifzHeatColors = if isDark {
            HifzHeatColors(
                foreground: Color(hex: 0xFF6B6B),
                mushafInk: Color(hex: 0xFF6B6B),
                tint: Color(hex: 0xFF6B6B).opacity(0.18),
                band: Color(hex: 0xFF6B6B).opacity(0.22)
            )
        } else {
            HifzHeatColors(
                foreground: Color(hex: 0xD32F2F),
                mushafInk: Color(hex: 0xD32F2F),
                tint: Color(hex: 0xD32F2F).opacity(0.12),
                band: Color(hex: 0xD32F2F).opacity(0.14)
            )
        }

        let orange: HifzHeatColors = if isDark {
            HifzHeatColors(
                foreground: Color(hex: 0xF59E0B),
                mushafInk: Color(hex: 0xF59E0B),
                tint: Color(hex: 0xF59E0B).opacity(0.18),
                band: Color(hex: 0xF59E0B).opacity(0.24)
            )
        } else {
            HifzHeatColors(
                foreground: Color(hex: 0x9A4407),
                mushafInk: Color(hex: 0xC2590A),
                tint: Color(hex: 0xC2590A).opacity(0.12),
                band: Color(hex: 0xC2590A).opacity(0.18)
            )
        }

        let yellow: HifzHeatColors = if isDark {
            HifzHeatColors(
                foreground: Color(hex: 0xEAB308),
                mushafInk: Color(hex: 0xEAB308),
                tint: Color(hex: 0xEAB308).opacity(0.18),
                band: Color(hex: 0xEAB308).opacity(0.22)
            )
        } else {
            HifzHeatColors(
                foreground: Color(hex: 0x785600),
                mushafInk: Color(hex: 0x9A7200),
                tint: Color(hex: 0x9A7200).opacity(0.12),
                band: Color(hex: 0x9A7200).opacity(0.18)
            )
        }

        let green: HifzHeatColors = if isDark {
            HifzHeatColors(
                foreground: Color(hex: 0x34D399),
                mushafInk: Color(hex: 0x34D399),
                tint: Color(hex: 0x34D399).opacity(0.18),
                band: Color(hex: 0x34D399).opacity(0.18)
            )
        } else {
            HifzHeatColors(
                foreground: Color(hex: 0x0D6B47),
                mushafInk: Color(hex: 0x158056),
                tint: Color(hex: 0x158056).opacity(0.12),
                band: Color(hex: 0x158056).opacity(0.14)
            )
        }

        let heatmapAlphas: [Double] = isDark
            ? [0.07, 0.20, 0.40, 0.68, 0.95]
            : [0.06, 0.18, 0.38, 0.65, 0.92]

        return HifzStudioPalette(
            isDark: isDark,
            canvas: canvas,
            surface: surface,
            surfaceElevated: surfaceElevated,
            border: ink.opacity(0.06),
            textPrimary: ink,
            textSecondary: textSecondary,
            textMuted: isDark ? Color(hex: 0x888888) : Color(hex: 0x48646B),
            ctaBackground: ink,
            ctaForeground: canvas,
            pillFill: ink.opacity(0.06),
            hiddenPillFill: .clear,
            blurMaskFill: .clear,
            accentTeal: accentTeal,
            liveMicRed: liveMicRed,
            red: red,
            orange: orange,
            yellow: yellow,
            green: green,
            activityHeatmap: heatmapAlphas.map { ink.opacity($0) }
        )
    }

    /// Tashkeel (Beta) mark ink color (`#B45309` light / `#FBBF24` dark), matching RN `useRecitationMarkColors.ts`.
    public static func tashkeelColor(isDark: Bool) -> Color {
        isDark ? Color(hex: 0xFBBF24) : Color(hex: 0xB45309)
    }

    /// Tajweed (Alpha) mark ink color (`#1D4ED8` light / `#60A5FA` dark), matching RN `useRecitationMarkColors.ts`.
    public static func tajweedColor(isDark: Bool) -> Color {
        isDark ? Color(hex: 0x60A5FA) : Color(hex: 0x1D4ED8)
    }

    /// Unified mark ink color by `RecitationMarkKind` (Red = memorization, Amber = tashkeel Beta, Blue = tajweed Alpha).
    public static func markColor(for kind: RecitationMarkKind, isDark: Bool) -> Color {
        switch kind {
        case .tashkeel:
            return tashkeelColor(isDark: isDark)
        case .tajweed:
            return tajweedColor(isDark: isDark)
        case .missed, .wrong, .added:
            return isDark ? Color(hex: 0xFF6B6B) : Color(hex: 0xD32F2F)
        }
    }
}

private extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}
