package com.bayaan.nativeapp.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.core.ffi.FfiTafseerCatalogEntry
import com.bayaan.core.ffi.FfiTranslationCatalogEntry
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.DEFAULT_TRANSLATION_ID
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.text.Collator
import java.util.Locale
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private enum class ContentTab {
    TRANSLATIONS,
    TAFASEER,
}

private data class PendingEditionDelete(
    val identifier: String,
    val displayName: String,
    val isTafseer: Boolean,
)

/**
 * Production Translations & Tafaseer manager matching `develop-ref/components/screens/TranslationsContent.tsx`
 * and iOS `TranslationsSettingsView.swift`.
 *
 * Hydrates all 119 Translations (2 bundled + 117 downloadable) & 20 Tafaseer strictly from Rust
 * (`listTranslationCatalog`, `listTafseerCatalog`, `defaultTranslationsTabIsTafseer`,
 * `translationLanguageCodesForPickerInLanguage`, `translationLanguageDisplayName`,
 * `isTranslationDeletable`, `resolveTranslationFallbackAfterDelete`, `resolveTafseerFallbackAfterDelete`).
 */
@Composable
fun ContentManagerPage(
    repository: BayaanRepository,
    bridge: RustSettingsBridge,
    downloads: DownloadsController?,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    hideBackButton: Boolean = false,
    engine: BayaanEngine? = null,
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) {
    val context = LocalContext.current
    val resolvedEngine = engine ?: bridge.engineOrNull()
        ?: (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val scope = rememberCoroutineScope()
    val bottomClearance = LocalFloatingChromeBottomPadding.current

    val settings by bridge.state.collectAsState()
    val prefs by repository.observePreferences().collectAsState()
    val tasks by downloads?.tasks?.collectAsState() ?: remember { mutableStateOf(emptyList()) }
    val installedIds by downloads?.installed?.collectAsState() ?: remember { mutableStateOf(emptySet()) }

    val ffiLang = if (strings.language == LanguageCode.AR) FfiLanguageCode.AR else FfiLanguageCode.EN
    var defaultIsTafseer by remember(ffiLang) { mutableStateOf(strings.language == LanguageCode.AR) }
    var activeTab by remember {
        mutableStateOf(if (strings.language == LanguageCode.AR) ContentTab.TAFASEER else ContentTab.TRANSLATIONS)
    }
    var hasUserSwitchedTab by remember { mutableStateOf(false) }
    var translations by remember { mutableStateOf<List<FfiTranslationCatalogEntry>>(emptyList()) }
    var tafaseer by remember { mutableStateOf<List<FfiTafseerCatalogEntry>>(emptyList()) }
    var translationLanguages by remember { mutableStateOf<List<String>>(emptyList()) }
    var languageNames by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    // What the search box finds a language by.
    var englishLanguageNames by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var deletableTranslationIds by remember { mutableStateOf<Set<String>>(emptySet()) }
    var loading by remember { mutableStateOf(true) }
    var pendingDelete by remember { mutableStateOf<PendingEditionDelete?>(null) }
    var refreshTick by remember { mutableIntStateOf(0) }
    // Kept past the page, so that a download that fails while it is closed is still reported.
    var requestedDownloads by remember(downloads) {
        mutableStateOf(
            downloads?.let { restoreRequestedDownloads(RequestedDownloadMemory[it], it.tasks.value) }.orEmpty(),
        )
    }
    var failedDownload by remember { mutableStateOf<RequestedEdition?>(null) }

    LaunchedEffect(resolvedEngine, ffiLang, installedIds, refreshTick) {
        val eng = resolvedEngine
        if (eng == null) {
            loading = false
            return@LaunchedEffect
        }
        loading = translations.isEmpty() && tafaseer.isEmpty()
        val loaded = withContext(ioDispatcher) {
            val defaultTafseer = runCatching { eng.defaultTranslationsTabIsTafseer(ffiLang) }
                .getOrDefault(strings.language == LanguageCode.AR)
            val tr = runCatching { eng.listTranslationCatalog(ffiLang) }.getOrDefault(emptyList())
            val tf = runCatching { eng.listTafseerCatalog(ffiLang) }.getOrDefault(emptyList())

            val trRawCodes = tr.map { normalizeEditionLanguageCode(it.language) }.distinct()
            val trSorted = if (trRawCodes.isEmpty()) {
                emptyList()
            } else {
                runCatching { eng.translationLanguageCodesForPickerInLanguage(trRawCodes, ffiLang) }
                    .getOrNull() ?: trRawCodes.sorted()
            }

            val tfRawCodes = tf.map { normalizeEditionLanguageCode(it.language) }.distinct()

            val allCodes = (trSorted + tfRawCodes).distinct()
            val namesMap = allCodes.associateWith { code ->
                runCatching { eng.translationLanguageDisplayName(code, ffiLang) }
                    .getOrNull()
                    ?.takeIf { it.isNotBlank() }
                    ?: ""
            }
            val englishMap = trRawCodes.associateWith { code ->
                runCatching { eng.translationLanguageDisplayName(code, FfiLanguageCode.EN) }.getOrNull().orEmpty()
            }
            val deletableIds = tr.mapNotNull { entry ->
                val deletable = runCatching { eng.isTranslationDeletable(entry.identifier) }
                    .getOrNull() ?: (entry.installState != FfiEditionInstallState.BUNDLED)
                if (deletable) entry.identifier else null
            }.toSet()

            LoadedContentCatalog(
                defaultIsTafseer = defaultTafseer,
                translations = tr,
                tafaseer = tf,
                translationLanguages = trSorted,
                languageNames = namesMap,
                englishLanguageNames = englishMap,
                deletableTranslationIds = deletableIds,
            )
        }
        defaultIsTafseer = loaded.defaultIsTafseer
        if (!hasUserSwitchedTab) {
            activeTab = if (loaded.defaultIsTafseer) ContentTab.TAFASEER else ContentTab.TRANSLATIONS
        }
        translations = loaded.translations
        tafaseer = loaded.tafaseer
        translationLanguages = loaded.translationLanguages
        languageNames = loaded.languageNames
        englishLanguageNames = loaded.englishLanguageNames
        deletableTranslationIds = loaded.deletableTranslationIds
        loading = false
    }

    val activeTranslationId = settings.activeTranslations.firstOrNull()?.takeIf { it.isNotBlank() }
        ?: prefs.translationEditionId.takeIf { it.isNotBlank() }
        ?: DEFAULT_TRANSLATION_ID
    val activeTafseerId = settings.activeTafaseer.firstOrNull()?.takeIf { it.isNotBlank() }
        ?: prefs.tafseerEditionId.takeIf { it.isNotBlank() }

    val activeTaskIds = remember(tasks) {
        tasks.filter {
            it.state == DownloadState.RUNNING || it.state == DownloadState.QUEUED
        }.map { it.id }.toSet()
    }

    LaunchedEffect(downloads, requestedDownloads) {
        downloads?.let { RequestedDownloadMemory[it] = requestedDownloads }
    }
    // A request that nothing answers must not leave its row spinning.
    val latestTasks by rememberUpdatedState(tasks)
    requestedDownloads.filterValues { seenUnderway -> !seenUnderway }.keys.forEach { edition ->
        key(edition) {
            LaunchedEffect(Unit) {
                delay(DOWNLOAD_ANSWER_TIMEOUT_MS)
                val task = editionTask(edition.identifier, edition.isTafseer, latestTasks)
                requestedDownloads = requestedDownloads - edition
                if (task?.state == DownloadState.FAILED) failedDownload = edition
            }
        }
    }
    LaunchedEffect(tasks, installedIds, requestedDownloads) {
        val step = trackRequestedDownloads(requestedDownloads, tasks, installedIds)
        step.failed?.let { failedDownload = it }
        requestedDownloads = step.requested
    }
    LaunchedEffect(downloads) {
        downloads?.enqueueFailures?.collect { identifier ->
            val failed = requestedDownloads.keys.firstOrNull { it.identifier == identifier }
                ?: return@collect
            requestedDownloads = requestedDownloads - failed
            failedDownload = failed
        }
    }

    fun isDownloadBusy(identifier: String, isTafseer: Boolean): Boolean =
        isEditionDownloading(identifier, isTafseer, activeTaskIds) ||
            requestedDownloads[RequestedEdition(identifier, isTafseer)] == false

    fun startDownload(identifier: String, isTafseer: Boolean) {
        val controller = downloads ?: return
        val edition = RequestedEdition(identifier, isTafseer)
        if (requestedDownloads[edition] == false) return
        if (!isNetworkAvailable(context)) {
            failedDownload = edition
            return
        }
        requestedDownloads = requestedDownloads + (edition to false)
        runCatching { controller.enqueueEdition(identifier) }.onFailure {
            requestedDownloads = requestedDownloads - edition
            failedDownload = edition
        }
    }

    fun languageDisplayName(rawCode: String): String {
        val code = normalizeEditionLanguageCode(rawCode)
        val cached = languageNames[code]?.takeIf { it.isNotBlank() }
        return cached ?: strings.get("home:languages.$code", fallback = code.uppercase())
    }

    val isArabic = strings.language == LanguageCode.AR
    val uiLanguageCode = if (isArabic) "ar" else "en"
    var translationFilter by rememberSaveable { mutableStateOf<String?>(null) }
    var translationQuery by rememberSaveable { mutableStateOf("") }
    var tafseerFilter by rememberSaveable { mutableStateOf<String?>(null) }
    val collator = remember(uiLanguageCode) { Collator.getInstance(Locale.forLanguageTag(uiLanguageCode)) }

    fun tafseerName(entry: FfiTafseerCatalogEntry): String = strings.get(
        "home:tafseerNames.${entry.identifier}",
        fallback = if (isArabic) {
            entry.name.ifBlank { entry.englishName }
        } else {
            entry.englishName.ifBlank { entry.name }
        },
    )

    val pageTitle = strings.get("home:translations.title")
    Column(
        modifier = modifier
            .testTag("settings_content_manager_page")
            .semantics { paneTitle = pageTitle }
            .fillMaxSize()
            .background(colors.background)
            .statusBarsPadding(),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        ContentManagerHeader(
            selected = activeTab,
            onSelect = {
                hasUserSwitchedTab = true
                activeTab = it
            },
            onBack = onBack,
            hideBackButton = hideBackButton,
        )

        val listModifier = Modifier
            .widthIn(max = SettingsTokens.DetailMaxWidth)
            .fillMaxWidth()
            .weight(1f)
        if (loading) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(32.dp),
                contentAlignment = Alignment.Center,
            ) {
                CircularProgressIndicator(
                    modifier = Modifier.size(24.dp),
                    strokeWidth = 2.dp,
                    color = colors.text(0.65f),
                )
            }
        } else if (activeTab == ContentTab.TRANSLATIONS) {
            TranslationCatalogList(
                translations = translations,
                languageOrder = translationLanguages,
                installedIds = installedIds,
                chosenId = activeTranslationId,
                deletableIds = deletableTranslationIds,
                query = translationQuery,
                onQueryChange = { translationQuery = it },
                languageFilter = translationFilter,
                onLanguageFilter = { translationFilter = it },
                languageName = ::languageDisplayName,
                englishLanguageName = { code -> englishLanguageNames[code].orEmpty() },
                byTitle = compareBy(collator) { it.englishName },
                row = { item, isRemote ->
                    val title = item.englishName.ifBlank { item.name }
                    EditionListRow(
                        testTag = "${if (isRemote) "remote" else "installed"}_edition_${item.identifier}",
                        title = title,
                        subtitle = item.name.takeIf { it.isNotBlank() && it != title },
                        isInstalled = !isRemote,
                        isDownloading = isRemote && isDownloadBusy(item.identifier, isTafseer = false),
                        progressPercent = editionProgressPercent(item.identifier, false, tasks),
                        isPaused = editionTask(item.identifier, false, tasks)?.state == DownloadState.PAUSED,
                        onClick = {
                            if (isRemote) {
                                startDownload(item.identifier, isTafseer = false)
                            } else {
                                bridge.update { it.copy(activeTranslations = listOf(item.identifier)) }
                            }
                        },
                        onDelete = if (!isRemote && item.identifier in deletableTranslationIds) {
                            { pendingDelete = PendingEditionDelete(item.identifier, title, isTafseer = false) }
                        } else {
                            null
                        },
                    )
                },
                onDelete = { entry ->
                    pendingDelete = PendingEditionDelete(
                        identifier = entry.identifier,
                        displayName = entry.englishName.ifBlank { entry.name },
                        isTafseer = false,
                    )
                },
                bottomPadding = bottomClearance + 20.dp,
                modifier = listModifier,
            )
        } else {
            // The first imported surah already counts as installed, so the download task says
            // whether the rest is there.
            val incompleteIds = incompleteTafseerIds(tafaseer.map { it.identifier }, tasks)
            fun isRemote(item: FfiTafseerCatalogEntry) = item.identifier in incompleteIds ||
                (item.installState == FfiEditionInstallState.AVAILABLE && item.identifier !in installedIds)
            fun isUiLanguage(code: String) = code == uiLanguageCode
            // No card for a choice that is not on the phone, as the verse sheet cannot show it either.
            val activeEntry = tafaseer.firstOrNull { it.identifier == activeTafseerId && !isRemote(it) }
            val others = tafaseer
                .filter { it.identifier != activeEntry?.identifier }
                .sortedWith(
                    compareBy<FfiTafseerCatalogEntry> { !isUiLanguage(normalizeEditionLanguageCode(it.language)) }
                        .thenBy(collator) { tafseerName(it) },
                )
            // Readers of another language than English find theirs first, downloaded or not.
            val preferred = if (isArabic) {
                others.filter { isUiLanguage(normalizeEditionLanguageCode(it.language)) }
            } else {
                emptyList()
            }
            val rest = others - preferred.toSet()
            val available = rest.filterNot(::isRemote)
            val remoteByLanguage = rest.filter(::isRemote).groupBy { normalizeEditionLanguageCode(it.language) }
            val remoteLanguages = remoteByLanguage.keys.sortedWith(
                compareBy<String> { !isUiLanguage(it) }.thenBy(collator) { languageDisplayName(it) },
            )

            @Composable
            fun TafseerRow(item: FfiTafseerCatalogEntry) {
                val remote = isRemote(item)
                val title = tafseerName(item)
                EditionListRow(
                    testTag = "${if (remote) "remote" else "installed"}_edition_${item.identifier}",
                    title = title,
                    subtitle = if (isArabic) {
                        languageDisplayName(item.language)
                    } else {
                        item.name.takeIf { it.isNotBlank() && it != item.englishName }
                    },
                    isInstalled = !remote,
                    isDownloading = remote && isDownloadBusy(item.identifier, isTafseer = true),
                    progressPercent = editionProgressPercent(item.identifier, true, tasks),
                    isPaused = editionTask(item.identifier, true, tasks)?.state == DownloadState.PAUSED,
                    onClick = {
                        if (remote) {
                            startDownload(item.identifier, isTafseer = true)
                        } else {
                            bridge.update { it.copy(activeTafaseer = listOf(item.identifier)) }
                        }
                    },
                    onDelete = if (!remote && item.installState != FfiEditionInstallState.BUNDLED) {
                        { pendingDelete = PendingEditionDelete(item.identifier, title, isTafseer = true) }
                    } else {
                        null
                    },
                )
            }

            LazyColumn(
                modifier = listModifier,
                contentPadding = PaddingValues(bottom = bottomClearance + 20.dp),
            ) {
                if (activeEntry != null) {
                    item(key = "active_tf") {
                        CatalogHeader(strings.get("home:translations.activeTafseer"))
                        ActiveEditionCard(
                            title = tafseerName(activeEntry),
                            language = languageDisplayName(activeEntry.language),
                            activeBadge = strings.get("home:translations.active"),
                            onDelete = if (activeEntry.installState != FfiEditionInstallState.BUNDLED) {
                                {
                                    pendingDelete = PendingEditionDelete(
                                        identifier = activeEntry.identifier,
                                        displayName = tafseerName(activeEntry),
                                        isTafseer = true,
                                    )
                                }
                            } else {
                                null
                            },
                        )
                    }
                }

                val chipCodes = (if (preferred.isEmpty()) emptyList() else listOf(uiLanguageCode)) + remoteLanguages
                val shownLanguage = tafseerFilter?.takeIf { it in chipCodes }
                if (chipCodes.size > 1) {
                    item(key = "tf_lang_chips") {
                        LanguageFilterStrip(
                            codes = chipCodes,
                            allLabel = strings.get("home:search.all"),
                            selectedCode = shownLanguage,
                            displayName = ::languageDisplayName,
                            onSelect = { tafseerFilter = it },
                        )
                    }
                }

                if (preferred.isNotEmpty() && (shownLanguage == null || shownLanguage == uiLanguageCode)) {
                    item(key = "preferred_tf") {
                        LanguageHeader(languageDisplayName(uiLanguageCode), strings.formatNumber(preferred.size))
                        EditionCard(preferred, { it.identifier }) { TafseerRow(it) }
                    }
                }

                if (available.isNotEmpty()) {
                    item(key = "available_tf") {
                        CatalogHeader(strings.get("home:translations.available"))
                        EditionCard(available, { it.identifier }) { TafseerRow(it) }
                    }
                }

                remoteLanguages.filter { shownLanguage == null || it == shownLanguage }.forEach { code ->
                    val group = remoteByLanguage.getValue(code)
                    item(key = "remote_tf_$code") {
                        LanguageHeader(languageDisplayName(code), strings.formatNumber(group.size))
                        EditionCard(group, { it.identifier }) { TafseerRow(it) }
                    }
                }

                if (tafaseer.isEmpty()) {
                    item(key = "tf_empty") { EmptyCatalog(strings.get("home:translations.noTafaseer")) }
                }
            }
        }
    }

    pendingDelete?.let { target ->
        SettingsConfirmDialog(
            title = strings.get(
                if (target.isTafseer) "home:translations.deleteTafseerTitle"
                else "home:translations.deleteTranslationTitle",
            ),
            message = strings.format(
                "home:translations.deleteMessage",
                mapOf("name" to target.displayName),
            ),
            confirmLabel = strings.get("common:actions.delete"),
            cancelLabel = strings.get("common:actions.cancel"),
            destructive = true,
            onDismiss = { pendingDelete = null },
            onConfirm = {
                pendingDelete = null
                val eng = resolvedEngine
                scope.launch {
                    withContext(ioDispatcher) {
                        if (target.isTafseer) {
                            runCatching { eng?.deleteDownloadedTafseer(target.identifier) }
                            val incompleteIds = incompleteTafseerIds(tafaseer.map { it.identifier }, tasks)
                            val remaining = tafseerIdsNewestFirst(
                                tafaseer.filter {
                                    it.identifier != target.identifier &&
                                        it.installState != FfiEditionInstallState.AVAILABLE &&
                                        it.identifier !in incompleteIds
                                },
                            )
                            val fallback = runCatching {
                                eng?.resolveTafseerFallbackAfterDelete(activeTafseerId, target.identifier, remaining)
                            }.getOrNull()
                            bridge.update { it.copy(activeTafaseer = listOfNotNull(fallback)) }
                        } else {
                            runCatching { eng?.deleteDownloadedTranslation(target.identifier) }
                            val fallback = runCatching {
                                eng?.resolveTranslationFallbackAfterDelete(activeTranslationId, target.identifier)
                            }.getOrNull()?.takeIf { it != target.identifier } ?: DEFAULT_TRANSLATION_ID
                            bridge.update {
                                val current = it.activeTranslations.ifEmpty { listOf(activeTranslationId) }
                                val next = activeTranslationsAfterDelete(current, target.identifier, fallback)
                                if (next == current) it else it.copy(activeTranslations = next)
                            }
                        }
                        downloads?.removeEdition(target.identifier)
                    }
                    refreshTick += 1
                }
            },
        )
    }

    failedDownload?.let { failed ->
        SettingsMessageDialog(
            title = strings.get("home:translations.downloadFailedTitle"),
            message = strings.get(
                if (failed.isTafseer) "home:translations.tafseerDownloadFailed"
                else "home:translations.translationDownloadFailed",
            ),
            buttonLabel = strings.get("common:actions.ok"),
            onDismiss = { failedDownload = null },
        )
    }
}

