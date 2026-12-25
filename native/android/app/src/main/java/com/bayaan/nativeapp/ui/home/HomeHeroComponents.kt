package com.bayaan.nativeapp.ui.home

import android.content.Context
import kotlinx.coroutines.delay
import android.provider.Settings
import android.view.HapticFeedbackConstants
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiBrowseAllHeroCard
import com.bayaan.core.ffi.FfiIpadShelfLayout
import com.bayaan.core.ffi.FfiRandomRecitationHeroCard
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalPageCovered
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.TypographyRules
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.min

/** Responsive page padding matching `develop-ref/components/RecitersView.tsx:100,856` (`SHELF_PADDING = 16dp`, `top = 0dp` after status-bar inset). */
@Immutable
internal data class HomePageSpacing(
    val topPadding: Dp,
    val horizontalPadding: Dp,
) {
    companion object {
        fun forWidth(paneWidthDp: Int): HomePageSpacing = HomePageSpacing(
            topPadding = 0.dp,
            horizontalPadding = 16.dp,
        )
    }
}

/**
 * Exact `moderateScale(size, factor = 0.5)` matching `develop-ref/utils/responsive.ts`
 * (capped at `430dp` phone width so tablets never inflate phone typography/heights).
 */
internal fun homeModerateScale(sizeDp: Float, screenWidthDp: Int, factor: Float = 0.5f): Dp {
    val scale = TypographyRules.scaleFactor(screenWidthDp.toFloat())
    return (sizeDp + (sizeDp * scale - sizeDp) * factor).dp
}

/** Horizontal shelf card dimensions consuming Rust's [FfiIpadShelfLayout] (`peek = 0.3`). */
internal object HomeShelfSizing {
    @Immutable
    data class CardSize(val width: Dp, val height: Dp)

    fun cardSize(
        tabletLayout: FfiIpadShelfLayout?,
        phoneWidth: Dp,
        phoneHeight: Dp,
    ): CardSize {
        if (tabletLayout == null) {
            return CardSize(width = phoneWidth, height = phoneHeight)
        }
        val width = tabletLayout.cardWidth.toFloat().coerceAtLeast(120f)
        val aspect = if (phoneWidth.value > 0f) phoneHeight.value / phoneWidth.value else 1f
        return CardSize(width = width.dp, height = (width * aspect).dp)
    }

    fun avatarDiameter(
        tabletLayout: FfiIpadShelfLayout?,
        phoneDiameter: Dp,
    ): Dp {
        if (tabletLayout == null) return phoneDiameter
        return (tabletLayout.avatarWidth.toFloat() - 6f).coerceAtLeast(phoneDiameter.value).dp
    }
}

/** Checks Android system animator duration scale so reduced-motion users see static tiles. */
internal fun isReducedMotionEnabled(context: Context): Boolean = runCatching {
    Settings.Global.getFloat(
        context.contentResolver,
        Settings.Global.ANIMATOR_DURATION_SCALE,
        1f,
    ) == 0f
}.getOrDefault(false)

/**
 * Top Home Hero container (`components/hero/HeroSection.tsx` + `RecitersHero.tsx`):
 * - Phone: `BrowseAllHero` (150dp) stacked above `RandomRecitationHero` (75dp) with `10.dp` gap.
 * - Tablet (`min(w, h) >= 600dp`): **2:1 horizontal row** at `150.dp` height (`BrowseAllHero` 2fr,
 *   `RandomRecitationHero` 1fr).
 */
