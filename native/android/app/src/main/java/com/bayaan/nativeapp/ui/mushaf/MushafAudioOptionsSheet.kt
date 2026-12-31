package com.bayaan.nativeapp.ui.mushaf

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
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
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.models.RecitationStyle as FfiRecitationStyle
import com.bayaan.nativeapp.core.PlaybackRates
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.TabletLayout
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

/** Times to play a verse or the range; 0 loops without end. */
private val REPEAT_PRESETS = listOf(1, 2, 3, 0)

private val CHIP_GAP = 8.dp

/** Eight speeds share one row. */
private val SPEED_CHIP_GAP = 4.dp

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
    val effectiveIsTablet = isTablet ?: TabletLayout.isTablet(configuration)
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
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(top = 12.dp),
        ) {
            Text(
                text = sheetTitle,
                fontSize = 20.sp,
                fontWeight = FontWeight.Bold,
                color = themeSpec.text,
                modifier = Modifier.padding(bottom = 20.dp),
            )

            SectionLabel(strings.get("sheets:mushafPlayer.selectRange", fallback = "Select Range"), themeSpec)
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
            Spacer(modifier = Modifier.height(20.dp))

            SectionLabel(strings.termReciter, themeSpec)
            ReciterRow(
                selected = reciters.firstOrNull { it.rewayatId == selectedRewayatId },
                themeSpec = themeSpec,
                onClick = { showReciters = true },
            )
            Spacer(modifier = Modifier.height(28.dp))

            SectionLabel(strings.get("sheets:repeat.playSpeed", fallback = "Play speed"), themeSpec)
            SpeedChips(selected = playbackRate, themeSpec = themeSpec, onSelect = onSetPlaybackRate)
            Spacer(modifier = Modifier.height(20.dp))

            SectionLabel(strings.get("sheets:repeat.eachVerse", fallback = "Play each verse"), themeSpec)
            RepeatChips(
                selected = verseRepeat,
                themeSpec = themeSpec,
                onSelect = { verseRepeat = it },
                tagPrefix = "mushaf_verse_repeat",
            )
            Spacer(modifier = Modifier.height(20.dp))

            SectionLabel(strings.get("sheets:repeat.range", fallback = "Play the range"), themeSpec)
            RepeatChips(
                selected = rangeRepeat,
                themeSpec = themeSpec,
                onSelect = { rangeRepeat = it },
                tagPrefix = "mushaf_range_repeat",
            )
            Spacer(modifier = Modifier.height(20.dp))

            FollowAlongRow(
                checked = autoPageTurnEnabled,
                themeSpec = themeSpec,
                onToggle = onToggleAutoPageTurn,
            )
            if (hasActiveAbRepeat) {
                Spacer(modifier = Modifier.height(8.dp))
                ClearRepeatRow(themeSpec = themeSpec, onClear = onClearAbRepeat)
            }
            Spacer(modifier = Modifier.height(20.dp))
        }

        // The player takes the Hafs verses, and the picked ones where the rewayah divides them.
        val hafsRange = if (rangeStart != null && rangeEnd != null) numbering.hafsRange(rangeStart, rangeEnd) else null
        PlayFooter(
            enabled = hafsRange != null && selectedRewayatId != null,
            themeSpec = themeSpec,
            onPlay = {
                if (rangeStart != null && rangeEnd != null && hafsRange != null) {
                    val unitKeys = numbering.unitKeys(rangeStart, rangeEnd)
                    onPlayRange(hafsRange.first, hafsRange.second, verseRepeat, rangeRepeat, unitKeys)
                    onDismiss()
                }
            },
        )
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
                modifier = Modifier
                    .padding(horizontal = 20.dp)
                    .padding(bottom = if (effectiveIsTablet) 0.dp else 16.dp)
                    .height(windowDp(configuration.screenHeightDp * 0.8f))
                    .imePadding(),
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
                sheetState = sheetState,
                isTabletOverride = true,
                contentHorizontalPadding = 0.dp,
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
            scrimColor = Color.Black.copy(alpha = AdaptiveSheetMetrics.CardScrimAlpha),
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
                    .navigationBarsPadding(),
            ) {
                Box(
                    modifier = Modifier
                        .align(Alignment.CenterHorizontally)
                        .padding(top = 15.dp, bottom = 6.dp)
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
        modifier = Modifier.padding(bottom = 10.dp),
    )
}

