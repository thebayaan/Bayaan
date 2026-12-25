package com.bayaan.nativeapp.ui.adhkar

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Bookmark
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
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
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiAdhkarIllustrationSet
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiHeroColorTheme
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanPlural
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.io.File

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
