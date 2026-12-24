package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings

internal fun moreOrLessLabel(expanded: Boolean, remaining: Int, strings: BayaanStrings): String =
    if (expanded) {
        strings.get("common:actions.showLess", "Show less")
    } else {
        strings.plural(
            "sheets:similar.more",
            count = remaining.toLong(),
            params = mapOf("count" to strings.formatNumber(remaining)),
            fallback = "+$remaining more",
        )
    }

/** [text] with the divine names [findNames] finds (code point ranges) in [color]; unchanged when off. */
internal fun withAllahNames(
    text: AnnotatedString,
    color: Color?,
    findNames: (String) -> List<IntRange>,
): AnnotatedString {
    if (color == null || text.isEmpty()) return text
    val names = findNames(text.text)
    if (names.isEmpty()) return text
    val length = text.text.codePointCount(0, text.length)
    return buildAnnotatedString {
        append(text)
        for (name in names) {
            val start = name.first.coerceIn(0, length)
            val end = (name.last + 1).coerceIn(start, length)
            addStyle(
                SpanStyle(color = color),
                text.text.offsetByCodePoints(0, start),
                text.text.offsetByCodePoints(0, end),
            )
        }
    }
}

/** Says that a rewayah's text could not be read; another rewayah's text is never shown instead. */
@Composable
internal fun RewayahTextFailedNotice(
    rewayahShortLabel: String,
    palette: StudyPalette,
    onRetry: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    StudyCard(palette = palette) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(14.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = strings.format(
                    "sheets:verseActions.loadFailed",
                    mapOf("rewayah" to rewayahShortLabel),
                    fallback = "Couldn't load the $rewayahShortLabel text.",
                ),
                fontSize = 13.sp,
                color = palette.textSecondary,
            )
            Text(
                text = strings.get("common:actions.tryAgain", "Try again"),
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.text,
                modifier = Modifier
                    .clickable(role = Role.Button, onClick = onRetry)
                    .padding(horizontal = 12.dp, vertical = 8.dp),
            )
        }
    }
}