/** A filled box of the form; [interaction] makes the whole box clickable. */
@Composable
private fun OptionsBox(
    themeSpec: ReadingThemeSpec,
    interaction: Modifier,
    verticalPadding: Dp = 14.dp,
    content: @Composable RowScope.() -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(themeSpec.text.copy(alpha = 0.06f))
            .then(interaction)
            .padding(horizontal = 16.dp, vertical = verticalPadding),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        content = content,
    )
}

@Composable
private fun ReciterRow(selected: MushafReciterOption?, themeSpec: ReadingThemeSpec, onClick: () -> Unit) {
    val strings = LocalBayaanStrings.current
    OptionsBox(
        themeSpec = themeSpec,
        interaction = Modifier
            .clickable(role = Role.Button, onClick = onClick)
            .testTag("mushaf_reciter_row"),
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = selected?.let { reciterDisplayName(strings, it) }
                    ?: strings.get("sheets:selectReciter.title", fallback = "Select Reciter"),
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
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

@Composable
private fun FollowAlongRow(checked: Boolean, themeSpec: ReadingThemeSpec, onToggle: () -> Unit) {
    val strings = LocalBayaanStrings.current
    OptionsBox(
        themeSpec = themeSpec,
        interaction = Modifier.toggleable(value = checked, role = Role.Switch, onValueChange = { onToggle() }),
        verticalPadding = 8.dp,
    ) {
        Text(
            text = strings.get("sheets:followAlong.title", fallback = "Follow Along"),
            fontSize = 14.sp,
            color = themeSpec.text,
            modifier = Modifier.weight(1f),
        )
        Switch(
            checked = checked,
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
}

@Composable
private fun ClearRepeatRow(themeSpec: ReadingThemeSpec, onClear: () -> Unit) {
    val strings = LocalBayaanStrings.current
    OptionsBox(
        themeSpec = themeSpec,
        interaction = Modifier
            .clickable(onClick = onClear)
            .testTag("mushaf_repeat_clear"),
    ) {
        Text(
            text = strings.get("sheets:repeat.title", fallback = "Repeat Settings"),
            fontSize = 14.sp,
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

/** A round choice; Compose widens its touch target to 48 dp without moving its neighbours. */
@Composable
private fun OptionChip(
    label: String,
    selected: Boolean,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Text(
        text = label,
        fontSize = 13.sp,
        fontWeight = FontWeight.SemiBold,
        color = if (selected) themeSpec.text else themeSpec.toBayaanColors().textTertiary,
        textAlign = TextAlign.Center,
        modifier = modifier
            .clip(RoundedCornerShape(20.dp))
            .background(themeSpec.text.copy(alpha = if (selected) 0.15f else 0.06f))
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 2.dp, vertical = 8.dp),
    )
}

/** The speeds share the width; a large system font makes the row scroll instead of cutting them. */
@Composable
private fun SpeedChips(selected: Float, themeSpec: ReadingThemeSpec, onSelect: (Float) -> Unit) {
    val strings = LocalBayaanStrings.current
    BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
        val speeds = PlaybackRates.verse
        val share = ((maxWidth - SPEED_CHIP_GAP * (speeds.size - 1)) / speeds.size).coerceAtLeast(0.dp)
        Row(
            modifier = Modifier.horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(SPEED_CHIP_GAP),
        ) {
            speeds.forEach { rate ->
                OptionChip(
                    label = PlaybackSpeed.label(rate, strings.language, strings),
                    selected = kotlin.math.abs(selected - rate) < 0.05f,
                    themeSpec = themeSpec,
                    onClick = { onSelect(rate) },
                    modifier = Modifier.widthIn(min = share),
                )
            }
        }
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
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(CHIP_GAP),
    ) {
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
                modifier = Modifier
                    .weight(1f)
                    .testTag("${tagPrefix}_$count"),
            )
        }
    }
}

/** Play stays in view below the scrolling form. */
@Composable
private fun PlayFooter(enabled: Boolean, themeSpec: ReadingThemeSpec, onPlay: () -> Unit) {
    val strings = LocalBayaanStrings.current
    val ink = themeSpec.text.copy(alpha = if (enabled) 1f else 0.25f)
    HorizontalDivider(thickness = Dp.Hairline, color = themeSpec.text.copy(alpha = 0.1f))
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 12.dp, bottom = 4.dp),
        contentAlignment = Alignment.Center,
    ) {
        Row(
            modifier = Modifier
                .testTag("mushaf_options_play")
                .clip(RoundedCornerShape(14.dp))
                .background(themeSpec.text.copy(alpha = if (enabled) 0.1f else 0.05f))
                .clickable(enabled = enabled, role = Role.Button, onClick = onPlay)
                .heightIn(min = 42.dp)
                .padding(horizontal = 40.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            BayaanIconImage(
                icon = BayaanIcon.Play,
                contentDescription = null,
                modifier = Modifier.size(16.dp),
                tint = ink,
                filled = true,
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
    OptionsBox(
        themeSpec = themeSpec,
        interaction = Modifier
            .clickable(role = Role.Button, onClick = onToggle)
            .testTag(tag),
    ) {
        val name: @Composable () -> Unit = {
            Text(text = label, fontSize = 14.sp, color = themeSpec.textSecondary)
        }
        val chosen: @Composable (TextAlign, Modifier) -> Unit = { align, modifier ->
            Text(
                text = verseLabel,
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                color = themeSpec.text,
                textAlign = align,
                modifier = modifier,
            )
        }
        if (LocalDensity.current.fontScale > 1.3f) {
            Column(modifier = Modifier.weight(1f)) {
                name()
                chosen(TextAlign.Start, Modifier)
            }
        } else {
            name()
            chosen(TextAlign.End, Modifier.weight(1f))
        }
        Icon(
            imageVector = if (isExpanded) BayaanMushafIcons.ChevronUp else BayaanMushafIcons.ChevronDown,
            contentDescription = null,
            tint = themeSpec.textSecondary,
            modifier = Modifier.size(16.dp),
        )
    }
    Spacer(modifier = Modifier.height(8.dp))
    if (isExpanded) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .background(themeSpec.text.copy(alpha = 0.03f)),
        ) {
            VersePicker(
                initialSurah = verse?.surah,
                selected = verse,
                numbering = numbering,
                onSurahOpened = onSurahOpened,
                themeSpec = themeSpec,
                onPick = onPick,
            )
        }
        Spacer(modifier = Modifier.height(8.dp))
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
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { surah = meta.id }
                        .padding(horizontal = 16.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = strings.formatNumber(meta.id),
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                        color = themeSpec.textSecondary,
                        modifier = Modifier
                            .widthIn(min = 32.dp)
                            .padding(end = 4.dp),
                    )
                    Text(
                        text = localizedSurahName(strings, meta.id),
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = themeSpec.text,
                        modifier = Modifier.weight(1f),
                    )
                    Icon(
                        imageVector = if (strings.isRtl) {
                            BayaanMushafIcons.ChevronLeft
                        } else {
                            BayaanMushafIcons.ChevronRight
                        },
                        contentDescription = null,
                        tint = themeSpec.textSecondary,
                        modifier = Modifier.size(14.dp),
                    )
                }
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
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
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
        contentPadding = PaddingValues(start = 6.dp, end = 6.dp, bottom = 6.dp),
    ) {
        items(verses, key = { it.ayah }) { verse ->
            // The cell is the 48 dp touch target around the 36 dp square.
            Box(
                modifier = Modifier
                    .heightIn(min = 48.dp)
                    .selectable(selected = verse == selected, role = Role.Button) { onPick(verse) }
                    .testTag("mushaf_range_ayah_${verse.ayah}"),
                contentAlignment = Alignment.Center,
            ) {
                Box(
                    modifier = Modifier
                        .widthIn(min = 36.dp)
                        .heightIn(min = 36.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(themeSpec.text.copy(alpha = if (verse == selected) 0.15f else 0.06f)),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = strings.formatNumber(verse.ayah),
                        fontSize = 13.sp,
                        fontWeight = if (verse == selected) FontWeight.Bold else FontWeight.SemiBold,
                        color = themeSpec.text,
                    )
                }
            }
        }
    }
}
