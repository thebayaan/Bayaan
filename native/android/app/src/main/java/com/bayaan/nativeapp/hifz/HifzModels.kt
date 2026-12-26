package com.bayaan.nativeapp.hifz

import com.bayaan.core.ffi.FfiTilawaAssetManifest
import com.bayaan.core.models.RecitationShownFlag
import com.bayaan.core.models.RecitationTakeRecord
import com.bayaan.nativeapp.core.model.MushafScript
import java.io.File

/**
 * Resolved local file paths for offline Tilawa v1 & `secondLook` assets.
 *
 * All remote URLs, expected sizes, integrity digests, and destination paths originate strictly
 * from Rust `BayaanEngine.tilawaAssetManifest(docsDir)` and `DownloadCoordinator`
 * (`downloadPlanTilawaV1Bundle`) — ZERO hardcoded URLs or standalone HTTP downloaders in Kotlin.
 */
data class TilawaAssetPaths(
    val referencePath: String,
    val tilawaModelPath: String,
    val secondLookModelPath: String? = null,
    val expectedReferenceBytes: Long? = null,
    val expectedTilawaModelBytes: Long? = null,
    val expectedSecondLookBytes: Long? = null,
    val bundledAlternativesPath: String? = null,
    val bundledV1ConstantsPath: String? = null,
    val bundledFollowerConstantsPath: String? = null,
) {
    /** True when both core Tilawa v1 files (`ref-v3.json` & `tilawa-v2-full-c16-l128`) exist on disk. */
    fun isCoreReady(): Boolean =
        isAssetPresent(referencePath, expectedReferenceBytes) &&
            isAssetPresent(tilawaModelPath, expectedTilawaModelBytes)

    /** True when the optional `quran-asr-small` second-look judge model exists on disk. */
    fun isJudgeReady(): Boolean =
        !secondLookModelPath.isNullOrBlank() &&
            isAssetPresent(secondLookModelPath, expectedSecondLookBytes)

    /** True when the full Tilawa v1 bundle (reference + Tilawa model + second-look judge) exists on disk. */
    fun isV1BundleReady(): Boolean = isCoreReady() && isJudgeReady()

    /** Reads bundled `secondLook/alternatives.json` UTF-8 text when present on disk. */
    fun readBundledAlternativesJson(): String? = readOptionalUtf8File(bundledAlternativesPath)

    /** Reads bundled `v1/constants.json` UTF-8 text when present on disk. */
    fun readBundledV1ConstantsJson(): String? = readOptionalUtf8File(bundledV1ConstantsPath)

    /** Reads bundled `followerConstants.npl.json` UTF-8 text when present on disk. */
    fun readBundledFollowerConstantsJson(): String? = readOptionalUtf8File(bundledFollowerConstantsPath)

    companion object {
        /**
         * Projects Rust's authoritative [FfiTilawaAssetManifest] and optional staged
         * `bayaan_data/` directory into local filesystem paths.
         */
        fun fromManifest(
            manifest: FfiTilawaAssetManifest,
            bundledAssetsDir: File? = null,
        ): TilawaAssetPaths = TilawaAssetPaths(
            referencePath = manifest.v1Reference.finalPath,
            tilawaModelPath = manifest.v1Model.finalPath,
            secondLookModelPath = manifest.secondLookModel.finalPath,
            expectedReferenceBytes = manifest.v1Reference.expectedBytes?.toLong(),
            expectedTilawaModelBytes = manifest.v1Model.expectedBytes?.toLong(),
            expectedSecondLookBytes = manifest.secondLookModel.expectedBytes?.toLong(),
            bundledAlternativesPath = resolveBundledPath(
                bundledAssetsDir,
                manifest.bundledAlternativesRelpath,
            ),
            bundledV1ConstantsPath = resolveBundledPath(
                bundledAssetsDir,
                manifest.bundledV1ConstantsRelpath,
            ),
            bundledFollowerConstantsPath = resolveBundledPath(
                bundledAssetsDir,
                manifest.bundledFollowerConstantsRelpath,
            ),
        )

        private fun isAssetPresent(path: String, expectedBytes: Long?): Boolean {
            if (path.isBlank()) return false
            val file = File(path)
            if (!file.isFile) return false
            val actualLen = file.length()
            if (actualLen <= 0L) return false
            return expectedBytes == null || expectedBytes <= 0L || actualLen == expectedBytes
        }

        private fun resolveBundledPath(root: File?, relativePath: String): String? {
            if (root == null || relativePath.isBlank()) return null
            val direct = File(root, relativePath)
            if (direct.isFile) return direct.absolutePath
            val underData = File(File(root, "data"), relativePath)
            return if (underData.isFile) underData.absolutePath else direct.absolutePath
        }

        private fun readOptionalUtf8File(path: String?): String? {
            if (path.isNullOrBlank()) return null
            val file = File(path)
            if (!file.isFile) return null
            return runCatching { file.readText(Charsets.UTF_8) }.getOrNull()
        }
    }
}

