package com.bayaan.nativeapp.ui.mushaf

import java.nio.ByteBuffer

/** Takes the tables of an OpenType font out and puts them together again. */
internal object OpenTypeFile {
    private const val TRUE_TYPE = 0x00010000
    private const val OPEN_TYPE = 0x4F54544F

    /** Each table by its tag, from position 0; null when [font] is no single OpenType font. */
    fun tables(font: ByteArray): Map<String, ByteBuffer>? {
        val all = ByteBuffer.wrap(font)
        if (font.size < 12 || all.getInt(0) !in listOf(TRUE_TYPE, OPEN_TYPE)) return null
        return (0 until all.getShort(4)).associate { index ->
            val entry = 12 + 16 * index
            val tag = String(font, entry, 4, Charsets.ISO_8859_1)
            tag to ByteBuffer.wrap(font, all.getInt(entry + 8), all.getInt(entry + 12)).slice()
        }
    }

    fun glyphCount(tables: Map<String, ByteBuffer>): Int = tables.getValue("maxp").getShort(4).toInt() and 0xFFFF

    fun unitsPerEm(tables: Map<String, ByteBuffer>): Int = tables.getValue("head").getShort(18).toInt() and 0xFFFF

    fun build(tables: Map<String, ByteBuffer>): ByteArray {
        val sorted = tables.toSortedMap()
        val dataStart = 12 + 16 * sorted.size
        val out = ByteBuffer.allocate(dataStart + sorted.values.sumOf { padded(it.remaining()) })
        val power = Integer.highestOneBit(sorted.size)
        out.putInt(if ("glyf" in sorted) TRUE_TYPE else OPEN_TYPE).putShort(sorted.size.toShort())
        out.putShort((power * 16).toShort()).putShort(Integer.numberOfTrailingZeros(power).toShort())
        out.putShort(((sorted.size - power) * 16).toShort())
        val bytes = out.array()
        var offset = dataStart
        for ((tag, table) in sorted) {
            val length = table.remaining()
            table.duplicate().get(bytes, offset, length)
            out.put(tag.toByteArray(Charsets.ISO_8859_1)).putInt(checksum(out, offset, length)).putInt(offset).putInt(length)
            offset += padded(length)
        }
        return bytes
    }

    private fun padded(length: Int): Int = (length + 3) and 3.inv()

    /** The bytes behind a table are zero up to the next whole number. */
    private fun checksum(all: ByteBuffer, offset: Int, length: Int): Int {
        var sum = 0
        for (at in offset until offset + length step 4) sum += all.getInt(at)
        return sum
    }
}
