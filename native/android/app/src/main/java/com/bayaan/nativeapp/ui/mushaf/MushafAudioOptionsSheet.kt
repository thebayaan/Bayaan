package com.bayaan.nativeapp.ui.mushaf

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.ModalBottomSheetProperties
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.models.RecitationStyle as FfiRecitationStyle
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.TabletSheetPresentation
import com.bayaan.nativeapp.ui.components.clearOfStatusBar
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.components.skipLayoutWithoutRoom
import com.bayaan.nativeapp.ui.player.sheets.PlaybackSpeed
import com.bayaan.nativeapp.ui.reciters.localizedRecitationStyle
import com.bayaan.nativeapp.ui.theme.DialogSystemBars
import com.bayaan.nativeapp.ui.theme.LocalBayaanColors
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.theme.windowDp

private val SPEED_PRESETS = listOf(0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 1.75f, 2.0f)

/** Times to play a verse or the range; 0 loops without end. */
private val REPEAT_PRESETS = listOf(1, 2, 3, 0)

private enum class RangeEnd { START, END }

/** Sets the range's start; an end that would come before it moves to it. */
internal fun rangeWithStart(picked: VerseKey, end: VerseKey?): Pair<VerseKey, VerseKey> =
    picked to (end?.let { maxOf(it, picked) } ?: picked)

/** Sets the range's end; a start that would come after it moves to it. */
internal fun rangeWithEnd(start: VerseKey?, picked: VerseKey): Pair<VerseKey, VerseKey> =
    (start?.let { minOf(it, picked) } ?: picked) to picked

