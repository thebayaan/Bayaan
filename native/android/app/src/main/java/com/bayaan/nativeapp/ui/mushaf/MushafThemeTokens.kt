package com.bayaan.nativeapp.ui.mushaf

import android.view.HapticFeedbackConstants
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiAllahNameSpan
import com.bayaan.core.ffi.FfiTajweedSpan
import com.bayaan.nativeapp.ui.theme.BayaanColors
import com.bayaan.nativeapp.ui.theme.BayaanSemantic
import com.bayaan.nativeapp.ui.theme.ColorMath
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec

/**
 * Mushaf-scoped visual tokens derived strictly from the Rust-hydrated [ReadingThemeSpec]
 * (`BayaanEngine.getReadingThemes()`) and `VISUAL_SPEC_M2_M3_M4.json` / `VISUAL_SPEC_M8_M9_ANDROID.json`.
 *
 * ZERO hardcoded 14-theme tables or Tajweed parsers exist here.
 */
object MushafVisualTokens {
    /** Exact `origin/develop` Android long-press activation duration (`usePageTextGestures.ts`). */
    const val LONG_PRESS_DURATION_MS: Long = 400L

    /** Exact `origin/develop` Android long-press movement slop (`maxDistance(20)`). */
    val LongPressMaxDistanceDp = 20.dp

    /** `BOOKMARK_HIGHLIGHT_COLOR = rgba(64, 190, 190, 0.34)` (`#40BEBE`). */
    val BookmarkTint: Color = BayaanSemantic.BookmarkHighlight

    /** `REWAYAH_DIFF_BACKGROUND = rgba(255, 107, 53, 0.30)` (`#FF6B35`). */
    val RewayahDiffTint: Color = BayaanSemantic.RewayahDiffBackground

    /** `silah` (`#8A4FFF`) — purple non-Hafs Silah highlight color. */
    val SilahColor: Color = Color(0xFF8A4FFF)

    /** Resolves a persisted highlight color hex or canonical highlight id to a Mushaf overlay tint. */
    fun resolveHighlightTint(colorHexOrId: String): Color {
        return when (colorHexOrId.trim().lowercase()) {
            "yellow", "#fff3b0" -> BayaanSemantic.HighlightYellow
            "green", "#b8f0c0" -> BayaanSemantic.HighlightGreen
            "blue", "#b0d4ff" -> BayaanSemantic.HighlightBlue
            "orange", "#ffd4b0" -> BayaanSemantic.HighlightOrange
            "purple", "#d4b0ff" -> BayaanSemantic.HighlightPurple
            "bookmark", "#40bebe" -> BayaanSemantic.BookmarkHighlight
            else -> parseHexWithAlpha(colorHexOrId, 0.30f) ?: BayaanSemantic.HighlightYellow
        }
    }

    /** Parses `#RRGGBB` or `#AARRGGBB` safely into Compose [Color]. */
    fun parseHexColor(hex: String): Color? {
        val cleaned = hex.trim().removePrefix("#")
        val value = cleaned.toLongOrNull(16) ?: return null
        return when (cleaned.length) {
            6 -> Color(
                red = ((value shr 16) and 0xFF).toInt(),
                green = ((value shr 8) and 0xFF).toInt(),
                blue = (value and 0xFF).toInt(),
                alpha = 255,
            )
            8 -> Color(value.toInt())
            else -> null
        }
    }

    private fun parseHexWithAlpha(hex: String, alpha: Float): Color? =
        parseHexColor(hex)?.copy(alpha = alpha)
}

// ── Derived Surface & Overlay Extensions on Rust-Hydrated ReadingThemeSpec ────

/** Primary Mushaf page paper fill (`theme.background`). */
val ReadingThemeSpec.pageBg: Color get() = background

/** Stacked book-edge strip fill behind the page (`isDark ? #000000 : theme.card` — `main.tsx:726-730`). */
val ReadingThemeSpec.edgeBg: Color
    get() = if (isDark) Color.Black else card