/** Active offline recitation session kind (`Follow`, `Identify`, `Practice`). */
enum class ActiveRecitationMode {
    NONE,
    FOLLOW_ALONG,
    IDENTIFY,
    PRACTICE,
}

/** Tilawa engine version matching Rust `FfiTilawaEngineVersion`. */
enum class TilawaEngineVersion {
    V1,
    V0,
}

/** Recitation word status matching Rust `FfiHifzWordStatus`. */
enum class HifzWordStatus {
    PENDING,
    REVEALED,
    CURRENT,
    MISTAKE,
    SKIPPED,
}

/** Word visibility matching Rust `FfiHifzWordVisibility` (controlled by single `hideText: Boolean`). */
enum class HifzWordVisibility {
    HIDDEN,
    BLURRED,
    VISIBLE,
}

/** Mistake category matching Rust `FfiHifzMistakeKind`. */
enum class HifzMistakeKind {
    WRONG,
    OMITTED,
    ADDED;

    fun toMarkKind(): HifzWordMarkKind = when (this) {
        WRONG -> HifzWordMarkKind.WRONG
        OMITTED -> HifzWordMarkKind.MISSED
        ADDED -> HifzWordMarkKind.ADDED
    }
}

/** Canvas mistake mark kind matching Rust `FfiHifzWordMarkKind`. */
enum class HifzWordMarkKind(val wireValue: String) {
    MISSED("missed"),
    WRONG("wrong"),
    ADDED("added"),
}

/** Canvas mistake mark lifecycle status matching Rust `FfiHifzWordMarkStatus`. */
enum class HifzWordMarkStatus {
    SUSPECT,
    CHECKING,
    MISTAKE,
    CORRECTED,
    NOTED,
}

/** Which pass of 2-pass `secondLook` a judge request belongs to (`FfiHifzJudgePass`). */
enum class HifzJudgePass {
    FIRST_PASS,
    PADDED_WORD,
}

/** Pass-1 `secondLook` verdict matching Rust `FfiHifzJudgeAnswer`. */
enum class HifzJudgeAnswer {
    FITS,
    WRONG,
    ABSENT,
    NEITHER,
}

/** Interruption / hold / watchdog session lifecycle state matching Rust `FfiHifzLifecycleState`. */
enum class HifzLifecycleState {
    IDLE,
    DOWNLOADING,
    LOADING,
    LISTENING,
    PAUSED,
    HELD,
    STOPPING,
    ERROR,
}

/** Reason a listening session stopped (`FfiHifzStopReason`). */
enum class HifzStopReason(val wireValue: String, val triggersSummary: Boolean) {
    USER("user", true),
    COMPLETED("completed", true),
    NOT_FOUND("not_found", false),
    MIC_SILENT("mic_silent", true),
    INTERRUPTION("interruption", true),
    BACKGROUND("background", false),
    SUPERSEDED("superseded", false),
    MODEL_REMOVED("model_removed", false),
    MUSHAF_CLOSED("mushaf_closed", false),
}

