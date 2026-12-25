package com.bayaan.nativeapp.widget.ui

import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.util.TypedValue
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.ContentScale
import androidx.glance.layout.height
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.bayaan.nativeapp.widget.AppLinks
import com.bayaan.nativeapp.widget.ArabicBitmap
import com.bayaan.nativeapp.widget.PlaybackOverrideState
import com.bayaan.nativeapp.widget.WidgetCommandActivity
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetGlyphBitmaps
import com.bayaan.nativeapp.widget.WidgetSnapshot
import com.bayaan.nativeapp.widget.WidgetStorage
import com.bayaan.nativeapp.widget.WidgetSurahInfo
import com.bayaan.nativeapp.widget.WidgetText
import com.bayaan.nativeapp.widget.WidgetTrack
import org.json.JSONObject
import java.io.File
import kotlin.math.roundToInt

/** Shared Glance widget color tokens matching `VISUAL_SPEC_M8_M9_ANDROID.json` & `origin/develop`. */
object WidgetColors {
    val BACKGROUND = ColorProvider(WidgetPalette.INK)
    val WHITE = ColorProvider(Color.White)
    val SECONDARY = ColorProvider(Color(0xCCFFFFFF))
    val TERTIARY = ColorProvider(Color(0x99FFFFFF))
    val TILE = ColorProvider(Color(0x26FFFFFF))
    val BUTTON = ColorProvider(Color(0x2EFFFFFF))
}

/** Authoritative palette tokens from `VISUAL_SPEC_M8_M9_ANDROID.json` (`WidgetUi.kt:52-96`). */
object WidgetPalette {
    val INK = Color(0xFF0B1E26)
    val NIGHT = Color(0xFF071A22)
    val PAPER = Color(0xFFF4F3EC)
    val PAPER_INK = Color(0xFF06151C)
    val PAPER_SECONDARY = Color(0xFF3A4A52)
    val PAPER_LABEL = Color(0xFF6B5B3A)
    val PAPER_RULE = Color(0xFFDCD8C8)
    val GOLD = Color(0xFFD6BE8C)
    val ACCENT = Color(0xFF1F9D6B)
    val BEDTIME = Color(0xFF10142B)
    val MOON = Color(0xFFE8D9A8)
    val RECITER = Color(0xFF1E1838)
    val RECITER_TILE = Color(0xFF5645A1)
}

/** Eight canonical per-surah tints so Listen widgets harmonize with the active surah. */
object SurahTint {
    private val BASE = longArrayOf(
        0xFF1D6461, 0xFF5645A1, 0xFF273A6B, 0xFF9A4A2B,
        0xFF1F6B47, 0xFF6B2F5A, 0xFF3B5566, 0xFF5F6332,
    )
    private val DEEP = longArrayOf(
        0xFF0F2C2C, 0xFF1E1838, 0xFF101A30, 0xFF2E1710,
        0xFF0D2A1D, 0xFF2A1224, 0xFF14212A, 0xFF24260F,
    )

    fun base(surahId: Int): Color = if (surahId <= 0) Color(0x26FFFFFF) else Color(BASE[(surahId - 1) % 8])
    fun deep(surahId: Int): Color = if (surahId <= 0) WidgetPalette.INK else Color(DEEP[(surahId - 1) % 8])
}

/** Day Paper / Night Ink + Gold tokens for Continue Reading & Ayah of the Day. */
object ReadingColors {
    val BACKGROUND = androidx.glance.color.ColorProvider(day = WidgetPalette.PAPER, night = WidgetPalette.NIGHT)
    val PRIMARY = androidx.glance.color.ColorProvider(day = WidgetPalette.PAPER_INK, night = Color(0xFFF4F3EC))
    val SECONDARY = androidx.glance.color.ColorProvider(day = WidgetPalette.PAPER_SECONDARY, night = Color(0xBFF4F3EC))
    val LABEL = androidx.glance.color.ColorProvider(day = WidgetPalette.PAPER_LABEL, night = WidgetPalette.GOLD)
    val RULE = androidx.glance.color.ColorProvider(day = WidgetPalette.PAPER_RULE, night = Color(0x33D6BE8C))
    val BUTTON = androidx.glance.color.ColorProvider(day = WidgetPalette.PAPER_INK, night = WidgetPalette.GOLD)
    val BUTTON_GLYPH = androidx.glance.color.ColorProvider(day = WidgetPalette.PAPER, night = WidgetPalette.NIGHT)
}

