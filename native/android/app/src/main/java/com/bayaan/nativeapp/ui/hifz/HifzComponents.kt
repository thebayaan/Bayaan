package com.bayaan.nativeapp.ui.hifz

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.MicOff
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiHifzLineWordCharSpan
import com.bayaan.core.ffi.FfiHifzRevealedThrough
import com.bayaan.core.ffi.FfiHifzWordMark
import com.bayaan.core.ffi.FfiHifzWordMarkKind
import com.bayaan.core.ffi.FfiHifzWordMarkStatus
import com.bayaan.core.ffi.hifzMarkAtChar
import com.bayaan.nativeapp.BuildConfig
import com.bayaan.nativeapp.hifz.mushafWordPosition
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import kotlin.math.roundToInt

/**
 * Authoritative Android Tilawa / Recitation availability gate matching `origin/develop@e7495f2e`
 * (`services/recitation/recitationAvailability.ts:8`: `RECITATION_AVAILABLE = Platform.OS === 'ios'`).
 *
 * In default production Android Release & Debug builds (`-PbayaanEnableAndroidRecitation=false`):
 * - [isRecitationAvailable] is `false`.
 * - ZERO microphone permission is merged into the APK/AAB manifest.
 * - ZERO `libonnxruntime.so` or `ai.onnxruntime` classes enter the APK/AAB.
 * - All 3 UI entry points are hidden:
 *   1. Mushaf toolbar mic button ([isMushafMicVisible]) — `RecitationMicButton.tsx:120`
 *   2. Search tab "Recite to search" / Which Ayah row ([isReciteToSearchVisible]) — `ReciteToSearchRow.tsx:25`
 *   3. Mushaf Settings Recitation section ([isMushafRecitationSettingsVisible]) — `MushafSettingsContent.tsx:1326`
 */
object RecitationAvailability {
    /** Single build-time source of truth wired from Gradle property `bayaanEnableAndroidRecitation`. */
    val isRecitationAvailable: Boolean
        get() = BuildConfig.ENABLE_ANDROID_RECITATION

    /** Alias matching `ANDROID_SPEC.md` §4.2 (`RecitationAvailability.isAvailable`). */
    val isAvailable: Boolean
        get() = isRecitationAvailable

    /**
     * Entry point 1 (`RecitationMicButton.tsx:120`):
     * Tilawa recognizes Hafs recitation and reports Hafs words, so the Mushaf toolbar mic button
     * is visible ONLY when recitation is available AND the active rewayah is Hafs.
     */
    fun isMushafMicVisible(rewayahId: String): Boolean =
        isMushafMicVisible(
            rewayahId = rewayahId,
            recitationAvailable = isRecitationAvailable,
        )

    /** Pure overload for deterministic unit testing across both gate states. */
    fun isMushafMicVisible(
        rewayahId: String,
        recitationAvailable: Boolean,
    ): Boolean = recitationAvailable && rewayahId.equals(HAFS_REWAYAH_ID, ignoreCase = true)

    /**
     * Entry point 2 (`ReciteToSearchRow.tsx:25`):
     * Search tab "Recite to search" row (sole entry point to Which Ayah?).
     */
    val isReciteToSearchVisible: Boolean
        get() = isRecitationAvailable

    /** Pure overload for deterministic unit testing across both gate states. */
    fun isReciteToSearchVisible(recitationAvailable: Boolean): Boolean = recitationAvailable

    /**
     * Entry point 3 (`MushafSettingsContent.tsx:1326`):
     * Mushaf Settings Recitation & model download section (never shown in Player context).
     */
    fun isMushafRecitationSettingsVisible(isPlayerContext: Boolean = false): Boolean =
        isMushafRecitationSettingsVisible(
            isPlayerContext = isPlayerContext,
            recitationAvailable = isRecitationAvailable,
        )

    /** Pure overload for deterministic unit testing across both gate states. */
    fun isMushafRecitationSettingsVisible(
        isPlayerContext: Boolean,
        recitationAvailable: Boolean,
    ): Boolean = recitationAvailable && !isPlayerContext

    private const val HAFS_REWAYAH_ID: String = "hafs"
}

/**
 * In-Mushaf follow-along status matching `develop-ref` `RecitationTrackingStatus`.
 */
enum class MushafRecitationStatus {
    OFF,
    DOWNLOADING,
    LOADING,
    LISTENING,
    PAUSED,
    ERROR,
}

/**
 * Line highlight decoration rendered on a marked word inside the Mushaf canvas
 * (`useRecitationLineHighlights.ts:189`): dotted underline for wrong/missed, gap caret for added.
 */
