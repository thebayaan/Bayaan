package com.bayaan.nativeapp.ui.reciters

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiSurahSortMode
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.fieldPlaceholder
import com.bayaan.nativeapp.ui.components.textFieldLabel
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.SurahControlsBar
import com.bayaan.nativeapp.ui.surahs.SurahTableHeader
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * The part of the reciter page that stays on screen while the list scrolls (`ReciterProfile.tsx`
 * sticky section): rewayah tabs, sort and view controls, search field and table column labels.
 * On My Uploads (tab 0) only the tabs and the view toggle remain.
 */
@Composable
internal fun ReciterPinnedSection(
    rewayat: List<FfiCatalogRewayahStream>,
    selectedTabIndex: Int,
    onSelectTab: (Int) -> Unit,
    engine: BayaanEngine?,
    pageMargin: Dp,
    tabHorizontalPadding: Dp,
    tableHorizontalInset: Dp,
    sortMode: FfiSurahSortMode,
    isListView: Boolean,
    onSelectSort: (FfiSurahSortMode) -> Unit,
    onToggleViewMode: () -> Unit,
    lovedFilterActive: Boolean,
    onToggleLovedFilter: () -> Unit,
    showSearch: Boolean,
    searchQuery: String,
    onSearchQueryChange: (String) -> Unit,
    onCloseSearch: () -> Unit,
    showTableHeader: Boolean,
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(Bayaan.colors.background),
    ) {
        // Tab 0 = My Uploads, Tabs 1..N = localized "<Rewayah> · <Style>"
        RewayatTabBar(
            rewayat = rewayat,
            selectedTabIndex = selectedTabIndex,
            horizontalPadding = tabHorizontalPadding,
            engine = engine,
            onSelectTab = onSelectTab,
        )
        if (selectedTabIndex == 0) {
            // No sort buttons for uploads (ReciterProfile.tsx:1384); the view toggle stays.
            SurahControlsBar(
                sortMode = sortMode,
                isListView = isListView,
                onSelectSort = onSelectSort,
                onToggleViewMode = onToggleViewMode,
                useReciterSortLabels = true,
                showSortOptions = false,
                showLovedFilter = false,
                modifier = Modifier.padding(horizontal = pageMargin, vertical = 2.dp),
            )
        } else {
            // Text-only 3-button sort + bare filled heart + bare grid/list toggle (A5B-V07, A5B-R2-V02)
            // On-demand search field ONLY shown when showSearch == true (A5B-V03)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = pageMargin, vertical = 2.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                SurahControlsBar(
                    sortMode = sortMode,
                    isListView = isListView,
                    onSelectSort = onSelectSort,
                    onToggleViewMode = onToggleViewMode,
                    useReciterSortLabels = true,
                    showLovedFilter = true,
                    lovedFilterActive = lovedFilterActive,
                    onToggleLovedFilter = onToggleLovedFilter,
                )
                if (showSearch) {
                    ReciterSurahSearchField(
                        query = searchQuery,
                        onQueryChange = onSearchQueryChange,
                        onClose = onCloseSearch,
                    )
                }
            }
            if (showTableHeader) {
                SurahTableHeader(modifier = Modifier.padding(horizontal = tableHorizontalInset))
            }
        }
    }
}

/** The close button clears the query first, then closes the field. */
@Composable
private fun ReciterSurahSearchField(
    query: String,
    onQueryChange: (String) -> Unit,
    onClose: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Surface(
        shape = RoundedCornerShape(12.dp),
        color = colors.text(0.04f),
        border = BorderStroke(1.dp, colors.text(0.06f)),
        modifier = Modifier
            .fillMaxWidth()
            .height(40.dp),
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
                tint = colors.text(0.60f),
                modifier = Modifier.size(16.dp),
            )
            Box(
                modifier = Modifier.weight(1f),
                contentAlignment = Alignment.CenterStart,
            ) {
                if (query.isEmpty()) {
                    Text(
                        text = bayaanString("player:reciterProfile.searchPlaceholder"),
                        style = type.style(15f, FontWeight.Medium),
                        color = colors.text(0.50f),
                        modifier = Modifier.fieldPlaceholder(),
                    )
                }
                BasicTextField(
                    value = query,
                    onValueChange = onQueryChange,
                    singleLine = true,
                    textStyle = type.style(15f, FontWeight.Medium).copy(color = colors.text),
                    cursorBrush = SolidColor(colors.readablePrimary),
                    modifier = Modifier
                        .fillMaxWidth()
                        .textFieldLabel(bayaanString("player:reciterProfile.searchPlaceholder"), query)
                        .testTag("reciter_profile_search_input"),
                )
            }
            Box(
                modifier = Modifier
                    .size(28.dp)
                    .clip(CircleShape)
                    .clickable { if (query.isNotEmpty()) onQueryChange("") else onClose() },
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = A5FeatherIcons.Close,
                    contentDescription = bayaanString("common:actions.close"),
                    tint = colors.textSecondary,
                    modifier = Modifier.size(15.dp),
                )
            }
        }
    }
}
