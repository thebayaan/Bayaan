package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.skipLayoutWithoutRoom
import com.bayaan.nativeapp.ui.theme.Bayaan

/** Native Android Material 3 destructive confirmation dialog (`confirmDestructive.ts:51`). */
@Composable
fun CollectionDestructiveDialog(
    title: String,
    message: String,
    confirmLabel: String,
    cancelLabel: String,
    onDismiss: () -> Unit,
    onConfirm: () -> Unit,
) {
    val colors = Bayaan.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = colors.background,
        titleContentColor = colors.text,
        textContentColor = colors.textSecondary,
        title = {
            Text(
                text = title,
                style = Bayaan.type.style(17f, FontWeight.Bold),
                color = colors.text,
            )
        },
        text = {
            Text(
                text = message,
                style = Bayaan.type.style(14f, FontWeight.Normal, lineHeight = 20f),
                color = colors.textSecondary,
            )
        },
        confirmButton = {
            TextButton(onClick = {
                onDismiss()
                onConfirm()
            }) {
                Text(
                    text = confirmLabel,
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                    color = colors.error,
                )
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(
                    text = cancelLabel,
                    style = Bayaan.type.style(14f, FontWeight.Medium),
                    color = colors.textSecondary,
                )
            }
        },
    )
}

/**
 * `AddToCollectionSheet.tsx` parity sheet:
 * - Upload Recitation
 * - Create New Playlist
 * - Add Favorite Reciter
 */
@Composable
fun AddToCollectionSheet(
    onDismiss: () -> Unit,
    onUploadRecitation: () -> Unit,
    onCreatePlaylist: () -> Unit,
    onAddFavoriteReciter: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val actions = listOf(
        CollectionOptionAction(
            label = strings.get("sheets:addToCollection.uploadRecitation", "Upload Recitation"),
            icon = BayaanIcon.Microphone,
            onClick = onUploadRecitation,
        ),
        CollectionOptionAction(
            label = strings.get("sheets:addToCollection.createPlaylist", "Create New Playlist"),
            icon = BayaanIcon.Playlist,
            onClick = onCreatePlaylist,
        ),
        CollectionOptionAction(
            label = strings.get("sheets:addToCollection.addFavoriteReciter", "Add Favorite Reciter"),
            icon = BayaanIcon.Star,
            onClick = onAddFavoriteReciter,
        ),
    )
    CollectionAdaptiveSheet(
        onDismiss = onDismiss,
        title = strings.get("sheets:addToCollection.title", "Add to Collection"),
    ) {
        CollectionOptionsCard(actions = actions, onActionExecuted = onDismiss)
    }
}

/**
 * Source-compatible text input dialog retained for `ui/reciters/PlaylistPickerDialog.kt`
 * while styled with Bayaan's Manrope / IBM Plex Sans Arabic theme.
 */
@Composable
fun TextInputDialog(
    title: String,
    initial: String,
    confirmLabel: String,
    label: String,
    singleLine: Boolean = true,
    onDismiss: () -> Unit,
    onConfirm: (String) -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    var value by remember { mutableStateOf(initial) }
    AlertDialog(
        onDismissRequest = onDismiss,
        modifier = Modifier.skipLayoutWithoutRoom(),
        containerColor = colors.background,
        title = { Text(title, style = Bayaan.type.style(17f, FontWeight.Bold), color = colors.text) },
        text = {
            OutlinedTextField(
                value = value,
                onValueChange = { value = it },
                label = { Text(label) },
                singleLine = singleLine,
                modifier = Modifier.fillMaxWidth(),
            )
        },
        confirmButton = {
            TextButton(
                onClick = { onConfirm(value) },
                enabled = value.isNotBlank(),
            ) { Text(confirmLabel) }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(strings.get("common:actions.cancel", "Cancel"))
            }
        },
    )
}
