package com.bayaan.nativeapp.media.car

import android.app.Application
import android.content.Context
import android.content.pm.ProviderInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.ParcelFileDescriptor
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.media3.common.util.UnstableApi
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiCarArtwork
import com.bayaan.core.ffi.FfiCarIconName
import com.bayaan.core.ffi.FfiLocalTimeContext
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.github.takahirom.roborazzi.captureRoboImage
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Roborazzi 1.59.0 + Robolectric 4.16.1 Native Graphics visual snapshot suite verifying:
 * 1. Real 256×256 PNG tiles streamed out of [CarArtworkProvider.openFile] using verbatim
 *    `develop-ref` SVG geometry for all 7 Android Auto icons (`loved`, `playlists`, `downloads`,
 *    `uploads`, `reciters`, `random`, custom `playlist` hex) plus monogram tiles from live Rust
 *    `carBuildSnapshot`.
 * 2. Exact 4-tab Android Auto browse hierarchy (`Home`, `Library`, `Reciters`, `Surahs`) localized
 *    via Rust `bayaan-i18n` and rendered with genuine staged `Manrope` (English LTR) and
 *    `IBMPlexSansArabic` (Arabic RTL) fonts via [LocaleFontProvider] and [BayaanTheme].
 */
@androidx.annotation.OptIn(UnstableApi::class)
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class CarArtworkAndBrowseVisualSnapshotTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private val fridayAfternoon = FfiLocalTimeContext(
        nowUnixMs = 1_796_997_600_000L,
        localYmd = "2026-12-11",
        localHour = 14u,
        localWeekday = 6u,
        tzOffsetMinutes = 0,
    )

    @After
    fun tearDown() {
        CarArtworkProvider.resetForTest()
        CarSnapshotStore.clearDiskCacheForTest()
        CarSnapshotStore.active = null
    }

    @Test
    fun carArtworkTilesAndBrowseTreeDarkEnSnapshot() {
        captureCarSurface(
            testName = "car_snap_dark_en",
            language = LanguageCode.EN,
            isLight = false,
            outputName = "car_auto_artwork_and_browse_dark_en.png",
        )
    }

    @Test
    fun carArtworkTilesAndBrowseTreeLightArSnapshot() {
        captureCarSurface(
            testName = "car_snap_light_ar",
            language = LanguageCode.AR,
            isLight = true,
            outputName = "car_auto_artwork_and_browse_light_ar.png",
        )
    }

    private fun captureCarSurface(
        testName: String,
        language: LanguageCode,
        isLight: Boolean,
        outputName: String,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val authority = "${context.packageName}${CarArtworkProvider.AUTHORITY_SUFFIX}"
        val provider = Robolectric.buildContentProvider(CarArtworkProvider::class.java)
            .create(ProviderInfo().apply { this.authority = authority })
            .get()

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
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = language,
            )
            val strings = i18n.strings.value
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = if (isLight) catalog.defaultLight else catalog.defaultDark

            val port = UniFfiCarEnginePort(session.nativeEngine.engine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val snapshot = store.refresh(fridayAfternoon)!!
            val tabTitleResolver: (com.bayaan.core.ffi.FfiCarTabKind) -> String = { tab ->
                CarBrowseTree.localizedTabTitle(tab) { key -> strings.get(key) }
            }
            val tabs = CarBrowseTree.children(
                parentId = CarBrowseTree.ROOT_ID,
                snapshot = snapshot,
                isLightArtwork = isLight,
                tabTitleResolver = tabTitleResolver,
            )
            val surahs = CarBrowseTree.children(CarBrowseTree.TAB_SURAHS, snapshot, isLightArtwork = isLight)
            assertEquals(4, tabs.size)
            assertEquals(114, surahs.size)

            val tileSpecs = listOf(
                strings.get("collection:collectionScreen.loved", fallback = "Loved") to
                    FfiCarArtwork.Icon(FfiCarIconName.LOVED, null),
                strings.get("common:terms.playlists", fallback = "Playlists") to
                    FfiCarArtwork.Icon(FfiCarIconName.PLAYLISTS, null),
                strings.get("common:terms.downloads", fallback = "Downloads") to
                    FfiCarArtwork.Icon(FfiCarIconName.DOWNLOADS, null),
                strings.get("common:terms.uploads", fallback = "Uploads") to
                    FfiCarArtwork.Icon(FfiCarIconName.UPLOADS, null),
                strings.get("common:terms.reciters", fallback = "Reciters") to
                    FfiCarArtwork.Icon(FfiCarIconName.RECITERS, null),
                strings.get("common:actions.shuffle", fallback = "Shuffle") to
                    FfiCarArtwork.Icon(FfiCarIconName.RANDOM, null),
                strings.get("common:terms.playlist", fallback = "Playlist") to
                    FfiCarArtwork.Icon(FfiCarIconName.PLAYLIST, "#22C55E"),
                strings.get("common:terms.reciter", fallback = "Reciter") to
                    FfiCarArtwork.Monogram(if (language == LanguageCode.AR) "م ع" else "MA", "#0F766E"),
            )
            val renderedTiles: List<Pair<String, Bitmap>> = tileSpecs.map { (label, artwork) ->
                val uri = CarArtworkProvider.uriFor(artwork, isLight = isLight)!!
                val pfd = provider.openFile(uri, "r")
                assertNotNull("Expected PNG stream for $uri", pfd)
                val bmp = ParcelFileDescriptor.AutoCloseInputStream(pfd!!).use {
                    BitmapFactory.decodeStream(it)
                }
                assertNotNull("Expected decoded bitmap for $uri", bmp)
                label to bmp!!
            }

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
                    BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
                        BayaanTheme(
                            readingTheme = themeSpec,
                            language = language,
                            themeCatalog = catalog,
                        ) {
                            CarAutoArtworkAndBrowsePreview(
                                tabTitles = tabs.map { it.mediaMetadata.title.toString() },
                                surahCount = surahs.size,
                                reciterCount = snapshot.reciters.size,
                                tiles = renderedTiles,
                            )
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage("build/outputs/roborazzi/$outputName")
        }
    }
}

