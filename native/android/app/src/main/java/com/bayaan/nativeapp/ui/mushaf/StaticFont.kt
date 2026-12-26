package com.bayaan.nativeapp.ui.mushaf

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer

/**
 * Turns a variable font with `CFF2` outlines, as the Digital Khatt fonts are, into one with the same outlines
 * in the older `CFF ` table, at the font's default design. Android 7 cannot read `CFF2` at all. The rules that
 * shape the text stay as they are, without their variations.
 */
internal object StaticFont {
    private val VARIABLE = setOf("CFF2", "fvar", "avar", "HVAR", "VVAR", "MVAR", "STAT", "DSIG")

    /** [font] itself when it has no such outlines. Of [shown] only these glyphs have an outline in the copy. */
    fun of(font: ByteArray, shown: Set<Int>? = null): ByteArray {
        val tables = OpenTypeFile.tables(font) ?: return font
        val outlines = Cff2Outlines(tables["CFF2"] ?: return font)
        val glyphs = OpenTypeFile.glyphCount(tables)
        require(glyphs == outlines.glyphCount) { "$glyphs glyphs, but ${outlines.glyphCount} outlines" }
        val cff = cff(List(glyphs) { if (shown == null || it in shown) outlines.charString(it) else EMPTY }, OpenTypeFile.unitsPerEm(tables))
        val kept = tables.filterKeys { it !in VARIABLE }.mapValues { (tag, table) ->
            if (tag == "GDEF") withoutVariations(table) else table
        }
        return OpenTypeFile.build(kept + ("CFF " to ByteBuffer.wrap(cff)))
    }

    /**
     * Says that the table is of version 1.2, which has no variations. The rules that place marks still point at
     * them, and Android 8 and 9 add them to the default design in full: letters and marks stand far apart.
     */
    private fun withoutVariations(definitions: ByteBuffer): ByteBuffer {
        val bytes = ByteArray(definitions.remaining()).also { definitions.duplicate().get(it) }
        if (bytes[1].toInt() == 1 && bytes[3] > 2) bytes[3] = 2
        return ByteBuffer.wrap(bytes)
    }

    /** An outline that ends at once. */
    private val EMPTY = byteArrayOf(14)

    /** A `CFF ` table of [charStrings]. Its glyphs have numbers and no names (CID), as the font names none. */
    private fun cff(charStrings: List<ByteArray>, unitsPerEm: Int): ByteArray {
        val head = byteArrayOf(1, 0, 4, 4) + index(listOf("Static".toByteArray()))
        val strings = index(listOf("Adobe".toByteArray(), "Identity".toByteArray())) + index(emptyList())
        val outlines = index(charStrings)
        val charset = byteArrayOf(2) + short(1) + short(charStrings.size - 2)
        val select = byteArrayOf(3) + short(1) + short(0) + byteArrayOf(0) + short(charStrings.size)

        fun top(start: Int): ByteArray {
            val fonts = start + charset.size + select.size + outlines.size
            return number(FIRST_STRING) + number(FIRST_STRING + 1) + number(0) + byteArrayOf(12, 30) +
                scale(unitsPerEm) + number(0) + number(0) + scale(unitsPerEm) + number(0) + number(0) + byteArrayOf(12, 7) +
                number(charStrings.size) + byteArrayOf(12, 34) +
                number(start) + byteArrayOf(15) +
                number(start + charset.size) + byteArrayOf(12, 37) +
                number(start + charset.size + select.size) + byteArrayOf(17) +
                number(fonts) + byteArrayOf(12, 36)
        }

        // Numbers have one length whatever they say, so the first try already has the right size.
        val start = head.size + index(listOf(top(0))).size + strings.size
        val out = ByteArrayOutputStream(start + outlines.size + 64)
        out.write(head)
        out.write(index(listOf(top(start))))
        out.write(strings)
        out.write(charset)
        out.write(select)
        out.write(outlines)
        // The one font all glyphs belong to, with an empty private part.
        out.write(index(listOf(number(0) + number(0) + byteArrayOf(18))))
        return out.toByteArray()
    }

