package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.windowDp

/** Returns true when the current window is a tablet or unfolded foldable (`sw600dp`). */
@Composable
fun isCollectionTablet(): Boolean {
    val cfg = LocalConfiguration.current
    return TabletLayout.usesSidebar(cfg.screenWidthDp, cfg.screenHeightDp)
}

/** Centers child Collection detail screens within `720.dp` on tablets (`MaxWidthContainer.tsx`). */
@Composable
fun CollectionMaxWidthWrapper(
    modifier: Modifier = Modifier,
    maxWidth: Dp = windowDp(720f),
    content: @Composable () -> Unit,
) {
    val tablet = isCollectionTablet()
    Box(
        modifier = modifier.fillMaxWidth(),
        contentAlignment = Alignment.TopCenter,
    ) {
        Box(
            modifier = if (tablet) {
                Modifier
                    .widthIn(max = maxWidth)
                    .fillMaxWidth()
            } else {
                Modifier.fillMaxWidth()
            },
        ) {
            content()
        }
    }
}

/**
 * Sticky top bar matching `CollectionStickyHeader.tsx` (`fade_in_scroll_range` `[80, 120]`).
 * Renders RTL-mirrored back button, centered bold `17sp` title when scrolled (or always on empty),
 * and an optional trailing slot.
 */
@Composable
fun CollectionTopBar(
    title: String,
    showBack: Boolean,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    titleAlpha: Float = 1f,
    showDivider: Boolean = false,
    trailing: (@Composable () -> Unit)? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    Column(
        modifier = modifier
            .fillMaxWidth()
            .background(colors.background.copy(alpha = if (titleAlpha > 0.02f) 0.96f else 0f))
            .statusBarsPadding(),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            if (showBack) {
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .clickable(role = Role.Button, onClick = onBack),
                    contentAlignment = Alignment.Center,
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.ArrowBack,
                        contentDescription = strings.get("common:actions.back", "Back"),
                        tint = colors.text,
                        modifier = Modifier
                            .size(22.dp)
                            .scale(scaleX = if (isRtl) -1f else 1f, scaleY = 1f),
                    )
                }
            } else {
                Spacer(Modifier.size(36.dp))
            }

            Text(
                text = title,
                style = Bayaan.type.style(17f, FontWeight.Bold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .weight(1f)
                    .padding(horizontal = 8.dp)
                    .alpha(titleAlpha.coerceIn(0f, 1f)),
            )

            Box(
                modifier = Modifier.size(36.dp),
                contentAlignment = Alignment.Center,
            ) {
                trailing?.invoke()
            }
        }
        if (showDivider && titleAlpha > 0.25f) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(1.dp)
                    .background(colors.text(0.06f * titleAlpha.coerceIn(0f, 1f))),
            )
        }
    }
}

/**
 * Centered Collection hero header (`64.dp` outer / `56.dp` inner concentric circle, `30.dp` icon,
 * bold title, regular subtitle, optional LTR-forced Options / Play / Shuffle action bar).
 * Matches `bookmarks.tsx`, `notes.tsx`, `playlists.tsx`, `downloads.tsx`, `LovedHeader.tsx`.
 */
@Composable
fun CollectionHeroHeader(
    title: String,
    subtitle: String,
    icon: @Composable () -> Unit,
    modifier: Modifier = Modifier,
    accentColor: Color? = null,
    showPlaybackActions: Boolean = false,
    playbackEnabled: Boolean = true,
    onPlayAll: (() -> Unit)? = null,
    onShuffle: (() -> Unit)? = null,
    optionsTitle: String = title,
    optionsSubtitle: String = subtitle,
    optionsActions: List<CollectionOptionAction> = emptyList(),
    topPadding: Dp = 40.dp,
    bottomPadding: Dp = 12.dp,
    titleSizeSp: Float = 17f,
    subtitleSizeSp: Float = 12f,
    titleBottomGap: Dp = 8.dp,
    subtitleColor: Color = Bayaan.colors.text,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val outerBg = accentColor?.copy(alpha = 0.18f) ?: colors.textSecondary(0.10f)
    val innerBg = accentColor?.copy(alpha = 0.14f) ?: colors.textSecondary(0.08f)

    Column(
        modifier = modifier
            .fillMaxWidth()
            .statusBarsPadding()
            .padding(start = 20.dp, end = 20.dp, top = topPadding, bottom = bottomPadding),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(
            modifier = Modifier
                .size(64.dp)
                .clip(CircleShape)
                .background(outerBg),
            contentAlignment = Alignment.Center,
        ) {
            Box(
                modifier = Modifier
                    .size(56.dp)
                    .clip(CircleShape)
                    .background(innerBg),
                contentAlignment = Alignment.Center,
            ) {
                icon()
            }
        }

        Spacer(Modifier.height(12.dp))

        Text(
            text = title,
            style = Bayaan.type.style(
                titleSizeSp,
                FontWeight.Bold,
                letterSpacing = if (strings.allowsLetterSpacing) (-0.3).sp else 0.sp,
            ),
            color = colors.text,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )

        Spacer(Modifier.height(titleBottomGap))

        Text(
            text = subtitle,
            style = Bayaan.type.style(subtitleSizeSp, FontWeight.Normal),
            color = subtitleColor,
            textAlign = TextAlign.Center,
        )

        if (showPlaybackActions) {
            Spacer(Modifier.height(22.dp))
            // Visual LTR order preserved for audio transport buttons even in Arabic RTL (`forceLTR`).
            // The menu opened from the row is not part of it and keeps the page's direction.
            val pageDirection = LocalLayoutDirection.current
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (optionsActions.isNotEmpty()) {
                        Box(
                            modifier = Modifier
                                .size(42.dp)
                                .clip(RoundedCornerShape(12.dp))
                                .background(colors.textSecondary(0.08f)),
                            contentAlignment = Alignment.Center,
                        ) {
                            CompositionLocalProvider(LocalLayoutDirection provides pageDirection) {
                                CollectionOptionsTrigger(
                                    title = optionsTitle,
                                    subtitle = optionsSubtitle,
                                    actions = optionsActions,
                                    iconTint = colors.text,
                                    iconSize = 20.dp,
                                    contentDescription = strings.format(
                                        key = "player:queue.moreFor",
                                        params = mapOf("title" to optionsTitle),
                                        fallback = "More options for $optionsTitle",
                                    ),
                                )
                            }
                        }
                    }

                    if (onPlayAll != null) {
                        Box(
                            modifier = Modifier
                                .size(42.dp)
                                .clip(RoundedCornerShape(12.dp))
                                .background(colors.text)
                                .alpha(if (playbackEnabled) 1f else 0.4f)
                                .clickable(enabled = playbackEnabled, role = Role.Button, onClick = onPlayAll),
                            contentAlignment = Alignment.Center,
                        ) {
                            BayaanIconImage(
                                icon = BayaanIcon.Play,
                                contentDescription = strings.get("common:actions.play", "Play"),
                                tint = colors.background,
                                modifier = Modifier
                                    .padding(start = 4.dp)
                                    .size(16.dp),
                            )
                        }
                    }

                    if (onShuffle != null) {
                        Box(
                            modifier = Modifier
                                .size(42.dp)
                                .clip(RoundedCornerShape(12.dp))
                                .background(colors.textSecondary(0.08f))
                                .alpha(if (playbackEnabled) 1f else 0.4f)
                                .clickable(enabled = playbackEnabled, role = Role.Button, onClick = onShuffle),
                            contentAlignment = Alignment.Center,
                        ) {
                            BayaanIconImage(
                                icon = BayaanIcon.Shuffle,
                                contentDescription = strings.get("common:actions.shuffle", "Shuffle"),
                                tint = colors.text,
                                modifier = Modifier.size(20.dp),
                            )
                        }
                    }
                }
            }
        }
    }
}

