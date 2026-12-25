package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan

// ── 3. Favorite Reciters Screen & Batch Picker Sheet ─────────────────────────

/**
 * Favorite Reciters screen matching `develop-ref/app/(tabs)/(c.collection)/favorite-reciters.tsx`.
 */
@Composable
fun FavoriteRecitersScreen(
    state: CollectionUiState,
    showBack: Boolean,
    onBack: () -> Unit,
    onOpenReciter: (String) -> Unit,
    onRemoveFavoriteReciter: (String) -> Unit,
    onToggleFavoriteReciter: (String) -> Unit,
    onRankReciters: suspend (query: String, candidates: List<FfiCatalogReciter>) -> List<FfiCatalogReciter>,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChrome = LocalFloatingChromeBottomPadding.current

    var showSearch by rememberSaveable { mutableStateOf(false) }
    var searchQuery by rememberSaveable { mutableStateOf("") }
    var showPickerSheet by remember { mutableStateOf(false) }
    // Set by the toggle only: a restored search field keeps the list where it was.
    var focusSearch by remember { mutableStateOf(false) }

    val favoriteCatalogReciters = remember(state.favoriteReciters, state.catalogReciters) {
        val byId = state.catalogReciters.associateBy { it.id }
        state.favoriteReciters.mapNotNull { byId[it.reciterId] }
    }
    var rankedFavoriteIds by remember(state.favoriteReciters) {
        mutableStateOf(state.favoriteReciters.map { it.reciterId })
    }

    LaunchedEffect(searchQuery, state.favoriteReciters, favoriteCatalogReciters) {
        rankedFavoriteIds = if (searchQuery.isBlank()) {
            state.favoriteReciters.map { it.reciterId }
        } else {
            val ranked = onRankReciters(searchQuery, favoriteCatalogReciters)
            val rankedIds = ranked.map { it.id }
            if (rankedIds.isNotEmpty()) {
                rankedIds
            } else {
                state.favoriteReciters
                    .filter { it.displayName.contains(searchQuery.trim(), ignoreCase = true) }
                    .map { it.reciterId }
            }
        }
    }

    val displayedReciters = remember(state.favoriteReciters, rankedFavoriteIds) {
        val byId = state.favoriteReciters.associateBy { it.reciterId }
        rankedFavoriteIds.mapNotNull { byId[it] }
    }

    val listState = rememberLazyListState()
    val headerTitleAlpha by remember(state.favoriteReciters.isEmpty(), showSearch) {
        derivedStateOf {
            if (state.favoriteReciters.isEmpty() || showSearch) {
                1f
            } else if (listState.firstVisibleItemIndex > 0) {
                1f
            } else {
                ((listState.firstVisibleItemScrollOffset - 80f) / 40f).coerceIn(0f, 1f)
            }
        }
    }

    val title = strings.get("collection:favoriteRecitersScreen.title", "Favorite Reciters")
    val subtitle = strings.plural(
        key = "common:counts.reciters",
        count = state.favoriteReciters.size.toLong(),
        params = mapOf("count" to strings.formatNumber(state.favoriteReciters.size)),
    )

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        CollectionMaxWidthWrapper(modifier = Modifier.fillMaxSize()) {
            LazyColumn(
                state = listState,
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(bottom = bottomChrome + 32.dp),
            ) {
                if (showSearch) {
                    item(key = "fav_reciters_search") {
                        val focusRequester = remember { FocusRequester() }
                        LaunchedEffect(focusSearch) {
                            if (focusSearch) {
                                focusRequester.requestFocus()
                                focusSearch = false
                            }
                        }
                        OutlinedTextField(
                            value = searchQuery,
                            onValueChange = { searchQuery = it },
                            singleLine = true,
                            placeholder = {
                                Text(
                                    strings.get(
                                        "collection:favoriteRecitersScreen.searchPlaceholder",
                                        "Search favorite reciters",
                                    ),
                                )
                            },
                            shape = RoundedCornerShape(12.dp),
                            modifier = Modifier
                                .fillMaxWidth()
                                .statusBarsPadding()
                                .padding(top = 56.dp, start = 16.dp, end = 16.dp, bottom = 8.dp)
                                .focusRequester(focusRequester),
                        )
                    }
                } else {
                    item(key = "fav_reciters_hero") {
                        CollectionHeroHeader(
                            title = title,
                            subtitle = subtitle,
                            icon = {
                                Icon(
                                    imageVector = CollectionProfileIconFilled,
                                    contentDescription = null,
                                    tint = colors.text,
                                    modifier = Modifier.size(30.dp),
                                )
                            },
                        )
                    }
                }

                item(key = "fav_reciters_add_bar") {
                    CollectionActionBar(
                        label = strings.get("collection:favoriteRecitersScreen.addReciters", "Add Reciters"),
                        onClick = { showPickerSheet = true },
                        modifier = Modifier.padding(vertical = 8.dp),
                    )
                }

                if (state.favoriteReciters.isEmpty()) {
                    item(key = "fav_reciters_empty") {
                        CollectionEmptyState(
                            title = strings.get(
                                "collection:favoriteRecitersScreen.emptyTitle",
                                "No favorite reciters yet",
                            ),
                            subtitle = strings.get(
                                "collection:favoriteRecitersScreen.emptySubtitle",
                                "Add reciters to see them here",
                            ),
                            icon = {
                                Icon(
                                    imageVector = CollectionProfileIconFilled,
                                    contentDescription = null,
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(48.dp),
                                )
                            },
                        )
                    }
                } else if (displayedReciters.isEmpty()) {
                    item(key = "fav_reciters_no_results") {
                        CollectionEmptyState(
                            title = strings.get("common:status.noResults", "No results found"),
                            subtitle = "",
                            icon = {
                                BayaanIconImage(
                                    icon = BayaanIcon.Search,
                                    contentDescription = null,
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(40.dp),
                                )
                            },
                        )
                    }
                } else {
                    items(displayedReciters, key = { it.reciterId }) { reciter ->
                        FavoriteReciterRow(
                            reciter = reciter,
                            onClick = { onOpenReciter(reciter.reciterId) },
                            onRemove = { onRemoveFavoriteReciter(reciter.reciterId) },
                        )
                    }
                }
            }
        }

        CollectionTopBar(
            title = title,
            showBack = showBack,
            onBack = onBack,
            titleAlpha = headerTitleAlpha,
            showDivider = state.favoriteReciters.isNotEmpty(),
            modifier = Modifier.align(Alignment.TopCenter),
            trailing = if (state.favoriteReciters.isNotEmpty()) {
                {
                    Box(
                        modifier = Modifier
                            .size(36.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .clickable(role = Role.Button) {
                                showSearch = !showSearch
                                if (showSearch) {
                                    // The field is the first item: show it, wherever the list was.
                                    listState.requestScrollToItem(0)
                                    focusSearch = true
                                } else {
                                    searchQuery = ""
                                }
                            },
                        contentAlignment = Alignment.Center,
                    ) {
                        BayaanIconImage(
                            icon = if (showSearch) BayaanIcon.Close else BayaanIcon.Search,
                            contentDescription = strings.get("common:actions.search", "Search"),
                            tint = colors.text,
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }
            } else {
                null
            },
        )
    }

    if (showPickerSheet) {
        FavoriteRecitersPickerSheet(
            catalogReciters = state.catalogReciters,
            selectedIds = state.favoriteReciterIds,
            onRankReciters = onRankReciters,
            onDismiss = { showPickerSheet = false },
            onToggle = onToggleFavoriteReciter,
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun FavoriteReciterRow(
    reciter: ResolvedFavoriteReciter,
    onClick: () -> Unit,
    onRemove: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val haptics = LocalHapticFeedback.current
    var showLongPressSheet by remember { mutableStateOf(false) }

    val rewayatSubtitle = reciter.primaryRewayahLabel.ifBlank {
        if (reciter.rewayatCount > 0) {
            strings.plural(
                key = "sheets:favoriteReciters.rewayatCount",
                count = reciter.rewayatCount.toLong(),
                params = mapOf("count" to strings.formatNumber(reciter.rewayatCount)),
            )
        } else {
            ""
        }
    }

    val actions = listOf(
        CollectionOptionAction(
            label = strings.get("sheets:options.goToReciter", "Go to Reciter"),
            vectorIcon = CollectionProfileIconFilled,
            onClick = onClick,
        ),
        CollectionOptionAction(
            label = strings.get(
                "collection:favoriteRecitersScreen.removeFromFavorites",
                "Remove from Favorites",
            ),
            icon = BayaanIcon.Trash,
            destructive = true,
            onClick = onRemove,
        ),
    )

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .combinedClickable(
                role = Role.Button,
                onClick = onClick,
                onLongClick = {
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    showLongPressSheet = true
                },
            )
            .padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        CollectionReciterImage(
            imageUrl = reciter.imageUrl,
            contentDescription = reciter.displayName,
            size = 50.dp,
            cornerRadius = 25.dp,
            iconSize = 20.dp,
            reciterLookupName = reciter.reciterLookupName,
        )

        Spacer(Modifier.width(12.dp))

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = reciter.displayName,
                style = Bayaan.type.style(14f, FontWeight.SemiBold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (rewayatSubtitle.isNotBlank()) {
                Text(
                    text = rewayatSubtitle,
                    style = Bayaan.type.style(12f, FontWeight.Normal),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        Spacer(Modifier.width(8.dp))

        CollectionOptionsTrigger(
            title = reciter.displayName,
            subtitle = rewayatSubtitle.takeIf { it.isNotBlank() },
            actions = actions,
            iconTint = colors.textSecondary,
            iconSize = 18.dp,
        )
    }

    if (showLongPressSheet) {
        CollectionOptionsSheet(
            title = reciter.displayName,
            subtitle = rewayatSubtitle.takeIf { it.isNotBlank() },
            actions = actions,
            onDismiss = { showLongPressSheet = false },
        )
    }
}
