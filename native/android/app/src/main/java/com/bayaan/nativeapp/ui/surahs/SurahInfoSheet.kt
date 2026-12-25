package com.bayaan.nativeapp.ui.surahs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.TabletSheetPresentation
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.windowDp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * "About <surah>" sheet (`SurahOptionsSheet.tsx`, `showSurahInfo`): name, meaning and the bundled
 * English introduction. When the text cannot be read only the name and meaning are shown.
 */
@Composable
fun SurahInfoSheet(surah: SurahMeta, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val displayName = surahDisplayName(surah, strings.isRtl)
    val meaning = surahMeaningOrNull(surah, strings.isRtl)

    // null while loading
    val blocks by produceState<List<SurahInfoBlock>?>(initialValue = null, surah.id) {
        value = null
        val html = loadSurahInfoHtml(context, surah.id)
        value = withContext(Dispatchers.Default) { html?.let(::parseSurahInfoHtml).orEmpty() }
    }

    val title = bayaanString("sheets:options.aboutSurah", mapOf("surah" to displayName))
    AdaptiveActionSheet(
        onDismiss = onDismiss,
        paneLabel = title,
        tabletPresentation = TabletSheetPresentation.CARD,
    ) {
        // `sheetContainerExpanded` and the two headers of `SurahOptionsSheet.tsx`.
        Text(
            text = title,
            style = type.style(18f, FontWeight.Bold),
            color = colors.text,
            textAlign = TextAlign.Center,
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 16.dp),
        )
        HorizontalDivider(thickness = 1.dp, color = colors.text(0.06f))
        LazyColumn(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f, fill = false)
                // The same height from the start: a sheet that grows while it opens stays half off the screen.
                .height(windowDp(LocalConfiguration.current.screenHeightDp * 0.75f))
                .testTag("surah_info_sheet"),
            contentPadding = PaddingValues(bottom = 24.dp),
        ) {
            item(key = "header") {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 16.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(
                        text = displayName,
                        style = type.style(24f, FontWeight.Bold),
                        color = colors.text,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.semantics { heading() },
                    )
                    if (meaning != null) {
                        Text(
                            text = meaning,
                            style = type.style(16f, FontWeight.Medium),
                            color = colors.textSecondary,
                            textAlign = TextAlign.Center,
                            modifier = Modifier.padding(bottom = 16.dp),
                        )
                    }
                }
            }
            val loaded = blocks
            if (loaded == null) {
                item(key = "loading") {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 24.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        CircularProgressIndicator(
                            modifier = Modifier
                                .size(24.dp)
                                .testTag("surah_info_loading"),
                            strokeWidth = 2.dp,
                            color = colors.text,
                        )
                    }
                }
            } else {
                items(loaded) { block ->
                    // The text is English in every app language.
                    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                        SurahInfoBlockView(block)
                    }
                }
            }
        }
    }
}

@Composable
private fun SurahInfoBlockView(block: SurahInfoBlock) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    when (block.kind) {
        SurahInfoBlockKind.H2, SurahInfoBlockKind.H3 -> Text(
            text = block.text,
            style = if (block.kind == SurahInfoBlockKind.H2) {
                type.style(20f, FontWeight.Bold, lineHeight = 28f)
            } else {
                type.style(17f, FontWeight.Bold, lineHeight = 25f)
            },
            color = colors.text,
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 8.dp, bottom = 8.dp)
                .semantics { heading() },
        )
        SurahInfoBlockKind.PARAGRAPH -> Text(
            text = block.text,
            style = type.style(16f, FontWeight.Normal, lineHeight = 24f),
            color = colors.text,
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = (block.indent * 20).dp, bottom = 16.dp),
        )
        SurahInfoBlockKind.LIST_ITEM -> Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = (block.indent * 20).dp, bottom = 8.dp)
                .semantics(mergeDescendants = true) {},
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            val body = type.style(16f, FontWeight.Normal, lineHeight = 24f)
            Text(
                text = block.ordinal?.let { "$it." } ?: "\u2022",
                style = body,
                color = colors.text,
                modifier = Modifier.widthIn(min = 20.dp),
            )
            Text(text = block.text, style = body, color = colors.text, modifier = Modifier.weight(1f))
        }
    }
}
