// @ai-generated
package com.bayaan.nativeapp.ui.navigation

import android.app.Application
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.material3.Text
import androidx.compose.runtime.BroadcastFrameClock
import androidx.compose.runtime.Recomposer
import androidx.compose.runtime.snapshots.Snapshot
import androidx.navigation.NavHostController
import androidx.navigation.compose.rememberNavController
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.File
import java.time.Duration
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.android.asCoroutineDispatcher
import kotlinx.coroutines.launch
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/**
 * Back and a tap that a busy main thread gets together. Without a Compose test rule, whose own scheduling
 * runs coroutines at once: here each one waits for its turn on the main thread, as it does on a phone.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class BackInOneMomentTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private lateinit var nav: NavHostController
    private lateinit var scope: BayaanDestinationScope
    private var crash: Throwable? = null

    private fun settle() {
        repeat(40) {
            // Compose does this itself, but only in the first test of a process.
            Snapshot.sendApplyNotifications()
            shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(50))
        }
        crash?.let { throw AssertionError("the app crashed", it) }
    }

    private fun recomposer(): Recomposer {
        val main = Handler(Looper.getMainLooper())
        lateinit var clock: BroadcastFrameClock
        clock = BroadcastFrameClock { main.postDelayed({ clock.sendFrame(SystemClock.uptimeMillis() * 1_000_000) }, 16) }
        val context = main.asCoroutineDispatcher() + clock + CoroutineExceptionHandler { _, e -> crash = e }
        return Recomposer(context).also { CoroutineScope(context).launch { it.runRecomposeAndApplyChanges() } }
    }

    private fun withApp(block: (ComponentActivity) -> Unit) {
        val dir = tempFolder.newFolder()
        val raw = BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = File(dir, "user.db").absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        UniFfiBayaanNativeEngine(initialEngine = raw, assetsRootDir = dir).use { engine ->
            val repo = RustBayaanRepository(nativeEngine = engine, ioDispatcher = Dispatchers.Unconfined)
            val catalog = ReadingThemeCatalog.fromFfi(engine.getReadingThemes())
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine.engine }, LanguageCode.EN)
            val activity = Robolectric.buildActivity(ComponentActivity::class.java).setup()
            val recomposer = recomposer()
            activity.get().setContent(recomposer) {
                nav = rememberNavController()
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        BayaanNavHost(
                            repository = repo,
                            playerBridge = InMemoryPlayerBridge(),
                            onLanguageChanged = {},
                            navController = nav,
                            screens = BayaanScreenSlots(
                                home = { scope = it },
                                surahs = {},
                                search = {},
                                collection = {},
                                settings = {},
                                settingsPage = { _, _ -> },
                                mushaf = { _, _ -> },
                                adhkar = { _, _ -> },
                                reciterDetail = { _, args -> Text(args.reciterId.orEmpty()) },
                            ),
                        )
                    }
                }
            }
            settle()
            block(activity.get())
            settle()
            activity.pause().stop().destroy()
            recomposer.cancel()
            repo.close()
        }
    }

    private fun open(id: String) {
        nav.navigate(BayaanRoutes.reciterDetail(id))
        settle()
    }

    @Test
    fun theArrowOfThePage() = withApp { activity ->
        open("x")
        open("y")
        open("z")
        activity.onBackPressedDispatcher.onBackPressed()
        scope.actions.back()
        settle()
        assertEquals("x", nav.currentBackStackEntry?.arguments?.getString(BayaanRoutes.ARG_RECITER_ID))
    }

    @Test
    fun aTab() = withApp { activity ->
        open("x")
        activity.onBackPressedDispatcher.onBackPressed()
        scope.actions.selectTab(BayaanRoutes.SEARCH)
        settle()
        assertEquals(BayaanRoutes.SEARCH, nav.currentDestination?.route)
        activity.onBackPressedDispatcher.onBackPressed()
        settle()
        assertEquals(BayaanRoutes.HOME, nav.currentDestination?.route)
    }

    @Test
    fun anotherBackAtOnce() = withApp { activity ->
        open("x")
        open("y")
        activity.onBackPressedDispatcher.onBackPressed()
        activity.onBackPressedDispatcher.onBackPressed()
        settle()
        assertEquals(BayaanRoutes.HOME, nav.currentDestination?.route)
    }
}