/** What went wrong, for the UI to word (`IdentifyErrorCode`, `PracticeErrorCode`). */
enum class RecitationErrorCode {
    PERMISSION,
    DOWNLOAD,
    MIC,
    INTERRUPTED,
    OTHER,
}

/**
 * 1-based position in the mushaf of Tilawa's 0-based [word]. Tilawa divides verses as the mushaf does
 * but for 37:130, where it splits the last word in two (`recitedWord.ts`).
 */
internal fun mushafWordPosition(surah: Int, ayah: Int, word: Int): Int =
    if (surah == 37 && ayah == 130) minOf(word + 1, 3) else word + 1

/** Compact `(surah, ayah)` coordinate record (`FfiHifzVerseRef`). */
data class HifzVerseRef(
    val surah: Int,
    val ayah: Int,
)

/** A single target passage word supplied by Mushaf / Quran metadata for display. */
data class HifzPassageWord(
    val surah: Int,
    val ayah: Int,
    val wordInAyah: Int,
    val arabicText: String,
)

/** UI state of one word in the active follow-along or practice passage. */
data class HifzWordState(
    val index: Int,
    val surah: Int,
    val ayah: Int,
    /** 0-based Tilawa word index inside `(surah, ayah)`. */
    val wordInAyah: Int,
    val arabicText: String,
    val status: HifzWordStatus = HifzWordStatus.PENDING,
    val visibility: HifzWordVisibility = HifzWordVisibility.VISIBLE,
    val peeked: Boolean = false,
) {
    /** 1-based Hafs word position matching Mushaf canvases & `RecitationLog` v4. */
    val wordPosition1Based: Int
        get() = mushafWordPosition(surah, ayah, wordInAyah)
}

/** Live canvas mistake mark (`FfiHifzWordMark`). */
data class HifzWordMark(
    val surah: Int,
    val ayah: Int,
    /** 0-based Tilawa word index inside `(surah, ayah)`. */
    val word: Int,
    val totalWords: Int,
    val kind: HifzWordMarkKind,
    val status: HifzWordMarkStatus,
    val sinceMs: Long,
) {
    val wordPosition1Based: Int
        get() = mushafWordPosition(surah, ayah, word)
}

/** Monotonic forward reveal cursor (`FfiHifzRevealedThrough`). */
data class HifzRevealedThrough(
    val surah: Int,
    val ayah: Int,
    /** Last 1-based word position revealed (`65535` / `UShort.MAX_VALUE` = whole ayah). */
    val position: Int,
)

/** Auto page-turn event emitted when recitation crosses onto another Mushaf page. */
data class HifzAutoPageTurn(
    val fromPage: Int,
    val toPage: Int,
    val surah: Int,
    val ayah: Int,
    val wordInAyah: Int,
)

/** Character span of one Mushaf line word for Rust `hifzMarkAtChar`. */
data class HifzLineWordCharSpan(
    val startChar: Int,
    val wordEndChar: Int,
    val surah: Int,
    val ayah: Int,
    val wordPosition1Based: Int,
)

/** One mistake entry recorded in the current take (`FfiHifzMistakeLogEntry`). */
data class HifzMistakeEntry(
    val surah: Int,
    val ayah: Int,
    val wordInAyah: Int,
    val index: Int,
    val kind: HifzMistakeKind,
    val confidence: Float,
    val resolved: Boolean = false,
    val dismissed: Boolean = false,
) {
    val wordPosition1Based: Int
        get() = mushafWordPosition(surah, ayah, wordInAyah)
}

/** Per-ayah aggregate metrics (`FfiHifzAyahSummary`). */
data class HifzAyahSummary(
    val surah: Int,
    val ayah: Int,
    val words: Int,
    val correct: Int,
    val mistakes: Int,
    val peeked: Int,
)

