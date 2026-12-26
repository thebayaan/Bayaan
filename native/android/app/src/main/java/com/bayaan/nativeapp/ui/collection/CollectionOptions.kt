package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanModalSheet
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.components.rememberIsTabletSheet
import com.bayaan.nativeapp.ui.components.skipLayoutWithoutRoom
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.DialogSystemBarsAsBelow
import com.bayaan.nativeapp.ui.theme.windowDp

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
    val isTablet = rememberIsTabletSheet()
    val colors = Bayaan.colors
    if (isTablet) {
        Dialog(
            onDismissRequest = onDismiss,
            // The dialog fills the window so that the card can move above the keyboard.
            properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
        ) {
            DialogSystemBarsAsBelow()
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .pointerInput(onDismiss) { detectTapGestures { onDismiss() } }
                    .safeDrawingPadding()
                    .skipLayoutWithoutRoom(),
                contentAlignment = Alignment.Center,
            ) {
                Surface(
                    modifier = Modifier
                        .padding(24.dp)
                        .widthIn(max = windowDp(560f))
                        .heightIn(max = windowDp(760f))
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
    val label = contentDescription
        ?: LocalBayaanStrings.current.format(
            key = "player:queue.moreFor",
            params = mapOf("title" to title),
            fallback = "More options for $title",
        )
    var showDropdown by remember { mutableStateOf(false) }
    var showSheet by remember { mutableStateOf(false) }

    Box(modifier = modifier, contentAlignment = Alignment.Center) {
        Box(
            modifier = Modifier
                .width(buttonWidth)
                .height(buttonHeight)
                .clip(RoundedCornerShape(10.dp))
                .semantics { this.contentDescription = label }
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
                    contentDescription = null,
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
        // A long menu does not fit on a small phone or with large text.
        Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState())) {
            CollectionOptionsCard(
                actions = actions,
                onActionExecuted = onDismiss,
            )
        }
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
