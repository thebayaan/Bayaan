package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.theme.verticalDp
import com.bayaan.nativeapp.ui.theme.windowDp

/**
 * Exact `develop-ref` `VerseItem.tsx` translation block:
 * - Default `18.sp` body scaled by `translationFontScale`
 * - Clickable inline footnote numbers (`<sup>`) toggling inline footnote card (no `"Footnotes (N)"` button)
 * - Italic `11.sp` `text@60%` edition attribution (`"Saheeh International"`)
 */
@Composable
internal fun ReadingListTranslationBlock(
    translation: VerseTranslation,
    themeSpec: ReadingThemeSpec,
    translationFontScale: Float,
    onTap: () -> Unit,
    onLongPress: (() -> Unit)?,
) {
    val strings = LocalBayaanStrings.current
    val latestOnTap by rememberUpdatedState(onTap)
    val latestOnLongPress by rememberUpdatedState(onLongPress)
    val haptics = LocalHapticFeedback.current
    var activeFootnoteKey by remember(translation.editionId, translation.verseKey) {
        mutableStateOf<String?>(null)
    }
    val dir = if (translation.direction == TextDirection.RTL) LayoutDirection.Rtl else LayoutDirection.Ltr
    val bodySizeSp = (18f * translationFontScale).coerceIn(10f, 46f)
    val annotatedBody = remember(translation.rawText, translation.text, translation.footnotes, bodySizeSp) {
        translationWithFootnotes(translation.rawText, translation.text, translation.footnotes, bodySizeSp)
    }
    var textLayout by remember { mutableStateOf<TextLayoutResult?>(null) }

    CompositionLocalProvider(LocalLayoutDirection provides dir) {
        Column(
            modifier = Modifier.fillMaxWidth(),
        ) {
            Text(
                text = annotatedBody,
                fontSize = bodySizeSp.sp,
                lineHeight = (bodySizeSp * 1.4f).sp,
                color = themeSpec.text,
                onTextLayout = { textLayout = it },
                modifier = Modifier
                    .fillMaxWidth()
                    .footnoteActions(annotatedBody) { key ->
                        activeFootnoteKey = if (activeFootnoteKey == key) null else key
                    }
                    .pointerInput(annotatedBody) {
                        detectTapGestures(
                            onLongPress = {
                                latestOnLongPress?.let { open ->
                                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                    open()
                                }
                            },
                            onTap = { position ->
                                val key = textLayout?.let { footnoteKeyAt(it, annotatedBody, position) }
                                if (key != null) {
                                    activeFootnoteKey = if (activeFootnoteKey == key) null else key
                                } else {
                                    latestOnTap()
                                }
                            },
                        )
                    },
            )

            if (translation.editionName.isNotBlank()) {
                Text(
                    text = translation.editionName,
                    fontSize = 11.sp,
                    fontStyle = FontStyle.Italic,
                    color = themeSpec.text.copy(alpha = 0.60f),
                    modifier = Modifier.padding(top = verticalDp(2f), bottom = verticalDp(4f)),
                )
            }

            val expandedKey = activeFootnoteKey
            if (expandedKey != null) {
                val expandedBody = translation.footnotes[expandedKey]?.takeIf { it.isNotBlank() }
                    ?: strings.get(
                        "player:verse.footnoteContentUnavailable",
                        fallback = "Footnote content not available",
                    )
                FootnoteCard(body = expandedBody, themeSpec = themeSpec, onClose = { activeFootnoteKey = null })
            }
        }
    }
}

@Composable
private fun FootnoteCard(body: String, themeSpec: ReadingThemeSpec, onClose: () -> Unit) {
    val strings = LocalBayaanStrings.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = verticalDp(8f))
            .clip(RoundedCornerShape(8.dp))
            .background(themeSpec.text.copy(alpha = 0.10f))
            .padding(12.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(bottom = verticalDp(8f)),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = strings.get("player:verse.footnote", fallback = "Footnote"),
                fontSize = 16.sp,
                fontWeight = FontWeight.Bold,
                color = themeSpec.text,
                modifier = Modifier.weight(1f),
            )
            IconButton(onClick = onClose, modifier = Modifier.size(28.dp)) {
                Icon(
                    imageVector = BayaanMushafIcons.Close,
                    contentDescription = strings.get("common:actions.close", fallback = "Close"),
                    tint = themeSpec.text,
                    modifier = Modifier.size(windowDp(20f)),
                )
            }
        }
        Text(
            text = body,
            fontSize = 14.sp,
            lineHeight = 20.sp,
            color = themeSpec.text,
            modifier = Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        )
    }
}