/** Session summary produced by Rust `FfiHifzEngine`. */
data class HifzSessionSummary(
    val totalWords: Int = 0,
    val attempted: Int = 0,
    val correct: Int = 0,
    val wrong: Int = 0,
    val skipped: Int = 0,
    val peeks: Int = 0,
    val accuracyPercent: Float = 0f,
    val progress: Float = 0f,
    val ayahs: List<HifzAyahSummary> = emptyList(),
    val mistakeLog: List<HifzMistakeEntry> = emptyList(),
)

/** Diagnostics for 2-pass `secondLook` verification during a take (`FfiHifzJudgeStats`). */
data class HifzJudgeStats(
    val wakes: Int = 0,
    val firstPasses: Int = 0,
    val paddedLooks: Int = 0,
    val shown: Int = 0,
    val cancelled: Int = 0,
    val failedOpen: Int = 0,
    val timeouts: Int = 0,
    val droppedQueueFull: Int = 0,
    val pendingCount: Int = 0,
)

/**
 * Packed Little-Endian `f32` judge request emitted by Rust `FfiHifzEngine` (`FfiHifzJudgeRequestLe`).
 *
 * Carries contiguous LE bytes (`fbankFrames * 80 * 4` bytes) with zero boxed float lists.
 */
data class HifzJudgeRequestLe(
    val pass: HifzJudgePass,
    val wordIndex: Int,
    val surah: Int,
    val ayah: Int,
    val wordInAyah: Int,
    val fbankF32Le: ByteArray,
    val fbankFrames: Int,
    val timeoutMs: Long,
    val checkId: Long = 0L,
    val isAdded: Boolean = false,
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is HifzJudgeRequestLe) return false
        return pass == other.pass &&
            wordIndex == other.wordIndex &&
            surah == other.surah &&
            ayah == other.ayah &&
            wordInAyah == other.wordInAyah &&
            fbankFrames == other.fbankFrames &&
            timeoutMs == other.timeoutMs &&
            checkId == other.checkId &&
            isAdded == other.isAdded &&
            fbankF32Le.contentEquals(other.fbankF32Le)
    }

    override fun hashCode(): Int {
        var result = pass.hashCode()
        result = 31 * result + wordIndex
        result = 31 * result + surah
        result = 31 * result + ayah
        result = 31 * result + wordInAyah
        result = 31 * result + fbankFrames
        result = 31 * result + timeoutMs.hashCode()
        result = 31 * result + checkId.hashCode()
        result = 31 * result + isAdded.hashCode()
        result = 31 * result + fbankF32Le.contentHashCode()
        return result
    }
}

/**
 * Packed Little-Endian `f32` PCM step output from Rust `FfiHifzEngine` (`FfiHifzPcmStepLe`).
 *
 * Strictly unboxed packed Little-Endian byte arrays across the FFI boundary.
 */
data class HifzPcmStepLe(
    val level: Float,
    val isSpeech: Boolean,
    val snrDb: Float,
    /** Flat `[windowCount, 45, 80]` packed LE `f32` bytes ready for Tilawa ONNX. */
    val fbankWindowsF32Le: ByteArray,
    val windowCount: Int,
    val wordUpdates: List<HifzWordState> = emptyList(),
    val judgeRequests: List<HifzJudgeRequestLe> = emptyList(),
    /** Set by a practice take that should end, which silence reports here only. */
    val shouldStopReason: PracticeStopReason? = null,
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is HifzPcmStepLe) return false
        return level == other.level &&
            isSpeech == other.isSpeech &&
            snrDb == other.snrDb &&
            windowCount == other.windowCount &&
            wordUpdates == other.wordUpdates &&
            judgeRequests == other.judgeRequests &&
            shouldStopReason == other.shouldStopReason &&
            fbankWindowsF32Le.contentEquals(other.fbankWindowsF32Le)
    }

    override fun hashCode(): Int {
        var result = level.hashCode()
        result = 31 * result + isSpeech.hashCode()
        result = 31 * result + snrDb.hashCode()
        result = 31 * result + windowCount
        result = 31 * result + wordUpdates.hashCode()
        result = 31 * result + judgeRequests.hashCode()
        result = 31 * result + (shouldStopReason?.hashCode() ?: 0)
        result = 31 * result + fbankWindowsF32Le.contentHashCode()
        return result
    }
}

