package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.fieldPlaceholder
import com.bayaan.nativeapp.ui.components.textFieldLabel
import com.bayaan.nativeapp.ui.reciters.ReciterPortrait
import com.bayaan.nativeapp.ui.theme.LocalBayaanColors
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import java.text.Normalizer
import java.util.Locale
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private val COMBINING_MARKS = Regex("\\p{M}+")
private val APOSTROPHES = Regex("['\u2018\u2019\u02BB\u02BC\u02BE\u02BF`]")
private val NOT_LETTER_OR_DIGIT = Regex("[^\\p{L}\\p{N}]+")

/** Folds case, vowel marks, punctuation and the Arabic letter variants people type for each other. */
internal fun reciterSearchKey(text: String): String =
    Normalizer.normalize(text, Normalizer.Form.NFD)
        .replace(COMBINING_MARKS, "")
        .lowercase(Locale.ROOT)
        .replace("\u0640", "")
        .replace('\u0671', '\u0627')
        .replace('\u0649', '\u064A')
        .replace('\u0629', '\u0647')
        .replace(APOSTROPHES, "")
        .replace(NOT_LETTER_OR_DIGIT, " ")
        .trim()

/**
 * Recordings whose reciter or rewayah holds every word of [query]. Reciters in [similarReciters]
 * (recording ids in rank order, from the catalogue's typo-tolerant search) follow them.
 */
internal fun searchReciterOptions(
    options: List<MushafReciterOption>,
    query: String,
    rewayahLabel: (MushafReciterOption) -> String?,
    similarReciters: List<String> = emptyList(),
): List<MushafReciterOption> {
    val words = reciterSearchKey(query).split(' ').filter { it.isNotEmpty() }
    if (words.isEmpty()) return if (query.isBlank()) options else emptyList()
    val matches = options.filter { option ->
        val text = reciterSearchKey(
            listOfNotNull(
                option.reciterName,
                option.reciterNameArabic,
                option.rewayahName,
                option.rewayahId?.displayName,
                rewayahLabel(option),
            ).joinToString(" "),
        )
        words.all { it in text }
    }
    val byId = options.associateBy { it.rewayatId }
    return (matches + similarReciters.mapNotNull(byId::get)).distinctBy { it.rewayatId }
}

/** The reciter's name in the app's language. */
internal fun reciterDisplayName(strings: BayaanStrings, option: MushafReciterOption): String =
    option.reciterNameArabic?.takeIf { strings.isRtl && it.isNotBlank() } ?: option.reciterName

@Composable
private fun rememberCatalogue(repository: BayaanRepository?): List<Reciter> {
    val reciters by produceState(emptyList<Reciter>(), repository) {
        value = try {
            repository?.getReciters().orEmpty()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            emptyList()
        }
    }
    return reciters
}