/** Canonical Glance responsive size buckets (`VISUAL_SPEC_M8_M9_ANDROID.json`). */
object WidgetSizes {
    val SMALL = DpSize(110.dp, 110.dp)
    val SMALL_TALL = DpSize(110.dp, 180.dp)
    val MEDIUM = DpSize(250.dp, 110.dp)
    val MEDIUM_TALL = DpSize(250.dp, 180.dp)
    val LARGE = DpSize(250.dp, 250.dp)

    fun isShort(size: DpSize): Boolean = size.height < 150.dp
}

fun dpToPx(context: Context, dp: Int): Int =
    maxOf(1, (dp * context.resources.displayMetrics.density).roundToInt())

fun isNightMode(context: Context): Boolean =
    (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES

private fun decodeArtwork(file: File, px: Int): Bitmap? {
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeFile(file.path, bounds)
    if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
    var sample = 1
    while (minOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= px) sample *= 2
    val bmp = BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample }) ?: return null
    if (bmp.width <= px && bmp.height <= px) return bmp
    val scale = px.toFloat() / maxOf(bmp.width, bmp.height)
    return Bitmap.createScaledBitmap(
        bmp,
        maxOf(1, (bmp.width * scale).roundToInt()),
        maxOf(1, (bmp.height * scale).roundToInt()),
        true,
    )
}

fun loadArtwork(context: Context, file: String?, sizeDp: Int): Bitmap? =
    file?.let { File(WidgetStorage.artworkDir(context), it) }
        ?.takeIf { it.exists() }
        ?.let { decodeArtwork(it, dpToPx(context, sizeDp)) }

fun deepLink(context: Context, url: String): Action =
    actionStartActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).setPackage(context.packageName))

fun appLink(context: Context, path: String): Action =
    deepLink(context, AppLinks.url(path))

fun commandAction(context: Context, command: JSONObject, key: String): Action =
    actionStartActivity(
        WidgetCommandActivity.intent(context, command)
            .setData(Uri.parse("bayaan-widget://$key")),
    )

fun playTrackCommand(surahId: Int, reciterId: String?, rewayatId: String?, ayah: Int?): JSONObject =
    JSONObject()
        .put("type", "playTrack")
        .put("surahId", surahId)
        .put("reciterId", reciterId ?: JSONObject.NULL)
        .put("rewayatId", rewayatId ?: JSONObject.NULL)
        .put("ayah", ayah ?: JSONObject.NULL)

fun playReciterCommand(reciterId: String): JSONObject =
    JSONObject().put("type", "playReciter").put("reciterId", reciterId)

fun setPlaybackCommand(playing: Boolean): JSONObject =
    JSONObject().put("type", "setPlayback").put("playing", playing)

fun playingTrack(context: Context, snapshot: WidgetSnapshot?): WidgetTrack? =
    PlaybackOverrideState.playingTrack(
        snapshot = snapshot,
        override = PlaybackOverrideState.decodeOverride(WidgetStorage.readPlaybackOverrideJson(context)),
        nowMs = System.currentTimeMillis(),
    )

fun playOrPause(context: Context, playing: Boolean, play: Action): Action =
    if (playing) commandAction(context, setPlaybackCommand(false), "pause") else play

@Composable
fun Eyebrow(text: String, color: ColorProvider = WidgetColors.SECONDARY) {
    Text(
        text = text.uppercase(),
        maxLines = 1,
        style = TextStyle(color = color, fontSize = 10.widgetSp, fontWeight = FontWeight.Bold),
    )
}

@Composable
fun PrimaryButton(
    context: Context,
    playing: Boolean,
    description: String,
    action: Action?,
    sizeDp: Int = 40,
    fill: ColorProvider = ColorProvider(WidgetPalette.ACCENT),
    glyphArgb: Int = android.graphics.Color.WHITE,
) {
    var modifier = GlanceModifier.size(sizeDp.dp).background(fill).cornerRadius((sizeDp / 2).dp)
    if (action != null) modifier = modifier.clickable(action)
    val iconSize = (sizeDp * 9 / 20).coerceAtLeast(10)
    val bmp = remember(playing, iconSize, glyphArgb) {
        if (playing) WidgetGlyphBitmaps.pause(context, iconSize, glyphArgb)
        else WidgetGlyphBitmaps.play(context, iconSize, glyphArgb)
    }
    Box(modifier, contentAlignment = Alignment.Center) {
        Image(
            provider = ImageProvider(bmp),
            contentDescription = if (playing) "Pause" else description,
            modifier = GlanceModifier.size(iconSize.dp),
        )
    }
}

