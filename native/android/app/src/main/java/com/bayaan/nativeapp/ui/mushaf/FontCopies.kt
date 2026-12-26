package com.bayaan.nativeapp.ui.mushaf

import android.content.Context
import android.content.res.AssetManager
import android.graphics.Typeface
import android.os.Build
import android.util.Log
import androidx.compose.ui.text.font.Font
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import java.io.File
import java.io.RandomAccessFile

/**
 * Opens the app's fonts on every Android. Before Android 12 a variable `CFF2` font is opened through a static
 * copy in the cache, since Android 7 cannot read it and answers with a font of its own.
 */
internal object FontCopies {
    private const val TAG = "FontCopies"

    /** The first four letters of a table of the font. */
    private const val CFF2 = 0x43464632
    private val lock = Any()

    fun fromFile(context: Context, file: File): Typeface? = readable(context, file)?.let(::open)

    /** [file], or a copy of it that this Android can read. */
    fun readable(context: Context, file: File): File? {
        if (!file.isFile || file.length() == 0L) return null
        if (!needsStaticCopy(file)) return file
        // Without room for the copy: Android 9 and newer read the font itself.
        return copy(context, "static-${file.name}", file, StaticFont::of)
            ?: file.takeIf { Build.VERSION.SDK_INT >= Build.VERSION_CODES.P }
    }

    /** Makes the copies ahead of the first page, off the main thread. */
    fun prepare(context: Context, fontsDir: File) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) return
        for (font in fontsDir.listFiles().orEmpty()) {
            if (font.name.startsWith("DigitalKhatt")) {
                readable(context, font)
                GlyphFont.load(context, font)
            }
        }
    }

    /** The app's fonts in [fontsDir] by their language or mushaf. */
    fun provider(context: Context, fontsDir: File): LocaleFontProvider = LocaleFontProvider(
        fontsDir = fontsDir,
        assetManager = context.assets,
        fontFactory = { file, weight ->
            runCatching { readable(context, file)?.let { Font(file = it, weight = weight) } }.getOrNull()
        },
        typefaceFactory = { fromFile(context, it) },
    )

    fun fromAsset(context: Context, path: String): Typeface? {
        val assets = context.assets
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S && path.endsWith(".otf")) {
            return assetFile(context, assets, path)?.let { fromFile(context, it) }
        }
        return runCatching { Typeface.createFromAsset(assets, path) }.getOrNull()
    }

    /** An asset as a file of its own, which the copies are made from. */
    fun assetFile(context: Context, assets: AssetManager, path: String): File? = runCatching {
        assets.open(path).use { input ->
            val file = File(folder(context), "asset-${input.available()}-${path.substringAfterLast('/')}")
            if (!isWhole(file)) write(file, input.readBytes())
            file
        }
    }.getOrNull()

    private fun open(file: File): Typeface? =
        runCatching { Typeface.createFromFile(file) }.getOrNull()?.takeIf { it != Typeface.DEFAULT }

    private fun needsStaticCopy(file: File): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S && CFF2 in tableEnds(file).keys

    /** [source] after [change], made once and kept; null when it cannot be made. */
    fun copy(context: Context, name: String, source: File, change: (ByteArray) -> ByteArray?): File? = runCatching {
        synchronized(lock) {
            val file = File(folder(context), "${source.length()}-$name")
            if (!isWhole(file)) write(file, change(source.readBytes()) ?: return null)
            file
        }
    }.onFailure { Log.w(TAG, "No copy $name", it) }.getOrNull()

    private fun folder(context: Context): File = File(context.cacheDir, "font-copies-2").apply { mkdirs() }

    private fun write(file: File, bytes: ByteArray) {
        val partial = File.createTempFile("font", ".tmp", file.parentFile)
        try {
            partial.writeBytes(bytes)
            if (!partial.renameTo(file)) partial.copyTo(file, overwrite = true)
        } finally {
            partial.delete()
        }
    }

    /** Whether nothing is cut off the end of the font. */
    private fun isWhole(file: File): Boolean {
        val end = tableEnds(file).values.maxOrNull() ?: return false
        return end <= file.length()
    }

    /** Where each table of the font ends, by its tag; empty when it is no font. */
    private fun tableEnds(file: File): Map<Int, Long> = runCatching {
        RandomAccessFile(file, "r").use { font ->
            font.seek(4)
            val count = font.readUnsignedShort()
            font.seek(12)
            (0 until count).associate {
                val tag = font.readInt()
                font.readInt()
                tag to font.readInt().toLong() + font.readInt()
            }
        }
    }.getOrDefault(emptyMap())
}
