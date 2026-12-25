package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VisibilityOff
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
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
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
import com.bayaan.nativeapp.ui.hifz.MushafRecitationStatus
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
    surahName: String? = null,
    juzNumber: Int? = null,
) {
    val strings = LocalBayaanStrings.current
    // The page's data loads after the page turns: the title and juz come from the page itself.
    val decorationTitle = if (strings.isRtl) {
        decorations?.primarySurahNameAr ?: decorations?.primarySurahNameEn
    } else {
        decorations?.primarySurahNameEn ?: decorations?.primarySurahNameAr
    }
    val surahTitle = surahName?.takeIf { it.isNotBlank() }
        ?: decorationTitle?.takeIf { it.isNotBlank() }
        ?: RustQuranMetadata.surahs.firstOrNull { it.endPage >= pageNumber }
            ?.let { localizedSurahName(strings, it.id) }
        ?: strings.termMushaf

    val juzSubtitle = strings.juzLabel(juzNumber ?: RustQuranMetadata.juzForPage(pageNumber))
    val pageLabel = strings.pageLabel(pageNumber)
    val rewayahLabel = shortRewayahLabel(strings, rewayah)
    val metaSubtitle = "$pageLabel · $juzSubtitle · $rewayahLabel"

    AnimatedVisibility(
        visible = visible,
        enter = fadeIn(tween(ChromeFadeMs)),
        exit = fadeOut(tween(ChromeFadeMs)),
        modifier = modifier,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .keepsTouchesFromPage()
                .background(themeSpec.background)
                .statusBarsPadding()
                .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal)),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 8.dp),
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
                        modifier = Modifier
                            .size(24.dp)
                            .scale(scaleX = if (strings.isRtl) -1f else 1f, scaleY = 1f),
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
                            .padding(horizontal = 14.dp, vertical = 6.dp),
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.Center,
                        ) {
                            Text(
                                text = surahTitle,
                                fontSize = 16.sp,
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
                            fontSize = 12.sp,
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
                    // Its icon ends 6 dp from the edge of the row, the title stays in the middle.
                    modifier = Modifier.offset(x = 5.dp).size(44.dp),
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

/** The bottom bar's buttons and the room below them; [MushafPageMetrics] keeps the page number clear of both. */
internal val BottomBarRowHeight = 52.dp
internal val BottomBarFootHeight = 6.dp

/** How long both bars take to appear and to go (`ANIMATION_DURATION` in `main.tsx`). */
private const val ChromeFadeMs = 300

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
    playbackError: String? = null,
    onChangeReciter: () -> Unit = onOpenAudioOptions,
    onStopRecitation: () -> Unit = { onToggleRecitationMic?.invoke() },
    onPeekAyah: (() -> Unit)? = null,
    onPeekWord: (() -> Unit)? = null,
    onToggleRecitationHideText: (() -> Unit)? = null,
    recitationAvailable: Boolean = RecitationAvailability.isRecitationAvailable,
) {
    val strings = LocalBayaanStrings.current
    val showRecitationMic = onToggleRecitationMic != null &&
        RecitationAvailability.isMushafMicVisible(rewayah.canonicalSlug, recitationAvailable)
    val isReciting = showRecitationMic && (
        recitationOverlayState.isTakeActive ||
            recitationOverlayState.status == MushafRecitationStatus.LOADING ||
            recitationOverlayState.status == MushafRecitationStatus.DOWNLOADING
        )

    AnimatedVisibility(
        visible = visible,
        enter = fadeIn(tween(ChromeFadeMs)),
        exit = fadeOut(tween(ChromeFadeMs)),
        modifier = modifier,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .keepsTouchesFromPage()
                .background(themeSpec.background)
                .navigationBarsPadding()
                .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal)),
        ) {
            HorizontalDivider(
                thickness = 1.dp,
                color = themeSpec.text.copy(alpha = 0.08f),
            )

            if (isReciting) {
                RecitingBar(
                    state = recitationOverlayState,
                    rewayah = rewayah,
                    themeSpec = themeSpec,
                    recitationAvailable = recitationAvailable,
                    onStop = onStopRecitation,
                    onToggleMic = { onToggleRecitationMic?.invoke() },
                    onPeekAyah = onPeekAyah,
                    onPeekWord = onPeekWord,
                    onToggleHideText = onToggleRecitationHideText,
                )
            } else if (!isAudioActive && !playbackError.isNullOrBlank()) {
                PlaybackErrorBar(message = playbackError, themeSpec = themeSpec, onChangeReciter = onChangeReciter)
            } else if (!isAudioActive) {
                // Idle Android MushafPlayerBar (`MushafPlayerBar.tsx:281-328,459-485`)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(BottomBarRowHeight)
                        .padding(horizontal = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    if (showRecitationMic && onToggleRecitationMic != null) {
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
                                recitationAvailable = recitationAvailable,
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

            Spacer(modifier = Modifier.height(BottomBarFootHeight))
        }
    }
}

/**
 * The bar while a recitation is followed (`MushafPlayerBar.tsx`): Stop, the two peek buttons when the
 * text is hidden, the live microphone, the hide-text eye, and the status below them.
 */
@Composable
private fun RecitingBar(
    state: MushafRecitationOverlayState,
    rewayah: RewayahId,
    themeSpec: ReadingThemeSpec,
    recitationAvailable: Boolean,
    onStop: () -> Unit,
    onToggleMic: () -> Unit,
    onPeekAyah: (() -> Unit)?,
    onPeekWord: (() -> Unit)?,
    onToggleHideText: (() -> Unit)?,
) {
    val strings = LocalBayaanStrings.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .height(62.dp)
            .padding(horizontal = 8.dp)
            .testTag("mushaf_reciting_bar"),
        verticalArrangement = Arrangement.Center,
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconButton(
                onClick = onStop,
                modifier = Modifier.size(36.dp).testTag("mushaf_recitation_stop"),
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Stop,
                    contentDescription = strings.get(
                        "reader:recitation.stopFollowing",
                        fallback = "Stop following my recitation",
                    ),
                    modifier = Modifier.size(20.dp),
                    tint = themeSpec.text,
                )
            }
            Row(
                modifier = Modifier.weight(1f),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
            ) {
                // The icons point left in every language: that is where the next word or ayah is.
                if (state.hideText && onPeekAyah != null) {
                    PeekButton(
                        icon = BayaanMushafIcons.ChevronsLeft,
                        label = strings.get("reader:recitation.nextAyah", fallback = "Next ayah"),
                        themeSpec = themeSpec,
                        onClick = onPeekAyah,
                        tag = "mushaf_recitation_peek_ayah",
                    )
                }
                if (state.hideText && onPeekWord != null) {
                    PeekButton(
                        icon = BayaanMushafIcons.ChevronLeft,
                        label = strings.get("reader:recitation.nextWord", fallback = "Next word"),
                        themeSpec = themeSpec,
                        onClick = onPeekWord,
                        tag = "mushaf_recitation_peek_word",
                    )
                }
                RecitationMicToolbarButton(
                    rewayahId = rewayah.canonicalSlug,
                    state = state,
                    textColor = themeSpec.text,
                    onClick = onToggleMic,
                    recitationAvailable = recitationAvailable,
                )
            }
            if (onToggleHideText != null) {
                IconButton(
                    onClick = onToggleHideText,
                    modifier = Modifier.size(36.dp).testTag("mushaf_recitation_hide_text"),
                ) {
                    Icon(
                        imageVector = if (state.hideText) Icons.Outlined.VisibilityOff else Icons.Outlined.Visibility,
                        contentDescription = if (state.hideText) {
                            strings.get("reader:recitation.showTheText", fallback = "Show the text")
                        } else {
                            strings.get("reader:recitation.hideTheText", fallback = "Hide the text")
                        },
                        tint = themeSpec.text,
                        modifier = Modifier.size(20.dp),
                    )
                }
            } else {
                Spacer(modifier = Modifier.width(36.dp))
            }
        }
        val status = state.statusLabel?.takeIf { it.isNotBlank() }
            ?: when (state.status) {
                MushafRecitationStatus.LISTENING -> strings.get("reader:recitation.listening", fallback = "Listening")
                MushafRecitationStatus.PAUSED ->
                    strings.get("reader:recitation.paused", fallback = "Paused until the call or audio ends…")
                else -> strings.get("reader:recitation.gettingReady", fallback = "Getting ready…")
            }
        Text(
            text = status,
            fontSize = 11.sp,
            lineHeight = 13.sp,
            fontWeight = FontWeight.Medium,
            color = themeSpec.textSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.align(Alignment.CenterHorizontally).padding(top = 1.dp),
        )
    }
}