enum class MushafRecitationMarkDecoration {
    UNDERLINE,
    CARET,
}

/**
 * Thin `@Immutable` Compose projection over Rust [FfiHifzWordMark] for in-Mushaf canvas overlays.
 */
@Immutable
data class MushafRecitationWordMark(
    val surah: Int,
    val ayah: Int,
    /** 0-based Tilawa word index inside `(surah, ayah)`. */
    val wordIndex0Based: Int,
    val totalWords: Int,
    val kind: FfiHifzWordMarkKind,
    val status: FfiHifzWordMarkStatus,
    val sinceMs: Long = 0L,
) {
    /** 1-based Hafs word position matching Mushaf canvas word spans. */
    val wordPosition1Based: Int
        get() = mushafWordPosition(surah, ayah, wordIndex0Based)

    /**
     * Per `useRecitationMarkColors.ts:23-24,35`: an `ADDED` mark colors NO letters (both adjacent
     * words were read correctly); only `WRONG`/`MISSED` marks in `MISTAKE` status color word letters.
     */
    val colorsWordLetters: Boolean
        get() = status == FfiHifzWordMarkStatus.MISTAKE && kind != FfiHifzWordMarkKind.ADDED

    val decoration: MushafRecitationMarkDecoration
        get() = if (kind == FfiHifzWordMarkKind.ADDED) {
            MushafRecitationMarkDecoration.CARET
        } else {
            MushafRecitationMarkDecoration.UNDERLINE
        }

    fun toFfi(): FfiHifzWordMark = FfiHifzWordMark(
        surah = surah.coerceIn(0, UShort.MAX_VALUE.toInt()).toUShort(),
        ayah = ayah.coerceIn(0, UShort.MAX_VALUE.toInt()).toUShort(),
        word = wordIndex0Based.coerceIn(0, UShort.MAX_VALUE.toInt()).toUShort(),
        totalWords = totalWords.coerceIn(0, UShort.MAX_VALUE.toInt()).toUShort(),
        kind = kind,
        status = status,
        sinceMs = sinceMs.coerceAtLeast(0L).toULong(),
    )

    companion object {
        fun fromFfi(mark: FfiHifzWordMark): MushafRecitationWordMark = MushafRecitationWordMark(
            surah = mark.surah.toInt(),
            ayah = mark.ayah.toInt(),
            wordIndex0Based = mark.word.toInt(),
            totalWords = mark.totalWords.toInt(),
            kind = mark.kind,
            status = mark.status,
            sinceMs = mark.sinceMs.toLong(),
        )
    }
}

/**
 * Thin `@Immutable` projection over Rust [FfiHifzRevealedThrough] monotonic reveal cursor.
 */
@Immutable
data class MushafRecitationRevealCursor(
    val surah: Int,
    val ayah: Int,
    /** Last 1-based word position revealed (`UShort.MAX_VALUE` = whole ayah). */
    val position1Based: Int,
) {
    companion object {
        fun fromFfi(cursor: FfiHifzRevealedThrough): MushafRecitationRevealCursor =
            MushafRecitationRevealCursor(
                surah = cursor.surah.toInt(),
                ayah = cursor.ayah.toInt(),
                position1Based = cursor.position.toInt(),
            )
    }
}

/**
 * Currently tracked word in an active in-Mushaf follow-along take.
 */
@Immutable
data class MushafRecitationActiveWord(
    val surah: Int,
    val ayah: Int,
    val wordIndex0Based: Int,
    val totalWords: Int,
)

/**
 * Complete dormant in-Mushaf recitation overlay state contract (`origin/develop` parity).
 *
 * Uses strictly the single `hideText: Boolean` (`recitationHideText`) contract — ZERO standalone
 * 4-mode Hifz masking modes (`HIDE_ALL`/`BLUR_WORDS`/`FIRST_WORD_ONLY`/`PROGRESSIVE_REVEAL`).
 */
@Immutable
data class MushafRecitationOverlayState(
    val status: MushafRecitationStatus = MushafRecitationStatus.OFF,
    /** Single `origin/develop` hide-text toggle (`recitationHideText`). */
    val hideText: Boolean = false,
    val revealedThrough: MushafRecitationRevealCursor? = null,
    val activeWord: MushafRecitationActiveWord? = null,
    val recitedVerseKeys: Set<String> = emptySet(),
    val marks: List<MushafRecitationWordMark> = emptyList(),
    val statusLabel: String? = null,
    val downloadProgress: Float = 0f,
    /** Ayat ("surah:ayah") that may have been left out or mixed up with a similar one. */
    val flaggedVerseKeys: Set<String> = emptySet(),
) {
    val isTakeActive: Boolean
        get() = status == MushafRecitationStatus.LISTENING || status == MushafRecitationStatus.PAUSED

    /**
     * Always `false` in production Android builds (`RecitationAvailability.isRecitationAvailable == false`).
     */
    val isOverlayActive: Boolean
        get() = RecitationAvailability.isRecitationAvailable && (
            isTakeActive ||
                marks.isNotEmpty() ||
                status == MushafRecitationStatus.LOADING ||
                status == MushafRecitationStatus.DOWNLOADING
            )

    companion object {
        val Dormant: MushafRecitationOverlayState = MushafRecitationOverlayState()
    }
}

