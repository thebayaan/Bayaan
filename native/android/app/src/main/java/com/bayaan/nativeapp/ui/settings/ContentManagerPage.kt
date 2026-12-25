package com.bayaan.nativeapp.ui.settings

import android.content.Context
import android.net.ConnectivityManager
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.PlayArrow
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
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
import androidx.compose.ui.text.style.TextAlign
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
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.home.FeatherMinusCircleVector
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

    fun languageDisplayName(rawCode: String): String {
        val code = normalizeEditionLanguageCode(rawCode)
        val cached = languageNames[code]?.takeIf { it.isNotBlank() }
        return cached ?: strings.get("home:languages.$code", fallback = code.uppercase())
    }

    fun translationRow(entry: FfiTranslationCatalogEntry): EditionRow {
        val title = entry.englishName.ifBlank { entry.name }
        return EditionRow(entry.identifier, title, entry.name.takeIf { it != title }.orEmpty(), entry.language)
    }

    fun tafseerRow(entry: FfiTafseerCatalogEntry): EditionRow {
        val title = strings.get(
            "home:tafseerNames.${entry.identifier}",
            fallback = entry.englishName.ifBlank { entry.name },
        )
        val subtitle = if (strings.language == LanguageCode.EN) {
            entry.name.takeIf { it != title && it != entry.englishName }.orEmpty()
        } else {
            languageDisplayName(entry.language)
        }
        return EditionRow(entry.identifier, title, subtitle, entry.language)
    }

    // RN has the tabs in the title bar.
    val tabs: @Composable () -> Unit = {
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
            modifier = Modifier
                .widthIn(max = 260.dp)
                .testTag("content_manager_tabs"),
        )
    }

    SettingsSubPage(
        title = strings.get("home:translations.title"),
        titleContent = tabs,
        onBack = onBack,
        hideBackButton = hideBackButton,
        scrollable = false,
        modifier = modifier.testTag("settings_content_manager_page"),
    ) {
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
            return@SettingsSubPage
        }

        val isTafseer = activeTab == ContentTab.TAFASEER
        // The first imported surah already counts as installed, so the download task says whether the rest is there.
        val incompleteIds = incompleteTafseerIds(tafaseer.map { it.identifier }, tasks)
        val (installed, remote) = if (isTafseer) {
            tafaseer.partition {
                (it.installState != FfiEditionInstallState.AVAILABLE || it.identifier in installedIds) &&
                    it.identifier !in incompleteIds
            }.let { (here, away) -> here.map(::tafseerRow) to away.map(::tafseerRow) }
        } else {
            translations.partition {
                it.installState != FfiEditionInstallState.AVAILABLE || it.identifier in installedIds
            }.let { (here, away) -> here.map(::translationRow) to away.map(::translationRow) }
        }
        val activeId = if (isTafseer) activeTafseerId else activeTranslationId
        // No card for a tafsir that is not on the phone, as the verse sheet cannot show it either.
        val active = installed.firstOrNull { it.id == activeId } ?: installed.firstOrNull().takeIf { !isTafseer }
        val available = installed.filter { it != active }.sortedBy { it.title.lowercase() }
        val groups = groupEditionsByLanguage(remote, if (isTafseer) tafseerLanguages else translationLanguages)

        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .testTag("content_manager_list"),
            contentPadding = PaddingValues(bottom = bottomClearance + 28.dp),
        ) {
            if (active != null) {
                item(key = "active_$isTafseer") {
                    EditionHeader(
                        strings.get(
                            if (isTafseer) "home:translations.activeTafseer" else "home:translations.activeTranslation",
                        ),
                    )
                    ActiveEditionCard(
                        title = active.title,
                        subtitle = languageDisplayName(active.language),
                        activeBadge = strings.get("home:translations.active"),
                    )
                }
            }
            if (available.isNotEmpty()) {
                item(key = "available_$isTafseer") { EditionHeader(strings.get("home:translations.available")) }
                itemsIndexed(available, key = { _, row -> "installed_${isTafseer}_${row.id}" }) { index, row ->
                    val canDelete = if (isTafseer) {
                        tafaseer.none { it.identifier == row.id && it.installState == FfiEditionInstallState.BUNDLED }
                    } else {
                        row.id in deletableTranslationIds
                    }
                    EditionListRow(
                        testTag = "installed_edition_${row.id}",
                        title = row.title,
                        subtitle = row.subtitle,
                        isInstalled = true,
                        isDownloading = false,
                        isFirst = index == 0,
                        isLast = index == available.lastIndex,
                        onClick = {
                            bridge.update {
                                if (isTafseer) {
                                    it.copy(activeTafaseer = listOf(row.id))
                                } else {
                                    it.copy(activeTranslations = listOf(row.id))
                                }
                            }
                        },
                        onDelete = if (canDelete) {
                            { pendingDelete = PendingEditionDelete(row.id, row.title, isTafseer) }
                        } else {
                            null
                        },
                    )
                }
            }
            groups.forEach { (language, rows) ->
                item(key = "language_${isTafseer}_$language") {
                    EditionHeader(languageDisplayName(language), count = strings.formatNumber(rows.size))
                }
                itemsIndexed(rows, key = { _, row -> "remote_${isTafseer}_${row.id}" }) { index, row ->
                    EditionListRow(
                        testTag = "remote_edition_${row.id}",
                        title = row.title,
                        subtitle = row.subtitle,
                        isInstalled = false,
                        isDownloading = isDownloadBusy(row.id, isTafseer),
                        progressPercent = editionProgressPercent(row.id, isTafseer, tasks),
                        isPaused = editionTask(row.id, isTafseer, tasks)?.state == DownloadState.PAUSED,
                        isFirst = index == 0,
                        isLast = index == rows.lastIndex,
                        onClick = { startDownload(row.id, isTafseer) },
                    )
                }
            }
            if (installed.isEmpty() && remote.isEmpty()) {
                item(key = "empty_$isTafseer") {
                    Text(
                        text = strings.get(
                            if (isTafseer) "home:translations.noTafaseer" else "home:translations.noTranslations",
                        ),
                        style = Bayaan.type.style(13f, FontWeight.Normal),
                        color = colors.textTertiary,
                        textAlign = TextAlign.Center,
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 20.dp),
                    )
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

/** One edition as the list shows it: who wrote it, then the short name where that differs. */
internal data class EditionRow(val id: String, val title: String, val subtitle: String, val language: String)

/** What can be downloaded, by language in the order of [languages]; the languages it does not name come last. */
internal fun groupEditionsByLanguage(
    rows: List<EditionRow>,
    languages: List<String>,
): List<Pair<String, List<EditionRow>>> {
    val byLanguage = rows.groupBy { normalizeEditionLanguageCode(it.language) }
    return (languages + byLanguage.keys).distinct().mapNotNull { code ->
        byLanguage[code]?.let { code to it.sortedBy { row -> row.title.lowercase() } }
    }
}

@Composable
private fun EditionHeader(title: String, count: String? = null) {
    Row(
        modifier = Modifier.padding(top = if (count == null) 12.dp else 20.dp, bottom = if (count == null) 6.dp else 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        SettingsSectionHeader(
            title = title,
            useTertiaryColor = true,
            topPadding = 0.dp,
            bottomPadding = 0.dp,
            horizontalPadding = 18.dp,
            modifier = Modifier.weight(1f, fill = false),
        )
        if (count != null) {
            Text(
                text = count,
                style = Bayaan.type.style(10f, FontWeight.Normal),
                color = Bayaan.colors.textTertiary,
                // The heading's own margin stands between them.
                modifier = Modifier.offset(x = (-12).dp),
            )
        }
    }
}

@Composable
private fun ActiveEditionCard(title: String, subtitle: String, activeBadge: String) {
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
                Text(
                    text = subtitle,
                    style = Bayaan.type.style(11.5f, FontWeight.Normal),
                    color = colors.textTertiary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(top = 2.dp),
                )
            }
            Text(
                text = activeBadge,
                style = Bayaan.type.style(10.5f, FontWeight.SemiBold),
                color = colors.textSecondary,
                modifier = Modifier
                    .padding(start = 10.dp)
                    .background(colors.text(0.08f), RoundedCornerShape(8.dp))
                    .padding(horizontal = 10.dp, vertical = 4.dp),
            )
        }
    }
}