    private const val FIRST_STRING = 391

    private fun short(value: Int): ByteArray = byteArrayOf((value shr 8).toByte(), value.toByte())

    private fun number(value: Int): ByteArray = byteArrayOf(29) + short(value shr 16) + short(value)

    /** `1 / [unitsPerEm]` as a decimal number: two digits or signs to a byte. */
    private fun scale(unitsPerEm: Int): ByteArray {
        val digits = java.math.BigDecimal.ONE
            .divide(java.math.BigDecimal(unitsPerEm), 12, java.math.RoundingMode.HALF_UP)
            .stripTrailingZeros().toPlainString().removePrefix("0")
        val halves = digits.map { if (it == '.') 0xA else it.digitToInt() } + if (digits.length % 2 == 0) listOf(0xF, 0xF) else listOf(0xF)
        return byteArrayOf(30) + halves.chunked(2).map { (high, low) -> (high shl 4 or low).toByte() }.toByteArray()
    }

    private fun index(items: List<ByteArray>): ByteArray {
        if (items.isEmpty()) return short(0)
        val out = ByteBuffer.allocate(3 + 4 * (items.size + 1) + items.sumOf { it.size })
        out.putShort(items.size.toShort()).put(4)
        var offset = 1
        out.putInt(offset)
        for (item in items) {
            offset += item.size
            out.putInt(offset)
        }
        items.forEach(out::put)
        return out.array()
    }
}

/** Reads the outlines of a `CFF2` table at the font's default design. Numbers are 16.16 fixed point. */
private class Cff2Outlines(private val table: ByteBuffer) {
    private class Items(val offsets: IntArray) {
        val size: Int get() = offsets.size - 1
    }

    private class Private(val subroutines: Items, val variation: Int)

    private val charStrings: Items
    private val globalSubroutines: Items
    private val privates: List<Private>
    private val privateOfGlyph: IntArray

    /** How many designs a blended number has beside the default one, for each set of variations. */
    private val regionCounts: IntArray

    val glyphCount: Int get() = charStrings.size

    init {
        require(byte(0) == 2) { "not a CFF2 table" }
        val topStart = byte(2)
        val topEnd = topStart + short(3)
        val top = dict(topStart, topEnd)
        globalSubroutines = items(topEnd)
        charStrings = items(top.getValue(17).last())
        regionCounts = top[24]?.last()?.let(::regionCounts) ?: IntArray(0)
        val fonts = items(top.getValue(1236).last())
        privates = List(fonts.size) { font ->
            val (size, start) = dict(fonts.offsets[font], fonts.offsets[font + 1])[18] ?: listOf(0, 0)
            val private = dict(start, start + size)
            Private(
                subroutines = private[19]?.last()?.let { items(start + it) } ?: Items(IntArray(1)),
                variation = private[22]?.last() ?: 0,
            )
        }
        privateOfGlyph = top[1237]?.last()?.let(::fontSelection) ?: IntArray(glyphCount)
    }

    private fun byte(at: Int): Int = table.get(at).toInt() and 0xFF

    private fun short(at: Int): Int = table.getShort(at).toInt() and 0xFFFF

    private fun items(at: Int): Items {
        val count = table.getInt(at)
        if (count == 0) return Items(IntArray(1))
        val width = byte(at + 4)
        val base = at + 5 + (count + 1) * width - 1
        return Items(
            IntArray(count + 1) { item ->
                var offset = 0
                for (i in 0 until width) offset = offset shl 8 or byte(at + 5 + item * width + i)
                base + offset
            },
        )
    }

