package com.bayaan.nativeapp.ui.components

import android.provider.Settings
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.size
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import kotlinx.coroutines.delay

/**
 * A spinner for a page whose content is not there yet. After a moment it says so in words: the first start after an
 * installation takes a while, and with Android's animations switched off a spinner is only a dot.
 */
@Composable
internal fun LoadingIndicator(
    color: Color,
    modifier: Modifier = Modifier,
    spinnerSize: Dp = 40.dp,
    strokeWidth: Dp = 4.dp,
) {
    val label = LocalBayaanStrings.current.get("common:status.loading", "Loading…")
    val resolver = LocalContext.current.contentResolver
    val hasAnimations = remember(resolver) {
        Settings.Global.getFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f
    }
    var showsWords by remember { mutableStateOf(!hasAnimations) }
    LaunchedEffect(Unit) {
        delay(WORDS_AFTER_MS)
        showsWords = true
    }
    Column(
        modifier = modifier.semantics(mergeDescendants = true) {
            contentDescription = label
            liveRegion = LiveRegionMode.Polite
        },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (hasAnimations) {
            CircularProgressIndicator(color = color, strokeWidth = strokeWidth, modifier = Modifier.size(spinnerSize))
        }
        // It keeps its place from the start, so that the spinner does not move when it appears.
        Text(
            text = label,
            color = color,
            fontSize = 13.sp,
            maxLines = 1,
            modifier = Modifier.alpha(if (showsWords) 1f else 0f),
        )
    }
}

private const val WORDS_AFTER_MS = 1_500L
