package com.bayaan.nativeapp.ui.uploads

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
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
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.collection.CollectionReciterImage
import com.bayaan.nativeapp.ui.collection.collectionSurahGlyph
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.BayaanModalSheet
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Modal presentation of `OrganizeRecitationSheet`: Material 3 bottom sheet on phones, centered
 * `560.dp` card dialog on tablets (`smallestScreenWidthDp >= 600`), matching `origin/develop`
 * `OrganizeRecitationSheet.tsx`.
 */
@Composable
fun OrganizeRecitationSheet(
    upload: UserUpload,
    repository: UploadsRepository,
    onDismiss: () -> Unit,
    onSave: (UploadOrganizeDraft) -> Unit,
    modifier: Modifier = Modifier,
    onDelete: (() -> Unit)? = null,
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    errorMessage: String? = null,
) {
    val configuration = LocalConfiguration.current
    val isTablet = AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )
    val colors = Bayaan.colors

    if (isTablet) {
        Dialog(
            onDismissRequest = onDismiss,
            properties = DialogProperties(usePlatformDefaultWidth = false),
        ) {
            Surface(
                modifier = modifier
                    .widthIn(max = 560.dp)
                    .fillMaxWidth(0.92f)
                    .padding(vertical = 24.dp),
                shape = RoundedCornerShape(20.dp),
                color = colors.background,
                border = BorderStroke(1.dp, colors.text(0.10f)),
                tonalElevation = 0.dp,
            ) {
                OrganizeRecitationContent(
                    upload = upload,
                    repository = repository,
                    onCancel = onDismiss,
                    onSave = onSave,
                    onDelete = onDelete,
                    ioDispatcher = ioDispatcher,
                    errorMessage = errorMessage,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp, vertical = 16.dp),
                )
            }
        }
    } else {
        BayaanModalSheet(
            onDismiss = onDismiss,
            modifier = modifier,
        ) {
            OrganizeRecitationContent(
                upload = upload,
                repository = repository,
                onCancel = onDismiss,
                onSave = onSave,
                onDelete = onDelete,
                ioDispatcher = ioDispatcher,
                errorMessage = errorMessage,
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}

/**
 * Self-contained form body matching `develop-ref/components/sheets/OrganizeRecitationSheet.tsx`:
 * - Strictly monochrome surface & pill controls (ZERO `#4CAF50` green tints)
 * - Strictly off-main-thread Rust catalog/rewayat lookups via [ioDispatcher]
 * - Surah vs Other pill toggle, Surah search + `SurahNames` glyph chip, compact 64dp verse-range
 *   inputs (`From`/`To` + `of N verses`), Reciter search + inline custom creation, top-level
 *   Recording (`Studio`/`Salah`) chips, unboxed centered `More Options` toggle with auto-scrolled
 *   21 Rust canonical Rewayat + 4 Styles, and red `Delete Recitation` CTA.
 */
@Composable
fun OrganizeRecitationContent(
    upload: UserUpload,
    repository: UploadsRepository,
    onCancel: () -> Unit,
    onSave: (UploadOrganizeDraft) -> Unit,
    modifier: Modifier = Modifier,
    initialMoreOptionsExpanded: Boolean = false,
    onDelete: (() -> Unit)? = null,
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    errorMessage: String? = null,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val type = Bayaan.type
    val isArabic = strings.isRtl
    val surahGlyphFont = rememberSurahNamesGlyphFontFamily()

    val initialDraft = remember(upload.id, upload.updatedAtMs) {
        UploadOrganizeDraft.fromUpload(upload)
    }

    var uploadType by remember(initialDraft) { mutableStateOf(initialDraft.uploadType) }
    var selectedSurahNumber by remember(initialDraft) { mutableStateOf(initialDraft.surahNumber) }
    var startVerseText by remember(initialDraft) {
        mutableStateOf(initialDraft.startVerse?.toString().orEmpty())
    }
    var endVerseText by remember(initialDraft) {
        mutableStateOf(initialDraft.endVerse?.toString().orEmpty())
    }
    var titleText by remember(initialDraft) { mutableStateOf(initialDraft.title) }
    var category by remember(initialDraft) { mutableStateOf(initialDraft.category) }

    var selectedReciterId by remember(initialDraft) { mutableStateOf(initialDraft.reciterId) }
    var selectedCustomReciterId by remember(initialDraft) { mutableStateOf(initialDraft.customReciterId) }
    var newCustomReciterName by remember(initialDraft) { mutableStateOf(initialDraft.newCustomReciterName) }

    var selectedRewayah by remember(initialDraft) {
        mutableStateOf<String?>(initialDraft.rewayah ?: DEFAULT_UPLOAD_REWAYAH)
    }
    var selectedStyle by remember(initialDraft) {
        mutableStateOf<String?>(initialDraft.style ?: DEFAULT_UPLOAD_STYLE)
    }
    var selectedRecordingType by remember(initialDraft) { mutableStateOf(initialDraft.recordingType) }

    var surahSearchQuery by remember(upload.id) { mutableStateOf("") }
    var reciterSearchQuery by remember(upload.id) { mutableStateOf("") }

    var moreOptionsExpanded by remember(upload.id) {
        mutableStateOf(
            initialMoreOptionsExpanded ||
                (upload.rewayah != null && upload.rewayah != DEFAULT_UPLOAD_REWAYAH) ||
                (upload.style != null && upload.style != DEFAULT_UPLOAD_STYLE),
        )
    }

    // All Rust SQLite/FFI lookups run strictly off Main via [ioDispatcher]
    var selectedSurah by remember(upload.id) { mutableStateOf<SurahMeta?>(null) }
    var surahResults by remember(upload.id) { mutableStateOf<List<SurahMeta>>(emptyList()) }
    var customReciters by remember(upload.id) { mutableStateOf<List<CustomReciter>>(emptyList()) }
    var catalogReciterResults by remember(upload.id) { mutableStateOf<List<CatalogReciterSummary>>(emptyList()) }
    var rewayatOptions by remember(repository) { mutableStateOf<List<UploadRewayahOption>>(emptyList()) }
    var selectedCatalogReciter by remember(upload.id) { mutableStateOf<CatalogReciterSummary?>(null) }

    LaunchedEffect(repository, upload.id) {
        val (customs, rewayat) = withContext(ioDispatcher) {
            runCatching { repository.listCustomReciters() }.getOrDefault(emptyList()) to
                runCatching { repository.canonicalRewayatOptions() }.getOrDefault(emptyList())
        }
        customReciters = customs
        rewayatOptions = rewayat
    }

    LaunchedEffect(repository, selectedSurahNumber) {
        selectedSurah = selectedSurahNumber?.let { num ->
            withContext(ioDispatcher) { runCatching { repository.surahById(num) }.getOrNull() }
        }
    }

    LaunchedEffect(repository, selectedSurahNumber, surahSearchQuery) {
        surahResults = if (selectedSurahNumber != null) {
            emptyList()
        } else {
            withContext(ioDispatcher) {
                runCatching { repository.searchSurahs(surahSearchQuery).take(12) }.getOrDefault(emptyList())
            }
        }
    }

    LaunchedEffect(repository, selectedReciterId) {
        selectedCatalogReciter = selectedReciterId?.let { id ->
            withContext(ioDispatcher) { runCatching { repository.catalogReciterById(id) }.getOrNull() }
        }
    }

    val selectedCustomReciter: CustomReciter? = remember(selectedCustomReciterId, customReciters) {
        selectedCustomReciterId?.let { cid -> customReciters.firstOrNull { it.id == cid } }
    }
    val hasSelectedReciter = !newCustomReciterName.isNullOrBlank() ||
        selectedCustomReciter != null ||
        selectedCatalogReciter != null ||
        !selectedReciterId.isNullOrBlank()

    LaunchedEffect(repository, hasSelectedReciter, reciterSearchQuery, isArabic) {
        catalogReciterResults = if (hasSelectedReciter || reciterSearchQuery.isBlank()) {
            emptyList()
        } else {
            withContext(ioDispatcher) {
                runCatching { repository.searchCatalogReciters(reciterSearchQuery, isArabic).take(10) }
                    .getOrDefault(emptyList())
            }
        }
    }

    val filteredCustomReciters: List<CustomReciter> = remember(customReciters, reciterSearchQuery, hasSelectedReciter) {
        if (hasSelectedReciter || reciterSearchQuery.isBlank()) {
            emptyList()
        } else {
            val q = reciterSearchQuery.trim()
            customReciters.filter { it.name.contains(q, ignoreCase = true) }
        }
    }

    val parsedStart = startVerseText.trim().toIntOrNull()
    val parsedEnd = endVerseText.trim().toIntOrNull()
    val maxVerses = selectedSurah?.versesCount ?: 286
    val startValid = startVerseText.isBlank() || (parsedStart != null && parsedStart in 1..maxVerses)
    val endValid = endVerseText.isBlank() ||
        (parsedEnd != null && parsedEnd in 1..maxVerses && (parsedStart == null || parsedEnd >= parsedStart))

    val currentDraft = UploadOrganizeDraft(
        uploadType = uploadType,
        surahNumber = if (uploadType == UploadType.SURAH) selectedSurahNumber else null,
        startVerse = if (uploadType == UploadType.SURAH) parsedStart else null,
        endVerse = if (uploadType == UploadType.SURAH) parsedEnd else null,
        title = if (uploadType == UploadType.OTHER) titleText.trim() else "",
        category = if (uploadType == UploadType.OTHER) category else null,
        reciterId = selectedReciterId,
        customReciterId = selectedCustomReciterId,
        newCustomReciterName = newCustomReciterName,
        rewayah = if (uploadType == UploadType.SURAH) selectedRewayah else null,
        style = if (uploadType == UploadType.SURAH) selectedStyle else null,
        recordingType = selectedRecordingType,
    )
    // As in React Native, partial tags can be saved and an upload can go back to untagged.
    val hasChanges = currentDraft != initialDraft
    val canSave = hasChanges && (uploadType != UploadType.SURAH || (startValid && endValid))

    val rewayahRowState = rememberLazyListState()
    LaunchedEffect(rewayatOptions, selectedRewayah, moreOptionsExpanded) {
        if (moreOptionsExpanded && rewayatOptions.isNotEmpty() && !selectedRewayah.isNullOrBlank()) {
            val targetIdx = rewayatOptions.indexOfFirst { opt ->
                selectedRewayah.equals(opt.canonicalApiName, ignoreCase = true) ||
                    selectedRewayah.equals(opt.displayNameEn, ignoreCase = true) ||
                    selectedRewayah.equals(opt.id, ignoreCase = true)
            }
            if (targetIdx >= 0) {
                rewayahRowState.scrollToItem(targetIdx)
            }
        }
    }

    Column(
        modifier = modifier.verticalScroll(rememberScrollState()),
    ) {
        // Header: Cancel | Edit Details | Save + 1dp hairline divider (`OrganizeRecitationSheet.tsx`)
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(bottom = 12.dp),
        ) {
            Text(
                text = strings.get("common:actions.cancel", "Cancel"),
                style = type.style(15f, FontWeight.Medium),
                color = colors.textSecondary,
                textAlign = TextAlign.Start,
                modifier = Modifier
                    .align(Alignment.CenterStart)
                    .widthIn(min = 60.dp)
                    .clickable(role = Role.Button, onClick = onCancel)
                    .padding(vertical = 4.dp),
            )
            Text(
                text = strings.get("sheets:options.editDetails", "Edit Details"),
                style = type.style(18f, FontWeight.Bold),
                color = colors.text,
                textAlign = TextAlign.Center,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier
                    .align(Alignment.Center)
                    .padding(horizontal = 68.dp),
            )
            Text(
                text = strings.get("common:actions.save", "Save"),
                style = type.style(15f, FontWeight.SemiBold),
                color = colors.text,
                textAlign = TextAlign.End,
                modifier = Modifier
                    .align(Alignment.CenterEnd)
                    .widthIn(min = 60.dp)
                    .alpha(if (canSave) 1f else 0.4f)
                    .clickable(enabled = canSave, role = Role.Button) {
                        onSave(currentDraft)
                    }
                    .padding(vertical = 4.dp),
            )
        }
        HorizontalDivider(color = colors.text(0.06f), thickness = 1.dp)

        if (errorMessage != null) {
            Text(
                text = errorMessage,
                style = type.style(13f, FontWeight.Medium),
                color = colors.error,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 12.dp)
                    .semantics { liveRegion = LiveRegionMode.Polite },
            )
        }

        // Flat borderless File Info row with neutral 36dp circle + Feather music icon + bottom divider
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(36.dp)
                    .clip(CircleShape)
                    .background(colors.text(0.06f)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = FeatherMusicIcon,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(16.dp),
                )
            }
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = upload.originalFilename,
                    style = type.style(14f, FontWeight.SemiBold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = formatUploadDuration(upload.durationMs, strings),
                    style = type.style(12f, FontWeight.Normal),
                    color = colors.textSecondary,
                )
            }
        }
        HorizontalDivider(color = colors.text(0.06f), thickness = 1.dp)

        Spacer(Modifier.height(16.dp))

        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            // Type Pill Chips: Surah vs Other (`sheets:uploads.categories.other`)
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OrganizeSectionLabel(
                    text = strings.get("sheets:organize.type", "Type"),
                    allowsLetterSpacing = strings.allowsLetterSpacing,
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OrganizePillChip(
                        label = strings.get("sheets:organize.surah", "Surah"),
                        selected = uploadType == UploadType.SURAH,
                        onClick = {
                            uploadType = if (uploadType == UploadType.SURAH) null else UploadType.SURAH
                        },
                    )
                    OrganizePillChip(
                        label = strings.get("sheets:uploads.categories.other", "Other"),
                        selected = uploadType == UploadType.OTHER,
                        onClick = {
                            uploadType = if (uploadType == UploadType.OTHER) null else UploadType.OTHER
                        },
                    )
                }
            }

            if (uploadType == UploadType.SURAH) {
                // Surah Section
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OrganizeSectionLabel(
                        text = strings.get("sheets:organize.surah", "Surah"),
                        allowsLetterSpacing = strings.allowsLetterSpacing,
                    )
                    val surah = selectedSurah
                    if (surah != null) {
                        val glyph = remember(surah.id) { collectionSurahGlyph(surah.id) }
                        val primaryName = if (isArabic) surah.nameArabic.ifBlank { surah.name } else surah.name
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Row(
                                modifier = Modifier
                                    .weight(1f)
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(colors.text(0.08f))
                                    .padding(horizontal = 14.dp, vertical = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Text(
                                    text = "${strings.formatNumber(surah.id)}. $primaryName",
                                    style = type.style(14f, FontWeight.SemiBold),
                                    color = colors.text,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f),
                                )
                                if (glyph.isNotEmpty()) {
                                    Text(
                                        text = glyph,
                                        fontFamily = surahGlyphFont,
                                        fontSize = 20.sp,
                                        color = colors.text,
                                        maxLines = 1,
                                    )
                                }
                            }
                            Box(
                                modifier = Modifier
                                    .size(32.dp)
                                    .clip(CircleShape)
                                    .clickable(role = Role.Button) {
                                        selectedSurahNumber = null
                                        startVerseText = ""
                                        endVerseText = ""
                                    },
                                contentAlignment = Alignment.Center,
                            ) {
                                BayaanIconImage(
                                    icon = BayaanIcon.Close,
                                    contentDescription = strings.get("common:actions.clear", "Clear"),
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(16.dp),
                                )
                            }
                        }
                    } else {
                        OrganizeFlatInput(
                            value = surahSearchQuery,
                            onValueChange = { surahSearchQuery = it },
                            placeholder = strings.get("sheets:organize.searchSurahs", "Search surahs..."),
                            modifier = Modifier.fillMaxWidth(),
                        )
                        if (surahResults.isNotEmpty()) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(colors.text(0.04f))
                                    .padding(4.dp),
                                verticalArrangement = Arrangement.spacedBy(2.dp),
                            ) {
                                for (item in surahResults) {
                                    val glyph = remember(item.id) { collectionSurahGlyph(item.id) }
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clip(RoundedCornerShape(8.dp))
                                            .clickable(role = Role.Button) {
                                                selectedSurahNumber = item.id
                                                startVerseText = ""
                                                endVerseText = ""
                                                surahSearchQuery = ""
                                            }
                                            .padding(horizontal = 10.dp, vertical = 9.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                    ) {
                                        Text(
                                            text = "${strings.formatNumber(item.id)}. ${if (isArabic) item.nameArabic else item.name}",
                                            style = type.style(14f, FontWeight.Medium),
                                            color = colors.text,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.weight(1f),
                                        )
                                        if (!isArabic && glyph.isNotEmpty()) {
                                            Text(
                                                text = glyph,
                                                fontFamily = surahGlyphFont,
                                                fontSize = 18.sp,
                                                color = colors.textSecondary,
                                                maxLines = 1,
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Compact Verse Range (`[From] - [To]  of N verses`)
                val activeSurah = selectedSurah
                if (activeSurah != null) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        OrganizeSubLabel(
                            text = strings.get("sheets:organize.verseRangeOptional", "Verse range (optional)"),
                        )
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            OrganizeVerseBoxInput(
                                value = startVerseText,
                                onValueChange = { startVerseText = it.filter(Char::isDigit) },
                                placeholder = strings.get("sheets:repeat.from", "From"),
                                isError = !startValid,
                            )
                            Text(
                                text = "-",
                                style = type.style(15f, FontWeight.Medium),
                                color = colors.textSecondary,
                            )
                            OrganizeVerseBoxInput(
                                value = endVerseText,
                                onValueChange = { endVerseText = it.filter(Char::isDigit) },
                                placeholder = strings.get("sheets:repeat.to", "To"),
                                isError = !endValid,
                            )
                            Spacer(Modifier.width(4.dp))
                            Text(
                                text = strings.plural(
                                    key = "sheets:organize.ofVerses",
                                    count = activeSurah.versesCount.toLong(),
                                    params = mapOf("count" to strings.formatNumber(activeSurah.versesCount)),
                                ),
                                style = type.style(12f, FontWeight.Normal),
                                color = colors.textSecondary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
            } else if (uploadType == UploadType.OTHER) {
                // Custom Title Input
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OrganizeSectionLabel(
                        text = strings.get("sheets:organize.title", "Title"),
                        allowsLetterSpacing = strings.allowsLetterSpacing,
                    )
                    OrganizeFlatInput(
                        value = titleText,
                        onValueChange = { titleText = capUploadTitle(it) },
                        placeholder = strings.get("sheets:organize.titlePlaceholder", "e.g., Morning Adhkar"),
                        modifier = Modifier.fillMaxWidth(),
                    )
                }

                // Category Pill Row (`Dua`, `Lecture`, `Tafsir`, `Other`)
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OrganizeSectionLabel(
                        text = strings.get("sheets:organize.category", "Category"),
                        allowsLetterSpacing = strings.allowsLetterSpacing,
                    )
                    LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        items(UploadCategory.entries, key = { it.name }) { cat ->
                            OrganizePillChip(
                                label = strings.get(cat.sheetLabelKey, cat.name),
                                selected = category == cat,
                                onClick = { category = if (category == cat) null else cat },
                            )
                        }
                    }
                }
            }

            // Reciter Section
            if (uploadType != null) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OrganizeSectionLabel(
                        text = strings.get("common:terms.reciter", "Reciter"),
                        allowsLetterSpacing = strings.allowsLetterSpacing,
                    )

                    val resolvedReciterDisplay = when {
                        !newCustomReciterName.isNullOrBlank() -> newCustomReciterName!!
                        selectedCustomReciter != null -> selectedCustomReciter.name
                        selectedCatalogReciter != null -> selectedCatalogReciter!!.localizedName(isArabic)
                        else -> null
                    }

                    if (resolvedReciterDisplay != null) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Row(
                                modifier = Modifier
                                    .weight(1f)
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(colors.text(0.08f))
                                    .padding(horizontal = 14.dp, vertical = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                if (selectedCatalogReciter != null) {
                                    CollectionReciterImage(
                                        imageUrl = selectedCatalogReciter?.imageUrl,
                                        contentDescription = resolvedReciterDisplay,
                                        size = 28.dp,
                                        cornerRadius = 14.dp,
                                        iconSize = 14.dp,
                                        reciterLookupName = selectedCatalogReciter?.name,
                                    )
                                }
                                Text(
                                    text = resolvedReciterDisplay,
                                    style = type.style(14f, FontWeight.SemiBold),
                                    color = colors.text,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f),
                                )
                            }
                            Box(
                                modifier = Modifier
                                    .size(32.dp)
                                    .clip(CircleShape)
                                    .clickable(role = Role.Button) {
                                        selectedReciterId = null
                                        selectedCustomReciterId = null
                                        newCustomReciterName = null
                                        reciterSearchQuery = ""
                                    },
                                contentAlignment = Alignment.Center,
                            ) {
                                BayaanIconImage(
                                    icon = BayaanIcon.Close,
                                    contentDescription = strings.get("common:actions.clear", "Clear"),
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(16.dp),
                                )
                            }
                        }
                    } else {
                        OrganizeFlatInput(
                            value = reciterSearchQuery,
                            onValueChange = { reciterSearchQuery = it },
                            placeholder = strings.get("sheets:organize.searchReciters", "Search reciters..."),
                            modifier = Modifier.fillMaxWidth(),
                        )

                        val trimmedReciterQuery = reciterSearchQuery.trim()
                        val exactExists = trimmedReciterQuery.isNotEmpty() && (
                            filteredCustomReciters.any { it.name.equals(trimmedReciterQuery, ignoreCase = true) } ||
                                catalogReciterResults.any {
                                    it.name.equals(trimmedReciterQuery, ignoreCase = true) ||
                                        it.nameArabic.equals(trimmedReciterQuery, ignoreCase = true)
                                }
                            )

                        if (trimmedReciterQuery.isNotEmpty()) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(colors.text(0.04f))
                                    .padding(4.dp),
                                verticalArrangement = Arrangement.spacedBy(2.dp),
                            ) {
                                if (!exactExists) {
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clip(RoundedCornerShape(8.dp))
                                            .background(colors.text(0.06f))
                                            .clickable(role = Role.Button) {
                                                selectedReciterId = null
                                                selectedCustomReciterId = null
                                                newCustomReciterName = trimmedReciterQuery
                                                reciterSearchQuery = ""
                                            }
                                            .padding(horizontal = 10.dp, vertical = 10.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    ) {
                                        BayaanIconImage(
                                            icon = BayaanIcon.Plus,
                                            contentDescription = null,
                                            tint = colors.text,
                                            modifier = Modifier.size(16.dp),
                                        )
                                        Text(
                                            text = strings.format(
                                                key = "sheets:organize.createReciter",
                                                params = mapOf("name" to trimmedReciterQuery),
                                                fallback = "Create \"$trimmedReciterQuery\"",
                                            ),
                                            style = type.style(14f, FontWeight.SemiBold),
                                            color = colors.text,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                    }
                                }

                                for (custom in filteredCustomReciters) {
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clip(RoundedCornerShape(8.dp))
                                            .clickable(role = Role.Button) {
                                                selectedReciterId = null
                                                selectedCustomReciterId = custom.id
                                                newCustomReciterName = null
                                                reciterSearchQuery = ""
                                            }
                                            .padding(horizontal = 10.dp, vertical = 8.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                                    ) {
                                        CollectionReciterImage(
                                            imageUrl = custom.imageUri,
                                            contentDescription = custom.name,
                                            size = 30.dp,
                                            cornerRadius = 15.dp,
                                            iconSize = 14.dp,
                                        )
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(
                                                text = custom.name,
                                                style = type.style(14f, FontWeight.Medium),
                                                color = colors.text,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                            Text(
                                                text = strings.get("sheets:organize.customReciter", "Custom reciter"),
                                                style = type.style(11f, FontWeight.Normal),
                                                color = colors.textSecondary,
                                            )
                                        }
                                    }
                                }

                                for (reciter in catalogReciterResults) {
                                    val label = reciter.localizedName(isArabic)
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clip(RoundedCornerShape(8.dp))
                                            .clickable(role = Role.Button) {
                                                selectedReciterId = reciter.id
                                                selectedCustomReciterId = null
                                                newCustomReciterName = null
                                                reciterSearchQuery = ""
                                            }
                                            .padding(horizontal = 10.dp, vertical = 8.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                                    ) {
                                        CollectionReciterImage(
                                            imageUrl = reciter.imageUrl,
                                            contentDescription = label,
                                            size = 30.dp,
                                            cornerRadius = 15.dp,
                                            iconSize = 14.dp,
                                            reciterLookupName = reciter.name,
                                        )
                                        Text(
                                            text = label,
                                            style = type.style(14f, FontWeight.Medium),
                                            color = colors.text,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.weight(1f),
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Unboxed centered `More Options` toggle (`OrganizeRecitationSheet.tsx:887-962`)
            // directly below Reciter, housing normal-case `Rewayah` + `Style` picklists
            if (uploadType == UploadType.SURAH) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .clickable(role = Role.Button) { moreOptionsExpanded = !moreOptionsExpanded }
                        .padding(vertical = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = strings.get("sheets:organize.moreOptions", "More Options"),
                        style = type.style(13f, FontWeight.Medium),
                        color = colors.textSecondary,
                    )
                    Icon(
                        imageVector = if (moreOptionsExpanded) {
                            BayaanMushafIcons.ChevronUp
                        } else {
                            BayaanMushafIcons.ChevronDown
                        },
                        contentDescription = null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(16.dp),
                    )
                }

                AnimatedVisibility(visible = moreOptionsExpanded) {
                    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                        if (rewayatOptions.isNotEmpty()) {
                            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                OrganizeSubLabel(
                                    text = strings.get("sheets:organize.rewayah", "Rewayah"),
                                )
                                LazyRow(
                                    state = rewayahRowState,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    contentPadding = PaddingValues(end = 4.dp),
                                ) {
                                    items(rewayatOptions, key = { it.id }) { option ->
                                        val isSelected = selectedRewayah.equals(option.canonicalApiName, ignoreCase = true) ||
                                            selectedRewayah.equals(option.displayNameEn, ignoreCase = true) ||
                                            selectedRewayah.equals(option.id, ignoreCase = true)
                                        OrganizePillChip(
                                            label = option.localizedLabel(isArabic),
                                            selected = isSelected,
                                            onClick = { selectedRewayah = option.canonicalApiName },
                                        )
                                    }
                                }
                            }
                        }

                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            OrganizeSubLabel(
                                text = strings.get("sheets:organize.style", "Style"),
                            )
                            LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                items(UploadRecitationStyle.entries, key = { it.id }) { styleOption ->
                                    val isSelected = selectedStyle.equals(styleOption.id, ignoreCase = true)
                                    OrganizePillChip(
                                        label = strings.get(styleOption.i18nKey, styleOption.id),
                                        selected = isSelected,
                                        onClick = { selectedStyle = styleOption.id },
                                    )
                                }
                            }
                        }
                    }
                }
            }

            // Recording Section (`Studio` / `Salah`), surah uploads only, below `More Options`
            // and directly above `Delete Recitation` (`OrganizeRecitationSheet.tsx:966-994`)
            if (uploadType == UploadType.SURAH) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OrganizeSectionLabel(
                        text = strings.get("sheets:organize.recording", "Recording"),
                        allowsLetterSpacing = strings.allowsLetterSpacing,
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        for (recType in UploadRecordingType.entries) {
                            val isSelected = selectedRecordingType == recType
                            OrganizePillChip(
                                label = strings.get(recType.optionKey, recType.name),
                                selected = isSelected,
                                onClick = {
                                    selectedRecordingType = if (isSelected) null else recType
                                },
                            )
                        }
                    }
                }
            }

            // Bottom Red "Delete Recitation" CTA (`OrganizeRecitationSheet.tsx:deleteButton`)
            if (onDelete != null) {
                val deleteRed = Color(0xFFEF4444)
                val deleteShape = RoundedCornerShape(12.dp)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 4.dp)
                        .clip(deleteShape)
                        .background(deleteRed.copy(alpha = 0.08f), deleteShape)
                        .clickable(role = Role.Button, onClick = onDelete)
                        .padding(vertical = 14.dp, horizontal = 16.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(
                        imageVector = FeatherMinusCircleIcon,
                        contentDescription = null,
                        tint = deleteRed,
                        modifier = Modifier.size(16.dp),
                    )
                    Text(
                        text = strings.get("sheets:uploads.deleteTitle", "Delete Recitation"),
                        style = type.style(14f, FontWeight.SemiBold),
                        color = deleteRed,
                    )
                }
            }

            Spacer(Modifier.height(4.dp))
        }
    }
}

