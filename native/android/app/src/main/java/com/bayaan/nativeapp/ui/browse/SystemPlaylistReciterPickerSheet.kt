package com.bayaan.nativeapp.ui.browse

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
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
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiBrowseRecitersFilter
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiReciterBrowseSortMode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.BayaanModalSheet
import com.bayaan.nativeapp.ui.components.fieldPlaceholder
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.components.textFieldLabel
import com.bayaan.nativeapp.ui.reciters.ReciterPortrait
import com.bayaan.nativeapp.ui.reciters.localizedRewayahShortName
import com.bayaan.nativeapp.ui.reciters.reciterLocalizedName
import com.bayaan.nativeapp.ui.search.withCancellableFfi
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

@Composable
internal fun SystemPlaylistReciterPickerSheet(
    capableReciters: List<Pair<FfiCatalogReciter, FfiCatalogRewayahStream>>,
    activeReciter: FfiCatalogReciter?,
    resolvedEngine: BayaanEngine?,
    onDismiss: () -> Unit,
    onSelect: (FfiCatalogReciter, FfiCatalogRewayahStream) -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current

    var pickerQuery by remember { mutableStateOf("") }
    val capableById = remember(capableReciters) {
        capableReciters.associate { (rec, stream) -> rec.id to (rec to stream) }
    }
    var filteredCapable by remember(capableReciters) { mutableStateOf(capableReciters) }

    LaunchedEffect(pickerQuery, capableReciters, resolvedEngine, strings.isRtl) {
        val q = pickerQuery.trim()
        val eng = resolvedEngine
        if (q.isEmpty() || eng == null) {
            filteredCapable = capableReciters
            return@LaunchedEffect
        }
        try {
            // R2-M2: Cooperative in-flight cancellation & leak-free native handle lifecycle
            val ranked = withCancellableFfi { token ->
                eng.browseReciters(
                    filter = FfiBrowseRecitersFilter(
                        surahId = null,
                        query = q,
                        teacher = null,
                        student = null,
                        styles = emptyList(),
                        rewayatChipKeys = emptyList(),
                        sortBy = FfiReciterBrowseSortMode.ALPHABETICAL,
                    ),
                    arabic = strings.isRtl,
                    cancel = token,
                )
            }
            val matched = ranked.mapNotNull { rec -> capableById[rec.id] }
            withContext(Dispatchers.Main.immediate) {
                filteredCapable = matched
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
            withContext(Dispatchers.Main.immediate) {
                filteredCapable = emptyList()
            }
        }
    }

    BayaanModalSheet(
        onDismiss = onDismiss,
        title = bayaanString("sheets:selectReciter.title"),
    ) {
        Surface(
            shape = RoundedCornerShape(12.dp),
            color = colors.sheetCard,
            modifier = Modifier
                .fillMaxWidth()
                .height(42.dp),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Icon(
                    imageVector = A5FeatherIcons.Search,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(16.dp),
                )
                Box(modifier = Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                    if (pickerQuery.isEmpty()) {
                        Text(
                            text = bayaanString("sheets:reciterPicker.searchPlaceholder"),
                            style = type.style(14f),
                            color = colors.textSecondary,
                            modifier = Modifier.fieldPlaceholder(),
                        )
                    }
                    BasicTextField(
                        value = pickerQuery,
                        onValueChange = { pickerQuery = it },
                        singleLine = true,
                        textStyle = type.style(14f).copy(color = colors.text),
                        cursorBrush = SolidColor(colors.readablePrimary),
                        modifier = Modifier
                            .fillMaxWidth()
                            .textFieldLabel(bayaanString("sheets:reciterPicker.searchPlaceholder"), pickerQuery),
                    )
                }
            }
        }
        Spacer(modifier = Modifier.height(10.dp))
        if (filteredCapable.isEmpty()) {
            Text(
                text = bayaanString("sheets:reciterPicker.empty"),
                style = type.style(14f),
                color = colors.textSecondary,
                modifier = Modifier.padding(vertical = 20.dp),
            )
        } else {
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 360.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                items(filteredCapable, key = { (rec, _) -> rec.id }) { (rec, stream) ->
                    val isSelected = rec.id == activeReciter?.id
                    val name = reciterLocalizedName(rec, strings.isRtl)
                    val rewayahLabel = remember(stream.id, resolvedEngine, strings) {
                        localizedRewayahShortName(stream, resolvedEngine, strings)
                    }
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(if (isSelected) colors.sheetCard else colors.background)
                            .clickable {
                                onSelect(rec, stream)
                            }
                            .padding(horizontal = 8.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        ReciterPortrait(
                            imageUrl = rec.imageUrl,
                            reciterName = rec.name,
                            displayName = name,
                            shape = CircleShape,
                            iconSize = 20.dp,
                            modifier = Modifier.size(40.dp),
                        )
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = name,
                                style = type.style(14.5f, FontWeight.SemiBold),
                                color = colors.text,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                text = rewayahLabel,
                                style = type.style(12f),
                                color = colors.textSecondary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        if (isSelected) {
                            BayaanIconImage(
                                icon = BayaanIcon.Check,
                                contentDescription = null,
                                tint = colors.readablePrimary,
                                modifier = Modifier.size(18.dp),
                            )
                        }
                    }
                }
            }
        }
    }
}
