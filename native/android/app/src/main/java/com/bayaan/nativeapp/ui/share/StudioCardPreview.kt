package com.bayaan.nativeapp.ui.share

import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.share.StudioCardColors
import com.bayaan.nativeapp.share.StudioShareCardInput
import com.bayaan.nativeapp.ui.theme.BayaanColors
import com.bayaan.nativeapp.ui.theme.BayaanType

@Composable
internal fun StudioCardPreview(
    mode: ShareCardStudioMode,
    inlineDarkMode: Boolean,
    lightStudioColors: StudioCardColors,
    darkStudioColors: StudioCardColors,
    previewBitmap: Bitmap?,
    loading: Boolean,
    failed: Boolean,
    localizedHeaderRef: String,
    studioInput: StudioShareCardInput,
    rewayah: RewayahId,
    rewayahShortLabel: String?,
    resolvedStrings: ShareCardStrings,
    bayaanStrings: BayaanStrings,
    colors: BayaanColors,
    type: BayaanType,
    onRetry: () -> Unit,
) {
    // Live Crisp Rust-planned Card Preview
    val isInline = mode == ShareCardStudioMode.INLINE
    Box(
        // RN draws this card 6 dp in from the sheet's padding, so its ornament is that much smaller.
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = if (isInline) 6.dp else 0.dp),
        contentAlignment = Alignment.Center,
    ) {
        val previewContainerBg = if (mode == ShareCardStudioMode.INLINE) {
            Color(if (inlineDarkMode) darkStudioColors.background else lightStudioColors.background)
        } else {
            colors.backgroundSecondary
        }
        val shown = previewBitmap
        val shownReady = shown != null && !shown.isRecycled
        val previewShape = RoundedCornerShape(12.dp)

        val containerModifier = if (mode.aspect != null) {
            val a = mode.aspect!!
            Modifier
                .heightIn(max = 220.dp)
                .aspectRatio(a.width.toFloat() / a.height.toFloat())
        } else if (shownReady) {
            val ratio = (shown!!.width.toFloat() / shown.height.toFloat()).coerceAtLeast(0.25f)
            Modifier
                .fillMaxWidth()
                .aspectRatio(ratio)
        } else {
            Modifier
                .fillMaxWidth()
                .height(160.dp)
        }

        Box(
            modifier = containerModifier
                .clip(previewShape)
                .background(previewContainerBg, previewShape)
                .border(1.dp, if (isInline) Color.Transparent else colors.text(0.08f), previewShape),
            contentAlignment = Alignment.Center,
        ) {
            if (shownReady) {
                val bmp = shown!!
                val imageBitmap = remember(bmp) { bmp.asImageBitmap() }
                Image(
                    bitmap = imageBitmap,
                    contentDescription = localizedHeaderRef,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier.fillMaxSize(),
                )
            }
            if (loading) {
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.padding(20.dp),
                ) {
                    CircularProgressIndicator(
                        color = colors.textSecondary,
                        strokeWidth = 2.dp,
                        modifier = Modifier.size(24.dp),
                    )
                    Text(
                        text = resolvedStrings.loading,
                        style = type.style(12f, FontWeight.Medium),
                        color = colors.textSecondary,
                    )
                }
            } else if (failed) {
                val label = rewayahShortLabel ?: bayaanStrings.get(
                    "content:rewayah.short.${rewayah.canonicalSlug}",
                    rewayah.shortLabel,
                )
                Column(
                    modifier = Modifier.padding(16.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Text(
                        text = if (studioInput.verses.none { it.text.isNotBlank() }) {
                            bayaanStrings.format(
                                "sheets:verseActions.loadFailed",
                                mapOf("rewayah" to label),
                                fallback = "Couldn't load the $label text.",
                            )
                        } else {
                            resolvedStrings.loadFailed
                        },
                        style = type.style(13f, FontWeight.Medium),
                        color = colors.error,
                    )
                    Text(
                        text = bayaanStrings.get("common:actions.tryAgain", "Try again"),
                        style = type.style(13f, FontWeight.SemiBold),
                        color = colors.text,
                        modifier = Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .background(colors.text(0.06f))
                            .clickable(role = Role.Button) { onRetry() }
                            .padding(horizontal = 14.dp, vertical = 9.dp),
                    )
                }
            }
        }
    }
}
