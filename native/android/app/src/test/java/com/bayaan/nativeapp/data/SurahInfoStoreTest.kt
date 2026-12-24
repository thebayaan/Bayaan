// @ai-generated
package com.bayaan.nativeapp.data

import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.data.bootstrap.AssetSource
import java.io.File
import java.io.IOException
import java.io.InputStream
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SurahInfoStoreTest {

    private class FakeAssetSource(var openAsset: (String) -> InputStream) : AssetSource {
        var openCount = 0

        override fun list(path: String): List<String> = emptyList()

        override fun open(path: String): InputStream {
            openCount += 1
            return openAsset(path)
        }

        override fun exists(path: String): Boolean = true
    }

    private val sample =
        """{"1":{"surah_number":1,"surah_name":"Al-Fatihah","text":"<h2>Name</h2>","short_text":""}}"""

    @Test
    fun everySurahHasAnArticleInTheBundledFile() = runTest {
        val assetsDir = StagedRustTestHarness.resolveStagedAssetsDir()
        val source = FakeAssetSource { path -> File(assetsDir, path).inputStream() }
        val store = SurahInfoStore(source, StandardTestDispatcher(testScheduler))

        (1..114).forEach { id ->
            assertFalse("Surah $id has no article", store.html(id).isNullOrBlank())
        }
        assertTrue(store.html(1).orEmpty().contains("Al-Fatihah"))
        assertNull(store.html(0))
        assertNull(store.html(115))
    }

    @Test
    fun concurrentRequestsParseTheFileOnce() = runTest {
        val source = FakeAssetSource { sample.byteInputStream() }
        val store = SurahInfoStore(source, StandardTestDispatcher(testScheduler))

        val results = List(5) { async { store.html(1) } }.awaitAll()

        assertEquals(List(5) { "<h2>Name</h2>" }, results)
        assertEquals(1, source.openCount)
    }

    @Test
    fun failedReadGivesNullAndIsTriedAgain() = runTest {
        val source = FakeAssetSource { throw IOException("missing") }
        val store = SurahInfoStore(source, StandardTestDispatcher(testScheduler))

        assertNull(store.html(1))
        source.openAsset = { "not json".byteInputStream() }
        assertNull(store.html(1))
        source.openAsset = { sample.byteInputStream() }
        assertEquals("<h2>Name</h2>", store.html(1))
    }
}
