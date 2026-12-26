package com.bayaan.nativeapp.ui.surahs

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiSurahSortMode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.util.Locale

/**
 * Authoritative 3-button Sort + optional bare Loved Heart + borderless Card/List Toggle bar
 * matching `develop-ref/components/SurahsView.tsx`, `BrowseSurahs.tsx`, and `ReciterProfile.tsx`
 * (`A5A-V04`, `A5B-V07`, `m-02`):
 *
 * - Renders ALL 3 explicit sort modes (`Asc`, `Desc`, `Rev`) simultaneously as borderless `16dp`
 *   capsules (active fill `text@10%` on Surahs tab, `text@8%` on Browse Surahs & Reciter Profile).
 * - In Surahs / Browse Surahs mode (`!useReciterSortLabels`): displays `14dp` Feather `arrow-up`,
 *   `arrow-down`, and `calendar` icons beside `12sp SemiBold` labels.
 * - In Reciter Profile mode (`useReciterSortLabels = true`): `40dp` height, 3 text-only inline sort
 *   pills, bare **filled** `22dp` `HeartIcon` (`textSecondary` inactive / `colors.error` active),
 *   `15dp` gap, and bare `16dp` Feather `grid`/`list` toggle — zero bordered square boxes!
 */
@Composable
fun SurahControlsBar(
    sortMode: FfiSurahSortMode,
    isListView: Boolean,
    onSelectSort: (FfiSurahSortMode) -> Unit,
    onToggleViewMode: () -> Unit,
    modifier: Modifier = Modifier,
    useReciterSortLabels: Boolean = false,
    browseSurahsStyle: Boolean = false,
    showSortOptions: Boolean = true,
    showLovedFilter: Boolean = false,
    lovedFilterActive: Boolean = false,
    onToggleLovedFilter: (() -> Unit)? = null,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val haptics = LocalHapticFeedback.current
    val strings = LocalBayaanStrings.current

    val activeFillAlpha = if (useReciterSortLabels || browseSurahsStyle) 0.08f else 0.10f
    val pillHorizontalPadding = if (useReciterSortLabels || browseSurahsStyle) 6.dp else 8.dp
    val showSortIcons = !useReciterSortLabels

    val sortOptions = listOf(
        Triple(
            FfiSurahSortMode.ASC,
            bayaanString(if (useReciterSortLabels) "player:reciterProfile.sort.asc" else "home:sort.asc"),
            A5FeatherIcons.ArrowUp,
        ),
        Triple(
            FfiSurahSortMode.DESC,
            bayaanString(if (useReciterSortLabels) "player:reciterProfile.sort.desc" else "home:sort.desc"),
            A5FeatherIcons.ArrowDown,
        ),
        Triple(
            FfiSurahSortMode.REVELATION,
            bayaanString(if (useReciterSortLabels) "player:reciterProfile.sort.revelation" else "home:sort.revelation"),
            A5FeatherIcons.Calendar,
        ),
    )

    Row(
        modifier = modifier
            .fillMaxWidth()
            .let { base -> if (useReciterSortLabels || browseSurahsStyle) base.height(40.dp) else base },
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (showSortOptions) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                sortOptions.forEach { (mode, label, iconVector) ->
                    val isSelected = sortMode == mode
                    val fg = if (isSelected) colors.text else colors.textSecondary
                    Row(
                        modifier = Modifier
                            .clip(RoundedCornerShape(16.dp))
                            .background(if (isSelected) colors.text(activeFillAlpha) else Color.Transparent)
                            .clickable(role = Role.Tab) {
                                haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                onSelectSort(mode)
                            }
                            .padding(horizontal = pillHorizontalPadding, vertical = 6.dp)
                            .testTag("surah_sort_${mode.name.lowercase(Locale.ROOT)}")
                            .semantics { selected = isSelected },
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        if (showSortIcons) {
                            Icon(
                                imageVector = iconVector,
                                contentDescription = null,
                                tint = fg,
                                modifier = Modifier.size(14.dp),
                            )
                        }
                        Text(
                            text = label,
                            style = type.style(12f, FontWeight.SemiBold),
                            color = fg,
                            maxLines = 1,
                        )
                    }
                }
            }
        } else {
            Spacer(modifier = Modifier.weight(1f))
        }

        Row(
            horizontalArrangement = Arrangement.spacedBy(if (useReciterSortLabels) 15.dp else 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (showLovedFilter && onToggleLovedFilter != null) {
                val heartScale by animateFloatAsState(
                    targetValue = if (lovedFilterActive) 1.08f else 1f,
                    animationSpec = spring(dampingRatio = 0.55f, stiffness = 420f),
                    label = "lovedFilterScale",
                )
                val lovedA11y = bayaanString("collection:collectionScreen.loved")
                Box(
                    modifier = Modifier
                        .scale(heartScale)
                        .clip(CircleShape)
                        .clickable(
                            role = Role.Button,
                            onClickLabel = lovedA11y,
                        ) {
                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            onToggleLovedFilter()
                        }
                        .padding(vertical = 6.dp, horizontal = 2.dp)
                        .testTag("surah_controls_loved_filter")
                        .semantics { selected = lovedFilterActive },
                    contentAlignment = Alignment.Center,
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Heart,
                        contentDescription = lovedA11y,
                        filled = true,
                        tint = if (lovedFilterActive) colors.error else colors.textSecondary,
                        modifier = Modifier.size(22.dp),
                    )
                }
            }

            // Borderless transparent Feather Grid / List toggle
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .clickable(role = Role.Button) {
                        haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        onToggleViewMode()
                    }
                    .padding(
                        horizontal = when {
                            browseSurahsStyle -> 0.dp
                            useReciterSortLabels -> 2.dp
                            else -> 6.dp
                        },
                        vertical = 6.dp,
                    )
                    .testTag("surah_controls_view_toggle"),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = if (isListView) A5FeatherIcons.Grid else A5FeatherIcons.ListIcon,
                    contentDescription = when {
                        isListView -> if (strings.isRtl) "التبديل إلى عرض البطاقات" else "Switch to card grid"
                        else -> if (strings.isRtl) "التبديل إلى عرض القائمة" else "Switch to list view"
                    },
                    tint = colors.text,
                    modifier = Modifier.size(16.dp),
                )
            }
        }
    }
}
