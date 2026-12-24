package com.bayaan.nativeapp.ui.adhkar

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowDownward
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.Bookmark
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiAdhkarIllustrationSet
import com.bayaan.core.ffi.FfiAdhkarPlaybackSession
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiAdhkarArabicSegment
import com.bayaan.core.ffi.FfiAdhkarSegmentKind
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiAdhkarTranslationSegment
import com.bayaan.core.ffi.FfiAdhkarTranslationSegmentKind
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.core.ffi.FfiHeroColorTheme
import com.bayaan.core.ffi.FfiPlayAllButtonState
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanPlural
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanColors
import com.bayaan.nativeapp.ui.theme.ColorMath
import com.bayaan.nativeapp.ui.theme.PrimaryAccent
import java.io.File
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Canonical Tasbeeh target-complete green matching `TasbeehCounter.tsx:27` (`#22C55E`). */
val TASBEEH_SUCCESS_GREEN = Color(0xFF22C55E)

/**
 * Exact Feather `refresh-cw` dual-arrow stroke vector (`24x24`, `strokeWidth = 2`, rounded caps/joins)
 * matching `develop-ref/components/adhkar/TasbeehCounter.tsx:169`.
 */
internal val FeatherRefreshCwVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherRefreshCw",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        // Top-right arrowhead: polyline points="23 4 23 10 17 10"
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(23f, 4f)
            verticalLineTo(10f)
            horizontalLineTo(17f)
        }
        // Bottom-left arrowhead: polyline points="1 20 1 14 7 14"
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(1f, 20f)
            verticalLineTo(14f)
            horizontalLineTo(7f)
        }
        // Dual clockwise arcs: M3.51 9 a9 9 0 0 1 14.85-3.36 L23 10 M1 14 l4.64 4.36 A9 9 0 0 0 20.49 15
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(3.51f, 9f)
            arcTo(
                horizontalEllipseRadius = 9f,
                verticalEllipseRadius = 9f,
                theta = 0f,
                isMoreThanHalf = false,
                isPositiveArc = true,
                x1 = 18.36f,
                y1 = 5.64f,
            )
            lineTo(23f, 10f)
            moveTo(1f, 14f)
            lineTo(5.64f, 18.36f)
            arcTo(
                horizontalEllipseRadius = 9f,
                verticalEllipseRadius = 9f,
                theta = 0f,
                isMoreThanHalf = false,
                isPositiveArc = false,
                x1 = 20.49f,
                y1 = 15f,
            )
        }
    }.build()
}

/**
 * Exact Feather `check-circle` open-arc stroke vector (`24x24`, `strokeWidth = 2`, rounded caps/joins)
 * matching `develop-ref/components/adhkar/TasbeehCounter.tsx:134-138`:
 * - Open arc: `M22 11.08V12a10 10 0 1 1-5.93-9.14` (absolute endpoint `(16.07, 2.86)`)
 * - Checkmark polyline: `M22 4 L12 14.01 L9 11.01`
 */
internal val FeatherCheckCircleVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherCheckCircle",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        // Open circular arc: M22 11.08 V12 a10 10 0 1 1 -5.93 -9.14
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(22f, 11.08f)
            verticalLineTo(12f)
            arcTo(
                horizontalEllipseRadius = 10f,
                verticalEllipseRadius = 10f,
                theta = 0f,
                isMoreThanHalf = true,
                isPositiveArc = true,
                x1 = 16.07f,
                y1 = 2.86f,
            )
        }
        // Checkmark polyline: points="22 4 12 14.01 9 11.01"
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(22f, 4f)
            lineTo(12f, 14.01f)
            lineTo(9f, 11.01f)
        }
    }.build()
}

/**
 * Provides the off-main [AdhkarQuranPassagesCache] populated by [AdhkarStore] so [AdhkarArabicText]
 * never performs SQLite `mushaf` reads on the Main thread during `LazyColumn` scroll composition.
 */
internal val LocalAdhkarQuranPassagesCache = staticCompositionLocalOf<AdhkarQuranPassagesCache?> { null }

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

// ── 1. Bento Hub Card (3:2 Uniform Phone & Tablet, 58 Dark/Light PNGs) ────────

/**
 * Exact 3:2 Bento card matching `components/adhkar/AdhkarBentoCard.tsx` and
 * `VISUAL_SPEC_M5_M6_M7.json` (`m6_home_and_adhkar.adhkar_bento_hub`):
 * - Phone: `imageRadius = 5dp`, `imageHeight = cardHeight - 20dp`, `13sp` SemiBold label (max 2 lines)
 * - Tablet: `imageRadius = 12dp`, `imageHeight = cardWidth * (2/3)`, `48dp` label area, `15sp` SemiBold
 * - Loads dark/light bundled PNG (`adhkar-images/<superId>-{dark,light}.png`); falls back to
 *   a 2-stop `LinearGradient` (`alpha 0.15 -> 0.25` of `category.color`) ONLY if missing.
 */