/** Trailing padded Tilawa fbank windows drained at end-of-take (`FfiHifzTailWindows`). */
data class HifzTailWindowsLe(
    val fbankWindowsF32Le: ByteArray,
    val windowCount: Int,
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is HifzTailWindowsLe) return false
        return windowCount == other.windowCount &&
            fbankWindowsF32Le.contentEquals(other.fbankWindowsF32Le)
    }

    override fun hashCode(): Int =
        31 * windowCount + fbankWindowsF32Le.contentHashCode()
}

/** Packed Little-Endian aligner step diff (`FfiHifzStepDiffLe`). */
data class HifzStepDiffLe(
    val wordUpdates: List<HifzWordState> = emptyList(),
    val newMistakes: List<HifzMistakeEntry> = emptyList(),
    val judgeRequests: List<HifzJudgeRequestLe> = emptyList(),
    val restartedAt: Int? = null,
    val summary: HifzSessionSummary = HifzSessionSummary(),
)

/** Structured Pass-1 `secondLook` judge step (`FfiHifzJudgeStep`). */
data class HifzJudgeStepLe(
    val diff: HifzStepDiffLe,
    val answer: HifzJudgeAnswer,
    val perLetter: Double? = null,
    val startFrame: Int? = null,
    val endFrame: Int? = null,
    val paddedRequest: HifzJudgeRequestLe? = null,
)

/** Completed ayah with confidence score (`FfiHifzRecitedAyah`). */
data class HifzRecitedAyah(
    val surah: Int,
    val ayah: Int,
    val confidence: Float,
)

// ── Whole-Quran "Which Ayah?" Identify Models ────────────────────────────────

enum class IdentifyStatus {
    LISTENING,
    FOUND,
    NOT_FOUND,
    STOPPED,
}

data class IdentifyConfig(
    val hintSurah: Int? = null,
    val hintAyah: Int? = null,
    /** Listening timeout in ms (`0` uses Rust default `20_000` ms). */
    val timeoutMs: Long = 20_000L,
    val engineVersion: TilawaEngineVersion = TilawaEngineVersion.V1,
)

data class IdentifyCandidate(
    val surah: Int,
    val ayah: Int,
    val confidence: Float,
    val matchedWords: Int,
    val totalWords: Int,
    val twins: List<HifzVerseRef> = emptyList(),
)

data class IdentifyWordProgress(
    val surah: Int,
    val ayah: Int,
    val wordIndex: Int,
    val totalWords: Int,
    val matchedIndices: List<Int> = emptyList(),
)

data class IdentifyUpdate(
    val status: IdentifyStatus,
    val verseCandidates: List<IdentifyCandidate> = emptyList(),
    val wordProgress: IdentifyWordProgress? = null,
    val matched: HifzVerseRef? = null,
    val current: HifzVerseRef? = null,
    val twins: List<HifzVerseRef> = emptyList(),
    val elapsedMs: Long = 0L,
)

data class IdentifySummary(
    val status: IdentifyStatus,
    val matched: HifzVerseRef? = null,
    val current: HifzVerseRef? = null,
    val twins: List<HifzVerseRef> = emptyList(),
    val candidates: List<IdentifyCandidate> = emptyList(),
    val recitedAyat: List<HifzRecitedAyah> = emptyList(),
    val timeToMatchMs: Long? = null,
    val listenedMs: Long = 0L,
    val engineVersion: TilawaEngineVersion = TilawaEngineVersion.V1,
)

