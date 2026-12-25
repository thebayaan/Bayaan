package com.bayaan.nativeapp.ui.components

import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics

/**
 * Names a text field that shows a placeholder, as `placeholder` does in React Native. TalkBack reads a
 * description in place of the text, so what was typed is part of it. Compose hands the name on only while the
 * field has no children: the placeholder belongs beside the field, not in its `decorationBox`.
 */
internal fun Modifier.textFieldLabel(label: String, value: String): Modifier =
    semantics { contentDescription = if (value.isEmpty()) label else "$value, $label" }

/** For the placeholder drawn over a field that has a [textFieldLabel], so it is not read twice. */
internal fun Modifier.fieldPlaceholder(): Modifier = semantics { hideFromAccessibility() }
