package com.bayaan.nativeapp.ui.reciters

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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.models.RecitationStyle
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.surahs.resolveBayaanEngine
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.util.Locale

/** Authoritative favorite gold star tint (`#FFD700` from `VISUAL_SPEC_M5_M6_M7.json`). */
val FavoriteGoldColor: Color = Color(0xFFFFD700)

/** Returns locale-appropriate reciter display name (`nameArabic` in Arabic RTL when present). */
fun reciterLocalizedName(reciter: FfiCatalogReciter, isRtl: Boolean): String =
    if (isRtl && !reciter.nameArabic.isNullOrBlank()) reciter.nameArabic!! else reciter.name

/**
 * Resolves a localized short Rewayah label via Rust `BayaanEngine` (`resolveRewayatInput` /
 * `resolveRewayahSlug`) and verified `content:rewayah.short.<id>` i18n keys (`B-01`, `A5B-V04`),
 * preventing untranslated English `"Hafs"` / `"Warsh"` leaks in Arabic RTL.
 */
fun localizedRewayahShortName(
    rawName: String?,
    slug: String?,
    fallbackDisplayName: String,
    engine: BayaanEngine?,
    strings: BayaanStrings,
): String {
    if (engine != null) {
        val candidates = listOfNotNull(
            rawName?.takeIf { it.isNotBlank() },
            slug?.takeIf { it.isNotBlank() },
            fallbackDisplayName.takeIf { it.isNotBlank() },
        )
        for (candidate in candidates) {
            val canonical = runCatching { engine.resolveRewayatInput(candidate) }.getOrNull()
            if (canonical != null) {
                val cid = canonical.canonicalRewayahId?.takeIf { it.isNotBlank() }
                if (cid != null) {
                    val i18nKey = "content:rewayah.short.$cid"
                    val translated = strings.get(i18nKey)
                    if (translated != i18nKey && translated.isNotBlank()) {
                        return translated
                    }
                }
                val entryLabel = if (strings.isRtl && canonical.displayNameAr.isNotBlank()) {
                    canonical.displayNameAr
                } else {
                    canonical.displayName
                }
                if (entryLabel.isNotBlank()) return entryLabel
            }
        }
        for (candidate in candidates) {
            val tax = runCatching { engine.resolveRewayahSlug(candidate) }.getOrNull()
            if (tax != null) {
                val taxLabel = if (strings.isRtl && tax.shortNameArabic.isNotBlank()) {
                    tax.shortNameArabic
                } else {
                    tax.shortNameEn
                }
                if (taxLabel.isNotBlank()) return taxLabel
            }
        }
    }
    return fallbackDisplayName
}

fun localizedRewayahShortName(
    stream: FfiCatalogRewayahStream,
    engine: BayaanEngine?,
    strings: BayaanStrings,
): String = localizedRewayahShortName(
    rawName = stream.rawName,
    slug = stream.slug,
    fallbackDisplayName = stream.displayName,
    engine = engine,
    strings = strings,
)

private val NUMBERED_STYLE = Regex("^([a-z]+)\\s*(\\d+)$", RegexOption.IGNORE_CASE)

/**
 * Resolves the localized recitation style label (`Murattal` / `مرتل`, `Mojawwad` / `مجوّد`, etc.)
 * via verified `content:recitation.styles.*` keys (`ReciterProfile.tsx:1027-1034`). A numbered
 * style ("murattal 2") keeps its number, which is all that tells two recordings apart.
 */
fun localizedRecitationStyle(
    style: RecitationStyle,
    rawStyle: String?,
    strings: BayaanStrings,
): String? {
    val numbered = NUMBERED_STYLE.matchEntire(rawStyle?.trim().orEmpty())
    val key = when (style) {
        RecitationStyle.MURATTAL -> "content:recitation.styles.murattal"
        RecitationStyle.MUJAWWAD -> "content:recitation.styles.mojawwad"
        RecitationStyle.MUALLIM -> "content:recitation.styles.molim"
        RecitationStyle.HADR -> "content:recitation.styles.hadr"
        RecitationStyle.UNKNOWN -> {
            val norm = (numbered?.groupValues?.get(1) ?: rawStyle?.trim()).orEmpty().lowercase(Locale.ROOT)
            when {
                norm.startsWith("murattal") -> "content:recitation.styles.murattal"
                norm == "mojawwad" || norm == "mujawwad" -> "content:recitation.styles.mojawwad"
                norm == "molim" || norm == "muallim" -> "content:recitation.styles.molim"
                norm == "hadr" -> "content:recitation.styles.hadr"
                else -> null
            }
        }
    } ?: return null
    val resolved = strings.get(key).takeIf { it != key && it.isNotBlank() } ?: return null
    val number = numbered?.groupValues?.get(2)?.toIntOrNull() ?: return resolved
    return "$resolved ${strings.formatNumber(number)}"
}

/**
 * Formats a Rewayah tab label matching `ReciterProfile.tsx:1022-1038`:
 * `"<LocalizedShortRewayah> · <LocalizedStyle>"` (e.g. `"Warsh · Murattal"` / `"حفص · مرتل"`).
 */
