package com.bayaan.nativeapp.ui.collection

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.ffi.FfiVerseHighlightColorSpec

internal fun loadHighlightPalette(engine: BayaanEngine): List<HighlightColorChoice> {
    val specs: List<FfiVerseHighlightColorSpec> = runCatching {
        engine.verseHighlightPalette().filter { !it.isBookmarkTint }
    }.getOrDefault(emptyList())
    if (specs.isEmpty()) {
        return FfiHighlightColor.entries.map { color ->
            HighlightColorChoice(
                color = color,
                id = color.name.lowercase(),
                rgbHex = defaultHighlightHex(color),
                tintArgb = defaultHighlightArgb(color),
            )
        }
    }
    return specs.mapNotNull { spec ->
        val color = parseHighlightColorId(spec.id) ?: return@mapNotNull null
        HighlightColorChoice(
            color = color,
            id = spec.id,
            rgbHex = spec.rgbHex,
            tintArgb = spec.argb.toLong() and 0xFFFF_FFFFL,
        )
    }
}

private fun parseHighlightColorId(raw: String): FfiHighlightColor? = when (raw.trim().lowercase()) {
    "yellow" -> FfiHighlightColor.YELLOW
    "green" -> FfiHighlightColor.GREEN
    "blue" -> FfiHighlightColor.BLUE
    "orange" -> FfiHighlightColor.ORANGE
    "purple" -> FfiHighlightColor.PURPLE
    else -> null
}

internal fun defaultHighlightHex(color: FfiHighlightColor): String = when (color) {
    FfiHighlightColor.YELLOW -> "#FFF3B0"
    FfiHighlightColor.GREEN -> "#B8F0C0"
    FfiHighlightColor.BLUE -> "#B0D4FF"
    FfiHighlightColor.ORANGE -> "#FFD4B0"
    FfiHighlightColor.PURPLE -> "#D4B0FF"
}

internal fun defaultHighlightArgb(color: FfiHighlightColor): Long = when (color) {
    FfiHighlightColor.YELLOW -> 0x4DFFF3B0L
    FfiHighlightColor.GREEN -> 0x4DB8F0C0L
    FfiHighlightColor.BLUE -> 0x4DB0D4FFL
    FfiHighlightColor.ORANGE -> 0x4DFFD4B0L
    FfiHighlightColor.PURPLE -> 0x4DD4B0FFL
}