/**
 * Mushaf playback options (`MushafPlayerOptionsSheet.tsx`): verse range, recording, speed, repeat
 * counts and follow-along. Range and counts apply on Play; speed and recording apply at once.
 * - **Phones (`min(w, h) < 600dp`):** Material 3 `ModalBottomSheet`.
 * - **Tablets & Unfolded Foldables:** Centered [AdaptiveActionSheet] card tinted with [themeSpec].
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MushafAudioOptionsSheet(
    reciters: List<MushafReciterOption>,
    selectedRewayatId: String?,
    playbackRate: Float,
    autoPageTurnEnabled: Boolean,
    hasActiveAbRepeat: Boolean,
    defaultRangeStart: VerseKey?,
    defaultRangeEnd: VerseKey?,
    defaultVerseRepeatCount: Int,
    defaultRangeRepeatCount: Int,
    themeSpec: ReadingThemeSpec,
    onSelectReciter: (String) -> Unit,
    onSetPlaybackRate: (Float) -> Unit,
    onToggleAutoPageTurn: () -> Unit,
    /** `start` and `end` are Hafs verses, `unitKeys` the picked verses in another rewayah's own numbers. */
    onPlayRange: (start: VerseKey, end: VerseKey, verseRepeat: Int, rangeRepeat: Int, unitKeys: List<String>) -> Unit,
    onClearAbRepeat: () -> Unit,
    onDismiss: () -> Unit,
    rewayah: RewayahId = RewayahId.HAFS,
    isTablet: Boolean? = null,
    /** The verse to start at in [rewayah]'s own number, where [defaultRangeStart] holds several. */
    defaultStartUnit: VerseKey? = null,
    /** The verses the running range was started with, in [rewayah]'s own numbers. */
    activeRangeUnits: Pair<VerseKey, VerseKey>? = null,
) {
    val strings = LocalBayaanStrings.current
    val configuration = LocalConfiguration.current
    val effectiveIsTablet = isTablet ?: AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val sheetShape = RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp)
    val sheetTitle = strings.get("sheets:mushafPlayer.title", fallback = "Playback Settings")
    val repository = LocalBayaanRepository.current

    // Null until the reader picks a verse, so the defaults may still arrive.
    var pickedStart by rememberSaveable { mutableStateOf<String?>(null) }
    var pickedEnd by rememberSaveable { mutableStateOf<String?>(null) }
    var verseRepeat by rememberSaveable { mutableIntStateOf(defaultVerseRepeatCount) }
    var rangeRepeat by rememberSaveable { mutableIntStateOf(defaultRangeRepeatCount) }
    var expanded by rememberSaveable { mutableStateOf<RangeEnd?>(null) }
    var showReciters by rememberSaveable { mutableStateOf(false) }

    val rangeUnits = remember(repository, rewayah) { RangeUnitsState(repository, rewayah) }
    val rangeSurahs = setOfNotNull(
        defaultRangeStart?.surah,
        defaultRangeEnd?.surah,
        savedVerseSurah(pickedStart),
        savedVerseSurah(pickedEnd),
    )
    LaunchedEffect(rangeUnits, rangeSurahs) { rangeUnits.loadRange(rangeSurahs) }
    val numbering = rangeUnits.numbering
    val activeRange = numbering.ownRange(
        units = activeRangeUnits,
        hafs = if (defaultRangeStart != null && defaultRangeEnd != null) defaultRangeStart to defaultRangeEnd else null,
    )
    val rangeStart = numbering.restore(pickedStart)
        ?: activeRange?.first
        ?: numbering.ownVerse(defaultStartUnit)
        ?: numbering.startFor(defaultRangeStart)
    val rangeEnd = numbering.restore(pickedEnd) ?: activeRange?.second ?: numbering.endFor(defaultRangeEnd) ?: rangeStart

    fun pick(range: Pair<VerseKey, VerseKey>) {
        pickedStart = numbering.save(range.first)
        pickedEnd = numbering.save(range.second)
        expanded = null
    }

    val playbackOptions: @Composable ColumnScope.() -> Unit = {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState()),
        ) {
            Text(
                text = sheetTitle,
                fontSize = 20.sp,
                fontWeight = FontWeight.Bold,
                color = themeSpec.text,
            )

            SectionLabel(strings.get("sheets:mushafPlayer.selectRange", fallback = "Select Range"), themeSpec)
            OptionsCard(themeSpec) {
                RangeRow(
                    label = strings.get("sheets:mushafPlayer.startingVerse", fallback = "Starting Verse"),
                    verse = rangeStart,
                    numbering = numbering,
                    onSurahOpened = { rangeUnits.load(it) },
                    isExpanded = expanded == RangeEnd.START,
                    themeSpec = themeSpec,
                    onToggle = { expanded = RangeEnd.START.takeIf { expanded != it } },
                    onPick = { pick(rangeWithStart(it, rangeEnd)) },
                    tag = "mushaf_range_start",
                )
            }
            Spacer(modifier = Modifier.height(8.dp))
            OptionsCard(themeSpec) {
                RangeRow(
                    label = strings.get("sheets:mushafPlayer.endingVerse", fallback = "Ending Verse"),
                    verse = rangeEnd,
                    numbering = numbering,
                    onSurahOpened = { rangeUnits.load(it) },
                    isExpanded = expanded == RangeEnd.END,
                    themeSpec = themeSpec,
                    onToggle = { expanded = RangeEnd.END.takeIf { expanded != it } },
                    onPick = { pick(rangeWithEnd(rangeStart, it)) },
                    tag = "mushaf_range_end",
                )
            }

            SectionLabel(strings.termReciter, themeSpec)
            OptionsCard(themeSpec) {
                val selected = reciters.firstOrNull { it.rewayatId == selectedRewayatId }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable(role = Role.Button) { showReciters = true }
                        .testTag("mushaf_reciter_row")
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = selected?.let { reciterDisplayName(strings, it) }
                                ?: strings.get("sheets:selectReciter.title", fallback = "Select Reciter"),
                            fontSize = 14.5.sp,
                            fontWeight = FontWeight.Medium,
                            color = themeSpec.text,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (selected != null) {
                            Text(
                                text = recordingLabel(strings, selected),
                                fontSize = 12.sp,
                                color = themeSpec.textSecondary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                    Icon(
                        imageVector = if (strings.isRtl) BayaanMushafIcons.ChevronLeft else BayaanMushafIcons.ChevronRight,
                        contentDescription = null,
                        tint = themeSpec.textSecondary,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }

            SectionLabel(strings.get("sheets:repeat.playSpeed", fallback = "Play speed"), themeSpec)
            ChipRow { chip ->
                SPEED_PRESETS.forEach { rate ->
                    OptionChip(
                        label = PlaybackSpeed.label(rate, strings.language, strings),
                        selected = kotlin.math.abs(playbackRate - rate) < 0.05f,
                        themeSpec = themeSpec,
                        onClick = { onSetPlaybackRate(rate) },
                        modifier = chip,
                    )
                }
            }

            SectionLabel(strings.get("sheets:repeat.eachVerse", fallback = "Play each verse"), themeSpec)
            RepeatChips(
                selected = verseRepeat,
                themeSpec = themeSpec,
                onSelect = { verseRepeat = it },
                tagPrefix = "mushaf_verse_repeat",
            )

            SectionLabel(strings.get("sheets:repeat.range", fallback = "Play the range"), themeSpec)
            RepeatChips(
                selected = rangeRepeat,
                themeSpec = themeSpec,
                onSelect = { rangeRepeat = it },
                tagPrefix = "mushaf_range_repeat",
            )

            Spacer(modifier = Modifier.height(16.dp))
            OptionsCard(themeSpec) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .toggleable(
                            value = autoPageTurnEnabled,
                            role = Role.Switch,
                            onValueChange = { onToggleAutoPageTurn() },
                        )
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        text = strings.get("sheets:followAlong.title", fallback = "Follow Along"),
                        fontSize = 14.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = themeSpec.text,
                        modifier = Modifier.weight(1f),
                    )
                    Switch(
                        checked = autoPageTurnEnabled,
                        onCheckedChange = null,
                        colors = SwitchDefaults.colors(
                            checkedThumbColor = themeSpec.pageBg,
                            checkedTrackColor = themeSpec.text,
                            uncheckedThumbColor = themeSpec.textSecondary,
                            uncheckedTrackColor = themeSpec.text.copy(alpha = 0.12f),
                            uncheckedBorderColor = Color.Transparent,
                        ),
                    )
                }
                if (hasActiveAbRepeat) {
                    HorizontalDivider(color = themeSpec.hairlineDivider)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(onClick = onClearAbRepeat)
                            .testTag("mushaf_repeat_clear")
                            .padding(horizontal = 14.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = strings.get("sheets:repeat.title", fallback = "Repeat Settings"),
                            fontSize = 14.5.sp,
                            fontWeight = FontWeight.Medium,
                            color = themeSpec.text,
                            modifier = Modifier.weight(1f),
                        )
                        Text(
                            text = strings.get("common:actions.clear", fallback = "Clear"),
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = themeSpec.text,
                        )
                    }
                }
            }
        }

        Spacer(modifier = Modifier.height(16.dp))
        HorizontalDivider(color = themeSpec.text.copy(alpha = 0.10f))
        Spacer(modifier = Modifier.height(12.dp))
        // The player takes the Hafs verses, and the picked ones where the rewayah divides them.
        val hafsRange = if (rangeStart != null && rangeEnd != null) numbering.hafsRange(rangeStart, rangeEnd) else null
        val canPlay = hafsRange != null && selectedRewayatId != null
        Surface(
            onClick = {
                if (rangeStart != null && rangeEnd != null && hafsRange != null) {
                    val unitKeys = numbering.unitKeys(rangeStart, rangeEnd)
                    onPlayRange(hafsRange.first, hafsRange.second, verseRepeat, rangeRepeat, unitKeys)
                    onDismiss()
                }
            },
            enabled = canPlay,
            shape = RoundedCornerShape(14.dp),
            color = themeSpec.text.copy(alpha = if (canPlay) 0.10f else 0.05f),
            modifier = Modifier
                .align(Alignment.CenterHorizontally)
                .heightIn(min = 42.dp)
                .testTag("mushaf_options_play"),
        ) {
            val ink = themeSpec.text.copy(alpha = if (canPlay) 1f else 0.25f)
            Row(
                modifier = Modifier.padding(horizontal = 40.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Play,
                    contentDescription = null,
                    tint = ink,
                    modifier = Modifier.size(16.dp),
                )
                Text(
                    text = strings.get("sheets:mushafPlayer.play", fallback = "Play"),
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = ink,
                )
            }
        }
    }

    val optionsContent: @Composable ColumnScope.() -> Unit = {
        DialogSystemBars(isDark = themeSpec.isDark)
        if (showReciters) {
            BackHandler { showReciters = false }
            MushafReciterPicker(
                options = reciters,
                selectedRewayatId = selectedRewayatId,
                repository = repository,
                themeSpec = themeSpec,
                onSelect = {
                    onSelectReciter(it)
                    showReciters = false
                },
                onBack = { showReciters = false },
                modifier = Modifier.height(windowDp(configuration.screenHeightDp * 0.8f)).imePadding(),
            )
        } else {
            playbackOptions()
        }
    }

    if (effectiveIsTablet) {
        CompositionLocalProvider(LocalBayaanColors provides themeSpec.toBayaanColors()) {
            AdaptiveActionSheet(
                onDismiss = onDismiss,
                title = null,
                paneLabel = sheetTitle,
                tabletPresentation = TabletSheetPresentation.CARD,
                scrimAlpha = 0.50f,
                sheetState = sheetState,
                isTabletOverride = true,
            ) {
                optionsContent()
            }
        }
    } else {
        ModalBottomSheet(
            onDismissRequest = onDismiss,
            modifier = Modifier.skipLayoutWithoutRoom(),
            sheetState = sheetState,
            shape = sheetShape,
            containerColor = themeSpec.sheetBackground,
            contentColor = themeSpec.text,
            scrimColor = Color.Black.copy(alpha = 0.50f),
            tonalElevation = 0.dp,
            properties = ModalBottomSheetProperties(shouldDismissOnBackPress = false),
            dragHandle = null,
        ) {
            BackHandler(onBack = onDismiss)
            Column(
                modifier = Modifier
                    .clearOfStatusBar(dimmed = 48.dp)
                    .fillMaxWidth()
                    .clip(sheetShape)
                    .mushafSheetTopBorder(
                        color = themeSpec.text.copy(alpha = 0.08f),
                        cornerRadius = 20.dp,
                    )
                    .navigationBarsPadding()
                    .padding(horizontal = 20.dp)
                    .padding(bottom = 16.dp),
            ) {
                Box(
                    modifier = Modifier
                        .align(Alignment.CenterHorizontally)
                        .padding(vertical = 10.dp)
                        .width(40.dp)
                        .height(2.5.dp)
                        .clip(CircleShape)
                        .background(themeSpec.dragHandleColor),
                )
                optionsContent()
            }
        }
    }
}