@Composable
internal fun HomeHeroSection(
    browseAllHero: FfiBrowseAllHeroCard,
    randomHero: FfiRandomRecitationHeroCard,
    sessionSeed: Long,
    isTablet: Boolean,
    isScreenActive: Boolean,
    isRandomLoading: Boolean,
    horizontalPadding: Dp,
    animateMosaic: Boolean,
    onBrowseAllPress: () -> Unit,
    onRandomRecitationPress: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val screenWidthDp = LocalConfiguration.current.screenWidthDp
    val phoneHeroGap = homeModerateScale(10f, screenWidthDp)
    val tabletHeroGap = horizontalPadding
    val browseHeight = homeModerateScale(
        (browseAllHero.heightPt.toInt().takeIf { it > 0 } ?: 150).toFloat(),
        screenWidthDp,
    )

    Box(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = horizontalPadding)
            .padding(bottom = 16.dp)
            .testTag("home_hero_section"),
    ) {
        if (isTablet) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(browseHeight)
                    .testTag("home_tablet_hero_row"),
                horizontalArrangement = Arrangement.spacedBy(tabletHeroGap),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                BrowseAllHeroCard(
                    model = browseAllHero,
                    sessionSeed = sessionSeed,
                    isScreenActive = isScreenActive,
                    animateMosaic = animateMosaic,
                    onPress = onBrowseAllPress,
                    modifier = Modifier
                        .weight(2f)
                        .fillMaxHeight(),
                )
                RandomRecitationHeroCard(
                    model = randomHero,
                    fillHeight = true,
                    isLoading = isRandomLoading,
                    onPress = onRandomRecitationPress,
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight(),
                )
            }
        } else {
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(phoneHeroGap),
            ) {
                BrowseAllHeroCard(
                    model = browseAllHero,
                    sessionSeed = sessionSeed,
                    isScreenActive = isScreenActive,
                    animateMosaic = animateMosaic,
                    onPress = onBrowseAllPress,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(browseHeight),
                )
                RandomRecitationHeroCard(
                    model = randomHero,
                    fillHeight = false,
                    isLoading = isRandomLoading,
                    onPress = onRandomRecitationPress,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }
    }
}

@Immutable
private data class MosaicColumnConfig(
    val speedMs: Double,
    val startOffset: Float,
)

@Immutable
private data class MosaicTileSpec(
    val colorIndex: Int,
    val alpha: Float,
)

private const val MOSAIC_STEP_MS = 100L

private val BROWSE_HERO_TILE_COLORS: List<Color> = listOf(
    Color(0xFFFBBF24),
    Color(0xFFEF4444),
    Color(0xFF8B5CF6),
    Color(0xFF34D399),
    Color(0xFF38BDF8),
    Color(0xFFEC4899),
    Color(0xFFF97316),
    Color(0xFF06B6D4),
    Color(0xFFA78BFA),
    Color(0xFFFB923C),
    Color(0xFF4ADE80),
    Color(0xFFF472B6),
)

private val BROWSE_HERO_COLUMN_CONFIGS: List<MosaicColumnConfig> = listOf(
    MosaicColumnConfig(180_000.0, 0f),
    MosaicColumnConfig(200_000.0, 30f),
    MosaicColumnConfig(160_000.0, 60f),
    MosaicColumnConfig(210_000.0, 15f),
    MosaicColumnConfig(190_000.0, 45f),
    MosaicColumnConfig(170_000.0, 70f),
    MosaicColumnConfig(220_000.0, 25f),
    MosaicColumnConfig(185_000.0, 55f),
    MosaicColumnConfig(195_000.0, 10f),
    MosaicColumnConfig(175_000.0, 40f),
    MosaicColumnConfig(205_000.0, 65f),
    MosaicColumnConfig(165_000.0, 20f),
    MosaicColumnConfig(215_000.0, 50f),
    MosaicColumnConfig(180_000.0, 35f),
    MosaicColumnConfig(200_000.0, 5f),
    MosaicColumnConfig(190_000.0, 60f),
    MosaicColumnConfig(170_000.0, 22f),
    MosaicColumnConfig(210_000.0, 48f),
    MosaicColumnConfig(185_000.0, 12f),
    MosaicColumnConfig(195_000.0, 58f),
)

private fun generateMosaicColumnTiles(
    seed: Long,
    colIndex: Int,
    count: Int,
): List<MosaicTileSpec> {
    var s = seed + colIndex.toLong() * 7919L
    fun nextRand(): Double {
        s = (s * 16807L + 11L) % 2_147_483_647L
        if (s < 0L) s += 2_147_483_647L
        return (s and 0x7FFF_FFFFL).toDouble() / 2_147_483_647.0
    }
    return List(count) {
        val colorIndex = floor(nextRand() * BROWSE_HERO_TILE_COLORS.size).toInt()
            .coerceIn(0, BROWSE_HERO_TILE_COLORS.lastIndex)
        val alpha = (0.15 + nextRand() * 0.25).toFloat()
        MosaicTileSpec(colorIndex = colorIndex, alpha = alpha)
    }
}