/** Reciter picker of the playback options (`ReciterPickerSheet.tsx`): photos and search by name or rewayah. */
@Composable
internal fun MushafReciterPicker(
    options: List<MushafReciterOption>,
    selectedRewayatId: String?,
    repository: BayaanRepository?,
    themeSpec: ReadingThemeSpec,
    onSelect: (String) -> Unit,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val context = LocalContext.current
    var query by rememberSaveable { mutableStateOf("") }
    val catalogue = rememberCatalogue(repository)
    val imageUrls = remember(catalogue) {
        catalogue.flatMap { reciter -> reciter.rewayat.map { it.id to reciter.imageUrl } }.toMap()
    }
    val similar by produceState(emptyList<String>(), query, catalogue) {
        val engine = (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine
        val text = query.trim()
        value = if (engine == null || text.isEmpty()) {
            emptyList()
        } else {
            withContext(Dispatchers.IO) {
                val byId = catalogue.associateBy { it.id }
                runCatching { engine.rankReciters(text, 60u, null) }.getOrDefault(emptyList())
                    .flatMap { hit -> byId[hit.reciterId]?.rewayat.orEmpty().map { it.id } }
            }
        }
    }
    val shown = remember(options, query, similar, strings) {
        searchReciterOptions(
            options = options,
            query = query,
            rewayahLabel = { option -> option.rewayahId?.let { shortRewayahLabel(strings, it) } },
            similarReciters = similar,
        )
    }

    Column(modifier = modifier.fillMaxWidth().testTag("mushaf_reciter_picker")) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(
                onClick = onBack,
                modifier = Modifier.size(44.dp).testTag("mushaf_reciter_picker_back"),
            ) {
                Icon(
                    imageVector = if (strings.isRtl) BayaanMushafIcons.ChevronRight else BayaanMushafIcons.ChevronLeft,
                    contentDescription = strings.get("common:actions.back", fallback = "Back"),
                    tint = themeSpec.text,
                    modifier = Modifier.size(20.dp),
                )
            }
            Column(
                modifier = Modifier.weight(1f),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(
                    text = strings.get("sheets:selectReciter.title", fallback = "Select Reciter"),
                    fontSize = 18.sp,
                    fontWeight = FontWeight.Bold,
                    color = themeSpec.text,
                    textAlign = TextAlign.Center,
                )
                Text(
                    text = strings.get(
                        "sheets:mushafPlayer.reciterPickerSubtitle",
                        fallback = "Reciters with verse-by-verse audio",
                    ),
                    fontSize = 12.sp,
                    color = themeSpec.textSecondary,
                    textAlign = TextAlign.Center,
                )
            }
            Spacer(modifier = Modifier.width(44.dp))
        }

        val placeholder = strings.get("sheets:reciterPicker.searchPlaceholder", fallback = "Search reciters...")
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 10.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(themeSpec.text.copy(alpha = 0.04f))
                .border(1.dp, themeSpec.text.copy(alpha = 0.06f), RoundedCornerShape(12.dp))
                .padding(horizontal = 12.dp, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Icon(
                imageVector = BayaanMushafIcons.Search,
                contentDescription = null,
                tint = themeSpec.textSecondary,
                modifier = Modifier.size(18.dp),
            )
            Box(modifier = Modifier.weight(1f)) {
                if (query.isEmpty()) {
                    Text(
                        text = placeholder,
                        fontSize = 14.sp,
                        color = themeSpec.textSecondary,
                        modifier = Modifier.fieldPlaceholder(),
                    )
                }
                BasicTextField(
                    value = query,
                    onValueChange = { query = it },
                    singleLine = true,
                    textStyle = LocalTextStyle.current.copy(fontSize = 14.sp, color = themeSpec.text),
                    cursorBrush = SolidColor(themeSpec.text),
                    modifier = Modifier
                        .fillMaxWidth()
                        .textFieldLabel(placeholder, query)
                        .testTag("mushaf_reciter_search"),
                )
            }
            if (query.isNotEmpty()) {
                IconButton(onClick = { query = "" }, modifier = Modifier.size(24.dp)) {
                    Icon(
                        imageVector = BayaanMushafIcons.Close,
                        contentDescription = strings.get("common:actions.clear", fallback = "Clear"),
                        tint = themeSpec.textSecondary,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }
        }

        if (shown.isEmpty()) {
            Text(
                text = strings.get("sheets:reciterPicker.empty", fallback = "No reciters found"),
                fontSize = 15.sp,
                fontWeight = FontWeight.Medium,
                color = themeSpec.textSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth().padding(40.dp),
            )
        } else {
            val colors = remember(themeSpec) { themeSpec.toBayaanColors() }
            CompositionLocalProvider(LocalBayaanColors provides colors) {
                LazyColumn(
                    modifier = Modifier.weight(1f, fill = false).testTag("mushaf_reciter_list"),
                    contentPadding = PaddingValues(bottom = 24.dp),
                ) {
                    items(shown, key = { it.rewayatId }) { option ->
                        ReciterRow(
                            option = option,
                            imageUrl = imageUrls[option.rewayatId],
                            isSelected = option.rewayatId == selectedRewayatId,
                            themeSpec = themeSpec,
                            onClick = { onSelect(option.rewayatId) },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun ReciterRow(
    option: MushafReciterOption,
    imageUrl: String?,
    isSelected: Boolean,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val name = reciterDisplayName(strings, option)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .selectable(selected = isSelected, role = Role.RadioButton, onClick = onClick)
            .testTag("mushaf_reciter_${option.rewayatId}")
            .padding(horizontal = 4.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        ReciterPortrait(
            imageUrl = imageUrl,
            displayName = "",
            reciterName = option.reciterName,
            shape = CircleShape,
            iconSize = 20.dp,
            modifier = Modifier.size(46.dp),
        )
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = name,
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                color = themeSpec.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = recordingLabel(strings, option),
                fontSize = 12.sp,
                color = themeSpec.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (isSelected) {
            Icon(
                imageVector = BayaanMushafIcons.Check,
                contentDescription = null,
                tint = themeSpec.text,
                modifier = Modifier.size(18.dp),
            )
        }
    }
}
