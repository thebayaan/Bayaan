package com.bayaan.nativeapp.ui.mushaf

import android.content.Context
import android.graphics.Paint
import android.graphics.Typeface
import java.io.File
import java.nio.ByteBuffer
import kotlin.math.abs

/**
 * A copy of a font in which every glyph has a character of its own, for Android 11 and older: they cannot draw
 * a glyph by its number (`Canvas.drawGlyphs`), and shaping the text again breaks its letters apart where their
 * colours change. The page then shows the glyphs Rust chose on every Android.
 */
internal object GlyphFont {
    /** Private characters: nothing shapes or joins them. */
    const val FIRST_CODE = 0xE000
    private const val MAX_GLYPHS = 6_400
    private const val CHECKED_GLYPHS = 40

    /** Without the tables that shape text; they would move marks by rules of their own. */
    private val LEFT_OUT = setOf("GSUB", "GPOS", "GDEF", "DSIG", "kern", "cmap")

    /** A font whose characters are the glyphs of [source], or null when this Android cannot read it. */
    fun load(context: Context, source: File): Typeface? {
        val copy = FontCopies.copy(context, "glyphs-${source.name}", source) { withGlyphCodes(StaticFont.of(it)) }
            ?: return null
        return runCatching { Typeface.createFromFile(copy).takeIf { showsGlyphs(it, copy.readBytes()) } }.getOrNull()
    }

    /** An Android that cannot read the font answers with one of its own, whose characters have other widths. */
    private fun showsGlyphs(typeface: Typeface, font: ByteArray): Boolean {
        val tables = OpenTypeFile.tables(font) ?: return false
        val metrics = tables.getValue("hmtx")
        val count = tables.getValue("hhea").getShort(34).toInt() and 0xFFFF
        val paint = Paint().apply {
            this.typeface = typeface
            textSize = OpenTypeFile.unitsPerEm(tables).toFloat()
        }
        return (1 until count step (count / CHECKED_GLYPHS).coerceAtLeast(1)).all { glyph ->
            val advance = metrics.getShort(glyph * 4).toInt() and 0xFFFF
            abs(paint.measureText(charArrayOf(codeOf(glyph)), 0, 1) - advance) <= 2f
        }
    }

    fun codeOf(glyph: Int): Char = (FIRST_CODE + glyph).toChar()

    /** Null when [font] is no single OpenType font or has too many glyphs. */
    fun withGlyphCodes(font: ByteArray): ByteArray? {
        val kept = OpenTypeFile.tables(font)?.filterKeys { it !in LEFT_OUT } ?: return null
        if ("maxp" !in kept) return null
        val glyphs = OpenTypeFile.glyphCount(kept)
        if (glyphs !in 2..MAX_GLYPHS) return null
        return OpenTypeFile.build(kept + ("cmap" to characterMap(glyphs)))
    }

    /** The characters from [FIRST_CODE] on for all glyphs but 0, the missing one; for old and for new readers. */
    private fun characterMap(glyphs: Int): ByteBuffer {
        val first = FIRST_CODE + 1
        val last = FIRST_CODE + glyphs - 1
        val short = 32
        val map = ByteBuffer.allocate(20 + short + 28)
        map.putShort(0).putShort(2)
        map.putShort(3).putShort(1).putInt(20)
        map.putShort(3).putShort(10).putInt(20 + short)
        // Format 4: one range, and the one that ends every such table.
        map.putShort(4).putShort(short.toShort()).putShort(0).putShort(4).putShort(4).putShort(1).putShort(0)
        map.putShort(last.toShort()).putShort(-1).putShort(0)
        map.putShort(first.toShort()).putShort(-1)
        map.putShort((-FIRST_CODE).toShort()).putShort(1)
        map.putShort(0).putShort(0)
        // Format 12: the same range.
        map.putShort(12).putShort(0).putInt(28).putInt(0).putInt(1)
        map.putInt(first).putInt(last).putInt(1)
        map.flip()
        return map
    }
}
