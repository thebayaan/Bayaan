package com.bayaan.nativeapp.ui.home

import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiHomeCardActionId
import com.bayaan.core.ffi.FfiHomeCardOptionsPlan
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan

internal val DESTRUCTIVE_RED = Color(0xFFFF4444)
private val DESTRUCTIVE_BG = Color(0x1AFF4444)

@Composable
private fun HomeCardActionIcon(
    spec: HomeCardActionIconSpec,
    tint: Color,
) {
    Box(
        modifier = Modifier.size(22.dp),
        contentAlignment = Alignment.Center,
    ) {
        when (spec) {
            is HomeCardActionIconSpec.Registry -> {
                BayaanIconImage(
                    icon = spec.icon,
                    contentDescription = null,
                    tint = tint,
                    filled = spec.filled,
                    modifier = Modifier
                        .size(spec.sizeDp)
                        .then(
                            if (spec.rotationDegrees != 0f) {
                                Modifier.rotate(spec.rotationDegrees)
                            } else {
                                Modifier
                            },
                        ),
                )
            }
            is HomeCardActionIconSpec.Vector -> {
                Icon(
                    imageVector = spec.imageVector,
                    contentDescription = null,
                    tint = tint,
                    modifier = Modifier.size(spec.sizeDp),
                )
            }
        }
    }
}

/**
 * Production `HomeCardOptionsSheet` (`develop-ref/components/sheets/HomeCardOptionsSheet.tsx`):
 * renders the exact Rust-resolved [FfiHomeCardOptionsPlan] with centered header (`18sp Bold` +
 * `13sp Medium` tertiary subtitle), grouped action card (`text @ 0.04` fill, `1dp text @ 0.06`
 * border, `12dp` radius, `14dp` inset dividers, monochrome `100%` `colors.text` icons), and a
 * separate red destructive card for `Remove from recents`.
 */
@Composable
internal fun HomeCardOptionsSheet(
    plan: FfiHomeCardOptionsPlan,
    request: HomeCardOptionsRequest,
    isTablet: Boolean,
    onAction: (FfiHomeCardActionId) -> Unit,
    onDismiss: () -> Unit,
) {
    HomeAdaptiveSheetContainer(
        isTablet = isTablet,
        onDismiss = onDismiss,
    ) {
        HomeCardOptionsSheetContent(
            plan = plan,
            request = request,
            onAction = { actionId ->
                onDismiss()
                onAction(actionId)
            },
        )
    }
}

