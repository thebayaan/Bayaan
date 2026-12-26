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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.BookmarkBorder
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.core.ffi.FfiPlayAllButtonState
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanPlural
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.windowDp
import java.io.File
import kotlinx.coroutines.launch

// ── 3. Saved Adhkar Screen (`app/(tabs)/(a.home)/adhkar/saved/index.tsx`) ─────

@Composable
fun SavedAdhkarScreen(
    savedItems: List<FfiDhikrEntry>,
    uiState: AdhkarUiState,
    store: AdhkarStore,
    assetsRootDir: File?,
    onBack: () -> Unit,
    onOpenDhikr: (dhikrId: String) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val config = LocalConfiguration.current
    val scope = rememberCoroutineScope()

    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val savedTitle = bayaanString("home:adhkar.saved")
    val emptyTitle = bayaanString("home:adhkar.noSavedYet")
    val emptyHint = bayaanString("home:adhkar.noSavedHint")
    val usePairedRows = config.screenWidthDp >= DHIKR_PAIRS_MIN_WIDTH_DP
    val horizontalPad = if (usePairedRows) 32.dp else 16.dp
    val rowGap = 20.dp

    val hasAnyPlayable = remember(savedItems) {
        savedItems.any { !it.audioFile.isNullOrBlank() || !it.audioUrl.isNullOrBlank() }
    }
    val playAllState = remember(uiState.session) {
        store.playAllButtonState(SAVED_ADHKAR_LIST_ID)
    }
    val session = uiState.session
    val activeDhikrId = if (session != null && session.listId == SAVED_ADHKAR_LIST_ID) {
        session.items.getOrNull(session.index.toInt())?.dhikrId
    } else {
        null
    }
    val activeIsPlaying = session != null &&
        session.listId == SAVED_ADHKAR_LIST_ID &&
        session.status == FfiAdhkarPlaybackStatus.PLAYING

    val rows = remember(savedItems, usePairedRows) {
        if (usePairedRows) {
            savedItems.chunked(2).mapIndexed { chunkIdx, chunk ->
                DetailListRow.PairedCards(
                    key = "saved_pair_${chunk[0].id}",
                    left = chunk[0],
                    leftIndex = chunkIdx * 2,
                    right = chunk.getOrNull(1),
                    rightIndex = if (chunk.size > 1) chunkIdx * 2 + 1 else null,
                    sectionTitle = savedTitle,
                )
            }
        } else {
            savedItems.mapIndexed { idx, dhikr ->
                DetailListRow.SingleCard(
                    key = "saved_card_${dhikr.id}",
                    dhikr = dhikr,
                    displayIndex = idx,
                    sectionTitle = savedTitle,
                )
            }
        }
    }

    val activeRowIndex = remember(rows, activeDhikrId) {
        if (activeDhikrId == null) {
            null
        } else {
            detailRowIndexOf(rows, activeDhikrId)
        }
    }

    val listState = rememberLazyListState()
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

    CompositionLocalProvider(LocalAdhkarQuranPassagesCache provides store.quranPassagesCache) {
    Column(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .testTag("saved_adhkar_screen"),
    ) {
        val savedSubtitle = if (savedItems.isNotEmpty()) {
            bayaanPlural(
                key = "home:adhkar.count",
                count = savedItems.size.toLong(),
                params = mapOf("count" to bayaanNumber(savedItems.size)),
            )
        } else {
            null
        }
        AdhkarTopBar(
            title = savedTitle,
            subtitle = savedSubtitle,
            onBack = onBack,
            centerTitle = true,
            trailing = {
                if (savedItems.isNotEmpty() && hasAnyPlayable) {
                    AdhkarPlayAllButton(
                        state = playAllState,
                        onClick = {
                            val wasIdle = playAllState == FfiPlayAllButtonState.IDLE
                            val firstPlayableId = if (wasIdle) {
                                savedItems
                                    .firstOrNull { !it.audioFile.isNullOrBlank() || !it.audioUrl.isNullOrBlank() }
                                    ?.id
                            } else {
                                null
                            }
                            store.pressPlayAll(
                                listId = SAVED_ADHKAR_LIST_ID,
                                isSaved = true,
                                artistLabel = strings.termAdhkar,
                                localizedListTitle = savedTitle,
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

        if (savedItems.isEmpty()) {
            Column(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .padding(horizontal = 32.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                Box(
                    modifier = Modifier
                        .size(64.dp)
                        .clip(CircleShape)
                        .background(colors.text(0.06f)),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.BookmarkBorder,
                        contentDescription = null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(30.dp),
                    )
                }
                Spacer(modifier = Modifier.height(16.dp))
                Text(
                    text = emptyTitle,
                    style = Bayaan.type.style(size = 18f, weight = FontWeight.SemiBold),
                    color = colors.text,
                    textAlign = TextAlign.Center,
                )
                Spacer(modifier = Modifier.height(8.dp))
                Text(
                    text = emptyHint,
                    style = Bayaan.type.style(size = 14f, weight = FontWeight.Normal, lineHeight = 20f),
                    color = colors.textSecondary,
                    textAlign = TextAlign.Center,
                )
            }
        } else {
            Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
                LazyColumn(
                    state = listState,
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(top = 8.dp, bottom = 36.dp + bottomChrome),
                ) {
                    items(items = rows, key = { it.key }) { row ->
                        Box(
                            modifier = Modifier.fillMaxWidth(),
                            contentAlignment = Alignment.TopCenter,
                        ) {
                            when (row) {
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
                                        modifier = Modifier
                                            .widthIn(max = windowDp(720f))
                                            .fillMaxWidth()
                                            .padding(horizontal = horizontalPad)
                                            .padding(bottom = rowGap),
                                    )
                                }
                                is DetailListRow.PairedCards -> {
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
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
                                is DetailListRow.Header -> Unit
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
}