/**
 * `BrowseAllHero` card (`components/hero/BrowseAllHero.tsx`):
 * `150dp` solid themed surface with 20 drifting vertical mosaic columns, uppercase label,
 * title, and RTL-mirrored chevron.
 */
@Composable
internal fun BrowseAllHeroCard(
    model: FfiBrowseAllHeroCard,
    sessionSeed: Long,
    isScreenActive: Boolean,
    animateMosaic: Boolean,
    onPress: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val screenWidthDp = LocalConfiguration.current.screenWidthDp
    val isDark = colors.isDark
    val reduceMotion = remember(context) { isReducedMotionEnabled(context) }

    val heroTheme = model.theme
    val bgColor = parseHexColor(if (isDark) heroTheme.bgStart else heroTheme.bgLightStart)
    val labelColor = parseHexColor(if (isDark) heroTheme.accentDim else heroTheme.accentDark)
    val titleColor = parseHexColor(if (isDark) heroTheme.accentLight else heroTheme.accentDark)
    val chevronColor = parseHexColor(if (isDark) heroTheme.accent else heroTheme.accentDark)
    val tileOpacity = if (isDark) 0.12f else 0.18f

    val radius = homeModerateScale(
        (model.borderRadiusPt.toInt().takeIf { it > 0 } ?: 20).toFloat(),
        screenWidthDp,
    )
    val tileSizeDp = homeModerateScale(16f, screenWidthDp)
    val tileRadiusDp = homeModerateScale(3f, screenWidthDp)
    val tileGapDp = homeModerateScale(3f, screenWidthDp)
    val cardHeightDp = homeModerateScale(
        (model.heightPt.toInt().takeIf { it > 0 } ?: 150).toFloat(),
        screenWidthDp,
    )
    val columnsCount = model.animatedColumnCount.toInt().coerceIn(1, BROWSE_HERO_COLUMN_CONFIGS.size)
    val precomputedColumnCount = maxOf(columnsCount, 64)
    val tilesPerColumn = remember(cardHeightDp, tileSizeDp, tileGapDp) {
        val step = (tileSizeDp + tileGapDp).value.coerceAtLeast(1f)
        maxOf(12, ceil(cardHeightDp.value / step).toInt() + 4)
    }
    val precomputedColumns = remember(sessionSeed, precomputedColumnCount, tilesPerColumn) {
        List(precomputedColumnCount) { col ->
            generateMosaicColumnTiles(sessionSeed, col, tilesPerColumn)
        }
    }

    var elapsedMs by remember { mutableLongStateOf(0L) }
    val shouldAnimate = animateMosaic && isScreenActive && !reduceMotion && !LocalPageCovered.current
    LaunchedEffect(shouldAnimate) {
        if (!shouldAnimate) return@LaunchedEffect
        var startNanos = -1L
        while (true) {
            withFrameNanos { frameTimeNanos ->
                if (startNanos < 0L) startNanos = frameTimeNanos
                elapsedMs = (frameTimeNanos - startNanos) / 1_000_000L
            }
            // The tiles move about one dp a second: more steps than this cannot be seen, but cost battery.
            delay(MOSAIC_STEP_MS)
        }
    }

    val rawLabel = resolveHomeI18nKey(model.labelI18nKey, strings, model.labelEn)
    val labelText = if (strings.isRtl) rawLabel else rawLabel.uppercase()
    val titleText = resolveHomeI18nKey(model.titleI18nKey, strings, model.titleEn)

    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()
    val pressScale by animateFloatAsState(
        targetValue = if (isPressed) 0.98f else 1f,
        animationSpec = spring(dampingRatio = 0.7f, stiffness = 400f),
        label = "browseHeroScale",
    )

    val shape = RoundedCornerShape(radius)
    Box(
        modifier = modifier
            .graphicsLayer {
                scaleX = pressScale
                scaleY = pressScale
            }
            .clip(shape)
            .background(bgColor, shape)
            .semantics(mergeDescendants = true) {
                contentDescription = "$labelText, $titleText"
            }
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                role = Role.Button,
                onClick = onPress,
            )
            .testTag("home_browse_all_hero"),
        contentAlignment = Alignment.BottomStart,
    ) {
        Canvas(modifier = Modifier.fillMaxSize().graphicsLayer()) {
            val tileSizePx = tileSizeDp.toPx()
            val tileRadiusPx = tileRadiusDp.toPx()
            val tileGapPx = tileGapDp.toPx()
            val tileStepPx = (tileSizePx + tileGapPx).coerceAtLeast(1f)
            val visibleColumns = maxOf(columnsCount, ceil(size.width / tileStepPx).toInt() + 2)
            val totalMosaicWidth = visibleColumns * tileSizePx + (visibleColumns - 1) * tileGapPx
            val originX = (size.width - totalMosaicWidth) * 0.5f
            val singleSetHeight = tilesPerColumn * tileStepPx
            val corner = CornerRadius(tileRadiusPx, tileRadiusPx)
            val tileRectSize = Size(tileSizePx, tileSizePx)

            for (col in 0 until visibleColumns) {
                val cfg = BROWSE_HERO_COLUMN_CONFIGS[col % BROWSE_HERO_COLUMN_CONFIGS.size]
                val progress = if (shouldAnimate) elapsedMs.toDouble() / cfg.speedMs else 0.0
                val rawScroll = cfg.startOffset.dp.toPx() + (progress * singleSetHeight).toFloat()
                val offset = if (singleSetHeight > 0f) rawScroll % singleSetHeight else 0f
                val x = originX + col * tileStepPx
                if (x + tileSizePx < 0f || x > size.width) continue
                val tiles = precomputedColumns[col % precomputedColumns.size]

                for (pass in 0 until 2) {
                    val baseY = pass * singleSetHeight - offset
                    for (row in tiles.indices) {
                        val y = baseY + row * tileStepPx
                        if (y + tileSizePx < 0f || y > size.height) continue
                        val tile = tiles[row]
                        drawRoundRect(
                            color = BROWSE_HERO_TILE_COLORS[tile.colorIndex]
                                .copy(alpha = tile.alpha * tileOpacity),
                            topLeft = Offset(x, y),
                            size = tileRectSize,
                            cornerRadius = corner,
                        )
                    }
                }
            }
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = homeModerateScale(16f, screenWidthDp))
                .padding(bottom = homeModerateScale(14f, screenWidthDp)),
            verticalAlignment = Alignment.Bottom,
        ) {
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(homeModerateScale(2f, screenWidthDp)),
            ) {
                Text(
                    text = labelText,
                    style = Bayaan.type.style(
                        size = 9f,
                        weight = FontWeight.Bold,
                        letterSpacing = if (strings.isRtl) 0.sp else 1.2.sp,
                    ),
                    color = labelColor,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = titleText,
                    style = Bayaan.type.style(
                        size = 14f,
                        weight = FontWeight.SemiBold,
                    ),
                    color = titleColor,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }

            val chevronSize = homeModerateScale(16f, screenWidthDp)
            Box(
                modifier = Modifier
                    .padding(start = homeModerateScale(8f, screenWidthDp), bottom = 2.dp)
                    .size(chevronSize)
                    .graphicsLayer { scaleX = if (strings.isRtl) -1f else 1f }
                    .drawWithCache {
                        val sx = size.width / 24f
                        val sy = size.height / 24f
                        val path = Path().apply {
                            moveTo(9f * sx, 6f * sy)
                            lineTo(15f * sx, 12f * sy)
                            lineTo(9f * sx, 18f * sy)
                        }
                        val stroke = Stroke(
                            width = 2.5f * sx,
                            cap = StrokeCap.Round,
                            join = StrokeJoin.Round,
                        )
                        onDrawBehind {
                            drawPath(
                                path = path,
                                color = chevronColor,
                                style = stroke,
                            )
                        }
                    },
            )
        }
    }
}