@Composable
private fun SectionLabel(text: String, themeSpec: ReadingThemeSpec) {
    Text(
        text = text,
        fontSize = 13.sp,
        fontWeight = FontWeight.SemiBold,
        color = themeSpec.textSecondary,
        modifier = Modifier.padding(top = 20.dp, bottom = 10.dp),
    )
}

@Composable
private fun OptionsCard(
    themeSpec: ReadingThemeSpec,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    Surface(
        shape = RoundedCornerShape(12.dp),
        color = themeSpec.text.copy(alpha = 0.06f),
        contentColor = themeSpec.text,
        modifier = modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.fillMaxWidth(), content = content)
    }
}

/** Chips of one width across the sheet; with large text, where they would be cut, a row that scrolls. */
@Composable
private fun ChipRow(content: @Composable RowScope.(chip: Modifier) -> Unit) {
    val scrolls = LocalDensity.current.fontScale > 1.2f
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .then(if (scrolls) Modifier.horizontalScroll(rememberScrollState()) else Modifier),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        content(if (scrolls) Modifier.widthIn(min = 64.dp) else Modifier.weight(1f))
    }
}

@Composable
private fun OptionChip(
    label: String,
    selected: Boolean,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Surface(
        selected = selected,
        onClick = onClick,
        shape = RoundedCornerShape(20.dp),
        color = themeSpec.text.copy(alpha = if (selected) 0.15f else 0.06f),
        modifier = modifier,
    ) {
        Text(
            text = label,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold,
            color = if (selected) themeSpec.text else themeSpec.toBayaanColors().textTertiary,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(
                horizontal = if (LocalDensity.current.fontScale > 1.2f) 14.dp else 2.dp,
                vertical = 8.dp,
            ),
        )
    }
}