/** The back arrow and the switch between the two catalogues share the header. */
@Composable
private fun ContentManagerHeader(
    selected: ContentTab,
    onSelect: (ContentTab) -> Unit,
    onBack: () -> Unit,
    hideBackButton: Boolean,
) {
    val strings = LocalBayaanStrings.current
    val fontScale = LocalDensity.current.fontScale
    // A larger font does not fit beside the back arrow: the switch gets a taller line of its own.
    val stacked = fontScale > 1.1f
    val catalogSwitch: @Composable (Modifier) -> Unit = { switchModifier ->
        BayaanSegmentedControl(
            options = listOf(
                ContentTab.TRANSLATIONS to strings.get("common:terms.translations"),
                ContentTab.TAFASEER to strings.get("common:terms.tafaseer"),
            ),
            selected = selected,
            onSelect = onSelect,
            modifier = switchModifier.testTag("content_manager_tabs"),
        )
    }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(54.dp)
            .padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (!hideBackButton) {
            IconButton(
                onClick = onBack,
                modifier = Modifier
                    .size(44.dp)
                    .testTag("settings_subpage_back_button"),
            ) {
                Icon(
                    imageVector = SettingsVectors.ArrowBack,
                    contentDescription = strings.get("common:actions.back"),
                    tint = Bayaan.colors.text,
                    modifier = Modifier.size(22.dp),
                )
            }
            Spacer(Modifier.width(14.dp))
        } else {
            Spacer(Modifier.width(8.dp))
        }
        if (!stacked) catalogSwitch(Modifier.widthIn(max = 220.dp))
    }
    if (stacked) {
        catalogSwitch(
            Modifier
                .widthIn(max = SettingsTokens.DetailMaxWidth)
                .padding(horizontal = 16.dp)
                .height(36.dp * fontScale),
        )
    }
}

private data class LoadedContentCatalog(
    val defaultIsTafseer: Boolean,
    val translations: List<FfiTranslationCatalogEntry>,
    val tafaseer: List<FfiTafseerCatalogEntry>,
    val translationLanguages: List<String>,
    val languageNames: Map<String, String>,
    val englishLanguageNames: Map<String, String>,
    val deletableTranslationIds: Set<String>,
)
