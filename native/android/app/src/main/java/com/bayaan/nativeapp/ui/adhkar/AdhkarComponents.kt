package com.bayaan.nativeapp.ui.adhkar

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanColors
import com.bayaan.nativeapp.ui.theme.ColorMath
import com.bayaan.nativeapp.ui.theme.PrimaryAccent
import java.io.File

/** Canonical Tasbeeh target-complete green matching `TasbeehCounter.tsx:27` (`#22C55E`). */
val TASBEEH_SUCCESS_GREEN = Color(0xFF22C55E)

/**
 * Resolves the active incomplete Tasbeeh accent matching `develop-ref` (`PrimaryAccent.Blue` `#2196F3`
 * on the default theme, respecting explicit user-selected primary accents).
 */
internal fun BayaanColors.adhkarActiveAccent(): Color =
    if (accentChoice == PrimaryAccent.Default && PrimaryAccent.Default != PrimaryAccent.Blue) {
        PrimaryAccent.Blue.color
    } else {
        primary
    }

/**
 * Android haptic feedback dispatcher for Tasbeeh & Adhkar controls using Compose [HapticFeedback]
 * plus API-24..35 [VibrationEffect] waveforms (safely guarded so Robolectric/non-vibrator devices never crash).
 */
internal object AdhkarHaptics {
    private enum class PredefinedEffect { TICK, CLICK }

    fun lightTap(context: Context, haptic: HapticFeedback) {
        runCatching { haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove) }
        vibrateEffect(context, durationMs = 10L, amplitude = 70, predefined = PredefinedEffect.TICK)
    }

    fun mediumImpact(context: Context, haptic: HapticFeedback) {
        runCatching { haptic.performHapticFeedback(HapticFeedbackType.LongPress) }
        vibrateEffect(context, durationMs = 18L, amplitude = 130, predefined = PredefinedEffect.CLICK)
    }

    fun targetComplete(context: Context, haptic: HapticFeedback) {
        runCatching { haptic.performHapticFeedback(HapticFeedbackType.LongPress) }
        runCatching {
            val vibrator = resolveVibrator(context) ?: return
            if (!vibrator.hasVibrator()) return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val timings = longArrayOf(0L, 18L, 48L, 28L)
                val amplitudes = intArrayOf(0, 150, 0, 230)
                vibrator.vibrate(VibrationEffect.createWaveform(timings, amplitudes, -1))
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(longArrayOf(0L, 18L, 48L, 28L), -1)
            }
        }
    }

    private fun vibrateEffect(
        context: Context,
        durationMs: Long,
        amplitude: Int,
        predefined: PredefinedEffect,
    ) {
        runCatching {
            val vibrator = resolveVibrator(context) ?: return
            if (!vibrator.hasVibrator()) return
            when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q -> {
                    val effectId = when (predefined) {
                        PredefinedEffect.TICK -> VibrationEffect.EFFECT_TICK
                        PredefinedEffect.CLICK -> VibrationEffect.EFFECT_CLICK
                    }
                    vibrator.vibrate(VibrationEffect.createPredefined(effectId))
                }
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.O -> {
                    vibrator.vibrate(VibrationEffect.createOneShot(durationMs, amplitude))
                }
                else -> {
                    @Suppress("DEPRECATION")
                    vibrator.vibrate(durationMs)
                }
            }
        }
    }

    private fun resolveVibrator(context: Context): Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
}

// ── 7. Category Section Header (`CategorySectionHeader.tsx`) ──────────────────

@Composable
fun AdhkarCategorySectionHeader(
    title: String,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    Box(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp)
            .padding(top = 16.dp, bottom = 8.dp),
    ) {
        Text(
            text = if (strings.isRtl) title else title.uppercase(),
            style = Bayaan.type.style(
                size = 14f,
                weight = FontWeight.SemiBold,
                letterSpacing = if (strings.isRtl) 0.sp else 0.5.sp,
            ),
            color = colors.textSecondary,
        )
    }
}

// ── 10. Manuscript Dhikr List Item Card (`DhikrListItem.tsx`) ─────────────────

