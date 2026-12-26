package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import kotlin.math.roundToInt

@Composable
internal fun StudyFontScaleStepper(
    fontScale: Float,
    palette: StudyPalette,
    onFontScaleChange: (Float) -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val sizeLabel = strings.get("settings:mushafSettings.fontSize", "Font Size")
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box(
            modifier = Modifier
                .size(32.dp)
                .clip(RoundedCornerShape(16.dp))
                .background(palette.pillBackground)
                .clickable(enabled = fontScale > 0.81f) {
                    onFontScaleChange((fontScale - 0.1f).coerceIn(0.8f, 1.6f))
                },
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = Icons.Filled.Remove,
                contentDescription = "$sizeLabel \u2212",
                tint = if (fontScale > 0.81f) palette.text else palette.text.copy(alpha = 0.30f),
                modifier = Modifier.size(16.dp),
            )
        }
        Text(
            text = "${strings.formatNumber((fontScale * 100).roundToInt())}%",
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.textSecondary,
        )
        Box(
            modifier = Modifier
                .size(32.dp)
                .clip(RoundedCornerShape(16.dp))
                .background(palette.pillBackground)
                .clickable(enabled = fontScale < 1.59f) {
                    onFontScaleChange((fontScale + 0.1f).coerceIn(0.8f, 1.6f))
                },
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = Icons.Filled.Add,
                contentDescription = "$sizeLabel +",
                tint = if (fontScale < 1.59f) palette.text else palette.text.copy(alpha = 0.30f),
                modifier = Modifier.size(16.dp),
            )
        }
    }
}
