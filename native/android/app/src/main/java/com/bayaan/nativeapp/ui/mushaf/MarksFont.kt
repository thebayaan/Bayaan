package com.bayaan.nativeapp.ui.mushaf

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.Typeface
import com.bayaan.nativeapp.core.model.MushafScript
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * A copy of a mushaf font that draws nothing but the marks which tajweed colours apart from their letter: the
 * small alef and the tanween. Text set in it lies exactly where the font itself puts it, so painted over the
 * text it gives those marks their colour and leaves the letter its own.
 */
internal object MarksFont {
    /** The small alef, and the closed and open tanween. */
    const val MARKS = "\u0670\u064B\u064C\u064D\u08F0\u08F1\u08F2"

    private val fileNames = ConcurrentHashMap<FontFamily, String>()
    private val families = ConcurrentHashMap<File, FontFamily>()

    /** Remembers which file [family] was made from, for the texts that are drawn in it. */
    fun remember(family: FontFamily, script: MushafScript): FontFamily {
        fileNames[family] = when (script) {
            MushafScript.MADANI_1405 -> "DigitalKhattQuranicV1.otf"
            MushafScript.INDO_PAK -> "DigitalKhattIndoPak.otf"
            else -> "DigitalKhattFont.otf"
        }
        return family
    }

    /** The marks of [family]; null for another font, or when the copy cannot be made. */
    fun of(context: Context, family: FontFamily): FontFamily? =
        fileOf(context, family)?.takeIf { it.isFile }?.let { of(context, it) }

    /** The marks of [family] when an earlier text has already needed them. */
    fun ready(context: Context, family: FontFamily): FontFamily? = fileOf(context, family)?.let(families::get)

    private fun fileOf(context: Context, family: FontFamily): File? =
        fileNames[family]?.let { File(context.filesDir, "bayaan_data/fonts/$it") }

    fun of(context: Context, font: File): FontFamily? = families[font] ?: run {
        val copy = FontCopies.copy(context, "marks-${font.name}", font, ::onlyMarks) ?: return null
        val typeface = FontCopies.fromFile(context, copy) ?: return null
        FontFamily(Typeface(typeface)).also { families[font] = it }
    }

    fun onlyMarks(font: ByteArray): ByteArray? {
        val tables = OpenTypeFile.tables(font) ?: return null
        val characters = tables["cmap"] ?: return null
        val marks = MARKS.mapNotNullTo(HashSet()) { glyphOf(characters, it.code) }
        tables["GSUB"]?.let { addVariants(it, marks) }
        return StaticFont.of(font, shown = marks)
    }

    /** From the character map in format 4, which these fonts have. */
    private fun glyphOf(map: ByteBuffer, character: Int): Int? {
        val table = (0 until map.unsigned(2)).map { map.getInt(4 + 8 * it + 4) }
            .firstOrNull { map.unsigned(it) == 4 } ?: return null
        val count = map.unsigned(table + 6) / 2
        val ends = table + 14
        val starts = ends + 2 * count + 2
        val segment = (0 until count).firstOrNull { map.unsigned(ends + 2 * it) >= character } ?: return null
        val start = map.unsigned(starts + 2 * segment)
        if (start > character) return null
        val delta = map.unsigned(starts + 2 * count + 2 * segment)
        val rangeAt = starts + 4 * count + 2 * segment
        val range = map.unsigned(rangeAt)
        if (range == 0) return character + delta and 0xFFFF
        val glyph = map.unsigned(rangeAt + range + 2 * (character - start))
        return if (glyph == 0) null else glyph + delta and 0xFFFF
    }

    /** Adds every glyph that the shaping rules put in place of one of [glyphs]. */
    private fun addVariants(rules: ByteBuffer, glyphs: MutableSet<Int>) {
        val lookups = rules.unsigned(8)
        val single = (0 until rules.unsigned(lookups)).flatMap { index ->
            val lookup = lookups + rules.unsigned(lookups + 2 + 2 * index)
            (0 until rules.unsigned(lookup + 4)).mapNotNull { part ->
                val at = lookup + rules.unsigned(lookup + 6 + 2 * part)
                when (rules.unsigned(lookup)) {
                    SINGLE -> at
                    EXTENSION -> (at + rules.getInt(at + 4)).takeIf { rules.unsigned(at + 2) == SINGLE }
                    else -> null
                }
            }
        }
        do {
            val before = glyphs.size
            for (rule in single) {
                val covered = coverage(rules, rule + rules.unsigned(rule + 2))
                for (glyph in glyphs.toList()) {
                    val index = covered[glyph] ?: continue
                    glyphs += if (rules.unsigned(rule) == 1) {
                        glyph + rules.getShort(rule + 4) and 0xFFFF
                    } else {
                        rules.unsigned(rule + 6 + 2 * index)
                    }
                }
            }
        } while (glyphs.size > before)
    }

    private fun coverage(rules: ByteBuffer, at: Int): Map<Int, Int> {
        val count = rules.unsigned(at + 2)
        if (rules.unsigned(at) == 1) return (0 until count).associateBy { rules.unsigned(at + 4 + 2 * it) }
        return buildMap {
            for (range in 0 until count) {
                val entry = at + 4 + 6 * range
                val first = rules.unsigned(entry)
                for (glyph in first..rules.unsigned(entry + 2)) put(glyph, rules.unsigned(entry + 4) + glyph - first)
            }
        }
    }

    private fun ByteBuffer.unsigned(at: Int): Int = getShort(at).toInt() and 0xFFFF

    private const val SINGLE = 1
    private const val EXTENSION = 7
}

/** The font that draws only the marks of [family]; null until it is there, which is once in the app's life. */
@Composable
internal fun rememberMarksFont(family: FontFamily?, isNeeded: Boolean): FontFamily? {
    val context = LocalContext.current.applicationContext
    // At once when it is there: a verse that scrolls into view must not change its colours before the eye.
    val ready = remember(family, isNeeded) { if (family == null || !isNeeded) null else MarksFont.ready(context, family) }
    val marks by produceState(ready, family, isNeeded) {
        value = if (family == null || !isNeeded) null else withContext(Dispatchers.IO) { MarksFont.of(context, family) }
    }
    return marks
}