/** Concentric book-edge divider hairline (`text @ 12%` light / `text @ 14%` dark). */
val ReadingThemeSpec.edgeBorderColor: Color
    get() = text.copy(alpha = if (isDark) 0.14f else 0.12f)

/** Solid Android Material 3 top/bottom bar & pill chrome surface (no iOS blur). */
val ReadingThemeSpec.chromeSurface: Color
    get() = background

/** Modal bottom sheet canvas surface matching Android `origin/develop` `BottomSheetModal`. */
val ReadingThemeSpec.sheetBackground: Color
    get() = background

/** Grouped card fill inside MushafSettingsSheet / QuickJumpSheet (`text @ 4%` subtle tint). */
val ReadingThemeSpec.sheetCardBackground: Color
    get() = text.copy(alpha = 0.04f)

/** Hairline border around grouped cards & chips (`text @ 6%` light / `text @ 8%` dark). */
val ReadingThemeSpec.sheetCardBorder: Color
    get() = text.copy(alpha = if (isDark) 0.08f else 0.06f)

/** Hairline separator between rows inside a grouped card (`text @ 8%`). */
val ReadingThemeSpec.hairlineDivider: Color
    get() = text.copy(alpha = 0.08f)

/** Sheet drag-handle indicator (`text @ 30%`). */
val ReadingThemeSpec.dragHandleColor: Color
    get() = text.copy(alpha = 0.30f)

/** Uppercase section label ink (`text @ 55%`). */
val ReadingThemeSpec.sectionLabelColor: Color
    get() = text.copy(alpha = 0.55f)

/** Primary interactive monochrome accent on Android Mushaf sheets & sliders. */
val ReadingThemeSpec.monochromeInk: Color get() = text

/** Active playback verse highlight (`text @ 12%` light / `text @ 10%` dark — `usePageHighlightColors.ts:20-22`). */
val ReadingThemeSpec.activeVerseFill: Color
    get() = text.copy(alpha = if (isDark) 0.10f else 0.12f)

/** Active karaoke word highlight during audio follow-along (subtle monochrome ink). */
val ReadingThemeSpec.activeWordFill: Color
    get() = text.copy(alpha = if (isDark) 0.18f else 0.20f)

/** Selected verse-unit overlay (`text @ 15%` dark / `text @ 18%` light — `VISUAL_SPEC_M2_M3_M4.json`). */
val ReadingThemeSpec.selectedVerseFill: Color
    get() = text.copy(alpha = if (isDark) 0.15f else 0.18f)

/** Theme zebra alternation tint on even thematic passages (`text @ 12%` — `themeGroups.ts`). */
val ReadingThemeSpec.themeZebraFill: Color
    get() = text.copy(alpha = 0.12f)

/** Temporary search-result jump flash highlight (monochrome ink tint). */
val ReadingThemeSpec.searchFlashFill: Color
    get() = text.copy(alpha = if (isDark) 0.16f else 0.18f)

/** Converts [ReadingThemeSpec] into [BayaanColors] when a sub-component needs full theme tokens. */
fun ReadingThemeSpec.toBayaanColors(): BayaanColors = BayaanColors.of(readingTheme = this)

/**
 * Pure renderer converting Rust-computed [FfiTajweedSpan] + [FfiAllahNameSpan] character spans
 * into a Compose [AnnotatedString] without any Kotlin-side Tajweed or Arabic rule logic.
 *
 * Layering matches `origin/develop`:
 * 1. Base text color
 * 2. Rust Tajweed / Silah spans (`span.colorArgb`)
 * 3. Optional Rust Allah/Rabb highlight spans (`allahColor`, takes visual priority over Tajweed)
 */
