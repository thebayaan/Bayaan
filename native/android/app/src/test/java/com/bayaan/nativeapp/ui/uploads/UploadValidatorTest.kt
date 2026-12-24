package com.bayaan.nativeapp.ui.uploads

import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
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
        // @ai-start
        // No upper bound: the React Native app imports large files too and only logs a warning.
        assertEquals(UploadValidation.Valid, UploadValidator.validate("T", "a.mp3", 900L * 1024L * 1024L))
        // @ai-end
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

    // @ai-start
    @Test
    fun acceptsLessCommonAudioExtensions() {
        for (ext in listOf("amr", "3gp", "3ga", "m4b", "oga", "mka", "weba", "aif")) {
            assertEquals(ext, UploadValidation.Valid, UploadValidator.validate("T", "a.$ext", 10L))
        }
    }

    @Test
    fun audioMimeTypeSuppliesTheMissingExtension() {
        assertEquals("001. Al-Fatiha.mp3", uploadNameWithAudioExtension("001. Al-Fatiha", "audio/mpeg", "mp3"))
        assertEquals("001. Al-Fatiha.mp3", uploadNameWithAudioExtension("001. Al-Fatiha", "audio/mpeg", null))
        assertEquals("clip.m4a", uploadNameWithAudioExtension("clip", "AUDIO/mp4", "m4a"))
        assertEquals("a.xyz.mp3", uploadNameWithAudioExtension("a.xyz", "audio/x-unknown", "xyz"))
        assertEquals("a.ogx.mp3", uploadNameWithAudioExtension("a.ogx", "application/ogg", "ogx"))
        assertEquals("a.FLAC", uploadNameWithAudioExtension("a.FLAC", "audio/mpeg", "mp3"))
        assertEquals("x.txt", uploadNameWithAudioExtension("x.txt", "text/plain", "txt"))
        assertEquals("x.txt", uploadNameWithAudioExtension("x.txt", null, null))
    }

    @Test
    fun capsTitleWithoutSplittingASurrogatePair() {
        val emoji = "\uD83D\uDE00"
        assertEquals("a".repeat(100), capUploadTitle("a".repeat(150)))
        assertEquals("a".repeat(99), capUploadTitle("a".repeat(99) + emoji))
        assertEquals("a".repeat(98) + emoji, capUploadTitle("a".repeat(98) + emoji))
        assertEquals("a".repeat(98) + emoji, capUploadTitle("a".repeat(98) + emoji + "b"))
        assertEquals("", capUploadTitle(""))
    }

    @Test
    fun organizeDraftCapsALongFilenameUsedAsTitle() {
        val upload = UserUpload(
            id = "u",
            localPath = "u.mp3",
            originalFilename = "n".repeat(150) + ".mp3",
            uploadType = UploadType.OTHER,
            createdAtMs = 1L,
            updatedAtMs = 1L,
        )
        assertEquals("n".repeat(100), UploadOrganizeDraft.fromUpload(upload).title)
    }

    @Test
    fun matchesCanonicalAndLegacyUploadTrackIds() {
        assertTrue(UserUpload.isTrackFor("upload-a", "a"))
        assertTrue(UserUpload.isTrackFor("upload:a", "a"))
        assertFalse(UserUpload.isTrackFor("upload-ab", "a"))
        assertFalse(UserUpload.isTrackFor("a", "a"))
        assertFalse(UserUpload.isTrackFor(null, "a"))
    }

    @Test
    fun queueIndicesAreValidInOrderAndRemoveTheCurrentTrackLast() {
        fun queueOf(vararg ids: String) = ids.map {
            AudioTrack(id = it, source = AudioSourceKind.MAIN, title = it, subtitle = "", artist = "", url = "")
        }
        fun remaining(queue: List<AudioTrack>, indices: List<Int>): List<String> =
            queue.map { it.id }.toMutableList().apply { indices.forEach { removeAt(it) } }

        // Current (index 2) in the middle, with a duplicate and a legacy id around it.
        val queue = queueOf("upload-a", "x", "upload-a", "y", "upload:a", "upload-b")
        val indices = queueIndicesToRemove(queue, currentIndex = 2, uploadIds = setOf("a"))
        assertEquals(listOf(4, 0, 1), indices)
        assertEquals(listOf("x", "y", "upload-b"), remaining(queue, indices))

        // The current track stays.
        assertEquals(listOf(5), queueIndicesToRemove(queue, currentIndex = 2, uploadIds = setOf("b")))
        // Everything goes.
        val all = queueOf("upload-a", "upload-b", "upload:c")
        val allIndices = queueIndicesToRemove(all, currentIndex = 1, uploadIds = setOf("a", "b", "c"))
        assertEquals(listOf(2, 0, 0), allIndices)
        assertTrue(remaining(all, allIndices).isEmpty())
        // Nothing matches.
        assertTrue(queueIndicesToRemove(all, currentIndex = 0, uploadIds = setOf("z")).isEmpty())
        assertTrue(queueIndicesToRemove(emptyList(), currentIndex = 0, uploadIds = setOf("a")).isEmpty())
    }
    // @ai-end
}
