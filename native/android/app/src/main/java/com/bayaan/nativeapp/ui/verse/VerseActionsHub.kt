package com.bayaan.nativeapp.ui.verse

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.RemoveCircleOutline
import androidx.compose.material.icons.filled.Translate
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.study.StudyCard
import com.bayaan.nativeapp.ui.study.StudyHighlightPalette
import com.bayaan.nativeapp.ui.study.StudyPalette
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.study.VerseStudyUiState

// ── 4 Grouped Vertical Cards Actions Hub (`origin/develop` VerseActionsSheet.tsx) ─

@Composable
internal fun VerseActionsHub(
    studyState: VerseStudyUiState,
    rangeLabel: String,
    surahName: String,
    isBookmarked: Boolean,
    activeHighlight: VerseHighlight?,
    rewayahShortLabel: String,
    palette: StudyPalette,
    isPreparingCopy: Boolean,
    onPlay: () -> Unit,
    onRepeat: () -> Unit,
    onToggleBookmark: () -> Unit,
    onHighlight: () -> Unit,
    onHighlightPicker: () -> Unit,
    onNote: () -> Unit,
    onOpenScreen: (VerseSheetScreen) -> Unit,
    onCopy: () -> Unit,
    onShare: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val isRange = studyState.isRange
    val highlightTitle = strings.get("sheets:highlight.title", "Highlight Color")

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        // Centered Header: Surah Name (18sp Bold) + Verse Ref (13sp Medium textTertiary)
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 4.dp, bottom = 6.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = surahName,
                fontSize = 18.sp,
                fontWeight = FontWeight.Bold,
                color = palette.text,
                textAlign = TextAlign.Center,
                modifier = Modifier.heightIn(min = 27.5.dp).wrapContentHeight(),
            )
            val subtitle = if (studyState.rewayah == RewayahId.HAFS) {
                rangeLabel
            } else {
                listOf(rangeLabel, rewayahShortLabel).filter { it.isNotBlank() }.joinToString(" · ")
            }
            Text(
                text = subtitle,
                fontSize = 13.sp,
                fontWeight = FontWeight.Medium,
                color = palette.textTertiary,
                textAlign = TextAlign.Center,
                modifier = Modifier.heightIn(min = 19.5.dp).wrapContentHeight(),
            )
        }

        // Card 1: LISTEN
        StudyCard(palette = palette) {
            VerseActionRow(
                label = if (isRange) {
                    strings.get("sheets:verseActions.playSelection", "Play Selection")
                } else {
                    strings.get("sheets:verseActions.playFromHere", "Play from Here")
                },
                palette = palette,
                leadingIcon = {
                    BayaanIconImage(
                        icon = BayaanIcon.Play,
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(18.dp),
                    )
                },
                onClick = onPlay,
            )
            VerseCardDivider(palette)
            VerseActionRow(
                label = strings.get("sheets:verseActions.repeat", "Repeat"),
                palette = palette,
                leadingIcon = {
                    BayaanIconImage(
                        icon = BayaanIcon.Repeat,
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(24.dp),
                    )
                },
                onClick = onRepeat,
            )
        }

        // Card 2: STUDY (Flat 1-tap Bookmark [ZERO Folders!], 5-swatch Highlight, Personal Note)
        StudyCard(palette = palette) {
            VerseActionRow(
                label = if (isBookmarked) {
                    strings.get("sheets:verseActions.removeBookmark", "Remove Bookmark")
                } else {
                    strings.get("sheets:verseActions.bookmark", "Bookmark")
                },
                palette = palette,
                leadingIcon = {
                    Icon(
                        imageVector = if (isBookmarked) {
                            Icons.Filled.RemoveCircleOutline
                        } else {
                            BayaanMushafIcons.BookmarkOutline
                        },
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(18.dp),
                    )
                },
                onClick = onToggleBookmark,
            )
            VerseCardDivider(palette)
            VerseActionRow(
                label = if (activeHighlight != null) {
                    strings.get("sheets:highlight.remove", "Remove Highlight")
                } else {
                    strings.get("sheets:verseActions.highlight", "Highlight")
                },
                palette = palette,
                leadingIcon = {
                    if (activeHighlight != null) {
                        Icon(
                            imageVector = Icons.Filled.RemoveCircleOutline,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(18.dp),
                        )
                    } else {
                        Icon(
                            imageVector = BayaanMushafIcons.Highlight,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(18.dp),
                        )
                    }
                },
                trailing = activeHighlight?.let { hl ->
                    val swatch = StudyHighlightPalette.resolveSwatchColor(hl.colorHex, studyState.highlightSwatches)
                    if (swatch != null) {
                        {
                            Box(
                                modifier = Modifier
                                    .size(20.dp)
                                    .clip(CircleShape)
                                    .background(swatch)
                                    .border(1.dp, palette.text.copy(alpha = 0.28f), CircleShape)
                                    .clickable(role = Role.Button, onClick = onHighlightPicker)
                                    .semantics { contentDescription = highlightTitle },
                            )
                        }
                    } else {
                        null
                    }
                },
                onClick = onHighlight,
            )
            VerseCardDivider(palette)
            VerseActionRow(
                label = strings.get("sheets:verseActions.addNote", "Add Note"),
                palette = palette,
                leadingIcon = {
                    Icon(
                        imageVector = BayaanMushafIcons.PageQuill,
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(18.dp),
                    )
                },
                onClick = onNote,
            )
        }

        // Card 3: EXPLORE (Exact `origin/develop` VerseActionsSheet.tsx rows & custom Bayaan vectors —
        //                  NO top-level Readings row, NO RFC-018 Community Reflections;
        //                  DISTINCT Similar Verses & Shared Phrases!)
        StudyCard(palette = palette) {
            VerseActionRow(
                label = strings.get("sheets:verseActions.translation", "Translation"),
                palette = palette,
                leadingIcon = {
                    Icon(
                        imageVector = Icons.Filled.Translate,
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(19.dp),
                    )
                },
                onClick = { onOpenScreen(VerseSheetScreen.TRANSLATION) },
            )
            if (!isRange) {
                VerseCardDivider(palette)
                VerseActionRow(
                    label = strings.get("sheets:verseActions.tafseer", "Tafseer"),
                    palette = palette,
                    leadingIcon = {
                        Icon(
                            imageVector = BayaanMushafIcons.StackedVolumes,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(18.dp),
                        )
                    },
                    onClick = { onOpenScreen(VerseSheetScreen.TAFSEER) },
                )
                VerseCardDivider(palette)
                VerseActionRow(
                    label = strings.get("sheets:verseActions.theme", "Theme"),
                    palette = palette,
                    leadingIcon = {
                        Icon(
                            imageVector = BayaanMushafIcons.GroupedLines,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(18.dp),
                        )
                    },
                    onClick = { onOpenScreen(VerseSheetScreen.AYAH_THEMES) },
                )
                VerseCardDivider(palette)
                VerseActionRow(
                    label = strings.get("sheets:verseActions.wordByWord", "Word by Word"),
                    palette = palette,
                    leadingIcon = {
                        Icon(
                            imageVector = BayaanMushafIcons.Breakdown,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(18.dp),
                        )
                    },
                    onClick = { onOpenScreen(VerseSheetScreen.WORD_BY_WORD) },
                )
            }
            VerseCardDivider(palette)
            VerseActionRow(
                label = strings.get("sheets:verseActions.wordStudy", "Word Study"),
                palette = palette,
                leadingIcon = {
                    Icon(
                        imageVector = BayaanMushafIcons.FileTreeOutline,
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(18.dp),
                    )
                },
                onClick = { onOpenScreen(VerseSheetScreen.WORD_STUDY) },
            )
            if (studyState.hasSimilarVerses && !isRange) {
                VerseCardDivider(palette)
                VerseActionRow(
                    label = strings.get("sheets:verseActions.similarVerses", "Similar Verses"),
                    palette = palette,
                    leadingIcon = {
                        Icon(
                            imageVector = BayaanMushafIcons.MirrorWaves,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(18.dp),
                        )
                    },
                    onClick = { onOpenScreen(VerseSheetScreen.SIMILAR_VERSES) },
                )
            }
            if (studyState.hasSharedPhrases && !isRange) {
                VerseCardDivider(palette)
                VerseActionRow(
                    label = strings.get("sheets:verseActions.sharedPhrases", "Shared Phrases"),
                    palette = palette,
                    leadingIcon = {
                        Icon(
                            imageVector = BayaanMushafIcons.ChainLinks,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(18.dp),
                        )
                    },
                    onClick = { onOpenScreen(VerseSheetScreen.SHARED_PHRASES) },
                )
            }
        }

        // Card 4: SHARE (Copy + ShareCardPresenter seam)
        StudyCard(palette = palette) {
            VerseActionRow(
                label = strings.get("common:actions.copy", "Copy"),
                palette = palette,
                trailing = if (isPreparingCopy) {
                    {
                        CircularProgressIndicator(
                            color = palette.text,
                            strokeWidth = 2.dp,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                } else {
                    null
                },
                leadingIcon = {
                    BayaanIconImage(
                        icon = BayaanIcon.Copy,
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(18.dp),
                    )
                },
                onClick = onCopy,
            )
            VerseCardDivider(palette)
            VerseActionRow(
                label = strings.get("common:actions.share", "Share"),
                palette = palette,
                leadingIcon = {
                    BayaanIconImage(
                        icon = BayaanIcon.Share,
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(18.dp),
                    )
                },
                onClick = onShare,
            )
        }
    }
}

@Composable
private fun VerseCardDivider(palette: StudyPalette) {
    HorizontalDivider(
        thickness = 1.dp,
        color = palette.rowDivider,
        modifier = Modifier.padding(horizontal = 14.dp),
    )
}

@Composable
private fun VerseActionRow(
    label: String,
    palette: StudyPalette,
    leadingIcon: @Composable () -> Unit,
    trailing: (@Composable () -> Unit)? = null,
    onClick: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 11.dp)
            // RN's text line is taller than Compose's.
            .heightIn(min = 21.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        // As in RN the label follows the icon's own width, so the larger Repeat icon sets its label further in.
        leadingIcon()
        Spacer(modifier = Modifier.width(10.dp))
        Text(
            text = label,
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.text,
            modifier = Modifier.weight(1f),
        )
        trailing?.invoke()
    }
}