    /** The whole numbers before each operator; one of two bytes has 1200 added to its second. */
    private fun dict(start: Int, end: Int): Map<Int, List<Int>> {
        val found = HashMap<Int, List<Int>>()
        var operands = ArrayList<Int>()
        var at = start
        while (at < end) {
            val b = byte(at++)
            when {
                b == 12 -> {
                    found[1200 + byte(at++)] = operands
                    operands = ArrayList()
                }
                b == 28 -> {
                    operands += table.getShort(at).toInt()
                    at += 2
                }
                b == 29 -> {
                    operands += table.getInt(at)
                    at += 4
                }
                b == 30 -> {
                    // A decimal number: none of those is needed here.
                    while (byte(at) and 0xF != 0xF && byte(at) shr 4 != 0xF) at++
                    at++
                    operands += 0
                }
                b >= 251 -> operands += -(b - 251) * 256 - byte(at++) - 108
                b >= 247 -> operands += (b - 247) * 256 + byte(at++) + 108
                b >= 32 -> operands += b - 139
                else -> {
                    found[b] = operands
                    operands = ArrayList()
                }
            }
        }
        return found
    }

    private fun regionCounts(at: Int): IntArray {
        val store = at + 2
        return IntArray(short(store + 6)) { short(store + table.getInt(store + 8 + 4 * it) + 4) }
    }

    private fun fontSelection(at: Int): IntArray {
        val fonts = IntArray(glyphCount)
        val format = byte(at)
        if (format == 0) return IntArray(glyphCount) { byte(at + 1 + it) }
        require(format == 3) { "font selection of format $format" }
        for (range in 0 until short(at + 1)) {
            val entry = at + 3 + 3 * range
            fonts.fill(byte(entry + 2), short(entry), short(entry + 3))
        }
        return fonts
    }

    /** The outline of [glyph] in the plainest commands: moves, lines and curves. */
    fun charString(glyph: Int): ByteArray {
        val private = privates[privateOfGlyph[glyph]]
        return Tracer(private).run {
            run(charStrings.offsets[glyph], charStrings.offsets[glyph + 1])
            out.write(END)
            out.toByteArray()
        }
    }

