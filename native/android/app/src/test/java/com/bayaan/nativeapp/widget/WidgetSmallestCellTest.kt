// @ai-generated
package com.bayaan.nativeapp.widget

import android.app.Application
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.TextView
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.emptyPreferences
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.datastore.preferences.core.preferencesOf
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.compose
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiWidgetKind
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.widget.continuelistening.ContinueListeningWidget
import com.bayaan.nativeapp.widget.ui.WidgetFontSize
import com.bayaan.nativeapp.widget.ui.WidgetSizes
import java.io.File
import java.util.TimeZone
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowLog

/** The widgets as a launcher shows them in their smallest cells: nothing may be cut off. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xhdpi")
class WidgetSmallestCellTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private val context: Context get() = ApplicationProvider.getApplicationContext()
    private val utc: TimeZone = TimeZone.getTimeZone("UTC")
    private val firstDayMs = 1_796_977_800_000L
    private var nextWidgetId = 7_001

    @After
    fun tearDown() {
        WidgetEngineLocator.setEngineProviderForTesting(null)
        WidgetEngineGateway.clearCaches()
        ArabicBitmap.clearCache()
        WidgetGlyphBitmaps.clearCache()
    }

    private fun px(dp: Float) = (dp * context.resources.displayMetrics.density).roundToInt()

    private fun withWidgets(block: (StagedRustSession) -> Unit) {
        context.getSharedPreferences(WidgetStorage.PREFS_NAME, Context.MODE_PRIVATE).edit().clear().commit()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            WidgetEngineLocator.setEngineProviderForTesting { session.nativeEngine.engine }
            block(session)
        }
    }

    /** The widget's real view, laid out in a cell of [size]. */
    private fun show(
        widget: GlanceAppWidget,
        size: DpSize,
        widgetId: Int = nextWidgetId++,
        state: Preferences = emptyPreferences(),
    ): View {
        val id = requireNotNull(
            GlanceAppWidgetManager(context).getGlanceIdBy(
                Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId),
            ),
        )
        val views = runBlocking {
            withContext(Dispatchers.Default) {
                withTimeout(15_000L) { widget.compose(context, id, size = size, state = state) }
            }
        }
        val dropped = ShadowLog.getLogs().filter { it.msg.orEmpty().startsWith("Truncated ") }
        assertTrue("Glance left elements out: ${dropped.map { it.msg }}", dropped.isEmpty())
        val host = FrameLayout(context)
        host.addView(views.apply(context, host))
        val width = px(size.width.value)
        val height = px(size.height.value)
        host.measure(
            View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY),
        )
        host.layout(0, 0, width, height)
        return host
    }

    private fun save(view: View, name: String) {
        val picture = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
        view.draw(Canvas(picture))
        save(picture, name)
    }

    private fun save(picture: Bitmap, name: String) {
        val file = File("build/outputs/roborazzi/$name.png").apply { parentFile?.mkdirs() }
        file.outputStream().use { picture.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    /** Every text or picture that is shortened, squeezed, or reaches out of the cell. */
    private fun cutOff(root: View): List<String> {
        val found = mutableListOf<String>()
        fun walk(view: View, left: Int, top: Int) {
            if (view.visibility != View.VISIBLE) return
            val right = left + view.width
            val bottom = top + view.height
            val isLeaf = view !is ViewGroup
            val name = (view as? TextView)?.text?.toString() ?: view.javaClass.simpleName
            if (isLeaf && view.width > 0 && (left < 0 || top < 0 || right > root.width || bottom > root.height)) {
                found += "'$name' reaches out of the cell: $left,$top-$right,$bottom of ${root.width}x${root.height}"
            }
            val text = (view as? TextView)?.layout
            if (text != null && name.isNotBlank()) {
                if (text.lineCount > 0 && text.getEllipsisCount(text.lineCount - 1) > 0) found += "'$name' is shortened"
                if (text.height > view.height) found += "'$name' is squeezed: ${text.height} px in ${view.height}"
            }
            if (view is ViewGroup) {
                for (i in 0 until view.childCount) {
                    val child = view.getChildAt(i)
                    walk(child, left + child.left, top + child.top)
                }
            }
        }
        walk(root, 0, 0)
        return found
    }

    @Test
    fun nothingIsCutOffInTheSmallestCells() = checkSmallestCells()

    @Test
    @Config(fontScale = 1.3f)
    fun nothingIsCutOffInTheSmallestCellsWithLargeText() = checkSmallestCells()

    @Test
    @Config(fontScale = 2f)
    fun nothingIsCutOffInTheSmallestCellsWithTheLargestText() = checkSmallestCells()

    private val largeCells = listOf(250.dp, 300.dp, 350.dp, 400.dp).map { DpSize(250.dp, it) }

    @Test
    fun nothingIsCutThroughInLargeCells() = checkCells(largeCells, longTextsMayEndInDots = true)

    @Test
    @Config(fontScale = 1.3f)
    fun nothingIsCutThroughInLargeCellsWithLargeText() = checkCells(largeCells, longTextsMayEndInDots = true)

    private fun checkSmallestCells() = checkCells(listOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM))

    private fun checkCells(sizes: List<DpSize>, longTextsMayEndInDots: Boolean = false) = withWidgets { session ->
        val engine = session.nativeEngine.engine
        // The longest name the catalogue has, and one of the longest surah names.
        val reciter = engine.listRecitersSortedByName(false).filter { it.rewayat.isNotEmpty() }.maxBy { it.name.length }
        for ((index, surah) in listOf(1, 36, 58, 63).withIndex()) {
            engine.recordListeningHistory(
                FfiListeningHistoryEntry(
                    id = "small-$surah",
                    reciterId = reciter.id,
                    rewayatId = reciter.rewayat.first().id,
                    surahNumber = surah.toUShort(),
                    positionMs = 30_000uL,
                    durationMs = 180_000uL,
                    isUserUpload = false,
                    userRecitationId = null,
                    titleOverride = null,
                    artistOverride = null,
                    playCount = 1u,
                    updatedAtMs = 1_796_970_000_000L + index,
                ),
                true,
            )
        }
        runBlocking { session.repository.setLastReadPage(549) }
        WidgetEngineGateway.refreshSnapshotFromEngine(context, engine, firstDayMs, utc)
        val configured = mapOf(
            FfiWidgetKind.QUICK_SURAH to WidgetConfigJson.encode(QuickSurahConfig(listOf(63, 36, 67, 56), reciter.id)),
            FfiWidgetKind.PINNED_RECITER to WidgetConfigJson.encode(PinnedReciterConfig(reciter.id)),
            FfiWidgetKind.TASBEEH to WidgetConfigJson.encode(TasbeehConfig("91")),
            FfiWidgetKind.LIBRARY_SHELF to WidgetConfigJson.encode(LibraryShelfConfig("favorites")),
            FfiWidgetKind.BEDTIME to WidgetConfigJson.encode(BedtimeConfig(63, reciter.id, 30, "rain")),
        )

        val problems = mutableListOf<String>()
        for (kind in BayaanWidgetSyncManager.ALL_ANDROID_WIDGET_KINDS) {
            val widget = requireNotNull(BayaanWidgetSyncManager.widgetForKind(kind))
            for (size in sizes) {
                val isWideOnly = kind == FfiWidgetKind.RECENTLY_PLAYED || kind == FfiWidgetKind.LIBRARY_SHELF
                if (isWideOnly && size == WidgetSizes.SMALL) continue
                val id = nextWidgetId++
                configured[kind]?.let { WidgetStorage.writeConfig(context, id, it) }
                val view = show(widget, size, id)
                val cell = "${size.width.value.toInt()}" + if (size.height > 110.dp) "x${size.height.value.toInt()}" else ""
                val name = "widget_cell_${kind.name.lowercase()}_${cell}_${context.resources.configuration.fontScale}"
                save(view, name)
                problems += cutOff(view)
                    .filterNot { longTextsMayEndInDots && it.endsWith(" is shortened") }
                    .map { "$name: $it" }
            }
        }
        assertTrue(problems.joinToString("\n", prefix = "\n"), problems.isEmpty())
    }

    private fun track(surah: Int, rewayah: String) = JSONObject()
        .put("surahId", surah)
        .put("surahName", "Surah $surah in $rewayah")
        .put("reciterId", "reciter")
        .put("reciterName", "Reciter")
        .put("rewayatId", rewayah)
        .put("isUserUpload", false)

    /** Continue Listening while surah 1 plays and [upNext] waits. */
    private fun playing(vararg upNext: JSONObject): Preferences {
        val snapshot = JSONObject()
            .put("version", WidgetWireModels.SCHEMA_VERSION)
            .put("generatedAt", System.currentTimeMillis())
            .put("theme", "system")
            .put(
                "nowPlaying",
                JSONObject().put("track", track(1, "hafs")).put("isPlaying", false)
                    .put("positionSec", 0.0).put("durationSec", 100.0).put("rate", 1.0),
            )
            .put("upNext", JSONArray(upNext.toList()))
            .put("recent", JSONArray())
            .put("defaultReciter", JSONObject.NULL)
            .put("reciterRecents", JSONObject())
            .put("lastRead", JSONObject.NULL)
            .put("tasbeeh", JSONObject())
        return preferencesOf(ContinueListeningWidget.SNAPSHOT_KEY to snapshot.toString())
    }

    @Test
    fun aHigherCellShowsMoreOfTheQueue() = withWidgets {
        val state = playing(*(2..6).map { track(it, "hafs") }.toTypedArray())
        for ((height, rows) in listOf(250 to 1, 300 to 2, 350 to 3, 400 to 4)) {
            val view = show(ContinueListeningWidget(), DpSize(250.dp, height.dp), state = state)
            save(view, "widget_queue_$height")
            assertEquals("$height dp", rows, (2..6).count { textView(view, "Surah $it in hafs") != null })
            assertEquals("$height dp", emptyList<String>(), cutOff(view))
        }
    }

    @Test
    fun rowsOfOneSurahInTwoRewayatEachPlayTheirOwn() = withWidgets {
        val state = playing(track(2, "hafs"), track(2, "warsh"))
        val view = show(ContinueListeningWidget(), DpSize(250.dp, 400.dp), state = state)

        for (rewayah in listOf("hafs", "warsh")) {
            var row: View? = textView(view, "Surah 2 in $rewayah")
            while (row != null && !row.hasOnClickListeners()) row = row.parent as? View
            requireNotNull(row) { "no row for $rewayah" }.performClick()
            val started = shadowOf(context as Application).nextStartedActivity
            val command = JSONObject(started.getStringExtra(WidgetCommandActivity.EXTRA_COMMAND)!!)
            assertEquals(rewayah, command.getString("rewayatId"))
        }
    }

    private fun textView(root: View, text: String): TextView? = when {
        root is TextView && root.text.toString() == text -> root
        root is ViewGroup -> (0 until root.childCount).firstNotNullOfOrNull { textView(root.getChildAt(it), text) }
        else -> null
    }

    @Test
    fun aNewFontSizeDrawsTheWidgetsAgainOnce() {
        val drawn = WidgetFontSize(1f)
        val config = Configuration().apply { fontScale = 1f }
        assertFalse(drawn.hasChanged(config))
        config.fontScale = 2f
        assertTrue(drawn.hasChanged(config))
        assertFalse(drawn.hasChanged(config))
        config.fontScale = 1f
        assertTrue(drawn.hasChanged(config))
    }

    @Test
    fun everyAyahOfTheDayIsWholeInATwoByTwoCell() = checkEveryAyah()

    @Test
    @Config(fontScale = 1.3f)
    fun everyAyahOfTheDayIsWholeWithLargeText() = checkEveryAyah()

    @Test
    @Config(fontScale = 2f)
    fun everyAyahOfTheDayIsWholeWithTheLargestText() = checkEveryAyah()

    private fun checkEveryAyah() = withWidgets { session ->
        val engine = session.nativeEngine.engine
        val ayat = LinkedHashMap<String, Pair<Long, String>>()
        for (day in 0 until 400) {
            val at = firstDayMs + day * 86_400_000L
            WidgetEngineGateway.refreshSnapshotFromEngine(context, engine, at, utc)
            val view = WidgetStorage.readSituational(context)?.ayahOfTheDay ?: continue
            if (view.key in ayat) break
            ayat[view.key] = at to view.arabic
        }
        println("AYAT ${ayat.size}, longest ${ayat.values.maxOf { it.second.length }} letters")
        assertTrue("only ${ayat.keys}", ayat.size > 5)

        // The widget's own room for the verse, in every size it can take.
        val rooms = mapOf(
            "2x2" to (86f to 116f), "lowest" to (86f to 86f), "wide and low" to (222f to 46f), "large" to (210f to 110f),
        )
        val leastDp = mapOf("2x2" to 8f, "lowest" to 5f, "wide and low" to 6f, "large" to 9f)
        val cut = rooms.flatMap { (name, room) ->
            ayat.filterValues { (_, arabic) ->
                !ArabicBitmap.fitsWhole(
                    context, arabic, ArabicBitmap.QURAN_FONT, px(room.first), px(room.second), px(leastDp.getValue(name)).toFloat(),
                )
            }.keys.map { "$name: $it" }
        }
        assertTrue("not whole: $cut", cut.isEmpty())

        // The widget itself with the longest one, in both low layouts.
        val problems = mutableListOf<String>()
        WidgetEngineGateway.refreshSnapshotFromEngine(context, engine, ayat.values.maxBy { it.second.length }.first, utc)
        // As pushed: what is only stored, the widget brings up to today's verse.
        val pushed = preferencesOf(
            stringPreferencesKey("situational") to requireNotNull(WidgetStorage.readSituationalJson(context)),
            longPreferencesKey("pushedAt") to 1L,
        )
        for (size in listOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM)) {
            val view = show(requireNotNull(BayaanWidgetSyncManager.widgetForKind(FfiWidgetKind.AYAH_OF_THE_DAY)), size, state = pushed)
            val scale = context.resources.configuration.fontScale
            save(view, "widget_cell_longest_ayah_${size.width.value.toInt()}_$scale")
            // Only the heading may end in dots, and only when the font is large.
            problems += cutOff(view).filterNot { scale > 1f && it.startsWith("'AYAH OF THE DAY") }
        }
        assertTrue(problems.joinToString("\n", prefix = "\n"), problems.isEmpty())

        // Pictures of the longest one as the widget draws it.
        val longest = ayat.values.maxBy { it.second.length }.second
        for ((name, room) in rooms) {
            val picture = requireNotNull(
                ArabicBitmap.render(
                    context, longest, ArabicBitmap.QURAN_FONT, px(room.first), px(room.second), px(26f).toFloat(),
                    px(leastDp.getValue(name)).toFloat(), 0xFF06151C.toInt(), center = true, maxLines = 12, wholeLines = true,
                ),
            )
            save(picture, "widget_cell_longest_${name.replace(' ', '_')}")
        }
    }
}
