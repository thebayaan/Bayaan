package com.bayaan.nativeapp.ui.player

import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Rect
import android.graphics.Typeface
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.AndroidOptionsSurfacePolicy
import com.bayaan.nativeapp.ui.components.BayaanAdaptiveOptionsHost
import com.bayaan.nativeapp.ui.components.BayaanMenuEntry
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.MenuTriggerKind
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens

@Composable
internal fun rememberPlayerQuranFontFamily(): FontFamily {
    val context = LocalContext.current
    return remember(context) {
        val app = context.applicationContext as? BayaanApplication
        app?.localeFontProvider?.mushafFontFamilyFor(MushafScript.MADANI_1421)
            ?: MushafFontLoader.loadMushafFontFamily(context, MushafScript.MADANI_1421, RewayahId.HAFS)
    }
}

/**
 * Resolves the Rust-backed QCF calligraphy glyph (`surah-name-qcf.ttf`) for [surah] via
 * `repository.getPageDecorations(...)`, with zero duplicated glyph tables in Kotlin.
 */
@Composable
internal fun rememberSurahQcfCalligraphyGlyph(surah: SurahMeta?): String? {
    val repository = LocalBayaanRepository.current
    val glyph by produceState<String?>(initialValue = null, surah?.id, repository) {
        if (surah == null || repository == null) {
            value = null
            return@produceState
        }
        // The name of 18 surahs is at the foot of the page before their first verse.
        value = listOf(surah.startPage, surah.startPage - 1).filter { it > 0 }.firstNotNullOfOrNull { page ->
            runCatching {
                repository.getPageDecorations(
                    script = MushafScript.MADANI_1421,
                    rewayah = RewayahId.HAFS,
                    pageNumber = page,
                )
            }.getOrNull()?.surahBanners
                ?.firstOrNull { it.surahNumber.toInt() == surah.id }
                ?.qcfCalligraphyChar
                ?.takeIf { it.isNotEmpty() }
        }
    }
    return glyph
}

/**
 * Renders a Surah's calligraphic QCF glyph (`surah-name-qcf.ttf` via [MushafFontLoader] +
 * `PorterDuffColorFilter(SRC_IN)` for dark/themed ink fidelity), falling back cleanly to Digital
 * Khatt Arabic when unavailable.
 */
@Composable
internal fun SurahCalligraphyLabel(
    surah: SurahMeta,
    textColor: Color,
    height: Dp,
    maxWidth: Dp,
    fallbackFontSizeSp: Float,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val qcfGlyph = rememberSurahQcfCalligraphyGlyph(surah)
    val qcfTypeface: Typeface? = remember(context) {
        runCatching { MushafFontLoader.loadSurahCalligraphyTypeface(context) }.getOrNull()
    }
    val headerSurahFont = rememberPlayerQuranFontFamily()

    val canDrawQcf = remember(qcfGlyph, qcfTypeface) {
        if (qcfGlyph.isNullOrEmpty() || qcfTypeface == null) {
            false
        } else {
            val probe = Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = qcfTypeface }
            runCatching { probe.hasGlyph(qcfGlyph) }.getOrDefault(false)
        }
    }

    if (canDrawQcf && qcfGlyph != null && qcfTypeface != null) {
        val textArgb = textColor.toArgb()
        val paint = remember(qcfTypeface, textArgb) {
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                typeface = qcfTypeface
                color = textArgb
                colorFilter = PorterDuffColorFilter(textArgb, PorterDuff.Mode.SRC_IN)
                textAlign = Paint.Align.LEFT
            }
        }
        val bounds = remember { Rect() }
        Box(
            modifier = modifier
                .widthIn(max = maxWidth)
                .fillMaxWidth()
                .height(height)
                .semantics { contentDescription = surah.name }
                .drawWithCache {
                    val availW = size.width
                    val availH = size.height
                    if (availW <= 0f || availH <= 0f) {
                        return@drawWithCache onDrawBehind {}
                    }

                    var textSizePx = availH * 0.86f
                    paint.textSize = textSizePx
                    paint.getTextBounds(qcfGlyph, 0, qcfGlyph.length, bounds)

                    val maxGlyphW = availW * 0.94f
                    if (bounds.width() > maxGlyphW && bounds.width() > 0) {
                        textSizePx *= (maxGlyphW / bounds.width().toFloat())
                        paint.textSize = textSizePx
                        paint.getTextBounds(qcfGlyph, 0, qcfGlyph.length, bounds)
                    }
                    val maxGlyphH = availH * 0.88f
                    if (bounds.height() > maxGlyphH && bounds.height() > 0) {
                        textSizePx *= (maxGlyphH / bounds.height().toFloat())
                        paint.textSize = textSizePx
                        paint.getTextBounds(qcfGlyph, 0, qcfGlyph.length, bounds)
                    }

                    val finalTextSizePx = textSizePx
                    val drawX = (availW * 0.5f) - (bounds.left + bounds.width() * 0.5f)
                    val drawY = (availH * 0.5f) - (bounds.top + bounds.height() * 0.5f)

                    onDrawBehind {
                        paint.textSize = finalTextSizePx
                        drawContext.canvas.nativeCanvas.drawText(qcfGlyph, drawX, drawY, paint)
                    }
                },
        )
    } else {
        Text(
            text = surah.nameArabic,
            style = Bayaan.type.style(fallbackFontSizeSp).copy(fontFamily = headerSurahFont),
            color = textColor,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            textAlign = TextAlign.Center,
            modifier = modifier.widthIn(max = maxWidth),
        )
    }
}

