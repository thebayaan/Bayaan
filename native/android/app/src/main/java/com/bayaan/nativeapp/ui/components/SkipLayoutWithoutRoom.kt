package com.bayaan.nativeapp.ui.components

import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.layout

/**
 * Leaves the content as it was while there is no room for it at all, which happens for a moment when a
 * dialog opens while the device turns. Compose crashes otherwise: a list or text field without any size
 * cannot scroll what has the focus into view ("Expected BringIntoViewRequester to not be used before
 * parents are placed", cured in Compose 1.14). Belongs at the end of the first modifier of each window.
 */
fun Modifier.skipLayoutWithoutRoom(): Modifier = layout { measurable, constraints ->
    if (constraints.maxWidth == 0 && constraints.maxHeight == 0) {
        layout(0, 0) {}
    } else {
        val content = measurable.measure(constraints)
        layout(content.width, content.height) { content.place(0, 0) }
    }
}
