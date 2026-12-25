package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.mushaf.rememberScheherazadeFontFamily

/** Tappable root chip (`الجذر`) that opens Root Explorer (`VerseSheetScreen.ROOT_SEARCH`). */
@Composable
internal fun RootExplorerChip(
    root: String,
    palette: StudyPalette,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val arabicFontFamily = rememberScheherazadeFontFamily()
    Surface(
        shape = RoundedCornerShape(999.dp),
        color = palette.text.copy(alpha = 0.04f),
        border = BorderStroke(1.dp, palette.text.copy(alpha = 0.12f)),
        modifier = modifier
            .heightIn(min = 32.dp)
            .clickable(role = Role.Button, onClick = onClick),
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(
                imageVector = Icons.Filled.Search,
                contentDescription = strings.format(
                    "sheets:wordView.morphology.searchRoot",
                    mapOf("root" to root),
                    fallback = "Search the root $root",
                ),
                tint = palette.text.copy(alpha = 0.7f),
                modifier = Modifier.size(13.dp),
            )
            Text(
                text = root,
                fontFamily = arabicFontFamily,
                fontSize = 15.5.sp,
                lineHeight = 26.sp,
                fontWeight = FontWeight.SemiBold,
                letterSpacing = 0.sp,
                color = palette.text,
            )
        }
    }
}

@Composable
internal fun StudyJumpChip(
    label: String,
    palette: StudyPalette,
    onClick: () -> Unit,
) {
    Surface(
        shape = RoundedCornerShape(8.dp),
        color = palette.accent.copy(alpha = 0.14f),
        modifier = Modifier.clickable(role = Role.Button, onClick = onClick),
    ) {
        Text(
            text = label,
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.accent,
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
        )
    }
}

@Composable
internal fun CollapsibleWordStudySection(
    title: String,
    expanded: Boolean,
    palette: StudyPalette,
    onToggle: () -> Unit,
    content: @Composable () -> Unit,
) {
    Column(
        modifier = Modifier.fillMaxWidth(),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 44.dp)
                .clickable(role = Role.Button, onClick = onToggle)
                .expandable(expanded, onToggle),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = title,
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                letterSpacing = 0.sp,
                color = palette.text,
            )
            Icon(
                imageVector = if (expanded) BayaanMushafIcons.ChevronUp else BayaanMushafIcons.ChevronDown,
                contentDescription = null,
                tint = palette.textSecondary,
                modifier = Modifier.size(16.dp),
            )
        }
        if (expanded) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 4.dp),
            ) {
                content()
            }
        }
    }
}
