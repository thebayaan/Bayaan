// @ai-generated
package com.bayaan.nativeapp.media.car

import android.app.Application
import android.content.Context
import androidx.media3.common.util.UnstableApi
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiLocalTimeContext
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import kotlinx.coroutines.ExperimentalCoroutinesApi
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Set-up and sample rows of the car tests that run against the real Rust engine. */
@OptIn(ExperimentalCoroutinesApi::class)
@androidx.annotation.OptIn(UnstableApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
abstract class CarLiveJniTestBase {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    protected lateinit var context: Context

    // Friday 2026-12-11 14:00 UTC -> weekday = 6 (Friday) triggers Friday Al-Kahf situational card!
    protected val fridayAfternoon = FfiLocalTimeContext(
        nowUnixMs = 1_796_997_600_000L,
        localYmd = "2026-12-11",
        localHour = 14u,
        localWeekday = 6u,
        tzOffsetMinutes = 0,
    )

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        CarBrand.init(context)
        CarArtworkProvider.resetForTest()
        CarArtworkProvider.configureAuthority(context.packageName)
        CarSnapshotStore.clearDiskCacheForTest()
        CarSnapshotStore.active = null
    }

    @After
    fun tearDown() {
        CarArtworkProvider.resetForTest()
        CarSnapshotStore.clearDiskCacheForTest()
        CarSnapshotStore.active = null
    }

    protected fun upload(id: String, createdAtMs: Long) = FfiUserUpload(
        id = id,
        localPath = "/tmp/$id.mp3",
        originalFilename = "$id.mp3",
        title = null,
        reciterId = null,
        customReciterId = null,
        surahNumber = 36u,
        startVerse = null,
        endVerse = null,
        durationMs = 95_000uL,
        uploadType = null,
        category = null,
        rewayah = null,
        style = null,
        recordingType = null,
        isPersonal = true,
        createdAtMs = createdAtMs,
        updatedAtMs = createdAtMs,
    )

    protected fun heard(reciterId: String, rewayatId: String, surah: UShort, atMs: Long) = FfiListeningHistoryEntry(
        id = "heard-$reciterId-$rewayatId-$surah",
        reciterId = reciterId,
        rewayatId = rewayatId,
        surahNumber = surah,
        positionMs = 45_000uL,
        durationMs = 180_000uL,
        isUserUpload = false,
        userRecitationId = null,
        titleOverride = null,
        artistOverride = null,
        playCount = 1u,
        updatedAtMs = atMs,
    )

    protected fun download(reciterId: String, rewayatId: String, surah: UShort, atMs: Long) = FfiDownloadedSurah(
        reciterId = reciterId,
        rewayatId = rewayatId,
        surahNumber = surah,
        localPath = "/tmp/$surah.mp3",
        fileSizeBytes = 100_000uL,
        downloadedAtMs = atMs,
    )

    protected val dhikr = AudioTrack(
        id = "dhikr-1",
        source = AudioSourceKind.ADHKAR,
        title = "Morning adhkar",
        subtitle = "",
        artist = "",
        url = "file:///dhikr.mp3",
    )
}
