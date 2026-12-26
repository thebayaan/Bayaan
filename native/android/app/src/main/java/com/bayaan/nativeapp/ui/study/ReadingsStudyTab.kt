package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings

// ═════════════════════════════════════════════════════════════════════════════
// 3. QIRA'AT / 8 REWAYAT READINGS (`mushafVerseReadings`)
// ═════════════════════════════════════════════════════════════════════════════

@Composable
fun ReadingsStudyTab(
    verseKey: VerseKey,
    readings: List<WordReadingSlot>,
    currentRewayah: RewayahId,
    palette: StudyPalette,
    fontScale: Float,
    isLoading: Boolean = false,
    rewayahShortLabel: (RewayahId) -> String = { it.displayName },
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val script = rememberStudyTextSettings().script
    val currentWords = rememberRewayahWords(verseKey, currentRewayah)
    val state = rememberVerseReadings(verseKey, readings)
    val slots = (state as? VerseReadingsState.Ready)?.slots.orEmpty()
    val shown = remember(slots) { slots.map { readingOf(it, slots) } }

    if (state == VerseReadingsState.Loading || (isLoading && shown.isEmpty())) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (shown.isEmpty()) {
        EmptyStudyState(
            title = strings.get("sheets:wordReadings.title", "Readings"),
            message = if (state is VerseReadingsState.Failed) {
                strings.get("sheets:wordReadings.loadFailed", "Couldn't load the readings.")
            } else {
                strings.get("sheets:wordReadings.alike", "Read the same way in all 8 rewayat")
            },
            palette = palette,
            modifier = modifier,
        )
        return
    }

    val differingCount = shown.count { it.differs }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(
            text = if (differingCount > 0) {
                "${strings.get("sheets:wordReadings.differs", "Read differently across the rewayat")} (${strings.formatNumber(differingCount)})"
            } else {
                strings.get("sheets:wordReadings.alike", "Read the same way in all 8 rewayat")
            },
            fontSize = 12.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.textSecondary,
            modifier = Modifier.semantics { heading() },
        )

        shown.forEach { reading ->
            val position = reading.slot?.position ?: return@forEach
            StudyCard(palette = palette) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        text = wordReference(verseKey, position, currentRewayah, strings),
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.textTertiary,
                    )
                    WordReadingBody(
                        reading = reading,
                        currentRewayah = currentRewayah,
                        currentOwnText = ownWordText(currentWords, reading.slotPositions),
                        script = script,
                        palette = palette,
                        fontScale = fontScale,
                    )
                }
            }
        }

        ReadingsFooter(palette)
    }
}

/** "2:255 · word 3", or "Hafs 2:255 · word 3" beside another rewayah: word positions are of the Hafs verse. */
internal fun wordReference(
    verseKey: VerseKey,
    position: Int,
    rewayah: RewayahId,
    strings: BayaanStrings,
): String {
    val verse = hafsVerseRef(strings.localizeDigits(verseKey.asKeyString()), rewayah, strings)
    val number = strings.formatNumber(position)
    return strings.format(
        "sheets:wordView.wordRef",
        mapOf("verse" to verse, "n" to number),
        fallback = "$verse · word $number",
    )
}
