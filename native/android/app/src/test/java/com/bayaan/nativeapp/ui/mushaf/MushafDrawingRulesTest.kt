// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.sp
import org.junit.Assert.assertEquals
import org.junit.Test

/** The sizes both Mushaf canvases draw with, against the React Native reader. */
class MushafDrawingRulesTest {

    @Test
    fun textWeightStrokeGrowsWithTheType() {
        fun strokeDp(weight: MushafTextWeight, sizeDp: Float) =
            mushafStrokeWidthPx(weight, sizeDp * 3f, density = 3f) / 3f

        assertEquals(0f, strokeDp(MushafTextWeight.NORMAL, 39.8f), 0f)
        assertEquals(0.60f, strokeDp(MushafTextWeight.MEDIUM, 39.8f), 0.01f)
        assertEquals(1.11f, strokeDp(MushafTextWeight.BOLD, 39.8f), 0.01f)
        assertEquals(0.25f, strokeDp(MushafTextWeight.MEDIUM, 10f), 0.001f)
        assertEquals(0.45f, strokeDp(MushafTextWeight.BOLD, 10f), 0.001f)
    }

    @Test
    fun highlightBandsFillTheSlotLessTheirInset() {
        assertEquals(100f..140f, highlightBand(yTopPx = 100f, heightPx = 40f))
        assertEquals(4f..96f, highlightBand(yTopPx = 0f, heightPx = 100f, insetShare = 0.04f))
    }

    @Test
    fun aMushaf1440LineCoversTheSameBlockAsADigitalKhattLine() {
        val box = qcfContentBox(390f)
        // Rust's margins: 400 of 17000 at each side of the box.
        val rustLineWidth = box.widthDp * (1f - 800f / 17000f)
        val rustLineLeft = box.leftDp + (box.widthDp - rustLineWidth) / 2f

        assertEquals(390f - 2 * mushafLineMarginDp(390f), rustLineWidth, 0.01f)
        assertEquals(mushafLineMarginDp(390f), rustLineLeft, 0.01f)
        assertEquals(rustLineWidth, box.lineWidthDp, 0.01f)
    }

    @Test
    fun aTransliterationShowsItsMarksInsteadOfItsTags() {
        val text = transliterationText("a<b>l</b><u>dda</u>lleen <i>x<u>y</u></i>")
        assertEquals("alddalleen xy", text.text)
        assertEquals(
            listOf("l", "dda", "xy", "y"),
            text.spanStyles.sortedBy { it.start }.map { text.text.substring(it.start, it.end) },
        )
        assertEquals(TextDecoration.Underline, text.spanStyles.first { it.start == 2 }.item.textDecoration)
    }

    @Test
    fun footnotesAreMarkedInBracketsOnTheLine() {
        val raw = "In the name of Allah,<sup foot_note=226402>1</sup> the Merciful.<sup foot_note=\"226403\">2</sup>"
        val notes = mapOf("226402" to "a", "226403" to "b")
        val text = translationWithFootnotes(raw, "plain", notes, 20f)
        assertEquals("In the name of Allah,[1] the Merciful.[2]", text.text)
        assertEquals(
            listOf("226402" to "[1]", "226403" to "[2]"),
            text.getStringAnnotations("footnote", 0, text.length).map { it.item to text.text.substring(it.start, it.end) },
        )
        assertEquals(15.sp, text.spanStyles.first().item.fontSize)
        assertEquals("a text without marks shows none", "plain", translationWithFootnotes("plain", "plain", notes, 20f).text)
    }
}
