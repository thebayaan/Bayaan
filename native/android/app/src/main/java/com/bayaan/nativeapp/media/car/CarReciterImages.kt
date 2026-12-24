package com.bayaan.nativeapp.media.car

import android.content.res.AssetManager
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.ui.home.HomeImageAssets
import java.io.File

/**
 * Finds the reciter portraits staged in the APK (`assets/reciter-images/`) or extracted to
 * `<filesDir>/bayaan_data/reciter-images/`, by the same name key as the phone UI.
 */
internal class CarReciterImages(
    private val assets: AssetManager,
    filesDir: File,
) {
    private sealed interface Source {
        data class Asset(val path: String) : Source
        data class Extracted(val file: File) : Source
    }

    private class ExtractedIndex(val modifiedAtMs: Long, val sources: Map<String, Source>)

    private val extractedDir = File(filesDir, "${UniFfiBayaanNativeEngine.BAYAAN_DATA_DIR}/$DIR_NAME")

    private val bundled: Map<String, Source> by lazy {
        runCatching { assets.list(DIR_NAME) }.getOrNull().orEmpty()
            .associate { name -> slugFor(name.substringBeforeLast('.')) to Source.Asset("$DIR_NAME/$name") }
    }

    @Volatile
    private var extracted: ExtractedIndex? = null

    /** The slug of the portrait of the reciter called [name], or `null` when there is none. */
    fun slugForReciter(name: String): String? = slugFor(name).takeIf { sourceFor(it) != null }

    /** Changes when an extracted portrait is replaced; bundled ones change only with the app. */
    fun versionOf(slug: String): Long = (sourceFor(slug) as? Source.Extracted)?.file?.lastModified() ?: 0L

    fun readBytes(slug: String): ByteArray? = runCatching {
        when (val source = sourceFor(slug)) {
            is Source.Asset -> assets.open(source.path).use { it.readBytes() }
            is Source.Extracted -> source.file.readBytes()
            null -> null
        }
    }.getOrNull()

    private fun slugFor(name: String): String = HomeImageAssets.normalizeReciterImageKey(name)

    private fun sourceFor(slug: String): Source? = extractedSources()[slug] ?: bundled[slug]

    private fun extractedSources(): Map<String, Source> {
        val modifiedAtMs = extractedDir.lastModified()
        extracted?.takeIf { it.modifiedAtMs == modifiedAtMs }?.let { return it.sources }
        val sources = extractedDir.listFiles().orEmpty()
            .filter { it.isFile && it.length() > 0L }
            .associate { slugFor(it.nameWithoutExtension) to Source.Extracted(it) }
        extracted = ExtractedIndex(modifiedAtMs, sources)
        return sources
    }

    private companion object {
        const val DIR_NAME: String = "reciter-images"
    }
}
