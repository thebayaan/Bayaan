package com.bayaan.nativeapp.ui.settings

import android.content.Context
import android.net.ConnectivityManager
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.PlayArrow
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.core.ffi.FfiTafseerCatalogEntry
import com.bayaan.core.ffi.FfiTranslationCatalogEntry
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.uploads.FeatherMinusCircleIcon
import java.text.Collator
import java.util.Locale
import java.util.WeakHashMap
import kotlin.math.roundToInt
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
            val byEnglishName = compareBy<FfiTranslationCatalogEntry, String>(collator) { it.englishName }
            val installedTranslations = translations.filter {
                it.installState != FfiEditionInstallState.AVAILABLE || it.identifier in installedIds
            }
            val activeEntry = translations.firstOrNull { it.identifier == activeTranslationId }
                ?: installedTranslations.firstOrNull()
            val available = installedTranslations
                .filter { it.identifier != activeEntry?.identifier }
                .sortedWith(byEnglishName)
            val remoteByLanguage = translations
                .filter { it.installState == FfiEditionInstallState.AVAILABLE && it.identifier !in installedIds }
                .groupBy { normalizeEditionLanguageCode(it.language) }

            @Composable
            fun TranslationRow(item: FfiTranslationCatalogEntry) {
                val isRemote = item.installState == FfiEditionInstallState.AVAILABLE && item.identifier !in installedIds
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
            }

            LazyColumn(
                modifier = listModifier,
                contentPadding = PaddingValues(bottom = bottomClearance + 20.dp),
            ) {
                if (activeEntry != null) {
                    item(key = "active_tr") {
                        CatalogHeader(strings.get("home:translations.activeTranslation"))
                        ActiveEditionCard(
                            title = activeEntry.englishName.ifBlank { activeEntry.name },
                            language = languageDisplayName(activeEntry.language),
                            activeBadge = strings.get("home:translations.active"),
                            onDelete = if (activeEntry.identifier in deletableTranslationIds &&
                                activeEntry in installedTranslations
                            ) {
                                {
                                    pendingDelete = PendingEditionDelete(
                                        identifier = activeEntry.identifier,
                                        displayName = activeEntry.englishName.ifBlank { activeEntry.name },
                                        isTafseer = false,
                                    )
                                }
                            } else {
                                null
                            },
                        )
                    }
                }

                if (available.isNotEmpty()) {
                    item(key = "available_tr") {
                        CatalogHeader(strings.get("home:translations.available"))
                        EditionCard(available, { it.identifier }) { TranslationRow(it) }
                    }
                }

                val remoteCodes = translationLanguages.filter { it in remoteByLanguage }
                val shownLanguage = translationFilter?.takeIf { it in remoteCodes }
                if (remoteCodes.size > 1) {
                    item(key = "tr_lang_chips") {
                        LanguageFilterStrip(
                            codes = remoteCodes,
                            allLabel = strings.get("home:search.all"),
                            selectedCode = shownLanguage,
                            displayName = ::languageDisplayName,
                            onSelect = { translationFilter = it },
                        )
                    }
                }

                remoteCodes.filter { shownLanguage == null || it == shownLanguage }.forEach { code ->
                    val group = remoteByLanguage[code] ?: return@forEach
                    item(key = "remote_tr_$code") {
                        LanguageHeader(languageDisplayName(code), strings.formatNumber(group.size))
                        EditionCard(group.sortedWith(byEnglishName), { it.identifier }) { TranslationRow(it) }
                    }
                }

                if (translations.isEmpty()) {
                    item(key = "tr_empty") { EmptyCatalog(strings.get("home:translations.noTranslations")) }
                }
            }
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

/** Shows the editions of one language, or of all of them (null). */
@Composable
private fun LanguageFilterStrip(
    codes: List<String>,
    allLabel: String,
    selectedCode: String?,
    displayName: (String) -> String,
    onSelect: (String?) -> Unit,
) {
    val colors = Bayaan.colors
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState())
            .padding(horizontal = 16.dp, vertical = 4.dp)
            .selectableGroup(),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        (listOf(null) + codes).forEach { code ->
            val selected = code == selectedCode
            Surface(
                modifier = Modifier
                    .clip(RoundedCornerShape(999.dp))
                    .testTag("language_chip_${code ?: "all"}")
                    .selectable(selected = selected, role = Role.Tab) { onSelect(code) },
                shape = RoundedCornerShape(999.dp),
                color = if (selected) colors.text else colors.text(0.06f),
                border = if (selected) null else SettingsTokens.cardBorder(),
                tonalElevation = 0.dp,
            ) {
                Text(
                    text = code?.let(displayName) ?: allLabel,
                    style = Bayaan.type.style(12.5f, if (selected) FontWeight.SemiBold else FontWeight.Medium),
                    color = if (selected) colors.background else colors.text(0.75f),
                    modifier = Modifier.padding(horizontal = 13.dp, vertical = 7.dp),
                )
            }
        }
    }
}