@Composable
fun DhikrListItemCard(
    dhikr: FfiDhikrEntry,
    index: Int,
    backend: AdhkarBackend,
    assetsRootDir: File?,
    isCurrent: Boolean,
    isPlaying: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    showTranslation: Boolean? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val isArabicUi = strings.language == LanguageCode.AR
    val renderTranslation = showTranslation ?: !isArabicUi

    val cardBg = if (isCurrent) {
        ColorMath.mix(colors.card, colors.text, 0.06f)
    } else {
        colors.card
    }
    val chromeBg = colors.textSecondary(0.05f)
    val hairlineColor = colors.textSecondary(0.20f)
    val headerFooterSeparator = colors.textSecondary(0.10f)
    val borderColor = colors.textSecondary(0.15f)
    val indexText = bayaanNumber(index + 1)
    val repeatCount = dhikr.repeatCount.toInt()
    val a11yLabel = remember(dhikr.id, dhikr.arabic, dhikr.translation, renderTranslation) {
        runCatching {
            backend.cardLabel(
                dhikr.arabic,
                if (renderTranslation) dhikr.translation.takeIf { it.isNotBlank() } else null,
            )
        }.getOrDefault(dhikr.arabic)
    }

    Surface(
        modifier = modifier
            .fillMaxWidth()
            .testTag("dhikr_list_card_${dhikr.id}")
            .semantics {
                role = Role.Button
                contentDescription = a11yLabel
            },
        shape = RoundedCornerShape(20.dp),
        color = cardBg,
        border = BorderStroke(1.dp, borderColor),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clickable(onClick = onClick),
            verticalArrangement = Arrangement.SpaceBetween,
        ) {
            Column(modifier = Modifier.fillMaxWidth()) {
                // Ornate manuscript header bar (`DhikrListItem.tsx:71-87,166-193`)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(chromeBg)
                        .padding(vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .padding(start = 16.dp)
                            .height(1.dp)
                            .background(hairlineColor),
                    )
                    Row(
                        modifier = Modifier.padding(horizontal = 20.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text(
                            text = indexText,
                            style = Bayaan.type.style(size = 14f, weight = FontWeight.SemiBold),
                            color = colors.textSecondary,
                        )
                        if (isCurrent) {
                            AdhkarPlayingBars(
                                animating = isPlaying,
                                color = colors.textSecondary,
                                size = 11.dp,
                            )
                        }
                    }
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .padding(end = 16.dp)
                            .height(1.dp)
                            .background(hairlineColor),
                    )
                }
                HorizontalDivider(thickness = 1.dp, color = headerFooterSeparator)

                // Full unclipped Arabic text (`DhikrListItem.tsx:90-98,194-205`)
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 20.dp, end = 20.dp, top = 20.dp, bottom = 16.dp),
                ) {
                    AdhkarArabicText(
                        dhikrId = dhikr.id,
                        arabic = dhikr.arabic,
                        fontSizeSp = 18f,
                        backend = backend,
                        assetsRootDir = assetsRootDir,
                        textAlign = TextAlign.Center,
                        lineHeightMultiplier = 40f / 18f,
                    )
                }

                // Full unclipped centered italic translation (`DhikrListItem.tsx:101-112,206-222`)
                if (renderTranslation && dhikr.translation.isNotBlank()) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(start = 20.dp, end = 20.dp, bottom = 16.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        HorizontalDivider(
                            thickness = 1.dp,
                            color = headerFooterSeparator,
                            modifier = Modifier.padding(bottom = 12.dp),
                        )
                        AdhkarLatinText(
                            text = dhikr.translation,
                            variant = AdhkarLatinVariant.TRANSLATION,
                            fontSizeSp = 13f,
                            color = colors.textSecondary,
                            backend = backend,
                            textAlign = TextAlign.Center,
                            lineHeightSp = 20f,
                            fontStyle = FontStyle.Italic,
                        )
                    }
                }
            }

            // Ornate footer bar (`DhikrListItem.tsx:115-123,223-243`)
            Column(modifier = Modifier.fillMaxWidth()) {
                HorizontalDivider(thickness = 1.dp, color = borderColor)
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(chromeBg)
                        .padding(horizontal = 16.dp, vertical = 10.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    if (repeatCount > 1) {
                        Text(
                            text = bayaanString(
                                "player:adhkar.repeatTimes",
                                mapOf("times" to bayaanNumber(repeatCount)),
                            ),
                            style = Bayaan.type.style(size = 11f, weight = FontWeight.Medium),
                            color = colors.textSecondary,
                        )
                    } else {
                        Box(
                            modifier = Modifier
                                .size(6.dp)
                                .clip(CircleShape)
                                .background(colors.textSecondary),
                        )
                    }
                }
            }
        }
    }
}
