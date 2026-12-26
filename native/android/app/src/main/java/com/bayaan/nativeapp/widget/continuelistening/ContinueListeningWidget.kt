package com.bayaan.nativeapp.widget.continuelistening

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.LinearProgressIndicator
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.appwidget.state.updateAppWidgetState
import androidx.glance.background
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.ContentScale
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.state.GlanceStateDefinition
import androidx.glance.state.PreferencesGlanceStateDefinition
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.bayaan.nativeapp.widget.AppLinks
import com.bayaan.nativeapp.widget.OverrideExpiryWorker
import com.bayaan.nativeapp.widget.PlaybackOverride
import com.bayaan.nativeapp.widget.PlaybackOverrideState
import com.bayaan.nativeapp.widget.WidgetCommandActivity
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetGlyphBitmaps
import com.bayaan.nativeapp.widget.WidgetSnapshot
import com.bayaan.nativeapp.widget.WidgetStorage
import com.bayaan.nativeapp.widget.WidgetText
import com.bayaan.nativeapp.widget.WidgetTrack
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.ui.Eyebrow
import com.bayaan.nativeapp.widget.ui.GeneratedSurahTile
import com.bayaan.nativeapp.widget.ui.Logo
import com.bayaan.nativeapp.widget.ui.PrimaryButton
import com.bayaan.nativeapp.widget.ui.SurahGlyph
import com.bayaan.nativeapp.widget.ui.SurahTint
import com.bayaan.nativeapp.widget.ui.WholeText
import com.bayaan.nativeapp.widget.ui.WidgetColors
import com.bayaan.nativeapp.widget.ui.WidgetPalette
import com.bayaan.nativeapp.widget.ui.fontScaleOf
import com.bayaan.nativeapp.widget.ui.reciterNames
import com.bayaan.nativeapp.widget.ui.surahNames
import com.bayaan.nativeapp.widget.ui.widgetSp
import org.json.JSONObject
import java.io.File
import kotlin.math.roundToInt

private val LocalArtCache = staticCompositionLocalOf<MutableMap<String, Bitmap?>> { HashMap() }

private fun decodeArt(file: File, px: Int): Bitmap? {
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeFile(file.path, bounds)
    if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
    var sample = 1
    while (minOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= px) sample *= 2
    val bmp = BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample })
        ?: return null
    if (bmp.width <= px && bmp.height <= px) return bmp
    val scale = px.toFloat() / maxOf(bmp.width, bmp.height)
    return Bitmap.createScaledBitmap(
        bmp,
        maxOf(1, (bmp.width * scale).roundToInt()),
        maxOf(1, (bmp.height * scale).roundToInt()),
        true,
    )
}

private fun cropTopFill(
    src: Bitmap,
    widthPx: Int,
    heightPx: Int,
    fraction: Float,
    fill: Int,
    bandPx: Int = heightPx,
): Bitmap {
    val out = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(out)
    val ground = if (fraction < 1f) src.getPixel(minOf(2, src.width - 1), minOf(2, src.height - 1)) else fill
    canvas.drawColor(ground)
    val srcH = src.height * fraction
    val scale = widthPx.toFloat() / src.width
    val drawnH = srcH * scale
    val band = minOf(heightPx, bandPx)
    val srcRect = Rect(0, 0, src.width, srcH.roundToInt().coerceAtLeast(1))
    val dst = if (drawnH <= band) {
        Rect(0, 0, widthPx, drawnH.roundToInt().coerceAtLeast(1))
    } else {
        val w = (src.width * band / srcH).roundToInt().coerceAtLeast(1)
        Rect((widthPx - w) / 2, 0, (widthPx + w) / 2, band)
    }
    canvas.drawBitmap(src, srcRect, dst, Paint(Paint.FILTER_BITMAP_FLAG))
    if (dst.width() < widthPx) featherEdges(canvas, dst, ground)
    return out
}

