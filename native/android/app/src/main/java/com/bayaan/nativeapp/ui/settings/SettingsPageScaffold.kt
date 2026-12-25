package com.bayaan.nativeapp.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * Unified Settings subpage container matching `develop-ref` Android & Tablet Split-View:
 * - Solid `Bayaan.colors.background` (zero iOS blur/glass).
 * - RTL-mirrored back button hidden automatically in Tablet Split-View sibling panes
 *   ([hideBackButton] = `true`), while retained on phone and nested `reading-theme`.
 * - Caps detail body width to `640.dp` on wide/tablet layouts (`settingsAboutMetadata().pageMaxWidth`).
 */
@Composable
fun SettingsSubPage(
    title: String,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    hideBackButton: Boolean = false,
    scrollable: Boolean = true,
    trailingAction: (@Composable () -> Unit)? = null,
    /** Stands in the title bar instead of [title]. */
    titleContent: (@Composable () -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomClearance = LocalFloatingChromeBottomPadding.current

    Column(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .statusBarsPadding(),
    ) {
        // Header bar
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(54.dp)
                .padding(horizontal = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (!hideBackButton) {
                IconButton(
                    onClick = onBack,
                    modifier = Modifier
                        .size(44.dp)
                        .testTag("settings_subpage_back_button"),
                ) {
                    Icon(
                        imageVector = SettingsVectors.ArrowBack,
                        contentDescription = strings.get("common:actions.back"),
                        tint = colors.text,
                        modifier = Modifier.size(22.dp),
                    )
                }
            } else {
                Spacer(Modifier.width(12.dp))
            }

            if (titleContent != null) {
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .padding(start = 14.dp, end = 8.dp),
                    contentAlignment = Alignment.CenterStart,
                ) { titleContent() }
            } else {
                Text(
                    text = title,
                    style = Bayaan.type.style(
                        size = if (hideBackButton) 20f else 18.4f,
                        weight = FontWeight.SemiBold,
                    ),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier
                        .weight(1f)
                        .padding(start = if (hideBackButton) 4.dp else 14.dp, end = 4.dp)
                        .testTag("settings_subpage_title"),
                )
            }

            if (trailingAction != null) {
                trailingAction()
            }
        }

        Box(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth(),
            contentAlignment = Alignment.TopCenter,
        ) {
            val columnMod = Modifier
                .widthIn(max = SettingsTokens.DetailMaxWidth)
                .fillMaxWidth()
                .fillMaxHeight()
                .testTag("settings_subpage_content")
                .let { base ->
                    if (scrollable) {
                        base
                            .verticalScroll(rememberScrollState())
                            .padding(bottom = bottomClearance + 32.dp)
                    } else {
                        base
                    }
                }
            Column(modifier = columnMod, content = content)
        }
    }
}