    private inner class Tracer(private val private: Private) {
        val out = ByteArrayOutputStream(256)
        private val stack = IntArray(MAX_OPERANDS)
        private var count = 0
        private var hints = 0
        private var regions = regionCounts.getOrElse(private.variation) { 0 }

        fun run(start: Int, end: Int) {
            var at = start
            while (at < end) {
                val b = byte(at++)
                when {
                    b == 28 -> {
                        stack[count++] = table.getShort(at).toInt() shl 16
                        at += 2
                    }
                    b == 255 -> {
                        stack[count++] = table.getInt(at)
                        at += 4
                    }
                    b >= 251 -> stack[count++] = (-(b - 251) * 256 - byte(at++) - 108) shl 16
                    b >= 247 -> stack[count++] = ((b - 247) * 256 + byte(at++) + 108) shl 16
                    b >= 32 -> stack[count++] = (b - 139) shl 16
                    b == 10 -> call(private.subroutines)
                    b == 29 -> call(globalSubroutines)
                    b == 15 -> regions = regionCounts[pop()]
                    b == 16 -> {
                        // The default numbers come first, then what each design adds to them.
                        val numbers = pop()
                        count -= numbers * regions
                    }
                    b == 19 || b == 20 -> {
                        hints += count / 2
                        count = 0
                        at += (hints + 7) / 8
                    }
                    else -> {
                        if (b == 12) flex(byte(at++)) else draw(b)
                        count = 0
                    }
                }
            }
        }

        private fun pop(): Int = stack[--count] shr 16

        private fun call(subroutines: Items) {
            val bias = if (subroutines.size < 1240) 107 else if (subroutines.size < 33_900) 1131 else 32_768
            val item = pop() + bias
            run(subroutines.offsets[item], subroutines.offsets[item + 1])
        }

        private fun draw(operator: Int) {
            when (operator) {
                1, 3, 18, 23 -> hints += count / 2
                4 -> move(0, stack[0])
                21 -> move(stack[0], stack[1])
                22 -> move(stack[0], 0)
                5 -> lines(0, count)
                6 -> for (i in 0 until count) if (i % 2 == 0) line(stack[i], 0) else line(0, stack[i])
                7 -> for (i in 0 until count) if (i % 2 == 0) line(0, stack[i]) else line(stack[i], 0)
                8 -> curves(0, count)
                24 -> {
                    curves(0, count - 2)
                    lines(count - 2, count)
                }
                25 -> {
                    lines(0, count - 6)
                    curves(count - 6, count)
                }
                26 -> {
                    var first = if (count % 4 == 1) stack[0] else 0
                    for (i in count % 4 until count step 4) {
                        curve(first, stack[i], stack[i + 1], stack[i + 2], 0, stack[i + 3])
                        first = 0
                    }
                }
                27 -> {
                    var first = if (count % 4 == 1) stack[0] else 0
                    for (i in count % 4 until count step 4) {
                        curve(stack[i], first, stack[i + 1], stack[i + 2], stack[i + 3], 0)
                        first = 0
                    }
                }
                30 -> turningCurves(startsLevel = false)
                31 -> turningCurves(startsLevel = true)
                else -> error("operator $operator")
            }
        }

        private fun lines(from: Int, to: Int) {
            for (i in from until to step 2) line(stack[i], stack[i + 1])
        }

        private fun curves(from: Int, to: Int) {
            for (i in from until to step 6) {
                curve(stack[i], stack[i + 1], stack[i + 2], stack[i + 3], stack[i + 4], stack[i + 5])
            }
        }

        /** Curves that start level and end upright, then the other way round, and so on. */
        private fun turningCurves(startsLevel: Boolean) {
            var level = startsLevel
            var i = 0
            while (i + 4 <= count) {
                val last = if (count - i == 5) stack[i + 4] else 0
                if (level) {
                    curve(stack[i], 0, stack[i + 1], stack[i + 2], last, stack[i + 3])
                } else {
                    curve(0, stack[i], stack[i + 1], stack[i + 2], stack[i + 3], last)
                }
                level = !level
                i += 4
            }
        }

        private fun flex(operator: Int) {
            val s = stack
            when (operator) {
                34 -> {
                    curve(s[0], 0, s[1], s[2], s[3], 0)
                    curve(s[4], 0, s[5], -s[2], s[6], 0)
                }
                35 -> curves(0, 12)
                36 -> {
                    curve(s[0], s[1], s[2], s[3], s[4], 0)
                    curve(s[5], 0, s[6], s[7], s[8], -(s[1] + s[3] + s[7]))
                }
                37 -> {
                    val x = s[0] + s[2] + s[4] + s[6] + s[8]
                    val y = s[1] + s[3] + s[5] + s[7] + s[9]
                    curves(0, 6)
                    if (kotlin.math.abs(x) > kotlin.math.abs(y)) {
                        curve(s[6], s[7], s[8], s[9], s[10], -y)
                    } else {
                        curve(s[6], s[7], s[8], s[9], -x, s[10])
                    }
                }
                else -> error("operator 12 $operator")
            }
        }

        private fun move(x: Int, y: Int) = write(21, x, y)

        private fun line(x: Int, y: Int) = write(5, x, y)

        private fun curve(x1: Int, y1: Int, x2: Int, y2: Int, x3: Int, y3: Int) = write(8, x1, y1, x2, y2, x3, y3)

        private fun write(operator: Int, vararg numbers: Int) {
            for (number in numbers) {
                val whole = number shr 16
                if (number and 0xFFFF != 0) {
                    out.write(255)
                    for (shift in intArrayOf(24, 16, 8, 0)) out.write(number shr shift)
                } else if (whole in -107..107) {
                    out.write(whole + 139)
                } else {
                    out.write(28)
                    out.write(whole shr 8)
                    out.write(whole)
                }
            }
            out.write(operator)
        }
    }

    private companion object {
        const val MAX_OPERANDS = 513
        const val END = 14
    }
}