private fun featherEdges(canvas: Canvas, r: Rect, ground: Int) {
    val f = r.height() * 0.22f
    val clear = ground and 0x00FFFFFF
    fun band(x0: Float, y0: Float, x1: Float, y1: Float, rect: RectF) {
        val paint = Paint().apply {
            shader = LinearGradient(x0, y0, x1, y1, ground, clear, Shader.TileMode.CLAMP)
        }
        canvas.drawRect(rect, paint)
    }
    val l = r.left.toFloat()
    val t = r.top.toFloat()
    val rt = r.right.toFloat()
    val b = r.bottom.toFloat()
    band(l, 0f, l + f, 0f, RectF(l, t, l + f, b))
    band(rt, 0f, rt - f, 0f, RectF(rt - f, t, rt, b))
    band(0f, b, 0f, b - f, RectF(l, b - f, rt, b))
}

class ContinueListeningWidget : GlanceAppWidget() {
    companion object {
        val SMALL = DpSize(110.dp, 110.dp)
        val MEDIUM = DpSize(250.dp, 110.dp)
        val LARGE = DpSize(250.dp, 250.dp)

        /** Higher cells have room for more of the rows; the widget can be made 400 dp high. */
        private val LARGE_AND_HIGHER = listOf(300.dp, 350.dp, 400.dp).map { DpSize(LARGE.width, it) }
        private const val MOST_ROWS = 4
        const val TALL_DP = 150
        const val CARD_ART_FRACTION = 0.56f
        const val SMALL_CHROME_DP = 70

        val SNAPSHOT_KEY = stringPreferencesKey("snapshot")
        val OVERRIDE_KEY = stringPreferencesKey("playbackOverride")
        private const val PLAYING_LEASE_MS = 5 * 60_000L
        private val PUSHED_AT_KEY = longPreferencesKey("pushedAt")

        suspend fun pushState(context: Context) {
            val json = WidgetStorage.readSnapshotJson(context)
            val override = WidgetStorage.readPlaybackOverrideJson(context)
            val ids = GlanceAppWidgetManager(context).getGlanceIds(ContinueListeningWidget::class.java)
            for (id in ids) {
                updateAppWidgetState(context, id) { prefs ->
                    if (json != null) prefs[SNAPSHOT_KEY] = json else prefs.remove(SNAPSHOT_KEY)
                    if (override != null) prefs[OVERRIDE_KEY] = override else prefs.remove(OVERRIDE_KEY)
                    prefs[PUSHED_AT_KEY] = System.currentTimeMillis()
                }
                ContinueListeningWidget().update(context, id)
            }
            syncTrackEndRefresh(context, json, override)
        }

        /**
         * When a widget that shows a playing recitation is drawn again. Listening saves its place and so
         * puts this off; a process that was stopped meanwhile does not leave "Pause" there for long.
         */
        internal fun playingRefreshDelayMs(remainingWallSec: Double): Long =
            minOf((remainingWallSec * 1000).toLong() + 1_000L, PLAYING_LEASE_MS)

        fun syncTrackEndRefresh(context: Context, json: String?, overrideJson: String?) {
            val snapshot = WidgetWireModels.decodeSnapshot(json)
            val np = snapshot?.nowPlaying
            val playback = np?.let {
                PlaybackOverrideState.effective(
                    np = it,
                    generatedAt = snapshot.generatedAt,
                    override = PlaybackOverrideState.decodeOverride(overrideJson),
                    nowMs = System.currentTimeMillis(),
                )
            }
            if (playback?.isPlaying == true) {
                OverrideExpiryWorker.scheduleTrackEnd(context, playingRefreshDelayMs(playback.remainingWallSec))
            } else {
                OverrideExpiryWorker.cancelTrackEnd(context)
            }
        }
    }