// ── Targeted Ayah Practice Models ────────────────────────────────────────────

enum class PracticeMode {
    CORRECTION,
    TRACKING,
}

enum class PracticeOutcome {
    CLEAN,
    FLAGGED,
    PARTIAL,
    OTHER,
    NOTHING,
}

enum class PracticeStopReason {
    NOT_FOUND,
    COMPLETED,
    USER,
}

enum class PracticeCorrectionKind(val wireValue: String) {
    POSSIBLE_SKIPPED_AYAH("possible_skipped_ayah"),
    POSSIBLE_OMISSION("possible_omission"),
    POSSIBLE_SUBSTITUTION("possible_substitution"),
}

enum class PracticeCorrectionSource(val wireValue: String) {
    AYAH_ORDER("ayah_order"),
    SIMILAR_VERSE("similar_verse"),
    WORD("word"),
}

data class PracticeCorrectionFlag(
    val kind: PracticeCorrectionKind,
    val shownKind: String,
    val surah: Int,
    val ayah: Int,
    val word: Int,
    val totalWords: Int,
    val source: PracticeCorrectionSource,
    val key: String,
)

data class PracticeTarget(
    val fromSurah: Int? = null,
    val fromAyah: Int? = null,
    val toSurah: Int? = null,
    val toAyah: Int? = null,
    val mode: PracticeMode = PracticeMode.CORRECTION,
    val accept: List<HifzVerseRef> = emptyList(),
    /** Timeout in ms (`0` uses Rust default `25_000` ms). */
    val timeoutMs: Long = 25_000L,
    val dismissedFlagKeys: List<String> = emptyList(),
    val engineVersion: TilawaEngineVersion = TilawaEngineVersion.V1,
)

data class PracticeUpdate(
    val wordUpdates: List<HifzWordState> = emptyList(),
    val current: HifzVerseRef? = null,
    val wordProgress: IdentifyWordProgress? = null,
    val verseMatches: List<HifzRecitedAyah> = emptyList(),
    val newFlags: List<PracticeCorrectionFlag> = emptyList(),
    val attempt: Int = 1,
    val completedGraceStarted: Boolean = false,
    val shouldStopReason: PracticeStopReason? = null,
    val elapsedMs: Long = 0L,
)

data class PracticeSummary(
    val outcome: PracticeOutcome,
    val flags: List<PracticeCorrectionFlag> = emptyList(),
    val recited: List<HifzRecitedAyah> = emptyList(),
    val attempt: Int = 1,
    val totalWords: Int = 0,
    val correctWords: Int = 0,
    val accuracyPercent: Float = 0f,
    val listenedMs: Long = 0L,
    val engineVersion: TilawaEngineVersion = TilawaEngineVersion.V1,
)

/**
 * Optional persistence bridge to Rust `BayaanEngine` `RecitationLog` v4 methods.
 *
 * Strictly decoupled from [HifzEngineAdapter] to preserve Lock Hierarchy Rule 7
 * (`FfiHifzEngine` never holds a reference to `BayaanEngine`).
 */
interface RecitationLogSink {
    fun logRecitationTakeV4(take: RecitationTakeRecord): Boolean
    fun dismissRecitationWord(
        takeId: String,
        surah: Int,
        ayah: Int,
        wordPosition1Based: Int,
        added: Boolean,
    ): Boolean

    fun dismissRecitationFlag(flag: RecitationShownFlag): Boolean
    fun listDismissedRecitationFlags(): List<String>
}

/**
 * Strict zero-boxing packed Little-Endian `ByteArray` adapter seam over Rust
 * `com.bayaan.core.ffi.FfiHifzEngine` (Milestone M3 / A3).
 *
 * Every PCM and neural tensor boundary crosses strictly as unboxed packed Little-Endian
 * [ByteArray] (`i16` LE PCM, `f32` LE fbank/logits) — zero boxed short/float lists
 * and zero Kotlin fallback simulation.
 */
