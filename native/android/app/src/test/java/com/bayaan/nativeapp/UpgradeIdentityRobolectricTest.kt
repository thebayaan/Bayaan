// @ai-generated
package com.bayaan.nativeapp

import android.app.Application
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Resources
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.drawable.AdaptiveIconDrawable
import android.graphics.drawable.Drawable
import android.util.TypedValue
import androidx.test.core.app.ApplicationProvider
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * What launchers and the system persist about the installed app has to survive an update from the
 * React Native releases: the launcher component, the widget provider components and the app icon.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class UpgradeIdentityRobolectricTest {

    private val context: Context = ApplicationProvider.getApplicationContext()

    @Test
    fun launcherComponentNameMatchesTheShippedApp() {
        val launcherIntent = Intent(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .setPackage(context.packageName)
        val launchers = context.packageManager.queryIntentActivities(launcherIntent, 0)

        assertEquals(listOf("com.bayaan.app.MainActivity"), launchers.map { it.activityInfo.name })
        assertEquals(MainActivity::class.java.name, launchers.single().activityInfo.targetActivity)
        assertEquals(
            ComponentName("com.bayaan.app", "com.bayaan.app.MainActivity"),
            context.packageManager.getLaunchIntentForPackage(context.packageName)?.component,
        )
    }

    @Test
    fun widgetProviderComponentNamesMatchTheShippedApp() {
        val updateIntent = Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE).setPackage(context.packageName)
        val providers = context.packageManager.queryBroadcastReceivers(updateIntent, 0)

        assertEquals(
            listOf(
                "expo.modules.bayaanwidgets.adhkar.AdhkarReceiver",
                "expo.modules.bayaanwidgets.ayahoftheday.AyahOfTheDayReceiver",
                "expo.modules.bayaanwidgets.bayaannow.BayaanNowReceiver",
                "expo.modules.bayaanwidgets.bedtime.BedtimeReceiver",
                "expo.modules.bayaanwidgets.continuelistening.ContinueListeningReceiver",
                "expo.modules.bayaanwidgets.continuereading.ContinueReadingReceiver",
                "expo.modules.bayaanwidgets.libraryshelf.LibraryShelfReceiver",
                "expo.modules.bayaanwidgets.pinnedreciter.PinnedReciterReceiver",
                "expo.modules.bayaanwidgets.quicksurah.QuickSurahReceiver",
                "expo.modules.bayaanwidgets.recentlyplayed.RecentlyPlayedReceiver",
                "expo.modules.bayaanwidgets.spotlight.ReciterSpotlightReceiver",
                "expo.modules.bayaanwidgets.tasbeeh.TasbeehReceiver",
            ),
            providers.map { it.activityInfo.name }.sorted(),
        )
        providers.forEach { Class.forName(it.activityInfo.name) }
    }

    @Test
    fun adaptiveIconShowsTheDarkStarburstOnLightBlue() {
        for (icon in listOf(R.mipmap.ic_launcher, R.mipmap.ic_launcher_round)) {
            val adaptive = context.getDrawable(icon) as AdaptiveIconDrawable
            assertEquals(Color.parseColor("#8DC9D6"), adaptive.background.render().getPixel(54, 54))

            val foreground = adaptive.foreground.render()
            val hub = foreground.getPixel(54, 57)
            assertEquals(255, Color.alpha(hub))
            assertTrue("The hub of the starburst must be dark", Color.luminance(hub) < 0.1f)
            assertEquals(0, Color.alpha(foreground.getPixel(5, 5)))
        }
    }

    @Test
    fun launcherIconHasBitmapsForAndroidVersionsWithoutAdaptiveIcons() {
        for (density in listOf("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi")) {
            for (name in listOf("ic_launcher", "ic_launcher_round")) {
                val file = File("src/main/res/mipmap-$density/$name.webp")
                assertTrue("Missing ${file.path}", file.isFile)
            }
        }
    }

    @Test
    fun launchScreenShowsTheLogoOnWhite() {
        assertLaunchScreen(background = Color.WHITE)
    }

    @Test
    @Config(qualifiers = "night")
    fun launchScreenShowsTheLogoOnBlackInDarkMode() {
        assertLaunchScreen(background = Color.BLACK)
    }

    private fun assertLaunchScreen(background: Int) {
        val activity = context.packageManager.getActivityInfo(
            ComponentName(context, MainActivity::class.java),
            0,
        )
        val theme = context.resources.newTheme().apply { applyStyle(activity.themeResource, true) }

        assertEquals(R.drawable.splash_window, theme.attribute(android.R.attr.windowBackground).resourceId)
        assertEquals(
            R.drawable.splashscreen_logo,
            theme.attribute(android.R.attr.windowSplashScreenAnimatedIcon).resourceId,
        )
        assertEquals(background, theme.attribute(android.R.attr.windowSplashScreenBackground).data)
        assertEquals(background, context.getColor(R.color.splashscreen_background))
    }

    private fun Resources.Theme.attribute(attr: Int): TypedValue =
        TypedValue().also { assertTrue(resolveAttribute(attr, it, true)) }

    private fun Drawable.render(): Bitmap {
        val bitmap = Bitmap.createBitmap(108, 108, Bitmap.Config.ARGB_8888)
        setBounds(0, 0, 108, 108)
        draw(Canvas(bitmap))
        return bitmap
    }
}