/**
 * Callback contract connecting the Mushaf chrome/canvas to an opt-in recitation coordinator.
 */
interface MushafRecitationOverlayActions {
    fun onToggleMic(currentPage: Int)
    fun onPeekWord(currentPage: Int)
    fun onPeekAyah(currentPage: Int)

    /** The mark's sheet opens: the take is held until [onMistakeSheetClosed]. */
    fun onMistakeMarkTap(mark: MushafRecitationWordMark)
    fun onDismissMistake(mark: MushafRecitationWordMark)
    fun onMistakeSheetClosed()
    fun onStop()
    fun onToggleHideText()

    /** Zero-op implementation wired in default production Android builds. */
    object NoOp : MushafRecitationOverlayActions {
        override fun onToggleMic(currentPage: Int) = Unit
        override fun onPeekWord(currentPage: Int) = Unit
        override fun onPeekAyah(currentPage: Int) = Unit
        override fun onMistakeMarkTap(mark: MushafRecitationWordMark) = Unit
        override fun onDismissMistake(mark: MushafRecitationWordMark) = Unit
        override fun onMistakeSheetClosed() = Unit
        override fun onStop() = Unit
        override fun onToggleHideText() = Unit
    }
}

/**
 * Resolves a single-tap character hit on a Mushaf line against active recitation marks by
 * delegating strictly to Rust [hifzMarkAtChar] (`develop-ref/components/mushaf/skia/recitationTap.ts`).
 *
 * Always returns `null` immediately when [RecitationAvailability.isRecitationAvailable] is `false`.
 */
fun resolveTappedRecitationMark(
    lineSpans: List<FfiHifzLineWordCharSpan>,
    charIndex: Int,
    marks: List<MushafRecitationWordMark>,
): MushafRecitationWordMark? {
    if (!RecitationAvailability.isRecitationAvailable) return null
    if (charIndex < 0 || lineSpans.isEmpty() || marks.isEmpty()) return null
    val ffiHit = hifzMarkAtChar(
        spans = lineSpans,
        charIndex = charIndex.toUInt(),
        marks = marks.map { it.toFfi() },
    ) ?: return null
    return MushafRecitationWordMark.fromFfi(ffiHit)
}

/**
 * Dormant in-Mushaf recitation status pill host (`origin/develop` `RecitationMicButton.tsx` parity).
 *
 * Emits ZERO Compose nodes in default production Android builds (`ENABLE_ANDROID_RECITATION=false`)
 * or whenever the active rewayah is non-Hafs or no recitation take is active.
 */
