package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.fieldPlaceholder
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.components.textFieldLabel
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

    val canSave = name.isNotBlank()
    val field = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { field.requestFocus() } }

    CollectionAdaptiveSheet(onDismiss = onDismiss) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            HeaderAction(strings.get("common:actions.cancel", "Cancel"), TextAlign.Start, isMain = false, onClick = onDismiss)
            Text(
                text = title,
                style = Bayaan.type.style(18f, FontWeight.Bold),
                color = colors.text,
                textAlign = TextAlign.Center,
                modifier = Modifier.weight(1f),
            )
            HeaderAction(
                text = strings.get("common:actions.save", "Save"),
                align = TextAlign.End,
                isMain = true,
                enabled = canSave,
                onClick = { onSave(name.trim(), selectedColorHex) },
            )
        }
        HorizontalDivider(color = colors.text(0.06f), modifier = Modifier.padding(top = 8.dp))

        Column(
            modifier = Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState()),
        ) {
            PlaylistPreview(
                name = name.trim().ifBlank { strings.get("sheets:createPlaylist.previewName", "Your Playlist") },
                color = selectedColor,
            )

            val label = strings.get("sheets:createPlaylist.nameLabel", "Playlist Name")
            // The field itself carries the name for TalkBack.
            Row(
                modifier = Modifier.clearAndSetSemantics {},
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Icon(
                    imageVector = Icons.Outlined.Edit,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(16.dp),
                )
                Text(text = label, style = Bayaan.type.style(13.5f, FontWeight.SemiBold), color = colors.text)
            }
            Spacer(Modifier.height(8.dp))
            val shape = RoundedCornerShape(12.dp)
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(colors.text(0.04f), shape)
                    .border(1.dp, colors.text(0.06f), shape)
                    .padding(horizontal = 16.dp, vertical = 12.dp),
                contentAlignment = Alignment.CenterStart,
            ) {
                if (name.isEmpty()) {
                    Text(
                        text = strings.get("sheets:createPlaylist.namePlaceholder", "e.g., Morning Recitations"),
                        style = Bayaan.type.style(14f, FontWeight.Medium),
                        color = colors.textSecondary.copy(alpha = 0.5f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.fieldPlaceholder(),
                    )
                }
                BasicTextField(
                    value = nameField,
                    onValueChange = { nameField = limitPlaylistName(nameField, it) },
                    singleLine = true,
                    textStyle = Bayaan.type.style(14f, FontWeight.Medium).copy(color = colors.text),
                    cursorBrush = SolidColor(colors.text),
                    modifier = Modifier
                        .fillMaxWidth()
                        .focusRequester(field)
                        .textFieldLabel(label, name),
                )
            }
            Text(
                text = strings.format(
                    "home:input.characterCount",
                    mapOf(
                        "current" to strings.formatNumber(name.length),
                        "max" to strings.formatNumber(PLAYLIST_NAME_MAX_LENGTH),
                    ),
                ),
                style = Bayaan.type.style(12f, FontWeight.Medium),
                color = colors.textSecondary,
                modifier = Modifier.padding(start = 4.dp, end = 4.dp, top = 6.dp),
            )

            // React Native picks the colour itself; here it can be chosen.
            Spacer(Modifier.height(16.dp))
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
            Spacer(Modifier.height(16.dp))
        }
    }
}

@Composable
private fun HeaderAction(
    text: String,
    align: TextAlign,
    isMain: Boolean,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    Text(
        text = text,
        style = Bayaan.type.style(15f, if (isMain) FontWeight.SemiBold else FontWeight.Medium),
        color = if (isMain) colors.text else colors.textSecondary,
        textAlign = align,
        modifier = Modifier
            .widthIn(min = 60.dp)
            .alpha(if (enabled) 1f else 0.4f)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(vertical = 8.dp),
    )
}

/** The hero card: the playlist's icon in two circles over its name. */
@Composable
private fun PlaylistPreview(name: String, color: Color) {
    Column(
        modifier = Modifier
            .padding(top = 16.dp, bottom = 20.dp)
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .background(Brush.linearGradient(listOf(color.copy(alpha = 0.20f), color.copy(alpha = 0.05f))))
            .padding(20.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(
            modifier = Modifier
                .size(64.dp)
                .background(color.copy(alpha = 0.20f), CircleShape)
                .padding(4.dp)
                .background(color.copy(alpha = 0.15f), CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            BayaanIconImage(
                icon = BayaanIcon.Playlist,
                contentDescription = null,
                tint = color,
                modifier = Modifier.size(30.dp),
            )
        }
        Spacer(Modifier.height(12.dp))
        Text(
            text = name,
            style = Bayaan.type.style(17f, FontWeight.Bold),
            color = Bayaan.colors.text,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
    }
}
