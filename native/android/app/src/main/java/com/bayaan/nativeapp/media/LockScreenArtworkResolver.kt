package com.bayaan.nativeapp.media

import com.bayaan.nativeapp.ui.home.HomeImageAssets
import java.io.File

/**
 * Finds pictures that ship with the app for playback without a loadable artwork address: the
 * reciter's photo, or the adhkar list's illustration (`LockScreenService.ts`, `adhkarArtwork.ts`).
 * Reads the disk, so call it off the main thread.
 */
class LockScreenArtworkResolver(
    private val assetsRootDir: File,
    /** The picture of an adhkar list without an illustration. */
    private val appIcon: () -> File? = { null },
) {
    @Volatile
    private var reciterPhotos: Map<String, File> = emptyMap()

    /** [englishName] is the catalogue's name: the photos are filed under it. */
    fun reciter(englishName: String): String? {
        val key = HomeImageAssets.normalizeReciterImageKey(englishName)
        if (key.isEmpty()) return null
        val photo = reciterPhotos[key]?.takeIf { it.isFile } ?: run {
            // The files may have been unpacked since the last look.
            reciterPhotos = File(assetsRootDir, "reciter-images").listFiles().orEmpty()
                .filter { it.isFile && it.length() > 0L }
                .associateBy { HomeImageAssets.normalizeReciterImageKey(it.nameWithoutExtension) }
            reciterPhotos[key]
        }
        return photo?.let(::fileUrl)
    }

    /** Always the dark illustration: it reads on the lock screen whatever the app's theme. */
    fun adhkar(listId: String): String? {
        val illustration = File(File(assetsRootDir, "adhkar-images"), "$listId-dark.png")
        val picture = illustration.takeIf { it.isFile && it.length() > 0L } ?: appIcon()
        return picture?.let(::fileUrl)
    }

    private fun fileUrl(file: File): String = "file://${file.toURI().rawPath}"
}
