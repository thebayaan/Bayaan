// @ai-generated
package com.bayaan.nativeapp.ui.settings

import org.junit.Assert.assertEquals
import org.junit.Test

/** The list of what can be downloaded, as `TranslationsContent.tsx` builds it. */
class EditionGroupsTest {
    private fun row(id: String, title: String, language: String) = EditionRow(id, title, "", language)

    @Test
    fun editionsStandUnderTheirLanguageInTheGivenOrder() {
        val groups = groupEditionsByLanguage(
            listOf(
                row("1", "pickthall", "en"),
                row("2", "Feti Mehdiu", "Albanian"),
                row("3", "A. J. Arberry", "english"),
                row("4", "Unknown", "xx"),
            ),
            languages = listOf("en", "am", "sq"),
        )
        assertEquals(listOf("en", "sq", "xx"), groups.map { it.first })
        assertEquals(listOf("3", "1"), groups.first().second.map { it.id })
    }
}
