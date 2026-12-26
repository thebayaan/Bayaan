package com.bayaan.nativeapp.ui.reciters

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected as semanticsSelected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAvailableRewayatChip
import com.bayaan.core.ffi.FfiBrowseRecitersFilter
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiQiraatTeacherInfo
import com.bayaan.core.ffi.FfiReciterBrowseSortMode
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanPlural
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.LoadingIndicator
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.fieldPlaceholder
import com.bayaan.nativeapp.ui.components.reciterCardColumns
import com.bayaan.nativeapp.ui.components.tabletPageMarginDp
import com.bayaan.nativeapp.ui.components.textFieldLabel
import com.bayaan.nativeapp.ui.search.withCancellableFfi
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.resolveBayaanEngine
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.surahs.toAppSurahMeta
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.inWindowDp
import com.bayaan.nativeapp.ui.theme.windowDp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val RECITERS_TABLET_MIN_DP = 600
private const val RECITERS_EXPANDED_MIN_DP = 900

/**
 * The stream that plays [surahId] when the user picks [reciter] for it (`BrowseReciters.tsx`):
 * the one the active filter [matched], then the one saved for the reciter, then the first that
 * has the surah. Null when the reciter has not recorded it.
 */
internal fun pickStreamForSurah(
    reciter: FfiCatalogReciter,
    matched: FfiCatalogRewayahStream?,
    savedRewayatId: String?,
    surahId: Int,
): FfiCatalogRewayahStream? =
    pickRewayatStream(reciter.rewayat, listOf(matched?.id, savedRewayatId), surahId)

/** Keeps the filter sheet's choices while the screen is off the back stack's top. */
internal val ReciterAdvancedFiltersSaver: Saver<ReciterAdvancedFilters, Any> =
    listSaver<ReciterAdvancedFilters, Any>(
        save = { listOf(ArrayList(it.styles), ArrayList(it.rewayatKeys), it.sortBy.name) },
        restore = { saved ->
            ReciterAdvancedFilters(
                styles = (saved[0] as List<*>).filterIsInstance<String>().toSet(),
                rewayatKeys = (saved[1] as List<*>).filterIsInstance<String>().toSet(),
                sortBy = FfiReciterBrowseSortMode.entries.firstOrNull { it.name == saved[2] }
                    ?: ReciterAdvancedFilters().sortBy,
            )
        },
    )

/** Identifies what the user asked to see: it differs exactly when the query or a filter does. */
private fun reciterFilterKey(filter: FfiBrowseRecitersFilter): String =
    listOf(
        filter.surahId?.toString().orEmpty(),
        filter.query.orEmpty(),
        filter.teacher.orEmpty(),
        filter.student.orEmpty(),
        filter.styles.sorted().joinToString(","),
        filter.rewayatChipKeys.sorted().joinToString(","),
        filter.sortBy.name,
    ).joinToString("\u001F")