@Composable
private fun RepeatChips(
    selected: Int,
    themeSpec: ReadingThemeSpec,
    onSelect: (Int) -> Unit,
    tagPrefix: String,
) {
    val strings = LocalBayaanStrings.current
    ChipRow { chip ->
        REPEAT_PRESETS.forEach { count ->
            OptionChip(
                label = if (count == 0) {
                    strings.get("sheets:repeat.loop", fallback = "Loop")
                } else {
                    strings.plural(
                        key = "sheets:repeat.times",
                        count = count.toLong(),
                        params = mapOf("count" to strings.formatNumber(count)),
                        fallback = if (count == 1) "1 time" else "$count times",
                    )
                },
                selected = selected == count,
                themeSpec = themeSpec,
                onClick = { onSelect(count) },
                modifier = chip.testTag("${tagPrefix}_$count"),
            )
        }
    }
}

/** Rewayah and style of a recording, e.g. `Warsh · Murattal`. */
internal fun recordingLabel(strings: BayaanStrings, option: MushafReciterOption): String {
    val rewayahLabel = option.rewayahId?.let { shortRewayahLabel(strings, it) } ?: option.rewayahName
    val styleLabel = localizedRecitationStyle(FfiRecitationStyle.valueOf(option.style.name), rawStyle = null, strings = strings)
    return listOfNotNull(rewayahLabel, styleLabel).filter { it.isNotBlank() }.joinToString(" · ")
}

