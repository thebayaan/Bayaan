package com.bayaan.nativeapp.ui.study

import android.content.Context
import android.graphics.Typeface
import android.graphics.fonts.Font
import android.os.Build
import android.util.Log
import androidx.annotation.RequiresApi
import com.bayaan.nativeapp.ui.mushaf.FontCopies
import com.bayaan.nativeapp.ui.mushaf.MarksFont
import com.bayaan.nativeapp.ui.mushaf.OpenTypeFile
import java.io.File
import java.nio.ByteBuffer
import android.graphics.fonts.FontFamily as PlatformFontFamily

/**
 * The IndoPak font followed by the small waw of the Madani one, so that text shows that letter as the page does.
 *
 * The IndoPak font also lacks seven marks (U+06D7, 06E0, 06EC, 06E7, 065C, 06E3, 08F3). Those are left to the
 * phone's own fonts, as in the React Native app: a mark of the Madani font has no height without its own letter,
 * and was drawn on the baseline, inside the letter. Null when a font cannot be read, and before Android 10, which
 * has no such list of fonts.
 */
internal fun indoPakTypeface(context: Context, fontsDir: File): Typeface? =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        runCatching {
            val madani = File(fontsDir, "DigitalKhattFont.otf")
            val smallWaw = requireNotNull(
                FontCopies.copy(context, "small-waw-${madani.name}", madani) { onlyCharacter(it, SMALL_WAW) },
            )
            Typeface.CustomFallbackBuilder(platformFamily(File(fontsDir, "DigitalKhattIndoPak.otf")))
                .addCustomFallback(platformFamily(smallWaw))
                .build()
        }.onFailure { Log.w("IndoPakFontFallback", "IndoPak fallback font unavailable", it) }.getOrNull()
    } else {
        null
    }

private const val SMALL_WAW = 0x06E5

/** [font] with a character map of [character] alone, so that as a fallback it draws nothing else. */
private fun onlyCharacter(font: ByteArray, character: Int): ByteArray? {
    val tables = OpenTypeFile.tables(font) ?: return null
    val glyph = MarksFont.glyphOf(tables["cmap"] ?: return null, character) ?: return null
    val values = intArrayOf(
        // One subtable, for Unicode on Windows, at byte 12.
        0, 1, 3, 1, 0, 12,
        // Format 4, 32 bytes, two segments: the character, then the one that ends every such table.
        4, 32, 0, 4, 4, 1, 0,
        character, 0xFFFF, 0, character, 0xFFFF, glyph - character, 1, 0, 0,
    )
    val map = ByteBuffer.allocate(2 * values.size)
    values.forEach { map.putShort(it.toShort()) }
    map.flip()
    return OpenTypeFile.build(tables + ("cmap" to map))
}

@RequiresApi(Build.VERSION_CODES.Q)
private fun platformFamily(file: File): PlatformFontFamily = PlatformFontFamily.Builder(Font.Builder(file).build()).build()
