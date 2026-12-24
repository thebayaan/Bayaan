package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.delay

private const val HOLD_DELAY_MS = 400L
private const val REPEAT_DELAY_MS = 70L
private const val MAX_AYAH_DIGITS = 3

/** The verse number typed into a range field, within 1..[max]; null while it holds no digit. */
internal fun parseAyahInput(raw: String, max: Int): Int? =
    raw.mapNotNull { it.digitToIntOrNull() }
        .take(MAX_AYAH_DIGITS)
        .takeIf { it.isNotEmpty() }
        ?.fold(0) { value, digit -> value * 10 + digit }
        ?.coerceIn(1, max)

/** Surahs whose number or name matches [query]; all of them for a blank one. */
internal fun filterNoteSurahs(surahs: List<FfiSurahMeta>, query: String): List<FfiSurahMeta> {
    val text = query.trim()
    if (text.isEmpty()) return surahs
    val number = text.map { it.digitToIntOrNull()?.toString() ?: it.toString() }.joinToString("")
    return surahs.filter {
        it.id.toString() == number || it.name.contains(text, ignoreCase = true) || it.nameArabic.contains(text)
    }
}

/** The surah of a new note: a field that opens a searchable list of all of them. */
@Composable
internal fun NoteSurahPicker(
    surahs: List<FfiSurahMeta>,
    selectedSurah: Int,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val focusManager = LocalFocusManager.current
    var expanded by rememberSaveable { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    val shape = RoundedCornerShape(10.dp)
    val label = strings.get("common:terms.surah", "Surah")

    fun name(surah: FfiSurahMeta): String =
        if (strings.isRtl) surah.nameArabic.ifBlank { surah.name } else surah.name

    Column(
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.text(0.04f), shape)
            .border(1.dp, colors.text(0.08f), shape),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .testTag("note_surah_picker")
                .clickable(role = Role.DropdownList) {
                    focusManager.clearFocus()
                    expanded = !expanded
                    query = ""
                }
                .padding(horizontal = 12.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = label,
                    style = Bayaan.type.style(11f, FontWeight.Medium),
                    color = colors.textSecondary,
                )
                val selected = surahs.firstOrNull { it.id.toInt() == selectedSurah }
                Text(
                    text = listOfNotNull(strings.formatNumber(selectedSurah), selected?.let(::name))
                        .joinToString(". "),
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            BayaanIconImage(
                icon = BayaanIcon.ChevronDown,
                contentDescription = null,
                tint = colors.textSecondary,
                modifier = Modifier.size(16.dp),
            )
        }

        if (expanded) {
            OutlinedTextField(
                value = query,
                onValueChange = { query = it },
                singleLine = true,
                placeholder = { Text(strings.get("sheets:organize.searchSurahs", "Search surahs...")) },
                shape = shape,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 8.dp),
            )
            val matches = remember(surahs, query) { filterNoteSurahs(surahs, query) }
            val listState = rememberLazyListState(
                initialFirstVisibleItemIndex = (selectedSurah - 1).coerceAtLeast(0),
            )
            LaunchedEffect(query) { if (query.isNotBlank()) listState.scrollToItem(0) }
            LazyColumn(
                state = listState,
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 220.dp),
            ) {
                items(matches, key = { it.id.toInt() }) { surah ->
                    val number = surah.id.toInt()
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(if (number == selectedSurah) colors.text(0.08f) else colors.text(0f))
                            .clickable(role = Role.Button) {
                                focusManager.clearFocus()
                                expanded = false
                                query = ""
                                if (number != selectedSurah) onSelect(number)
                            }
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                    ) {
                        Text(
                            text = strings.formatNumber(number),
                            style = Bayaan.type.style(12.5f, FontWeight.SemiBold),
                            color = colors.textSecondary,
                            modifier = Modifier.width(36.dp),
                        )
                        Text(
                            text = name(surah),
                            style = Bayaan.type.style(14f, FontWeight.SemiBold),
                            color = colors.text,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
        }
    }
}

/**
 * One end of the verse range: the number can be typed, and − / + step it, repeating while held.
 * [shown] is the value in the range, which may differ from what is being typed.
 */
@Composable
internal fun NoteRangeStepper(
    label: String,
    shown: Int,
    max: Int,
    canDecrement: Boolean,
    canIncrement: Boolean,
    onDecrement: () -> Unit,
    onIncrement: () -> Unit,
    onType: (Int) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val focusManager = LocalFocusManager.current
    val shape = RoundedCornerShape(10.dp)
    /** What has been typed; null shows the value itself. */
    var typed by remember { mutableStateOf<String?>(null) }
    fun step(change: () -> Unit) {
        focusManager.clearFocus()
        typed = null
        change()
    }
    val valueStyle = Bayaan.type.style(14f, FontWeight.SemiBold).copy(textAlign = TextAlign.Center)
    val description = "$label ${strings.formatNumber(shown)}"
    Column(
        modifier = modifier
            .clip(shape)
            .background(colors.text(0.04f), shape)
            .border(1.dp, colors.text(0.08f), shape)
            .padding(vertical = 6.dp, horizontal = 6.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(
            text = label,
            style = Bayaan.type.style(11f, FontWeight.Medium),
            color = colors.textSecondary,
            maxLines = 1,
        )
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            RepeatingStepButton("−", canDecrement) { step(onDecrement) }
            BasicTextField(
                value = typed ?: strings.formatNumber(shown),
                onValueChange = { raw ->
                    val digits = raw.filter { it.isDigit() }.take(MAX_AYAH_DIGITS)
                    typed = digits
                    parseAyahInput(digits, max)?.let(onType)
                },
                singleLine = true,
                textStyle = valueStyle.copy(color = colors.text),
                cursorBrush = SolidColor(colors.text),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { focusManager.clearFocus() }),
                modifier = Modifier
                    .width(48.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .background(colors.text(0.05f))
                    .padding(vertical = 8.dp)
                    // A field being edited starts empty, so typing replaces the number.
                    .onFocusChanged { typed = if (it.isFocused) "" else null }
                    .semantics { contentDescription = description },
                decorationBox = { field ->
                    Box(contentAlignment = Alignment.Center, modifier = Modifier.fillMaxWidth()) {
                        if (typed?.isEmpty() == true) {
                            Text(text = strings.formatNumber(shown), style = valueStyle, color = colors.textTertiary)
                        }
                        field()
                    }
                },
            )
            RepeatingStepButton("+", canIncrement) { step(onIncrement) }
        }
    }
}

@Composable
private fun RepeatingStepButton(symbol: String, enabled: Boolean, onStep: () -> Unit) {
    val colors = Bayaan.colors
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    var repeated by remember { mutableStateOf(false) }
    val step by rememberUpdatedState(onStep)

    LaunchedEffect(pressed, enabled) {
        if (!pressed || !enabled) {
            // The click of a release has run by now. A cancelled hold, or one that reached the end,
            // has none, and must not swallow the next tap.
            repeated = false
            return@LaunchedEffect
        }
        delay(HOLD_DELAY_MS)
        while (true) {
            repeated = true
            step()
            delay(REPEAT_DELAY_MS)
        }
    }

    Box(
        modifier = Modifier
            .size(32.dp)
            .clip(CircleShape)
            .clickable(
                interactionSource = interaction,
                indication = LocalIndication.current,
                enabled = enabled,
                role = Role.Button,
            ) {
                // Lifting the finger after a hold is not one more step.
                if (repeated) repeated = false else step()
            },
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = symbol,
            style = Bayaan.type.style(16f, FontWeight.Bold),
            color = if (enabled) colors.text else colors.textTertiary,
        )
    }
}