@Composable
private fun EditionListRow(
    title: String,
    subtitle: String,
    isInstalled: Boolean,
    isDownloading: Boolean,
    isFirst: Boolean,
    isLast: Boolean,
    onClick: () -> Unit,
    testTag: String,
    onDelete: (() -> Unit)? = null,
    isPaused: Boolean = false,
    progressPercent: Int = 0,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val top = if (isFirst) 12.dp else 0.dp
    val bottom = if (isLast) 12.dp else 0.dp

    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp)
            .testTag(testTag),
        shape = RoundedCornerShape(topStart = top, topEnd = top, bottomStart = bottom, bottomEnd = bottom),
        color = SettingsTokens.cardFill(),
        tonalElevation = 0.dp,
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(enabled = !isDownloading, role = Role.Button, onClick = onClick)
                    .heightIn(min = 44.dp)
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
                    if (subtitle.isNotBlank()) {
                        Text(
                            text = subtitle,
                            style = Bayaan.type.style(11.5f, FontWeight.Normal),
                            color = colors.textTertiary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(top = 1.dp),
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
                        Text(
                            text = strings.localizeDigits("$progressPercent%"),
                            style = Bayaan.type.style(11f, FontWeight.Medium),
                            color = colors.textTertiary,
                            modifier = Modifier.padding(start = 6.dp),
                        )
                    }
                    isInstalled -> if (onDelete != null) {
                        Icon(
                            imageVector = FeatherMinusCircleVector,
                            contentDescription = strings.get("common:actions.delete"),
                            tint = colors.text(0.25f),
                            modifier = Modifier
                                .clip(CircleShape)
                                .clickable(role = Role.Button, onClick = onDelete)
                                .padding(8.dp)
                                .size(14.dp),
                        )
                    }
                    // Tapping the row resumes the paused download.
                    isPaused -> Icon(
                        imageVector = Icons.Outlined.PlayArrow,
                        contentDescription = strings.get("common:actions.play"),
                        tint = colors.text(0.35f),
                        modifier = Modifier.size(16.dp),
                    )
                    else -> Icon(
                        imageVector = BayaanMushafIcons.ArrowDown,
                        contentDescription = strings.get("common:actions.download"),
                        tint = colors.text(0.35f),
                        modifier = Modifier.size(16.dp),
                    )
                }
            }
            if (!isLast) {
                GroupedDivider(insetStart = 14.dp, insetEnd = 14.dp)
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
