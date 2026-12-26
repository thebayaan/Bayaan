package com.bayaan.nativeapp.ui.uploads

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.ui.components.fieldPlaceholder
import com.bayaan.nativeapp.ui.components.textFieldLabel
import com.bayaan.nativeapp.ui.theme.Bayaan

@Composable
internal fun OrganizeSectionLabel(
    text: String,
    allowsLetterSpacing: Boolean,
) {
    Text(
        text = if (allowsLetterSpacing) text.uppercase() else text,
        style = Bayaan.type.style(
            13f,
            FontWeight.SemiBold,
            letterSpacing = if (allowsLetterSpacing) 0.5.sp else 0.sp,
        ),
        color = Bayaan.colors.textSecondary,
    )
}

@Composable
internal fun OrganizeSubLabel(text: String) {
    Text(
        text = text,
        style = Bayaan.type.style(12f, FontWeight.Medium),
        color = Bayaan.colors.textSecondary,
    )
}

@Composable
internal fun OrganizePillChip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(20.dp)
    val bg = if (selected) colors.text(0.12f) else colors.text(0.06f)
    val borderColor = if (selected) colors.text(0.20f) else Color.Transparent
    val fg = if (selected) colors.text else colors.textSecondary
    Box(
        modifier = modifier
            .heightIn(min = 34.dp)
            .clip(shape)
            .background(bg, shape)
            .then(
                if (selected) Modifier.border(1.dp, borderColor, shape) else Modifier,
            )
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = type.style(14f, if (selected) FontWeight.SemiBold else FontWeight.Medium),
            color = fg,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
internal fun OrganizeFlatInput(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(10.dp)
    Box(
        modifier = modifier
            .clip(shape)
            .background(colors.text(0.06f), shape)
            .padding(horizontal = 12.dp, vertical = 11.dp),
        contentAlignment = Alignment.CenterStart,
    ) {
        if (value.isEmpty()) {
            Text(
                text = placeholder,
                style = type.style(14f, FontWeight.Normal),
                color = colors.textSecondary.copy(alpha = 0.65f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.fieldPlaceholder(),
            )
        }
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            singleLine = true,
            textStyle = type.style(14f, FontWeight.Normal).copy(color = colors.text),
            cursorBrush = SolidColor(colors.text),
            modifier = Modifier.fillMaxWidth().textFieldLabel(placeholder, value),
        )
    }
}

@Composable
internal fun OrganizeVerseBoxInput(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    isError: Boolean,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(10.dp)
    Box(
        modifier = Modifier
            .width(64.dp)
            .clip(shape)
            .background(colors.text(0.06f), shape)
            .then(
                if (isError) Modifier.border(1.dp, colors.error, shape) else Modifier,
            )
            .padding(horizontal = 8.dp, vertical = 10.dp),
        contentAlignment = Alignment.Center,
    ) {
        if (value.isEmpty()) {
            Text(
                text = placeholder,
                style = type.style(13.5f, FontWeight.Normal),
                color = colors.textSecondary.copy(alpha = 0.65f),
                textAlign = TextAlign.Center,
                maxLines = 1,
                modifier = Modifier.fieldPlaceholder(),
            )
        }
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            textStyle = type.style(14f, FontWeight.Medium).copy(
                color = colors.text,
                textAlign = TextAlign.Center,
            ),
            cursorBrush = SolidColor(colors.text),
            modifier = Modifier.fillMaxWidth().textFieldLabel(placeholder, value),
        )
    }
}
