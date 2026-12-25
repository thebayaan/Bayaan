// @ai-generated
package com.bayaan.nativeapp.ui.search

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.text.TextRange
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** A tapped root or recent search replaces the query: typing goes on behind it, not in its middle. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SearchBarCursorTest {
    @get:Rule
    val compose = createComposeRule()

    private var query by mutableStateOf("")

    private fun cursor(): TextRange =
        compose.onNodeWithTag("search_input_field").fetchSemanticsNode().config[SemanticsProperties.TextSelectionRange]

    @Test
    fun aQueryFromOutsidePutsTheCursorAtItsEnd() {
        compose.setContent {
            AndroidUniversalSearchBar(
                query = query,
                isSearchActive = true,
                onQueryChange = { query = it },
                onFocus = {},
                onClear = {},
                onCancel = {},
                onSubmit = {},
            )
        }
        compose.onNodeWithTag("search_input_field").performTextInput("wfv")
        assertEquals(TextRange(3), cursor())

        compose.runOnIdle { query = "root:ص ب ر" }
        assertEquals(TextRange(query.length), cursor())

        compose.onNodeWithTag("search_input_field").performTextInput("x")
        compose.runOnIdle { assertEquals("root:ص ب رx", query) }
    }
}
