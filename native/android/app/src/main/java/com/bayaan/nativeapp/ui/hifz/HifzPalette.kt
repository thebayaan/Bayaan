package com.bayaan.nativeapp.ui.hifz

import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color

/**
 * Authoritative `origin/develop` in-Mushaf recitation overlay color tokens matching:
 * - `components/mushaf/RecitationMicButton.tsx:202,225` (`LIVE_MIC_COLOR`)
 * - `components/mushaf/skia/useRecitationMarkColors.ts:14-16` (`mistakeColor`)
 * - `components/mushaf/skia/useRecitationLineHighlights.ts:86-97` (`ayahFlag`, `recited`, `word`)
 * - `components/mushaf/skia/useRecitationHiddenText.ts:16` (`HIDDEN`)
 *
 * Strictly dormant in default production Android builds where
 * [RecitationAvailability.isRecitationAvailable] is `false`.
 */
object RecitationOverlayTokens {
    /** Live recording indicator red (`RecitationMicButton.tsx:202`). */
    val LiveMicRed: Color = Color(0xFFFF3B30)

    /** Subtle tinted pill fill behind active live mic (`RecitationMicButton.tsx:225`). */
    val LiveMicPillBackground: Color = LiveMicRed.copy(alpha = 0.15f)

    /** Mistake letter & underline ink on dark reading themes (`useRecitationMarkColors.ts:15`). */
    val MistakeDark: Color = Color(0xFFFF6B6B)

    /** Mistake letter & underline ink on light reading themes (`useRecitationMarkColors.ts:15`). */
    val MistakeLight: Color = Color(0xFFD32F2F)

    /** Tashkeel (Beta) mark ink on dark reading themes (`useRecitationMarkColors.ts`). */
    val TashkeelDark: Color = Color(0xFFFBBF24)

    /** Tashkeel (Beta) mark ink on light reading themes (`useRecitationMarkColors.ts`). */
    val TashkeelLight: Color = Color(0xFFB45309)

    /** Tajweed (Alpha) mark ink on dark reading themes (`useRecitationMarkColors.ts`). */
    val TajweedDark: Color = Color(0xFF60A5FA)

    /** Tajweed (Alpha) mark ink on light reading themes (`useRecitationMarkColors.ts`). */
    val TajweedLight: Color = Color(0xFF1D4ED8)

    /**
     * Hidden word ink under `recitationHideText = true` (`useRecitationHiddenText.ts:16`):
     * fully transparent glyphs preserving exact Mushaf line metrics and ayah marker positions.
     */
    val HiddenText: Color = Color.Transparent

    /** Bayaan semantic teal accent for ready/completed states. */
    val AccentTeal: Color = Color(0xFF0D9488)
}

/**
 * Exact `origin/develop` mistake ink color (`useRecitationMarkColors.ts:14-16`).
 */
fun recitationMistakeColor(isDarkMode: Boolean): Color =
    if (isDarkMode) RecitationOverlayTokens.MistakeDark else RecitationOverlayTokens.MistakeLight

fun recitationTashkeelColor(isDarkMode: Boolean): Color =
    if (isDarkMode) RecitationOverlayTokens.TashkeelDark else RecitationOverlayTokens.TashkeelLight

fun recitationTajweedColor(isDarkMode: Boolean): Color =
    if (isDarkMode) RecitationOverlayTokens.TajweedDark else RecitationOverlayTokens.TajweedLight

fun recitationMarkColor(kind: com.bayaan.nativeapp.hifz.HifzWordMarkKind, isDarkMode: Boolean): Color =
    when (kind) {
        com.bayaan.nativeapp.hifz.HifzWordMarkKind.TASHKEEL -> recitationTashkeelColor(isDarkMode)
        com.bayaan.nativeapp.hifz.HifzWordMarkKind.TAJWEED -> recitationTajweedColor(isDarkMode)
        else -> recitationMistakeColor(isDarkMode)
    }

/**
 * Resolved per-page in-Mushaf recitation overlay colors derived from the active reading theme's
 * ink color and dark/light mode (`useRecitationLineHighlights.ts:86-97`).
 */
@Immutable
data class RecitationOverlayColors(
    val mistakeInk: Color,
    val mistakeUnderline: Color,
    val addedCaret: Color,
    val ayahFlagBand: Color,
    val recitedAyahTint: Color,
    val activeWordHighlight: Color,
    val hiddenWordInk: Color = RecitationOverlayTokens.HiddenText,
    val liveMicTint: Color = RecitationOverlayTokens.LiveMicRed,
    val liveMicPillBackground: Color = RecitationOverlayTokens.LiveMicPillBackground,
)

/**
 * Builds the exact `origin/develop` in-Mushaf recitation overlay color set for a reading page.
 */
fun recitationOverlayColors(
    textColor: Color,
    isDarkMode: Boolean,
): RecitationOverlayColors {
    val mistake = recitationMistakeColor(isDarkMode)
    return RecitationOverlayColors(
        mistakeInk = mistake,
        mistakeUnderline = mistake,
        addedCaret = mistake,
        ayahFlagBand = mistake.copy(alpha = if (isDarkMode) 0.22f else 0.14f),
        recitedAyahTint = textColor.copy(alpha = if (isDarkMode) 0.05f else 0.06f),
        activeWordHighlight = textColor.copy(alpha = if (isDarkMode) 0.22f else 0.25f),
    )
}
