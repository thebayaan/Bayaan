package com.bayaan.nativeapp.ui.verse

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.fieldPlaceholder
import com.bayaan.nativeapp.ui.components.icons.buildIcon
import com.bayaan.nativeapp.ui.components.icons.svgPath
import com.bayaan.nativeapp.ui.components.textFieldLabel
import com.bayaan.nativeapp.ui.study.StudyPalette
import com.bayaan.nativeapp.ui.theme.verticalDp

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
    Column {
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
                modifier = Modifier.padding(bottom = 12.dp),
            )
        }

        NoteField(
            value = noteDraft,
            placeholder = strings.get("sheets:note.placeholder", "Write your note here..."),
            palette = palette,
            onValueChange = onDraftChange,
        )

        NoteSaveButton(
            label = strings.get("sheets:note.save", "Save Note"),
            enabled = noteDraft.isNotBlank(),
            palette = palette,
            onClick = onSave,
        )
    }
}

@Composable
private fun NoteField(
    value: String,
    placeholder: String,
    palette: StudyPalette,
    onValueChange: (String) -> Unit,
) {
    val focusRequester = remember { FocusRequester() }
    LaunchedEffect(Unit) { focusRequester.requestFocus() }
    val shape = RoundedCornerShape(12.dp)
    val textStyle = LocalTextStyle.current.copy(fontSize = 15.sp, color = palette.text)
    Box {
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            textStyle = textStyle,
            cursorBrush = SolidColor(palette.text),
            modifier = Modifier
                .focusRequester(focusRequester)
                .fillMaxWidth()
                .heightIn(min = verticalDp(120f))
                .clip(shape)
                .background(palette.cardBackground)
                .border(1.dp, palette.cardBorder, shape)
                .padding(14.dp)
                .textFieldLabel(placeholder, value),
        )
        if (value.isEmpty()) {
            Text(
                text = placeholder,
                style = textStyle,
                color = palette.textSecondary.copy(alpha = 0.5f),
                modifier = Modifier
                    .padding(14.dp)
                    .fieldPlaceholder(),
            )
        }
    }
}

@Composable
private fun NoteSaveButton(
    label: String,
    enabled: Boolean,
    palette: StudyPalette,
    onClick: () -> Unit,
) {
    val shape = RoundedCornerShape(12.dp)
    Row(
        modifier = Modifier
            .padding(top = 16.dp)
            .fillMaxWidth()
            .alpha(if (enabled) 1f else 0.35f)
            .clip(shape)
            .background(palette.pillBackground)
            .border(BorderStroke(1.dp, palette.text.copy(alpha = 0.10f)), shape)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = verticalDp(13f))
            .heightIn(min = 22.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            imageVector = FeatherSaveIcon,
            contentDescription = null,
            tint = palette.text,
            modifier = Modifier.size(16.dp),
        )
        Text(text = label, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
    }
}

private val FeatherSaveIcon: ImageVector by lazy {
    buildIcon("FeatherSave") {
        for (path in listOf(
            "M19 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11l5 5v11a2 2 0 0 1-2 2z",
            "M17 21v-8H7v8",
            "M7 3v5h8",
        )) {
            svgPath(path, stroke = true, strokeWidth = 2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }
}
