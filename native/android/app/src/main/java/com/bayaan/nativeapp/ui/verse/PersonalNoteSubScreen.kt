package com.bayaan.nativeapp.ui.verse

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.study.StudyPalette

// ── Single & Multi-Verse Note Editor (`NoteContent.tsx`) ──────────────────────

@Composable
internal fun PersonalNoteSubScreen(
    noteDraft: String,
    rangeLabel: String?,
    palette: StudyPalette,
    onDraftChange: (String) -> Unit,
    onSave: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val focusRequester = remember { FocusRequester() }
    LaunchedEffect(Unit) { focusRequester.requestFocus() }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (!rangeLabel.isNullOrBlank()) {
            Text(
                text = strings.format(
                    "sheets:note.title",
                    mapOf("ref" to rangeLabel),
                    fallback = "Note for $rangeLabel",
                ),
                fontSize = 12.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.textTertiary,
            )
        }

        OutlinedTextField(
            value = noteDraft,
            onValueChange = onDraftChange,
            placeholder = {
                Text(
                    text = strings.get("sheets:note.placeholder", "Write your note here..."),
                    color = palette.textSecondary.copy(alpha = 0.50f),
                )
            },
            minLines = 5,
            shape = RoundedCornerShape(12.dp),
            colors = OutlinedTextFieldDefaults.colors(
                focusedTextColor = palette.text,
                unfocusedTextColor = palette.text,
                focusedBorderColor = palette.accent,
                unfocusedBorderColor = palette.cardBorder,
                focusedContainerColor = palette.cardBackground,
                unfocusedContainerColor = palette.cardBackground,
            ),
            modifier = Modifier
                .fillMaxWidth()
                .focusRequester(focusRequester),
        )

        Button(
            onClick = onSave,
            enabled = noteDraft.isNotBlank(),
            shape = RoundedCornerShape(12.dp),
            colors = ButtonDefaults.buttonColors(
                containerColor = palette.accent,
                contentColor = palette.onAccent,
            ),
            modifier = Modifier.fillMaxWidth(),
        ) {
            Text(
                text = strings.get("sheets:note.save", "Save Note"),
                fontWeight = FontWeight.SemiBold,
            )
        }
    }
}
