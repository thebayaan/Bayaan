// @ai-generated
package com.bayaan.nativeapp.ui.home

import android.app.Application
import android.content.ComponentCallbacks2
import android.content.Context
import android.graphics.Bitmap
import androidx.test.core.app.ApplicationProvider
import java.io.File
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class HomeImageAssetsTest {
    private val context: Context = ApplicationProvider.getApplicationContext()

    @After
    fun clear() = HomeImageAssets.clearCache()

    @Test
    fun sampleSizeKeepsTheShorterSideAtTheTarget() {
        assertEquals(2, HomeImageAssets.sampleSizeFor(1944, 2592))
        assertEquals(2, HomeImageAssets.sampleSizeFor(1600, 1600))
        assertEquals(1, HomeImageAssets.sampleSizeFor(400, 400))
        assertEquals(8, HomeImageAssets.sampleSizeFor(4096, 4096))
        assertEquals(1, HomeImageAssets.sampleSizeFor(-1, -1))
    }

    @Test
    fun largePhotosAreSampledAndCachedUntilMemoryIsNeeded() {
        val file = File(context.filesDir, "bayaan_data/reciter-images/Large-Photo.png")
        file.parentFile!!.mkdirs()
        file.outputStream().use {
            Bitmap.createBitmap(1200, 1500, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, it)
        }
        HomeImageAssets.clearCache()

        val bitmap = HomeImageAssets.loadReciterLocalBitmap(context, "Large Photo")!!
        assertEquals(600 to 750, bitmap.width to bitmap.height)
        assertSame(bitmap, HomeImageAssets.loadReciterLocalBitmap(context, "Large Photo"))
        assertSame(bitmap, HomeImageAssets.cachedReciterLocalBitmap("Large Photo"))

        HomeImageAssets.memoryCallbacks.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN)
        assertNull(HomeImageAssets.cachedReciterLocalBitmap("Large Photo"))
        assertNotNull(HomeImageAssets.loadReciterLocalBitmap(context, "Large Photo"))
    }
}
