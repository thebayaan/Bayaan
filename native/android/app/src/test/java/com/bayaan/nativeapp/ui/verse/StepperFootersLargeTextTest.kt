// @ai-generated
package com.bayaan.nativeapp.ui.verse

import android.app.Application
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.ui.study.studyPaletteFor
import com.bayaan.nativeapp.ui.theme.BayaanColors
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class StepperFootersLargeTextTest {
    @Rule
    @JvmField
    val compose = createMainThreadComposeRule()

    @Test
    fun noButtonBreaksItsWord() {
        val palette = studyPaletteFor(colors = BayaanColors.of(), readingTheme = null)
        compose.setContent {
            CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, fontScale = 2f)) {
                Column(Modifier.width(330.dp)) {
                    WordStudyPinnedStepperFooter(11, 128, palette, onPreviousWord = {}, onNextWord = {})
                    VerseStepperFooter("2:253–2:257", true, true, palette, onPrevious = {}, onNext = {})
                }
            }
        }
        for (word in listOf("Next", "Previous", "Prev")) {
            val shown = compose.onAllNodesWithText(word, useUnmergedTree = true)
            repeat(shown.fetchSemanticsNodes().size.also { assertEquals(word, if (word == "Next") 2 else 1, it) }) { index ->
                val layouts = mutableListOf<TextLayoutResult>()
                shown[index].performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
                assertEquals(word, 1, layouts.single().lineCount)
            }
        }
    }
}