@Composable
fun AdhkarBentoCard(
    category: FfiAdhkarSuperCategory,
    illustration: FfiAdhkarIllustrationSet?,
    cardWidth: Dp,
    cardHeight: Dp,
    isTablet: Boolean,
    assetsRootDir: File?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val isArabic = strings.language == LanguageCode.AR
    val displayTitle = if (isArabic && category.arabicTitle.isNotBlank()) {
        category.arabicTitle
    } else {
        category.title
    }

    val imageKey = remember(illustration, category.id, colors.isDark) {
        if (colors.isDark) {
            illustration?.darkKey ?: "${category.id}-dark"
        } else {
            illustration?.lightKey ?: "${category.id}-light"
        }
    }
    val bitmap = rememberAdhkarIllustration(key = imageKey, assetsRootDir = assetsRootDir)

    val imageRadius = if (isTablet) 12.dp else 5.dp
    val labelTopMargin = if (isTablet) 8.dp else 4.dp
    val labelOverhead = if (isTablet) 48.dp else 20.dp
    val imageHeight = (cardHeight - labelOverhead).coerceAtLeast(48.dp)
    val baseAccent = remember(category.color, colors.primary) {
        parseHexColor(category.color, colors.primary)
    }

    Column(
        modifier = modifier
            .width(cardWidth)
            .testTag("adhkar_bento_card_${category.id}")
            .semantics {
                role = Role.Button
                contentDescription = displayTitle
            }
            .clickable(onClick = onClick),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(imageHeight)
                .clip(RoundedCornerShape(imageRadius))
                .background(
                    Brush.linearGradient(
                        colors = listOf(
                            baseAccent.copy(alpha = 0.15f),
                            baseAccent.copy(alpha = 0.25f),
                        ),
                    ),
                ),
            contentAlignment = Alignment.Center,
        ) {
            if (bitmap != null) {
                Image(
                    bitmap = bitmap,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize(),
                )
            }
        }

        Spacer(modifier = Modifier.height(labelTopMargin))

        Text(
            text = displayTitle,
            style = Bayaan.type.style(
                size = if (isTablet) 15f else 13f,
                weight = FontWeight.SemiBold,
                lineHeight = if (isTablet) 20f else 17f,
            ),
            color = colors.text,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .fillMaxWidth()
                .then(if (isTablet) Modifier.heightIn(min = 40.dp) else Modifier)
                .padding(horizontal = 2.dp)
                .padding(bottom = 2.dp),
        )
    }
}

// ── 2. Saved Adhkar Hero Card (`SavedAdhkarHero.tsx`, Material 3 solid surface) ─

/**
 * Hero card displaying the user's saved adhkar count with Rust `pickHeroTheme` diagonal gradient
 * and exact `TasbihBeads` Compose `Canvas` artwork (`components/hero/SavedAdhkarHero.tsx`).
 * Hidden cleanly when [savedCount] == 0.
 */