/** Full-width `+` action bar matching `addBar` / `createBar` (`text @ 6%`, `12.dp` radius). */
@Composable
fun CollectionActionBar(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val shape = RoundedCornerShape(12.dp)
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp)
            .clip(shape)
            .background(colors.text(0.06f), shape)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(vertical = 12.dp, horizontal = 16.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        BayaanIconImage(
            icon = BayaanIcon.Plus,
            contentDescription = null,
            tint = colors.textSecondary,
            modifier = Modifier.size(16.dp),
        )
        Text(
            text = label,
            style = Bayaan.type.style(13f, FontWeight.SemiBold),
            color = colors.textSecondary,
        )
    }
}

/** Centered empty state matching `bookmarks.tsx` / `playlists.tsx` / `downloads.tsx`. */
@Composable
fun CollectionEmptyState(
    title: String,
    subtitle: String,
    icon: @Composable () -> Unit,
    modifier: Modifier = Modifier,
    actionLabel: String? = null,
    onAction: (() -> Unit)? = null,
) {
    val colors = Bayaan.colors
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 32.dp, vertical = 48.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Box(modifier = Modifier.padding(bottom = 16.dp)) {
            icon()
        }
        Text(
            text = title,
            style = Bayaan.type.style(17f, FontWeight.Bold),
            color = colors.text,
            textAlign = TextAlign.Center,
        )
        Spacer(Modifier.height(8.dp))
        Text(
            text = subtitle,
            style = Bayaan.type.style(13f, FontWeight.Normal),
            color = colors.textSecondary,
            textAlign = TextAlign.Center,
        )
        if (!actionLabel.isNullOrBlank() && onAction != null) {
            Spacer(Modifier.height(20.dp))
            val shape = RoundedCornerShape(12.dp)
            Row(
                modifier = Modifier
                    .clip(shape)
                    .background(colors.text(0.06f), shape)
                    .clickable(role = Role.Button, onClick = onAction)
                    .padding(horizontal = 28.dp, vertical = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Plus,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(16.dp),
                )
                Text(
                    text = actionLabel,
                    style = Bayaan.type.style(13f, FontWeight.SemiBold),
                    color = colors.textSecondary,
                )
            }
        }
    }
}

/**
 * Lazy item that centres the [content] of an empty list in the space below the top bar, under an
 * optional [header]. It is as high as the list, or higher when a small window needs scrolling.
 */
internal fun LazyListScope.collectionEmptyItem(
    key: String,
    header: (@Composable () -> Unit)? = null,
    content: @Composable () -> Unit,
) {
    item(key = key) {
        Layout(
            content = {
                Spacer(Modifier.fillParentMaxHeight())
                Column(
                    modifier = Modifier
                        .statusBarsPadding()
                        .padding(top = CollectionTopBarHeight),
                    verticalArrangement = Arrangement.SpaceBetween,
                ) {
                    Box { header?.invoke() }
                    Box { content() }
                    Spacer(Modifier)
                }
            },
        ) { (list, body), constraints ->
            val listHeight = list.measure(constraints).height
            val placeable = body.measure(constraints.copy(minHeight = listHeight))
            layout(placeable.width, placeable.height) { placeable.place(0, 0) }
        }
    }
}

/** Height kept free for [CollectionTopBar] below the status bar. */
private val CollectionTopBarHeight = 56.dp