/** Pure inner content of [HomeCardOptionsSheet], also directly snapshot-testable in Roborazzi. */
@Composable
internal fun HomeCardOptionsSheetContent(
    plan: FfiHomeCardOptionsPlan,
    request: HomeCardOptionsRequest,
    onAction: (FfiHomeCardActionId) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val primaryActions = remember(plan.actions) { plan.actions.filter { !it.destructive } }
    val destructiveActions = remember(plan.actions) { plan.actions.filter { it.destructive } }
    val cardShape = RoundedCornerShape(12.dp)

    val displayTitle = request.displaySurahName?.takeIf { it.isNotBlank() } ?: plan.title
    val displaySubtitle = if (request.displaySurahName != null) {
        request.displayReciterName
    } else {
        plan.subtitle
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .testTag("home_card_options_sheet"),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            text = displayTitle,
            style = Bayaan.type.style(18f, FontWeight.Bold),
            color = colors.text,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.fillMaxWidth(),
        )
        if (!displaySubtitle.isNullOrBlank()) {
            Spacer(modifier = Modifier.height(2.dp))
            Text(
                text = displaySubtitle,
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = colors.textTertiary,
                textAlign = TextAlign.Center,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.fillMaxWidth(),
            )
        }

        Spacer(modifier = Modifier.height(14.dp))

        if (primaryActions.isNotEmpty()) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(cardShape)
                    .background(colors.text(0.04f), cardShape)
                    .border(1.dp, colors.text(0.06f), cardShape),
            ) {
                primaryActions.forEachIndexed { index, action ->
                    val presentation = resolveHomeCardActionPresentation(
                        action = action,
                        isFavoriteReciter = request.input.isFavoriteReciter,
                        isLoved = request.input.isLoved,
                        strings = strings,
                    )
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(role = Role.Button) { onAction(action.id) }
                            .padding(horizontal = 14.dp, vertical = 11.dp)
                            .testTag("home_card_action_${action.id.name.lowercase()}"),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        HomeCardActionIcon(
                            spec = presentation.iconSpec,
                            tint = colors.text,
                        )
                        Text(
                            text = presentation.label,
                            style = Bayaan.type.style(14f, FontWeight.SemiBold),
                            color = colors.text,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                    }
                    if (index < primaryActions.lastIndex) {
                        HorizontalDivider(
                            thickness = 1.dp,
                            color = colors.text(0.06f),
                            modifier = Modifier.padding(horizontal = 14.dp),
                        )
                    }
                }
            }
        }

        if (destructiveActions.isNotEmpty()) {
            Spacer(modifier = Modifier.height(8.dp))
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 8.dp)
                    .clip(cardShape)
                    .background(DESTRUCTIVE_BG, cardShape),
            ) {
                destructiveActions.forEachIndexed { index, action ->
                    val presentation = resolveHomeCardActionPresentation(
                        action = action,
                        isFavoriteReciter = request.input.isFavoriteReciter,
                        isLoved = request.input.isLoved,
                        strings = strings,
                    )
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(role = Role.Button) { onAction(action.id) }
                            .padding(horizontal = 14.dp, vertical = 11.dp)
                            .testTag("home_card_action_${action.id.name.lowercase()}"),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        HomeCardActionIcon(
                            spec = presentation.iconSpec,
                            tint = DESTRUCTIVE_RED,
                        )
                        Text(
                            text = presentation.label,
                            style = Bayaan.type.style(14f, FontWeight.SemiBold),
                            color = DESTRUCTIVE_RED,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                    }
                    if (index < destructiveActions.lastIndex) {
                        HorizontalDivider(
                            thickness = 1.dp,
                            color = DESTRUCTIVE_RED.copy(alpha = 0.16f),
                            modifier = Modifier.padding(horizontal = 14.dp),
                        )
                    }
                }
            }
        }
    }
}

/**
 * `AdhkarSessionOptionsSheet` (`develop-ref/components/sheets/AdhkarSessionOptionsSheet.tsx`):
 * single destructive action card stopping the active Adhkar playback session with `x-circle`.
 */
@Composable
internal fun AdhkarSessionOptionsSheet(
    displayTitle: String,
    positionSubtitle: String,
    isTablet: Boolean,
    onStopSession: () -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val stopLabel = strings.get("home:adhkar.stopSession", fallback = "Stop adhkar")
    val cardShape = RoundedCornerShape(12.dp)

    HomeAdaptiveSheetContainer(
        isTablet = isTablet,
        onDismiss = onDismiss,
    ) {
        Text(
            text = displayTitle,
            style = Bayaan.type.style(18f, FontWeight.Bold),
            color = colors.text,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.fillMaxWidth(),
        )
        if (positionSubtitle.isNotBlank()) {
            Spacer(modifier = Modifier.height(4.dp))
            Text(
                text = positionSubtitle,
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = colors.textTertiary,
                textAlign = TextAlign.Center,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.fillMaxWidth(),
            )
        }
        Spacer(modifier = Modifier.height(16.dp))
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clip(cardShape)
                .background(DESTRUCTIVE_BG, cardShape)
                .clickable(role = Role.Button) {
                    onDismiss()
                    onStopSession()
                }
                .padding(horizontal = 14.dp, vertical = 11.dp)
                .testTag("home_adhkar_stop_session"),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Icon(
                imageVector = FeatherXCircleVector,
                contentDescription = null,
                tint = DESTRUCTIVE_RED,
                modifier = Modifier.size(18.dp),
            )
            Text(
                text = stopLabel,
                style = Bayaan.type.style(14f, FontWeight.SemiBold),
                color = DESTRUCTIVE_RED,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
        }
    }
}
