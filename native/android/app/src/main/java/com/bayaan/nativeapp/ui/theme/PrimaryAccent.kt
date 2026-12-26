package com.bayaan.nativeapp.ui.theme

import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color

/** The 18 user-selectable primary accent colors (`styles/colorSchemes.ts#primaryColors`). */
@Immutable
enum class PrimaryAccent(val id: String, val color: Color) {
    Blue("Blue", rgb(0x2196F3)),
    Green("Green", rgb(0x4CAF50)),
    Red("Red", rgb(0xF44336)),
    Orange("Orange", rgb(0xFF9800)),
    Purple("Purple", rgb(0x673AB7)),
    DeepBlue("DeepBlue", rgb(0x1565C0)),
    Teal("Teal", rgb(0x009688)),
    Cyan("Cyan", rgb(0x00BCD4)),
    Indigo("Indigo", rgb(0x3F51B5)),
    DeepOrange("DeepOrange", rgb(0xFF5722)),
    Rose("Rose", rgb(0xE91E63)),
    Amber("Amber", rgb(0xFFC107)),
    Brown("Brown", rgb(0x795548)),
    Pink("Pink", rgb(0xFF4081)),
    Lime("Lime", rgb(0xCDDC39)),
    DeepPurple("DeepPurple", rgb(0x7E57C2)),
    Slate("Slate", rgb(0x607D8B)),
    Steel("Steel", rgb(0x455A64));

    companion object {
        /** Production default primary accent: Blue `#2196F3` (`store/themeStore.ts`). */
        val Default: PrimaryAccent = Blue

        fun fromId(id: String?): PrimaryAccent? = entries.firstOrNull { it.id.equals(id, ignoreCase = true) }
    }
}
