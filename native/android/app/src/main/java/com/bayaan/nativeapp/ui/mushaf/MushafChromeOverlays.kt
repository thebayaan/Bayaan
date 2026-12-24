package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiPageDecorations
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayState
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import com.bayaan.nativeapp.ui.hifz.RecitationMicToolbarButton
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec

/**
 * Exact Android non-glass flat top bar for the Mushaf reader (`origin/develop` `main.tsx:1668-1759`).
 *
 * Strictly solid `themeSpec.background` with hairline bottom border and 3 slots:
 * - Start: flat Back arrow (`ArrowLeft` 24dp)
 * - Center: subtle `10dp`-radius `text@6%` pill (NO border/shadow) showing centered Surah title +
 *   chevron-down and centered `"Page X · Juz Y · Rewayah"` subtitle
 * - End: flat Mushaf Settings button (`OptionsOutline` 22dp)
 */
@Composable
fun MushafTopChromeBar(
    visible: Boolean,
    pageNumber: Int,
    decorations: FfiPageDecorations?,
    rewayah: RewayahId,
    themeSpec: ReadingThemeSpec,
    onNavigateBack: () -> Unit,
    onOpenQuickJump: () -> Unit,
    onOpenSettings: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val surahTitle = if (strings.isRtl) {
        decorations?.primarySurahNameAr ?: decorations?.primarySurahNameEn
    } else {
        decorations?.primarySurahNameEn ?: decorations?.primarySurahNameAr
    }.orEmpty().ifBlank { strings.termMushaf }

    val juzNum = decorations?.juzNumber?.toInt() ?: 1
    val juzSubtitle = if (strings.isRtl) {
        decorations?.juzLabelAr?.takeIf { it.isNotBlank() } ?: strings.juzLabel(juzNum)
    } else {
        decorations?.juzLabelEn?.takeIf { it.isNotBlank() } ?: strings.juzLabel(juzNum)
    }
    val pageLabel = strings.pageLabel(pageNumber)
    val rewayahLabel = if (strings.isRtl) rewayah.arabicName else rewayah.shortLabel
    val metaSubtitle = "$pageLabel · $juzSubtitle · $rewayahLabel"

    AnimatedVisibility(
        visible = visible,
        enter = slideInVertically(initialOffsetY = { -it }) + fadeIn(),
        exit = slideOutVertically(targetOffsetY = { -it }) + fadeOut(),
        modifier = modifier,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(themeSpec.background)
                .statusBarsPadding(),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 8.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                // Slot 1: Flat Back button
                IconButton(
                    onClick = onNavigateBack,
                    modifier = Modifier.size(44.dp),
                ) {
                    Icon(
                        imageVector = BayaanMushafIcons.ArrowLeft,
                        contentDescription = strings.get("common:actions.back", fallback = "Back"),
                        tint = themeSpec.text,
                        modifier = Modifier.size(22.dp),
                    )
                }

                // Slot 2: Centered 10dp-radius text@6% Quick-Jump pill (no border, no shadow)
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .padding(horizontal = 8.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        modifier = Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .background(themeSpec.text.copy(alpha = 0.06f))
                            .clickable(onClick = onOpenQuickJump)
                            .padding(horizontal = 14.dp, vertical = 5.dp),
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.Center,
                        ) {
                            Text(
                                text = surahTitle,
                                fontSize = 15.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = themeSpec.text,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Spacer(modifier = Modifier.width(4.dp))
                            Icon(
                                imageVector = BayaanMushafIcons.ChevronDown,
                                contentDescription = null,
                                tint = themeSpec.textSecondary,
                                modifier = Modifier.size(14.dp),
                            )
                        }
                        Text(
                            text = metaSubtitle,
                            fontSize = 11.5.sp,
                            fontWeight = FontWeight.Normal,
                            color = themeSpec.textSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }

                // Slot 3: Flat Settings button (options-outline)
                IconButton(
                    onClick = onOpenSettings,
                    modifier = Modifier.size(44.dp),
                ) {
                    Icon(
                        imageVector = BayaanMushafIcons.OptionsOutline,
                        contentDescription = strings.get("reader:mushaf.settings", fallback = "Mushaf settings"),
                        tint = themeSpec.text,
                        modifier = Modifier.size(22.dp),
                    )
                }
            }
            HorizontalDivider(
                thickness = 1.dp,
                color = themeSpec.text.copy(alpha = 0.08f),
            )
        }
    }
}

/**
 * Exact Android flat 52dp bottom audio bar matching `origin/develop` `MushafPlayerBar.tsx:171-521`.
 *
 * - Idle state: `[Search 20dp]` | `[42x42dp 12dp-radius text@10% PlayIcon 16dp]` | `[EllipsisHorizontal 20dp]`
 * - Active state: `[Stop 18dp]` | forced-LTR `[ChevronsLeft 22dp] [Pause/Play 22dp] [ChevronsRight 22dp]` |
 *   `[EllipsisHorizontal 20dp]` + subtle centered active verse info label underneath
 * - ZERO rounded top corners, ZERO drop shadow, ZERO page scrubber, ZERO Auto-Scroll; optional Recitation mic strictly gated behind [RecitationAvailability.isMushafMicVisible] (hidden in default production Android builds and non-Hafs rewayat).
 */
