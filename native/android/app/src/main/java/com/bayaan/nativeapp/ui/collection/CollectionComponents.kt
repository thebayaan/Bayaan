package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import coil.compose.SubcomposeAsyncImage
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanModalSheet
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.reciters.LocalReciterSyncImageLoad
import com.bayaan.nativeapp.ui.reciters.ReciterPortraitAssets
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.NowPlayingBars
import com.bayaan.nativeapp.ui.surahs.activeSurahTitleStyle
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Single menu / sheet action entry matching `CollectionOptionsPayload` in `develop-ref`. */
@Immutable
data class CollectionOptionAction(
    val label: String,
    val icon: BayaanIcon? = null,
    val vectorIcon: ImageVector? = null,
    val destructive: Boolean = false,
    val enabled: Boolean = true,
    val checked: Boolean = false,
    val onClick: () -> Unit,
)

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
    maxWidth: Dp = 720.dp,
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
 * Adaptive Android sheet matching `AdaptiveActionSheet.tsx`:
 * - Phone: Material 3 `ModalBottomSheet` (`BayaanModalSheet`, `20.dp` top corners, solid background).
 * - Tablet: Centered elevated card dialog (`maxWidth = 560.dp`, `maxHeight = 760.dp`, `20.dp` radius).
 */
@Composable
fun CollectionAdaptiveSheet(
    onDismiss: () -> Unit,
    title: String? = null,
    subtitle: String? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val isTablet = isCollectionTablet()
    val colors = Bayaan.colors
    if (isTablet) {
        Dialog(
            onDismissRequest = onDismiss,
            // The dialog fills the window so that the card can move above the keyboard.
            properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .pointerInput(onDismiss) { detectTapGestures { onDismiss() } }
                    .safeDrawingPadding(),
                contentAlignment = Alignment.Center,
            ) {
                Surface(
                    modifier = Modifier
                        .padding(24.dp)
                        .widthIn(max = 560.dp)
                        .heightIn(max = 760.dp)
                        .fillMaxWidth()
                        .pointerInput(Unit) { detectTapGestures {} },
                    shape = RoundedCornerShape(20.dp),
                    color = colors.background,
                    border = BorderStroke(1.dp, colors.text(0.08f)),
                    shadowElevation = 12.dp,
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 20.dp)
                            .padding(top = 18.dp, bottom = 20.dp),
                    ) {
                        if (title != null) {
                            Text(
                                text = title,
                                style = Bayaan.type.style(18f, FontWeight.Bold),
                                color = colors.text,
                                textAlign = TextAlign.Center,
                                modifier = Modifier.fillMaxWidth(),
                            )
                            if (!subtitle.isNullOrBlank()) {
                                Spacer(Modifier.height(4.dp))
                                Text(
                                    text = subtitle,
                                    style = Bayaan.type.style(12.5f, FontWeight.Normal),
                                    color = colors.textSecondary,
                                    textAlign = TextAlign.Center,
                                    modifier = Modifier.fillMaxWidth(),
                                )
                            }
                            Spacer(Modifier.height(14.dp))
                        }
                        content()
                    }
                }
            }
        }
    } else {
        BayaanModalSheet(
            onDismiss = onDismiss,
            title = null,
        ) {
            if (title != null) {
                Text(
                    text = title,
                    style = Bayaan.type.style(18f, FontWeight.Bold),
                    color = colors.text,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth(),
                )
                if (!subtitle.isNullOrBlank()) {
                    Spacer(Modifier.height(4.dp))
                    Text(
                        text = subtitle,
                        style = Bayaan.type.style(12.5f, FontWeight.Normal),
                        color = colors.textSecondary,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
                Spacer(Modifier.height(14.dp))
            }
            content()
        }
    }
}

/**
 * Exact Android Phone vs Tablet options menu parity (`OptionsMenu.tsx:19-26`):
 * - Tablet tap `•••` opens a Material 3 [DropdownMenu] anchored to the trigger button.
 * - Phone tap `•••` opens [CollectionAdaptiveSheet] (`ModalBottomSheet`).
 */
@Composable
fun CollectionOptionsTrigger(
    title: String,
    subtitle: String? = null,
    actions: List<CollectionOptionAction>,
    modifier: Modifier = Modifier,
    iconTint: Color = Bayaan.colors.textSecondary,
    iconSize: Dp = 18.dp,
    contentDescription: String? = null,
    buttonWidth: Dp = 40.dp,
    buttonHeight: Dp = 40.dp,
    /** Drawn instead of the dots; the tap target and the menu stay the same. */
    indicator: (@Composable () -> Unit)? = null,
) {
    val isTablet = isCollectionTablet()
    val colors = Bayaan.colors
    var showDropdown by remember { mutableStateOf(false) }
    var showSheet by remember { mutableStateOf(false) }

    Box(modifier = modifier, contentAlignment = Alignment.Center) {
        Box(
            modifier = Modifier
                .width(buttonWidth)
                .height(buttonHeight)
                .clip(RoundedCornerShape(10.dp))
                .clickable(role = Role.Button) {
                    if (isTablet) showDropdown = true else showSheet = true
                },
            contentAlignment = Alignment.Center,
        ) {
            if (indicator != null) {
                indicator()
            } else {
                BayaanIconImage(
                    icon = BayaanIcon.MoreHorizontal,
                    contentDescription = contentDescription,
                    tint = iconTint,
                    modifier = Modifier.size(iconSize),
                )
            }
        }

        if (isTablet) {
            DropdownMenu(
                expanded = showDropdown,
                onDismissRequest = { showDropdown = false },
                containerColor = colors.background,
            ) {
                actions.forEachIndexed { idx, action ->
                    if (idx > 0 && action.destructive && !actions[idx - 1].destructive) {
                        HorizontalDivider(color = colors.text(0.08f))
                    }
                    val ink = when {
                        !action.enabled -> colors.textSecondary.copy(alpha = 0.4f)
                        action.destructive -> colors.error
                        else -> colors.text
                    }
                    DropdownMenuItem(
                        enabled = action.enabled,
                        text = {
                            Text(
                                text = action.label,
                                style = Bayaan.type.style(14f, FontWeight.SemiBold),
                                color = ink,
                            )
                        },
                        leadingIcon = {
                            OptionActionLeadingIcon(action = action, tint = ink, size = 18.dp)
                        },
                        trailingIcon = if (action.checked) {
                            {
                                BayaanIconImage(
                                    icon = BayaanIcon.Check,
                                    contentDescription = null,
                                    tint = colors.text,
                                    modifier = Modifier.size(16.dp),
                                )
                            }
                        } else {
                            null
                        },
                        onClick = {
                            showDropdown = false
                            action.onClick()
                        },
                    )
                }
            }
        }
    }

    if (showSheet) {
        CollectionOptionsSheet(
            title = title,
            subtitle = subtitle,
            actions = actions,
            onDismiss = { showSheet = false },
        )
    }
}

/** Shared grouped card options sheet (used by Phone tap `•••` AND Tablet long-press). */
@Composable
fun CollectionOptionsSheet(
    title: String,
    subtitle: String? = null,
    actions: List<CollectionOptionAction>,
    onDismiss: () -> Unit,
) {
    CollectionAdaptiveSheet(
        onDismiss = onDismiss,
        title = title,
        subtitle = subtitle,
    ) {
        CollectionOptionsCard(
            actions = actions,
            onActionExecuted = onDismiss,
        )
    }
}

/** Grouped options card matching `AddToCollectionSheet.tsx` & `HomeCardOptionsSheet`. */
@Composable
fun CollectionOptionsCard(
    actions: List<CollectionOptionAction>,
    onActionExecuted: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val shape = RoundedCornerShape(12.dp)
    Column(
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.text(0.04f), shape)
            .border(1.dp, colors.text(0.06f), shape),
    ) {
        actions.forEachIndexed { idx, action ->
            if (idx > 0) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 14.dp)
                        .height(1.dp)
                        .background(colors.text(0.06f)),
                )
            }
            val ink = when {
                !action.enabled -> colors.textSecondary.copy(alpha = 0.4f)
                action.destructive -> colors.error
                else -> colors.text
            }
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(enabled = action.enabled, role = Role.Button) {
                        onActionExecuted()
                        action.onClick()
                    }
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                OptionActionLeadingIcon(action = action, tint = ink, size = 18.dp)
                Text(
                    text = action.label,
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                    color = ink,
                    modifier = Modifier.weight(1f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (action.checked) {
                    BayaanIconImage(
                        icon = BayaanIcon.Check,
                        contentDescription = null,
                        tint = colors.text,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun OptionActionLeadingIcon(
    action: CollectionOptionAction,
    tint: Color,
    size: Dp,
) {
    when {
        action.icon != null -> BayaanIconImage(
            icon = action.icon,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(size),
        )
        action.vectorIcon != null -> Icon(
            imageVector = action.vectorIcon,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(size),
        )
    }
}

/** Native Android Material 3 destructive confirmation dialog (`confirmDestructive.ts:51`). */
@Composable
fun CollectionDestructiveDialog(
    title: String,
    message: String,
    confirmLabel: String,
    cancelLabel: String,
    onDismiss: () -> Unit,
    onConfirm: () -> Unit,
) {
    val colors = Bayaan.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = colors.background,
        titleContentColor = colors.text,
        textContentColor = colors.textSecondary,
        title = {
            Text(
                text = title,
                style = Bayaan.type.style(17f, FontWeight.Bold),
                color = colors.text,
            )
        },
        text = {
            Text(
                text = message,
                style = Bayaan.type.style(14f, FontWeight.Normal, lineHeight = 20f),
                color = colors.textSecondary,
            )
        },
        confirmButton = {
            TextButton(onClick = {
                onDismiss()
                onConfirm()
            }) {
                Text(
                    text = confirmLabel,
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                    color = colors.error,
                )
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(
                    text = cancelLabel,
                    style = Bayaan.type.style(14f, FontWeight.Medium),
                    color = colors.textSecondary,
                )
            }
        },
    )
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
            Spacer(Modifier.height(14.dp))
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

/**
 * Shared ornate verse card shell matching `BookmarkItem.tsx` & `NoteItem.tsx`:
 * - `20.dp` radius, `theme.colors.card`, `1.dp` border `textSecondary @ 15%`
 * - Top bar (`textSecondary @ 5%`) with localized verse pill, non-Hafs rewayah pill,
 *   hairlines flanking `22sp` `SurahNames` calligraphy glyph, and `•••` options menu
 * - Arabic verse text in bundled Quran reading font (RTL) with optional highlight tint wash
 * - Optional italic note preview footer separated by a hairline divider
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun CollectionVerseCard(
    surahNumber: Int,
    verseRefLabel: String,
    rewayahId: FfiRewayahId,
    rewayahShortLabel: String,
    arabicPreview: String,
    optionsTitle: String,
    optionsSubtitle: String,
    optionsActions: List<CollectionOptionAction>,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    highlightWashColor: Color? = null,
    notePreview: String? = null,
    maxArabicLines: Int = Int.MAX_VALUE,
    surahGlyphFont: FontFamily = rememberSurahNamesGlyphFontFamily(),
    arabicReadingFont: FontFamily = rememberCollectionPreviewFont(rewayahId),
) {
    val colors = Bayaan.colors
    val haptics = LocalHapticFeedback.current
    val accentColor = colors.textSecondary
    val shape = RoundedCornerShape(20.dp)
    val surahGlyph = remember(surahNumber) { collectionSurahGlyph(surahNumber) }
    var showLongPressSheet by remember { mutableStateOf(false) }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 6.dp)
            .clip(shape)
            .background(colors.card, shape)
            .border(1.dp, accentColor.copy(alpha = 0.15f), shape)
            .combinedClickable(
                role = Role.Button,
                onClick = onClick,
                onLongClick = {
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    showLongPressSheet = true
                },
            ),
    ) {
        // Top bar: verse pill + optional non-Hafs rewayah pill + hairlines + SurahNames glyph + options
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(accentColor.copy(alpha = 0.05f))
                .padding(start = 14.dp, end = 4.dp, top = 8.dp, bottom = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(6.dp))
                    .background(accentColor.copy(alpha = 0.10f))
                    .padding(horizontal = 6.dp, vertical = 3.dp),
            ) {
                Text(
                    text = verseRefLabel,
                    style = Bayaan.type.style(12f, FontWeight.Medium),
                    color = accentColor,
                    maxLines = 1,
                )
            }

            if (rewayahId != FfiRewayahId.HAFS && rewayahShortLabel.isNotBlank()) {
                Spacer(Modifier.width(6.dp))
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .background(accentColor.copy(alpha = 0.08f))
                        .padding(horizontal = 6.dp, vertical = 3.dp),
                ) {
                    Text(
                        text = rewayahShortLabel,
                        style = Bayaan.type.style(10.5f, FontWeight.Medium),
                        color = accentColor,
                        maxLines = 1,
                    )
                }
            }

            Box(
                modifier = Modifier
                    .weight(1f)
                    .padding(horizontal = 10.dp)
                    .height(1.dp)
                    .background(accentColor.copy(alpha = 0.20f)),
            )

            if (surahGlyph.isNotEmpty()) {
                Text(
                    text = surahGlyph,
                    fontFamily = surahGlyphFont,
                    fontSize = 22.sp,
                    color = accentColor,
                    maxLines = 1,
                )
            }

            Box(
                modifier = Modifier
                    .weight(1f)
                    .padding(horizontal = 10.dp)
                    .height(1.dp)
                    .background(accentColor.copy(alpha = 0.20f)),
            )

            CollectionOptionsTrigger(
                title = optionsTitle,
                subtitle = optionsSubtitle,
                actions = optionsActions,
                iconTint = accentColor,
                iconSize = 18.dp,
                buttonWidth = 42.dp,
                buttonHeight = 28.dp,
            )
        }

        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(1.dp)
                .background(accentColor.copy(alpha = 0.10f)),
        )

        // Arabic verse preview (`BookmarkItem.tsx` / `CollectionVersePreview.tsx`: 22sp, trimmed lineHeight, full verse)
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .then(
                    if (highlightWashColor != null) {
                        Modifier.background(highlightWashColor)
                    } else {
                        Modifier
                    },
                )
                .padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 18.dp),
        ) {
            CollectionArabicPreview(
                text = arabicPreview.ifBlank { optionsTitle },
                font = arabicReadingFont,
                maxLines = maxArabicLines,
            )
        }

        // Optional Note preview footer
        if (!notePreview.isNullOrBlank()) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp)
                    .padding(bottom = 16.dp),
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(1.dp)
                        .background(accentColor.copy(alpha = 0.10f)),
                )
                Spacer(Modifier.height(10.dp))
                Text(
                    text = notePreview,
                    style = Bayaan.type.style(13f, FontWeight.Normal, lineHeight = 20f).copy(
                        fontStyle = FontStyle.Italic,
                    ),
                    color = accentColor,
                    textAlign = TextAlign.Center,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }
    }

    if (showLongPressSheet) {
        CollectionOptionsSheet(
            title = optionsTitle,
            subtitle = optionsSubtitle,
            actions = optionsActions,
            onDismiss = { showLongPressSheet = false },
        )
    }
}

/**
 * Neutral reciter portrait matching `develop-ref/components/ui/ReciterImage.tsx`:
 * - Immediately paints bundled local headshot (`reciter-images/`) when staged so offline mode and
 *   Roborazzi snapshots render crisp portraits with zero flash
 * - Falls back to Coil portrait photo when a valid HTTP(S) URL is present
 * - Falls back cleanly to a monochrome card tile with `CollectionProfileIconOutline`
 *   (strictly ZERO rainbow monogram gradients).
 */
@Composable
fun CollectionReciterImage(
    imageUrl: String?,
    contentDescription: String?,
    size: Dp,
    cornerRadius: Dp = 10.dp,
    iconSize: Dp = (size.value * 0.4f).dp,
    modifier: Modifier = Modifier,
    reciterLookupName: String? = null,
) {
    val context = LocalContext.current
    val colors = Bayaan.colors
    val shape = RoundedCornerShape(cornerRadius)
    val placeholderBg = if (colors.isDark) colors.text(0.08f) else colors.text(0.06f)
    val placeholderTint = colors.textSecondary(0.55f)
    val portrait = rememberLocalPortrait(reciterLookupName, contentDescription)
    val localBitmap = portrait.bitmap
    val validUrl = remember(imageUrl) {
        imageUrl?.trim()?.takeIf { url ->
            url.startsWith("https://", ignoreCase = true) || url.startsWith("http://", ignoreCase = true)
        }
    }

    Box(
        modifier = modifier
            .size(size)
            .clip(shape)
            .background(placeholderBg, shape),
        contentAlignment = Alignment.Center,
    ) {
        if (localBitmap != null) {
            Image(
                bitmap = localBitmap,
                contentDescription = contentDescription,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .fillMaxSize()
                    .testTag("collection_local_portrait"),
            )
        } else if (validUrl != null && portrait.isResolved) {
            // Not before the bundled portrait is known to be missing: it needs no network.
            SubcomposeAsyncImage(
                model = validUrl,
                contentDescription = contentDescription,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
                loading = {
                    Icon(
                        imageVector = CollectionProfileIconOutline,
                        contentDescription = null,
                        tint = placeholderTint,
                        modifier = Modifier.size(iconSize),
                    )
                },
                error = {
                    Icon(
                        imageVector = CollectionProfileIconOutline,
                        contentDescription = null,
                        tint = placeholderTint,
                        modifier = Modifier.size(iconSize),
                    )
                },
            )
        } else {
            Icon(
                imageVector = CollectionProfileIconOutline,
                contentDescription = contentDescription,
                tint = placeholderTint,
                modifier = Modifier.size(iconSize),
            )
        }
    }
}

/** A reciter's bundled portrait; [isResolved] once it is known whether there is one. */
private data class LocalPortrait(val bitmap: ImageBitmap?, val isResolved: Boolean)

/** Indexes and decodes off the main thread, except in snapshot tests ([LocalReciterSyncImageLoad]). */
@Composable
private fun rememberLocalPortrait(lookupName: String?, displayName: String?): LocalPortrait {
    val context = LocalContext.current
    if (LocalReciterSyncImageLoad.current) {
        return remember(context, lookupName, displayName) {
            LocalPortrait(ReciterPortraitAssets.loadLocalBitmap(context, lookupName, displayName), true)
        }
    }
    var portrait by remember(lookupName, displayName) {
        val cached = ReciterPortraitAssets.cachedLocalBitmap(lookupName, displayName)
        mutableStateOf(LocalPortrait(cached, cached != null))
    }
    LaunchedEffect(context, lookupName, displayName) {
        if (!portrait.isResolved) {
            withContext(Dispatchers.Main.immediate) {
                val loaded = withContext(Dispatchers.IO) {
                    ReciterPortraitAssets.loadLocalBitmap(context, lookupName, displayName)
                }
                portrait = LocalPortrait(loaded, true)
            }
        }
    }
    return portrait
}

internal val CollectionTabletRowShape = RoundedCornerShape(12.dp)

/** Page margin around track rows on tablets (`ipad-standards.md` section 5.2); 0 on phones. */
@Composable
internal fun collectionRowTabletInset(): Dp = when {
    !isCollectionTablet() -> 0.dp
    LocalConfiguration.current.screenWidthDp >= 900 -> 32.dp
    else -> 24.dp
}

/**
 * Exact `TrackItem.tsx` row layout for Loved Surahs, Playlist Detail, and Single Downloads:
 * `colors.card` background, `50.dp` `10.dp`-radius neutral reciter portrait, `14sp` SemiBold
 * numbered surah title + inline `16sp` `SurahNames` glyph (LTR only), `12sp` reciter name,
 * `10sp` rewayah label, monochrome downloaded badge, and `•••` options trigger.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun CollectionTrackRow(
    surahNumber: Int,
    title: String,
    reciterName: String,
    artworkUrl: String?,
    rewayahLabel: String?,
    isDownloaded: Boolean,
    optionsTitle: String,
    optionsSubtitle: String,
    optionsActions: List<CollectionOptionAction>,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    leadingSlot: (@Composable () -> Unit)? = null,
    surahGlyphFont: FontFamily = rememberSurahNamesGlyphFontFamily(),
    showSurahNumberPrefix: Boolean = true,
    reciterLookupName: String? = null,
    tabletInset: Dp = collectionRowTabletInset(),
    /** The player is on this row's recitation. */
    isCurrent: Boolean = false,
    isPlaying: Boolean = false,
    nowPlayingPalette: List<String> = emptyList(),
    /** How far its running download is, 0..1; null when none is. */
    downloadProgress: Float? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val haptics = LocalHapticFeedback.current
    val surahGlyph = remember(surahNumber) { collectionSurahGlyph(surahNumber) }
    var showLongPressSheet by remember { mutableStateOf(false) }
    val displayTitle = remember(surahNumber, title, showSurahNumberPrefix, strings.language) {
        if (showSurahNumberPrefix && surahNumber in 1..114) {
            val prefix = "${strings.formatNumber(surahNumber)}. "
            if (title.startsWith(prefix)) title else "$prefix$title"
        } else {
            title
        }
    }

    val nowPlayingState = strings.get("player:queue.nowPlaying", "Now Playing")
    Row(
        modifier = modifier
            .fillMaxWidth()
            .then(
                if (isCollectionTablet()) {
                    Modifier.padding(horizontal = tabletInset).clip(CollectionTabletRowShape)
                } else {
                    Modifier
                },
            )
            .background(colors.card)
            .then(
                if (isCurrent) Modifier.semantics { stateDescription = nowPlayingState } else Modifier,
            )
            .combinedClickable(
                role = Role.Button,
                onClick = onClick,
                onLongClick = {
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    showLongPressSheet = true
                },
            )
            .padding(horizontal = 18.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (leadingSlot != null) {
            leadingSlot()
            Spacer(Modifier.width(8.dp))
        }

        CollectionReciterImage(
            imageUrl = artworkUrl,
            contentDescription = reciterName.ifBlank { title },
            size = 50.dp,
            cornerRadius = 10.dp,
            iconSize = 20.dp,
            reciterLookupName = reciterLookupName,
        )

        Spacer(Modifier.width(12.dp))

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                val titleStyle = Bayaan.type.style(14f, FontWeight.SemiBold)
                Text(
                    text = displayTitle,
                    // The playing row's title takes the surah's own gradient (`GradientText`).
                    style = if (isCurrent) {
                        activeSurahTitleStyle(titleStyle, surahNumber.coerceIn(1, 114))
                    } else {
                        titleStyle
                    },
                    color = if (isCurrent) Color.Unspecified else colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (!strings.isRtl && surahGlyph.isNotEmpty()) {
                    Text(
                        text = surahGlyph,
                        fontFamily = surahGlyphFont,
                        fontSize = 16.sp,
                        color = colors.text,
                        maxLines = 1,
                    )
                }
            }

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                if (downloadProgress != null) {
                    val ring = Modifier
                        .size(13.dp)
                        .testTag("track_download_progress")
                    if (downloadProgress > 0f) {
                        CircularProgressIndicator(
                            progress = { downloadProgress },
                            modifier = ring,
                            color = colors.textSecondary,
                            trackColor = colors.text(0.08f),
                            strokeWidth = 1.5.dp,
                        )
                    } else {
                        CircularProgressIndicator(
                            modifier = ring,
                            color = colors.textSecondary,
                            strokeWidth = 1.5.dp,
                        )
                    }
                } else if (isDownloaded) {
                    Icon(
                        imageVector = A5FeatherIcons.ArrowDownCircle,
                        contentDescription = null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(13.dp),
                    )
                }
                Text(
                    text = reciterName,
                    style = Bayaan.type.style(12f, FontWeight.Normal),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }

            if (!rewayahLabel.isNullOrBlank()) {
                Text(
                    text = rewayahLabel,
                    style = Bayaan.type.style(10f, FontWeight.Normal),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        Spacer(Modifier.width(8.dp))

        CollectionOptionsTrigger(
            title = optionsTitle,
            subtitle = optionsSubtitle,
            actions = optionsActions,
            iconTint = colors.text,
            iconSize = 18.dp,
            indicator = if (isCurrent) {
                { CollectionNowPlayingBars(isPlaying, nowPlayingPalette) }
            } else {
                null
            },
        )
    }

    if (showLongPressSheet) {
        CollectionOptionsSheet(
            title = optionsTitle,
            subtitle = optionsSubtitle,
            actions = optionsActions,
            onDismiss = { showLongPressSheet = false },
        )
    }
}

/** The equalizer in the options button of the playing row. */
@Composable
internal fun CollectionNowPlayingBars(isPlaying: Boolean, paletteHexColors: List<String>) {
    NowPlayingBars(
        isPlaying = isPlaying,
        paletteHexColors = paletteHexColors,
        modifier = Modifier.testTag("collection_now_playing"),
        barWidth = 2.dp,
        maxHeight = 14.dp,
        gap = 1.2.dp,
    )
}

/**
 * `AddToCollectionSheet.tsx` parity sheet:
 * - Upload Recitation
 * - Create New Playlist
 * - Add Favorite Reciter
 */
@Composable
fun AddToCollectionSheet(
    onDismiss: () -> Unit,
    onUploadRecitation: () -> Unit,
    onCreatePlaylist: () -> Unit,
    onAddFavoriteReciter: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val actions = listOf(
        CollectionOptionAction(
            label = strings.get("sheets:addToCollection.uploadRecitation", "Upload Recitation"),
            icon = BayaanIcon.Microphone,
            onClick = onUploadRecitation,
        ),
        CollectionOptionAction(
            label = strings.get("sheets:addToCollection.createPlaylist", "Create New Playlist"),
            icon = BayaanIcon.Playlist,
            onClick = onCreatePlaylist,
        ),
        CollectionOptionAction(
            label = strings.get("sheets:addToCollection.addFavoriteReciter", "Add Favorite Reciter"),
            icon = BayaanIcon.Star,
            onClick = onAddFavoriteReciter,
        ),
    )
    CollectionAdaptiveSheet(
        onDismiss = onDismiss,
        title = strings.get("sheets:addToCollection.title", "Add to Collection"),
    ) {
        CollectionOptionsCard(actions = actions, onActionExecuted = onDismiss)
    }
}

/** Exact `Icons.tsx:147-161` ProfileIcon (filled) for Reciters category & hero headers. */
val CollectionProfileIconFilled: ImageVector by lazy {
    ImageVector.Builder(
        name = "CollectionProfileIconFilled",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(fill = SolidColor(Color.Black)) {
            moveTo(4f, 18f)
            curveTo(4f, 15.7908f, 5.79086f, 14f, 8f, 14f)
            horizontalLineTo(16f)
            curveTo(18.2091f, 14f, 20f, 15.7908f, 20f, 18f)
            verticalLineTo(18f)
            curveTo(20f, 19.1045f, 19.1046f, 20f, 18f, 20f)
            horizontalLineTo(6f)
            curveTo(4.89543f, 20f, 4f, 19.1045f, 4f, 18f)
            close()
        }
        path(fill = SolidColor(Color.Black)) {
            moveTo(15f, 7f)
            arcTo(3f, 3f, 0f, isMoreThanHalf = true, isPositiveArc = true, 9f, 7f)
            arcTo(3f, 3f, 0f, isMoreThanHalf = true, isPositiveArc = true, 15f, 7f)
            close()
        }
    }.build()
}

/** Exact `Icons.tsx:147-161` ProfileIcon (outline) for `ReciterImage` neutral placeholders. */
val CollectionProfileIconOutline: ImageVector by lazy {
    ImageVector.Builder(
        name = "CollectionProfileIconOutline",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 1.6f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(4f, 18f)
            curveTo(4f, 15.7908f, 5.79086f, 14f, 8f, 14f)
            horizontalLineTo(16f)
            curveTo(18.2091f, 14f, 20f, 15.7908f, 20f, 18f)
            verticalLineTo(18f)
            curveTo(20f, 19.1045f, 19.1046f, 20f, 18f, 20f)
            horizontalLineTo(6f)
            curveTo(4.89543f, 20f, 4f, 19.1045f, 4f, 18f)
            close()
        }
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 1.6f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(15f, 7f)
            arcTo(3f, 3f, 0f, isMoreThanHalf = true, isPositiveArc = true, 9f, 7f)
            arcTo(3f, 3f, 0f, isMoreThanHalf = true, isPositiveArc = true, 15f, 7f)
            close()
        }
    }.build()
}

/** Renders the canonical icon for each of the 7 `origin/develop` Collection categories. */
@Composable
fun CollectionCategoryIcon(
    category: CollectionCategoryId,
    tint: Color = category.tintColor,
    size: Dp = 22.dp,
) {
    when (category) {
        CollectionCategoryId.PLAYLISTS -> BayaanIconImage(
            icon = BayaanIcon.Playlist,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(size),
        )
        CollectionCategoryId.RECITERS -> Icon(
            imageVector = CollectionProfileIconFilled,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(size),
        )
        CollectionCategoryId.DOWNLOADS -> BayaanIconImage(
            icon = BayaanIcon.Download,
            contentDescription = null,
            tint = tint,
            filled = true,
            modifier = Modifier.size(size),
        )
        CollectionCategoryId.LOVED -> BayaanIconImage(
            icon = BayaanIcon.Heart,
            contentDescription = null,
            tint = tint,
            filled = true,
            modifier = Modifier.size(size),
        )
        CollectionCategoryId.BOOKMARKS -> Icon(
            imageVector = BayaanMushafIcons.BookmarkOutline,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(size),
        )
        CollectionCategoryId.NOTES -> Icon(
            imageVector = BayaanMushafIcons.FileText,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(size),
        )
        CollectionCategoryId.UPLOADS -> BayaanIconImage(
            icon = BayaanIcon.Microphone,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(size),
        )
    }
}

/**
 * Source-compatible text input dialog retained for `ui/reciters/PlaylistPickerDialog.kt`
 * while styled with Bayaan's Manrope / IBM Plex Sans Arabic theme.
 */
@Composable
fun TextInputDialog(
    title: String,
    initial: String,
    confirmLabel: String,
    label: String,
    singleLine: Boolean = true,
    onDismiss: () -> Unit,
    onConfirm: (String) -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    var value by remember { mutableStateOf(initial) }
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = colors.background,
        title = { Text(title, style = Bayaan.type.style(17f, FontWeight.Bold), color = colors.text) },
        text = {
            OutlinedTextField(
                value = value,
                onValueChange = { value = it },
                label = { Text(label) },
                singleLine = singleLine,
                modifier = Modifier.fillMaxWidth(),
            )
        },
        confirmButton = {
            TextButton(
                onClick = { onConfirm(value) },
                enabled = value.isNotBlank(),
            ) { Text(confirmLabel) }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(strings.get("common:actions.cancel", "Cancel"))
            }
        },
    )
}

/** Exact `surah_names.ttf` PUA codepoint mapping matching `develop-ref/utils/surahGlyphMap.ts`. */
fun collectionSurahGlyph(surahId: Int): String = COLLECTION_SURAH_GLYPH_MAP[surahId].orEmpty()

private val COLLECTION_SURAH_GLYPH_MAP: Map<Int, String> = mapOf(
    1 to "\uE904", 2 to "\uE905", 3 to "\uE906", 4 to "\uE907", 5 to "\uE908",
    6 to "\uE90B", 7 to "\uE90C", 8 to "\uE90D", 9 to "\uE90E", 10 to "\uE90F",
    11 to "\uE910", 12 to "\uE911", 13 to "\uE912", 14 to "\uE913", 15 to "\uE914",
    16 to "\uE915", 17 to "\uE916", 18 to "\uE917", 19 to "\uE918", 20 to "\uE919",
    21 to "\uE91A", 22 to "\uE91B", 23 to "\uE91C", 24 to "\uE91D", 25 to "\uE91E",
    26 to "\uE91F", 27 to "\uE920", 28 to "\uE921", 29 to "\uE922", 30 to "\uE923",
    31 to "\uE924", 32 to "\uE925", 33 to "\uE926", 34 to "\uE92E", 35 to "\uE92F",
    36 to "\uE930", 37 to "\uE931", 38 to "\uE909", 39 to "\uE90A", 40 to "\uE927",
    41 to "\uE928", 42 to "\uE929", 43 to "\uE92A", 44 to "\uE92B", 45 to "\uE92C",
    46 to "\uE92D", 47 to "\uE932", 48 to "\uE902", 49 to "\uE933", 50 to "\uE934",
    51 to "\uE935", 52 to "\uE936", 53 to "\uE937", 54 to "\uE938", 55 to "\uE939",
    56 to "\uE93A", 57 to "\uE93B", 58 to "\uE93C", 59 to "\uE900", 60 to "\uE901",
    61 to "\uE941", 62 to "\uE942", 63 to "\uE943", 64 to "\uE944", 65 to "\uE945",
    66 to "\uE946", 67 to "\uE947", 68 to "\uE948", 69 to "\uE949", 70 to "\uE94A",
    71 to "\uE94B", 72 to "\uE94C", 73 to "\uE94D", 74 to "\uE94E", 75 to "\uE94F",
    76 to "\uE950", 77 to "\uE951", 78 to "\uE952", 79 to "\uE93D", 80 to "\uE93E",
    81 to "\uE93F", 82 to "\uE940", 83 to "\uE953", 84 to "\uE954", 85 to "\uE955",
    86 to "\uE956", 87 to "\uE957", 88 to "\uE958", 89 to "\uE959", 90 to "\uE95A",
    91 to "\uE95B", 92 to "\uE95C", 93 to "\uE95D", 94 to "\uE95E", 95 to "\uE95F",
    96 to "\uE960", 97 to "\uE961", 98 to "\uE962", 99 to "\uE963", 100 to "\uE964",
    101 to "\uE965", 102 to "\uE966", 103 to "\uE967", 104 to "\uE968", 105 to "\uE969",
    106 to "\uE96A", 107 to "\uE96B", 108 to "\uE96C", 109 to "\uE96D", 110 to "\uE96E",
    111 to "\uE96F", 112 to "\uE970", 113 to "\uE971", 114 to "\uE972",
)
