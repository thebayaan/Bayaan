package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiHifzWordMarkKind
import com.bayaan.core.ffi.FfiHifzWordMarkStatus
import com.bayaan.core.ffi.FfiReadingWord
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.hifz.MushafRecitationWordMark
import com.bayaan.nativeapp.ui.study.digitalKhattTightTextStyle
import com.bayaan.nativeapp.ui.study.loadHafsWords
import com.bayaan.nativeapp.ui.study.rememberStudyArabicFontFamily
import com.bayaan.nativeapp.ui.study.studyArabicScript
import com.bayaan.nativeapp.ui.study.trimDigitalKhattVerticalPadding
import com.bayaan.nativeapp.ui.theme.LocalBayaanColors
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlinx.coroutines.CancellationException

/**
 * A word marked while reciting, tapped on the page (`RecitationMistakeSheet.tsx`): what may have
 * happened, the word as it is written, and its ayah. The wording is always "may have"; a teacher is
 * the authority. What was heard is never shown, as it is not Quran text.
 *
 * @param onListen plays the ayah, which ends the recitation
 * @param onReadCorrectly takes the mark away
 */
@Composable
fun RecitationMistakeSheet(
    mark: MushafRecitationWordMark,
    repository: BayaanRepository,
    script: MushafScript,
    themeSpec: ReadingThemeSpec,
    onListen: (VerseKey) -> Unit,
    onReadCorrectly: (MushafRecitationWordMark) -> Unit,
    onDismiss: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val verseKey = VerseKey(mark.surah, mark.ayah)
    val position = recitedWordPosition(mark.surah, mark.ayah, mark.wordIndex0Based, mark.totalWords)
    val isAdded = mark.kind == FfiHifzWordMarkKind.ADDED
    val messageKey = when {
        mark.status == FfiHifzWordMarkStatus.CORRECTED -> "corrected"
        mark.kind == FfiHifzWordMarkKind.MISSED -> "missed"
        mark.kind == FfiHifzWordMarkKind.WRONG -> "wrong"
        else -> "added"
    }
    val message = strings.get("sheets:recitationSummary.markKinds.$messageKey")
    val surah = RustQuranMetadata.surahById(mark.surah)
    val reference = strings.format(
        // An added mark's word was read correctly: the extra word came before it.
        key = if (isAdded) "sheets:recitationSummary.addedRef" else "sheets:recitationSummary.wordRef",
        params = mapOf(
            "surah" to (surah?.let { if (strings.isRtl) it.nameArabic else it.name } ?: strings.formatNumber(mark.surah)),
            "ayah" to strings.formatNumber(mark.ayah),
            "word" to strings.formatNumber(position),
        ),
    )
    val words by produceState(emptyList<FfiReadingWord>(), repository, verseKey) {
        value = try {
            repository.loadHafsWords(listOf(verseKey))[verseKey].orEmpty()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            emptyList()
        }
    }
    val arabicFont = rememberStudyArabicFontFamily(studyArabicScript(script, RewayahId.HAFS))

    CompositionLocalProvider(LocalBayaanColors provides themeSpec.toBayaanColors()) {
        AdaptiveActionSheet(onDismiss = onDismiss, paneLabel = message) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f, fill = false)
                    .verticalScroll(rememberScrollState())
                    .testTag("recitation_mistake_sheet"),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(
                    text = message,
                    fontSize = 17.sp,
                    fontWeight = FontWeight.Bold,
                    color = themeSpec.text,
                    textAlign = TextAlign.Center,
                )
                Text(
                    text = reference,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                    color = themeSpec.textSecondary,
                    textAlign = TextAlign.Center,
                )
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    val word = words.firstOrNull { !it.isAyahEnd && it.dkPosition.toInt() == position }
                    if (!isAdded && word != null) {
                        Text(
                            text = word.text,
                            style = digitalKhattTightTextStyle(arabicFont, 34f, themeSpec.text),
                            textAlign = TextAlign.Center,
                            modifier = Modifier
                                .trimDigitalKhattVerticalPadding(34f)
                                .testTag("recitation_mistake_word"),
                        )
                    }
                    if (words.isNotEmpty()) {
                        Text(
                            text = words.joinToString(" ") { it.text },
                            style = digitalKhattTightTextStyle(arabicFont, 19f, themeSpec.textSecondary),
                            textAlign = TextAlign.Center,
                            modifier = Modifier.trimDigitalKhattVerticalPadding(19f),
                        )
                    }
                }
                Surface(
                    onClick = {
                        onDismiss()
                        onListen(verseKey)
                    },
                    shape = RoundedCornerShape(12.dp),
                    color = themeSpec.text,
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text(
                        text = strings.get("sheets:recitationMistake.listen"),
                        fontSize = 15.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = themeSpec.pageBg,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.padding(vertical = 14.dp),
                    )
                }
                SheetNote(strings.get("sheets:recitationMistake.listenNote"), themeSpec)
                if (mark.status == FfiHifzWordMarkStatus.MISTAKE) {
                    SheetTextButton(strings.get("sheets:recitationSummary.readCorrectly"), themeSpec) {
                        onReadCorrectly(mark)
                        onDismiss()
                    }
                }
                SheetTextButton(strings.get("sheets:recitationMistake.continue"), themeSpec, onDismiss)
                SheetNote(strings.get("sheets:recitationSummary.footnote"), themeSpec)
            }
        }
    }
}

@Composable
private fun SheetTextButton(label: String, themeSpec: ReadingThemeSpec, onClick: () -> Unit) {
    TextButton(onClick = onClick, modifier = Modifier.fillMaxWidth()) {
        Text(text = label, fontSize = 14.sp, fontWeight = FontWeight.Medium, color = themeSpec.textSecondary)
    }
}

@Composable
private fun SheetNote(text: String, themeSpec: ReadingThemeSpec) {
    Text(
        text = text,
        fontSize = 12.sp,
        lineHeight = 18.sp,
        color = themeSpec.textSecondary,
        textAlign = TextAlign.Center,
    )
}