fun buildAnnotatedQuranText(
    text: String,
    defaultColor: Color,
    tajweedSpans: List<FfiTajweedSpan> = emptyList(),
    allahSpans: List<FfiAllahNameSpan> = emptyList(),
    allahColor: Color? = null,
): AnnotatedString {
    if (text.isEmpty() || (tajweedSpans.isEmpty() && (allahSpans.isEmpty() || allahColor == null))) {
        return AnnotatedString(text)
    }
    val len = text.length
    return buildAnnotatedString {
        append(text)
        addStyle(SpanStyle(color = defaultColor), 0, len)
        for (span in tajweedSpans) {
            val start = span.startChar.toInt().coerceIn(0, len)
            val end = span.endChar.toInt().coerceIn(start, len)
            if (end > start) {
                addStyle(SpanStyle(color = Color(span.colorArgb.toInt())), start, end)
            }
        }
        if (allahColor != null) {
            for (span in allahSpans) {
                val start = span.startChar.toInt().coerceIn(0, len)
                val end = span.endChar.toInt().coerceIn(start, len)
                if (end > start) {
                    addStyle(SpanStyle(color = allahColor), start, end)
                }
            }
        }
    }
}

/**
 * Exact Android `origin/develop` Mushaf page gesture detector (`usePageTextGestures.ts` parity):
 * - **Single Tap**: toggles immersive chrome (`onSingleTap`).
 * - **400 ms Long Press (`maxDistance = 20dp`)**: triggers tactile haptic feedback and invokes
 *   [onLongPressAt] with the exact pixel coordinates relative to this composable for single-unit
 *   selection (`VerseActionsSheet` Actions Hub).
 * - **Pager-Safe**: never consumes down or movement events prior to long-press activation, and
 *   cancels cleanly if pointer moves beyond `20dp`, a second finger touches down, or a scrolling
 *   parent takes the gesture. A touch that stops a moving list is neither a tap nor a long press.
 *
 * [onTapAt] sees a tap first; [onSingleTap] runs only when it returns false.
 */
fun Modifier.mushafAndroidGestures(
    gestureKey: Any,
    onSingleTap: () -> Unit,
    onLongPressAt: (Offset) -> Unit,
    performHapticOnLongPress: Boolean = false,
    onTapAt: (Offset) -> Boolean = { false },
): Modifier = mushafAndroidGestures(
    key1 = gestureKey,
    key2 = Unit,
    key3 = Unit,
    onSingleTap = onSingleTap,
    onLongPressAt = onLongPressAt,
    performHapticOnLongPress = performHapticOnLongPress,
    onTapAt = onTapAt,
)

/**
 * Multi-key overload avoiding per-recomposition `Triple(...)` allocations on hot Mushaf pages
 * while always reading fresh [onSingleTap] / [onLongPressAt] lambdas via [rememberUpdatedState].
 */
