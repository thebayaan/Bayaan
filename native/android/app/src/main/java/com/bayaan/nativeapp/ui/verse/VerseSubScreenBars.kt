package com.bayaan.nativeapp.ui.verse

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.study.StudyPalette

@Composable
internal fun SubScreenBackHeader(
    title: String,
    palette: StudyPalette,
    showContentSettings: Boolean,
    onBack: () -> Unit,
    onOpenContentSettings: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 4.dp, bottom = 7.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            modifier = Modifier
                .clip(RoundedCornerShape(8.dp))
                .clickable(role = Role.Button, onClick = onBack)
                .padding(vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Icon(
                imageVector = if (LocalLayoutDirection.current == LayoutDirection.Rtl) {
                    BayaanMushafIcons.ChevronRight
                } else {
                    BayaanMushafIcons.ChevronLeft
                },
                contentDescription = strings.get("common:actions.back", "Back"),
                tint = palette.text,
                modifier = Modifier.size(16.dp),
            )
            Text(
                text = title,
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.text,
            )
        }

        if (showContentSettings) {
            Icon(
                imageVector = Icons.Outlined.Settings,
                contentDescription = strings.get("sheets:verseActions.contentSettings", "Content settings"),
                tint = palette.text.copy(alpha = 0.5f),
                modifier = Modifier
                    .padding(4.dp)
                    .size(16.dp)
                    .clickable(role = Role.Button, onClick = onOpenContentSettings),
            )
        }
    }
}

@Composable
internal fun VerseStepperFooter(
    verseLabel: String,
    hasPrev: Boolean,
    hasNext: Boolean,
    palette: StudyPalette,
    onPrevious: () -> Unit,
    onNext: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl

    HorizontalDivider(color = palette.rowDivider)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 16.dp, top = 15.dp, end = 16.dp, bottom = 13.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        StepperButton(
            label = strings.get("sheets:translationContent.prev", "Prev"),
            icon = if (isRtl) BayaanMushafIcons.ChevronRight else BayaanMushafIcons.ChevronLeft,
            iconLeads = true,
            enabled = hasPrev,
            palette = palette,
            onClick = onPrevious,
        )

        Text(
            text = verseLabel,
            fontSize = 12.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.textTertiary,
            textAlign = TextAlign.Center,
            // The buttons take their width first, or a long reference would break their words.
            modifier = Modifier.weight(1f).padding(horizontal = 8.dp),
        )

        StepperButton(
            label = strings.get("common:actions.next", "Next"),
            icon = if (isRtl) BayaanMushafIcons.ChevronLeft else BayaanMushafIcons.ChevronRight,
            iconLeads = false,
            enabled = hasNext,
            palette = palette,
            onClick = onNext,
        )
    }
}

@Composable
private fun StepperButton(
    label: String,
    icon: ImageVector,
    iconLeads: Boolean,
    enabled: Boolean,
    palette: StudyPalette,
    onClick: () -> Unit,
) {
    val content = if (enabled) palette.text else palette.text.copy(alpha = 0.3f)
    val image: @Composable () -> Unit = {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = content,
            modifier = Modifier.size(18.dp),
        )
    }
    Surface(
        shape = RoundedCornerShape(12.dp),
        color = palette.cardBackground,
        border = BorderStroke(1.dp, palette.cardBorder),
        modifier = Modifier
            .alpha(if (enabled) 1f else 0.4f)
            .heightIn(min = 40.dp)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick),
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally),
        ) {
            if (iconLeads) image()
            Text(
                text = label,
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                color = content,
            )
            if (!iconLeads) image()
        }
    }
}
