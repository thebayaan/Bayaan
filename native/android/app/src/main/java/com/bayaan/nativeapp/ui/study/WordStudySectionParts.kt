package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.collapse
import androidx.compose.ui.semantics.expand
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WordStudySource
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings

internal fun WordStudySource.via(strings: BayaanStrings): String =
    if (strings.isRtl) viaAr.ifBlank { viaEn } else viaEn.ifBlank { viaAr }

/** Wraps a value in Unicode isolates, so text of the other direction does not move what is around it. */
internal fun isolated(value: String): String = "\u2068$value\u2069"

/** Show more / Show less, saying to a screen reader whether the text is open. */
@Composable
internal fun ShowMoreButton(isOpen: Boolean, palette: StudyPalette, onToggle: () -> Unit) {
    val strings = LocalBayaanStrings.current
    Box(
        contentAlignment = Alignment.CenterStart,
        modifier = Modifier
            .heightIn(min = 44.dp)
            .clickable(role = Role.Button, onClick = onToggle)
            .expandable(isOpen, onToggle),
    ) {
        Text(
            text = if (isOpen) {
                strings.get("common:actions.showLess", "Show less")
            } else {
                strings.get("common:actions.showMore", "Show more")
            },
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = 0.sp,
            color = palette.accent,
        )
    }
}

/** Expanded or collapsed, which TalkBack says in its own language. */
internal fun Modifier.expandable(isOpen: Boolean, onToggle: () -> Unit): Modifier = semantics {
    if (isOpen) {
        collapse { onToggle(); true }
    } else {
        expand { onToggle(); true }
    }
}

/** Title of a word card's section, a heading, with a button to the verse's whole list. */
@Composable
internal fun WordSectionTitle(
    title: String,
    palette: StudyPalette,
    overline: Boolean = false,
    onOpenAll: (() -> Unit)? = null,
) {
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = if (overline) title.uppercase() else title,
            fontSize = if (overline) 12.sp else 14.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = if (overline && strings.allowsLetterSpacing) 0.8.sp else 0.sp,
            color = if (overline) palette.textSecondary.copy(alpha = 0.80f) else palette.accent,
            modifier = Modifier
                .weight(1f)
                .semantics { heading() },
        )
        if (onOpenAll != null) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(44.dp)
                    .clickable(role = Role.Button, onClick = onOpenAll),
            ) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.ArrowForward,
                    contentDescription = "$title: ${strings.get("common:actions.seeAll", "See All")}",
                    tint = palette.accent,
                    modifier = Modifier.size(16.dp),
                )
            }
        }
    }
}

@Composable
internal fun WordRangeBadge(from: Int, to: Int, palette: StudyPalette) {
    val strings = LocalBayaanStrings.current
    Surface(shape = RoundedCornerShape(6.dp), color = palette.pillBackground) {
        Text(
            text = wordRangeLabel(from, to, strings),
            fontSize = 11.sp,
            color = palette.textSecondary,
            modifier = Modifier.padding(horizontal = 7.dp, vertical = 3.dp),
        )
    }
}

/** The DigitalKhatt edition Hafs words are drawn in, from the reader's mushaf. */
@Composable
internal fun hafsStudyScript(): MushafScript = studyArabicScript(rememberStudyTextSettings().script, RewayahId.HAFS)

/** The mushaf's text of a word of [verseKey], by word-by-word position. */
@Composable
internal fun rememberVerseWordText(verseKey: VerseKey?): (Int) -> String? {
    val texts = rememberHafsWordTexts(remember(verseKey) { setOfNotNull(verseKey) })[verseKey].orEmpty()
    return { position -> texts[position] }
}
