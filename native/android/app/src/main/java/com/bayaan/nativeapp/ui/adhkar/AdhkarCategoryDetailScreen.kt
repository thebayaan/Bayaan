package com.bayaan.nativeapp.ui.adhkar

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiAdhkarCategoryGroup
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.core.ffi.FfiPlayAllButtonState
import com.bayaan.core.ffi.FfiSuperCategoryAdhkar
import com.bayaan.nativeapp.analytics.ReportPageOpened
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.windowDp
import java.io.File
import kotlinx.coroutines.launch

/** Wide tablet threshold where Category Detail & Saved lists pair 2 cards per row (`DhikrCardRow.tsx:12`). */
internal const val DHIKR_PAIRS_MIN_WIDTH_DP = 900

// ── 2. Category Detail Screen (`app/(tabs)/(a.home)/adhkar/[superId]/index.tsx`) ─

internal sealed interface DetailListRow {
    val key: String

    data class Header(
        override val key: String,
        val shortTitle: String,
    ) : DetailListRow

    data class SingleCard(
        override val key: String,
        val dhikr: FfiDhikrEntry,
        /** Position within its section, from 0. */
        val displayIndex: Int,
        val sectionTitle: String,
    ) : DetailListRow

    data class PairedCards(
        override val key: String,
        val left: FfiDhikrEntry,
        val leftIndex: Int,
        val right: FfiDhikrEntry?,
        val rightIndex: Int?,
        val sectionTitle: String,
    ) : DetailListRow
}

