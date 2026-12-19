package com.bayaan.nativeapp.deeplink

import android.app.Application
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiDeepLinkThemeHint
import com.bayaan.core.ffi.FfiWidgetCommand
import com.bayaan.nativeapp.MainActivity
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.navigation.BayaanRoutes
import com.bayaan.nativeapp.ui.navigation.DeepLinkTarget
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * Robolectric tests verifying [DeepLinkIntents] Android `Intent`/`PendingIntent` creation and
 * [MainActivity] deep-link target mapping across every canonical `origin/develop` route.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class DeepLinkIntentsRobolectricTest {

    private lateinit var context: Context
    private lateinit var engine: BayaanEngine

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        engine = BayaanEngine.inMemory()
        BayaanDeepLinkRouter.attachEngineProvider { engine }
    }

    @After
    fun tearDown() {
        BayaanDeepLinkRouter.attachEngineProvider(null)
        runCatching { engine.close() }
    }

    @Test
    fun viewIntentAndPendingIntentScopeToAppPackageAndSingleTopFlags() {
        val intent = DeepLinkIntents.viewIntent(
            context = context,
            destination = DeepLinkDestination.Reciter(
                slug = "mishary-alafasy",
                surah = 18,
                rewayah = "hafs",
                startSeconds = 90,
            ),
            engine = engine,
        )
        assertEquals(Intent.ACTION_VIEW, intent.action)
        assertEquals(context.packageName, intent.`package`)
        assertEquals(
            "bayaan://reciter/mishary-alafasy/18?rewayah=hafs&t=90",
            intent.dataString,
        )
        assertTrue(intent.flags and Intent.FLAG_ACTIVITY_NEW_TASK != 0)
        assertTrue(intent.flags and Intent.FLAG_ACTIVITY_CLEAR_TOP != 0)
        assertTrue(intent.flags and Intent.FLAG_ACTIVITY_SINGLE_TOP != 0)

        val pending = DeepLinkIntents.pendingIntent(
            context = context,
            destination = DeepLinkDestination.Mushaf(page = 293),
            requestCode = 7,
            engine = engine,
        )
        assertNotNull(pending)
    }

    @Test
    fun mainActivityMapsAllCanonicalDeepLinksAndRejectsForbiddenRoutes() {
        assertEquals(
            DeepLinkTarget.Reciter(
                reciterId = "mishary-alafasy",
                surah = 18,
                rewayah = "warsh",
                startSeconds = 125,
            ),
            MainActivity.parseDeepLinkString("bayaan://reciter/mishary-alafasy/18?rewayah=warsh&t=125"),
        )
        assertEquals(
            DeepLinkTarget.Adhkar(categoryId = "morning-adhkar", dhikrId = "83", openSaved = false),
            MainActivity.parseDeepLinkString("bayaan://adhkar/morning-adhkar/83"),
        )
        assertEquals(
            DeepLinkTarget.Adhkar(categoryId = "saved", dhikrId = null, openSaved = true),
            MainActivity.parseDeepLinkString("bayaan://adhkar/saved"),
        )
        assertEquals(
            DeepLinkTarget.AdhkarPlaying,
            MainActivity.parseDeepLinkString("bayaan://adhkar-playing"),
        )
        assertEquals(
            DeepLinkTarget.CollectionSection("downloads"),
            MainActivity.parseDeepLinkString("bayaan://collection/downloads"),
        )
        assertEquals(
            DeepLinkTarget.CollectionSection("playlists"),
            MainActivity.parseDeepLinkString("bayaan://collection/playlists"),
        )
        assertEquals(
            DeepLinkTarget.MushafPage(page = 5, rewayah = RewayahId.WARSH, themeHint = FfiDeepLinkThemeHint.DARK),
            MainActivity.parseDeepLinkString("bayaan://mushaf?page=5&rewayah=warsh&theme=dark"),
        )
        assertEquals(
            DeepLinkTarget.QuranVerse(
                verseKey = VerseKey(2, 255),
                rewayah = RewayahId.HAFS,
                wordPosition = 2,
                themeHint = FfiDeepLinkThemeHint.LIGHT,
            ),
            MainActivity.parseDeepLinkUri(Uri.parse("https://app.thebayaan.com/quran/2/255?rewayah=hafs&word=2&theme=light")),
        )
        assertEquals(DeepLinkTarget.OpenPlayer, MainActivity.parseDeepLinkString("bayaan://player"))
        assertEquals(DeepLinkTarget.Tab(BayaanRoutes.HOME), MainActivity.parseDeepLinkString("bayaan://home"))
        assertEquals(DeepLinkTarget.Tab(BayaanRoutes.SURAHS), MainActivity.parseDeepLinkString("bayaan://surahs"))
        assertEquals(DeepLinkTarget.Tab(BayaanRoutes.SEARCH), MainActivity.parseDeepLinkString("bayaan://search"))
        assertEquals(DeepLinkTarget.Tab(BayaanRoutes.COLLECTION), MainActivity.parseDeepLinkString("bayaan://collection"))
        assertEquals(DeepLinkTarget.Tab(BayaanRoutes.SETTINGS), MainActivity.parseDeepLinkString("bayaan://settings"))
        assertEquals(
            DeepLinkTarget.Uploads(organizeUploadId = null),
            MainActivity.parseDeepLinkString("bayaan://dataUrl=bayaanShareKey?nonce=n1#media"),
        )
        assertEquals(
            DeepLinkTarget.WidgetCommand(FfiWidgetCommand.SetPlayback(playing = false)),
            MainActivity.parseDeepLinkString("bayaan://widget/setPlayback?playing=false"),
        )

        // Forbidden / non-origin/develop routes strictly return null
        assertNull(MainActivity.parseDeepLinkString("bayaan://hifz"))
        assertNull(MainActivity.parseDeepLinkString("bayaan://khatmah"))
        assertNull(MainActivity.parseDeepLinkString("bayaan://onboarding"))
        assertNull(MainActivity.parseDeepLinkString("bayaan://reminders"))
    }
}
