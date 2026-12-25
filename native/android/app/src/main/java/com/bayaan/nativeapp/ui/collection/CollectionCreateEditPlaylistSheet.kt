package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan

private const val PLAYLIST_NAME_MAX_LENGTH = 50

/** Spoken names of [CANONICAL_PLAYLIST_COLORS], in their order: i18n key to English. */
private val PLAYLIST_COLOR_NAMES: List<Pair<String, String>> = listOf(
    "indigo" to "Indigo",
    "purple" to "Purple",
    "pink" to "Pink",
    "red" to "Red",
    "orange" to "Orange",
    "yellow" to "Yellow",
    "green" to "Green",
    "cyan" to "Cyan",
    "blue" to "Blue",
    "lime" to "Lime",
    "amber" to "Amber",
    "emerald" to "Emerald",
)

/**
 * What the name field holds after [current] was edited into [edited]. Like `maxLength`, only what
 * was inserted, which ends at the cursor, is cut: the text after the cursor stays.
 */
internal fun limitPlaylistName(current: TextFieldValue, edited: TextFieldValue): TextFieldValue {
    val text = edited.text
    if (text.length <= PLAYLIST_NAME_MAX_LENGTH || text == current.text) return edited
    // A name that is already too long can be shortened, but takes nothing more.
    if (current.text.length > PLAYLIST_NAME_MAX_LENGTH) {
        return if (text.length < current.text.length) edited else current
    }
    val cursor = edited.selection.end
    val tail = text.substring(cursor)
    if (tail.length > PLAYLIST_NAME_MAX_LENGTH) return current
    var keep = (PLAYLIST_NAME_MAX_LENGTH - tail.length).coerceAtMost(cursor)
    // Never half of an emoji.
    if (keep > 0 && text[keep - 1].isHighSurrogate()) keep--
    return TextFieldValue(text.take(keep) + tail, TextRange(keep))
}

/**
 * Exact `CreatePlaylistSheet.tsx` parity: gradient preview box, 50-char validated name field,
 * and all 12 canonical color chips (`CANONICAL_PLAYLIST_COLORS`).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun CreateEditPlaylistSheet(
    editingPlaylist: ResolvedPlaylist?,
    initialColorHex: String,
    onDismiss: () -> Unit,
    onSave: (name: String, colorHex: String) -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    var nameField by rememberSaveable(editingPlaylist?.id, stateSaver = TextFieldValue.Saver) {
        val saved = editingPlaylist?.name.orEmpty()
        mutableStateOf(TextFieldValue(saved, TextRange(saved.length)))
    }
    val name = nameField.text
    var selectedColorHex by rememberSaveable(editingPlaylist?.id) { mutableStateOf(initialColorHex) }
    val selectedColor = parseHexColor(selectedColorHex, CollectionCategoryId.PLAYLISTS.tintColor)

    val title = if (editingPlaylist != null) {
        strings.get("sheets:createPlaylist.editTitle", "Edit Playlist")
    } else {
        strings.get("sheets:createPlaylist.title", "New Playlist")
    }

    CollectionAdaptiveSheet(
        onDismiss = onDismiss,
        title = title,
    ) {
        // Live gradient preview card
        Column(
            modifier = Modifier.fillMaxWidth(),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Box(
                modifier = Modifier
                    .size(80.dp)
                    .clip(RoundedCornerShape(18.dp))
                    .background(
                        Brush.linearGradient(
                            colors = listOf(
                                selectedColor.copy(alpha = 0.28f),
                                selectedColor.copy(alpha = 0.12f),
                            ),
                        ),
                    )
                    .border(1.dp, selectedColor.copy(alpha = 0.25f), RoundedCornerShape(18.dp)),
                contentAlignment = Alignment.Center,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Playlist,
                    contentDescription = null,
                    tint = selectedColor,
                    modifier = Modifier.size(34.dp),
                )
            }
            Spacer(Modifier.height(10.dp))
            Text(
                text = name.trim().ifBlank {
                    strings.get("sheets:createPlaylist.previewName", "Your Playlist")
                },
                style = Bayaan.type.style(15f, FontWeight.SemiBold),
                color = if (name.isBlank()) colors.textSecondary else colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Center,
            )
        }

        Spacer(Modifier.height(16.dp))

        OutlinedTextField(
            value = nameField,
            onValueChange = { nameField = limitPlaylistName(nameField, it) },
            singleLine = true,
            label = {
                Text(strings.get("sheets:createPlaylist.nameLabel", "Playlist Name"))
            },
            placeholder = {
                Text(strings.get("sheets:createPlaylist.namePlaceholder", "e.g., Morning Recitations"))
            },
            supportingText = {
                Text(
                    text = "${strings.formatNumber(name.length)}/${strings.formatNumber(PLAYLIST_NAME_MAX_LENGTH)}",
                    style = Bayaan.type.style(11f, FontWeight.Normal),
                    color = colors.textTertiary,
                )
            },
            shape = RoundedCornerShape(12.dp),
            colors = OutlinedTextFieldDefaults.colors(
                focusedBorderColor = selectedColor,
                unfocusedBorderColor = colors.text(0.14f),
                cursorColor = selectedColor,
                focusedLabelColor = colors.textSecondary,
                unfocusedLabelColor = colors.textSecondary,
            ),
            modifier = Modifier.fillMaxWidth(),
        )

        Spacer(Modifier.height(12.dp))

        FlowRow(
            modifier = Modifier
                .fillMaxWidth()
                .selectableGroup(),
            horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally),
            verticalArrangement = Arrangement.spacedBy(10.dp),
            maxItemsInEachRow = 6,
        ) {
            CANONICAL_PLAYLIST_COLORS.forEachIndexed { index, hex ->
                val isSelected = selectedColorHex.equals(hex, ignoreCase = true)
                val chipColor = parseHexColor(hex)
                val (colorKey, colorFallback) = PLAYLIST_COLOR_NAMES[index]
                val colorName = strings.get("native:playlistColors.$colorKey", colorFallback)
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .clip(CircleShape)
                        .background(chipColor, CircleShape)
                        .border(
                            width = if (isSelected) 2.5.dp else 0.dp,
                            color = if (isSelected) colors.text else Color.Transparent,
                            shape = CircleShape,
                        )
                        .selectable(selected = isSelected, role = Role.RadioButton) { selectedColorHex = hex }
                        .semantics { contentDescription = colorName },
                    contentAlignment = Alignment.Center,
                ) {
                    if (isSelected) {
                        BayaanIconImage(
                            icon = BayaanIcon.Check,
                            contentDescription = null,
                            tint = Color.White,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                }
            }
        }

        Spacer(Modifier.height(20.dp))

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.End),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            TextButton(onClick = onDismiss) {
                Text(
                    text = strings.get("common:actions.cancel", "Cancel"),
                    style = Bayaan.type.style(14f, FontWeight.Medium),
                    color = colors.textSecondary,
                )
            }
            Button(
                enabled = name.trim().isNotEmpty(),
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = selectedColor,
                    contentColor = Color.White,
                    disabledContainerColor = colors.text(0.16f),
                    disabledContentColor = colors.textSecondary,
                ),
                onClick = { onSave(name.trim(), selectedColorHex) },
            ) {
                Text(
                    text = if (editingPlaylist != null) {
                        strings.get("common:actions.save", "Save")
                    } else {
                        strings.get("common:actions.create", "Create")
                    },
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                )
            }
        }
    }
}
