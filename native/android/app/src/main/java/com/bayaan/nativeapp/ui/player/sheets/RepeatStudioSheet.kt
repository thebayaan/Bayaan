package com.bayaan.nativeapp.ui.player.sheets

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiRepeatStudioRequest
import com.bayaan.nativeapp.core.PlaybackRates
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toFfi
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.mushaf.RangeUnitsState
import com.bayaan.nativeapp.ui.mushaf.RepeatedUnits
import com.bayaan.nativeapp.ui.mushaf.shortRewayahLabel
import com.bayaan.nativeapp.ui.mushaf.unitVerseKeyOrNull
import com.bayaan.nativeapp.ui.player.formatDigits
import com.bayaan.nativeapp.ui.player.formatText
import com.bayaan.nativeapp.ui.player.rememberRustSpeedPresets
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.math.abs

/** Copy for [RepeatStudioSheet]; defaults are the English production strings. */
@Immutable
data class RepeatStudioStrings(
    val title: String = "Repeat Settings",
    val verseRange: String = "Verse range",
    val from: String = "From",
    val to: String = "To",
    val playSpeed: String = "Play speed",
    val eachVerse: String = "Play each verse",
    val wholeRange: String = "Play the range",
    val loop: String = "Loop",
    val start: String = "Start",
    val stop: String = "Stop",
    val previousAyah: String = "Previous",
    val nextAyah: String = "Next",
)

/** Canonical Repeat Studio pass presets: `1 time`, `2 times`, `3 times`, `0` (`Loop`). */
private val RepeatStudioCountPresets: List<Int> = listOf(1, 2, 3, 0)

/** Hafs verses to repeat; [ownVerse] is the one verse of the recited rewayah they were chosen as. */
@Immutable
data class RepeatSeed(val from: Int, val to: Int, val ownVerse: VerseKey? = null)

