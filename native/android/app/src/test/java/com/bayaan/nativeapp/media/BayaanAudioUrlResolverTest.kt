// @ai-generated
package com.bayaan.nativeapp.media

import android.app.Application
import android.net.Uri
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class BayaanAudioUrlResolverTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private val track = AudioTrack(
        id = "r:second:2",
        source = AudioSourceKind.MAIN,
        title = "Al-Baqarah",
        subtitle = "",
        artist = "",
        url = "https://cdn.example.com/r/002.mp3?v=2",
        surah = 2,
        reciterId = "r",
        rewayahId = "second",
    )

    private fun file(name: String): File =
        File(tempFolder.root, name).apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(16))
        }

    @Test
    fun aDownloadIsPlayedOnlyWhenTheTrackNamesIt() {
        val resolver = BayaanAudioUrlResolver(documentsDir = tempFolder.root)
        val withoutRewayah = file("002_r.mp3")
        file("002_r_second.mp3")
        assertEquals(track.url, resolver.resolveTrackUri(track))
        assertEquals(
            Uri.fromFile(withoutRewayah).toString(),
            resolver.resolveTrackUri(track.copy(localPath = withoutRewayah.absolutePath)),
        )
        assertEquals(track.url, resolver.resolveTrackUri(track.copy(localPath = "/gone/002_r.mp3")))
    }

    @Test
    fun anUploadIsFoundByItsFileName() {
        val upload = file("user-recitations/u1.m4a")
        assertEquals(
            Uri.fromFile(upload).toString(),
            BayaanAudioUrlResolver(documentsDir = tempFolder.root)
                .resolveTrackUri(track.copy(id = "upload-u1", url = "u1.m4a", localPath = "u1.m4a")),
        )
    }
}
