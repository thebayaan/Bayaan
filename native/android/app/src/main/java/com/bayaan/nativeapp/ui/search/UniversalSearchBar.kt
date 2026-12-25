package com.bayaan.nativeapp.ui.search

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.fieldPlaceholder
import com.bayaan.nativeapp.ui.components.textFieldLabel
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * Exact `origin/develop` Android non-glass Search Bar (`app/(tabs)/(b.search)/index.tsx:161-266`):
 * `42dp` height, `12dp` corner radius, `text @ 0.06` fill, `18dp` Search icon (`0.40`),
 * `15sp` regular input, `16dp` clear `×`, and `14sp` medium Cancel button when active.
 */
@Composable
internal fun AndroidUniversalSearchBar(
    query: String,
    isSearchActive: Boolean,
    onQueryChange: (String) -> Unit,
    onFocus: () -> Unit,
    onClear: () -> Unit,
    onCancel: () -> Unit,
    onSubmit: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val placeholder = strings.get(
        "home:search.placeholder",
        fallback = "Search surahs, reciters or ayahs",
    )

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(
            modifier = Modifier
                .weight(1f)
                .height(42.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(colors.text(0.06f))
                .padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Icon(
                imageVector = A5FeatherIcons.Search,
                contentDescription = null,
                modifier = Modifier.size(18.dp),
                tint = colors.text(0.40f),
            )
            Box(
                modifier = Modifier.weight(1f),
                contentAlignment = Alignment.CenterStart,
            ) {
                if (query.isEmpty()) {
                    Text(
                        text = placeholder,
                        style = Bayaan.type.style(15f, FontWeight.Normal),
                        color = colors.text(0.35f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.fieldPlaceholder(),
                    )
                }
                // A query that comes from outside, such as a root or a recent search, puts the cursor behind it.
                var field by remember { mutableStateOf(TextFieldValue(query, TextRange(query.length))) }
                val shown = if (field.text == query) field else TextFieldValue(query, TextRange(query.length))
                BasicTextField(
                    value = shown,
                    onValueChange = { changed ->
                        field = changed
                        if (changed.text != query) onQueryChange(changed.text)
                    },
                    singleLine = true,
                    textStyle = Bayaan.type.style(15f, FontWeight.Normal).copy(color = colors.text),
                    cursorBrush = SolidColor(colors.text),
                    // Autocorrect rewrites transliterated surah and reciter names.
                    keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search),
                    keyboardActions = KeyboardActions(onSearch = { onSubmit() }),
                    modifier = Modifier
                        .fillMaxWidth()
                        .onFocusChanged { state ->
                            if (state.isFocused) onFocus()
                        }
                        .textFieldLabel(placeholder, query)
                        .testTag("search_input_field"),
                )
            }
            if (query.isNotEmpty()) {
                Box(
                    modifier = Modifier
                        .size(28.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .clickable(role = Role.Button, onClick = onClear)
                        .testTag("search_clear_query_button"),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = A5FeatherIcons.Close,
                        contentDescription = strings.get("common:actions.clear", fallback = "Clear"),
                        modifier = Modifier.size(16.dp),
                        tint = colors.text(0.40f),
                    )
                }
            }
        }

        if (isSearchActive) {
            Text(
                text = strings.get("common:actions.cancel", fallback = "Cancel"),
                style = Bayaan.type.style(14f, FontWeight.Medium),
                color = colors.text,
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .clickable(role = Role.Button, onClick = onCancel)
                    .padding(vertical = 6.dp)
                    .testTag("search_cancel_button"),
            )
        }
    }
}
