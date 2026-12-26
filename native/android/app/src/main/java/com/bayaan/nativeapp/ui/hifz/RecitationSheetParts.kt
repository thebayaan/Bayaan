package com.bayaan.nativeapp.ui.hifz

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.hifz.HifzVerseRef
import com.bayaan.nativeapp.hifz.RecitationErrorCode
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.study.digitalKhattTightTextStyle
import com.bayaan.nativeapp.ui.study.loadHafsWords
import com.bayaan.nativeapp.ui.study.rememberStudyArabicFontFamily
import com.bayaan.nativeapp.ui.study.studyArabicScript
import com.bayaan.nativeapp.ui.study.trimDigitalKhattVerticalPadding
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.CancellationException

internal fun surahName(strings: BayaanStrings, surah: Int): String =
    RustQuranMetadata.surahById(surah)?.let { if (strings.isRtl) it.nameArabic else it.name }
        ?: strings.formatNumber(surah)

/** "Ya-Sin · ayah 4", or the range from [first] to [last]. */
internal fun ayahRange(strings: BayaanStrings, first: HifzVerseRef, last: HifzVerseRef): String = when {
    first == last -> strings.format(
        "sheets:recitationSummary.rangeOneAyah",
        mapOf("surah" to surahName(strings, first.surah), "ayah" to strings.formatNumber(first.ayah)),
    )
    first.surah == last.surah -> strings.format(
        "sheets:recitationSummary.rangeOneSurah",
        mapOf(
            "surah" to surahName(strings, first.surah),
            "from" to strings.formatNumber(first.ayah),
            "to" to strings.formatNumber(last.ayah),
        ),
    )
    else -> strings.format(
        "sheets:recitationSummary.rangeSurahs",
        mapOf(
            "fromSurah" to surahName(strings, first.surah),
            "from" to strings.formatNumber(first.ayah),
            "toSurah" to surahName(strings, last.surah),
            "to" to strings.formatNumber(last.ayah),
        ),
    )
}

internal fun flagPlace(strings: BayaanStrings, surah: Int, ayah: Int): String = strings.format(
    "sheets:recitationSummary.flagRef",
    mapOf("surah" to surahName(strings, surah), "ayah" to strings.formatNumber(ayah)),
)

/** What a flag of [shownKind] (`FlagKind`) says. */
internal fun flagMessage(strings: BayaanStrings, shownKind: String): String =
    strings.get("sheets:recitationSummary.kinds.$shownKind")

internal fun recitationErrorText(strings: BayaanStrings, code: RecitationErrorCode?): String = strings.get(
    "sheets:whichAyah.errors." + when (code) {
        RecitationErrorCode.PERMISSION -> "permission"
        RecitationErrorCode.DOWNLOAD -> "download"
        RecitationErrorCode.MIC -> "mic"
        RecitationErrorCode.INTERRUPTED -> "interrupted"
        RecitationErrorCode.OTHER, null -> "other"
    },
)

/** A verse as the mushaf writes it, without tajweed colours. */
@Composable
internal fun HafsVerseText(
    verse: HifzVerseRef,
    repository: BayaanRepository,
    script: MushafScript,
    fontSizeSp: Float,
    color: Color,
    modifier: Modifier = Modifier,
) {
    val text by produceState("", repository, verse) {
        val key = VerseKey(verse.surah, verse.ayah)
        // The verse before must not stand under the new one's name.
        value = ""
        value = try {
            repository.loadHafsWords(listOf(key))[key].orEmpty().joinToString(" ") { it.text }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            ""
        }
    }
    if (text.isEmpty()) return
    val font = rememberStudyArabicFontFamily(studyArabicScript(script, RewayahId.HAFS))
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        Text(
            text = text,
            style = digitalKhattTightTextStyle(font, fontSizeSp, color).copy(lineHeight = (fontSizeSp * 1.9f).sp),
            textAlign = TextAlign.Center,
            modifier = modifier
                .fillMaxWidth()
                .trimDigitalKhattVerticalPadding(fontSizeSp),
        )
    }
}

@Composable
internal fun SheetTitle(title: String, subtitle: String? = null) {
    Column(
        modifier = Modifier.fillMaxWidth().padding(bottom = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(
            text = title,
            style = Bayaan.type.style(18f, FontWeight.Bold),
            color = Bayaan.colors.text,
            textAlign = TextAlign.Center,
        )
        if (!subtitle.isNullOrBlank()) {
            Text(
                text = subtitle,
                style = Bayaan.type.style(14f, FontWeight.Medium),
                color = Bayaan.colors.textSecondary,
                textAlign = TextAlign.Center,
            )
        }
    }
}

@Composable
internal fun SheetStatus(text: String, modifier: Modifier = Modifier) {
    Text(
        text = text,
        style = Bayaan.type.style(16f, FontWeight.SemiBold),
        color = Bayaan.colors.text,
        textAlign = TextAlign.Center,
        modifier = modifier.fillMaxWidth(),
    )
}

@Composable
internal fun SheetHint(text: String) {
    Text(
        text = text,
        style = Bayaan.type.style(13f, FontWeight.Normal, lineHeight = 18f),
        color = Bayaan.colors.textSecondary,
        textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth(),
    )
}

@Composable
internal fun SheetWaiting(text: String) {
    Column(
        modifier = Modifier.fillMaxWidth().padding(vertical = 12.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        CircularProgressIndicator(modifier = Modifier.size(20.dp), strokeWidth = 2.dp, color = Bayaan.colors.text)
        SheetStatus(text)
    }
}

/** One line of an intro: an icon and what the reader should know. */
@Composable
internal fun SheetPoint(icon: ImageVector, text: String) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.Top,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(imageVector = icon, contentDescription = null, tint = Bayaan.colors.text, modifier = Modifier.size(18.dp))
        Text(
            text = text,
            style = Bayaan.type.style(14f, FontWeight.Normal, lineHeight = 20f),
            color = Bayaan.colors.text,
            modifier = Modifier.weight(1f),
        )
    }
}

@Composable
internal fun SheetPrimaryButton(label: String, onClick: () -> Unit) {
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(12.dp),
        color = Bayaan.colors.text,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Text(
            text = label,
            style = Bayaan.type.style(15f, FontWeight.SemiBold),
            color = Bayaan.colors.background,
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 14.dp),
        )
    }
}

@Composable
internal fun SheetSecondaryButton(label: String, onClick: () -> Unit) {
    TextButton(onClick = onClick, modifier = Modifier.fillMaxWidth()) {
        Text(
            text = label,
            style = Bayaan.type.style(14f, FontWeight.Medium),
            color = Bayaan.colors.textSecondary,
            textAlign = TextAlign.Center,
        )
    }
}
