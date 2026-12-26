package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListLayoutInfo
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiHifzWordMarkKind
import com.bayaan.core.ffi.FfiHifzWordMarkStatus
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayState
import com.bayaan.nativeapp.ui.hifz.MushafRecitationWordMark
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec

/**
 * The reader that owns the window (its rotation, keep-awake flag and system bars). When a link opens a
 * new reader over the old one, the old one leaves last and must not undo what the new one set.
 */
internal class ReaderWindowToken {
    val isOwner: Boolean get() = owner === this

    fun take() {
        owner = this
    }

    fun release() {
        if (isOwner) owner = null
    }

    private companion object {
        var owner: ReaderWindowToken? = null
    }
}

/** Call it before the effects that check [ReaderWindowToken.isOwner]: effects are undone in reverse. */
@Composable
internal fun rememberReaderWindowToken(): ReaderWindowToken {
    val token = remember { ReaderWindowToken() }
    DisposableEffect(token) {
        token.take()
        onDispose { token.release() }
    }
    return token
}

/**
 * The page a vertical reader is on: the first one that is wholly visible or covers half of the screen
 * (`components/mushaf/constants.ts`).
 */
internal fun LazyListLayoutInfo.readPage(): Int? = readItemIndex(
    items = visibleItemsInfo.map { Triple(it.index, it.offset, it.size) },
    viewportStart = viewportStartOffset,
    viewportEnd = viewportEndOffset,
)?.plus(1)

/** [items] are index, offset and size, from the top. */
internal fun readItemIndex(items: List<Triple<Int, Int, Int>>, viewportStart: Int, viewportEnd: Int): Int? {
    fun visible(item: Triple<Int, Int, Int>): Int =
        minOf(item.second + item.third, viewportEnd) - maxOf(item.second, viewportStart)
    val read = items.firstOrNull { visible(it) >= it.third || visible(it) * 2 >= viewportEnd - viewportStart }
        ?: items.maxByOrNull(::visible)
    return read?.first
}

/** Opens the page where translations and tafsirs are downloaded; null where the app has none. */
val LocalOpenContentSettings = staticCompositionLocalOf<(() -> Unit)?> { null }

/** Shown in place of a page whose text cannot be read. */
@Composable
internal fun MushafLoadFailedNotice(
    title: String,
    body: String?,
    themeSpec: ReadingThemeSpec,
    onRetry: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    Column(
        modifier = modifier
            .fillMaxSize()
            .background(themeSpec.pageBg)
            .padding(horizontal = 32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterVertically),
    ) {
        Text(
            text = title,
            fontSize = 17.sp,
            fontWeight = FontWeight.SemiBold,
            color = themeSpec.text,
            textAlign = TextAlign.Center,
        )
        if (body != null) {
            Text(text = body, fontSize = 14.sp, color = themeSpec.textSecondary, textAlign = TextAlign.Center)
        }
        Surface(
            onClick = onRetry,
            shape = RoundedCornerShape(12.dp),
            color = themeSpec.text.copy(alpha = 0.08f),
            modifier = Modifier.semantics { role = Role.Button },
        ) {
            Text(
                text = strings.get("common:actions.tryAgain", fallback = "Try again"),
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium,
                color = themeSpec.text,
                modifier = Modifier.padding(horizontal = 18.dp, vertical = 12.dp),
            )
        }
    }
}

internal fun MushafToastMessage.text(strings: BayaanStrings): String {
    val message = if (params.isNotEmpty()) {
        strings.format(i18nKey, params, fallback = fallback)
    } else {
        strings.get(i18nKey, fallback = fallback)
    }
    return if (subtitle.isNullOrBlank()) message else "$message: $subtitle"
}

/**
 * Says each new mistake mark of a running take once: marks are only drawn, which a screen reader cannot
 * see (`useRecitationMarkAnnouncements.ts`). A mark that is withdrawn may be said again.
 */
@Composable
internal fun AnnounceRecitationMarks(state: MushafRecitationOverlayState) {
    val view = LocalView.current
    val strings = LocalBayaanStrings.current
    val said = remember { mutableSetOf<String>() }
    LaunchedEffect(state.marks, state.isTakeActive) {
        if (!state.isTakeActive) {
            said.clear()
            return@LaunchedEffect
        }
        val standing = state.marks.filter { it.status == FfiHifzWordMarkStatus.MISTAKE }
        val news = standing.filter { it.announcementKey() !in said }
        said.clear()
        standing.mapTo(said) { it.announcementKey() }
        @Suppress("DEPRECATION") // The replacement needs a composable per mark; nothing else speaks a passing event.
        news.forEach { view.announceForAccessibility(it.announcement(strings)) }
    }
}

private fun MushafRecitationWordMark.announcementKey(): String = "$surah:$ayah:$wordIndex0Based:$kind"

internal fun MushafRecitationWordMark.announcement(strings: BayaanStrings): String {
    val message = when (kind) {
        FfiHifzWordMarkKind.MISSED -> strings.get("sheets:recitationSummary.markKinds.missed")
        FfiHifzWordMarkKind.WRONG -> strings.get("sheets:recitationSummary.markKinds.wrong")
        FfiHifzWordMarkKind.ADDED -> strings.get("sheets:recitationSummary.markKinds.added")
    }
    val place = strings.format(
        // The word of an added mark was read correctly: the extra one came before it.
        if (kind == FfiHifzWordMarkKind.ADDED) {
            "sheets:recitationSummary.addedRef"
        } else {
            "sheets:recitationSummary.wordRef"
        },
        mapOf(
            "surah" to localizedSurahName(strings, surah),
            "ayah" to strings.formatNumber(ayah),
            "word" to strings.formatNumber(recitedWordPosition(surah, ayah, wordIndex0Based, totalWords)),
        ),
    )
    return "$message $place"
}
