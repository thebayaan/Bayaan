// @ai-generated
package com.bayaan.nativeapp.media

import android.app.Application
import android.os.Looper
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import java.io.ByteArrayOutputStream
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** Imported recordings in formats that carry neither a length nor an index. */
@androidx.annotation.OptIn(UnstableApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class ListeningPlayerTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    /** 2000 frames of 1024 samples at 44.1 kHz: 46.4 seconds. */
    private fun adts(): ByteArray = ByteArrayOutputStream().apply {
        val size = 200
        val header = byteArrayOf(
            0xFF.toByte(),
            0xF1.toByte(),
            0x50,
            (0x40 or (size shr 11)).toByte(),
            (size shr 3 and 0xFF).toByte(),
            (size and 7 shl 5 or 0x1F).toByte(),
            0xFC.toByte(),
        )
        repeat(2_000) {
            write(header)
            write(ByteArray(size - header.size))
        }
    }.toByteArray()

    /** 2000 frames of 20 ms at 12.2 kbit/s: 40 seconds. */
    private fun amr(): ByteArray = ByteArrayOutputStream().apply {
        write("#!AMR\n".toByteArray())
        repeat(2_000) {
            write(0x3C)
            write(ByteArray(31))
        }
    }.toByteArray()

    private fun load(engine: ExoPlayerPrimaryEngine, player: ExoPlayer, file: File, startMs: Long, durationMs: Long?) {
        engine.loadAndPlay(
            AudioTrack(
                id = "upload-u1",
                source = AudioSourceKind.MAIN,
                title = "",
                subtitle = "",
                artist = "",
                url = file.absolutePath,
                localPath = file.absolutePath,
                durationMs = durationMs,
            ),
            startPositionMs = startMs,
            autoPlay = false,
        )
        val end = System.currentTimeMillis() + 10_000L
        while (player.playbackState == Player.STATE_BUFFERING && System.currentTimeMillis() < end) {
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(10L)
        }
    }

    @Test
    fun rawAacAndAmrRecordingsCanBeSeekedAndKeepTheirImportedLength() {
        for ((name, bytes, lengthMs) in listOf(
            Triple("lesson.aac", adts(), 46_439L),
            Triple("memo.amr", amr(), 40_000L),
        )) {
            val file = tempFolder.newFile(name).apply { writeBytes(bytes) }
            val player = createListeningPlayer(ApplicationProvider.getApplicationContext())
            try {
                val engine = ExoPlayerPrimaryEngine(player)
                load(engine, player, file, startMs = 30_000L, durationMs = null)
                assertTrue("$name cannot be seeked", player.isCurrentMediaItemSeekable)
                assertEquals(name, 30_000L, engine.currentPositionMs)
                assertEquals(name, lengthMs.toFloat(), engine.durationMs.toFloat(), 500f)
                engine.seekTo(12_000L)
                shadowOf(Looper.getMainLooper()).idle()
                assertEquals(name, 12_000L, engine.currentPositionMs)

                // The length the app shows since the import stays, whatever the player makes of it.
                load(engine, player, file, startMs = 0L, durationMs = 45_000L)
                assertEquals(name, 45_000L, engine.durationMs)
            } finally {
                player.release()
            }
        }
    }
}
