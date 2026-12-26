package com.bayaan.nativeapp.ui.verse

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.study.StudyPalette
import com.bayaan.nativeapp.ui.study.VerseStudyUiState
import com.bayaan.nativeapp.ui.study.WordStudyInternalTab
import com.bayaan.nativeapp.ui.study.hafsVerseRef
import com.bayaan.nativeapp.ui.study.localizeDigits

/**
 * Exact `develop-ref` `WordStudyContent.tsx:612-639,932-962` pinned bottom word stepper footer:
 * hairline top border `text@8%`, physical-LEFT `‹ Next`, centered `Word N of M`, physical-RIGHT `Previous ›`.
 */
@Composable
internal fun WordStudyPinnedStepperFooter(
    currentIndex: Int,
    totalWords: Int,
    palette: StudyPalette,
    onPreviousWord: () -> Unit,
    onNextWord: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val canPrevious = currentIndex > 0
    val canNext = currentIndex < totalWords - 1

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(palette.background),
    ) {
        HorizontalDivider(
            thickness = 1.dp,
            color = palette.text.copy(alpha = 0.08f),
        )
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 15.dp, bottom = 12.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(
                    modifier = Modifier
                        .heightIn(min = 40.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .clickable(enabled = canNext, role = Role.Button, onClick = onNextWord)
                        .padding(horizontal = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Icon(
                        imageVector = BayaanMushafIcons.ChevronLeft,
                        contentDescription = strings.get("sheets:wordView.nextWord", "Next word"),
                        tint = if (canNext) palette.text else palette.text.copy(alpha = 0.35f),
                        modifier = Modifier.size(18.dp),
                    )
                    Text(
                        text = strings.get("sheets:wordView.next", "Next"),
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (canNext) palette.text else palette.text.copy(alpha = 0.35f),
                    )
                }

                Text(
                    text = strings.format(
                        "sheets:irab.wordOf",
                        mapOf(
                            "n" to strings.formatNumber(currentIndex + 1),
                            "total" to strings.formatNumber(totalWords),
                        ),
                        fallback = "Word ${currentIndex + 1} of $totalWords",
                    ),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.text.copy(alpha = 0.80f),
                    textAlign = TextAlign.Center,
                    // The buttons take their width first, or a large font would break their words.
                    modifier = Modifier
                        .weight(1f)
                        .padding(horizontal = 4.dp)
                        .semantics { liveRegion = LiveRegionMode.Polite },
                )

                Row(
                    modifier = Modifier
                        .heightIn(min = 40.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .clickable(enabled = canPrevious, role = Role.Button, onClick = onPreviousWord)
                        .padding(horizontal = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(
                        text = strings.get("sheets:wordView.previous", "Previous"),
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (canPrevious) palette.text else palette.text.copy(alpha = 0.35f),
                    )
                    Icon(
                        imageVector = BayaanMushafIcons.ChevronRight,
                        contentDescription = strings.get("sheets:wordView.previousWord", "Previous word"),
                        tint = if (canPrevious) palette.text else palette.text.copy(alpha = 0.35f),
                        modifier = Modifier.size(18.dp),
                    )
                }
            }
        }
    }
}

/**
 * Names the Hafs verse the word screens show when it is not simply the selected verse: word data is
 * per Hafs verse. Offers the others when the selection has words of several.
 */
@Composable
internal fun WordVersePicker(
    studyState: VerseStudyUiState,
    palette: StudyPalette,
    onSelect: (VerseKey) -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val keys = studyState.studyVerseKeys
    val isPlainVerse = keys.size == 1 && (
        studyState.rewayah == RewayahId.HAFS ||
            studyState.rewayahVerses.singleOrNull()?.let { it.wholeHafsKey == it.key } == true
        )
    if (isPlainVerse) return
    // Arabic order in both app languages, as the words: Next, on the left, leads to the next chip.
    val textDirection = LocalLayoutDirection.current
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            keys.forEach { key ->
                val isActive = key == studyState.activeWordVerse
                Surface(
                    shape = RoundedCornerShape(10.dp),
                    color = if (isActive) palette.text.copy(alpha = 0.10f) else palette.cardBackground,
                    border = BorderStroke(1.dp, palette.cardBorder),
                    modifier = if (keys.size > 1) {
                        Modifier.selectable(
                            selected = isActive,
                            role = Role.Tab,
                            onClick = { onSelect(key) },
                        )
                    } else {
                        Modifier
                    },
                ) {
                    CompositionLocalProvider(LocalLayoutDirection provides textDirection) {
                        Text(
                            text = hafsVerseRef(
                                verseRef = strings.localizeDigits(key.asKeyString()),
                                rewayah = studyState.rewayah,
                                strings = strings,
                            ),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.text,
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
                        )
                    }
                }
            }
        }
    }
}

/** A word screen whose data could not be read, with another try. */
@Composable
internal fun StudyLoadFailedNotice(
    message: String,
    palette: StudyPalette,
    onRetry: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(
            text = message,
            fontSize = 14.sp,
            color = palette.textSecondary,
            textAlign = TextAlign.Center,
        )
        Surface(
            shape = RoundedCornerShape(10.dp),
            color = palette.pillBackground,
            modifier = Modifier
                .heightIn(min = 44.dp)
                .clickable(role = Role.Button, onClick = onRetry),
        ) {
            Text(
                text = strings.get("common:actions.tryAgain", "Try again"),
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.text,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
            )
        }
    }
}

/** The Words | I'rab books switch of [WordStudyTab], for the tab whose content could not load. */
@Composable
internal fun WordStudyTabSwitch(
    activeTab: WordStudyInternalTab,
    palette: StudyPalette,
    onSelectTab: (WordStudyInternalTab) -> Unit,
) {
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .selectableGroup()
            .clip(RoundedCornerShape(10.dp))
            .background(palette.text.copy(alpha = 0.05f))
            .padding(3.dp),
        horizontalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        WordStudyInternalTab.entries.forEach { tab ->
            val isActive = activeTab == tab
            Surface(
                shape = RoundedCornerShape(8.dp),
                color = if (isActive) palette.background else Color.Transparent,
                shadowElevation = if (isActive) 1.dp else 0.dp,
                modifier = Modifier
                    .weight(1f)
                    .heightIn(min = 36.dp)
                    .selectable(selected = isActive, role = Role.Tab, onClick = { onSelectTab(tab) }),
            ) {
                Box(modifier = Modifier.padding(vertical = 8.dp), contentAlignment = Alignment.Center) {
                    Text(
                        text = when (tab) {
                            WordStudyInternalTab.WORDS -> strings.get("sheets:wordView.tabWords", "Words")
                            WordStudyInternalTab.BOOKS -> strings.get("sheets:irab.tabBooks", "I'rab books")
                        },
                        fontSize = 13.sp,
                        fontWeight = if (isActive) FontWeight.SemiBold else FontWeight.Medium,
                        color = if (isActive) palette.text else palette.textSecondary,
                    )
                }
            }
        }
    }
}
