package com.bayaan.nativeapp.ui.verse

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.RemoveCircleOutline
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.study.HighlightSwatchOption
import com.bayaan.nativeapp.ui.study.StudyCard
import com.bayaan.nativeapp.ui.study.StudyPalette

// ── 5-Swatch Pastel Highlight Sub-Screen (`HighlightContent.tsx`) ─────────────

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun HighlightSubScreen(
    activeHighlight: VerseHighlight?,
    swatches: List<HighlightSwatchOption>,
    palette: StudyPalette,
    onSelectColor: (String) -> Unit,
    onRemoveHighlight: (String) -> Unit,
) {
    val strings = LocalBayaanStrings.current
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(
            text = strings.get("sheets:highlight.chooseColor", "CHOOSE COLOR"),
            fontSize = 10.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = if (strings.allowsLetterSpacing) 1.2.sp else 0.sp,
            color = palette.textTertiary,
        )

        StudyCard(palette = palette) {
            FlowRow(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(16.dp),
                horizontalArrangement = Arrangement.spacedBy(14.dp, Alignment.CenterHorizontally),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                swatches.forEach { swatch ->
                    val isSelected = activeHighlight?.colorHex.equals(swatch.hex, ignoreCase = true) ||
                        activeHighlight?.colorHex.equals(swatch.id, ignoreCase = true)
                    val colorName = strings.get("sheets:highlight.colors.${swatch.id}", swatch.displayName)
                    Box(
                        modifier = Modifier
                            .size(44.dp)
                            .clip(CircleShape)
                            .background(swatch.swatchColor)
                            .border(
                                width = if (isSelected) 2.5.dp else 1.5.dp,
                                color = if (isSelected) {
                                    palette.text.copy(alpha = 0.40f)
                                } else {
                                    palette.text.copy(alpha = 0.08f)
                                },
                                shape = CircleShape,
                            )
                            .selectable(
                                selected = isSelected,
                                role = Role.RadioButton,
                                onClick = { onSelectColor(swatch.hex) },
                            )
                            .semantics { contentDescription = colorName },
                        contentAlignment = Alignment.Center,
                    ) {
                        if (isSelected) {
                            Icon(
                                imageVector = Icons.Filled.Check,
                                contentDescription = null,
                                tint = Color(0xFF333333),
                                modifier = Modifier.size(20.dp),
                            )
                        }
                    }
                }
            }
        }

        if (activeHighlight != null) {
            Surface(
                shape = RoundedCornerShape(12.dp),
                color = palette.destructiveBackground,
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(role = Role.Button) { onRemoveHighlight(activeHighlight.id) },
            ) {
                Row(
                    modifier = Modifier.padding(vertical = 13.dp),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(
                        imageVector = Icons.Filled.RemoveCircleOutline,
                        contentDescription = null,
                        tint = palette.destructive,
                        modifier = Modifier.size(16.dp),
                    )
                    Spacer(modifier = Modifier.width(8.dp))
                    Text(
                        text = strings.get("sheets:highlight.remove", "Remove Highlight"),
                        fontSize = 15.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.destructive,
                    )
                }
            }
        }
    }
}
