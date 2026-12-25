package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * Multi-select Favorite Reciters picker (`FavoriteRecitersSheet.tsx`): every tap is saved at once, so
 * closing the sheet in any way keeps the choice.
 */
@Composable
fun FavoriteRecitersPickerSheet(
    catalogReciters: List<FfiCatalogReciter>,
    selectedIds: Set<String>,
    onRankReciters: suspend (query: String, candidates: List<FfiCatalogReciter>) -> List<FfiCatalogReciter>,
    onDismiss: () -> Unit,
    onToggle: (String) -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val isArabic = strings.isRtl

    var query by remember { mutableStateOf("") }
    // What the taps asked for, shown until [selectedIds] says the same.
    val tapped = remember { mutableStateMapOf<String, Boolean>() }
    LaunchedEffect(selectedIds) {
        tapped.entries.filter { (id, checked) -> (id in selectedIds) == checked }
            .map { it.key }
            .forEach(tapped::remove)
    }
    fun isChecked(id: String) = tapped[id] ?: (id in selectedIds)
    val selectedCount = selectedIds.count { isChecked(it) } +
        tapped.count { (id, checked) -> checked && id !in selectedIds }
    var filtered by remember(catalogReciters) { mutableStateOf(catalogReciters) }

    LaunchedEffect(query, catalogReciters) {
        filtered = if (query.isBlank()) {
            catalogReciters
        } else {
            onRankReciters(query, catalogReciters)
        }
    }

    val selectedSubtitle = strings.plural(
        key = "sheets:favoriteReciters.selected",
        count = selectedCount.toLong(),
        params = mapOf("count" to strings.formatNumber(selectedCount)),
    )

    CollectionAdaptiveSheet(
        onDismiss = onDismiss,
        title = strings.get("sheets:favoriteReciters.title", "Favorite Reciters"),
        subtitle = selectedSubtitle,
    ) {
        OutlinedTextField(
            value = query,
            onValueChange = { query = it },
            singleLine = true,
            placeholder = {
                Text(strings.get("sheets:reciterPicker.searchPlaceholder", "Search reciters..."))
            },
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier.fillMaxWidth(),
        )

        Spacer(Modifier.height(10.dp))

        if (filtered.isEmpty()) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 28.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = strings.get("sheets:reciterPicker.empty", "No reciters found"),
                    style = Bayaan.type.style(13.5f, FontWeight.Normal),
                    color = colors.textSecondary,
                )
            }
        } else {
            // The list takes what is left, so Done stays on screen above the keyboard.
            LazyColumn(
                modifier = Modifier
                    .weight(1f, fill = false)
                    .fillMaxWidth()
                    .heightIn(max = 360.dp),
            ) {
                items(filtered, key = { it.id }) { reciter ->
                    val isSelected = isChecked(reciter.id)
                    val name = if (isArabic) {
                        reciter.nameArabic?.ifBlank { reciter.name } ?: reciter.name
                    } else {
                        reciter.name
                    }
                    val rewayatLabel = strings.plural(
                        key = "sheets:favoriteReciters.rewayatCount",
                        count = reciter.rewayat.size.toLong(),
                        params = mapOf("count" to strings.formatNumber(reciter.rewayat.size)),
                    )
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(10.dp))
                            .toggleable(value = isSelected, role = Role.Checkbox) { checked ->
                                tapped[reciter.id] = checked
                                onToggle(reciter.id)
                            }
                            .padding(horizontal = 8.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        CollectionReciterImage(
                            imageUrl = reciter.imageUrl,
                            contentDescription = name,
                            size = 42.dp,
                            cornerRadius = 21.dp,
                            iconSize = 18.dp,
                            reciterLookupName = reciter.name,
                        )
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = name,
                                style = Bayaan.type.style(14f, FontWeight.SemiBold),
                                color = colors.text,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                text = rewayatLabel,
                                style = Bayaan.type.style(11.5f, FontWeight.Normal),
                                color = colors.textSecondary,
                                maxLines = 1,
                            )
                        }
                        Box(
                            modifier = Modifier
                                .size(24.dp)
                                .clip(CircleShape)
                                .background(if (isSelected) colors.text else Color.Transparent)
                                .border(
                                    width = 1.5.dp,
                                    color = if (isSelected) colors.text else colors.textTertiary,
                                    shape = CircleShape,
                                ),
                            contentAlignment = Alignment.Center,
                        ) {
                            if (isSelected) {
                                BayaanIconImage(
                                    icon = BayaanIcon.Check,
                                    contentDescription = null,
                                    tint = colors.background,
                                    modifier = Modifier.size(14.dp),
                                )
                            }
                        }
                    }
                }
            }
        }

        Spacer(Modifier.height(14.dp))

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.End,
        ) {
            Button(
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = colors.text,
                    contentColor = colors.background,
                ),
                onClick = onDismiss,
            ) {
                Text(
                    text = strings.get("common:actions.done", "Done"),
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                )
            }
        }
    }
}