/** Exact verified `home:randomHero.*` pairs matching `develop-ref/components/hero/random-recitation/types.ts:85-134`. */
private val RANDOM_HERO_I18N_PAIRS: List<Pair<String, String>> = listOf(
    "home:randomHero.shuffleListen" to "home:randomHero.letQuranSurprise",
    "home:randomHero.discover" to "home:randomHero.hearSomethingNew",
    "home:randomHero.explore" to "home:randomHero.discoverNewVoice",
    "home:randomHero.randomRecitation" to "home:randomHero.surpriseMe",
    "home:randomHero.shuffleListen" to "home:randomHero.exploreUnexpected",
    "home:randomHero.randomMix" to "home:randomHero.chosenForMoment",
)

internal fun localizedRandomHeroCopy(
    model: FfiRandomRecitationHeroCard,
    strings: BayaanStrings,
): Pair<String, String> {
    val idx = (model.variantIndex.toInt() % RANDOM_HERO_I18N_PAIRS.size)
        .coerceIn(0, RANDOM_HERO_I18N_PAIRS.lastIndex)
    val (labelKey, subtitleKey) = RANDOM_HERO_I18N_PAIRS[idx]
    val label = strings.get(labelKey, fallback = model.labelEn)
    val subtitle = strings.get(subtitleKey, fallback = model.subtitleEn)
    return label to subtitle
}

