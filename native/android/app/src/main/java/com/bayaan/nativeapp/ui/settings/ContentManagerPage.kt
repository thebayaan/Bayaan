package com.bayaan.nativeapp.ui.settings

import android.content.Context
import android.net.ConnectivityManager
import androidx.compose.foundation.BorderStroke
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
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
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.core.ffi.FfiTafseerCatalogEntry
import com.bayaan.core.ffi.FfiTranslationCatalogEntry
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.math.roundToInt
import java.util.WeakHashMap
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
    var tafseerLanguages by remember { mutableStateOf<List<String>>(emptyList()) }
    var languageNames by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var deletableTranslationIds by remember { mutableStateOf<Set<String>>(emptySet()) }
    var loading by remember { mutableStateOf(true) }
    var selectedTranslationLang by remember { mutableStateOf<String?>(null) }
    var selectedTafseerLang by remember { mutableStateOf<String?>(null) }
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
            val tfSorted = if (tfRawCodes.isEmpty()) {
                emptyList()
            } else {
                val base = runCatching { eng.translationLanguageCodesForPickerInLanguage(tfRawCodes, ffiLang) }
                    .getOrNull() ?: tfRawCodes.sorted()
                if (strings.language == LanguageCode.AR && "ar" in base) {
                    listOf("ar") + base.filter { it != "ar" }
                } else {
                    base
                }
            }

            val allCodes = (trSorted + tfSorted).distinct()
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
                tafseerLanguages = tfSorted,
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
        tafseerLanguages = loaded.tafseerLanguages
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

    val effectiveTranslationLang = selectedTranslationLang?.takeIf { it in translationLanguages }
        ?: translationLanguages.firstOrNull()
    val effectiveTafseerLang = selectedTafseerLang?.takeIf { it in tafseerLanguages }
        ?: if (strings.language == LanguageCode.AR && "ar" in tafseerLanguages) {
            "ar"
        } else {
            tafseerLanguages.firstOrNull()
        }

    fun languageDisplayName(rawCode: String): String {
        val code = normalizeEditionLanguageCode(rawCode)
        val cached = languageNames[code]?.takeIf { it.isNotBlank() }
        return cached ?: strings.get("home:languages.$code", fallback = code.uppercase())
    }

    SettingsSubPage(
        title = strings.get("home:translations.title"),
        onBack = onBack,
        hideBackButton = hideBackButton,
        scrollable = false,
        modifier = modifier.testTag("settings_content_manager_page"),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
        ) {
            BayaanSegmentedControl(
                options = listOf(
                    ContentTab.TRANSLATIONS to strings.get("common:terms.translations"),
                    ContentTab.TAFASEER to strings.get("common:terms.tafaseer"),
                ),
                selected = activeTab,
                onSelect = {
                    hasUserSwitchedTab = true
                    activeTab = it
                },
                modifier = Modifier.testTag("content_manager_tabs"),
            )
        }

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
            val installedTranslations = translations.filter {
                it.installState != FfiEditionInstallState.AVAILABLE || it.identifier in installedIds
            }
            val activeEntry = translations.firstOrNull { it.identifier == activeTranslationId }
                ?: installedTranslations.firstOrNull()
            val remoteForLanguage = translations.filter {
                normalizeEditionLanguageCode(it.language) == effectiveTranslationLang &&
                    it.installState == FfiEditionInstallState.AVAILABLE &&
                    it.identifier !in installedIds
            }

            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(bottom = bottomClearance + 28.dp),
            ) {
                if (activeEntry != null) {
                    item(key = "active_tr") {
                        SettingsSectionHeader(strings.get("home:translations.activeTranslation"))
                        ActiveEditionCard(
                            title = activeEntry.name.ifBlank { activeEntry.englishName },
                            subtitle = "${activeEntry.englishName} · ${languageDisplayName(activeEntry.language)}",
                            activeBadge = strings.get("home:translations.active"),
                        )
                    }
                }

                if (installedTranslations.isNotEmpty()) {
                    item(key = "available_tr_header") {
                        SettingsSectionHeader(strings.get("home:translations.available"))
                    }
                    itemsIndexed(
                        items = installedTranslations,
                        key = { _, item -> "inst_tr_${item.identifier}" },
                    ) { idx, item ->
                        val isSelected = item.identifier == activeTranslationId
                        val canDelete = item.identifier in deletableTranslationIds

                        EditionListRow(
                            testTag = "installed_edition_${item.identifier}",
                            title = item.name.ifBlank { item.englishName },
                            subtitle = "${item.englishName} · ${languageDisplayName(item.language)}",
                            isSelected = isSelected,
                            isInstalled = true,
                            isDownloading = false,
                            canDelete = canDelete,
                            isFirst = idx == 0,
                            isLast = idx == installedTranslations.lastIndex,
                            onSelect = {
                                bridge.update { it.copy(activeTranslations = listOf(item.identifier)) }
                            },
                            onDownload = null,
                            onDelete = if (canDelete) {
                                {
                                    pendingDelete = PendingEditionDelete(
                                        identifier = item.identifier,
                                        displayName = item.name.ifBlank { item.englishName },
                                        isTafseer = false,
                                    )
                                }
                            } else null,
                        )
                    }
                }

                if (translationLanguages.isNotEmpty()) {
                    item(key = "tr_lang_chips") {
                        Spacer(Modifier.height(14.dp))
                        LanguageFilterStrip(
                            codes = translationLanguages,
                            selectedCode = effectiveTranslationLang,
                            displayName = ::languageDisplayName,
                            onSelect = { selectedTranslationLang = it },
                        )
                    }
                }

                if (remoteForLanguage.isEmpty() && installedTranslations.isEmpty()) {
                    item(key = "tr_empty") {
                        Text(
                            text = strings.get("home:translations.noTranslations"),
                            style = Bayaan.type.style(14f, FontWeight.Medium),
                            color = colors.text(0.55f),
                            modifier = Modifier.padding(horizontal = 18.dp, vertical = 20.dp),
                        )
                    }
                } else if (remoteForLanguage.isNotEmpty()) {
                    item(key = "remote_tr_spacer") { Spacer(Modifier.height(8.dp)) }
                    itemsIndexed(
                        items = remoteForLanguage,
                        key = { _, item -> "rem_tr_${item.identifier}" },
                    ) { idx, item ->
                        val isDownloading = isDownloadBusy(item.identifier, isTafseer = false)
                        EditionListRow(
                            testTag = "remote_edition_${item.identifier}",
                            title = item.name.ifBlank { item.englishName },
                            subtitle = item.englishName,
                            isSelected = false,
                            isInstalled = false,
                            isDownloading = isDownloading,
                            progressPercent = editionProgressPercent(item.identifier, false, tasks),
                            isPaused = editionTask(item.identifier, false, tasks)?.state == DownloadState.PAUSED,
                            canDelete = false,
                            isFirst = idx == 0,
                            isLast = idx == remoteForLanguage.lastIndex,
                            onSelect = null,
                            onDownload = { startDownload(item.identifier, isTafseer = false) },
                            onDelete = null,
                        )
                    }
                }
            }
        } else {
            // Tafaseer Tab (20 canonical editions hydrated from Rust)
            // The first imported surah already counts as installed, so the download task says
            // whether the rest is there.
            val incompleteIds = incompleteTafseerIds(tafaseer.map { it.identifier }, tasks)
            val installedTafaseer = tafaseer.filter {
                (it.installState != FfiEditionInstallState.AVAILABLE || it.identifier in installedIds) &&
                    it.identifier !in incompleteIds
            }
            // No card for a choice that is not on the phone, as the verse sheet cannot show it either.
            val activeEntry = installedTafaseer.firstOrNull { it.identifier == activeTafseerId }
            val remoteForLanguage = tafaseer.filter {
                normalizeEditionLanguageCode(it.language) == effectiveTafseerLang &&
                    (
                        (it.installState == FfiEditionInstallState.AVAILABLE && it.identifier !in installedIds) ||
                            it.identifier in incompleteIds
                        )
            }

            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(bottom = bottomClearance + 28.dp),
            ) {
                if (activeEntry != null) {
                    item(key = "active_tf") {
                        val localizedName = strings.get(
                            "home:tafseerNames.${activeEntry.identifier}",
                            fallback = activeEntry.name.ifBlank { activeEntry.englishName },
                        )
                        SettingsSectionHeader(strings.get("home:translations.activeTafseer"))
                        ActiveEditionCard(
                            title = localizedName,
                            subtitle = listOfNotNull(
                                activeEntry.authorName?.takeIf { it.isNotBlank() },
                                languageDisplayName(activeEntry.language),
                            ).joinToString(" · "),
                            activeBadge = strings.get("home:translations.active"),
                        )
                    }
                }

                if (installedTafaseer.isNotEmpty()) {
                    item(key = "available_tf_header") {
                        SettingsSectionHeader(strings.get("home:translations.available"))
                    }
                    itemsIndexed(
                        items = installedTafaseer,
                        key = { _, item -> "inst_tf_${item.identifier}" },
                    ) { idx, item ->
                        val isSelected = item.identifier == activeTafseerId
                        val canDelete = item.installState != FfiEditionInstallState.BUNDLED
                        val localizedName = strings.get(
                            "home:tafseerNames.${item.identifier}",
                            fallback = item.name.ifBlank { item.englishName },
                        )
                        EditionListRow(
                            testTag = "installed_edition_${item.identifier}",
                            title = localizedName,
                            subtitle = listOfNotNull(
                                item.authorName?.takeIf { it.isNotBlank() },
                                languageDisplayName(item.language),
                            ).joinToString(" · "),
                            isSelected = isSelected,
                            isInstalled = true,
                            isDownloading = false,
                            canDelete = canDelete,
                            isFirst = idx == 0,
                            isLast = idx == installedTafaseer.lastIndex,
                            onSelect = {
                                bridge.update { it.copy(activeTafaseer = listOf(item.identifier)) }
                            },
                            onDownload = null,
                            onDelete = if (canDelete) {
                                {
                                    pendingDelete = PendingEditionDelete(
                                        identifier = item.identifier,
                                        displayName = localizedName,
                                        isTafseer = true,
                                    )
                                }
                            } else null,
                        )
                    }
                }

                if (tafseerLanguages.isNotEmpty()) {
                    item(key = "tf_lang_chips") {
                        Spacer(Modifier.height(14.dp))
                        LanguageFilterStrip(
                            codes = tafseerLanguages,
                            selectedCode = effectiveTafseerLang,
                            displayName = ::languageDisplayName,
                            onSelect = { selectedTafseerLang = it },
                        )
                    }
                }

                if (remoteForLanguage.isEmpty() && installedTafaseer.isEmpty()) {
                    item(key = "tf_empty") {
                        Text(
                            text = strings.get("home:translations.noTafaseer"),
                            style = Bayaan.type.style(14f, FontWeight.Medium),
                            color = colors.text(0.55f),
                            modifier = Modifier.padding(horizontal = 18.dp, vertical = 20.dp),
                        )
                    }
                } else if (remoteForLanguage.isNotEmpty()) {
                    item(key = "remote_tf_spacer") { Spacer(Modifier.height(8.dp)) }
                    itemsIndexed(
                        items = remoteForLanguage,
                        key = { _, item -> "rem_tf_${item.identifier}" },
                    ) { idx, item ->
                        val isDownloading = isDownloadBusy(item.identifier, isTafseer = true)
                        val localizedName = strings.get(
                            "home:tafseerNames.${item.identifier}",
                            fallback = item.name.ifBlank { item.englishName },
                        )
                        EditionListRow(
                            testTag = "remote_edition_${item.identifier}",
                            title = localizedName,
                            subtitle = item.authorName?.takeIf { it.isNotBlank() } ?: item.englishName,
                            isSelected = false,
                            isInstalled = false,
                            isDownloading = isDownloading,
                            progressPercent = editionProgressPercent(item.identifier, true, tasks),
                            isPaused = editionTask(item.identifier, true, tasks)?.state == DownloadState.PAUSED,
                            canDelete = false,
                            isFirst = idx == 0,
                            isLast = idx == remoteForLanguage.lastIndex,
                            onSelect = null,
                            onDownload = { startDownload(item.identifier, isTafseer = true) },
                            onDelete = null,
                        )
                    }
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

@Composable
private fun ActiveEditionCard(
    title: String,
    subtitle: String,
    activeBadge: String,
) {
    val colors = Bayaan.colors
    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp),
        shape = RoundedCornerShape(SettingsTokens.CardRadiusPhone),
        color = SettingsTokens.cardFill(),
        border = BorderStroke(1.25.dp, colors.text(0.24f)),
        tonalElevation = 0.dp,
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = title,
                    style = Bayaan.type.style(15f, FontWeight.SemiBold),
                    color = colors.text,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                if (subtitle.isNotBlank()) {
                    Spacer(Modifier.height(2.dp))
                    Text(
                        text = subtitle,
                        style = Bayaan.type.style(12.5f, FontWeight.Normal),
                        color = colors.text(0.58f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            Spacer(Modifier.width(10.dp))
            Surface(
                shape = RoundedCornerShape(999.dp),
                color = colors.readablePrimary.copy(alpha = 0.14f),
                tonalElevation = 0.dp,
            ) {
                Text(
                    text = activeBadge,
                    style = Bayaan.type.style(11.5f, FontWeight.SemiBold),
                    color = colors.readablePrimary,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                )
            }
        }
    }
}

@Composable
private fun LanguageFilterStrip(
    codes: List<String>,
    selectedCode: String?,
    displayName: (String) -> String,
    onSelect: (String) -> Unit,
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
        codes.forEach { code ->
            val selected = code == selectedCode
            Surface(
                modifier = Modifier
                    .clip(RoundedCornerShape(999.dp))
                    .selectable(selected = selected, role = Role.Tab) { onSelect(code) },
                shape = RoundedCornerShape(999.dp),
                color = if (selected) colors.text else colors.text(0.06f),
                border = if (selected) null else SettingsTokens.cardBorder(),
                tonalElevation = 0.dp,
            ) {
                Text(
                    text = displayName(code),
                    style = Bayaan.type.style(12.5f, if (selected) FontWeight.SemiBold else FontWeight.Medium),
                    color = if (selected) colors.background else colors.text(0.75f),
                    modifier = Modifier.padding(horizontal = 13.dp, vertical = 7.dp),
                )
            }
        }
    }
}

@Composable
private fun EditionListRow(
    title: String,
    subtitle: String,
    isSelected: Boolean,
    isInstalled: Boolean,
    isDownloading: Boolean,
    canDelete: Boolean,
    isFirst: Boolean,
    isLast: Boolean,
    onSelect: (() -> Unit)?,
    onDownload: (() -> Unit)?,
    onDelete: (() -> Unit)?,
    testTag: String,
    isPaused: Boolean = false,
    progressPercent: Int = 0,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val shape = when {
        isFirst && isLast -> RoundedCornerShape(SettingsTokens.CardRadiusPhone)
        isFirst -> RoundedCornerShape(topStart = SettingsTokens.CardRadiusPhone, topEnd = SettingsTokens.CardRadiusPhone)
        isLast -> RoundedCornerShape(bottomStart = SettingsTokens.CardRadiusPhone, bottomEnd = SettingsTokens.CardRadiusPhone)
        else -> RoundedCornerShape(0.dp)
    }

    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp)
            .testTag(testTag),
        shape = shape,
        color = if (isSelected) colors.text(0.08f) else SettingsTokens.cardFill(),
        tonalElevation = 0.dp,
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .let { base ->
                        val click = onSelect ?: onDownload
                        if (click != null && !isDownloading) base.clickable(role = Role.Button, onClick = click) else base
                    }
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = title,
                        style = Bayaan.type.style(14.5f, if (isSelected) FontWeight.SemiBold else FontWeight.Medium),
                        color = colors.text,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (subtitle.isNotBlank()) {
                        Spacer(Modifier.height(2.dp))
                        Text(
                            text = subtitle,
                            style = Bayaan.type.style(12f, FontWeight.Normal),
                            color = colors.text(0.55f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                Spacer(Modifier.width(8.dp))
                when {
                    isDownloading -> {
                        CircularProgressIndicator(
                            modifier = Modifier
                                .size(18.dp)
                                .testTag("edition_downloading_spinner"),
                            strokeWidth = 2.dp,
                            color = colors.readablePrimary,
                        )
                        Spacer(Modifier.width(6.dp))
                        Text(
                            text = strings.localizeDigits("$progressPercent%"),
                            style = Bayaan.type.style(12f, FontWeight.Medium),
                            color = colors.text(0.55f),
                        )
                    }
                    isInstalled -> {
                        if (canDelete && onDelete != null) {
                            IconButton(
                                onClick = onDelete,
                                modifier = Modifier.size(34.dp),
                            ) {
                                Icon(
                                    imageVector = SettingsVectors.Trash2,
                                    contentDescription = strings.get("common:actions.delete"),
                                    tint = colors.text(0.55f),
                                    modifier = Modifier.size(18.dp),
                                )
                            }
                        }
                        if (isSelected) {
                            Icon(
                                imageVector = SettingsVectors.CheckCircle,
                                contentDescription = null,
                                tint = colors.readablePrimaryIcon,
                                modifier = Modifier.size(20.dp),
                            )
                        }
                    }
                    // Tapping the row resumes the paused download.
                    isPaused -> {
                        Icon(
                            imageVector = Icons.Outlined.PlayArrow,
                            contentDescription = strings.get("common:actions.play"),
                            tint = colors.text(0.55f),
                            modifier = Modifier.size(19.dp),
                        )
                    }
                    else -> {
                        Icon(
                            imageVector = SettingsVectors.Download,
                            contentDescription = strings.get("common:actions.download"),
                            tint = colors.text(0.55f),
                            modifier = Modifier.size(19.dp),
                        )
                    }
                }
            }
            if (!isLast) {
                GroupedDivider(insetStart = 14.dp)
            }
        }
    }
}

internal const val DEFAULT_TRANSLATION_ID = "saheeh"

private data class LoadedContentCatalog(
    val defaultIsTafseer: Boolean,
    val translations: List<FfiTranslationCatalogEntry>,
    val tafaseer: List<FfiTafseerCatalogEntry>,
    val translationLanguages: List<String>,
    val tafseerLanguages: List<String>,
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
