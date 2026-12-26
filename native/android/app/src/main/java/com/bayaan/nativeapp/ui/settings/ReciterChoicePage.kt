package com.bayaan.nativeapp.ui.settings

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.theme.Bayaan

private data class ReciterMethodOption(
    val id: String,
    val titleKey: String,
    val descriptionKey: String,
    val icon: ImageVector,
)

private val RECITER_METHODS: List<ReciterMethodOption>
    get() = listOf(
        ReciterMethodOption(
            id = BayaanSettingsState.RECITER_SELECTION_BROWSE_ALL,
            titleKey = "settings:reciterChoice.browseAll",
            descriptionKey = "settings:reciterChoice.browseAllDescription",
            icon = BayaanMushafIcons.Search,
        ),
        ReciterMethodOption(
            id = BayaanSettingsState.RECITER_SELECTION_USE_DEFAULT,
            titleKey = "settings:reciterChoice.useDefault",
            descriptionKey = "settings:reciterChoice.useDefaultDescription",
            icon = SettingsVectors.User,
        ),
        ReciterMethodOption(
            id = BayaanSettingsState.RECITER_SELECTION_RANDOM,
            titleKey = "settings:reciterChoice.random",
            descriptionKey = "settings:reciterChoice.randomDescription",
            icon = SettingsVectors.Shuffle,
        ),
    )

/**
 * Production Reciter Choice screen matching `develop-ref/app/(tabs)/(d.settings)/reciter-choice.tsx`.
 * Persists `settings.askEveryTime` and `settings.defaultReciterSelection` strictly in Rust `UserDb`.
 */
@Composable
fun ReciterChoicePage(
    bridge: RustSettingsBridge,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    hideBackButton: Boolean = false,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val settings by bridge.state.collectAsState()

    SettingsSubPage(
        title = strings.get("settings:layout.reciterChoice"),
        onBack = onBack,
        hideBackButton = hideBackButton,
        modifier = modifier.testTag("settings_reciter_choice_page"),
    ) {
        Text(
            text = strings.get("settings:reciterChoice.subtitle"),
            style = Bayaan.type.style(11.5f, FontWeight.Normal, lineHeight = 18f),
            color = colors.textTertiary,
            modifier = Modifier.padding(start = 16.dp, end = 16.dp, bottom = 6.dp),
        )

        SettingsSection(title = strings.get("settings:reciterChoice.preferenceHeader")) {
            SettingsToggleRow(
                title = strings.get("settings:reciterChoice.askEveryTime"),
                subtitle = strings.get("settings:reciterChoice.askEveryTimeDescription"),
                checked = settings.askEveryTime,
                onCheckedChange = { enabled ->
                    bridge.update { it.copy(askEveryTime = enabled) }
                },
                modifier = Modifier.testTag("reciter_choice_ask_every_time"),
            )
        }

        if (!settings.askEveryTime) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("reciter_choice_methods_section"),
            ) {
                SettingsSectionHeader(
                    title = strings.get("settings:reciterChoice.methodHeader"),
                    useTertiaryColor = true,
                )
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp)
                        .selectableGroup(),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    RECITER_METHODS.forEach { option ->
                        val selected = settings.defaultReciterSelection == option.id
                        Surface(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(SettingsTokens.CardRadiusPhone))
                                .selectable(selected = selected, role = Role.RadioButton) {
                                    bridge.update { it.copy(defaultReciterSelection = option.id) }
                                }
                                .testTag("reciter_choice_${option.id}"),
                            shape = RoundedCornerShape(SettingsTokens.CardRadiusPhone),
                            color = if (selected) colors.text(0.08f) else SettingsTokens.cardFill(),
                            border = if (selected) {
                                BorderStroke(1.5.dp, colors.text(0.32f))
                            } else {
                                SettingsTokens.cardBorder()
                            },
                            tonalElevation = 0.dp,
                            shadowElevation = 0.dp,
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 14.dp, vertical = 14.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(40.dp)
                                        .clip(CircleShape)
                                        .background(colors.text(if (selected) 0.12f else 0.07f)),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Icon(
                                        imageVector = option.icon,
                                        contentDescription = null,
                                        tint = if (selected) colors.text else colors.text(0.68f),
                                        modifier = Modifier.size(20.dp),
                                    )
                                }
                                Spacer(Modifier.width(12.dp))
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = strings.get(option.titleKey),
                                        style = Bayaan.type.style(15f, FontWeight.SemiBold),
                                        color = colors.text,
                                    )
                                    Spacer(Modifier.height(2.dp))
                                    Text(
                                        text = strings.get(option.descriptionKey),
                                        style = Bayaan.type.style(12.5f, FontWeight.Normal, lineHeight = 17f),
                                        color = colors.text(0.60f),
                                    )
                                }
                                if (selected) {
                                    Spacer(Modifier.width(8.dp))
                                    Icon(
                                        imageVector = SettingsVectors.CheckCircle,
                                        contentDescription = null,
                                        tint = colors.readablePrimaryIcon,
                                        modifier = Modifier
                                            .size(22.dp)
                                            .testTag("reciter_choice_selected"),
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