@Composable
private fun PeekButton(
    icon: ImageVector,
    label: String,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
    tag: String,
) {
    Box(
        modifier = Modifier
            .size(42.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(themeSpec.text.copy(alpha = 0.10f))
            .clickable(role = Role.Button, onClick = onClick)
            .testTag(tag),
        contentAlignment = Alignment.Center,
    ) {
        Icon(imageVector = icon, contentDescription = label, tint = themeSpec.text, modifier = Modifier.size(20.dp))
    }
}

/** An error that playing again cannot clear, with the way out of it. */
@Composable
private fun PlaybackErrorBar(message: String, themeSpec: ReadingThemeSpec, onChangeReciter: () -> Unit) {
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(52.dp)
            .padding(horizontal = 12.dp)
            .testTag("mushaf_playback_error"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(
            text = message,
            fontSize = 11.5.sp,
            lineHeight = 14.sp,
            color = themeSpec.text.copy(alpha = 0.70f),
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        Text(
            text = strings.get("reader:playerBar.changeReciterButton", fallback = "Change Reciter"),
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            color = themeSpec.text,
            modifier = Modifier
                .clip(RoundedCornerShape(10.dp))
                .background(themeSpec.text.copy(alpha = 0.08f))
                .clickable(role = Role.Button, onClick = onChangeReciter)
                .testTag("mushaf_change_reciter")
                .padding(horizontal = 14.dp, vertical = 8.dp),
        )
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

/** A touch between the buttons of a bar must not reach the page that scrolls under it. */
private fun Modifier.keepsTouchesFromPage(): Modifier = pointerInput(Unit) {}
