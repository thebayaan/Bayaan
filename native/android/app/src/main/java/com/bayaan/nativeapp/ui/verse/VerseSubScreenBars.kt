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
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.study.StudyPalette
import com.bayaan.nativeapp.ui.study.VerseSheetScreen

@Composable
internal fun SubScreenBackHeader(
    screen: VerseSheetScreen,
    verseRefLabel: String,
    palette: StudyPalette,
    showContentSettings: Boolean,
    onBack: () -> Unit,
    onOpenContentSettings: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(bottom = 10.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            modifier = Modifier
                .clip(RoundedCornerShape(8.dp))
                .clickable(role = Role.Button, onClick = onBack)
                .padding(vertical = 4.dp, horizontal = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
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
                text = strings.get(screen.titleKey, screen.fallbackTitle),
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.text,
            )
        }

        if (showContentSettings) {
            Icon(
                imageVector = Icons.Filled.Settings,
                contentDescription = strings.get("sheets:verseActions.contentSettings", "Content settings"),
                tint = palette.text.copy(alpha = 0.55f),
                modifier = Modifier
                    .size(20.dp)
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

    HorizontalDivider(color = palette.rowDivider)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 10.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Surface(
            shape = RoundedCornerShape(10.dp),
            color = palette.cardBackground,
            border = BorderStroke(1.dp, palette.cardBorder),
            modifier = Modifier
                .heightIn(min = 44.dp)
                .clickable(enabled = hasPrev, role = Role.Button, onClick = onPrevious),
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                    contentDescription = null,
                    tint = if (hasPrev) palette.text else palette.text.copy(alpha = 0.25f),
                    modifier = Modifier.size(15.dp),
                )
                Text(
                    text = strings.get("sheets:translationContent.prev", "Prev"),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (hasPrev) palette.text else palette.text.copy(alpha = 0.25f),
                )
            }
        }

        Text(
            text = verseLabel,
            fontSize = 12.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.textTertiary,
        )

        Surface(
            shape = RoundedCornerShape(10.dp),
            color = palette.cardBackground,
            border = BorderStroke(1.dp, palette.cardBorder),
            modifier = Modifier
                .heightIn(min = 44.dp)
                .clickable(enabled = hasNext, role = Role.Button, onClick = onNext),
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text(
                    text = strings.get("common:actions.next", "Next"),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (hasNext) palette.text else palette.text.copy(alpha = 0.25f),
                )
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.ArrowForward,
                    contentDescription = null,
                    tint = if (hasNext) palette.text else palette.text.copy(alpha = 0.25f),
                    modifier = Modifier.size(15.dp),
                )
            }
        }
    }
}