fun localizedRewayahTabLabel(
    stream: FfiCatalogRewayahStream,
    engine: BayaanEngine?,
    strings: BayaanStrings,
): String {
    val shortName = localizedRewayahShortName(stream, engine, strings)
    val styleLabel = localizedRecitationStyle(stream.style, stream.rawStyle, strings)
    return if (!styleLabel.isNullOrBlank()) "$shortName · $styleLabel" else shortName
}

/**
 * Formats a reciter browse card subtitle matching `BrowseReciterCard.tsx:162-165, 194-198`:
 * pluralized `"N rewayat available"` when multiple distinct rewayat exist, or the localized single
 * Rewayah short name when one rewayah exists.
 */
fun localizedBrowseRewayatSubtitle(
    reciter: FfiCatalogReciter,
    engine: BayaanEngine?,
    strings: BayaanStrings,
): String {
    val uniqueNames = reciter.rewayat
        .map { it.rawName.ifBlank { it.displayName } }
        .filter { it.isNotBlank() }
        .toSet()
    return when {
        uniqueNames.size > 1 -> strings.plural(
            key = "home:reciterCard.rewayatAvailable",
            count = uniqueNames.size.toLong(),
        )
        reciter.rewayat.isNotEmpty() -> localizedRewayahShortName(
            stream = reciter.rewayat.first(),
            engine = engine,
            strings = strings,
        )
        else -> ""
    }
}

/**
 * Authoritative Reciter Browse Card matching `develop-ref/components/browse/BrowseReciterCard.tsx`:
 * - Clean two-part vertical card (`borderRadius = 14dp`, `text@4%` fill, `1dp text@6%` border):
 *   unscrimmed [ReciterPortrait] above a dedicated caption band showing 1-line localized reciter
 *   name + 1-line localized Rewayat subtitle (NO dark gradient scrim or overlaid white text!).
 * - Phone: `1 : 1.2` total card aspect ratio, `11sp SemiBold` name + `9sp Regular` subtitle.
 * - Tablet: square portrait art over a `52dp` caption band (`14sp SemiBold` + `12sp Regular`).
 */
@Composable
fun BrowseReciterCard(
    reciter: FfiCatalogReciter,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    isTablet: Boolean = false,
    @Suppress("UNUSED_PARAMETER") isFavorite: Boolean = false,
    showPlayBadge: Boolean = false,
    engine: BayaanEngine? = null,
) {
    val context = LocalContext.current
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val displayName = reciterLocalizedName(reciter, strings.isRtl)
    val rewayatSubtitle = remember(reciter.rewayat, resolvedEngine, strings) {
        localizedBrowseRewayatSubtitle(reciter, resolvedEngine, strings)
    }
    val cardShape = RoundedCornerShape(14.dp)

    val containerModifier = if (isTablet) {
        modifier.fillMaxWidth()
    } else {
        modifier
            .fillMaxWidth()
            .aspectRatio(1f / 1.2f)
    }

    Column(
        modifier = containerModifier
            .clip(cardShape)
            .background(colors.text(0.04f))
            .border(1.dp, colors.text(0.06f), cardShape)
            .clickable(onClick = onClick),
    ) {
        Box(
            modifier = if (isTablet) {
                Modifier
                    .fillMaxWidth()
                    .aspectRatio(1f)
            } else {
                Modifier
                    .fillMaxWidth()
                    .weight(1f)
            },
        ) {
            ReciterPortrait(
                imageUrl = reciter.imageUrl,
                reciterName = reciter.name,
                displayName = displayName,
                shape = RoundedCornerShape(topStart = 14.dp, topEnd = 14.dp),
                iconSize = 40.dp,
                modifier = Modifier.fillMaxSize(),
            )
            if (showPlayBadge) {
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .padding(8.dp)
                        .size(32.dp)
                        .clip(CircleShape)
                        .background(colors.text),
                    contentAlignment = Alignment.Center,
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Play,
                        contentDescription = bayaanString("common:actions.play"),
                        tint = colors.background,
                        modifier = Modifier.size(13.dp),
                    )
                }
            }
        }

        Column(
            modifier = if (isTablet) {
                Modifier
                    .fillMaxWidth()
                    .height(52.dp)
                    .padding(horizontal = 10.dp, vertical = 8.dp)
            } else {
                Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 8.dp, vertical = 6.dp)
            },
            verticalArrangement = Arrangement.spacedBy(if (isTablet) 2.dp else 1.dp),
        ) {
            Text(
                text = displayName,
                style = type.style(
                    size = if (isTablet) 14f else 11f,
                    weight = FontWeight.SemiBold,
                    lineHeight = if (isTablet) 18f else 14f,
                    letterSpacing = if (isTablet) 0.sp else (-0.2).sp,
                ),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (rewayatSubtitle.isNotBlank()) {
                Text(
                    text = rewayatSubtitle,
                    style = type.style(
                        size = if (isTablet) 12f else 9f,
                        weight = FontWeight.Normal,
                        lineHeight = if (isTablet) 16f else 12f,
                    ),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}