/**
 * Top Floating Material 3 Header Card of the Full Player
 * (`develop-ref/components/player/v2/PlayerContent/Header.tsx` & `VISUAL_SPEC_M8_M9_ANDROID.json`):
 *
 * - Opaque Material 3 overlay `Surface` (`colors.card`, `38.dp` `PlayerOverlayRadius` corners,
 *   `0.dp` shadow, `0.dp` tonal elevation, `1.dp` `text @ 10%` border — matching `develop-ref`
 *   `PlayerContent/index.tsx:337-347`, NO fake iOS Liquid Glass blur).
 * - Left `44.dp` circular Material ripple button (`ChevronDown` to dismiss).
 * - Center Surah QCF calligraphy (`surah-name-qcf.ttf` via Rust decorations), or track title for
 *   non-Quran audio.
 * - Right `44.dp` circular Material ripple button (`MoreHorizontal` for player options).
 */
@Composable
fun PlayerHeaderOverlay(
    track: AudioTrack?,
    onClose: () -> Unit,
    onOptions: () -> Unit,
    modifier: Modifier = Modifier,
    optionsMenuExpanded: Boolean = false,
    optionsMenuEntries: List<BayaanMenuEntry> = emptyList(),
    onSelectOption: ((String) -> Unit)? = null,
    onDismissOptionsMenu: (() -> Unit)? = null,
    showOptions: Boolean = true,
    /** Replaces the title of a track that has no surah. */
    title: String? = null,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val surah = remember(track?.surah) { track?.surah?.let { id -> RustQuranMetadata.surahById(id) } }

    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(BayaanDimens.PlayerOverlayRadius),
        color = colors.card,
        contentColor = colors.text,
        tonalElevation = 0.dp,
        shadowElevation = 0.dp,
        border = BorderStroke(Dp.Hairline, colors.text(0.10f)),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = BayaanDimens.PlayerHeaderMinHeight)
                .padding(horizontal = 10.dp, vertical = 5.dp),
            contentAlignment = Alignment.Center,
        ) {
            HeaderCircleAction(
                icon = BayaanIcon.ChevronDown,
                contentDescription = strings.get("player:a11y.closePlayer", fallback = "Close player"),
                onClick = onClose,
                modifier = Modifier.align(Alignment.CenterStart),
                iconSize = 22.dp,
                hasFill = false,
            )

            when {
                surah != null -> {
                    SurahCalligraphyLabel(
                        surah = surah,
                        textColor = colors.text,
                        height = 25.dp,
                        maxWidth = 200.dp,
                        fallbackFontSizeSp = 18f,
                    )
                }
                else -> {
                    Text(
                        text = title ?: track?.title.orEmpty(),
                        style = type.style(16f, FontWeight.Bold),
                        color = colors.text,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.widthIn(max = 200.dp),
                    )
                }
            }

            if (showOptions) {
                PlayerMoreButton(
                    onOptions = onOptions,
                    menuExpanded = optionsMenuExpanded,
                    menuEntries = optionsMenuEntries,
                    onSelectOption = onSelectOption,
                    onDismissMenu = onDismissOptionsMenu,
                    modifier = Modifier.align(Alignment.CenterEnd),
                    hasFill = false,
                )
            }
        }
    }
}

/** The "..." of the track: a menu on the button on tablets, else [onOptions] opens the sheet. */
@Composable
internal fun PlayerMoreButton(
    onOptions: () -> Unit,
    menuExpanded: Boolean,
    menuEntries: List<BayaanMenuEntry>,
    onSelectOption: ((String) -> Unit)?,
    onDismissMenu: (() -> Unit)?,
    modifier: Modifier = Modifier,
    hasFill: Boolean = true,
) {
    val configuration = LocalConfiguration.current
    val isTablet = AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )
    val useTabletDropdown = AndroidOptionsSurfacePolicy.useNativeDropdownMenu(
        isTablet = isTablet,
        trigger = MenuTriggerKind.TAP,
    ) && menuEntries.isNotEmpty()
    val label = LocalBayaanStrings.current.get("player:a11y.moreOptions", fallback = "More options")
    if (useTabletDropdown && onSelectOption != null && onDismissMenu != null) {
        BayaanAdaptiveOptionsHost(
            expanded = menuExpanded,
            onDismissRequest = onDismissMenu,
            entries = menuEntries,
            onSelect = onSelectOption,
            title = label,
            trigger = MenuTriggerKind.TAP,
            isTabletOverride = true,
            modifier = modifier,
        ) {
            HeaderCircleAction(
                icon = BayaanIcon.MoreHorizontal,
                contentDescription = label,
                onClick = onOptions,
                hasFill = hasFill,
            )
        }
    } else {
        HeaderCircleAction(
            icon = BayaanIcon.MoreHorizontal,
            contentDescription = label,
            onClick = onOptions,
            modifier = modifier,
            hasFill = hasFill,
        )
    }
}

@Composable
internal fun HeaderCircleAction(
    icon: BayaanIcon,
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    iconSize: Dp = 18.dp,
    /** On a card React Native's button has the card's own colour, so it shows no edge. */
    hasFill: Boolean = true,
) {
    val colors = Bayaan.colors
    val rippleIndication = remember { ripple(bounded = true, radius = 22.dp) }
    Box(
        modifier = modifier
            .size(BayaanDimens.GlassButton)
            .clip(CircleShape)
            .background(if (hasFill) colors.text(0.06f) else Color.Transparent, CircleShape)
            .semantics { this.contentDescription = contentDescription }
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = rippleIndication,
                role = Role.Button,
                onClick = onClick,
            ),
        contentAlignment = Alignment.Center,
    ) {
        BayaanIconImage(
            icon = icon,
            contentDescription = null,
            tint = colors.text,
            modifier = Modifier.size(iconSize),
        )
    }
}