fun Modifier.mushafAndroidGestures(
    key1: Any?,
    key2: Any?,
    key3: Any?,
    onSingleTap: () -> Unit,
    onLongPressAt: (Offset) -> Unit,
    performHapticOnLongPress: Boolean = false,
    onTapAt: (Offset) -> Boolean = { false },
): Modifier = composed {
    val density = LocalDensity.current
    val view = LocalView.current
    val maxDistancePx = with(density) { MushafVisualTokens.LongPressMaxDistanceDp.toPx() }
    val latestOnSingleTap by rememberUpdatedState(onSingleTap)
    val latestOnLongPressAt by rememberUpdatedState(onLongPressAt)
    val latestOnTapAt by rememberUpdatedState(onTapAt)

    pointerInput(key1, key2, key3, maxDistancePx, performHapticOnLongPress) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false)
            // A moving list or pager takes the touch that stops it.
            if (down.isConsumed) return@awaitEachGesture
            val downPos = down.position
            val downId = down.id
            var longPressFired = false
            var cancelledByMoveOrMultiTouch = false

            val upBeforeTimeout = withTimeoutOrNull(MushafVisualTokens.LONG_PRESS_DURATION_MS) {
                while (true) {
                    val event = awaitPointerEvent(pass = PointerEventPass.Main)
                    val activePointers = event.changes.count { it.pressed }
                    if (activePointers > 1) {
                        cancelledByMoveOrMultiTouch = true
                        return@withTimeoutOrNull false
                    }
                    val change = event.changes.firstOrNull { it.id == downId }
                        ?: return@withTimeoutOrNull false

                    if (change.changedToUpIgnoreConsumed()) {
                        val movedDist = (change.position - downPos).getDistance()
                        return@withTimeoutOrNull !change.isConsumed && movedDist <= maxDistancePx
                    }

                    if (change.isConsumed || (change.position - downPos).getDistance() > maxDistancePx) {
                        cancelledByMoveOrMultiTouch = true
                        return@withTimeoutOrNull false
                    }

                    // This page sees the Main pass before its scrolling parents do, so what they
                    // consume shows only in the Final pass. The distance check cannot replace it: the
                    // page moves with the finger once the parent scrolls.
                    val finalChange = awaitPointerEvent(pass = PointerEventPass.Final)
                        .changes.firstOrNull { it.id == downId }
                    if (finalChange == null || finalChange.isConsumed) {
                        cancelledByMoveOrMultiTouch = true
                        return@withTimeoutOrNull false
                    }
                }
            }

            if (upBeforeTimeout == true) {
                if (!latestOnTapAt(downPos)) latestOnSingleTap()
                return@awaitEachGesture
            }

            if (upBeforeTimeout == null && !cancelledByMoveOrMultiTouch) {
                longPressFired = true
                if (performHapticOnLongPress) {
                    view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                }
                latestOnLongPressAt(downPos)
            }

            if (longPressFired) {
                // Drain until pointer lift so releasing the long-press never leaks into pager/tap.
                while (true) {
                    val event = awaitPointerEvent(pass = PointerEventPass.Main)
                    val change = event.changes.firstOrNull { it.id == downId } ?: break
                    change.consume()
                    if (change.changedToUpIgnoreConsumed()) break
                }
            }
        }
    }
}

/**
 * Exact `origin/develop` sheet hairline outline (`borderTopWidth`, `borderLeftWidth`,
 * `borderRightWidth`, `borderTopLeftRadius = 20dp`, `borderTopRightRadius = 20dp`, NO bottom edge).
 *
 * Applied inside `ModalBottomSheet` content (never on `ModalBottomSheet(modifier = ...)`, which
 * avoids Material 3 `draggableAnchors` offset artifacts) and caches the [Path] + [Stroke] in
 * `drawWithCache` for zero per-frame draw allocations.
 */
fun Modifier.mushafSheetTopBorder(
    color: Color,
    cornerRadius: Dp = 20.dp,
    strokeWidth: Dp = 1.dp,
): Modifier = drawWithCache {
    val sw = strokeWidth.toPx()
    val half = sw / 2f
    val r = cornerRadius.toPx().coerceAtMost(size.width / 2f).coerceAtMost(size.height)
    val left = half
    val top = half
    val right = (size.width - half).coerceAtLeast(left)
    val bottom = size.height
    val borderPath = Path().apply {
        moveTo(left, bottom)
        lineTo(left, top + r)
        arcTo(
            rect = Rect(left, top, left + 2f * r, top + 2f * r),
            startAngleDegrees = 180f,
            sweepAngleDegrees = 90f,
            forceMoveTo = false,
        )
        lineTo(right - r, top)
        arcTo(
            rect = Rect(right - 2f * r, top, right, top + 2f * r),
            startAngleDegrees = 270f,
            sweepAngleDegrees = 90f,
            forceMoveTo = false,
        )
        lineTo(right, bottom)
    }
    val stroke = Stroke(width = sw)
    onDrawWithContent {
        drawContent()
        drawPath(path = borderPath, color = color, style = stroke)
    }
}
