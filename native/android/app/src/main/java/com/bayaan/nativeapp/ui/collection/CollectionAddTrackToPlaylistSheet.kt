package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.core.streamForSurah
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan

/** The surahs some recitation of [reciter] has: any other could be saved but never played. */
internal fun surahsRecordedBy(surahs: List<FfiSurahMeta>, reciter: FfiCatalogReciter?): List<FfiSurahMeta> =
    if (reciter == null) surahs else surahs.filter { reciter.streamForSurah(it.id.toInt()) != null }

@Composable
internal fun AddTrackToPlaylistSheet(
    surahs: List<FfiSurahMeta>,
    reciters: List<FfiCatalogReciter>,
    onRankReciters: (suspend (query: String, candidates: List<FfiCatalogReciter>) -> List<FfiCatalogReciter>)?,
    onRankSurahs: (suspend (query: String, candidates: List<FfiSurahMeta>) -> List<FfiSurahMeta>)?,
    onDismiss: () -> Unit,
    onSelect: (surahNumber: Int, reciterId: String, rewayatId: String?) -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val isArabic = strings.isRtl
    var selectedReciter by remember(reciters) { mutableStateOf(reciters.firstOrNull()) }
    var reciterQuery by remember { mutableStateOf("") }
    var filteredReciters by remember(reciters) { mutableStateOf(reciters) }
    var searchQuery by remember { mutableStateOf("") }

    LaunchedEffect(reciterQuery, reciters) {
        filteredReciters = if (reciterQuery.isBlank()) {
            reciters
        } else if (onRankReciters != null) {
            onRankReciters(reciterQuery, reciters)
        } else {
            val q = reciterQuery.trim().lowercase()
            reciters.filter { r ->
                r.name.lowercase().contains(q) || (r.nameArabic?.contains(q) == true)
            }
        }
    }

    val recordedSurahs = remember(surahs, selectedReciter) { surahsRecordedBy(surahs, selectedReciter) }
    var filteredSurahs by remember(recordedSurahs) { mutableStateOf(recordedSurahs) }
    val surahListState = rememberLazyListState()
    LaunchedEffect(searchQuery, recordedSurahs) {
        filteredSurahs = when {
            searchQuery.isBlank() -> recordedSurahs
            onRankSurahs != null -> onRankSurahs(searchQuery, recordedSurahs)
            else -> filterNoteSurahs(recordedSurahs, searchQuery)
        }
        // Ranked results start at the best match, not at the surah that was on top before.
        if (searchQuery.isNotBlank()) surahListState.requestScrollToItem(0)
    }

    CollectionAdaptiveSheet(
        onDismiss = onDismiss,
        title = "${strings.get("common:actions.add", "Add")} ${strings.get("common:terms.surah", "Surah")}",
        subtitle = selectedReciter?.let { r ->
            if (isArabic) r.nameArabic?.ifBlank { r.name } ?: r.name else r.name
        },
    ) {
        if (reciters.isNotEmpty()) {
            OutlinedTextField(
                value = reciterQuery,
                onValueChange = { reciterQuery = it },
                singleLine = true,
                placeholder = {
                    Text(strings.get("sheets:reciterPicker.searchPlaceholder", "Search reciters..."))
                },
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(8.dp))
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 132.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                items(filteredReciters, key = { it.id }) { reciter ->
                    val isPicked = selectedReciter?.id == reciter.id
                    val displayName = if (isArabic) {
                        reciter.nameArabic?.ifBlank { reciter.name } ?: reciter.name
                    } else {
                        reciter.name
                    }
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(10.dp))
                            .background(if (isPicked) colors.text(0.08f) else Color.Transparent)
                            .clickable(role = Role.Button) { selectedReciter = reciter }
                            .padding(horizontal = 10.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        CollectionReciterImage(
                            imageUrl = reciter.imageUrl,
                            contentDescription = displayName,
                            size = 32.dp,
                            cornerRadius = 16.dp,
                            iconSize = 14.dp,
                            reciterLookupName = reciter.name,
                        )
                        Text(
                            text = displayName,
                            style = Bayaan.type.style(13f, FontWeight.SemiBold),
                            color = colors.text,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                        if (isPicked) {
                            BayaanIconImage(
                                icon = BayaanIcon.Check,
                                contentDescription = null,
                                tint = colors.text,
                                modifier = Modifier.size(16.dp),
                            )
                        }
                    }
                }
            }
            Spacer(Modifier.height(10.dp))
        }

        OutlinedTextField(
            value = searchQuery,
            onValueChange = { searchQuery = it },
            singleLine = true,
            placeholder = {
                Text(strings.get("sheets:organize.searchSurahs", "Search surahs..."))
            },
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier.fillMaxWidth(),
        )

        Spacer(Modifier.height(10.dp))

        if (filteredSurahs.isEmpty() && searchQuery.isNotBlank()) {
            Text(
                text = strings.get("common:status.noResults", "No results found"),
                style = Bayaan.type.style(13.5f, FontWeight.Normal),
                color = colors.textSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 28.dp),
            )
        }

        LazyColumn(
            state = surahListState,
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(max = 260.dp),
        ) {
            items(filteredSurahs, key = { it.id.toInt() }) { surah ->
                val surahNum = surah.id.toInt()
                val title = if (isArabic) surah.nameArabic.ifBlank { surah.name } else surah.name
                val reciter = selectedReciter
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .clickable(enabled = reciter != null, role = Role.Button) {
                            if (reciter != null) {
                                onSelect(surahNum, reciter.id, reciter.streamForSurah(surahNum)?.id)
                            }
                        }
                        .padding(horizontal = 10.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Text(
                        text = strings.formatNumber(surahNum),
                        style = Bayaan.type.style(12.5f, FontWeight.SemiBold),
                        color = colors.textSecondary,
                        modifier = Modifier.width(28.dp),
                    )
                    Text(
                        text = title,
                        style = Bayaan.type.style(14f, FontWeight.SemiBold),
                        color = colors.text,
                        modifier = Modifier.weight(1f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    BayaanIconImage(
                        icon = BayaanIcon.Plus,
                        contentDescription = null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }
        }
    }
}