    override val sizeMode = SizeMode.Responsive(setOf(SMALL, MEDIUM, LARGE) + LARGE_AND_HIGHER)
    override val stateDefinition: GlanceStateDefinition<*> = PreferencesGlanceStateDefinition

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        WidgetEngineGateway.refreshSnapshotIfStale(context)
        val initialJson = WidgetStorage.readSnapshotJson(context)
        val initialOverride = WidgetStorage.readPlaybackOverrideJson(context)
        provideContent {
            val prefs = currentState<Preferences>()
            val json = prefs[SNAPSHOT_KEY] ?: initialJson
            val overrideJson = prefs[OVERRIDE_KEY] ?: initialOverride
            val snapshot = remember(json) { WidgetWireModels.decodeSnapshot(json) }
            val override = remember(overrideJson) { PlaybackOverrideState.decodeOverride(overrideJson) }
            val artCache = remember(json) { HashMap<String, Bitmap?>() }
            CompositionLocalProvider(LocalArtCache provides artCache) {
                key(fontScaleOf(context)) { Content(context, snapshot, override) }
            }
        }
    }

    @Composable
    private fun Content(context: Context, s: WidgetSnapshot?, override: PlaybackOverride?) {
        val track = s?.nowPlaying?.track ?: s?.recent?.firstOrNull() ?: s?.upNext?.firstOrNull()
        val openPlayer = actionStartActivity(
            Intent(Intent.ACTION_VIEW, Uri.parse(AppLinks.url("player"))).setPackage(context.packageName),
        )
        val tint = ColorProvider(SurahTint.deep(track?.surahId ?: 0))
        val root = GlanceModifier.fillMaxSize().background(tint).cornerRadius(20.dp).clickable(openPlayer)

        if (s == null || track == null) {
            Column(
                modifier = root.padding(14.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Logo(context, 24)
                Spacer(GlanceModifier.height(8.dp))
                Text(
                    text = "Start listening",
                    style = TextStyle(color = WidgetColors.WHITE, fontWeight = FontWeight.Medium),
                )
            }
            return
        }
        val size = LocalSize.current
        val np = s.nowPlaying
        val playback = np?.let {
            PlaybackOverrideState.effective(it, s.generatedAt, override, System.currentTimeMillis())
        }
        val hero = Hero(
            track = track,
            hasNowPlaying = np != null,
            isPlaying = playback?.isPlaying ?: false,
            progress = if (np != null && playback != null && np.durationSec > 0) {
                val rate = if (np.rate > 0 && np.rate.isFinite()) np.rate else 1.0
                (1 - playback.remainingWallSec * rate / np.durationSec).toFloat().coerceIn(0f, 1f)
            } else {
                null
            },
            minutesLeft = playback?.let { (it.remainingWallSec / 60).roundToInt() },
        )
        val sideSource = if (s.upNext.isEmpty()) {
            s.recent.drop(if (s.nowPlaying == null) 1 else 0)
        } else {
            s.upNext.drop(if (s.nowPlaying == null && s.recent.isEmpty()) 1 else 0)
        }
        val sideTitle = if (s.upNext.isEmpty()) "Recent" else "Up next"
        when {
            size.width >= MEDIUM.width && size.height >= LARGE.height ->
                Large(
                    context = context,
                    hero = hero,
                    rows = sideSource.take(rowsThatFit(size.height.value, fontScaleOf(context), hero.hasNowPlaying)),
                    rowsTitle = sideTitle,
                    root = root.padding(16.dp),
                )
            size.width >= MEDIUM.width ->
                Medium(
                    context = context,
                    hero = hero,
                    next = sideSource.firstOrNull(),
                    nextTitle = sideTitle,
                    root = root.padding(if (size.height < TALL_DP.dp) 10.dp else 12.dp),
                )
            else ->
                Small(context, hero, root, size.width.value.toInt(), size.height.value.toInt())
        }
    }

    /** How many rows [Large] can show whole in a cell [heightDp] high. The numbers are those of its parts. */
    private fun rowsThatFit(heightDp: Float, fontScale: Float, hasNowPlaying: Boolean): Int {
        fun lines(vararg sp: Int) = sp.sum() * 1.4f * fontScale
        val hero = maxOf(88f, lines(10, 20, 12) + 6f + 40f)
        val progress = if (hasNowPlaying) 12f + 4f + 3f + lines(11) else 0f
        val heading = 10f + 1f + 10f + lines(10)
        val row = 6f + maxOf(36f, lines(13, 11))
        return ((heightDp - 32f - hero - progress - heading) / row).toInt().coerceIn(0, MOST_ROWS)
    }

    private class Hero(
        val track: WidgetTrack,
        val hasNowPlaying: Boolean,
        val isPlaying: Boolean,
        val progress: Float?,
        val minutesLeft: Int?,
    )

    private fun eyebrow(hero: Hero): String = when {
        hero.isPlaying -> "Now playing"
        hero.hasNowPlaying -> "Paused"
        else -> "Continue listening"
    }

    private fun cachedArt(context: Context, cache: MutableMap<String, Bitmap?>, file: String?, px: Int): Bitmap? =
        file?.let { name ->
            cache.getOrPut("$name@$px") {
                File(WidgetStorage.artworkDir(context), name).takeIf { it.exists() }?.let { decodeArt(it, px) }
            }
        }

    @Composable
    private fun Art(context: Context, track: WidgetTrack, size: Int) {
        val px = maxOf(1, (size * context.resources.displayMetrics.density).roundToInt())
        val bmp = cachedArt(context, LocalArtCache.current, track.artworkFile, px)
        val cornerDp = size / 6
        val keylineBmp = remember(size, cornerDp) { WidgetGlyphBitmaps.keyline(context, size, cornerDp) }
        Box(GlanceModifier.size(size.dp)) {
            if (bmp != null) {
                Image(
                    provider = ImageProvider(bmp),
                    contentDescription = null,
                    modifier = GlanceModifier.size(size.dp).cornerRadius(cornerDp.dp),
                    contentScale = ContentScale.Crop,
                )
            } else {
                GeneratedSurahTile(context, WidgetEngineGateway.surahInfo(context, track.surahId), size)
            }
            Image(
                provider = ImageProvider(keylineBmp),
                contentDescription = null,
                modifier = GlanceModifier.size(size.dp).cornerRadius(cornerDp.dp),
                contentScale = ContentScale.FillBounds,
            )
        }
    }

    @Composable
    private fun PlayButton(context: Context, hero: Hero, size: Int) {
        val track = hero.track
        val cmd = when {
            hero.hasNowPlaying -> JSONObject().put("type", "setPlayback").put("playing", !hero.isPlaying)
            track.isUserUpload || track.surahId == 0 -> return
            else -> playTrackCommandJson(track)
        }
        PrimaryButton(
            context = context,
            playing = hero.isPlaying,
            description = "Play",
            sizeDp = size,
            action = actionStartActivity(
                WidgetCommandActivity.intent(context, cmd)
                    .setData(Uri.parse("bayaan-widget://hero/${cmd.toString().hashCode()}")),
            ),
        )
    }

    @Composable
    private fun Progress(progress: Float?, modifier: GlanceModifier) {
        if (progress == null) return
        LinearProgressIndicator(
            progress = progress,
            modifier = modifier.height(4.dp),
            color = ColorProvider(WidgetPalette.GOLD),
            backgroundColor = ColorProvider(Color(0x33FFFFFF)),
        )
    }

    @Composable
    private fun TimeLeft(hero: Hero) {
        val m = hero.minutesLeft ?: return
        if (!hero.hasNowPlaying) return
        Text(
            text = "${m}m left",
            maxLines = 1,
            style = TextStyle(color = WidgetColors.SECONDARY, fontSize = 11.widgetSp, fontWeight = FontWeight.Medium),
        )
    }

    @Composable
    private fun Small(context: Context, hero: Hero, root: GlanceModifier, widthDp: Int, heightDp: Int) {
        val density = context.resources.displayMetrics.density
        val wPx = maxOf(1, (widthDp * density).roundToInt())
        val hPx = maxOf(1, (heightDp * density).roundToInt())
        val track = hero.track
        val surah = WidgetEngineGateway.surahInfo(context, track.surahId)
        val cardNamed = surah != null && track.artworkFile == surah.artworkFile
        val src = cachedArt(context, LocalArtCache.current, track.artworkFile, maxOf(wPx, hPx))
        val art = src?.let {
            cropTopFill(
                src = it,
                widthPx = wPx,
                heightPx = hPx,
                fraction = if (cardNamed) CARD_ART_FRACTION else 1f,
                fill = SurahTint.deep(track.surahId).toArgb(),
                bandPx = if (cardNamed) (hPx - (SMALL_CHROME_DP * density).roundToInt()).coerceAtLeast(1) else hPx,
            )
        }
        val scrimBmp = remember { WidgetGlyphBitmaps.scrim(context) }
        Box(root) {
            if (art != null) {
                Image(
                    provider = ImageProvider(art),
                    contentDescription = null,
                    modifier = GlanceModifier.fillMaxSize(),
                    contentScale = ContentScale.FillBounds,
                )
            } else {
                Box(
                    modifier = GlanceModifier.fillMaxSize()
                        .background(ColorProvider(SurahTint.base(track.surahId)))
                        .padding(12.dp),
                    contentAlignment = Alignment.TopEnd,
                ) {
                    if (surah != null && surah.qcfGlyph.isNotEmpty()) {
                        SurahGlyph(context, surah.qcfGlyph, 70f, 36f)
                    }
                }
            }
            Image(
                provider = ImageProvider(scrimBmp),
                contentDescription = null,
                modifier = GlanceModifier.fillMaxSize(),
                contentScale = ContentScale.FillBounds,
            )
            Column(GlanceModifier.fillMaxSize().padding(12.dp), verticalAlignment = Alignment.Bottom) {
                WholeText(
                    context = context,
                    names = surahNames(track.surahName),
                    widthDp = widthDp - 24f,
                    maxSp = 15,
                    color = WidgetColors.WHITE,
                )
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        text = WidgetText.fitName(track.reciterName, maxOf(6, (widthDp - 64) / 7)),
                        maxLines = 1,
                        modifier = GlanceModifier.defaultWeight(),
                        style = TextStyle(color = WidgetColors.SECONDARY, fontSize = 12.widgetSp, fontWeight = FontWeight.Medium),
                    )
                    Spacer(GlanceModifier.width(4.dp))
                    PlayButton(context, hero, 34)
                }
            }
        }
    }

    @Composable
    private fun Medium(
        context: Context,
        hero: Hero,
        next: WidgetTrack?,
        nextTitle: String,
        root: GlanceModifier,
    ) {
        val short = LocalSize.current.height < TALL_DP.dp
        val textWidth = LocalSize.current.width.value - if (short) 20f + 80f + 12f else 24f + 96f + 14f
        Row(root, verticalAlignment = Alignment.CenterVertically) {
            Art(context, hero.track, if (short) 80 else 96)
            Spacer(GlanceModifier.width(if (short) 12.dp else 14.dp))
            Column(GlanceModifier.defaultWeight().fillMaxHeight()) {
                if (!short) Eyebrow(eyebrow(hero))
                WholeText(
                    context = context,
                    names = surahNames(hero.track.surahName),
                    widthDp = textWidth,
                    maxSp = 18,
                    color = WidgetColors.WHITE,
                )
                WholeText(
                    context = context,
                    names = reciterNames(hero.track.reciterName),
                    widthDp = textWidth,
                    maxSp = 12,
                    color = WidgetColors.SECONDARY,
                    fontWeight = FontWeight.Medium,
                )
                Spacer(GlanceModifier.defaultWeight())
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    PlayButton(context, hero, if (short) 32 else 40)
                    if (next != null) {
                        Spacer(GlanceModifier.width(10.dp))
                        Column(GlanceModifier.defaultWeight()) {
                            Text(
                                text = nextTitle,
                                maxLines = 1,
                                style = TextStyle(color = WidgetColors.SECONDARY, fontSize = 10.widgetSp, fontWeight = FontWeight.Medium),
                            )
                            Text(
                                text = next.surahName,
                                maxLines = 1,
                                style = TextStyle(color = WidgetColors.WHITE, fontSize = 12.widgetSp, fontWeight = FontWeight.Bold),
                            )
                        }
                    }
                }
                if (hero.hasNowPlaying && !short) {
                    Spacer(GlanceModifier.height(6.dp))
                    Progress(hero.progress, GlanceModifier.fillMaxWidth())
                }
            }
        }
    }

    @Composable
    private fun Large(
        context: Context,
        hero: Hero,
        rows: List<WidgetTrack>,
        rowsTitle: String,
        root: GlanceModifier,
    ) {
        Column(root) {
            Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Art(context, hero.track, 88)
                Spacer(GlanceModifier.width(14.dp))
                val textWidth = LocalSize.current.width.value - 32f - 88f - 14f
                Column(GlanceModifier.defaultWeight()) {
                    Eyebrow(eyebrow(hero))
                    WholeText(
                        context = context,
                        names = surahNames(hero.track.surahName),
                        widthDp = textWidth,
                        maxSp = 20,
                        color = WidgetColors.WHITE,
                    )
                    WholeText(
                        context = context,
                        names = reciterNames(hero.track.reciterName),
                        widthDp = textWidth,
                        maxSp = 12,
                        color = WidgetColors.SECONDARY,
                        fontWeight = FontWeight.Medium,
                    )
                    Spacer(GlanceModifier.height(6.dp))
                    PlayButton(context, hero, 40)
                }
            }
            if (hero.hasNowPlaying) {
                Spacer(GlanceModifier.height(12.dp))
                Progress(hero.progress, GlanceModifier.fillMaxWidth())
                Spacer(GlanceModifier.height(3.dp))
                TimeLeft(hero)
            }
            if (rows.isNotEmpty()) {
                Spacer(GlanceModifier.height(10.dp))
                Spacer(GlanceModifier.fillMaxWidth().height(1.dp).background(ColorProvider(Color(0x24FFFFFF))))
                Spacer(GlanceModifier.height(10.dp))
                Eyebrow(rowsTitle)
                // In a column of their own: Glance drops what comes after the tenth element of one.
                Column(GlanceModifier.fillMaxWidth()) {
                    rows.forEach { t -> TrackRow(context, t, 36) }
                }
            }
        }
    }

    private fun playTrackCommandJson(t: WidgetTrack): JSONObject =
        JSONObject()
            .put("type", "playTrack")
            .put("surahId", t.surahId)
            .put("reciterId", t.reciterId)
            .put("rewayatId", t.rewayatId ?: JSONObject.NULL)
            .put("ayah", JSONObject.NULL)

    @Composable
    private fun TrackRow(context: Context, t: WidgetTrack, art: Int) {
        val cmd = playTrackCommandJson(t)
        val base = if (t.isUserUpload || t.surahId == 0) {
            GlanceModifier
        } else {
            GlanceModifier.clickable(
                actionStartActivity(
                    WidgetCommandActivity.intent(context, cmd)
                        // Rows with the same data share one intent, and then the last row's command.
                        .setData(Uri.parse("bayaan-widget://row/${t.surahId}/${t.reciterId}/${t.rewayatId.orEmpty()}")),
                ),
            )
        }
        val playBmp = remember { WidgetGlyphBitmaps.play(context, 14, 0xCCFFFFFF.toInt()) }
        Row(base.fillMaxWidth().padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Art(context, t, art)
            Spacer(GlanceModifier.width(10.dp))
            Column(GlanceModifier.defaultWeight()) {
                Text(
                    text = t.surahName,
                    maxLines = 1,
                    style = TextStyle(color = WidgetColors.WHITE, fontSize = 13.widgetSp, fontWeight = FontWeight.Bold),
                )
                Text(
                    text = t.reciterName,
                    maxLines = 1,
                    style = TextStyle(color = WidgetColors.SECONDARY, fontSize = 11.widgetSp),
                )
            }
            Image(
                provider = ImageProvider(playBmp),
                contentDescription = null,
                modifier = GlanceModifier.size(14.dp),
            )
        }
    }
}
