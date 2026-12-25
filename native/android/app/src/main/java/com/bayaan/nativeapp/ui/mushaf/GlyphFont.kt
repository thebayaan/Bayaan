package com.bayaan.nativeapp.ui.mushaf

import android.content.Context
import android.graphics.Paint
import android.graphics.Typeface
import android.util.Log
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
    private const val TAG = "GlyphFont"

    /** Without the tables that shape text; they would move marks by rules of their own. */
    private val LEFT_OUT = setOf("GSUB", "GPOS", "GDEF", "DSIG", "kern", "cmap")

    /** The font read by [bytes], or null when this Android cannot read it. */
    fun load(context: Context, name: String, bytes: () -> ByteArray?): Typeface? = runCatching {
        val source = bytes() ?: return null
        val file = File(File(context.cacheDir, "glyph-fonts").apply { mkdirs() }, "${source.size}-$name")
        if (file.isFile) read(file, source)?.let { return it }
        // None yet, or a damaged one.
        val partial = File.createTempFile(name, ".tmp", file.parentFile)
        try {
            partial.writeBytes(withGlyphCodes(source) ?: return null)
            if (!partial.renameTo(file)) partial.copyTo(file, overwrite = true)
        } finally {
            partial.delete()
        }
        read(file, source)
    }.onFailure { Log.w(TAG, "No glyph font for $name", it) }.getOrNull()

    private fun read(file: File, source: ByteArray): Typeface? =
        runCatching { Typeface.createFromFile(file) }.getOrNull()?.takeIf { showsGlyphsOf(it, source) }

    /** An Android that cannot read the font answers with one of its own, without these characters. */
    private fun showsGlyphsOf(typeface: Typeface, source: ByteArray): Boolean {
        val tables = tablesOf(source) ?: return false
        val unitsPerEm = tables.getValue("head").getShort(18).toInt() and 0xFFFF
        val metrics = tables.getValue("hmtx")
        val count = tables.getValue("hhea").getShort(34).toInt() and 0xFFFF
        val glyph = (1 until count).firstOrNull { metrics.getShort(it * 4).toInt() != 0 } ?: return false
        val paint = Paint().apply {
            this.typeface = typeface
            textSize = unitsPerEm.toFloat()
        }
        val advance = metrics.getShort(glyph * 4).toInt() and 0xFFFF
        return abs(paint.measureText(charArrayOf(codeOf(glyph)), 0, 1) - advance) <= 2f
    }

    fun codeOf(glyph: Int): Char = (FIRST_CODE + glyph).toChar()

    /** Null when [font] is no single OpenType font or has too many glyphs. */
    fun withGlyphCodes(font: ByteArray): ByteArray? {
        val kept = tablesOf(font)?.filterKeys { it !in LEFT_OUT } ?: return null
        val glyphs = (kept["maxp"] ?: return null).getShort(4).toInt() and 0xFFFF
        if (glyphs !in 2..MAX_GLYPHS) return null
        val tables = (kept + ("cmap" to characterMap(glyphs))).toSortedMap()

        val dataStart = 12 + 16 * tables.size
        val out = ByteBuffer.allocate(dataStart + tables.values.sumOf { padded(it.remaining()) })
        val power = Integer.highestOneBit(tables.size)
        out.putInt(ByteBuffer.wrap(font).getInt(0)).putShort(tables.size.toShort())
        out.putShort((power * 16).toShort()).putShort(Integer.numberOfTrailingZeros(power).toShort())
        out.putShort(((tables.size - power) * 16).toShort())
        var offset = dataStart
        for ((tag, data) in tables) {
            val length = data.remaining()
            out.put(tag.toByteArray(Charsets.ISO_8859_1)).putInt(checksum(data)).putInt(offset).putInt(length)
            for (i in 0 until length) out.put(offset + i, data.get(i))
            offset += padded(length)
        }
        return out.array()
    }

    /** Each table by its tag, from position 0. */
    private fun tablesOf(font: ByteArray): Map<String, ByteBuffer>? {
        val all = ByteBuffer.wrap(font)
        if (font.size < 12 || all.getInt(0) !in listOf(0x00010000, 0x4F54544F)) return null
        return (0 until all.getShort(4)).associate { index ->
            val entry = 12 + 16 * index
            val tag = String(font, entry, 4, Charsets.ISO_8859_1)
            tag to ByteBuffer.wrap(font, all.getInt(entry + 8), all.getInt(entry + 12)).slice()
        }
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

    private fun padded(length: Int): Int = (length + 3) and 3.inv()

    private fun checksum(data: ByteBuffer): Int {
        var sum = 0
        for (i in 0 until data.remaining()) sum += (data.get(i).toInt() and 0xFF) shl (24 - 8 * (i and 3))
        return sum
    }
}