interface HifzEngineAdapter : AutoCloseable {
    val isLoaded: Boolean

    // Reference & bundled threshold loading
    fun loadReference(refPath: String): Boolean
    fun loadReferenceBytes(refBytes: ByteArray): Boolean
    fun loadSecondLookAlternativesJson(json: String): Int
    fun loadFollowerConstantsJson(v1ConstantsJson: String, followerConstantsNplJson: String)
    fun referenceResidentBytes(): Long

    // Follow-Along (`origin/develop` single `hideText` boolean + cross-surah ranges)
    fun startFollowSessionV1(
        passageWords: List<HifzPassageWord>,
        hideText: Boolean,
        enableSecondLook: Boolean,
        checkMistakes: Boolean = true,
    ): List<HifzWordState>

    /**
     * Follows the reader anywhere in the Quran. [hint] and the verses of [pageWords] (the open page)
     * only break ties until [isFollowLocked]. The word indexes of later updates belong to the passage
     * locked onto, which changes when the reader goes elsewhere: see [snapshot].
     */
    fun startFreeFollowSessionV1(
        pageWords: List<HifzPassageWord>,
        hint: HifzVerseRef?,
        hideText: Boolean,
        enableSecondLook: Boolean,
        checkMistakes: Boolean,
    ): List<HifzWordState>

    /** `false` while the reader's place is being searched for. */
    fun isFollowLocked(): Boolean

    fun feedPcmChunkLe(pcmI16Le: ByteArray): HifzPcmStepLe
    fun feedPcmChunkLeAt(pcmI16Le: ByteArray, nowMs: Long): HifzPcmStepLe
    fun drainTailWindows(): HifzTailWindowsLe
    fun feedCtcLogitsLe(
        logitsF32Le: ByteArray,
        frames: Int,
        vocab: Int = TilawaTensorSpec.TILAWA_VOCAB_SIZE,
    ): HifzStepDiffLe

    fun feedCtcLogitsLeAt(
        logitsF32Le: ByteArray,
        frames: Int,
        vocab: Int = TilawaTensorSpec.TILAWA_VOCAB_SIZE,
        nowMs: Long,
    ): HifzStepDiffLe

    fun finishSessionLe(): HifzStepDiffLe

    // Full 2-pass `secondLook` Judge (packed LE `f32`, discriminator-aware `(checkId, isAdded)`)
    fun submitJudgeLogitsLe(wordIndex: Int, logProbsF32Le: ByteArray, frames: Int): HifzStepDiffLe
    fun submitJudgeLogitsStepLe(wordIndex: Int, logProbsF32Le: ByteArray, frames: Int): HifzJudgeStepLe
    fun submitJudgeLogitsStepLeAt(
        wordIndex: Int,
        logProbsF32Le: ByteArray,
        frames: Int,
        nowMs: Long,
    ): HifzJudgeStepLe

    fun submitJudgeLogitsStepForCheckLe(
        wordIndex: Int,
        checkId: Long,
        isAdded: Boolean,
        logProbsF32Le: ByteArray,
        frames: Int,
        nowMs: Long,
    ): HifzJudgeStepLe

    fun submitPaddedJudgeLogitsLe(
        wordIndex: Int,
        logProbsF32Le: ByteArray,
        frames: Int,
    ): HifzStepDiffLe

    fun submitPaddedJudgeLogitsForCheckLe(
        wordIndex: Int,
        checkId: Long,
        logProbsF32Le: ByteArray,
        frames: Int,
    ): HifzStepDiffLe

    fun judgeFailOpenLe(wordIndex: Int): HifzStepDiffLe
    fun judgeFailOpenForCheckLe(wordIndex: Int, checkId: Long, isAdded: Boolean): HifzStepDiffLe
    fun tickJudgeTimeoutsLe(elapsedMs: Long): HifzStepDiffLe
    fun failOpenAllPendingJudgesLe(): HifzStepDiffLe
    fun judgeStats(): HifzJudgeStats