/**
 * Verse A–B Repeat Studio sheet matching `develop-ref/components/sheets/MushafRepeatOptionsSheet.tsx`
 * & `VISUAL_SPEC_M8_M9_ANDROID.json`:
 *
 * - **ZERO duplicated Kotlin repeat state machine**: builds a typed [FfiRepeatStudioRequest] and
 *   delegates 100% of execution, pass counting, and deferred `fromAyah > 1` seek arbitration to
 *   Rust `RepeatStudioController` (or Mushaf repeat APIs when `activeChannel == MUSHAF`).
 * - Clean `32.dp` top corners ([PlayerModalSheet]) directly on `colors.background` (no white card).
 * - Subtitle formatted as `"SurahName surah:from-to"` (`MushafRepeatOptionsSheet.tsx:89-97`).
 * - Flat `From` / `To` steppers under `"Verse range"`, the speed chips in equal-weight rows
 *   (`0.5x..2x`, and `0.25x` for the reader's verses), localized `"1 time" / "2 times" / "3 times" / "Loop"` chips
 *   under `"Play each verse"` and `"Play the range"`, and sticky footer with `0.5dp` hairline divider.
 * - Verses are shown and stepped in the numbers of [rewayah], as the player's text has them. Only the
 *   request holds their Hafs verses. When that rewayah's verses cannot be read the sheet counts in Hafs and says so.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun RepeatStudioSheet(
    surahId: Int,
    currentAyah: Int,
    currentRate: Float,
    repeatStudio: RepeatStudioUiState,
    activeSource: AudioSourceKind?,
    rewayatId: String?,
    mushafRewayah: RewayahId?,
    onStart: (FfiRepeatStudioRequest, Float) -> Unit,
    onStop: () -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    reciterRewayahName: String? = null,
    language: LanguageCode = LanguageCode.EN,
    strings: RepeatStudioStrings = RepeatStudioStrings(),
    /** What the user asked to repeat; it wins over the range that is already repeating. */
    seed: RepeatSeed? = null,
    /** The rewayah of the recording; null until it is known. */
    rewayah: RewayahId? = RewayahId.HAFS,
    /** The verse being recited in [rewayah]'s own number, where the Hafs verse [currentAyah] holds several. */
    recitedVerse: VerseKey? = null,
    /** The reader's verses also play at 0.25x. The main player keeps the speed chosen here and starts at 0.5x. */
    offersQuarterSpeed: Boolean = false,
) {
    val colors = Bayaan.colors
    val i18n = LocalBayaanStrings.current
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val dismiss = rememberAnimatedSheetDismiss(sheetState, onDismiss)
    val numbering = language.numberingSystem

    val surahMeta = remember(surahId) { RustQuranMetadata.surahById(surahId) }
    val ayahCount = (surahMeta?.versesCount ?: 7).coerceAtLeast(1)
    val activeForSurah = repeatStudio.isActive && repeatStudio.surah == surahId

    val repository = LocalBayaanRepository.current
    val rangeUnits = remember(repository, rewayah) { RangeUnitsState(repository, rewayah ?: RewayahId.HAFS) }
    var isNumbered by remember(rangeUnits) { mutableStateOf(rewayah == RewayahId.HAFS) }
    LaunchedEffect(rangeUnits, surahId) {
        if (rewayah == null) return@LaunchedEffect
        rangeUnits.loadRange(setOf(surahId))
        isNumbered = true
    }
    val verseNumbers = rangeUnits.numbering
    val verses = remember(verseNumbers, surahId) {
        verseNumbers.verses(surahId).ifEmpty { listOf(VerseKey(surahId, 1)) }
    }

    /** The range the sheet opens on, in Hafs verses. */
    val openedHafs = remember(surahId, activeForSurah, seed) {
        val from = (seed?.from ?: if (activeForSurah) repeatStudio.fromAyah else currentAyah).coerceIn(1, ayahCount)
        val to = (seed?.to ?: if (activeForSurah) repeatStudio.toAyah else currentAyah).coerceIn(from, ayahCount)
        VerseKey(surahId, from) to VerseKey(surahId, to)
    }
    val openedRange = remember(verseNumbers, openedHafs, seed) {
        // The verses it was chosen as, or a running repeat was started with.
        val own = if (seed != null) {
            seed.ownVerse?.let { it to it }
        } else {
            repository?.let { RepeatedUnits.of(it, openedHafs.first, openedHafs.second) }
                ?.takeIf { activeForSurah && it.first == rewayah }
                ?.let { (_, keys) -> keys.toList().mapNotNull(::unitVerseKeyOrNull) }
                ?.takeIf { it.size == 2 }
                ?.let { it.first() to it.last() }
        }
        verseNumbers.ownRange(own, openedHafs) ?: verseNumbers.rangeHolding(openedHafs, recitedVerse.takeIf { seed == null })
    }
    var pickedRange by remember(verseNumbers, openedHafs) { mutableStateOf<Pair<VerseKey, VerseKey>?>(null) }
    val (fromVerse, toVerse) = pickedRange ?: openedRange
    val fromIndex = verses.indexOf(fromVerse).coerceAtLeast(0)
    val toIndex = verses.indexOf(toVerse).coerceAtLeast(fromIndex)
    fun pick(from: Int, to: Int) {
        pickedRange = verses[from] to verses[to]
    }
    var verseRepeatCount by remember(surahId, activeForSurah) {
        mutableIntStateOf(if (activeForSurah) repeatStudio.verseRepeatCount else 2)
    }
    var rangeRepeatCount by remember(surahId, activeForSurah) {
        mutableIntStateOf(if (activeForSurah) repeatStudio.rangeRepeatCount else 1)
    }
    val mainSpeeds = rememberRustSpeedPresets()
    val speeds = if (offersQuarterSpeed) PlaybackRates.verse else mainSpeeds
    // Eight chips make two rows of four, seven stay on one.
    val speedColumns = if (speeds.size > 7) 4 else speeds.size

    var selectedSpeed by remember(currentRate) {
        mutableFloatStateOf(if (currentRate.isNaN()) PlaybackSpeed.DEFAULT else PlaybackRates.clamp(currentRate))
    }

    // Exact MushafRepeatOptionsSheet.tsx:89-97 format: "Al-Baqarah 2:255-257" or "Al-Baqarah 2:255"
    val hafsLabel = if (isNumbered && verseNumbers.isHafsFallback) shortRewayahLabel(i18n, RewayahId.HAFS) else null
    val subtitle = remember(surahMeta, surahId, fromVerse, toVerse, language, isNumbered, hafsLabel) {
        val surahName = if (language == LanguageCode.AR) {
            surahMeta?.nameArabic ?: numbering.formatDigits(surahId)
        } else {
            surahMeta?.name ?: "Surah $surahId"
        }
        val ref = if (fromVerse == toVerse) {
            numbering.formatText("$surahId:${fromVerse.ayah}")
        } else {
            numbering.formatText("$surahId:${fromVerse.ayah}-${toVerse.ayah}")
        }
        when {
            !isNumbered -> surahName
            hafsLabel != null -> "$surahName $ref ($hafsLabel)"
            else -> "$surahName $ref"
        }
    }

    val prevDesc = i18n.get("player:a11y.previous", fallback = strings.previousAyah)
    val nextDesc = i18n.get("player:a11y.next", fallback = strings.nextAyah)

    fun repeatCountLabel(count: Int): String = if (count == 0) {
        i18n.get("sheets:repeat.loop", fallback = strings.loop)
    } else {
        i18n.plural(
            key = "sheets:repeat.times",
            count = count.toLong(),
            params = mapOf("count" to numbering.formatDigits(count)),
            fallback = if (count == 1) "1 time" else "$count times",
        )
    }

    PlayerModalSheet(
        onDismiss = onDismiss,
        modifier = modifier,
        sheetState = sheetState,
        title = i18n.get("sheets:repeat.title", fallback = strings.title),
        subtitle = subtitle,
        showHeaderDivider = false,
        bottomPadding = 20.dp,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .padding(top = 6.dp),
        ) {
            // Flat Verse range From / To steppers directly on sheet background (MushafRepeatOptionsSheet.tsx:132-216)
            SheetSectionLabel(i18n.get("sheets:repeat.verseRange", fallback = strings.verseRange))
            RepeatAyahStepperRow(
                label = i18n.get("sheets:repeat.from", fallback = strings.from),
                valueText = if (isNumbered) numbering.formatDigits(fromVerse.ayah) else "",
                canDecrement = isNumbered && fromIndex > 0,
                canIncrement = isNumbered && fromIndex < toIndex,
                onDecrement = { pick((fromIndex - 1).coerceAtLeast(0), toIndex) },
                onIncrement = { pick((fromIndex + 1).coerceAtMost(toIndex), toIndex) },
                decrementDescription = prevDesc,
                incrementDescription = nextDesc,
            )
            Spacer(Modifier.height(8.dp))
            RepeatAyahStepperRow(
                label = i18n.get("sheets:repeat.to", fallback = strings.to),
                valueText = if (isNumbered) numbering.formatDigits(toVerse.ayah) else "",
                canDecrement = isNumbered && toIndex > fromIndex,
                canIncrement = isNumbered && toIndex < verses.lastIndex,
                onDecrement = { pick(fromIndex, (toIndex - 1).coerceAtLeast(fromIndex)) },
                onIncrement = { pick(fromIndex, (toIndex + 1).coerceAtMost(verses.lastIndex)) },
                decrementDescription = prevDesc,
                incrementDescription = nextDesc,
            )

            Spacer(Modifier.height(20.dp))

            // Play speed (`MushafRepeatOptionsSheet.tsx` `SPEEDS`).
            SheetSectionLabel(i18n.get("sheets:repeat.playSpeed", fallback = strings.playSpeed))
            SheetChipGrid(items = speeds, columns = speedColumns) { preset, chipModifier ->
                SheetPillChip(
                    label = PlaybackSpeed.label(preset, language, i18n),
                    selected = abs(selectedSpeed - preset) < 0.01f,
                    onClick = { selectedSpeed = preset },
                    modifier = chipModifier,
                    height = 36.dp,
                    textSize = if (speedColumns > 4) 12f else 13f,
                    horizontalPadding = if (speedColumns > 4) 2.dp else 4.dp,
                )
            }

            Spacer(Modifier.height(20.dp))

            // Play each verse (`1 time / 2 times / 3 times / Loop`, sheets:repeat.times)
            SheetSectionLabel(i18n.get("sheets:repeat.eachVerse", fallback = strings.eachVerse))
            SheetChipGrid(items = RepeatStudioCountPresets, columns = 4) { count, chipModifier ->
                SheetPillChip(
                    label = repeatCountLabel(count),
                    selected = verseRepeatCount == count,
                    onClick = { verseRepeatCount = count },
                    modifier = chipModifier,
                    height = 36.dp,
                    textSize = 13f,
                    horizontalPadding = 4.dp,
                )
            }

            Spacer(Modifier.height(20.dp))

            // Play the range (`sheets:repeat.range`, exact MushafRepeatOptionsSheet.tsx:265)
            SheetSectionLabel(i18n.get("sheets:repeat.range", fallback = strings.wholeRange))
            SheetChipGrid(items = RepeatStudioCountPresets, columns = 4) { count, chipModifier ->
                SheetPillChip(
                    label = repeatCountLabel(count),
                    selected = rangeRepeatCount == count,
                    onClick = { rangeRepeatCount = count },
                    modifier = chipModifier,
                    height = 36.dp,
                    textSize = 13f,
                    horizontalPadding = 4.dp,
                )
            }
        }

        Spacer(Modifier.height(16.dp))

        // Sticky footer top hairline divider (`MushafRepeatOptionsSheet.tsx:401-406`, A4-V07)
        HorizontalDivider(
            thickness = 0.5.dp,
            color = colors.text(0.10f),
        )
        Spacer(Modifier.height(12.dp))

        // Sticky footer: Start (delegates to Rust RepeatStudioController / MushafPlaybackController)
        SheetPrimaryButton(
            label = i18n.get("sheets:repeat.start", fallback = strings.start),
            leadingIcon = BayaanIcon.Play,
            onClick = start@{
                if (!isNumbered) return@start
                val targetSource = when (activeSource) {
                    AudioSourceKind.MUSHAF -> AudioSourceKind.MUSHAF
                    else -> AudioSourceKind.MAIN
                }
                val (hafsFrom, hafsTo) = verseNumbers.hafsRange(fromVerse, toVerse) ?: openedHafs
                val shown = rewayah ?: RewayahId.HAFS
                val firstUnit = verseNumbers.audioUnit(shown, fromVerse)
                val lastUnit = verseNumbers.audioUnit(shown, toVerse)
                repository?.let {
                    val own = if (firstUnit != null) fromVerse.asKeyString() to toVerse.asKeyString() else null
                    RepeatedUnits.keep(it, own?.let { keys -> RepeatedUnits(shown, keys, hafsFrom, hafsTo) })
                }
                val request = FfiRepeatStudioRequest(
                    source = targetSource.toFfi(),
                    surah = surahId.coerceIn(1, 114).toUShort(),
                    fromAyah = hafsFrom.ayah.coerceIn(1, ayahCount).toUShort(),
                    toAyah = hafsTo.ayah.coerceIn(hafsFrom.ayah.coerceIn(1, ayahCount), ayahCount).toUShort(),
                    verseRepeatCount = verseRepeatCount.coerceAtLeast(0).toUInt(),
                    rangeRepeatCount = rangeRepeatCount.coerceAtLeast(0).toUInt(),
                    rewayatId = rewayatId,
                    reciterRewayahName = reciterRewayahName,
                    mushafRewayah = mushafRewayah?.toFfi(),
                    rawTimings = emptyList(),
                    seekToStart = true,
                    rangeStartUnit = firstUnit,
                    rangeEndUnit = lastUnit,
                )
                onStart(request, selectedSpeed)
                dismiss()
            },
        )

        if (repeatStudio.isActive) {
            SheetTextAction(
                label = i18n.get("reader:toolbar.stop", fallback = strings.stop),
                onClick = {
                    onStop()
                    dismiss()
                },
                destructive = true,
            )
        }
    }
}

@Composable
private fun RepeatAyahStepperRow(
    label: String,
    valueText: String,
    canDecrement: Boolean,
    canIncrement: Boolean,
    onDecrement: () -> Unit,
    onIncrement: () -> Unit,
    decrementDescription: String,
    incrementDescription: String,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = label,
            style = Bayaan.type.style(13.5f, FontWeight.SemiBold),
            color = Bayaan.colors.text,
        )
        SheetStepper(
            valueText = valueText,
            canDecrement = canDecrement,
            canIncrement = canIncrement,
            onDecrement = onDecrement,
            onIncrement = onIncrement,
            decrementDescription = decrementDescription,
            incrementDescription = incrementDescription,
            valueMinWidth = 36.dp,
        )
    }
}
