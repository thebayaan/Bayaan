// @ai-generated
package com.bayaan.nativeapp.ui.settings

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.appcompat.app.AppCompatDelegate
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.key
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.text.TextLayoutResult
import androidx.core.os.LocaleListCompat
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.File
import kotlinx.coroutines.Dispatchers
import org.junit.After
import org.junit.Rule
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Shows one settings page over a live Rust engine. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
abstract class SettingsRobolectricTestBase {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    @After
    fun resetAppLocales() {
        runCatching { AppCompatDelegate.setApplicationLocales(LocaleListCompat.getEmptyLocaleList()) }
    }

    protected fun openFastEngine(name: String): UniFfiBayaanNativeEngine {
        val dir = tempFolder.newFolder(name)
        val db = File(dir, "user.db")
        val raw = BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = db.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        return UniFfiBayaanNativeEngine(initialEngine = raw, assetsRootDir = dir)
    }

    protected fun hasTestTagPrefix(prefix: String) = SemanticsMatcher("test tag starts with $prefix") { node ->
        node.config.getOrNull(SemanticsProperties.TestTag)?.startsWith(prefix) == true
    }

    /** A live engine, repository, settings bridge and English strings around [block]. */
    protected fun withSettingsHarness(name: String, block: SettingsHarness.() -> Unit) {
        openFastEngine(name).use { nativeEngine ->
            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val bridge = RustSettingsBridge(repo, { nativeEngine.engine }, Dispatchers.Unconfined)
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            try {
                SettingsHarness(nativeEngine.engine, repo, bridge, i18n, catalog).block()
            } finally {
                bridge.close()
                repo.close()
            }
        }
    }

    protected class SettingsHarness(
        val engine: BayaanEngine,
        val repo: RustBayaanRepository,
        val bridge: RustSettingsBridge,
        val i18n: BayaanLocalizationController,
        val catalog: ReadingThemeCatalog,
    ) {
        fun text(key: String) = i18n.strings.value.get(key)

        @androidx.compose.runtime.Composable
        fun Themed(content: @androidx.compose.runtime.Composable () -> Unit) {
            CompositionLocalProvider(LocalBayaanRepository provides repo) {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog, content = content)
                }
            }
        }

        @androidx.compose.runtime.Composable
        fun Screen() = SettingsScreen(
            repository = repo,
            onLanguageChanged = {},
            settingsBridge = bridge,
            engine = engine,
            localizationController = i18n,
        )

        @androidx.compose.runtime.Composable
        fun Mushaf() = MushafSettingsPage(
            repository = repo,
            bridge = bridge,
            onOpenReadingTheme = {},
            onBack = {},
            engine = engine,
            ioDispatcher = Dispatchers.Unconfined,
        )
    }

    protected fun SettingsHarness.show(content: @androidx.compose.runtime.Composable () -> Unit) {
        composeRule.setContent { Themed(content) }
        composeRule.waitForIdle()
    }

    protected fun click(tag: String) {
        composeRule.onNodeWithTag(tag).performScrollTo().performClick()
        composeRule.waitForIdle()
    }

    protected fun goBack() {
        composeRule.onNodeWithTag("settings_subpage_back_button").performClick()
        composeRule.waitForIdle()
    }

    protected fun textLayout(node: androidx.compose.ui.semantics.SemanticsNode): TextLayoutResult {
        val results = mutableListOf<TextLayoutResult>()
        composeRule.runOnUiThread { node.config[SemanticsActions.GetTextLayoutResult].action?.invoke(results) }
        return results.single()
    }
}