    /** The outcome of every word of the take, at its end; empty while mistakes are not checked. */
    fun takeWordStates(): List<HifzWordState> = emptyList()

    // Single-boolean hideText, peeks, marks, dismissal, auto page-turn & hit-testing
    fun setHideText(hidden: Boolean): List<HifzWordState>
    fun isCheckMistakes(): Boolean
    fun peekNextWord(): List<HifzWordState>
    fun peekNextAyah(): List<HifzWordState>
    fun snapshot(): List<HifzWordState>
    fun summary(): HifzSessionSummary
    fun revealedThrough(): HifzRevealedThrough?
    fun isWordRevealed(surah: Int, ayah: Int, position1Based: Int): Boolean
    fun activeMarks(): List<HifzWordMark>
    fun dismissMistake(wordIndex: Int): HifzStepDiffLe
    fun dismissMistakeWithKind(wordIndex: Int, added: Boolean): HifzStepDiffLe
    fun dismissedMistakes(): List<HifzMistakeEntry>
    fun setCurrentMushafPage(page: Int)

    /** The verses of a page opened during a free take: the next search for the reader starts there. */
    fun setPageHint(hint: HifzVerseRef?, pageAyat: List<HifzVerseRef>)
    fun checkAutoPageTurn(script: MushafScript): HifzAutoPageTurn?
    fun identicalAyatOf(surah: Int, ayah: Int): List<HifzVerseRef>
    fun markAtChar(
        spans: List<HifzLineWordCharSpan>,
        charIndex: Int,
        marks: List<HifzWordMark>,
    ): HifzWordMark?

    // Interruption / hold / watchdog lifecycle
    fun onInterruptionBegan(nowMs: Long): Boolean
    fun onInterruptionEnded(nowMs: Long, micResumed: Boolean): HifzStopReason?
    fun holdSession(): Boolean
    fun releaseSession(nowMs: Long): Boolean
    fun checkWatchdog(nowMs: Long): HifzStopReason?
    fun sessionLifecycleState(): HifzLifecycleState

    // Whole-Quran "Which Ayah?" Identify streaming
    fun startIdentifySession(config: IdentifyConfig = IdentifyConfig())
    fun identifyFeedPcmChunkLe(pcmI16Le: ByteArray): HifzPcmStepLe
    fun identifyFeedPcmChunkLeAt(pcmI16Le: ByteArray, nowMs: Long): HifzPcmStepLe
    fun identifyDrainTailWindows(): HifzTailWindowsLe
    fun identifyFeedCtcLogitsLe(
        logitsF32Le: ByteArray,
        frames: Int,
        vocab: Int = TilawaTensorSpec.TILAWA_VOCAB_SIZE,
    ): IdentifyUpdate

    fun finishIdentifySession(): IdentifySummary

    // Targeted Ayah Practice streaming
    fun startPracticeSession(
        target: PracticeTarget,
        passageWords: List<HifzPassageWord> = emptyList(),
    ): List<HifzWordState>

    fun practiceFeedPcmChunkLe(pcmI16Le: ByteArray): HifzPcmStepLe
    fun practiceFeedPcmChunkLeAt(pcmI16Le: ByteArray, nowMs: Long): HifzPcmStepLe
    fun practiceDrainTailWindows(): HifzTailWindowsLe
    fun practiceFeedCtcLogitsLe(
        logitsF32Le: ByteArray,
        frames: Int,
        vocab: Int = TilawaTensorSpec.TILAWA_VOCAB_SIZE,
    ): PracticeUpdate

    fun practiceRetryAttempt(): List<HifzWordState>
    fun practiceAttempt(): Int
    fun finishPracticeSession(): PracticeSummary

    override fun close()
}
