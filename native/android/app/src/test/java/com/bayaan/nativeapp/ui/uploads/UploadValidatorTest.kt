package com.bayaan.nativeapp.ui.uploads

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class UploadValidatorTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Test
    fun acceptsAllowedExtensions() {
        for (ext in listOf("mp3", "m4a", "wav", "aac", "ogg", "flac", "opus", "MP3")) {
            assertEquals(UploadValidation.Valid, UploadValidator.validate("T", "a.$ext", 10L))
        }
    }

    @Test
    fun rejectsBadExtension() {
        assertTrue(UploadValidator.validate("T", "a.txt", 10L) is UploadValidation.Invalid)
        assertTrue(UploadValidator.validate("T", "noext", 10L) is UploadValidation.Invalid)
    }

    @Test
    fun sizeBounds() {
        assertTrue(UploadValidator.validate("T", "a.mp3", 0L) is UploadValidation.Invalid)
        assertEquals(UploadValidation.Valid, UploadValidator.validate("T", "a.mp3", UploadValidator.MAX_SIZE_BYTES))
        assertTrue(UploadValidator.validate("T", "a.mp3", UploadValidator.MAX_SIZE_BYTES + 1) is UploadValidation.Invalid)
    }

    @Test
    fun blankTitleRejected() {
        assertTrue(UploadValidator.validate("  ", "a.mp3", 10L) is UploadValidation.Invalid)
    }

    @Test
    fun resolvesRelativeAndLegacyPathsIntoUserRecitationsDir() {
        val filesDir = tempFolder.newFolder("files")
        val uploadsDir = userRecitationsDir(filesDir).apply { mkdirs() }
        val file = File(uploadsDir, "abc-123.mp3").apply { writeBytes(byteArrayOf(1, 2, 3)) }

        assertEquals(file, resolveUploadAudioFile(filesDir, "abc-123.mp3"))
        assertEquals(file, resolveUploadAudioFile(filesDir, "user-recitations/abc-123.mp3"))
        assertEquals(file, resolveUploadAudioFile(filesDir, "/old-device/user-recitations/abc-123.mp3"))
    }
}