/**
 * Production Browse Reciters screen matching `develop-ref/components/browse/BrowseReciters.tsx`
 * (`B-04`, `M-02`, `A5B-V01`, `A5B-V02`, `A5B-V05`, `A5B-V06`, `A5B-V13`):
 * - Android `Header.tsx`: `56dp` bar, auto-mirrored `24dp` `arrow-left` (when `onBack != null`),
 *   centered `18sp SemiBold` `"Browse All"` title, unfiltered count hidden on phone.
 * - Search bar (`40dp`, `text@4%` fill, `text@6%` border, `16dp` Feather search, `16sp Medium`)
 *   + `44×44dp` vertical `FeatherSliders` Filter button — NO unauthorized Favorite Star button!
 * - Canonical 10 Qira'at teacher -> student chip bar strictly from Rust (`text@10%`/`text@20%`
 *   active, `text@4%`/`text@6%` inactive, `16dp` radius), with `initialStudent`-only resolution
 *   to canonical `(teacher, student)` via Rust (`B-04`).
 * - Symmetric `10dp` phone grid padding & `10dp` gaps (NO unauthorized `AZJumpRail`, `A5B-V06`).
 * - Deterministic `FfiCancellationToken.close()` cleanup and filtered `rewayatId` forwarding (`M-02`).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun RecitersScreen(
    repository: BayaanRepository,
    onOpenReciter: (String) -> Unit,
    modifier: Modifier = Modifier,
    surahId: Int? = null,
    title: String? = null,
    initialTeacher: String? = null,
    initialStudent: String? = null,
    onBack: (() -> Unit)? = null,
    onPickReciterForSurah: ((FfiCatalogReciter, FfiCatalogRewayahStream) -> Unit)? = null,
    onOpenReciterWithRewayah: ((reciterId: String, rewayatId: String?) -> Unit)? = null,
    headerBanner: (@Composable () -> Unit)? = null,
    engine: BayaanEngine? = null,
) {
    val context = LocalContext.current
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val bottomChromePadding = LocalFloatingChromeBottomPadding.current
    val scope = rememberCoroutineScope()
    val lifecycleOwner = LocalLifecycleOwner.current
    var pickJob by remember { mutableStateOf<Job?>(null) }

    val isHydrated by repository.isHydrated.collectAsStateWithLifecycle()
    // A downloaded catalogue changes the list without changing isHydrated.
    var catalogRevision by remember { mutableIntStateOf(0) }
    LaunchedEffect(repository) {
        repository.engineEvents.collect { if (it is FfiEngineEvent.CatalogUpdated) catalogRevision += 1 }
    }

    var searchQuery by rememberSaveable { mutableStateOf("") }
    var selectedTeacher by rememberSaveable { mutableStateOf(initialTeacher) }
    var selectedStudent by rememberSaveable { mutableStateOf(initialStudent) }
    // R2-m2: Persist initialFilterApplied via rememberSaveable so deep-link seed arguments are
    // applied strictly once per destination instance and never overwrite user-cleared filters.
    var initialFilterApplied by rememberSaveable(initialTeacher, initialStudent) {
        mutableStateOf(initialStudent.isNullOrBlank() || !initialTeacher.isNullOrBlank())
    }
    var advancedFilters by rememberSaveable(stateSaver = ReciterAdvancedFiltersSaver) {
        mutableStateOf(ReciterAdvancedFilters())
    }
    var filterModalOpen by remember { mutableStateOf(false) }

    var reciters by remember { mutableStateOf<List<FfiCatalogReciter>>(emptyList()) }
    var loaded by remember { mutableStateOf(false) }
    var favoriteIds by remember { mutableStateOf<Set<String>>(emptySet()) }
    var teachers by remember { mutableStateOf<List<FfiQiraatTeacherInfo>>(emptyList()) }
    var studentsForSelectedTeacher by remember { mutableStateOf<List<Pair<String, String>>>(emptyList()) }
    var availableRewayat by remember { mutableStateOf<List<FfiAvailableRewayatChip>>(emptyList()) }
    var surahTitleName by remember { mutableStateOf<String?>(null) }
    val gridState = rememberLazyGridState()
    // The filter behind the results last shown; saved so returning to the screen keeps its place.
    var appliedFilterKey by rememberSaveable { mutableStateOf<String?>(null) }
    val focusManager = LocalFocusManager.current
    // Scrolling the results puts the keyboard away.
    LaunchedEffect(gridState) {
        snapshotFlow { gridState.isScrollInProgress }.collect { if (it) focusManager.clearFocus() }
    }

    // B-04 & R2-m2: Resolve initialStudent-only navigation strictly once to canonical (teacher, student) in Rust
    LaunchedEffect(resolvedEngine, initialTeacher, initialStudent, initialFilterApplied) {
        if (initialFilterApplied) return@LaunchedEffect
        val rawStudent = initialStudent?.trim()?.takeIf { it.isNotEmpty() }
        if (rawStudent == null || !initialTeacher.isNullOrBlank()) {
            initialFilterApplied = true
            return@LaunchedEffect
        }
        val eng = resolvedEngine
        if (eng == null) {
            initialFilterApplied = true
            return@LaunchedEffect
        }
        withContext(Dispatchers.Main.immediate) {
            val resolvedPair = withContext(Dispatchers.IO) {
                val canonical = runCatching { eng.resolveRewayatInput(rawStudent) }.getOrNull()
                if (canonical != null && canonical.teacher.isNotBlank()) {
                    canonical.teacher to canonical.student.ifBlank { rawStudent }
                } else {
                    val ts = runCatching { eng.resolveRewayatTeacherStudent(rawStudent) }.getOrNull()
                    if (ts != null && ts.teacher.isNotBlank()) {
                        ts.teacher to ts.student.ifBlank { rawStudent }
                    } else {
                        val allTeachers = runCatching { eng.qiraatTeachers() }.getOrDefault(emptyList())
                        val found = allTeachers.firstNotNullOfOrNull { t ->
                            val matchingStudent = runCatching { eng.qiraatStudentsForTeacher(t.key) }
                                .getOrDefault(emptyList())
                                .firstOrNull { it.equals(rawStudent, ignoreCase = true) }
                            if (matchingStudent != null) t.key to matchingStudent else null
                        }
                        found
                    }
                }
            }
            if (!initialFilterApplied) {
                if (resolvedPair != null) {
                    selectedTeacher = resolvedPair.first
                    selectedStudent = resolvedPair.second
                }
                initialFilterApplied = true
            }
        }
    }

    // Load static Qira'at teachers, Rewayat filter chips, favorites, and optional Surah header name
    LaunchedEffect(resolvedEngine, isHydrated, catalogRevision, strings.isRtl, surahId) {
        val eng = resolvedEngine ?: return@LaunchedEffect
        withContext(Dispatchers.Main.immediate) {
            var loadedTeachers: List<FfiQiraatTeacherInfo> = emptyList()
            var loadedChips: List<FfiAvailableRewayatChip> = emptyList()
            var loadedFavs: Set<String> = emptySet()
            var loadedSurahName: String? = null
            withContext(Dispatchers.IO) {
                loadedTeachers = runCatching { eng.qiraatTeachers() }.getOrDefault(emptyList())
                loadedChips = runCatching { eng.availableRewayatChips() }.getOrDefault(emptyList())
                loadedFavs = runCatching { eng.listFavoriteReciters().map { it.reciterId }.toSet() }
                    .getOrDefault(emptySet())
                loadedSurahName = surahId?.let { sid ->
                    runCatching { eng.surah(sid.toUShort()).toAppSurahMeta() }
                        .getOrNull()
                        ?.let { surahDisplayName(it, strings.isRtl) }
                }
            }
            teachers = loadedTeachers
            availableRewayat = loadedChips
            favoriteIds = loadedFavs
            surahTitleName = loadedSurahName
        }
    }

    // Load students whenever selected teacher changes (strictly from Rust)
    LaunchedEffect(resolvedEngine, selectedTeacher, strings.isRtl) {
        val eng = resolvedEngine
        val teacher = selectedTeacher
        if (eng == null || teacher == null) {
            studentsForSelectedTeacher = emptyList()
            return@LaunchedEffect
        }
        withContext(Dispatchers.Main.immediate) {
            val loadedStudents = withContext(Dispatchers.IO) {
                runCatching {
                    eng.qiraatStudentsForTeacher(teacher).map { rawStudent ->
                        rawStudent to eng.qiraatPersonLabel(rawStudent, strings.isRtl)
                    }
                }.getOrDefault(emptyList())
            }
            studentsForSelectedTeacher = loadedStudents
        }
    }

    // Cooperative cancellable browseReciters query in Rust with zero pre-dispatch token leaks (R2-M2)
    LaunchedEffect(
        resolvedEngine,
        isHydrated,
        catalogRevision,
        initialFilterApplied,
        surahId,
        searchQuery,
        selectedTeacher,
        selectedStudent,
        advancedFilters,
        strings.isRtl,
    ) {
        if (!initialFilterApplied) return@LaunchedEffect
        val eng = resolvedEngine
        if (eng == null) {
            loaded = true
            return@LaunchedEffect
        }

        val filter = FfiBrowseRecitersFilter(
            surahId = surahId?.toUShort(),
            query = searchQuery.trim().takeIf { it.isNotEmpty() },
            teacher = selectedTeacher,
            student = selectedStudent,
            styles = advancedFilters.styles.toList(),
            rewayatChipKeys = advancedFilters.rewayatKeys.toList(),
            sortBy = advancedFilters.sortBy,
        )
        val filterKey = reciterFilterKey(filter)
        withContext(Dispatchers.Main.immediate) {
            try {
                val result = withCancellableFfi { token ->
                    eng.browseReciters(filter = filter, arabic = strings.isRtl, cancel = token)
                }
                // New results start at the top; the grid would otherwise follow its old first card.
                if (appliedFilterKey != null && appliedFilterKey != filterKey) {
                    gridState.requestScrollToItem(0)
                }
                appliedFilterKey = filterKey
                reciters = result
                loaded = true
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Throwable) {
                loaded = true
            }
        }
    }

    /**
     * Resolves the matching filtered Rewayah stream for [reciter] when a Qira'at teacher/student
     * or advanced rewayah filter is active (`BrowseReciters.tsx:446-575`, `M-02`).
     */
    fun findMatchingFilteredStream(
        reciter: FfiCatalogReciter,
        eng: BayaanEngine?,
        teacher: String?,
        student: String?,
        rewayatKeys: Set<String>,
        requiredSurahId: Int? = null,
    ): FfiCatalogRewayahStream? {
        val candidates = if (requiredSurahId != null) {
            reciter.rewayat.filter { streamHasSurah(it, requiredSurahId) }
        } else {
            reciter.rewayat
        }
        if (candidates.isEmpty()) return null

        if (eng != null && (teacher != null || student != null)) {
            if (teacher != null && student != null) {
                val exact = candidates.firstOrNull { stream ->
                    val ts = runCatching { eng.resolveRewayatTeacherStudent(stream.rawName) }.getOrNull()
                    ts?.teacher == teacher && ts.student == student
                }
                if (exact != null) return exact
            }
            if (teacher != null) {
                val byTeacher = candidates.firstOrNull { stream ->
                    val ts = runCatching { eng.resolveRewayatTeacherStudent(stream.rawName) }.getOrNull()
                    ts?.teacher == teacher
                }
                if (byTeacher != null) return byTeacher
            }
        }
        if (eng != null && rewayatKeys.isNotEmpty()) {
            val byChip = candidates.firstOrNull { stream ->
                val canonical = runCatching { eng.resolveRewayatInput(stream.rawName) }.getOrNull()
                val key = canonical?.canonicalRewayahId ?: canonical?.slug ?: stream.slug
                key in rewayatKeys || stream.rawName in rewayatKeys
            }
            if (byChip != null) return byChip
        }
        return null
    }

    fun handleReciterCardClick(reciter: FfiCatalogReciter) {
        val teacher = selectedTeacher
        val student = selectedStudent
        val rewayatKeys = advancedFilters.rewayatKeys
        val eng = resolvedEngine

        if (surahId != null && onPickReciterForSurah != null) {
            // One pick only: ignore taps while a pick is being resolved, and after it has navigated.
            if (pickJob?.isActive == true ||
                !lifecycleOwner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)
            ) {
                return
            }
            pickJob = scope.launch {
                val picked = withContext(Dispatchers.IO) {
                    val matched = findMatchingFilteredStream(reciter, eng, teacher, student, rewayatKeys, surahId)
                    if (matched != null && eng != null) saveRewayatIdForReciter(eng, reciter.id, matched.id)
                    pickStreamForSurah(
                        reciter = reciter,
                        matched = matched,
                        savedRewayatId = eng?.let { savedRewayatIdForReciter(it, reciter.id) },
                        surahId = surahId,
                    )
                }
                withContext(Dispatchers.Main.immediate) {
                    if (picked != null) {
                        onPickReciterForSurah(reciter, picked)
                    } else {
                        onOpenReciter(reciter.id)
                    }
                }
            }
            return
        }

        val hasRewayahFilter = teacher != null || student != null || rewayatKeys.isNotEmpty()
        if (!hasRewayahFilter) {
            if (onOpenReciterWithRewayah != null) {
                onOpenReciterWithRewayah(reciter.id, null)
            } else {
                onOpenReciter(reciter.id)
            }
            return
        }

        // Resolve matching rewayatId and persist reciter preference in Rust before navigating (M-02)
        scope.launch {
            val matchedId = withContext(Dispatchers.IO) {
                val matched = findMatchingFilteredStream(reciter, eng, teacher, student, rewayatKeys)
                if (matched != null && eng != null) saveRewayatIdForReciter(eng, reciter.id, matched.id)
                matched?.id
            }
            withContext(Dispatchers.Main.immediate) {
                if (onOpenReciterWithRewayah != null) {
                    onOpenReciterWithRewayah(reciter.id, matchedId)
                } else {
                    onOpenReciter(reciter.id)
                }
            }
        }
    }

    val hasAnyFilter = selectedTeacher != null ||
        selectedStudent != null ||
        advancedFilters.activeCount > 0 ||
        searchQuery.isNotBlank()

    val resolvedTitle = when {
        !title.isNullOrBlank() -> title
        surahId != null && !surahTitleName.isNullOrBlank() -> bayaanString(
            "home:browse.chooseReciterForSurah",
            mapOf("surah" to surahTitleName!!),
        )
        else -> bayaanString("home:browse.browseAll")
    }

    fun clearAllFilters() {
        searchQuery = ""
        selectedTeacher = null
        selectedStudent = null
        advancedFilters = ReciterAdvancedFilters()
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        val paneWidthDp = maxWidth.inWindowDp.value
        val isTablet = paneWidthDp >= RECITERS_TABLET_MIN_DP
        val isExpandedTablet =
            isTablet && LocalConfiguration.current.screenWidthDp >= RECITERS_EXPANDED_MIN_DP
        val chromeHorizontalMargin =
            if (isTablet) windowDp(tabletPageMarginDp(LocalConfiguration.current.screenWidthDp)) else 16.dp
        val margin = tabletPageMarginDp(LocalConfiguration.current.screenWidthDp)
        // The grid's sizes are plain numbers in RN on a tablet, scaled ones on a phone (BrowseGrid.tsx).
        val gridHorizontalPadding = if (isTablet) windowDp(margin) else 10.dp
        val numColumns = if (isTablet) reciterCardColumns(paneWidthDp, margin) else 3
        val gridGap = if (isTablet) windowDp(16f) else 10.dp
        val gridRowGap = if (isTablet) windowDp(20f) else 10.dp

        Column(modifier = Modifier.fillMaxSize()) {
            // Android Header.tsx: 56dp bar, 44dp start=16dp auto-mirrored 24dp arrow-left, centered 18sp SemiBold
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .statusBarsPadding()
                    .height(56.dp),
            ) {
                if (onBack != null) {
                    IconButton(
                        onClick = onBack,
                        modifier = Modifier
                            .align(Alignment.CenterStart)
                            .padding(start = 16.dp)
                            .size(44.dp),
                    ) {
                        Icon(
                            imageVector = A5FeatherIcons.ArrowLeft,
                            contentDescription = bayaanString("common:actions.back"),
                            tint = colors.text,
                            modifier = Modifier.size(24.dp),
                        )
                    }
                }
                Text(
                    text = resolvedTitle,
                    style = type.style(18f, FontWeight.SemiBold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier
                        .align(Alignment.Center)
                        .padding(horizontal = 64.dp),
                )
            }

            // Search (40dp, text@4%/text@6%) + 8dp gap + 44x44 vertical FeatherSliders Filter button (A5B-R2-V06)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = chromeHorizontalMargin, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Row(
                    modifier = Modifier.weight(1f),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Surface(
                        shape = RoundedCornerShape(12.dp),
                        color = colors.text(0.04f),
                        border = BorderStroke(1.dp, colors.text(0.06f)),
                        modifier = Modifier
                            .weight(1f, fill = false)
                            .widthIn(max = if (isTablet) windowDp(480f) else Dp.Unspecified)
                            .height(40.dp),
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(horizontal = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(
                                imageVector = A5FeatherIcons.Search,
                                contentDescription = null,
                                tint = colors.text(0.25f),
                                modifier = Modifier
                                    .padding(horizontal = 8.dp)
                                    .size(16.dp),
                            )
                            Box(
                                modifier = Modifier.weight(1f),
                                contentAlignment = Alignment.CenterStart,
                            ) {
                                if (searchQuery.isEmpty()) {
                                    Text(
                                        text = bayaanString("home:browse.searchReciters"),
                                        style = type.style(16f, FontWeight.Medium),
                                        color = colors.text(0.35f),
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.fieldPlaceholder(),
                                    )
                                }
                                BasicTextField(
                                    value = searchQuery,
                                    onValueChange = { searchQuery = it },
                                    singleLine = true,
                                    textStyle = type.style(16f, FontWeight.Medium).copy(color = colors.text),
                                    cursorBrush = SolidColor(colors.readablePrimary),
                                    keyboardOptions = KeyboardOptions(
                                        autoCorrectEnabled = false,
                                        imeAction = ImeAction.Search,
                                    ),
                                    keyboardActions = KeyboardActions(onSearch = { focusManager.clearFocus() }),
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .textFieldLabel(bayaanString("home:browse.searchReciters"), searchQuery)
                                        .testTag("reciters_search_input"),
                                )
                            }
                            if (searchQuery.isNotEmpty()) {
                                Box(
                                    modifier = Modifier
                                        .padding(start = 8.dp)
                                        .size(28.dp)
                                        .clip(CircleShape)
                                        .clickable { searchQuery = "" },
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Icon(
                                        imageVector = A5FeatherIcons.Close,
                                        contentDescription = bayaanString("common:actions.clear"),
                                        tint = colors.textSecondary,
                                        modifier = Modifier.size(15.dp),
                                    )
                                }
                            }
                        }
                    }

                    // 44x44 vertical Feather sliders filter button opening ReciterFilterModal (A5B-V05)
                    val badgeCount = advancedFilters.styles.size + advancedFilters.rewayatKeys.size
                    Surface(
                        onClick = { filterModalOpen = true },
                        shape = RoundedCornerShape(12.dp),
                        color = if (badgeCount > 0) colors.text(0.10f) else colors.text(0.04f),
                        border = BorderStroke(
                            1.dp,
                            if (badgeCount > 0) colors.text(0.20f) else colors.text(0.06f),
                        ),
                        modifier = Modifier
                            .size(44.dp)
                            .testTag("reciters_filter_button"),
                    ) {
                        Box(contentAlignment = Alignment.Center) {
                            Icon(
                                imageVector = A5FeatherIcons.Sliders,
                                contentDescription = bayaanString("home:filters.title"),
                                tint = if (badgeCount > 0) colors.text else colors.text(0.70f),
                                modifier = Modifier.size(18.dp),
                            )
                            if (badgeCount > 0) {
                                Box(
                                    modifier = Modifier
                                        .align(Alignment.TopEnd)
                                        .padding(4.dp)
                                        .size(15.dp)
                                        .clip(CircleShape)
                                        .background(colors.text),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        text = bayaanNumber(badgeCount),
                                        style = type.style(9f, FontWeight.Bold),
                                        color = colors.background,
                                    )
                                }
                            }
                        }
                    }

                }

                if (isTablet && loaded) {
                    Text(
                        text = bayaanPlural("home:browse.reciterCount", reciters.size.toLong()),
                        style = type.style(13f, FontWeight.Medium),
                        color = colors.textSecondary,
                    )
                }
            }

            // Canonical 10 Qira'at teacher -> student interactive chip bar strictly from Rust
            if (teachers.isNotEmpty()) {
                val chipRowContent: @Composable () -> Unit = {
                    val isAllSelected = selectedTeacher == null && selectedStudent == null
                    QiraatFilterChip(
                        label = bayaanString("home:browse.allChip"),
                        selected = isAllSelected,
                        onClick = {
                            selectedTeacher = null
                            selectedStudent = null
                        },
                    )
                    if (selectedTeacher == null) {
                        teachers.forEach { teacher ->
                            val label = if (strings.isRtl) teacher.nameAr else teacher.nameEn
                            QiraatFilterChip(
                                label = label,
                                selected = false,
                                onClick = {
                                    selectedTeacher = teacher.key
                                    selectedStudent = null
                                },
                            )
                        }
                    } else {
                        val teacherObj = teachers.firstOrNull { it.key == selectedTeacher }
                        val teacherLabel = teacherObj?.let {
                            if (strings.isRtl) it.nameAr else it.nameEn
                        } ?: selectedTeacher!!

                        if (selectedStudent == null) {
                            studentsForSelectedTeacher.forEach { (studentKey, studentLabel) ->
                                QiraatFilterChip(
                                    label = studentLabel,
                                    selected = false,
                                    onClick = { selectedStudent = studentKey },
                                )
                            }
                            if (studentsForSelectedTeacher.isNotEmpty()) {
                                Text(
                                    text = bayaanString("home:browse.rewayahSeparator"),
                                    style = type.style(12f, FontWeight.Medium),
                                    color = colors.textSecondary,
                                    modifier = Modifier.padding(horizontal = 2.dp),
                                )
                            }
                            QiraatFilterChip(
                                label = teacherLabel,
                                selected = true,
                                onClick = {
                                    selectedTeacher = null
                                    selectedStudent = null
                                },
                            )
                        } else {
                            val studentLabel = studentsForSelectedTeacher
                                .firstOrNull { it.first == selectedStudent }?.second
                                ?: selectedStudent!!
                            QiraatFilterChip(
                                label = studentLabel,
                                selected = true,
                                onClick = { selectedStudent = null },
                            )
                            Text(
                                text = bayaanString("home:browse.rewayahSeparator"),
                                style = type.style(12f, FontWeight.Medium),
                                color = colors.textSecondary,
                                modifier = Modifier.padding(horizontal = 2.dp),
                            )
                            QiraatFilterChip(
                                label = teacherLabel,
                                selected = true,
                                onClick = {
                                    selectedTeacher = null
                                    selectedStudent = null
                                },
                            )
                        }
                    }
                }

                val chipBarHorizontalPadding = if (isTablet) chromeHorizontalMargin - 2.dp else chromeHorizontalMargin
                if (isExpandedTablet) {
                    FlowRow(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = chipBarHorizontalPadding, vertical = 6.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        chipRowContent()
                    }
                } else {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState())
                            .padding(horizontal = chipBarHorizontalPadding, vertical = 6.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        chipRowContent()
                    }
                }
            }

            // Active filter summary & Clear All
            if (hasAnyFilter && loaded) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = chromeHorizontalMargin)
                        .padding(bottom = 6.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = bayaanPlural("home:browse.recitersFound", reciters.size.toLong()),
                        style = type.style(12f, FontWeight.Medium),
                        color = colors.textSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    Spacer(modifier = Modifier.width(8.dp))
                    Text(
                        text = bayaanString("home:browse.clearAll"),
                        style = type.style(12.5f, FontWeight.SemiBold),
                        color = colors.readablePrimary,
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .clickable(onClick = ::clearAllFilters)
                            .padding(horizontal = 6.dp, vertical = 2.dp),
                    )
                }
            }

            // Reciters grid — symmetric margins, NO unauthorized AZJumpRail (A5B-V06)
            Box(modifier = Modifier.weight(1f).fillMaxWidth().imePadding()) {
                when {
                    !loaded -> {
                        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                            LoadingIndicator(color = colors.readablePrimary)
                        }
                    }
                    reciters.isEmpty() -> {
                        Column(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(horizontal = 32.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center,
                        ) {
                            Text(
                                text = bayaanString("home:reciterBrowse.noneFound"),
                                style = type.style(16f, FontWeight.SemiBold),
                                color = colors.text,
                            )
                            if (hasAnyFilter) {
                                Spacer(modifier = Modifier.height(10.dp))
                                Surface(
                                    onClick = ::clearAllFilters,
                                    shape = RoundedCornerShape(10.dp),
                                    color = colors.text,
                                ) {
                                    Text(
                                        text = bayaanString("home:browse.clearAll"),
                                        style = type.style(13.5f, FontWeight.SemiBold),
                                        color = colors.background,
                                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                                    )
                                }
                            }
                        }
                    }
                    else -> {
                        LazyVerticalGrid(
                            columns = GridCells.Fixed(numColumns),
                            state = gridState,
                            contentPadding = PaddingValues(
                                start = gridHorizontalPadding,
                                end = gridHorizontalPadding,
                                top = 8.dp,
                                bottom = bottomChromePadding + 24.dp,
                            ),
                            horizontalArrangement = Arrangement.spacedBy(gridGap),
                            verticalArrangement = Arrangement.spacedBy(gridRowGap),
                            modifier = Modifier.fillMaxSize(),
                        ) {
                            if (headerBanner != null) {
                                item(
                                    key = "browse_reciters_banner",
                                    span = { GridItemSpan(numColumns) },
                                ) {
                                    headerBanner()
                                }
                            }
                            items(reciters, key = { it.id }) { reciter ->
                                BrowseReciterCard(
                                    reciter = reciter,
                                    isTablet = isTablet,
                                    isFavorite = reciter.id in favoriteIds,
                                    showPlayBadge = surahId != null,
                                    engine = resolvedEngine,
                                    onClick = { handleReciterCardClick(reciter) },
                                )
                            }
                        }
                    }
                }
            }
        }

        if (filterModalOpen) {
            ReciterFilterModal(
                isTablet = isTablet,
                initialFilters = advancedFilters,
                availableRewayat = availableRewayat,
                onApply = { applied -> advancedFilters = applied },
                onDismiss = { filterModalOpen = false },
            )
        }
    }
}

/**
 * Qira'at filter chip matching `BrowseReciters.tsx:872-897` (`A5B-V05`):
 * `16dp` radius, active `text@10%` fill + `text@20%` border + `colors.text` (`12sp SemiBold`);
 * inactive `text@4%` fill + `text@6%` border + `colors.textTertiary` (`12sp Medium`).
 */
@Composable
private fun QiraatFilterChip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val chipShape = RoundedCornerShape(16.dp)
    val focusManager = LocalFocusManager.current
    Box(
        modifier = Modifier
            .padding(horizontal = 2.dp)
            .clip(chipShape)
            .background(if (selected) colors.text(0.10f) else colors.text(0.04f))
            .border(
                width = 1.dp,
                color = if (selected) colors.text(0.20f) else colors.text(0.06f),
                shape = chipShape,
            )
            .clickable(role = Role.Button) {
                focusManager.clearFocus()
                onClick()
            }
            .semantics { semanticsSelected = selected },
    ) {
        Text(
            text = label,
            style = type.style(12f, if (selected) FontWeight.SemiBold else FontWeight.Medium),
            color = if (selected) colors.text else colors.textTertiary,
            maxLines = 1,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
        )
    }
}
