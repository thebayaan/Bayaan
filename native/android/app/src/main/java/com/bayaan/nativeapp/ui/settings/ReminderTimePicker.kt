package com.bayaan.nativeapp.ui.settings

import android.text.format.DateFormat
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.TimePickerColors
import androidx.compose.material3.TimePickerDefaults
import androidx.compose.material3.TimePickerLayoutType
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * A reminder time in the app's language with the phone's 12 or 24 hour clock, as `formatReminderTime`
 * writes it, before the language's digits are put in.
 */
internal fun formatReminderTime(minutes: Int, is24Hour: Boolean, language: LanguageCode): String {
    // `getIntlLocale`: English is `en-US`.
    val locale = if (language == LanguageCode.EN) Locale.US else Locale.forLanguageTag(language.bcp47)
    val pattern = DateFormat.getBestDateTimePattern(locale, if (is24Hour) "Hm" else "hm")
    return DateTimeFormatter.ofPattern(pattern, locale).format(LocalTime.of(minutes / 60, minutes % 60))
}

/** The time as a chip that opens Material 3's time picker (`NativeTimePicker.android.tsx`). */
@Composable
internal fun ReminderTimeChip(
    minutes: Int,
    accessibilityLabel: String,
    onPick: (Int) -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val is24Hour = DateFormat.is24HourFormat(LocalContext.current)
    val time = strings.localizeDigits(formatReminderTime(minutes, is24Hour, strings.language))
    var isOpen by rememberSaveable { mutableStateOf(false) }
    Text(
        text = time,
        style = Bayaan.type.style(14f, FontWeight.Medium),
        color = colors.text,
        modifier = modifier
            .clip(RoundedCornerShape(8.dp))
            .background(colors.text(0.08f))
            .clickable(role = Role.Button) { isOpen = true }
            .semantics {
                contentDescription = accessibilityLabel
                stateDescription = time
            }
            .padding(horizontal = 12.dp, vertical = 6.dp),
    )
    if (isOpen) {
        ReminderTimeDialog(
            minutes = minutes,
            is24Hour = is24Hour,
            onPick = { picked ->
                isOpen = false
                onPick(picked)
            },
            onDismiss = { isOpen = false },
        )
    }
}

@Composable
private fun ReminderTimeDialog(
    minutes: Int,
    is24Hour: Boolean,
    onPick: (Int) -> Unit,
    onDismiss: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val state = rememberTimePickerState(initialHour = minutes / 60, initialMinute = minutes % 60, is24Hour = is24Hour)
    // Not an AlertDialog: on a narrow phone its padding leaves the picker too little room.
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(
            shape = RoundedCornerShape(28.dp),
            color = colors.background,
            modifier = Modifier.width(IntrinsicSize.Min).testTag("reminders-time-dialog"),
        ) {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()).padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                TimePicker(state = state, colors = monochromePicker(), layoutType = TimePickerLayoutType.Vertical)
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                    TextButton(onClick = onDismiss) {
                        Text(
                            text = strings.get("common:actions.cancel"),
                            style = Bayaan.type.style(14f, FontWeight.SemiBold),
                            color = colors.text,
                        )
                    }
                    TextButton(
                        onClick = { onPick(state.hour * 60 + state.minute) },
                        modifier = Modifier.testTag("reminders-time-ok"),
                    ) {
                        Text(
                            text = strings.get("common:actions.ok"),
                            style = Bayaan.type.style(14f, FontWeight.SemiBold),
                            color = colors.text,
                        )
                    }
                }
            }
        }
    }
}

/** The React Native app tints its native controls with the text colour (`useNativeTheme`). */
@Composable
private fun monochromePicker(): TimePickerColors {
    val colors = Bayaan.colors
    return TimePickerDefaults.colors(
        clockDialColor = colors.text(0.08f),
        selectorColor = colors.text,
        clockDialSelectedContentColor = colors.background,
        clockDialUnselectedContentColor = colors.text,
        periodSelectorBorderColor = colors.text(0.2f),
        periodSelectorSelectedContainerColor = colors.text(0.16f),
        periodSelectorUnselectedContainerColor = Color.Transparent,
        periodSelectorSelectedContentColor = colors.text,
        periodSelectorUnselectedContentColor = colors.text(0.6f),
        timeSelectorSelectedContainerColor = colors.text(0.16f),
        timeSelectorUnselectedContainerColor = colors.text(0.06f),
        timeSelectorSelectedContentColor = colors.text,
        timeSelectorUnselectedContentColor = colors.text,
    )
}
