package com.bayaan.nativeapp.ui.study

import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.ffi.FfiVerseHighlightColorSpec

// ── 5 Canonical Pastel Highlight Swatches (`types/verse-annotations.ts`) ────────

@Immutable
data class HighlightSwatchOption(
    val id: String,
    val displayName: String,
    val hex: String,
    val swatchColor: Color,
    val ffiColor: FfiHighlightColor,
)

object StudyHighlightPalette {
    val defaults: List<HighlightSwatchOption> = listOf(
        HighlightSwatchOption(
            id = "yellow",
            displayName = "Yellow",
            hex = "#FFF3B0",
            swatchColor = Color(0xFFFFF3B0),
            ffiColor = FfiHighlightColor.YELLOW,
        ),
        HighlightSwatchOption(
            id = "green",
            displayName = "Green",
            hex = "#B8F0C0",
            swatchColor = Color(0xFFB8F0C0),
            ffiColor = FfiHighlightColor.GREEN,
        ),
        HighlightSwatchOption(
            id = "blue",
            displayName = "Blue",
            hex = "#B0D4FF",
            swatchColor = Color(0xFFB0D4FF),
            ffiColor = FfiHighlightColor.BLUE,
        ),
        HighlightSwatchOption(
            id = "orange",
            displayName = "Orange",
            hex = "#FFD4B0",
            swatchColor = Color(0xFFFFD4B0),
            ffiColor = FfiHighlightColor.ORANGE,
        ),
        HighlightSwatchOption(
            id = "purple",
            displayName = "Purple",
            hex = "#D4B0FF",
            swatchColor = Color(0xFFD4B0FF),
            ffiColor = FfiHighlightColor.PURPLE,
        ),
    )

    fun fromFfi(specs: List<FfiVerseHighlightColorSpec>): List<HighlightSwatchOption> {
        val mapped = specs
            .filterNot { it.isBookmarkTint }
            .mapNotNull { spec ->
                val ffiColor = when (spec.id.lowercase()) {
                    "yellow" -> FfiHighlightColor.YELLOW
                    "green" -> FfiHighlightColor.GREEN
                    "blue" -> FfiHighlightColor.BLUE
                    "orange" -> FfiHighlightColor.ORANGE
                    "purple" -> FfiHighlightColor.PURPLE
                    else -> return@mapNotNull null
                }
                val parsed = parseOpaqueHex(spec.rgbHex) ?: defaults.first { it.ffiColor == ffiColor }.swatchColor
                HighlightSwatchOption(
                    id = spec.id.lowercase(),
                    displayName = spec.id.replaceFirstChar { it.uppercaseChar() },
                    hex = spec.rgbHex,
                    swatchColor = parsed,
                    ffiColor = ffiColor,
                )
            }
        return mapped.ifEmpty { defaults }
    }

    fun resolveSwatchColor(hexOrKey: String?, swatches: List<HighlightSwatchOption> = defaults): Color? {
        if (hexOrKey.isNullOrBlank()) return null
        val matched = swatches.firstOrNull {
            it.hex.equals(hexOrKey, ignoreCase = true) || it.id.equals(hexOrKey, ignoreCase = true)
        }
        return matched?.swatchColor ?: parseOpaqueHex(hexOrKey)
    }

    fun resolveHex(hexOrKey: String, swatches: List<HighlightSwatchOption> = defaults): String {
        val matched = swatches.firstOrNull {
            it.hex.equals(hexOrKey, ignoreCase = true) || it.id.equals(hexOrKey, ignoreCase = true)
        }
        return matched?.hex ?: hexOrKey
    }

    private fun parseOpaqueHex(hex: String): Color? {
        val cleaned = hex.trim().removePrefix("#")
        val value = cleaned.toLongOrNull(16) ?: return null
        return when (cleaned.length) {
            6 -> Color(0xFF000000L or value)
            8 -> Color(value)
            else -> null
        }
    }
}