@Composable
private fun OrganizeSectionLabel(
    text: String,
    allowsLetterSpacing: Boolean,
) {
    Text(
        text = if (allowsLetterSpacing) text.uppercase() else text,
        style = Bayaan.type.style(
            13f,
            FontWeight.SemiBold,
            letterSpacing = if (allowsLetterSpacing) 0.5.sp else 0.sp,
        ),
        color = Bayaan.colors.textSecondary,
    )
}

@Composable
private fun OrganizeSubLabel(text: String) {
    Text(
        text = text,
        style = Bayaan.type.style(12f, FontWeight.Medium),
        color = Bayaan.colors.textSecondary,
    )
}

@Composable
private fun OrganizePillChip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(20.dp)
    val bg = if (selected) colors.text(0.12f) else colors.text(0.06f)
    val borderColor = if (selected) colors.text(0.20f) else Color.Transparent
    val fg = if (selected) colors.text else colors.textSecondary
    Box(
        modifier = modifier
            .heightIn(min = 34.dp)
            .clip(shape)
            .background(bg, shape)
            .then(
                if (selected) Modifier.border(1.dp, borderColor, shape) else Modifier,
            )
            .clickable(role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = type.style(14f, if (selected) FontWeight.SemiBold else FontWeight.Medium),
            color = fg,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun OrganizeFlatInput(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(10.dp)
    Box(
        modifier = modifier
            .clip(shape)
            .background(colors.text(0.06f), shape)
            .padding(horizontal = 12.dp, vertical = 11.dp),
        contentAlignment = Alignment.CenterStart,
    ) {
        if (value.isEmpty()) {
            Text(
                text = placeholder,
                style = type.style(14f, FontWeight.Normal),
                color = colors.textSecondary.copy(alpha = 0.65f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            singleLine = true,
            textStyle = type.style(14f, FontWeight.Normal).copy(color = colors.text),
            cursorBrush = SolidColor(colors.text),
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

@Composable
private fun OrganizeVerseBoxInput(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    isError: Boolean,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(10.dp)
    Box(
        modifier = Modifier
            .width(64.dp)
            .clip(shape)
            .background(colors.text(0.06f), shape)
            .then(
                if (isError) Modifier.border(1.dp, colors.error, shape) else Modifier,
            )
            .padding(horizontal = 8.dp, vertical = 10.dp),
        contentAlignment = Alignment.Center,
    ) {
        if (value.isEmpty()) {
            Text(
                text = placeholder,
                style = type.style(13.5f, FontWeight.Normal),
                color = colors.textSecondary.copy(alpha = 0.65f),
                textAlign = TextAlign.Center,
                maxLines = 1,
            )
        }
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            textStyle = type.style(14f, FontWeight.Medium).copy(
                color = colors.text,
                textAlign = TextAlign.Center,
            ),
            cursorBrush = SolidColor(colors.text),
            modifier = Modifier.fillMaxWidth(),
        )
    }
}