@Composable
private fun CarAutoArtworkAndBrowsePreview(
    tabTitles: List<String>,
    surahCount: Int,
    reciterCount: Int,
    tiles: List<Pair<String, Bitmap>>,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val title = if (strings.language == LanguageCode.AR) "بيان · أندرويد أوتو" else "Bayaan Android Auto"
    val surahsSummary = strings.plural("common:counts.surahs", surahCount.toLong(), fallback = "$surahCount surahs")
    val recitersSummary = strings.plural("common:counts.reciters", reciterCount.toLong(), fallback = "$reciterCount reciters")
    // Exact 12/46 tile corner ratio matching baked 256×256 PNGs (64 * 12 / 46 ≈ 16.7dp).
    val tileCornerDp = (64f * CarArtworkKeys.ICON_CORNER_RATIO).dp

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.background)
            .padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text(
            text = title,
            style = Bayaan.type.style(22f, FontWeight.Bold),
            color = colors.text,
            modifier = Modifier.fillMaxWidth(),
        )
        Text(
            text = "${tabTitles.joinToString(" · ")}  ($surahsSummary · $recitersSummary)",
            style = Bayaan.type.style(13f, FontWeight.Medium),
            color = colors.textSecondary,
            modifier = Modifier.fillMaxWidth(),
        )
        tiles.chunked(4).forEach { row ->
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                row.forEach { (label, bmp) ->
                    Surface(
                        modifier = Modifier
                            .weight(1f)
                            .height(128.dp),
                        color = if (colors.isDark) colors.backgroundSecondary else colors.card,
                        shape = RoundedCornerShape(16.dp),
                        border = BorderStroke(1.dp, colors.text(if (colors.isDark) 0.12f else 0.08f)),
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(horizontal = 4.dp, vertical = 10.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center,
                        ) {
                            Image(
                                bitmap = bmp.asImageBitmap(),
                                contentDescription = label,
                                modifier = Modifier
                                    .size(64.dp)
                                    .clip(RoundedCornerShape(tileCornerDp)),
                            )
                            Spacer(Modifier.height(6.dp))
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(40.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    text = label,
                                    style = Bayaan.type.style(11f, FontWeight.SemiBold, lineHeight = 15f),
                                    color = colors.text,
                                    textAlign = TextAlign.Center,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.fillMaxWidth(),
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
