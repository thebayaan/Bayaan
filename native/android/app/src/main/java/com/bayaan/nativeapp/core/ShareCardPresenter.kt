package com.bayaan.nativeapp.core

import android.content.Context
import android.content.Intent
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import com.bayaan.nativeapp.core.model.RewayahId

/**
 * Immutable verse payload passed across the [ShareCardPresenter] seam.
 *
 * Decouples A2 (`VerseActionsSheet`) from A7 (`ShareCardRenderer` / Share Studio):
 * A2 invokes [ShareCardPresenter], which defaults to Android's native `ACTION_SEND`
 * text share sheet ([SystemTextShareCardPresenter]) and is transparently upgraded to
 * the full 1080px Canvas Share Card Studio in A7 with zero circular dependency.
 */
@Immutable
data class ShareCardPresentationRequest(
    val surahNumber: Int,
    val surahName: String,
    val ayahStart: Int,
    val ayahEnd: Int = ayahStart,
    val arabicText: String,
    val translationText: String? = null,
    val rewayah: RewayahId = RewayahId.HAFS,
    val readingThemeId: String = "default",
) {
    val effectiveAyahEnd: Int get() = maxOf(ayahStart, ayahEnd)

    val citation: String
        get() = if (ayahStart == effectiveAyahEnd) {
            "$surahName ($surahNumber:$ayahStart)"
        } else {
            "$surahName ($surahNumber:$ayahStart-$effectiveAyahEnd)"
        }
}

/** Decoupling seam between A2 Verse Actions and A7 Share Card Studio. */
interface ShareCardPresenter {
    /** Formats a clean plain-text share payload (used by system share sheets or text-only fallback). */
    fun formattedShareText(request: ShareCardPresentationRequest): String

    /** Presents the share UI for [request] (system text share sheet in A2, upgraded to Share Studio in A7). */
    fun presentShare(request: ShareCardPresentationRequest)
}

/**
 * Default [ShareCardPresenter] used before A7 plugs in the full image Share Card Studio.
 * Delegates to Android `Intent.ACTION_SEND` (`text/plain`) via [forAndroidContext] or a custom callback.
 */
class SystemTextShareCardPresenter(
    private val onPresentText: (text: String, request: ShareCardPresentationRequest) -> Unit = { _, _ -> },
) : ShareCardPresenter {

    override fun formattedShareText(request: ShareCardPresentationRequest): String {
        val parts = buildList {
            val trimmedArabic = request.arabicText.trim()
            if (trimmedArabic.isNotEmpty()) {
                add(trimmedArabic)
            }
            val trimmedTranslation = request.translationText?.trim()
            if (!trimmedTranslation.isNullOrEmpty()) {
                add(trimmedTranslation)
            }
            val suffix = if (request.rewayah == RewayahId.HAFS) {
                "— ${request.citation}"
            } else {
                "— ${request.citation} · ${request.rewayah.displayName}"
            }
            add(suffix)
        }
        return parts.joinToString("\n\n")
    }

    override fun presentShare(request: ShareCardPresentationRequest) {
        val text = formattedShareText(request)
        onPresentText(text, request)
    }

    companion object {
        /** Builds an Android-backed text share presenter launching `Intent.createChooser(ACTION_SEND)`. */
        fun forAndroidContext(context: Context): SystemTextShareCardPresenter =
            SystemTextShareCardPresenter { text, request ->
                val sendIntent = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_SUBJECT, request.citation)
                    putExtra(Intent.EXTRA_TEXT, text)
                }
                val chooser = Intent.createChooser(sendIntent, request.citation).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                runCatching { context.startActivity(chooser) }
            }
    }
}

val LocalShareCardPresenter = staticCompositionLocalOf<ShareCardPresenter> {
    SystemTextShareCardPresenter()
}
