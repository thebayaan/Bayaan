package com.bayaan.nativeapp.ui.search

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * Exact `origin/develop` `SearchView.tsx:794-825,869-903,967-981` centered empty / no-results view.
 */
@Composable
internal fun SearchEmptyStateView(
    title: String,
    subtitle: String,
    testTag: String,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(top = 120.dp, start = 24.dp, end = 24.dp)
            .testTag(testTag),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        Icon(
            imageVector = A5FeatherIcons.Search,
            contentDescription = null,
            modifier = Modifier.size(36.dp),
            tint = colors.textSecondary.copy(alpha = 0.12f),
        )
        Text(
            text = title,
            style = Bayaan.type.style(15f, FontWeight.SemiBold),
            color = colors.textSecondary.copy(alpha = 0.35f),
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(top = 14.dp),
        )
        Text(
            text = subtitle,
            style = Bayaan.type.style(12.5f, FontWeight.Medium),
            color = colors.textSecondary.copy(alpha = 0.20f),
            textAlign = TextAlign.Center,
        )
    }
}

@Composable
internal fun SearchLoadingIndicatorRow(
    modifier: Modifier = Modifier,
    showSearchingLabel: Boolean = false,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(vertical = 20.dp, horizontal = 16.dp)
            .testTag("search_loading_indicator"),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        CircularProgressIndicator(
            modifier = Modifier.size(24.dp),
            strokeWidth = 2.dp,
            color = colors.textSecondary,
        )
        if (showSearchingLabel) {
            Spacer(Modifier.width(10.dp))
            Text(
                text = strings.get("reader:quranSearch.searching", fallback = "Searching the Quran…"),
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = colors.textSecondary.copy(alpha = 0.80f),
            )
        }
    }
}