/**
 * `RandomRecitationHero` card (`components/hero/RandomRecitationHero.tsx` + `FWRibbonBackground`):
 * `75dp` compact height on phone (fills `150dp` on tablet 2:1 row), 3-curve rainbow Bezier
 * canvas, localized variant copy, and haptic feedback on press.
 */
@Composable
internal fun RandomRecitationHeroCard(
    model: FfiRandomRecitationHeroCard,
    fillHeight: Boolean,
    isLoading: Boolean,
    onPress: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val view = LocalView.current
    val screenWidthDp = LocalConfiguration.current.screenWidthDp
    val isDark = colors.isDark

    val baseBg = parseHexColor(
        if (isDark) model.darkBaseHex else model.lightBaseHex,
        fallback = if (isDark) Color(0xFF111118) else Color(0xFFF0EFF5),
    )
    val labelColor = if (isDark) Color.White.copy(alpha = 0.50f) else Color.Black.copy(alpha = 0.45f)
    val subtitleColor = if (isDark) Color.White else Color(0xFF1A1A2E)

    val radius = homeModerateScale(
        (model.borderRadiusPt.toInt().takeIf { it > 0 } ?: 20).toFloat(),
        screenWidthDp,
    )
    val innerPadding = homeModerateScale(
        (model.paddingPt.toInt().takeIf { it > 0 } ?: 14).toFloat(),
        screenWidthDp,
    )
    val compactHeight = homeModerateScale(
        (model.heightPt.toInt().takeIf { it > 0 } ?: 75).toFloat(),
        screenWidthDp,
    )

    val (rawLabel, subtitleText) = localizedRandomHeroCopy(model, strings)
    val labelText = if (strings.isRtl) rawLabel else rawLabel.uppercase()

    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()
    val pressScale by animateFloatAsState(
        targetValue = if (isPressed) 0.98f else 1f,
        animationSpec = spring(dampingRatio = 0.7f, stiffness = 400f),
        label = "randomHeroScale",
    )

    val shape = RoundedCornerShape(radius)
    val sizeModifier = if (fillHeight) modifier else modifier.height(compactHeight)

    Box(
        modifier = sizeModifier
            .graphicsLayer {
                scaleX = pressScale
                scaleY = pressScale
            }
            .clip(shape)
            .background(baseBg, shape)
            .semantics(mergeDescendants = true) {
                contentDescription = "$labelText, $subtitleText"
            }
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                enabled = !isLoading,
                role = Role.Button,
                onClick = {
                    view.performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK)
                    onPress()
                },
            )
            .testTag("home_random_recitation_hero"),
        contentAlignment = Alignment.CenterStart,
    ) {
        FWRibbonBackgroundCanvas(
            isDark = isDark,
            modifier = Modifier.fillMaxSize(),
        )

        Row(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                Text(
                    text = labelText,
                    style = Bayaan.type.style(
                        size = 9f,
                        weight = FontWeight.Bold,
                        letterSpacing = if (strings.isRtl) 0.sp else 0.5.sp,
                    ),
                    color = labelColor,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = subtitleText,
                    style = Bayaan.type.style(
                        size = 11f,
                        weight = FontWeight.Medium,
                    ),
                    color = subtitleColor,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }

            if (isLoading) {
                CircularProgressIndicator(
                    modifier = Modifier.size(16.dp),
                    strokeWidth = 2.dp,
                    color = subtitleColor.copy(alpha = 0.8f),
                )
            }
        }
    }
}