@Composable
fun SavedAdhkarHero(
    savedCount: Int,
    heroTheme: FfiHeroColorTheme,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    wide: Boolean = false,
) {
    if (savedCount <= 0) return

    val colors = Bayaan.colors
    val isDark = colors.isDark

    val bgStart = remember(heroTheme, isDark) {
        parseHexColor(if (isDark) heroTheme.bgStart else heroTheme.bgLightStart, colors.card)
    }
    val bgEnd = remember(heroTheme, isDark) {
        parseHexColor(if (isDark) heroTheme.bgEnd else heroTheme.bgLightEnd, colors.backgroundSecondary)
    }
    val accent = remember(heroTheme) { parseHexColor(heroTheme.accent, colors.primary) }
    val accentLight = remember(heroTheme) { parseHexColor(heroTheme.accentLight, colors.primary) }
    val accentDim = remember(heroTheme) { parseHexColor(heroTheme.accentDim, colors.textSecondary) }
    val accentDark = remember(heroTheme) { parseHexColor(heroTheme.accentDark, colors.text) }

    val titleText = bayaanPlural("home:adhkarHero.title", savedCount.toLong())
    val countText = bayaanNumber(savedCount)
    val savedLabel = bayaanString("home:adhkar.saved")
    val collectionLabel = bayaanString("home:adhkarHero.yourCollection")

    val primaryInk = if (isDark) accentLight else accentDark
    val secondaryInk = if (isDark) accentDim else accentDark

    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(150.dp)
            .clip(RoundedCornerShape(20.dp))
            .background(
                Brush.linearGradient(
                    colors = listOf(bgStart, bgEnd),
                    start = Offset.Zero,
                    end = Offset(Float.POSITIVE_INFINITY, Float.POSITIVE_INFINITY),
                ),
            )
            .testTag("saved_adhkar_hero")
            .semantics {
                role = Role.Button
                contentDescription = "$savedLabel, $countText"
            }
            .clickable(onClick = onClick),
    ) {
        TasbihBeadsCanvas(
            accent = accent,
            accentLight = accentLight,
            accentDim = accentDim,
            isDark = isDark,
            wide = wide,
            modifier = Modifier.fillMaxSize(),
        )

        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.SpaceBetween,
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(
                modifier = Modifier.fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = titleText,
                        style = Bayaan.type.style(
                            size = 10f,
                            weight = FontWeight.Bold,
                            letterSpacing = 0.8.sp,
                        ),
                        color = secondaryInk,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Icon(
                        imageVector = Icons.Rounded.Bookmark,
                        contentDescription = null,
                        tint = primaryInk,
                        modifier = Modifier.size(20.dp),
                    )
                }

                Text(
                    text = countText,
                    style = Bayaan.type.style(size = 30f, weight = FontWeight.Bold).copy(
                        shadow = Shadow(
                            color = Color.Black.copy(alpha = 0.20f),
                            offset = Offset(0f, 1f),
                            blurRadius = 4f,
                        ),
                    ),
                    color = primaryInk,
                    textAlign = TextAlign.Center,
                )
            }

            Column(
                modifier = Modifier.padding(bottom = 4.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(
                    text = savedLabel,
                    style = Bayaan.type.style(size = 18f, weight = FontWeight.Bold),
                    color = primaryInk,
                    textAlign = TextAlign.Center,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = collectionLabel,
                    style = Bayaan.type.style(size = 11f, weight = FontWeight.Medium),
                    color = secondaryInk,
                    textAlign = TextAlign.Center,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

/** Exact decorative Tasbih bead arcs matching `SavedAdhkarHero.tsx:32-135` (`viewBox 400x150`). */
@Composable
private fun TasbihBeadsCanvas(
    accent: Color,
    accentLight: Color,
    accentDim: Color,
    isDark: Boolean,
    wide: Boolean,
    modifier: Modifier = Modifier,
) {
    Canvas(modifier = modifier) {
        val vw = 400f
        val vh = 150f
        val scale = if (wide) {
            minOf(size.width / vw, size.height / vh)
        } else {
            maxOf(size.width / vw, size.height / vh)
        }
        val dx = (size.width - vw * scale) / 2f
        val dy = (size.height - vh * scale) / 2f
        fun pt(x: Float, y: Float): Offset = Offset(dx + x * scale, dy + y * scale)

        // Subtle center radial glow
        drawCircle(
            brush = Brush.radialGradient(
                colors = listOf(accent.copy(alpha = 0.08f), Color.Transparent),
                center = pt(200f, 75f),
                radius = 120f * scale,
            ),
            radius = 120f * scale,
            center = pt(200f, 75f),
        )

        val leftBeads = listOf(
            85f to 115f,
            68f to 95f,
            58f to 72f,
            57f to 48f,
            65f to 27f,
            82f to 12f,
        )
        val rightBeads = listOf(
            315f to 115f,
            332f to 95f,
            342f to 72f,
            343f to 48f,
            335f to 27f,
            318f to 12f,
        )
        val radii = listOf(5f, 5.5f, 5.5f, 5f, 4.5f, 4f)
        val beadColors = listOf(accentLight, accentLight, accent, accent, accentDim, accentDim)
        val beadAlpha = if (isDark) 0.25f else 0.30f

        fun drawThread(points: List<Pair<Float, Float>>) {
            val path = Path().apply {
                val first = pt(points[0].first, points[0].second)
                moveTo(first.x, first.y)
                for (i in 1 until points.size) {
                    val p = pt(points[i].first, points[i].second)
                    lineTo(p.x, p.y)
                }
            }
            drawPath(
                path = path,
                color = accent.copy(alpha = 0.08f),
                style = Stroke(width = (0.5f * scale).coerceAtLeast(1f)),
            )
        }

        drawThread(leftBeads)
        drawThread(rightBeads)

        leftBeads.forEachIndexed { i, (x, y) ->
            drawCircle(
                color = beadColors[i].copy(alpha = beadAlpha),
                radius = radii[i] * scale,
                center = pt(x, y),
            )
        }
        rightBeads.forEachIndexed { i, (x, y) ->
            drawCircle(
                color = beadColors[i].copy(alpha = beadAlpha),
                radius = radii[i] * scale,
                center = pt(x, y),
            )
        }
    }
}

// ── 3. Active Adhkar Session Player Pill (`AdhkarSessionPlayer.tsx`) ──────────

@Composable
fun AdhkarSessionPlayer(
    session: FfiAdhkarPlaybackSession,
    illustration: FfiAdhkarIllustrationSet?,
    assetsRootDir: File?,
    onOpenPlaying: () -> Unit,
    onTogglePlayPause: () -> Unit,
    onStop: () -> Unit,
    modifier: Modifier = Modifier,
    categories: Collection<FfiAdhkarSuperCategory> = emptyList(),
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val isPlaying = session.status == FfiAdhkarPlaybackStatus.PLAYING ||
        session.status == FfiAdhkarPlaybackStatus.LOADING
    val savedLabel = bayaanString("home:adhkar.saved")
    val displayTitle = remember(session.listId, session.listTitle, categories, strings.isRtl, savedLabel) {
        localizedAdhkarListTitle(
            listId = session.listId,
            fallbackTitle = session.listTitle,
            categories = categories,
            isRtl = strings.isRtl,
            savedLabel = savedLabel,
        )
    }
    val currentNum = bayaanNumber(session.index.toInt() + 1)
    val totalNum = bayaanNumber(session.items.size.coerceAtLeast(1))
    val positionLabel = bayaanString(
        "home:adhkar.dhikrPosition",
        mapOf("current" to currentNum, "total" to totalNum),
    )
    val openA11y = bayaanString("home:adhkar.openPlaying")
    val playPauseA11y = bayaanString(if (isPlaying) "home:adhkar.pause" else "home:adhkar.play")
    val stopA11y = bayaanString("home:adhkar.stopSession")

    val imageKey = remember(illustration, session.listId, colors.isDark) {
        if (session.listId == SAVED_ADHKAR_LIST_ID) {
            null
        } else if (colors.isDark) {
            illustration?.darkKey ?: "${session.listId}-dark"
        } else {
            illustration?.lightKey ?: "${session.listId}-light"
        }
    }
    val bitmap = rememberAdhkarIllustration(key = imageKey, assetsRootDir = assetsRootDir)

    Surface(
        modifier = modifier
            .fillMaxWidth()
            .shadow(elevation = 6.dp, shape = RoundedCornerShape(100.dp), clip = false)
            .testTag("adhkar_session_player"),
        shape = RoundedCornerShape(100.dp),
        color = colors.pillSurface,
        border = BorderStroke(1.dp, colors.text(0.10f)),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Row(
                modifier = Modifier
                    .weight(1f)
                    .clickable(onClickLabel = openA11y, onClick = onOpenPlaying)
                    .semantics {
                        role = Role.Button
                        contentDescription = "$displayTitle, $positionLabel"
                    },
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(colors.text(0.06f)),
                    contentAlignment = Alignment.Center,
                ) {
                    if (bitmap != null) {
                        Image(
                            bitmap = bitmap,
                            contentDescription = null,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxSize(),
                        )
                    } else {
                        Icon(
                            imageVector = Icons.Rounded.Bookmark,
                            contentDescription = null,
                            tint = colors.text(0.75f),
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }

                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
                ) {
                    Text(
                        text = displayTitle,
                        style = Bayaan.type.style(size = 13f, weight = FontWeight.SemiBold),
                        color = colors.text(0.85f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        text = positionLabel,
                        style = Bayaan.type.style(size = 11f, weight = FontWeight.Medium),
                        color = colors.textSecondary(0.45f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }

            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .clickable(onClickLabel = playPauseA11y, onClick = onTogglePlayPause),
                contentAlignment = Alignment.Center,
            ) {
                BayaanIconImage(
                    icon = if (isPlaying) BayaanIcon.Pause else BayaanIcon.Play,
                    contentDescription = playPauseA11y,
                    tint = colors.text,
                    modifier = Modifier.size(20.dp),
                )
            }

            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .clickable(onClickLabel = stopA11y, onClick = onStop),
                contentAlignment = Alignment.Center,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Close,
                    contentDescription = stopA11y,
                    tint = colors.text(0.60f),
                    modifier = Modifier.size(20.dp),
                )
            }
        }
    }
}

// ── 4. Play-All Header Action (`PlayAllButton.tsx`) ───────────────────────────

@Composable
fun AdhkarPlayAllButton(
    state: FfiPlayAllButtonState,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val label = when (state) {
        FfiPlayAllButtonState.IDLE -> bayaanString("player:adhkar.playAll")
        FfiPlayAllButtonState.PLAYING -> bayaanString("common:actions.pause")
        FfiPlayAllButtonState.PAUSED -> bayaanString("player:adhkar.resume")
    }
    val a11y = when (state) {
        FfiPlayAllButtonState.IDLE -> bayaanString("player:adhkar.a11y.playAll")
        FfiPlayAllButtonState.PLAYING -> bayaanString("player:adhkar.a11y.pauseAll")
        FfiPlayAllButtonState.PAUSED -> bayaanString("player:adhkar.a11y.resumeAll")
    }

    Row(
        modifier = modifier
            .clip(RoundedCornerShape(8.dp))
            .testTag("adhkar_play_all_button")
            .semantics {
                role = Role.Button
                contentDescription = a11y
            }
            .clickable(onClickLabel = a11y, onClick = onClick)
            .padding(horizontal = 6.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        BayaanIconImage(
            icon = if (state == FfiPlayAllButtonState.PLAYING) BayaanIcon.Pause else BayaanIcon.Play,
            contentDescription = null,
            tint = colors.text,
            modifier = Modifier.size(16.dp),
        )
        Text(
            text = label,
            style = Bayaan.type.style(size = 14f, weight = FontWeight.Medium),
            color = colors.text,
            maxLines = 1,
        )
    }
}

// ── 5. 3-Bar Playing Indicator (`PlayingBars.tsx`) ────────────────────────────

@Composable
fun AdhkarPlayingBars(
    animating: Boolean,
    color: Color,
    size: Dp = 12.dp,
    modifier: Modifier = Modifier,
) {
    val fractions = if (animating) {
        val transition = rememberInfiniteTransition(label = "adhkar_playing_bars")
        val f1 by transition.animateFloat(
            initialValue = 0.35f,
            targetValue = 0.95f,
            animationSpec = infiniteRepeatable(tween(420), RepeatMode.Reverse),
            label = "bar1",
        )
        val f2 by transition.animateFloat(
            initialValue = 0.90f,
            targetValue = 0.30f,
            animationSpec = infiniteRepeatable(tween(340), RepeatMode.Reverse),
            label = "bar2",
        )
        val f3 by transition.animateFloat(
            initialValue = 0.45f,
            targetValue = 0.85f,
            animationSpec = infiniteRepeatable(tween(500), RepeatMode.Reverse),
            label = "bar3",
        )
        listOf(f1, f2, f3)
    } else {
        listOf(0.45f, 0.85f, 0.60f)
    }

    Row(
        modifier = modifier.size(size),
        horizontalArrangement = Arrangement.spacedBy(1.5.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.Bottom,
    ) {
        fractions.forEach { frac ->
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight(frac.coerceIn(0.2f, 1f))
                    .clip(RoundedCornerShape(1.dp))
                    .background(color),
            )
        }
    }
}

// ── 6. Floating "Now Playing" Jump Pill (`AdhkarJumpPill.tsx`) ────────────────

enum class JumpDirection { UP, DOWN }

@Composable
fun AdhkarJumpPill(
    direction: JumpDirection?,
    playing: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    if (direction == null) return
    val colors = Bayaan.colors
    val label = bayaanString("home:adhkar.jumpToPlaying")

    Surface(
        modifier = modifier
            .height(34.dp)
            .shadow(elevation = 4.dp, shape = RoundedCornerShape(17.dp), clip = false)
            .testTag("adhkar_jump_pill"),
        shape = RoundedCornerShape(17.dp),
        color = colors.background,
        border = BorderStroke(1.dp, colors.text(0.12f)),
    ) {
        Row(
            modifier = Modifier
                .clickable(onClickLabel = label, onClick = onClick)
                .padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            AdhkarPlayingBars(
                animating = playing,
                color = colors.textSecondary,
                size = 11.dp,
            )
            Text(
                text = label,
                style = Bayaan.type.style(size = 13f, weight = FontWeight.SemiBold),
                color = colors.text,
            )
            Icon(
                imageVector = if (direction == JumpDirection.UP) {
                    Icons.Rounded.ArrowUpward
                } else {
                    Icons.Rounded.ArrowDownward
                },
                contentDescription = null,
                tint = colors.textSecondary,
                modifier = Modifier.size(14.dp),
            )
        }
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

// ── 8. Segmented Arabic & Quran Passage Text (`AdhkarArabicText.tsx`) ─────────

internal sealed interface AdhkarArabicBlock {
    data class TextBlock(val segments: List<FfiAdhkarArabicSegment>) : AdhkarArabicBlock
    data class QuranBlock(val segment: FfiAdhkarArabicSegment, val quranText: String) : AdhkarArabicBlock
}

/**
 * Partitions Rust `adhkarParseArabicSegments` output into flowing prose blocks and standalone
 * Quran passage blocks (matching `develop-ref/components/adhkar/AdhkarArabicText.tsx:42-59`).
 */
internal fun buildAdhkarArabicBlocks(
    segments: List<FfiAdhkarArabicSegment>,
    resolvedTexts: List<String>,
): List<AdhkarArabicBlock> {
    val blocks = mutableListOf<AdhkarArabicBlock>()
    for (segment in segments) {
        val qIdx = segment.quranIndex?.toInt()
        val quranText = if (qIdx != null && qIdx in resolvedTexts.indices) {
            resolvedTexts[qIdx].takeIf { it.isNotBlank() }
        } else {
            null
        }
        if (quranText != null) {
            blocks += AdhkarArabicBlock.QuranBlock(segment = segment, quranText = quranText)
            continue
        }
        val last = blocks.lastOrNull()
        if (last is AdhkarArabicBlock.TextBlock) {
            blocks[blocks.lastIndex] = AdhkarArabicBlock.TextBlock(last.segments + segment)
        } else {
            blocks += AdhkarArabicBlock.TextBlock(listOf(segment))
        }
    }
    return blocks
}

/** Joins consecutive Arabic prose segments with a single space (`AdhkarArabicText.tsx:104`). */
internal fun joinArabicTextBlockSegments(segments: List<FfiAdhkarArabicSegment>): String =
    buildString {
        segments.forEachIndexed { index, segment ->
            if (index > 0) append(' ')
            append(segment.text)
        }
    }

/**
 * Renders Adhkar Arabic prose via Rust `adhkarResolvedQuranPassages` + `adhkarParseArabicSegments`:
 * - Standard prose uses bundled `ScheherazadeNew-Regular.ttf` with `' '` between adjacent segments
 * - Quranic passages (`quranIndex != null`) render as separate blocks in bundled Hafs
 *   `DigitalKhattQuranicV1.otf` with `(fontSizeSp * 0.40f).dp` vertical spacing (`AdhkarArabicText.tsx:118`)
 * - Narration segments render at `0.80x` in `textSecondary`
 * - Addition segments render at `0.75` alpha
 * - Physically right-aligned in both LTR and RTL locales (`DhikrReader.tsx:291-294`).
 */
@Composable
fun AdhkarArabicText(
    dhikrId: String,
    arabic: String,
    fontSizeSp: Float,
    backend: AdhkarBackend,
    assetsRootDir: File?,
    modifier: Modifier = Modifier,
    textAlign: TextAlign = TextAlign.Right,
    lineHeightMultiplier: Float = 1.8f,
    maxLines: Int = Int.MAX_VALUE,
    overflow: TextOverflow = TextOverflow.Clip,
) {
    val context = LocalContext.current
    val colors = Bayaan.colors
    val scheherazade = remember(context, assetsRootDir) {
        AdhkarAssets.scheherazadeFontFamily(context, assetsRootDir)
    }
    val digitalKhatt = remember(context, assetsRootDir) {
        AdhkarAssets.digitalKhattFontFamily(context, assetsRootDir)
    }

    val passagesCache = LocalAdhkarQuranPassagesCache.current
    val hasCachedPassages = remember(dhikrId, passagesCache) {
        passagesCache?.contains(dhikrId) == true
    }
    val initialPassages = remember(dhikrId, passagesCache, hasCachedPassages) {
        if (hasCachedPassages) passagesCache?.get(dhikrId) else null
    }
    val passages by produceState(
        initialValue = initialPassages,
        key1 = dhikrId,
        key2 = backend,
        key3 = hasCachedPassages,
    ) {
        if (hasCachedPassages) {
            value = initialPassages
        } else {
            val fetched = withContext(Dispatchers.IO) {
                runCatching { backend.resolvedQuranPassages(dhikrId) }.getOrNull()
            }
            passagesCache?.put(dhikrId, fetched)
            value = fetched
        }
    }

    val blocks = remember(dhikrId, arabic, backend, passages) {
        val ranges = passages?.ranges.orEmpty()
        val resolvedTexts = passages?.resolvedTexts.orEmpty()
        val segments = runCatching { backend.parseArabicSegments(arabic, ranges) }.getOrNull().orEmpty()
        if (segments.isEmpty()) {
            emptyList()
        } else {
            buildAdhkarArabicBlocks(segments, resolvedTexts)
        }
    }

    fun buildTextAnnotated(segments: List<FfiAdhkarArabicSegment>): AnnotatedString = buildAnnotatedString {
        segments.forEachIndexed { index, segment ->
            val style = when (segment.kind) {
                FfiAdhkarSegmentKind.NARRATION -> SpanStyle(
                    fontFamily = scheherazade,
                    fontSize = (fontSizeSp * 0.80f).sp,
                    color = colors.textSecondary,
                )
                FfiAdhkarSegmentKind.ADDITION -> SpanStyle(
                    fontFamily = scheherazade,
                    fontSize = fontSizeSp.sp,
                    color = colors.text.copy(alpha = 0.75f),
                )
                FfiAdhkarSegmentKind.DHIKR -> SpanStyle(
                    fontFamily = scheherazade,
                    fontSize = fontSizeSp.sp,
                    color = colors.text,
                )
            }
            withStyle(style) {
                if (index > 0) append(' ')
                append(segment.text)
            }
        }
    }

    val baseProseStyle = TextStyle(
        fontFamily = scheherazade,
        fontSize = fontSizeSp.sp,
        lineHeight = (fontSizeSp * lineHeightMultiplier).sp,
        color = colors.text,
        textAlign = textAlign,
        textDirection = TextDirection.Rtl,
    )

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        if (blocks.isEmpty()) {
            Text(
                text = arabic,
                style = baseProseStyle,
                maxLines = maxLines,
                overflow = overflow,
                modifier = modifier.fillMaxWidth(),
            )
        } else if (blocks.all { it is AdhkarArabicBlock.TextBlock }) {
            val allSegments = remember(blocks) {
                blocks.flatMap { (it as AdhkarArabicBlock.TextBlock).segments }
            }
            val annotated = remember(allSegments, fontSizeSp, colors.text, colors.textSecondary, scheherazade) {
                buildTextAnnotated(allSegments)
            }
            Text(
                text = annotated,
                style = baseProseStyle,
                maxLines = maxLines,
                overflow = overflow,
                modifier = modifier.fillMaxWidth(),
            )
        } else {
            Column(
                modifier = modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy((fontSizeSp * 0.40f).dp),
            ) {
                for (block in blocks) {
                    when (block) {
                        is AdhkarArabicBlock.TextBlock -> {
                            val annotated = remember(
                                block.segments,
                                fontSizeSp,
                                colors.text,
                                colors.textSecondary,
                                scheherazade,
                            ) {
                                buildTextAnnotated(block.segments)
                            }
                            Text(
                                text = annotated,
                                style = baseProseStyle,
                                maxLines = maxLines,
                                overflow = overflow,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                        is AdhkarArabicBlock.QuranBlock -> {
                            val quranSize = if (block.segment.kind == FfiAdhkarSegmentKind.NARRATION) {
                                fontSizeSp * 0.80f
                            } else {
                                fontSizeSp
                            }
                            val quranColor = when (block.segment.kind) {
                                FfiAdhkarSegmentKind.NARRATION -> colors.textSecondary
                                FfiAdhkarSegmentKind.ADDITION -> colors.text.copy(alpha = 0.75f)
                                FfiAdhkarSegmentKind.DHIKR -> colors.text
                            }
                            Text(
                                text = block.quranText,
                                style = TextStyle(
                                    fontFamily = digitalKhatt,
                                    fontSize = quranSize.sp,
                                    lineHeight = (quranSize * lineHeightMultiplier).sp,
                                    color = quranColor,
                                    textAlign = textAlign,
                                    textDirection = TextDirection.Rtl,
                                ),
                                maxLines = maxLines,
                                overflow = overflow,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                    }
                }
            }
        }
    }
}

// ── 9. Segmented Translation & Transliteration Text (`AdhkarLatinText.tsx`) ───

enum class AdhkarLatinVariant { TRANSLATION, TRANSLITERATION }

/** Exact separator rule matching `develop-ref/components/adhkar/AdhkarLatinText.tsx:64-66`. */
internal fun adhkarTranslationSeparator(
    kind: FfiAdhkarTranslationSegmentKind,
    segmentText: String,
): String {
    val isPureDigits = segmentText.isNotEmpty() && segmentText.all { it in '0'..'9' }
    return if (kind == FfiAdhkarTranslationSegmentKind.REFERENCE && !isPureDigits) "\n" else " "
}

/** Joins Rust `adhkarSegmentTranslation` output with exact `' '` / `'\n'` separators. */
internal fun joinAdhkarTranslationSegments(segments: List<FfiAdhkarTranslationSegment>): String =
    buildString {
        segments.forEachIndexed { index, seg ->
            if (index > 0) append(adhkarTranslationSeparator(seg.kind, seg.text))
            append(seg.text)
        }
    }

/** Joins Rust `adhkarParseArabicSegments` transliteration output with `' '` separators. */
internal fun joinAdhkarTransliterationSegments(segments: List<FfiAdhkarArabicSegment>): String =
    buildString {
        segments.forEachIndexed { index, seg ->
            if (index > 0) append(' ')
            append(seg.text)
        }
    }

@Composable
fun AdhkarLatinText(
    text: String,
    variant: AdhkarLatinVariant,
    fontSizeSp: Float,
    color: Color,
    backend: AdhkarBackend,
    modifier: Modifier = Modifier,
    textAlign: TextAlign = TextAlign.Start,
    lineHeightSp: Float = fontSizeSp * 1.55f,
    fontStyle: FontStyle = if (variant == AdhkarLatinVariant.TRANSLITERATION) {
        FontStyle.Italic
    } else {
        FontStyle.Normal
    },
) {
    val baseFontFamily = Bayaan.type.family
    val mutedColor = remember(color) { color.copy(alpha = (color.alpha * 0.70f).coerceIn(0f, 1f)) }
    val additionColor = remember(color) { color.copy(alpha = (color.alpha * 0.75f).coerceIn(0f, 1f)) }

    val annotated = remember(text, variant, fontSizeSp, color, mutedColor, additionColor, baseFontFamily) {
        buildAnnotatedString {
            when (variant) {
                AdhkarLatinVariant.TRANSLATION -> {
                    val segments = runCatching { backend.segmentTranslation(text) }.getOrNull()
                    if (segments.isNullOrEmpty()) {
                        append(text)
                    } else {
                        segments.forEachIndexed { index, seg ->
                            val prefix = if (index > 0) adhkarTranslationSeparator(seg.kind, seg.text) else ""
                            when (seg.kind) {
                                FfiAdhkarTranslationSegmentKind.NARRATION -> {
                                    withStyle(
                                        SpanStyle(
                                            fontSize = (fontSizeSp * 0.85f).sp,
                                            color = mutedColor,
                                        ),
                                    ) {
                                        append(prefix)
                                        append(seg.text)
                                    }
                                }
                                FfiAdhkarTranslationSegmentKind.REFERENCE -> {
                                    withStyle(
                                        SpanStyle(
                                            fontSize = (fontSizeSp * 0.75f).sp,
                                            color = mutedColor,
                                        ),
                                    ) {
                                        append(prefix)
                                        append(seg.text)
                                    }
                                }
                                FfiAdhkarTranslationSegmentKind.DHIKR -> {
                                    withStyle(SpanStyle(color = color)) {
                                        append(prefix)
                                        append(seg.text)
                                    }
                                }
                            }
                        }
                    }
                }
                AdhkarLatinVariant.TRANSLITERATION -> {
                    val segments = runCatching { backend.parseArabicSegments(text, emptyList()) }.getOrNull()
                    if (segments.isNullOrEmpty()) {
                        append(text)
                    } else {
                        segments.forEachIndexed { index, seg ->
                            val prefix = if (index > 0) " " else ""
                            when (seg.kind) {
                                FfiAdhkarSegmentKind.NARRATION -> {
                                    withStyle(
                                        SpanStyle(
                                            fontSize = (fontSizeSp * 0.85f).sp,
                                            color = mutedColor,
                                        ),
                                    ) {
                                        append(prefix)
                                        append(seg.text)
                                    }
                                }
                                FfiAdhkarSegmentKind.ADDITION -> {
                                    withStyle(SpanStyle(color = additionColor)) {
                                        append(prefix)
                                        append(seg.text)
                                    }
                                }
                                FfiAdhkarSegmentKind.DHIKR -> {
                                    withStyle(SpanStyle(color = color)) {
                                        append(prefix)
                                        append(seg.text)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Text(
        text = annotated,
        style = Bayaan.type.style(
            size = fontSizeSp,
            weight = FontWeight.Normal,
            lineHeight = lineHeightSp,
        ).copy(fontStyle = fontStyle)
            .withContentDirection(textAlign, LocalLayoutDirection.current),
        color = color,
        modifier = modifier.fillMaxWidth(),
    )
}

/**
 * The text takes its base direction from its own first letter, not from the layout, so an English
 * sentence keeps its punctuation in place in the Arabic UI (`DhikrReader.tsx`). [textAlign] Start
 * stays on the side where the layout starts.
 */
internal fun TextStyle.withContentDirection(textAlign: TextAlign, layoutDirection: LayoutDirection): TextStyle =
    copy(
        textDirection = TextDirection.Content,
        textAlign = when {
            textAlign != TextAlign.Start -> textAlign
            layoutDirection == LayoutDirection.Rtl -> TextAlign.Right
            else -> TextAlign.Left
        },
    )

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

// ── 11. Exact Concentric Circular Tasbeeh Counter (STRICTLY ZERO SVG/Canvas Arc!) ─

/**
 * Exact concentric circular Tasbeeh counter matching `components/adhkar/TasbeehCounter.tsx`
 * and `VISUAL_SPEC_M5_M6_M7.json` (`m6_home_and_adhkar.tasbeeh_counter`):
 * - STRICTLY ZERO SVG or `Canvas.drawArc` progress ring!
 * - `200dp` outer circle (`4dp` border: `#22C55E` at target else active accent `@ 0.30`;
 *   fill `#22C55E @ 0.10` else active accent `@ 0.08`) + full-size translucent circle overlay
 *   (`#22C55E @ 0.15` else active accent `@ 0.10`)
 * - `170dp` inner circle (`theme.card`, `1dp` border `border @ 0.20`)
 * - Forced-LTR numeric display: `count / target` (`52sp` Bold / `24sp` Regular / `24sp` Medium)
 * - Status indicator: green check-circle + `Complete` at target, else `Tap to count`
 * - Percentage label (`11sp`, `textSecondary @ 0.70`)
 * - Tap scale animation (`1.0 -> 0.95` 50ms -> `1.0` 100ms) + single haptic per tap
 *   (light tick on normal tap, double-pulse success on exact target completion, medium on reset)
 * - Centered Reset button (`refresh-cw` + `Reset`), persisted strictly in Rust `UserDb`.
 */
@Composable
fun TasbeehCounter(
    count: Int,
    targetCount: Int,
    onIncrement: () -> Int,
    onReset: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current
    val coroutineScope = rememberCoroutineScope()

    val safeTarget = targetCount.coerceAtLeast(1)
    val safeCount = count.coerceAtLeast(0)
    val targetReached = safeCount >= safeTarget
    val progress = (safeCount.toFloat() / safeTarget.toFloat()).coerceIn(0f, 1f)
    val percentInt = (progress * 100f).roundToInt()

    val scaleAnim = remember { Animatable(1f) }
    val interactionSource = remember { MutableInteractionSource() }
    val activeAccent = colors.adhkarActiveAccent()

    val outerBg = if (targetReached) {
        TASBEEH_SUCCESS_GREEN.copy(alpha = 0.10f)
    } else {
        activeAccent.copy(alpha = 0.08f)
    }
    val outerBorder = if (targetReached) {
        TASBEEH_SUCCESS_GREEN
    } else {
        activeAccent.copy(alpha = 0.30f)
    }
    val overlayBg = if (targetReached) {
        TASBEEH_SUCCESS_GREEN.copy(alpha = 0.15f)
    } else {
        activeAccent.copy(alpha = 0.10f)
    }
    val countColor = if (targetReached) TASBEEH_SUCCESS_GREEN else activeAccent

    val countStr = bayaanNumber(safeCount)
    val targetStr = bayaanNumber(safeTarget)
    val percentStr = bayaanString(
        "player:adhkar.tasbeeh.percent",
        mapOf("value" to bayaanNumber(percentInt)),
    )
    val a11yLabel = bayaanString(
        "player:adhkar.tasbeeh.a11yLabel",
        mapOf("current" to countStr, "target" to targetStr),
    )
    val a11yHint = bayaanString("player:adhkar.tasbeeh.a11yHint")
    val completeLabel = bayaanString("player:adhkar.tasbeeh.complete")
    val tapToCountLabel = bayaanString("player:adhkar.tasbeeh.tapToCount")
    val resetLabel = bayaanString("common:actions.reset")
    val resetA11yLabel = bayaanString("player:adhkar.tasbeeh.resetA11yLabel")

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(vertical = 20.dp)
            .testTag("tasbeeh_counter"),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        // Concentric circular tap area (200dp outer + translucent overlay + 170dp inner card)
        Box(
            modifier = Modifier
                .scale(scaleAnim.value)
                .size(200.dp)
                .clip(CircleShape)
                .background(outerBg)
                .border(width = 4.dp, color = outerBorder, shape = CircleShape)
                .testTag("tasbeeh_tap_circle")
                .semantics {
                    role = Role.Button
                    contentDescription = a11yLabel
                    stateDescription = if (targetReached) completeLabel else a11yHint
                }
                .clickable(
                    interactionSource = interactionSource,
                    indication = null,
                    onClickLabel = a11yHint,
                ) {
                    coroutineScope.launch {
                        scaleAnim.animateTo(0.95f, animationSpec = tween(durationMillis = 50))
                        scaleAnim.animateTo(1.0f, animationSpec = tween(durationMillis = 100))
                    }
                    val newCount = onIncrement()
                    if (newCount == safeTarget) {
                        AdhkarHaptics.targetComplete(context, haptic)
                    } else {
                        AdhkarHaptics.lightTap(context, haptic)
                    }
                },
            contentAlignment = Alignment.Center,
        ) {
            // Translucent progress overlay (matches TasbeehCounter.tsx:109-118 — NO SVG arc!)
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .clip(CircleShape)
                    .background(overlayBg),
            )

            // Inner 170dp circle
            Column(
                modifier = Modifier
                    .size(170.dp)
                    .clip(CircleShape)
                    .background(colors.card)
                    .border(width = 1.dp, color = colors.border.copy(alpha = 0.20f), shape = CircleShape)
                    .padding(horizontal = 12.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                // Forced-LTR count / target display so Arabic RTL does not invert numerator/denominator
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                    Row(
                        verticalAlignment = Alignment.Bottom,
                        horizontalArrangement = Arrangement.Center,
                    ) {
                        Text(
                            text = countStr,
                            style = Bayaan.type.style(size = 52f, weight = FontWeight.Bold, lineHeight = 56f),
                            color = countColor,
                            modifier = Modifier.alignByBaseline(),
                        )
                        Text(
                            text = " / ",
                            style = Bayaan.type.style(size = 24f, weight = FontWeight.Normal),
                            color = colors.textSecondary,
                            modifier = Modifier.alignByBaseline(),
                        )
                        Text(
                            text = targetStr,
                            style = Bayaan.type.style(size = 24f, weight = FontWeight.Medium),
                            color = colors.textSecondary,
                            modifier = Modifier.alignByBaseline(),
                        )
                    }
                }

                Spacer(modifier = Modifier.height(6.dp))

                if (targetReached) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Icon(
                            imageVector = FeatherCheckCircleVector,
                            contentDescription = null,
                            tint = TASBEEH_SUCCESS_GREEN,
                            modifier = Modifier.size(20.dp),
                        )
                        Text(
                            text = completeLabel,
                            style = Bayaan.type.style(size = 13f, weight = FontWeight.SemiBold),
                            color = TASBEEH_SUCCESS_GREEN,
                        )
                    }
                } else {
                    Text(
                        text = tapToCountLabel,
                        style = Bayaan.type.style(size = 13f, weight = FontWeight.Normal),
                        color = colors.textSecondary,
                    )
                }

                Spacer(modifier = Modifier.height(4.dp))

                Text(
                    text = percentStr,
                    style = Bayaan.type.style(size = 11f, weight = FontWeight.Normal),
                    color = colors.textSecondary(0.70f),
                )
            }
        }

        Spacer(modifier = Modifier.height(20.dp))

        // Centered Reset button (`TasbeehCounter.tsx:167-182`)
        Surface(
            shape = RoundedCornerShape(8.dp),
            color = colors.border.copy(alpha = 0.10f),
            modifier = Modifier.testTag("tasbeeh_reset_button"),
        ) {
            Row(
                modifier = Modifier
                    .clickable(onClickLabel = resetA11yLabel) {
                        onReset()
                        AdhkarHaptics.mediumImpact(context, haptic)
                    }
                    .padding(horizontal = 16.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Icon(
                    imageVector = FeatherRefreshCwVector,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(18.dp),
                )
                Text(
                    text = resetLabel,
                    style = Bayaan.type.style(size = 14f, weight = FontWeight.Medium),
                    color = colors.textSecondary,
                )
            }
        }
    }
}
