package com.bayaan.nativeapp.widget

import android.app.Application
import android.content.Context
import android.graphics.Bitmap
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.core.ffi.FfiWidgetAdhkarPeriodKind
import com.bayaan.core.ffi.studioQcfSurahNameChar
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.widget.adhkar.AdhkarStyle
import com.bayaan.nativeapp.widget.bedtime.BedtimeConfigContent
import com.bayaan.nativeapp.widget.libraryshelf.LibraryShelfConfigContent
import com.bayaan.nativeapp.widget.pinnedreciter.PinnedReciterConfigContent
import com.bayaan.nativeapp.widget.quicksurah.QuickSurahConfigContent
import com.bayaan.nativeapp.widget.tasbeeh.TasbeehConfigContent
import com.bayaan.nativeapp.widget.ui.BayaanWidgetConfigTheme
import com.bayaan.nativeapp.widget.ui.SurahTint
import com.bayaan.nativeapp.widget.ui.WidgetPalette
import com.github.takahirom.roborazzi.captureRoboImage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.util.TimeZone
import kotlin.math.roundToInt

/**
 * Deterministic Roborazzi + Robolectric Native Graphics visual snapshot suite for Bayaan Android
 * AppWidgets & Configuration Activities using real staged `Manrope`, `IBMPlexSansArabic`,
 * `DigitalKhattFont`, `ScheherazadeNew`, and `surah-name-qcf` fonts (never Roboto fallback)
 * hydrated directly from live Rust `BayaanEngine.buildWidgetSnapshotWithOptions`:
 *
 * 1. `widget_config_quick_surah_light.png`
 * 2. `widget_config_bedtime_dark.png`
 * 3. `widget_config_tasbeeh_rtl_ar.png`
 * 4. `widget_config_pinned_reciter_and_shelf_light.png`
 * 5. `widget_surface_bitmaps_all12_showcase.png` (all 12 canonical Android Glance widgets)
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class WidgetVisualSnapshotTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private val morningFridayMs = 1_796_977_800_000L
    private val utcTz: TimeZone = TimeZone.getTimeZone("UTC")

    @After
    fun tearDown() {
        WidgetEngineLocator.setEngineProviderForTesting(null)
        WidgetEngineGateway.clearCaches()
        ArabicBitmap.clearCache()
        WidgetGlyphBitmaps.clearCache()
    }

    private fun snapshotPath(name: String): String = "build/outputs/roborazzi/$name"

    private fun withHydratedWidgetHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        beforeRefresh: (Context, StagedRustSession) -> Unit = { _, _ -> },
        block: (Context, StagedRustSession) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        context.getSharedPreferences(WidgetStorage.PREFS_NAME, Context.MODE_PRIVATE).edit().clear().commit()
        WidgetEngineGateway.clearCaches()
        ArabicBitmap.clearCache()
        WidgetGlyphBitmaps.clearCache()

        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(testName),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            if (language != LanguageCode.EN) {
                runBlocking {
                    session.repository.updatePreferences { it.copy(language = language) }
                }
            }
            val engine = session.nativeEngine.engine
            WidgetEngineLocator.setEngineProviderForTesting { engine }
            beforeRefresh(context, session)
            WidgetEngineGateway.refreshSnapshotFromEngine(context, engine, morningFridayMs, utcTz)
            block(context, session)
        }
    }

    @Test
    fun quickSurahConfigLightSnapshot() {
        withHydratedWidgetHarness("snap_widget_quick_surah_light") { context, session ->
            val engine = session.nativeEngine.engine
            val surahs = WidgetEngineGateway.allSurahs(context, engine)
            val reciters = WidgetStorage.readCatalog(context)?.reciters.orEmpty()

            composeRule.setContent {
                BayaanWidgetConfigTheme(darkTheme = false) {
                    QuickSurahConfigContent(
                        initialConfig = WidgetConfigJson.decodeQuickSurah(null),
                        surahs = surahs,
                        reciters = reciters,
                        onSave = {},
                        onCancel = {},
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("widget_config_quick_surah_light.png"))
        }
    }

    @Test
    fun bedtimeConfigDarkSnapshot() {
        withHydratedWidgetHarness("snap_widget_bedtime_dark") { context, session ->
            val engine = session.nativeEngine.engine
            val surahs = WidgetEngineGateway.allSurahs(context, engine)
            val reciters = WidgetStorage.readCatalog(context)?.reciters.orEmpty()

            composeRule.setContent {
                BayaanWidgetConfigTheme(darkTheme = true) {
                    // Realistic dark home-screen wallpaper backdrop under dark scrim (no white-window washout).
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(Color(0xFF0A1118)),
                    ) {
                        BedtimeConfigContent(
                            initialConfig = BedtimeConfig(67, reciters.firstOrNull()?.id, 30, "rain"),
                            surahs = surahs,
                            reciters = reciters,
                            onSave = {},
                            onCancel = {},
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("widget_config_bedtime_dark.png"))
        }
    }

    @Test
    fun tasbeehConfigArabicRtlSnapshot() {
        withHydratedWidgetHarness("snap_widget_tasbeeh_ar", language = LanguageCode.AR) { context, _ ->
            val adhkar = WidgetStorage.readCatalog(context)?.adhkar.orEmpty()

            composeRule.setContent {
                BayaanWidgetConfigTheme(darkTheme = false) {
                    TasbeehConfigContent(
                        initialConfig = WidgetConfigJson.decodeTasbeeh(null),
                        adhkar = adhkar,
                        onPick = {},
                        onCancel = {},
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("widget_config_tasbeeh_rtl_ar.png"))
        }
    }

    @Test
    fun pinnedReciterAndLibraryShelfConfigLightSnapshot() {
        withHydratedWidgetHarness(
            testName = "snap_widget_pinned_shelf_light",
            beforeRefresh = { _, session ->
                val engine = session.nativeEngine.engine
                val reciter = runCatching { engine.searchReciters(null, null, null, false).firstOrNull() }.getOrNull()
                val reciterId = reciter?.id ?: "mishary-alafasy"
                val rewayatId = reciter?.rewayat?.firstOrNull()?.id
                engine.createPlaylist(
                    FfiUserPlaylist(
                        id = "pl-morning",
                        name = "Morning Recitations",
                        description = null,
                        color = "#1F9D6B",
                        createdAtMs = 1_700_000_001L,
                        updatedAtMs = 1_700_000_001L,
                        itemCount = 3u,
                    ),
                )
                listOf(1u, 36u, 56u).forEachIndexed { idx, surah ->
                    engine.addPlaylistTrack(
                        FfiPlaylistTrack(
                            id = "pt-m-$idx",
                            playlistId = "pl-morning",
                            surahNumber = surah.toUShort(),
                            reciterId = reciterId,
                            rewayatId = rewayatId,
                            userRecitationId = null,
                            orderIndex = idx.toUInt(),
                            addedAtMs = 1_700_000_002L + idx,
                        ),
                    )
                }
                engine.createPlaylist(
                    FfiUserPlaylist(
                        id = "pl-friday",
                        name = "Friday Al-Kahf",
                        description = null,
                        color = "#5645A1",
                        createdAtMs = 1_700_000_010L,
                        updatedAtMs = 1_700_000_010L,
                        itemCount = 1u,
                    ),
                )
                engine.addPlaylistTrack(
                    FfiPlaylistTrack(
                        id = "pt-f-0",
                        playlistId = "pl-friday",
                        surahNumber = 18u,
                        reciterId = reciterId,
                        rewayatId = rewayatId,
                        userRecitationId = null,
                        orderIndex = 0u,
                        addedAtMs = 1_700_000_011L,
                    ),
                )
            },
        ) { context, _ ->
            val reciters = WidgetStorage.readCatalog(context)?.reciters.orEmpty().take(4)
            val playlists = WidgetStorage.readContent(context)?.playlists.orEmpty()

            composeRule.setContent {
                BayaanWidgetConfigTheme(darkTheme = false) {
                    // Unified single outer scrim with both cards cleanly framed (zero split seam or clipped shadow).
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(Color.Black.copy(alpha = 0.45f))
                            .padding(horizontal = 20.dp, vertical = 24.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Column(
                            modifier = Modifier.fillMaxWidth(),
                            verticalArrangement = Arrangement.spacedBy(16.dp),
                        ) {
                            PinnedReciterConfigContent(
                                initialConfig = PinnedReciterConfig(reciterId = reciters.firstOrNull()?.id),
                                reciters = reciters,
                                showScrim = false,
                                onPick = {},
                                onCancel = {},
                            )
                            LibraryShelfConfigContent(
                                initialConfig = LibraryShelfConfig(WidgetConfigJson.DOWNLOADS_SOURCE_ID),
                                playlists = playlists,
                                showScrim = false,
                                onPick = {},
                                onCancel = {},
                            )
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("widget_config_pinned_reciter_and_shelf_light.png"))
        }
    }

    @Test
    fun widgetSurfaceBitmapsAll12ShowcaseSnapshot() {
        withHydratedWidgetHarness("snap_widget_bitmaps_showcase") { context, session ->
            val engine = session.nativeEngine.engine
            val situational = WidgetStorage.readSituational(context)
            val catalog = WidgetStorage.readCatalog(context)
            val morningStyle = AdhkarStyle.forPeriod(FfiWidgetAdhkarPeriodKind.MORNING)

            val ayahArabic = situational?.ayahOfTheDay?.arabic
                ?.takeIf { it.isNotBlank() }
                ?: "ٱللَّهُ لَآ إِلَٰهَ إِلَّا هُوَ ٱلْحَىُّ ٱلْقَيُّومُ"
            val ayahTranslation = situational?.ayahOfTheDay?.translation
                ?.takeIf { it.isNotBlank() }
                ?: "Unquestionably, by the remembrance of Allah hearts are assured."
            val ayahRef = situational?.ayahOfTheDay?.reference ?: "Al-Baqarah 2:255"
            val spotlightName = situational?.spotlightReciter?.name
                ?: catalog?.reciters?.firstOrNull()?.name
                ?: "Mishary Alafasy"
            val pinnedName = catalog?.reciters?.firstOrNull()?.name ?: "Mishary Alafasy"

            val qcfMulk = studioQcfSurahNameChar(67u) ?: "الملك"

            val density = context.resources.displayMetrics.density
            fun renderSurahCardGlyph(surahId: Int, tileDp: Int): Bitmap {
                val glyph = studioQcfSurahNameChar(surahId.toUShort()) ?: "سورة"
                val widthPx = (tileDp * 0.90f * density).roundToInt().coerceAtLeast(1)
                val heightPx = (tileDp * 0.72f * density).roundToInt().coerceAtLeast(1)
                return requireNotNull(
                    ArabicBitmap.renderGlyph(
                        context = context,
                        glyph = glyph,
                        fontAsset = ArabicBitmap.SURAH_QCF_FONT,
                        widthPx = widthPx,
                        heightPx = heightPx,
                        color = 0xFFFFFFFF.toInt(),
                    ),
                )
            }

            fun surahName(surahId: Int): String =
                runCatching { engine.surah(surahId.toUShort()).name }.getOrDefault("Surah $surahId")

            val quranAyahBmp = requireNotNull(
                ArabicBitmap.render(
                    context = context,
                    text = ayahArabic,
                    fontAsset = ArabicBitmap.QURAN_FONT,
                    widthPx = 440,
                    maxHeightPx = 128,
                    maxTextPx = 40f,
                    minTextPx = 20f,
                    color = WidgetPalette.PAPER_INK.toArgb(),
                    center = true,
                    maxLines = 3,
                    wholeLines = true,
                ),
            )
            val pageGlimpseBmp = requireNotNull(
                ArabicBitmap.render(
                    context = context,
                    text = "ٱلْحَمْدُ لِلَّهِ ٱلَّذِىٓ أَنزَلَ عَلَىٰ عَبْدِهِ ٱلْكِتَٰبَ وَلَمْ يَجْعَل لَّهُۥ عِوَجَا ۝١ قَيِّمًا لِّيُنذِرَ بَأْسًا شَدِيدًا",
                    fontAsset = ArabicBitmap.QURAN_FONT,
                    widthPx = 440,
                    maxHeightPx = 156,
                    maxTextPx = 28f,
                    minTextPx = 16f,
                    color = WidgetPalette.PAPER_INK.toArgb(),
                    center = true,
                    maxLines = 2,
                    wholeLines = true,
                ),
            )
            val morningDhikrBmp = requireNotNull(
                ArabicBitmap.render(
                    context = context,
                    text = WidgetDhikrText.cleanDhikrArabic("أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ وَالْحَمْدُ لِلَّهِ"),
                    fontAsset = ArabicBitmap.DHIKR_FONT,
                    widthPx = 440,
                    maxHeightPx = 104,
                    maxTextPx = 38f,
                    minTextPx = 18f,
                    color = morningStyle.primary,
                    center = true,
                    maxLines = 2,
                    wholeLines = true,
                ),
            )
            val tasbeehDhikrBmp = requireNotNull(
                ArabicBitmap.render(
                    context = context,
                    text = WidgetDhikrText.tasbeehDisplayText("سُبْحَانَ اللَّهِ وَبِحَمْدِهِ"),
                    fontAsset = ArabicBitmap.DHIKR_FONT,
                    widthPx = 180,
                    maxHeightPx = 44,
                    maxTextPx = 26f,
                    minTextPx = 14f,
                    color = 0xFFFFFFFF.toInt(),
                    center = true,
                    maxLines = 1,
                ),
            )
            val mulkQcfBmp = requireNotNull(
                ArabicBitmap.render(
                    context = context,
                    text = qcfMulk,
                    fontAsset = ArabicBitmap.SURAH_QCF_FONT,
                    widthPx = 300,
                    maxHeightPx = 92,
                    maxTextPx = 56f,
                    minTextPx = 24f,
                    color = 0xFFFFFFFF.toInt(),
                    center = true,
                    maxLines = 1,
                ),
            )
            val kahfHeroBmp = renderSurahCardGlyph(18, 44)
            val yasinHeroBmp = renderSurahCardGlyph(36, 48)
            val quickShelfTiles = listOf(18, 36, 67, 56).map { id ->
                Triple(id, surahName(id), renderSurahCardGlyph(id, 38))
            }
            val recentShelfTiles = listOf(18, 36, 55, 67).map { id ->
                Triple(id, surahName(id), renderSurahCardGlyph(id, 38))
            }
            val downloadShelfTiles = listOf(2, 19, 56, 18).map { id ->
                Triple(id, surahName(id), renderSurahCardGlyph(id, 38))
            }
            val pinnedReciterRows = listOf(1, 36).map { id ->
                Triple(id, surahName(id), renderSurahCardGlyph(id, 24))
            }
            val spotlightReciterRows = listOf(18, 67).map { id ->
                Triple(id, surahName(id), renderSurahCardGlyph(id, 24))
            }

            // Authentic production bitmap renderers with exact WidgetPalette / AdhkarStyle tokens.
            val misbahaBmp = RingBitmap.beads(
                sizePx = 240,
                beads = 33,
                filled = 21,
                color = WidgetPalette.ACCENT.toArgb(),
                trackColor = 0x33FFFFFF,
            )
            val countPillRingBmp = RingBitmap.render(
                sizePx = 48,
                strokePx = 5.5f,
                progress = 0.67f,
                color = morningStyle.onAccent,
                trackColor = (morningStyle.onAccent and 0x00FFFFFF) or 0x4D000000,
            )
            val markBmp = WidgetGlyphBitmaps.bayaanMark(context, 16)
            val playPaperBmp = WidgetGlyphBitmaps.play(context, 14, WidgetPalette.PAPER.toArgb())
            val playBedtimeBmp = WidgetGlyphBitmaps.play(context, 16, WidgetPalette.BEDTIME.toArgb())
            val playWhiteBmp = WidgetGlyphBitmaps.play(context, 16, 0xFFFFFFFF.toInt())
            val pauseWhiteBmp = WidgetGlyphBitmaps.pause(context, 16, 0xFFFFFFFF.toInt())
            val playAdhkarBmp = WidgetGlyphBitmaps.play(context, 14, morningStyle.primary)
            val nextAdhkarBmp = WidgetGlyphBitmaps.next(context, 14, morningStyle.primary)
            val sunBmp = WidgetGlyphBitmaps.sun(context, 16, morningStyle.accent)
            val moonBmp = WidgetGlyphBitmaps.moon(context, 16, WidgetPalette.MOON.toArgb())

            composeRule.setContent {
                BayaanWidgetConfigTheme(darkTheme = true) {
                    Column(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(Color(0xFF040D12))
                            .padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        // Row 1: 1. Continue Listening + 2. Continue Reading
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(152.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            WidgetCard(background = SurahTint.deep(18), modifier = Modifier.weight(1f)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text(
                                        text = "CONTINUE LISTENING",
                                        color = Color(0xCCFFFFFF),
                                        fontSize = 9.sp,
                                        fontWeight = FontWeight.Bold,
                                        letterSpacing = 0.6.sp,
                                    )
                                    // Exact 6:5 viewport ratio for Bayaan starburst mark
                                    Image(
                                        bitmap = markBmp.asImageBitmap(),
                                        contentDescription = null,
                                        modifier = Modifier.width(16.8.dp).height(14.dp),
                                    )
                                }
                                Spacer(Modifier.height(8.dp))
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    SurahCardPreview(
                                        surahId = 18,
                                        glyphBmp = kahfHeroBmp,
                                        sizeDp = 44.dp,
                                        cornerDp = 10.dp,
                                    )
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            text = "Al-Kahf",
                                            color = Color.White,
                                            fontSize = 14.sp,
                                            fontWeight = FontWeight.Bold,
                                            maxLines = 1,
                                        )
                                        Text(
                                            text = pinnedName,
                                            color = Color(0xCCFFFFFF),
                                            fontSize = 10.sp,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                    }
                                }
                                Spacer(Modifier.weight(1f))
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text("Up next · Ya-Sin", color = Color(0x99FFFFFF), fontSize = 10.sp, maxLines = 1)
                                    PrimaryButtonPreview(
                                        fill = WidgetPalette.ACCENT,
                                        iconBmp = playWhiteBmp,
                                        sizeDp = 28.dp,
                                        iconSizeDp = 13.dp,
                                    )
                                }
                            }

                            WidgetCard(background = WidgetPalette.PAPER, modifier = Modifier.weight(1f)) {
                                Text(
                                    text = "CONTINUE READING",
                                    color = WidgetPalette.PAPER_LABEL,
                                    fontSize = 9.sp,
                                    fontWeight = FontWeight.Bold,
                                    letterSpacing = 0.6.sp,
                                )
                                Spacer(Modifier.height(5.dp))
                                Surface(
                                    modifier = Modifier.fillMaxWidth().height(60.dp),
                                    shape = RoundedCornerShape(10.dp),
                                    color = WidgetPalette.PAPER,
                                    border = BorderStroke(1.dp, WidgetPalette.PAPER_RULE),
                                ) {
                                    Column(
                                        modifier = Modifier
                                            .fillMaxSize()
                                            .padding(horizontal = 6.dp, vertical = 4.dp),
                                        horizontalAlignment = Alignment.CenterHorizontally,
                                    ) {
                                        Text(
                                            text = "Al-Kahf",
                                            color = WidgetPalette.PAPER_LABEL,
                                            fontSize = 9.sp,
                                            fontWeight = FontWeight.Bold,
                                            maxLines = 1,
                                        )
                                        Spacer(Modifier.height(2.dp))
                                        Image(
                                            bitmap = pageGlimpseBmp.asImageBitmap(),
                                            contentDescription = null,
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .weight(1f),
                                            contentScale = ContentScale.Fit,
                                        )
                                    }
                                }
                                Spacer(Modifier.weight(1f))
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.Bottom,
                                ) {
                                    Text(
                                        text = "Al-Kahf",
                                        color = WidgetPalette.PAPER_INK,
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.Bold,
                                        maxLines = 1,
                                    )
                                    Text(
                                        text = "Page 293 · Juz 15",
                                        color = WidgetPalette.PAPER_SECONDARY,
                                        fontSize = 9.5.sp,
                                        maxLines = 1,
                                    )
                                }
                                Spacer(Modifier.height(5.dp))
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .height(4.dp)
                                        .clip(RoundedCornerShape(2.dp))
                                        .background(WidgetPalette.PAPER_RULE),
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .fillMaxWidth(293f / 604f)
                                            .fillMaxHeight()
                                            .background(WidgetPalette.PAPER_LABEL),
                                    )
                                }
                            }
                        }

                        // Row 2: 3. Ayah of the Day + 4. Morning & Evening Adhkar
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(146.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            WidgetCard(background = WidgetPalette.PAPER, modifier = Modifier.weight(1f)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            text = "AYAH OF THE DAY",
                                            color = WidgetPalette.PAPER_LABEL,
                                            fontSize = 8.5.sp,
                                            fontWeight = FontWeight.Bold,
                                            letterSpacing = 0.5.sp,
                                            maxLines = 1,
                                        )
                                        Text(
                                            text = ayahRef,
                                            color = WidgetPalette.PAPER_SECONDARY,
                                            fontSize = 9.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                    }
                                    Spacer(Modifier.width(6.dp))
                                    PrimaryButtonPreview(
                                        fill = WidgetPalette.PAPER_INK,
                                        iconBmp = playPaperBmp,
                                        sizeDp = 24.dp,
                                        iconSizeDp = 11.dp,
                                    )
                                }
                                Spacer(Modifier.height(4.dp))
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .weight(1f),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Image(
                                        bitmap = quranAyahBmp.asImageBitmap(),
                                        contentDescription = null,
                                        modifier = Modifier.fillMaxSize(),
                                        contentScale = ContentScale.Fit,
                                    )
                                }
                                Spacer(Modifier.height(4.dp))
                                Text(
                                    text = ayahTranslation,
                                    color = WidgetPalette.PAPER_SECONDARY,
                                    fontSize = 9.sp,
                                    lineHeight = 11.5.sp,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                    textAlign = TextAlign.Center,
                                    modifier = Modifier.fillMaxWidth(),
                                )
                            }

                            WidgetCard(background = Color(morningStyle.background), modifier = Modifier.weight(1f)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Image(bitmap = sunBmp.asImageBitmap(), contentDescription = null, modifier = Modifier.size(14.dp))
                                    Spacer(Modifier.width(5.dp))
                                    Text(
                                        text = "Morning Adhkar",
                                        color = Color(morningStyle.primary),
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.Bold,
                                        modifier = Modifier.weight(1f),
                                        maxLines = 1,
                                    )
                                    Text(
                                        text = "1 of 24",
                                        color = Color(morningStyle.secondary),
                                        fontSize = 10.sp,
                                        fontWeight = FontWeight.Bold,
                                    )
                                }
                                Image(
                                    bitmap = morningDhikrBmp.asImageBitmap(),
                                    contentDescription = null,
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .weight(1f),
                                    contentScale = ContentScale.Fit,
                                )
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .size(24.dp)
                                            .clip(CircleShape)
                                            .background(Color(morningStyle.track)),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Image(bitmap = playAdhkarBmp.asImageBitmap(), contentDescription = null, modifier = Modifier.size(12.dp))
                                    }
                                    Spacer(Modifier.weight(1f))
                                    Row(
                                        modifier = Modifier
                                            .height(26.dp)
                                            .clip(RoundedCornerShape(13.dp))
                                            .background(Color(morningStyle.accent))
                                            .padding(start = 5.dp, end = 9.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        Image(bitmap = countPillRingBmp.asImageBitmap(), contentDescription = null, modifier = Modifier.size(15.dp))
                                        Spacer(Modifier.width(4.dp))
                                        Text(
                                            text = "Count · 3",
                                            color = Color(morningStyle.onAccent),
                                            fontSize = 10.sp,
                                            fontWeight = FontWeight.Bold,
                                        )
                                    }
                                    Spacer(Modifier.width(5.dp))
                                    Box(
                                        modifier = Modifier
                                            .size(24.dp)
                                            .clip(CircleShape)
                                            .background(Color(morningStyle.track)),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Image(bitmap = nextAdhkarBmp.asImageBitmap(), contentDescription = null, modifier = Modifier.size(12.dp))
                                    }
                                }
                            }
                        }

                        // Row 3: 5. Tasbeeh (#0B1E26 + #1F9D6B beads + centered count) + 6. Bedtime (Al-Mulk 67 + #E8D9A8 Moon)
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(138.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            WidgetCard(background = WidgetPalette.INK, modifier = Modifier.weight(1f), padding = 8.dp) {
                                Box(
                                    modifier = Modifier.fillMaxSize(),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Image(
                                        bitmap = misbahaBmp.asImageBitmap(),
                                        contentDescription = null,
                                        modifier = Modifier.size(118.dp),
                                    )
                                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                        Image(
                                            bitmap = tasbeehDhikrBmp.asImageBitmap(),
                                            contentDescription = null,
                                            modifier = Modifier.width(68.dp).height(18.dp),
                                            contentScale = ContentScale.Fit,
                                        )
                                        Text(
                                            text = "21",
                                            color = Color.White,
                                            fontSize = 24.sp,
                                            fontWeight = FontWeight.Bold,
                                            lineHeight = 26.sp,
                                        )
                                        Text(
                                            text = "of 33",
                                            color = Color(0xB3FFFFFF),
                                            fontSize = 10.sp,
                                            fontWeight = FontWeight.Medium,
                                        )
                                    }
                                }
                            }

                            WidgetCard(background = WidgetPalette.BEDTIME, modifier = Modifier.weight(1f)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Image(bitmap = moonBmp.asImageBitmap(), contentDescription = null, modifier = Modifier.size(14.dp))
                                    Spacer(Modifier.width(5.dp))
                                    Text(
                                        text = "BEDTIME",
                                        color = WidgetPalette.MOON,
                                        fontSize = 9.sp,
                                        fontWeight = FontWeight.Bold,
                                        letterSpacing = 0.6.sp,
                                        modifier = Modifier.weight(1f),
                                    )
                                    Image(
                                        bitmap = markBmp.asImageBitmap(),
                                        contentDescription = null,
                                        modifier = Modifier.width(16.8.dp).height(14.dp),
                                    )
                                }
                                Image(
                                    bitmap = mulkQcfBmp.asImageBitmap(),
                                    contentDescription = null,
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .weight(1f),
                                    contentScale = ContentScale.Fit,
                                )
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text("Al-Mulk", color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold, maxLines = 1)
                                        Text("30 min · Rain", color = Color(0xB3FFFFFF), fontSize = 10.sp, maxLines = 1)
                                    }
                                    PrimaryButtonPreview(
                                        fill = WidgetPalette.MOON,
                                        iconBmp = playBedtimeBmp,
                                        sizeDp = 28.dp,
                                        iconSizeDp = 14.dp,
                                    )
                                }
                            }
                        }

                        // Row 4: 7. Quick Surah (ReciterPhoto + "with {reciter}" + 4-tile SurahTile row) + 8. Pinned Reciter
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(138.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            WidgetCard(background = WidgetPalette.INK, modifier = Modifier.weight(1f)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    ReciterPhotoPreview(
                                        name = pinnedName,
                                        sizeDp = 20.dp,
                                        cornerDp = 10.dp,
                                        initialsSp = 8.sp,
                                    )
                                    Spacer(Modifier.width(7.dp))
                                    Text(
                                        text = "with $pinnedName",
                                        color = Color(0xCCFFFFFF),
                                        fontSize = 10.5.sp,
                                        fontWeight = FontWeight.Medium,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                                Spacer(Modifier.weight(1f))
                                SurahTileShelfRow(tiles = quickShelfTiles, tileDp = 38.dp)
                                Spacer(Modifier.weight(1f))
                            }

                            WidgetCard(background = WidgetPalette.RECITER, modifier = Modifier.weight(1f)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    ReciterPhotoPreview(
                                        name = pinnedName,
                                        sizeDp = 36.dp,
                                        cornerDp = 10.dp,
                                        initialsSp = 12.sp,
                                    )
                                    Spacer(Modifier.width(8.dp))
                                    Text(
                                        text = pinnedName,
                                        color = Color.White,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Bold,
                                        lineHeight = 14.sp,
                                        maxLines = 2,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.weight(1f),
                                    )
                                    Spacer(Modifier.width(6.dp))
                                    PrimaryButtonPreview(
                                        fill = WidgetPalette.ACCENT,
                                        iconBmp = playWhiteBmp,
                                        sizeDp = 28.dp,
                                        iconSizeDp = 13.dp,
                                    )
                                }
                                Spacer(Modifier.height(10.dp))
                                Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
                                    pinnedReciterRows.forEach { (id, name, bmp) ->
                                        ReciterSurahRowPreview(surahId = id, name = name, glyphBmp = bmp)
                                    }
                                }
                            }
                        }

                        // Row 5: 9. Recently Played (ShelfHeader + 4-tile SurahTile row) + 10. Library Downloads Shelf
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(132.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            WidgetCard(background = WidgetPalette.INK, modifier = Modifier.weight(1f)) {
                                Text(
                                    text = "Recently Played",
                                    color = Color.White,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.Bold,
                                    maxLines = 1,
                                )
                                Spacer(Modifier.weight(1f))
                                SurahTileShelfRow(tiles = recentShelfTiles, tileDp = 38.dp)
                                Spacer(Modifier.weight(1f))
                            }

                            WidgetCard(background = WidgetPalette.INK, modifier = Modifier.weight(1f)) {
                                Column {
                                    Text(
                                        text = "Downloads",
                                        color = Color.White,
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.Bold,
                                        maxLines = 1,
                                    )
                                    Text(
                                        text = "4 surahs",
                                        color = Color(0xCCFFFFFF),
                                        fontSize = 10.sp,
                                        maxLines = 1,
                                    )
                                }
                                Spacer(Modifier.weight(1f))
                                SurahTileShelfRow(tiles = downloadShelfTiles, tileDp = 38.dp)
                                Spacer(Modifier.weight(1f))
                            }
                        }

                        // Row 6: 11. Reciter Spotlight ("Today's reciter" + rounded-square photo + PrimaryButton + rows)
                        //      + 12. Bayaan Now (NowPlayingCard matching Surah 36 Ya-Sin on SurahTint.deep(36))
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(138.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            WidgetCard(background = WidgetPalette.RECITER, modifier = Modifier.weight(1f)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    ReciterPhotoPreview(
                                        name = spotlightName,
                                        sizeDp = 36.dp,
                                        cornerDp = 10.dp,
                                        initialsSp = 12.sp,
                                    )
                                    Spacer(Modifier.width(8.dp))
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            text = "Today's reciter",
                                            color = WidgetPalette.GOLD,
                                            fontSize = 9.5.sp,
                                            fontWeight = FontWeight.Bold,
                                            maxLines = 1,
                                        )
                                        Text(
                                            text = spotlightName,
                                            color = Color.White,
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.Bold,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                    }
                                    Spacer(Modifier.width(6.dp))
                                    PrimaryButtonPreview(
                                        fill = WidgetPalette.ACCENT,
                                        iconBmp = playWhiteBmp,
                                        sizeDp = 28.dp,
                                        iconSizeDp = 13.dp,
                                    )
                                }
                                Spacer(Modifier.height(10.dp))
                                Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
                                    spotlightReciterRows.forEach { (id, name, bmp) ->
                                        ReciterSurahRowPreview(surahId = id, name = name, glyphBmp = bmp)
                                    }
                                }
                            }

                            WidgetCard(background = SurahTint.deep(36), modifier = Modifier.weight(1f)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                                ) {
                                    SurahCardPreview(
                                        surahId = 36,
                                        glyphBmp = yasinHeroBmp,
                                        sizeDp = 48.dp,
                                        cornerDp = 10.dp,
                                    )
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            text = "NOW PLAYING",
                                            color = Color(0xCCFFFFFF),
                                            fontSize = 9.sp,
                                            fontWeight = FontWeight.Bold,
                                            letterSpacing = 0.5.sp,
                                            maxLines = 1,
                                        )
                                        Text(
                                            text = "Ya-Sin",
                                            color = Color.White,
                                            fontSize = 16.sp,
                                            fontWeight = FontWeight.Bold,
                                            maxLines = 1,
                                        )
                                    }
                                }
                                Spacer(Modifier.weight(1f))
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text(
                                        text = pinnedName,
                                        color = Color(0xCCFFFFFF),
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.Medium,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.weight(1f),
                                    )
                                    Spacer(Modifier.width(8.dp))
                                    PrimaryButtonPreview(
                                        fill = WidgetPalette.ACCENT,
                                        iconBmp = pauseWhiteBmp,
                                        sizeDp = 34.dp,
                                        iconSizeDp = 15.dp,
                                    )
                                }
                            }
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("widget_surface_bitmaps_all12_showcase.png"))
        }
    }

    @Composable
    private fun PrimaryButtonPreview(
        fill: Color,
        iconBmp: Bitmap,
        sizeDp: Dp,
        iconSizeDp: Dp,
    ) {
        Box(
            modifier = Modifier
                .size(sizeDp)
                .clip(CircleShape)
                .background(fill),
            contentAlignment = Alignment.Center,
        ) {
            Image(
                bitmap = iconBmp.asImageBitmap(),
                contentDescription = null,
                modifier = Modifier.size(iconSizeDp),
            )
        }
    }

    @Composable
    private fun SurahCardPreview(
        surahId: Int,
        glyphBmp: Bitmap,
        sizeDp: Dp,
        cornerDp: Dp,
    ) {
        val shape = RoundedCornerShape(cornerDp)
        Box(
            modifier = Modifier
                .size(sizeDp)
                .clip(shape)
                .background(SurahTint.base(surahId))
                .border(1.dp, Color(0x2EFFFFFF), shape)
                .padding(2.dp),
            contentAlignment = Alignment.Center,
        ) {
            Image(
                bitmap = glyphBmp.asImageBitmap(),
                contentDescription = null,
                modifier = Modifier.fillMaxSize(),
                contentScale = ContentScale.Fit,
            )
        }
    }

    @Composable
    private fun SurahTileShelfRow(
        tiles: List<Triple<Int, String, Bitmap>>,
        tileDp: Dp,
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            tiles.forEach { (id, name, bmp) ->
                Column(
                    modifier = Modifier.weight(1f),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    SurahCardPreview(
                        surahId = id,
                        glyphBmp = bmp,
                        sizeDp = tileDp,
                        cornerDp = 8.dp,
                    )
                    Spacer(Modifier.height(4.dp))
                    Text(
                        text = name,
                        color = Color(0xCCFFFFFF),
                        fontSize = 7.5.sp,
                        fontWeight = FontWeight.Medium,
                        letterSpacing = (-0.2).sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }
        }
    }

    @Composable
    private fun ReciterPhotoPreview(
        name: String,
        sizeDp: Dp,
        cornerDp: Dp,
        initialsSp: androidx.compose.ui.unit.TextUnit,
    ) {
        Box(
            modifier = Modifier
                .size(sizeDp)
                .clip(RoundedCornerShape(cornerDp))
                .background(WidgetPalette.RECITER_TILE),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = WidgetText.initials(name),
                color = Color.White,
                fontSize = initialsSp,
                fontWeight = FontWeight.Bold,
            )
        }
    }

    @Composable
    private fun ReciterSurahRowPreview(
        surahId: Int,
        name: String,
        glyphBmp: Bitmap,
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            SurahCardPreview(
                surahId = surahId,
                glyphBmp = glyphBmp,
                sizeDp = 24.dp,
                cornerDp = 5.dp,
            )
            Spacer(Modifier.width(8.dp))
            Text(
                text = name,
                color = Color.White,
                fontSize = 12.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }

    @Composable
    private fun WidgetCard(
        background: Color,
        modifier: Modifier = Modifier,
        padding: Dp = 11.dp,
        content: @Composable ColumnScope.() -> Unit,
    ) {
        Surface(
            modifier = modifier.fillMaxHeight(),
            shape = RoundedCornerShape(20.dp),
            color = background,
        ) {
            Column(
                modifier = Modifier.fillMaxSize().padding(padding),
                content = content,
            )
        }
    }
}