@Composable
fun AdhkarCategoryDetailScreen(
    bundle: FfiSuperCategoryAdhkar,
    uiState: AdhkarUiState,
    store: AdhkarStore,
    assetsRootDir: File?,
    onBack: () -> Unit,
    onOpenDhikr: (dhikrId: String) -> Unit,
    modifier: Modifier = Modifier,
    focusDhikrId: String? = null,
) {
    val colors = Bayaan.colors
    val context = LocalContext.current
    val strings = LocalBayaanStrings.current
    val isArabicUi = strings.language == LanguageCode.AR
    val config = LocalConfiguration.current
    val scope = rememberCoroutineScope()

    val superCategory = bundle.superCategory
    ReportPageOpened(superCategory.id) { adhkarSessionStarted(superCategory.title.ifBlank { superCategory.id }) }
    val title = if (isArabicUi && superCategory.arabicTitle.isNotBlank()) {
        superCategory.arabicTitle
    } else {
        superCategory.title
    }
    val isMultiCategory = bundle.categoryGroups.size > 1
    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val usePairedRows = config.screenWidthDp >= DHIKR_PAIRS_MIN_WIDTH_DP
    val horizontalPad: Dp = if (usePairedRows) {
        if (config.screenWidthDp >= 1280) 40.dp else 32.dp
    } else {
        16.dp
    }
    val rowGap: Dp = if (usePairedRows) {
        if (config.screenWidthDp >= 1280) 24.dp else 20.dp
    } else {
        20.dp
    }

    val rows = remember(bundle, usePairedRows, strings, uiState.allCategories) {
        buildCategoryDetailRows(
            groups = bundle.categoryGroups,
            isMultiCategory = isMultiCategory,
            usePairedRows = usePairedRows,
            strings = strings,
            superCategory = superCategory,
            allCategories = uiState.allCategories,
        )
    }

    val hasAnyPlayableAudio = remember(bundle) {
        bundle.categoryGroups.any { g ->
            g.adhkar.any { !it.audioFile.isNullOrBlank() || !it.audioUrl.isNullOrBlank() }
        }
    }
    val playAllState = remember(uiState.session, superCategory.id) {
        store.playAllButtonState(superCategory.id)
    }
    val session = uiState.session
    val activeDhikrId = if (session != null && session.listId == superCategory.id) {
        session.items.getOrNull(session.index.toInt())?.dhikrId
    } else {
        null
    }
    val activeIsPlaying = session != null &&
        session.listId == superCategory.id &&
        session.status == FfiAdhkarPlaybackStatus.PLAYING

    val activeRowIndex = remember(rows, activeDhikrId) {
        if (activeDhikrId == null) {
            null
        } else {
            detailRowIndexOf(rows, activeDhikrId)
        }
    }

    // Only the first composition uses the link's dhikr: a saved scroll position wins on return.
    val listState = rememberLazyListState(
        initialFirstVisibleItemIndex = remember(rows, focusDhikrId) {
            focusDhikrId?.let { detailRowIndexOf(rows, it) } ?: 0
        },
    )
    val jumpDirection by remember(activeRowIndex) {
        derivedStateOf {
            val target = activeRowIndex ?: return@derivedStateOf null
            val visibleIndices = listState.layoutInfo.visibleItemsInfo.map { it.index }
            if (visibleIndices.isEmpty() || target in visibleIndices) {
                null
            } else if (target < visibleIndices.first()) {
                JumpDirection.UP
            } else {
                JumpDirection.DOWN
            }
        }
    }

    val currentSubtitle by remember(rows, isMultiCategory, strings, superCategory, uiState.allCategories) {
        derivedStateOf {
            if (!isMultiCategory) return@derivedStateOf null
            val firstIdx = listState.firstVisibleItemIndex.coerceIn(0, (rows.size - 1).coerceAtLeast(0))
            when (val row = rows.getOrNull(firstIdx)) {
                is DetailListRow.Header -> row.shortTitle
                is DetailListRow.SingleCard -> row.sectionTitle
                is DetailListRow.PairedCards -> row.sectionTitle
                null -> bundle.categoryGroups.firstOrNull()?.let { group ->
                    localizedAdhkarCategoryShortTitle(
                        rawTitle = group.categoryTitle,
                        shortTitle = group.shortTitle,
                        strings = strings,
                        categoryId = group.categoryId,
                        superCategory = superCategory,
                        allCategories = uiState.allCategories,
                    )
                }
            }
        }
    }

    val shareA11y = bayaanString("common:actions.share")
    val artistLabel = strings.termAdhkar

    CompositionLocalProvider(LocalAdhkarQuranPassagesCache provides store.quranPassagesCache) {
    Column(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .testTag("adhkar_category_detail_${superCategory.id}"),
    ) {
        AdhkarTopBar(
            title = title,
            subtitle = currentSubtitle,
            onBack = onBack,
            centerTitle = true,
            trailing = {
                IconButton(
                    onClick = {
                        val url = store.backend.shareAdhkarUrl(superCategory.id)
                        val shareMsg = strings.format(
                            "home:adhkar.shareCategory",
                            mapOf("title" to title, "appName" to "Bayaan"),
                        ) + "\n$url"
                        launchAndroidShare(context, shareMsg)
                    },
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Share,
                        contentDescription = shareA11y,
                        tint = colors.text,
                        modifier = Modifier.size(20.dp),
                    )
                }
                if (hasAnyPlayableAudio) {
                    AdhkarPlayAllButton(
                        state = playAllState,
                        onClick = {
                            val wasIdle = playAllState == FfiPlayAllButtonState.IDLE
                            val firstPlayableId = if (wasIdle) {
                                bundle.categoryGroups
                                    .asSequence()
                                    .flatMap { it.adhkar.asSequence() }
                                    .firstOrNull { !it.audioFile.isNullOrBlank() || !it.audioUrl.isNullOrBlank() }
                                    ?.id
                            } else {
                                null
                            }
                            store.pressPlayAll(
                                listId = superCategory.id,
                                isSaved = false,
                                artistLabel = artistLabel,
                                localizedListTitle = title,
                            )
                            if (firstPlayableId != null) {
                                onOpenDhikr(firstPlayableId)
                            }
                        },
                        modifier = Modifier.padding(end = 4.dp),
                    )
                }
            },
        )

        Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
            LazyColumn(
                state = listState,
                modifier = Modifier
                    .fillMaxSize()
                    .testTag("adhkar_detail_list"),
                contentPadding = PaddingValues(top = 4.dp, bottom = 36.dp + bottomChrome),
            ) {
                items(items = rows, key = { it.key }) { row ->
                    Box(
                        modifier = Modifier.fillMaxWidth(),
                        contentAlignment = Alignment.TopCenter,
                    ) {
                        val contentModifier = if (usePairedRows) {
                            Modifier.fillMaxWidth()
                        } else {
                            Modifier
                                .widthIn(max = windowDp(720f))
                                .fillMaxWidth()
                        }
                        when (row) {
                            is DetailListRow.Header -> {
                                AdhkarCategorySectionHeader(
                                    title = row.shortTitle,
                                    modifier = contentModifier.padding(
                                        horizontal = if (usePairedRows) horizontalPad - 16.dp else 0.dp,
                                    ),
                                )
                            }
                            is DetailListRow.SingleCard -> {
                                DhikrListItemCard(
                                    dhikr = row.dhikr,
                                    index = row.displayIndex,
                                    backend = store.backend,
                                    assetsRootDir = assetsRootDir,
                                    isCurrent = row.dhikr.id == activeDhikrId,
                                    isPlaying = activeIsPlaying && row.dhikr.id == activeDhikrId,
                                    showTranslation = uiState.layoutSettings.showTranslation,
                                    onClick = { onOpenDhikr(row.dhikr.id) },
                                    modifier = contentModifier
                                        .padding(horizontal = horizontalPad)
                                        .padding(bottom = rowGap),
                                )
                            }
                            is DetailListRow.PairedCards -> {
                                Row(
                                    modifier = contentModifier
                                        .height(IntrinsicSize.Max)
                                        .padding(horizontal = horizontalPad)
                                        .padding(bottom = rowGap),
                                    horizontalArrangement = Arrangement.spacedBy(rowGap),
                                ) {
                                    DhikrListItemCard(
                                        dhikr = row.left,
                                        index = row.leftIndex,
                                        backend = store.backend,
                                        assetsRootDir = assetsRootDir,
                                        isCurrent = row.left.id == activeDhikrId,
                                        isPlaying = activeIsPlaying && row.left.id == activeDhikrId,
                                        showTranslation = uiState.layoutSettings.showTranslation,
                                        onClick = { onOpenDhikr(row.left.id) },
                                        modifier = Modifier
                                            .weight(1f)
                                            .fillMaxHeight(),
                                    )
                                    if (row.right != null && row.rightIndex != null) {
                                        DhikrListItemCard(
                                            dhikr = row.right,
                                            index = row.rightIndex,
                                            backend = store.backend,
                                            assetsRootDir = assetsRootDir,
                                            isCurrent = row.right.id == activeDhikrId,
                                            isPlaying = activeIsPlaying && row.right.id == activeDhikrId,
                                            showTranslation = uiState.layoutSettings.showTranslation,
                                            onClick = { onOpenDhikr(row.right.id) },
                                            modifier = Modifier
                                                .weight(1f)
                                                .fillMaxHeight(),
                                        )
                                    } else {
                                        Spacer(modifier = Modifier.weight(1f))
                                    }
                                }
                            }
                        }
                    }
                }
            }

            AdhkarJumpPill(
                direction = jumpDirection,
                playing = activeIsPlaying,
                onClick = {
                    activeRowIndex?.let { target ->
                        scope.launch { listState.animateScrollToItem(target) }
                    }
                },
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(top = 10.dp),
            )
        }
    }
    }
}