@Composable
fun PlayingTileOverlay(context: Context, sizeDp: Int) {
    Box(
        modifier = GlanceModifier.size(sizeDp.dp)
            .background(ColorProvider(Color(0x99000000)))
            .cornerRadius((sizeDp / 5).dp),
        contentAlignment = Alignment.Center,
    ) {
        PrimaryButton(
            context = context,
            playing = true,
            description = "Pause",
            action = null,
            sizeDp = maxOf(26, sizeDp / 2),
        )
    }
}

@Composable
fun Logo(context: Context, heightDp: Int) {
    val bmp = remember(heightDp) { WidgetGlyphBitmaps.bayaanMark(context, heightDp) }
    Image(
        provider = ImageProvider(bmp),
        contentDescription = null,
        modifier = GlanceModifier.width((heightDp * 6 / 5).dp).height(heightDp.dp),
    )
}

@Composable
fun RoundButton(
    context: Context,
    iconBitmap: Bitmap,
    description: String,
    action: Action,
) {
    Box(
        modifier = GlanceModifier.size(30.dp)
            .background(WidgetColors.BUTTON)
            .cornerRadius(15.dp)
            .clickable(action),
        contentAlignment = Alignment.Center,
    ) {
        Image(
            provider = ImageProvider(iconBitmap),
            contentDescription = description,
            modifier = GlanceModifier.size(18.dp),
        )
    }
}

fun missingSurahArtwork(context: Context, surahIds: List<Int>): List<Int> =
    surahIds.distinct().filter { id ->
        val file = WidgetEngineGateway.surahInfo(context, id)?.artworkFile ?: "surah-$id.jpg"
        !File(WidgetStorage.artworkDir(context), file).exists()
    }

fun missingReciterArtwork(context: Context, reciters: List<Pair<String, String?>>): List<String> =
    reciters.distinctBy { it.first }.filter { (_, file) ->
        file == null || !File(WidgetStorage.artworkDir(context), file).exists()
    }.map { it.first }

fun recordMissingArtwork(
    context: Context,
    surahIds: List<Int>,
    reciters: List<Pair<String, String?>>,
) {
    WidgetStorage.recordArtworkRequests(
        context = context,
        surahIds = missingSurahArtwork(context, surahIds),
        reciterIds = missingReciterArtwork(context, reciters),
    )
}

fun surahCardShowsName(context: Context, surah: WidgetSurahInfo?): Boolean =
    surah != null && File(WidgetStorage.artworkDir(context), surah.artworkFile).exists()

@Composable
fun SurahCard(context: Context, surah: WidgetSurahInfo?, sizeDp: Int) {
    val bmp = surah?.let { loadArtwork(context, it.artworkFile, sizeDp) }
    val cornerDp = sizeDp / 5
    val keylineBmp = remember(sizeDp, cornerDp) { WidgetGlyphBitmaps.keyline(context, sizeDp, cornerDp) }
    Box(GlanceModifier.size(sizeDp.dp)) {
        if (surah != null && bmp != null) {
            Image(
                provider = ImageProvider(bmp),
                contentDescription = surah.name,
                modifier = GlanceModifier.size(sizeDp.dp).cornerRadius(cornerDp.dp),
                contentScale = ContentScale.Crop,
            )
        } else {
            GeneratedSurahTile(context, surah, sizeDp)
        }
        Image(
            provider = ImageProvider(keylineBmp),
            contentDescription = null,
            modifier = GlanceModifier.size(sizeDp.dp).cornerRadius(cornerDp.dp),
            contentScale = ContentScale.FillBounds,
        )
    }
}