/**
 * Exact 3-curve rainbow ribbon (`develop-ref/components/hero/random-recitation/backgrounds.tsx:446-538`).
 */
@Composable
internal fun FWRibbonBackgroundCanvas(
    isDark: Boolean,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier = modifier.drawWithCache {
            val sx = size.width / 400f
            val sy = size.height / 85f
            val scale = min(sx, sy).coerceAtLeast(0.5f)
            fun x(v: Float) = v * sx
            fun y(v: Float) = v * sy

            val rib1Brush = Brush.horizontalGradient(
                0.00f to Color(0xFF8B5CF6).copy(alpha = if (isDark) 0.40f else 0.20f),
                0.25f to Color(0xFFEC4899).copy(alpha = if (isDark) 0.35f else 0.15f),
                0.50f to Color(0xFF38BDF8).copy(alpha = if (isDark) 0.30f else 0.15f),
                0.75f to Color(0xFF34D399).copy(alpha = if (isDark) 0.35f else 0.15f),
                1.00f to Color(0xFFFBBF24).copy(alpha = if (isDark) 0.30f else 0.15f),
                startX = 0f,
                endX = size.width,
            )
            val rib2Brush = Brush.horizontalGradient(
                0.00f to Color(0xFF34D399).copy(alpha = if (isDark) 0.20f else 0.10f),
                0.50f to Color(0xFF8B5CF6).copy(alpha = if (isDark) 0.25f else 0.12f),
                1.00f to Color(0xFFEC4899).copy(alpha = if (isDark) 0.20f else 0.10f),
                startX = 0f,
                endX = size.width,
            )

            // Path 1: M0 55 Q50 20, 100 40 T200 35 T300 50 T400 30
            val p1 = Path().apply {
                moveTo(x(0f), y(55f))
                quadraticTo(x(50f), y(20f), x(100f), y(40f))
                quadraticTo(x(150f), y(60f), x(200f), y(35f))
                quadraticTo(x(250f), y(10f), x(300f), y(50f))
                quadraticTo(x(350f), y(90f), x(400f), y(30f))
            }
            val stroke1 = Stroke(width = 3.0f * scale, cap = StrokeCap.Round)

            // Path 2: M0 65 Q80 30, 150 50 T280 45 T400 60
            val p2 = Path().apply {
                moveTo(x(0f), y(65f))
                quadraticTo(x(80f), y(30f), x(150f), y(50f))
                quadraticTo(x(220f), y(70f), x(280f), y(45f))
                quadraticTo(x(340f), y(20f), x(400f), y(60f))
            }
            val stroke2 = Stroke(width = 2.0f * scale, cap = StrokeCap.Round)

            // Path 3: M0 45 Q60 70, 120 45 T240 55 T360 40 T400 50
            val p3 = Path().apply {
                moveTo(x(0f), y(45f))
                quadraticTo(x(60f), y(70f), x(120f), y(45f))
                quadraticTo(x(180f), y(20f), x(240f), y(55f))
                quadraticTo(x(300f), y(90f), x(360f), y(40f))
                quadraticTo(x(420f), y(-10f), x(400f), y(50f))
            }
            val stroke3 = Stroke(width = 1.5f * scale, cap = StrokeCap.Round)

            onDrawBehind {
                drawPath(path = p1, brush = rib1Brush, alpha = 0.80f, style = stroke1)
                drawPath(path = p2, brush = rib2Brush, alpha = 0.60f, style = stroke2)
                drawPath(path = p3, brush = rib1Brush, alpha = 0.30f, style = stroke3)
            }
        },
    )
}
