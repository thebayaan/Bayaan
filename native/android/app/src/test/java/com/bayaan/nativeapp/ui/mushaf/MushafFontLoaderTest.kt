// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import android.app.Application
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiQcfTypefaceInsertResult
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.QcfFontVariant
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertSame
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class MushafFontLoaderTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Test
    fun aPageFontUsedAgainIsNotTheNextOneDropped() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val context = ApplicationProvider.getApplicationContext<Application>()
            val recorded = mutableListOf<Int>()
            val repository = object : BayaanRepository by session.repository {
                override fun qcfRecordTypefaceLoaded(
                    pageNumber: Int,
                    variant: String,
                    byteSize: Long,
                ): FfiQcfTypefaceInsertResult {
                    recorded += pageNumber
                    return session.repository.qcfRecordTypefaceLoaded(pageNumber, variant, byteSize)
                }
            }
            // Any real font will do in place of the downloaded page fonts.
            val font = File(session.assetsDir, "fonts/Manrope-Regular.ttf")
            for (page in 1..25) {
                val target = File(repository.qcfFontPathForPage(context.filesDir.absolutePath, page))
                target.parentFile?.mkdirs()
                font.copyTo(target, overwrite = true)
            }
            fun load(page: Int): QcfTypefaceHandle = runBlocking {
                val result = MushafFontLoader.loadQcfPageTypefaces(
                    context = context,
                    repository = repository,
                    pageNumber = page,
                    primaryVariant = QcfFontVariant.V4,
                    needMonoOverlay = false,
                )
                (result as QcfFontLoadResult.Ready).primary
            }

            MushafFontLoader.clearCache()
            try {
                val handles = (1..24).associateWith(::load)
                assertSame(handles[1], load(1))
                assertEquals((1..24).toList() + 1, recorded)

                load(25)

                assertSame("page 1 was just used", handles[1], load(1))
                assertNotSame("page 2 is now the oldest", handles[2], load(2))
            } finally {
                MushafFontLoader.clearCache()
            }
        }
    }
}