@Composable
private fun CatalogHeader(title: String) {
    SettingsSectionHeader(
        title = title,
        useTertiaryColor = true,
        topPadding = 12.dp,
        bottomPadding = 6.dp,
        horizontalPadding = 18.dp,
    )
}

/** A language's name and how many editions it has to download. */
@Composable
private fun LanguageHeader(name: String, count: String) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .semantics(mergeDescendants = true) { heading() }
            .padding(start = 18.dp, end = 18.dp, top = 20.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        SettingsSectionHeader(
            title = name,
            useTertiaryColor = true,
            topPadding = 0.dp,
            bottomPadding = 0.dp,
            horizontalPadding = 0.dp,
        )
        Text(
            text = count,
            style = Bayaan.type.style(10f, FontWeight.Normal),
            color = Bayaan.colors.textTertiary,
        )
    }
}

@Composable
private fun ActiveEditionCard(
    title: String,
    language: String,
    activeBadge: String,
    onDelete: (() -> Unit)?,
) {
    val colors = Bayaan.colors
    SettingsGroupedCard {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(14.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = title,
                    style = Bayaan.type.style(15f, FontWeight.SemiBold),
                    color = colors.text(0.85f),
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    text = language,
                    style = Bayaan.type.style(11.5f, FontWeight.Normal),
                    color = colors.textTertiary,
                )
            }
            Spacer(Modifier.width(10.dp))
            Text(
                text = activeBadge,
                style = Bayaan.type.style(10.5f, FontWeight.SemiBold, letterSpacing = 0.3.sp),
                color = colors.textSecondary,
                modifier = Modifier
                    .background(colors.text(0.08f), RoundedCornerShape(8.dp))
                    .padding(horizontal = 10.dp, vertical = 4.dp),
            )
            if (onDelete != null) DeleteEditionButton(onDelete)
        }
    }
}

@Composable
private fun DeleteEditionButton(onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .padding(start = 6.dp)
            .clip(RoundedCornerShape(8.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(6.dp),
    ) {
        Icon(
            imageVector = FeatherMinusCircleIcon,
            contentDescription = LocalBayaanStrings.current.get("common:actions.delete"),
            tint = Bayaan.colors.text(0.25f),
            modifier = Modifier.size(14.dp),
        )
    }
}

/** One rounded group of rows with hairlines between them. */
@Composable
private fun <T> EditionCard(entries: List<T>, id: (T) -> String, row: @Composable (T) -> Unit) {
    SettingsGroupedCard(cornerRadius = 12.dp) {
        entries.forEachIndexed { index, entry ->
            key(id(entry)) { row(entry) }
            if (index != entries.lastIndex) GroupedDivider(insetStart = 14.dp, insetEnd = 14.dp)
        }
    }
}

@Composable
private fun EmptyCatalog(message: String) {
    Text(
        text = message,
        style = Bayaan.type.style(13f, FontWeight.Normal),
        color = Bayaan.colors.textTertiary,
        textAlign = TextAlign.Center,
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 20.dp),
    )
}