@Composable
fun GeneratedSurahTile(context: Context, surah: WidgetSurahInfo?, sizeDp: Int) {
    Box(
        modifier = GlanceModifier.size(sizeDp.dp)
            .background(ColorProvider(SurahTint.base(surah?.id ?: 0)))
            .cornerRadius((sizeDp / 5).dp),
        contentAlignment = Alignment.Center,
    ) {
        if (surah == null) return@Box
        if (surah.qcfGlyph.isNotEmpty()) {
            SurahGlyph(context, surah.qcfGlyph, sizeDp * 0.86f, sizeDp * 0.50f)
        } else if (surah.nameArabic.isNotEmpty()) {
            ArabicText(
                context = context,
                text = surah.nameArabic,
                font = ArabicBitmap.QURAN_FONT,
                widthDp = sizeDp * 0.84f,
                maxHeightDp = sizeDp * 0.56f,
                maxSp = (sizeDp * 0.34f).coerceAtLeast(10f),
                minDp = 9f,
                maxLines = 1,
                center = true,
            )
        } else {
            Text(
                text = surah.id.toString(),
                style = TextStyle(
                    color = WidgetColors.WHITE,
                    fontSize = (sizeDp / 3).boxedSp,
                    fontWeight = FontWeight.Bold,
                ),
            )
        }
    }
}

@Composable
fun SurahGlyph(
    context: Context,
    glyph: String,
    widthDp: Float,
    heightDp: Float,
    color: Int = android.graphics.Color.WHITE,
) {
    val metrics = context.resources.displayMetrics
    val widthPx = maxOf(1, (widthDp * metrics.density).roundToInt())
    val heightPx = maxOf(1, (heightDp * metrics.density).roundToInt())
    val bmp = remember(glyph, widthPx, heightPx, color) {
        ArabicBitmap.renderGlyph(
            context = context,
            glyph = glyph,
            fontAsset = ArabicBitmap.SURAH_QCF_FONT,
            widthPx = widthPx,
            heightPx = heightPx,
            color = color,
        )
    } ?: return
    Image(
        provider = ImageProvider(bmp),
        contentDescription = null,
        modifier = GlanceModifier.width(widthDp.dp).height((bmp.height / metrics.density).dp),
        contentScale = ContentScale.Fit,
    )
}

@Composable
fun ReciterPhoto(
    context: Context,
    file: String?,
    name: String,
    widthDp: Int,
    heightDp: Int,
    cornerDp: Int,
) {
    val bmp = loadArtwork(context, file, maxOf(widthDp, heightDp))
    val modifier = GlanceModifier.width(widthDp.dp).height(heightDp.dp).cornerRadius(cornerDp.dp)
    if (bmp != null) {
        Image(
            provider = ImageProvider(bmp),
            contentDescription = name,
            modifier = modifier,
            contentScale = ContentScale.Crop,
        )
        return
    }
    Box(modifier.background(ColorProvider(WidgetPalette.RECITER_TILE)), contentAlignment = Alignment.Center) {
        Text(
            text = WidgetText.initials(name),
            style = TextStyle(color = WidgetColors.WHITE, fontSize = minOf(20, minOf(widthDp, heightDp) * 2 / 5).boxedSp, fontWeight = FontWeight.Bold),
        )
    }
}

@Composable
fun ArabicText(
    context: Context,
    text: String,
    font: String,
    widthDp: Float,
    maxHeightDp: Float,
    maxSp: Float,
    /** In dp: the room does not grow with the system's font size, so the least size must not either. */
    minDp: Float,
    maxLines: Int,
    center: Boolean,
    wholeLines: Boolean = false,
    color: Int = android.graphics.Color.WHITE,
) {
    val metrics = context.resources.displayMetrics
    val widthPx = maxOf(1, (widthDp * metrics.density).roundToInt())
    val heightPx = maxOf(1, (maxHeightDp * metrics.density).roundToInt())
    val largestSp = maxSp * widgetTextFactor(context)
    val bmp = remember(text, font, widthPx, heightPx, largestSp, minDp, maxLines, center, wholeLines, color) {
        ArabicBitmap.render(
            context = context,
            text = text,
            fontAsset = font,
            widthPx = widthPx,
            maxHeightPx = heightPx,
            maxTextPx = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, largestSp, metrics),
            minTextPx = minDp * metrics.density,
            color = color,
            center = center,
            maxLines = maxLines,
            wholeLines = wholeLines,
        )
    } ?: return
    Image(
        provider = ImageProvider(bmp),
        contentDescription = text,
        modifier = GlanceModifier.width(widthDp.dp).height((bmp.height / metrics.density).dp),
        contentScale = ContentScale.Fit,
    )
}

fun readingButtonGlyphArgb(context: Context): Int =
    if (isNightMode(context)) WidgetPalette.NIGHT.toArgb() else WidgetPalette.PAPER.toArgb()