@Composable
fun MushafBottomChromeBar(
    visible: Boolean,
    activeSurahName: String,
    activePlayingVerse: VerseKey?,
    isAudioPlaying: Boolean,
    isAudioActive: Boolean,
    themeSpec: ReadingThemeSpec,
    onOpenSearch: () -> Unit,
    onTogglePlayPause: () -> Unit,
    onSkipPrevious: () -> Unit,
    onSkipNext: () -> Unit,
    onOpenAudioOptions: () -> Unit,
    onStopAudio: () -> Unit,
    modifier: Modifier = Modifier,
    rewayah: RewayahId = RewayahId.HAFS,
    recitationOverlayState: MushafRecitationOverlayState = MushafRecitationOverlayState.Dormant,
    onToggleRecitationMic: (() -> Unit)? = null,
    isAudioLoading: Boolean = false,
    activeVerseLabel: String? = activePlayingVerse?.asKeyString(),
    isVerseTrackingUnavailable: Boolean = false,
    isVerseNavEnabled: Boolean = !isVerseTrackingUnavailable,
) {
    val strings = LocalBayaanStrings.current

    AnimatedVisibility(
        visible = visible,
        enter = slideInVertically(initialOffsetY = { it }) + fadeIn(),
        exit = slideOutVertically(targetOffsetY = { it }) + fadeOut(),
        modifier = modifier,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(themeSpec.background)
                .navigationBarsPadding(),
        ) {
            HorizontalDivider(
                thickness = 1.dp,
                color = themeSpec.text.copy(alpha = 0.08f),
            )

            if (!isAudioActive) {
                // Idle Android 52dp MushafPlayerBar (`MushafPlayerBar.tsx:281-328,459-485`)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(52.dp)
                        .padding(horizontal = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    val showRecitationMic = onToggleRecitationMic != null &&
                        RecitationAvailability.isMushafMicVisible(rewayah.canonicalSlug)
                    if (showRecitationMic) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            IconButton(
                                onClick = onOpenSearch,
                                modifier = Modifier
                                    .size(36.dp)
                                    .testTag("mushaf_bottom_search"),
                            ) {
                                Icon(
                                    imageVector = BayaanMushafIcons.Search,
                                    contentDescription = strings.actionSearch,
                                    tint = themeSpec.text,
                                    modifier = Modifier.size(20.dp),
                                )
                            }
                            RecitationMicToolbarButton(
                                rewayahId = rewayah.canonicalSlug,
                                state = recitationOverlayState,
                                textColor = themeSpec.text,
                                onClick = onToggleRecitationMic,
                            )
                        }
                    } else {
                        IconButton(
                            onClick = onOpenSearch,
                            modifier = Modifier
                                .size(36.dp)
                                .testTag("mushaf_bottom_search"),
                        ) {
                            Icon(
                                imageVector = BayaanMushafIcons.Search,
                                contentDescription = strings.actionSearch,
                                tint = themeSpec.text,
                                modifier = Modifier.size(20.dp),
                            )
                        }
                    }

                    // 42x42dp 12dp-radius text@10% Play tile with +3dp optical start offset
                    val playLabel = strings.actionPlay
                    Box(
                        modifier = Modifier
                            .size(42.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .background(themeSpec.text.copy(alpha = 0.10f))
                            .clickable(onClick = onTogglePlayPause)
                            .padding(start = 3.dp)
                            .semantics { contentDescription = playLabel }
                            .testTag("mushaf_bottom_play_idle"),
                        contentAlignment = Alignment.Center,
                    ) {
                        BayaanIconImage(
                            icon = BayaanIcon.Play,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp),
                            tint = themeSpec.text,
                        )
                    }

                    IconButton(
                        onClick = onOpenAudioOptions,
                        modifier = Modifier
                            .size(36.dp)
                            .testTag("mushaf_bottom_options"),
                    ) {
                        Icon(
                            imageVector = BayaanMushafIcons.EllipsisHorizontal,
                            contentDescription = strings.get(
                                "reader:playerBar.playbackOptions",
                                fallback = "Playback options",
                            ),
                            tint = themeSpec.text,
                            modifier = Modifier.size(20.dp),
                        )
                    }
                }
            } else {
                // Active playback Android MushafPlayerBar (`MushafPlayerBar.tsx:348-433,499-520`)
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(54.dp)
                        .padding(horizontal = 8.dp),
                    verticalArrangement = Arrangement.Center,
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(34.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        IconButton(
                            onClick = onStopAudio,
                            modifier = Modifier
                                .size(36.dp)
                                .testTag("mushaf_bottom_stop"),
                        ) {
                            BayaanIconImage(
                                icon = BayaanIcon.Stop,
                                contentDescription = strings.get("reader:toolbar.stop", fallback = "Stop"),
                                modifier = Modifier.size(20.dp),
                                tint = themeSpec.text,
                            )
                        }

                        val verseNavTint = if (isVerseNavEnabled) {
                            themeSpec.text
                        } else {
                            themeSpec.text.copy(alpha = 0.30f)
                        }
                        // Strictly Visual-LTR media transport across all locales (including Arabic RTL)
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp),
                                modifier = Modifier.testTag("mushaf_bottom_transport_ltr"),
                            ) {
                                IconButton(
                                    onClick = onSkipPrevious,
                                    enabled = isVerseNavEnabled,
                                    modifier = Modifier
                                        .size(38.dp)
                                        .testTag("mushaf_transport_prev"),
                                ) {
                                    Icon(
                                        imageVector = BayaanMushafIcons.ChevronsLeft,
                                        contentDescription = strings.get(
                                            "reader:playerBar.previousAyah",
                                            fallback = "Previous ayah",
                                        ),
                                        tint = verseNavTint,
                                        modifier = Modifier.size(22.dp),
                                    )
                                }

                                IconButton(
                                    onClick = onTogglePlayPause,
                                    enabled = !isAudioLoading,
                                    modifier = Modifier
                                        .size(38.dp)
                                        .testTag("mushaf_transport_play_pause"),
                                ) {
                                    if (isAudioLoading) {
                                        val loadingLabel = strings.actionPlay
                                        CircularProgressIndicator(
                                            modifier = Modifier
                                                .size(18.dp)
                                                .semantics { contentDescription = loadingLabel },
                                            color = themeSpec.text,
                                            strokeWidth = 2.dp,
                                        )
                                    } else {
                                        BayaanIconImage(
                                            icon = if (isAudioPlaying) BayaanIcon.Pause else BayaanIcon.Play,
                                            contentDescription = if (isAudioPlaying) strings.actionPause else strings.actionPlay,
                                            modifier = if (isAudioPlaying) {
                                                Modifier.size(22.dp)
                                            } else {
                                                Modifier.padding(start = 3.dp).size(22.dp)
                                            },
                                            tint = themeSpec.text,
                                        )
                                    }
                                }

                                IconButton(
                                    onClick = onSkipNext,
                                    enabled = isVerseNavEnabled,
                                    modifier = Modifier
                                        .size(38.dp)
                                        .testTag("mushaf_transport_next"),
                                ) {
                                    Icon(
                                        imageVector = BayaanMushafIcons.ChevronsRight,
                                        contentDescription = strings.get(
                                            "reader:playerBar.nextAyah",
                                            fallback = "Next ayah",
                                        ),
                                        tint = verseNavTint,
                                        modifier = Modifier.size(22.dp),
                                    )
                                }
                            }
                        }

                        IconButton(
                            onClick = onOpenAudioOptions,
                            modifier = Modifier
                                .size(36.dp)
                                .testTag("mushaf_bottom_options"),
                        ) {
                            Icon(
                                imageVector = BayaanMushafIcons.EllipsisHorizontal,
                                contentDescription = strings.get(
                                    "reader:playerBar.playbackOptions",
                                    fallback = "Playback options",
                                ),
                                tint = themeSpec.text,
                                modifier = Modifier.size(20.dp),
                            )
                        }
                    }

                    val reference = if (isVerseTrackingUnavailable) {
                        strings.get("reader:playback.trackingUnavailable", fallback = "Verse tracking unavailable")
                    } else {
                        activeVerseLabel?.let { localizedVerseRef(strings, it) }
                    }
                    val verseLabel = listOfNotNull(activeSurahName.takeIf { it.isNotBlank() }, reference)
                        .joinToString(" · ")
                    if (verseLabel.isNotEmpty()) {
                        Text(
                            text = verseLabel,
                            fontSize = 11.sp,
                            lineHeight = 13.sp,
                            fontWeight = FontWeight.Medium,
                            color = themeSpec.textSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier
                                .align(Alignment.CenterHorizontally)
                                .padding(top = 1.dp),
                        )
                    }
                }
            }

            Spacer(modifier = Modifier.height(6.dp))
        }
    }
}

/** Surah name in the app's language direction, or an empty string for an unknown surah. */
internal fun localizedSurahName(strings: BayaanStrings, surah: Int): String {
    val meta = RustQuranMetadata.surahById(surah) ?: return ""
    return if (strings.isRtl) meta.nameArabic else meta.name
}

/** A `surah:ayah` label with the app language's digits. */
internal fun localizedVerseRef(strings: BayaanStrings, label: String): String =
    RustQuranMetadata.formatText(strings.language.numberingSystem, label)
