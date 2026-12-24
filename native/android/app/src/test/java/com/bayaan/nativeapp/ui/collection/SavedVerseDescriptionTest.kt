// @ai-generated
package com.bayaan.nativeapp.ui.collection

import androidx.compose.ui.graphics.Color
import com.bayaan.core.ffi.FfiAllahNameSpan
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SavedVerseDescriptionTest {

    @Test
    fun anchorsAreParsedStrictly() {
        assertEquals(SavedAnchor(2, 255, null), parseSavedAnchor("2:255"))
        assertEquals(SavedAnchor(1, 7, 5), parseSavedAnchor("1:7:5"))
        listOf("2", "2:", "2:0", "2:1:0", "2:1:2:3", "2:1 ").forEach { assertNull(it, parseSavedAnchor(it)) }
    }

    @Test
    fun noteKeysComeFromTheColumnThenTheTagThenTheVerse() {
        val tag = listOf("sabr", "verse_keys:2:255, 2:256,1:7:5")
        assertEquals(listOf("3:1"), savedNoteKeys(listOf("3:1"), tag, "2:255"))
        assertEquals(listOf("2:255", "2:256", "1:7:5"), savedNoteKeys(emptyList(), tag, "2:255"))
        assertEquals(listOf("2:256"), savedNoteKeys(emptyList(), listOf("verse_keys:x,,2:256,2:0"), "2:255"))
        assertEquals(listOf("2:255"), savedNoteKeys(emptyList(), listOf("verse_keys:", "verse_keys"), "2:255"))
        assertEquals(listOf("2:255"), savedNoteKeys(emptyList(), emptyList(), "2:255"))
    }

    @Test
    fun previewFontFollowsTheMushafWhereItCanDrawTheRewayah() {
        assertEquals(MushafScript.INDO_PAK, collectionPreviewScript(MushafScript.INDO_PAK, RewayahId.HAFS))
        assertEquals(MushafScript.MADANI_1421, collectionPreviewScript(MushafScript.INDO_PAK, RewayahId.WARSH))
        assertEquals(MushafScript.MADANI_1405, collectionPreviewScript(MushafScript.MADANI_1405, RewayahId.WARSH))
        assertEquals(MushafScript.MADANI_1421, collectionPreviewScript(MushafScript.QCF_V2, RewayahId.HAFS))
    }

    @Test
    fun allahNamesAreTintedByCharacterOffsets() {
        val spans = listOf(
            FfiAllahNameSpan(startByte = 6u, endByte = 14u, startChar = 3u, endChar = 7u),
            FfiAllahNameSpan(startByte = 0u, endByte = 0u, startChar = 90u, endChar = 95u),
        )
        val tinted = tintAllahNames("بسم الله", spans, Color.Red)
        assertEquals("بسم الله", tinted.text)
        assertEquals(listOf(3 to 7), tinted.spanStyles.map { it.start to it.end })
        assertEquals(Color.Red, tinted.spanStyles.single().item.color)
    }
}
