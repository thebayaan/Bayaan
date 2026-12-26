package com.bayaan.nativeapp.ui.navigation

import com.bayaan.core.ffi.FfiDeepLinkThemeHint
import com.bayaan.core.ffi.FfiWidgetCommand
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey

sealed interface DeepLinkTarget {
    /** Opens the Mushaf at [page], or at the last-read page from Rust `UserDb` when [page] is `null`. */
    data class MushafPage(
        val page: Int? = null,
        val rewayah: RewayahId? = null,
        val themeHint: FfiDeepLinkThemeHint? = null,
        /** The surah the link names: shown as the one being read, also when [page] starts with another. */
        val surah: Int? = null,
    ) : DeepLinkTarget

    data class QuranVerse(
        val verseKey: VerseKey,
        val rewayah: RewayahId? = null,
        val wordPosition: Int? = null,
        val themeHint: FfiDeepLinkThemeHint? = null,
    ) : DeepLinkTarget

    data class Reciter(
        val reciterId: String,
        val surah: Int? = null,
        val rewayah: String? = null,
        val startSeconds: Int? = null,
    ) : DeepLinkTarget

    data class Adhkar(
        val categoryId: String? = null,
        val dhikrId: String? = null,
        val openSaved: Boolean = false,
        val focusInList: Boolean = false,
    ) : DeepLinkTarget

    data object AdhkarPlaying : DeepLinkTarget

    data class CollectionSection(val section: String) : DeepLinkTarget

    data class Uploads(val organizeUploadId: String? = null) : DeepLinkTarget

    data class WidgetCommand(val command: FfiWidgetCommand) : DeepLinkTarget

    data class Tab(val route: String) : DeepLinkTarget

    data object OpenPlayer : DeepLinkTarget
}