@Composable
fun MushafRecitationOverlayHost(
    state: MushafRecitationOverlayState,
    rewayahId: String,
    isDarkTheme: Boolean,
    textColor: Color,
    surfaceColor: Color,
    modifier: Modifier = Modifier,
) {
    if (!RecitationAvailability.isMushafMicVisible(rewayahId) || !state.isOverlayActive) {
        return
    }
    val label = state.statusLabel?.takeIf { it.isNotBlank() } ?: return
    val colors = remember(textColor, isDarkTheme) {
        recitationOverlayColors(textColor = textColor, isDarkMode = isDarkTheme)
    }
    val isBusy = state.status == MushafRecitationStatus.LOADING ||
        state.status == MushafRecitationStatus.DOWNLOADING
    val dotColor = when (state.status) {
        MushafRecitationStatus.LISTENING -> colors.liveMicTint
        MushafRecitationStatus.ERROR -> colors.mistakeInk
        else -> textColor.copy(alpha = 0.55f)
    }

    Surface(
        modifier = modifier,
        shape = RoundedCornerShape(999.dp),
        color = surfaceColor,
        border = BorderStroke(0.5.dp, textColor.copy(alpha = if (isDarkTheme) 0.12f else 0.08f)),
        shadowElevation = 2.dp,
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (isBusy) {
                CircularProgressIndicator(
                    modifier = Modifier.size(14.dp),
                    strokeWidth = 2.dp,
                    color = textColor,
                )
            } else {
                Box(
                    modifier = Modifier
                        .size(8.dp)
                        .clip(CircleShape)
                        .background(dotColor),
                )
            }
            Text(
                text = label,
                color = textColor.copy(alpha = 0.85f),
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/**
 * Entry point 1 (`develop-ref/components/mushaf/RecitationMicButton.tsx`):
 * Mushaf toolbar microphone button gated strictly behind [RecitationAvailability.isMushafMicVisible].
 *
 * Emits ZERO Compose nodes when recitation is disabled (`ENABLE_ANDROID_RECITATION=false`) or
 * when the active rewayah is non-Hafs.
 */
@Composable
fun RecitationMicToolbarButton(
    rewayahId: String,
    state: MushafRecitationOverlayState,
    textColor: Color,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    recitationAvailable: Boolean = RecitationAvailability.isRecitationAvailable,
) {
    if (!RecitationAvailability.isMushafMicVisible(rewayahId, recitationAvailable)) {
        return
    }
    val strings = LocalBayaanStrings.current
    val isLive = state.status == MushafRecitationStatus.LISTENING
    val isBusy = state.status == MushafRecitationStatus.LOADING ||
        state.status == MushafRecitationStatus.DOWNLOADING
    val tint = if (isLive) RecitationOverlayTokens.LiveMicRed else textColor
    val bg = if (isLive) RecitationOverlayTokens.LiveMicPillBackground else Color.Transparent
    val micDescription = if (state.isTakeActive) {
        strings.get(
            "reader:recitation.stopFollowAlong",
            fallback = "Stop follow-along",
        )
    } else {
        strings.get(
            "reader:recitation.followMine",
            fallback = "Follow my recitation",
        )
    }

    // Not an IconButton: the button grows with the download percentage.
    Box(
        modifier = modifier
            .height(36.dp)
            .widthIn(min = 36.dp)
            .clip(CircleShape)
            .background(bg)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = micDescription }
            .testTag("mushaf_recitation_mic_button"),
        contentAlignment = Alignment.Center,
    ) {
        if (isBusy) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                CircularProgressIndicator(
                    modifier = Modifier.size(16.dp),
                    strokeWidth = 2.dp,
                    color = textColor,
                )
                if (state.status == MushafRecitationStatus.DOWNLOADING) {
                    Text(
                        text = "${strings.formatNumber((state.downloadProgress * 100).roundToInt())}%",
                        color = textColor.copy(alpha = 0.7f),
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                    )
                }
            }
        } else if (state.status == MushafRecitationStatus.PAUSED) {
            Icon(
                imageVector = Icons.Outlined.MicOff,
                contentDescription = null,
                modifier = Modifier.size(20.dp),
                tint = textColor,
            )
        } else {
            BayaanIconImage(
                icon = BayaanIcon.Microphone,
                contentDescription = null,
                modifier = Modifier.size(19.dp),
                tint = tint,
            )
        }
    }
}

/**
 * Entry point 2 (`develop-ref/components/search/ReciteToSearchRow.tsx`):
 * Search tab "Recite to search" row (sole entry point to Which Ayah?).
 *
 * Emits ZERO Compose nodes when [RecitationAvailability.isReciteToSearchVisible] is `false`.
 */
@Composable
fun ReciteToSearchRow(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    recitationAvailable: Boolean = RecitationAvailability.isRecitationAvailable,
) {
    if (!RecitationAvailability.isReciteToSearchVisible(recitationAvailable)) {
        return
    }
    val strings = LocalBayaanStrings.current
    val textColor = MaterialTheme.colorScheme.onSurface
    val secondaryColor = MaterialTheme.colorScheme.onSurfaceVariant
    val subtleBg = textColor.copy(alpha = 0.06f)

    Row(
        modifier = modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 4.dp, vertical = 10.dp)
            .testTag("search_recite_to_search_row"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            modifier = Modifier
                .size(36.dp)
                .clip(CircleShape)
                .background(subtleBg),
            contentAlignment = Alignment.Center,
        ) {
            BayaanIconImage(
                icon = BayaanIcon.Microphone,
                contentDescription = null,
                modifier = Modifier.size(18.dp),
                tint = textColor,
            )
        }
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = strings.get("home:search.reciteToSearch", fallback = "Recite to search"),
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold,
                color = textColor,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = strings.get(
                    "home:search.reciteToSearchHint",
                    fallback = "Recite any ayah to find it in the Mushaf",
                ),
                fontSize = 13.sp,
                color = secondaryColor,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}