/** Index of the row that holds [dhikrId] (single card or either half of a pair), or null. */
internal fun detailRowIndexOf(rows: List<DetailListRow>, dhikrId: String): Int? =
    rows.indexOfFirst { row ->
        when (row) {
            is DetailListRow.SingleCard -> row.dhikr.id == dhikrId
            is DetailListRow.PairedCards -> row.left.id == dhikrId || row.right?.id == dhikrId
            is DetailListRow.Header -> false
        }
    }.takeIf { it >= 0 }

internal fun buildCategoryDetailRows(
    groups: List<FfiAdhkarCategoryGroup>,
    isMultiCategory: Boolean,
    usePairedRows: Boolean,
    strings: BayaanStrings,
    superCategory: FfiAdhkarSuperCategory,
    allCategories: Collection<FfiAdhkarSuperCategory>,
): List<DetailListRow> {
    val result = mutableListOf<DetailListRow>()
    var cardCount = 0
    for (group in groups) {
        val localizedShort = localizedAdhkarCategoryShortTitle(
            rawTitle = group.categoryTitle,
            shortTitle = group.shortTitle,
            strings = strings,
            categoryId = group.categoryId,
            superCategory = superCategory,
            allCategories = allCategories,
        )
        if (isMultiCategory) {
            result += DetailListRow.Header(
                key = "header_${group.categoryId}_${result.size}",
                shortTitle = localizedShort,
            )
        }
        if (usePairedRows) {
            var i = 0
            while (i < group.adhkar.size) {
                val left = group.adhkar[i]
                val right = group.adhkar.getOrNull(i + 1)
                result += DetailListRow.PairedCards(
                    key = "pair_${group.categoryId}_${left.id}",
                    left = left,
                    leftIndex = i,
                    right = right,
                    rightIndex = if (right != null) i + 1 else null,
                    sectionTitle = localizedShort,
                )
                i += 2
            }
        } else {
            group.adhkar.forEachIndexed { index, dhikr ->
                result += DetailListRow.SingleCard(
                    key = "card_${group.categoryId}_${dhikr.id}_${cardCount++}",
                    dhikr = dhikr,
                    displayIndex = index,
                    sectionTitle = localizedShort,
                )
            }
        }
    }
    return result
}