/** A tap chooses a downloaded edition and downloads one that is not there yet. */
@Composable
private fun EditionListRow(
    testTag: String,
    title: String,
    subtitle: String?,
    isInstalled: Boolean,
    isDownloading: Boolean,
    isPaused: Boolean,
    progressPercent: Int,
    onClick: () -> Unit,
    onDelete: (() -> Unit)?,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier
            .testTag(testTag)
            .fillMaxWidth()
            .clickable(enabled = !isDownloading, role = Role.Button, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(
            modifier = Modifier
                .weight(1f)
                .padding(end = 10.dp),
        ) {
            Text(
                text = title,
                style = Bayaan.type.style(13.5f, FontWeight.Medium),
                color = colors.text(0.85f),
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            if (!subtitle.isNullOrBlank()) {
                Spacer(Modifier.height(1.dp))
                Text(
                    text = subtitle,
                    style = Bayaan.type.style(11.5f, FontWeight.Normal),
                    color = colors.textTertiary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        when {
            isDownloading -> {
                CircularProgressIndicator(
                    modifier = Modifier
                        .size(18.dp)
                        .testTag("edition_downloading_spinner"),
                    strokeWidth = 2.dp,
                    color = colors.text,
                )
                Spacer(Modifier.width(6.dp))
                Text(
                    text = strings.localizeDigits("$progressPercent%"),
                    style = Bayaan.type.style(11f, FontWeight.Medium),
                    color = colors.textTertiary,
                )
            }
            isInstalled -> if (onDelete != null) DeleteEditionButton(onDelete)
            // Tapping the row resumes the paused download.
            isPaused -> Icon(
                imageVector = Icons.Outlined.PlayArrow,
                contentDescription = strings.get("common:actions.play"),
                tint = colors.text(0.55f),
                modifier = Modifier.size(19.dp),
            )
            else -> Icon(
                imageVector = BayaanMushafIcons.ArrowDown,
                contentDescription = strings.get("common:actions.download"),
                tint = colors.text(0.35f),
                modifier = Modifier.size(16.dp),
            )
        }
    }
}

internal const val DEFAULT_TRANSLATION_ID = "saheeh"

private data class LoadedContentCatalog(
    val defaultIsTafseer: Boolean,
    val translations: List<FfiTranslationCatalogEntry>,
    val tafaseer: List<FfiTafseerCatalogEntry>,
    val translationLanguages: List<String>,
    val languageNames: Map<String, String>,
    val deletableTranslationIds: Set<String>,
)

/**
 * The [DownloadTask] ids Rust/Android downloads emit for a catalog edition:
 * `translation:<safe_id>`, `tafseer_group:<editionId>`, or the raw identifier.
 */
private fun editionTaskIds(identifier: String, isTafseer: Boolean): List<String> {
    val prefix = if (isTafseer) "tafseer_group:" else "translation:"
    val safeId = identifier.replace(Regex("[^A-Za-z0-9._-]"), "_")
    return listOf("$prefix$identifier", "$prefix$safeId", identifier)
}

/** Whether one of the [activeTaskIds] belongs to the edition. */
internal fun isEditionDownloading(
    identifier: String,
    isTafseer: Boolean,
    activeTaskIds: Set<String>,
): Boolean = editionTaskIds(identifier, isTafseer).any { it in activeTaskIds }

/** The download task of the edition, or `null` when none is listed. */
internal fun editionTask(
    identifier: String,
    isTafseer: Boolean,
    tasks: List<DownloadTask>,
): DownloadTask? = editionTaskIds(identifier, isTafseer)
    .firstNotNullOfOrNull { id -> tasks.firstOrNull { it.id == id } }

/** Whole percent of the edition's download; 0 until a task reports a size, or after a failure. */
internal fun editionProgressPercent(
    identifier: String,
    isTafseer: Boolean,
    tasks: List<DownloadTask>,
): Int {
    val task = editionTask(identifier, isTafseer, tasks)
    // A failed task is left from an earlier attempt, not what this request has reached.
    if (task == null || task.state == DownloadState.FAILED) return 0
    val fraction = (if (isTafseer) finishedChapterFraction(task) else null) ?: task.progress
    return (fraction * 100).roundToInt()
}

/**
 * A tafsir counts whole chapters, as RN does, from the group's "done/total" subtitle. Its byte total
 * is an estimate that swings while the long surahs are still arriving.
 */
private fun finishedChapterFraction(task: DownloadTask): Float? {
    val done = task.subtitle.substringBefore('/').toIntOrNull() ?: return null
    val total = task.subtitle.substringAfter('/', "").toIntOrNull()?.takeIf { it > 0 } ?: return null
    return (done.toFloat() / total).coerceIn(0f, 1f)
}

/** Tafaseer with a download that has not finished: running, waiting, paused or failed. */
internal fun incompleteTafseerIds(identifiers: List<String>, tasks: List<DownloadTask>): Set<String> =
    identifiers.filter { id ->
        val task = editionTask(id, isTafseer = true, tasks = tasks)
        task != null && task.state != DownloadState.COMPLETED
    }.toSet()

/** The order in which the next tafseer is picked after a delete: latest download first, as the RN app lists them. */
internal fun tafseerIdsNewestFirst(installed: List<FfiTafseerCatalogEntry>): List<String> =
    installed.sortedByDescending { it.downloadedAtMs ?: Long.MIN_VALUE }.map { it.identifier }

/** An edition whose download was started on this page. */
internal data class RequestedEdition(val identifier: String, val isTafseer: Boolean)

/** [requested] maps an edition to whether its task has been seen underway. */
internal data class RequestedDownloads(
    val requested: Map<RequestedEdition, Boolean>,
    val failed: RequestedEdition?,
)

/**
 * Follows the downloads started on this page. A task that is still `FAILED` from an earlier attempt
 * is not reported: only one that fails after it was seen underway.
 */
internal fun trackRequestedDownloads(
    requested: Map<RequestedEdition, Boolean>,
    tasks: List<DownloadTask>,
    installedIds: Set<String>,
): RequestedDownloads {
    val next = mutableMapOf<RequestedEdition, Boolean>()
    var failed: RequestedEdition? = null
    requested.forEach { (edition, seenUnderway) ->
        val task = editionTask(edition.identifier, edition.isTafseer, tasks)
        when {
            // No task yet; or it was cancelled, or everything was already on disk.
            task == null -> if (!seenUnderway && edition.identifier !in installedIds) next[edition] = false
            task.state == DownloadState.COMPLETED -> Unit
            // Still paused right after the tap: the request is about to resume it.
            task.state == DownloadState.PAUSED && !seenUnderway -> next[edition] = false
            task.state != DownloadState.FAILED -> next[edition] = true
            seenUnderway -> failed = edition
            else -> next[edition] = false
        }
    }
    return RequestedDownloads(next, failed)
}

/** How long a tapped download may stay without a task before its spinner is taken away. */
internal const val DOWNLOAD_ANSWER_TIMEOUT_MS = 10_000L

/** The requests the page is still following, for as long as the process and [DownloadsController] live. */
private object RequestedDownloadMemory {
    private val requests = WeakHashMap<DownloadsController, Map<RequestedEdition, Boolean>>()

    operator fun get(controller: DownloadsController): Map<RequestedEdition, Boolean> =
        requests[controller].orEmpty()

    operator fun set(controller: DownloadsController, requested: Map<RequestedEdition, Boolean>) {
        requests[controller] = requested
    }
}

/**
 * The [remembered] requests as a reopened page follows them: one that has a task by now was taken
 * up, so that a failure that happened meanwhile is reported.
 */
internal fun restoreRequestedDownloads(
    remembered: Map<RequestedEdition, Boolean>,
    tasks: List<DownloadTask>,
): Map<RequestedEdition, Boolean> = remembered.mapValues { (edition, seenUnderway) ->
    seenUnderway || editionTask(edition.identifier, edition.isTafseer, tasks) != null
}

/** The active translations once [deletedId] is gone; [fallbackId] only when none would be left. */
internal fun activeTranslationsAfterDelete(
    current: List<String>,
    deletedId: String,
    fallbackId: String,
): List<String> =
    if (deletedId !in current) current
    else current.filterNot { it == deletedId }.ifEmpty { listOf(fallbackId) }

/** A missing connectivity service counts as online, so the download is still tried. */
private fun isNetworkAvailable(context: Context): Boolean {
    val connectivity = context.getSystemService(ConnectivityManager::class.java) ?: return true
    return runCatching { connectivity.activeNetwork != null }.getOrDefault(true)
}

/**
 * Normalizes catalog language strings (`"Arabic"`, `"English"`, `"Urdu"`, `"ar"`, `"en"`, etc.)
 * into canonical ISO-639 codes matching `develop-ref/components/screens/TranslationsContent.tsx:119-160`.
 */
internal fun normalizeEditionLanguageCode(raw: String): String {
    val trimmed = raw.trim().lowercase()
    if (trimmed.length in 2..3 && trimmed.all { it in 'a'..'z' }) return trimmed
    return EDITION_LANGUAGE_NAME_TO_ISO[trimmed] ?: trimmed
}

private val EDITION_LANGUAGE_NAME_TO_ISO: Map<String, String> = mapOf(
    "arabic" to "ar",
    "english" to "en",
    "urdu" to "ur",
    "bengali" to "bn",
    "bangla" to "bn",
    "turkish" to "tr",
    "french" to "fr",
    "indonesian" to "id",
    "bahasa indonesia" to "id",
    "russian" to "ru",
    "persian" to "fa",
    "farsi" to "fa",
    "spanish" to "es",
    "german" to "de",
    "malay" to "ms",
    "hindi" to "hi",
    "swahili" to "sw",
    "hausa" to "ha",
    "uzbek" to "uz",
    "bosnian" to "bs",
    "dutch" to "nl",
    "malayalam" to "ml",
    "tamil" to "ta",
    "kurdish" to "ku",
    "albanian" to "sq",
    "azerbaijani" to "az",
    "chinese" to "zh",
    "italian" to "it",
    "japanese" to "ja",
    "korean" to "ko",
    "portuguese" to "pt",
    "somali" to "so",
    "swedish" to "sv",
    "thai" to "th",
    "uyghur" to "ug",
    "pashto" to "ps",
    "amharic" to "am",
    "bulgarian" to "bg",
    "czech" to "cs",
    "divehi" to "dv",
    "finnish" to "fi",
    "polish" to "pl",
    "romanian" to "ro",
    "sindhi" to "sd",
    "tajik" to "tg",
    "tatar" to "tt",
    "ukrainian" to "uk",
    "vietnamese" to "vi",
)