/** The narrator's name alone in the app's language (`content:rewayah.short`). */
internal fun shortRewayahLabel(strings: BayaanStrings, rewayah: RewayahId): String =
    strings.get("content:rewayah.short.${rewayah.canonicalSlug}", fallback = rewayah.shortLabel)

/** One end of the range; expands into a surah list and then that surah's ayah grid. */
@Composable
private fun RangeRow(
    label: String,
    verse: VerseKey?,
    numbering: RangeNumbering,
    onSurahOpened: suspend (Int) -> Unit,
    isExpanded: Boolean,
    themeSpec: ReadingThemeSpec,
    onToggle: () -> Unit,
    onPick: (VerseKey) -> Unit,
    tag: String,
) {
    val strings = LocalBayaanStrings.current
    val verseLabel = verse?.let {
        val reference = "${localizedSurahName(strings, it.surah)} ${localizedVerseRef(strings, it.asKeyString())}"
        if (numbering.isHafsFallback) {
            "$reference (${shortRewayahLabel(strings, RewayahId.HAFS)})"
        } else {
            reference
        }
    }.orEmpty()
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(role = Role.Button, onClick = onToggle)
            .testTag(tag)
            .padding(horizontal = 16.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            text = label,
            fontSize = 14.sp,
            color = themeSpec.textSecondary,
        )
        Text(
            text = verseLabel,
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold,
            color = themeSpec.text,
            textAlign = TextAlign.End,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        Icon(
            imageVector = if (isExpanded) BayaanMushafIcons.ChevronUp else BayaanMushafIcons.ChevronDown,
            contentDescription = null,
            tint = themeSpec.textSecondary,
            modifier = Modifier.size(16.dp),
        )
    }
    if (isExpanded) {
        VersePicker(
            initialSurah = verse?.surah,
            selected = verse,
            numbering = numbering,
            onSurahOpened = onSurahOpened,
            themeSpec = themeSpec,
            onPick = onPick,
        )
    }
}

@Composable
private fun VersePicker(
    initialSurah: Int?,
    selected: VerseKey?,
    numbering: RangeNumbering,
    onSurahOpened: suspend (Int) -> Unit,
    themeSpec: ReadingThemeSpec,
    onPick: (VerseKey) -> Unit,
) {
    val strings = LocalBayaanStrings.current
    var surah by remember { mutableStateOf(initialSurah) }
    val openSurah = surah
    if (openSurah == null) {
        LazyColumn(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(max = 240.dp)
                .testTag("mushaf_range_surah_list"),
        ) {
            items(RustQuranMetadata.surahs, key = { it.id }) { meta ->
                Text(
                    text = "${strings.formatNumber(meta.id)}  ${localizedSurahName(strings, meta.id)}",
                    fontSize = 14.sp,
                    color = themeSpec.text,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { surah = meta.id }
                        .padding(horizontal = 14.dp, vertical = 11.dp),
                )
            }
        }
        return
    }
    LaunchedEffect(openSurah) { onSurahOpened(openSurah) }
    val verses = remember(numbering, openSurah) { numbering.verses(openSurah) }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { surah = null }
            .testTag("mushaf_range_change_surah")
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Icon(
            imageVector = if (strings.isRtl) BayaanMushafIcons.ChevronRight else BayaanMushafIcons.ChevronLeft,
            contentDescription = strings.get("common:actions.back", fallback = "Back"),
            tint = themeSpec.text,
            modifier = Modifier.size(16.dp),
        )
        Text(
            text = localizedSurahName(strings, openSurah),
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold,
            color = themeSpec.text,
        )
    }
    LazyVerticalGrid(
        columns = GridCells.Adaptive(minSize = 48.dp),
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(max = 240.dp)
            .testTag("mushaf_range_ayah_grid"),
        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp),
    ) {
        items(verses, key = { it.ayah }) { verse ->
            Text(
                text = strings.formatNumber(verse.ayah),
                fontSize = 14.sp,
                fontWeight = if (verse == selected) FontWeight.Bold else FontWeight.Normal,
                color = themeSpec.text,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .selectable(selected = verse == selected, role = Role.Button) { onPick(verse) }
                    .testTag("mushaf_range_ayah_${verse.ayah}")
                    .padding(vertical = 12.dp),
            )
        }
    }
}
