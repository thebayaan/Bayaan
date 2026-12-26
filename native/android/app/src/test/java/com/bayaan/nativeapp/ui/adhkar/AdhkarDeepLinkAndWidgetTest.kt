package com.bayaan.nativeapp.ui.adhkar

import com.bayaan.core.models.AdhkarTimeWindow
import com.bayaan.nativeapp.core.StagedRustTestHarness
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Live-JNI verification of canonical Adhkar deep-link super-category resolution and
 * Morning/Evening time-window mapping strictly against Rust's 29 hydrated super-categories.
 */
class AdhkarDeepLinkAndWidgetTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Test
    fun resolveAdhkarSuperCategoryHandlesCanonicalAliasesAndSourceIds() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_deeplink"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val categories = backend.listSuperCategories()

            assertEquals(29, categories.size)
            assertEquals("morning-adhkar", resolveAdhkarSuperCategory("morning-adhkar", categories)?.id)
            assertEquals("morning-adhkar", resolveAdhkarSuperCategory("morning", categories)?.id)
            assertEquals("evening-adhkar", resolveAdhkarSuperCategory("evening", categories)?.id)
            assertEquals("before-sleep", resolveAdhkarSuperCategory("sleep", categories)?.id)
            assertEquals("before-sleep", resolveAdhkarSuperCategory("before-sleep", categories)?.id)
            assertEquals("after-salah", resolveAdhkarSuperCategory("after_prayer", categories)?.id)
            assertEquals("waking-up", resolveAdhkarSuperCategory("1", categories)?.id)
            assertNull(resolveAdhkarSuperCategory(null, categories))
            assertNull(resolveAdhkarSuperCategory("   ", categories))
        }
    }

    @Test
    fun adhkarTimeWindowForCategoryMapsMorningAndEveningOnly() {
        assertEquals(AdhkarTimeWindow.MORNING, adhkarTimeWindowForCategory("morning-adhkar"))
        assertEquals(AdhkarTimeWindow.MORNING, adhkarTimeWindowForCategory("morning"))
        assertEquals(AdhkarTimeWindow.EVENING, adhkarTimeWindowForCategory("evening-adhkar"))
        assertEquals(AdhkarTimeWindow.EVENING, adhkarTimeWindowForCategory("evening"))
        assertNull(adhkarTimeWindowForCategory("before-sleep"))
        assertNull(adhkarTimeWindowForCategory("travel"))
        assertNull(adhkarTimeWindowForCategory("after-salah"))
    }
}
