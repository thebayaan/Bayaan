package com.bayaan.nativeapp.ui.surahs

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings

/** What tapping a surah row does on the screen that shows it (`utils/surahRowA11y.ts`). */
enum class SurahRowPressAction { READ, PLAY }

internal val SurahRowPressAction.hintKey: String
    get() = when (this) {
        SurahRowPressAction.READ -> "home:surahItem.a11yReadHint"
        SurahRowPressAction.PLAY -> "home:surahItem.a11yPlayHint"
    }

/** The long press does the other of the two: it plays where a tap reads. */
internal val SurahRowPressAction.longPressLabelKey: String
    get() = when (this) {
        SurahRowPressAction.READ -> "home:surahItem.a11yPlayAction"
        SurahRowPressAction.PLAY -> "home:surahItem.a11yMoreAction"
    }

/** One spoken label for a surah row or card (`SurahItem.tsx:219-227`); null parts are left out. */
internal fun surahRowA11yLabel(
    name: String,
    meaning: String?,
    verses: String,
    playing: String?,
    downloaded: String?,
    separator: String,
): String = listOfNotNull(name, meaning, verses, playing, downloaded).joinToString(separator)

@Composable
internal fun rememberSurahA11yLabel(
    surah: SurahMeta,
    isCurrentlyPlaying: Boolean,
    isDownloaded: Boolean,
): String {
    val strings = LocalBayaanStrings.current
    return remember(strings, surah, isCurrentlyPlaying, isDownloaded) {
        surahRowA11yLabel(
            name = strings.format(
                "home:surahItem.a11yName",
                mapOf("name" to surahDisplayName(surah, strings.isRtl)),
            ),
            meaning = surahMeaningOrNull(surah, strings.isRtl),
            verses = strings.plural("home:surahItem.verses", surah.versesCount.toLong()),
            playing = if (isCurrentlyPlaying) strings.get("home:surahItem.a11yPlaying") else null,
            downloaded = if (isDownloaded) strings.get("common:status.downloaded") else null,
            separator = strings.get("home:surahItem.a11ySeparator"),
        )
    }
}

/** Keeps visuals already covered by the row label out of TalkBack. */
internal fun Modifier.coveredByRowLabel(): Modifier = semantics { hideFromAccessibility() }
