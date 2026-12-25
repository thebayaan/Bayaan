package com.bayaan.nativeapp.ui.settings

import android.content.Context
import android.util.Log
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Pause
import androidx.compose.material.icons.outlined.PlayArrow
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.work.WorkManager
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiStorageCategoryId
import com.bayaan.core.ffi.FfiStoragePaths
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.AudioFocusCoordinator
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.media.BayaanPlaybackController
import com.bayaan.nativeapp.media.PlaybackSessionStore
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

private enum class StorageConfirmAction {
    REMOVE_DOWNLOADS,
    CLEAR_CACHE,
}

/**
 * Production 5-segment Storage screen matching `develop-ref/app/(tabs)/(d.settings)/storage.tsx`
 * and Android `IR-AND-002` safe cache clearing (protects `bayaan_data/`, `user-recitations/`,
 * `qcf-fonts/`, `SQLite/`, `sentry/`, `bayaan-car/`, `code_cache/`, `androidx.work/`, plus `.part`
 * orphan sweep).
 */
@Composable
fun StoragePage(
    downloads: DownloadsController?,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    hideBackButton: Boolean = false,
    engine: BayaanEngine? = null,
    storagePathsOverride: FfiStoragePaths? = null,
    initialSnapshot: SafeStorageSnapshot? = null,
    onStopAndResetPlayer: (suspend () -> Unit)? = null,
) {
    val context = LocalContext.current
    val app = context.applicationContext as? BayaanApplication
    val resolvedEngine = engine ?: app?.nativeEngine?.engine
    val paths = remember(context, storagePathsOverride) {
        storagePathsOverride ?: SafeStorageManager.buildPaths(context)
    }
    val scope = rememberCoroutineScope()
    val strings = LocalBayaanStrings.current

    var snapshot by remember(initialSnapshot) { mutableStateOf(initialSnapshot) }
    var isLoading by remember(initialSnapshot) { mutableStateOf(initialSnapshot == null) }
    var activeAction by remember { mutableStateOf<StorageConfirmAction?>(null) }
    var confirmAction by remember { mutableStateOf<StorageConfirmAction?>(null) }
    var feedbackBanner by remember { mutableStateOf<Pair<String, Boolean>?>(null) }

    val tasks by downloads?.tasks?.collectAsState() ?: remember { mutableStateOf(emptyList()) }

    suspend fun stopAndResetPlayer(resetSettings: Boolean = false) {
        if (onStopAndResetPlayer != null) {
            onStopAndResetPlayer()
        } else {
            app?.let { host ->
                if (resetSettings) {
                    resetPlayerForClearCache(host.playerBridge, resolvedEngine, host.repository, host.audioFocusCoordinator)
                }
                stopPlayerSequentially(host.playerBridge)
            }
        }
    }

    fun reloadUsage() {
        val eng = resolvedEngine ?: run {
            isLoading = false
            return
        }
        scope.launch {
            isLoading = snapshot == null
            val fresh = withContext(Dispatchers.IO) {
                runCatching { SafeStorageManager.loadUsageSummary(paths, eng) }.getOrNull()
            }
            if (fresh != null) {
                snapshot = fresh
            }
            isLoading = false
        }
    }

    LaunchedEffect(resolvedEngine, paths, initialSnapshot) {
        if (initialSnapshot == null) {
            reloadUsage()
        }
    }

    val isClearing = activeAction != null

    StoragePageContent(
        snapshot = snapshot,
        isLoading = isLoading,
        isClearingDownloads = activeAction == StorageConfirmAction.REMOVE_DOWNLOADS,
        isClearingCache = activeAction == StorageConfirmAction.CLEAR_CACHE,
        feedbackBanner = feedbackBanner,
        activeDownloads = tasks.filter { it.state != DownloadState.COMPLETED },
        downloads = downloads,
        engine = resolvedEngine,
        hideBackButton = hideBackButton,
        onBack = onBack,
        onRequestRemoveDownloads = { confirmAction = StorageConfirmAction.REMOVE_DOWNLOADS },
        onRequestClearCache = { confirmAction = StorageConfirmAction.CLEAR_CACHE },
        modifier = modifier,
    )

    when (confirmAction) {
        StorageConfirmAction.REMOVE_DOWNLOADS -> {
            SettingsConfirmDialog(
                title = strings.get("settings:storage.removeDownloadsTitle"),
                message = strings.get("settings:storage.removeDownloadsConfirm"),
                confirmLabel = strings.get("common:actions.remove"),
                cancelLabel = strings.get("common:actions.cancel"),
                destructive = true,
                onDismiss = { confirmAction = null },
                onConfirm = {
                    confirmAction = null
                    val eng = resolvedEngine ?: return@SettingsConfirmDialog
                    if (isClearing) return@SettingsConfirmDialog
                    activeAction = StorageConfirmAction.REMOVE_DOWNLOADS
                    feedbackBanner = null
                    scope.launch {
                        val ok = withContext(Dispatchers.IO) {
                            runCatching {
                                SafeStorageManager.safeRemoveAllDownloads(
                                    paths = paths,
                                    engine = eng,
                                    onCancelActiveDownloads = {
                                        downloads?.let { ctrl ->
                                            ctrl.tasks.value
                                                .filter { it.state != DownloadState.COMPLETED }
                                                .forEach { task -> ctrl.cancel(task.id) }
                                        }
                                        cancelQueuedSurahDownloads(context)
                                    },
                                    onStopAndResetPlayer = { stopAndResetPlayer() },
                                )
                                true
                            }.getOrDefault(false)
                        }
                        activeAction = null
                        feedbackBanner = if (ok) {
                            strings.get("settings:storage.removeDownloadsSuccess") to false
                        } else {
                            strings.get("settings:storage.removeDownloadsError") to true
                        }
                        reloadUsage()
                    }
                },
            )
        }

        StorageConfirmAction.CLEAR_CACHE -> {
            SettingsConfirmDialog(
                title = strings.get("settings:storage.clearCacheTitle"),
                message = strings.get("settings:storage.clearCacheConfirm"),
                confirmLabel = strings.get("common:actions.clear"),
                cancelLabel = strings.get("common:actions.cancel"),
                destructive = true,
                onDismiss = { confirmAction = null },
                onConfirm = {
                    confirmAction = null
                    val eng = resolvedEngine ?: return@SettingsConfirmDialog
                    if (isClearing) return@SettingsConfirmDialog
                    activeAction = StorageConfirmAction.CLEAR_CACHE
                    feedbackBanner = null
                    scope.launch {
                        val ok = withContext(Dispatchers.IO) {
                            runCatching {
                                SafeStorageManager.safeClearCache(
                                    paths = paths,
                                    engine = eng,
                                    onStopAndResetPlayer = { stopAndResetPlayer(resetSettings = true) },
                                )
                                true
                            }.getOrDefault(false)
                        }
                        activeAction = null
                        feedbackBanner = if (ok) {
                            strings.get("settings:storage.clearCacheSuccess") to false
                        } else {
                            strings.get("settings:storage.clearCacheError") to true
                        }
                        reloadUsage()
                    }
                },
            )
        }

        null -> Unit
    }
}

/**
 * Pure presentation surface for the 5-segment Storage screen matching
 * `develop-ref/app/(tabs)/(d.settings)/storage.tsx` 1:1:
 * - Breakdown bar (`8.dp`) + 5 open legend rows directly on `colors.background` (`24.dp` H padding,
 *   ZERO wrapping card, ZERO horizontal dividers).
 * - Two separate `14.dp`-radius monochrome action cards (`Remove` / `Clear` solid `colors.text` buttons,
 *   neutral titles, ZERO icon badges, ZERO red row labels).
 */
@Composable
fun StoragePageContent(
    snapshot: SafeStorageSnapshot?,
    isLoading: Boolean,
    isClearingDownloads: Boolean,
    isClearingCache: Boolean,
    feedbackBanner: Pair<String, Boolean>?,
    activeDownloads: List<DownloadTask>,
    downloads: DownloadsController?,
    engine: BayaanEngine?,
    hideBackButton: Boolean,
    onBack: () -> Unit,
    onRequestRemoveDownloads: () -> Unit,
    onRequestClearCache: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val scope = rememberCoroutineScope()
    val rowActionLock = remember { Mutex() }
    // A tafseer group is up to 114 engine calls, too slow for the click handler. The actions still
    // run one at a time, in the order tapped, and finish if the page is left.
    fun runRowAction(action: () -> Unit) {
        scope.launch(start = CoroutineStart.UNDISPATCHED) {
            withContext(NonCancellable) {
                rowActionLock.withLock { withContext(Dispatchers.IO) { action() } }
            }
        }
    }
    val isClearing = isClearingDownloads || isClearingCache
    val ffiLang = if (strings.language == LanguageCode.AR) FfiLanguageCode.AR else FfiLanguageCode.EN
    val hasTafseerDownload = activeDownloads.any {
        it.id.startsWith(TAFSEER_GROUP_PREFIX) || it.title.startsWith("Tafseer ", ignoreCase = true)
    }
    var tafseerNamesById by remember(engine, ffiLang) { mutableStateOf<Map<String, String>>(emptyMap()) }
    LaunchedEffect(engine, ffiLang, hasTafseerDownload) {
        if (!hasTafseerDownload || engine == null) return@LaunchedEffect
        val loaded = withContext(Dispatchers.IO) {
            runCatching {
                engine.listTafseerCatalog(ffiLang).associate { entry ->
                    entry.identifier to entry.name.ifBlank { entry.englishName }
                }
            }.getOrDefault(emptyMap())
        }
        if (loaded.isNotEmpty()) {
            tafseerNamesById = loaded
        }
    }

    SettingsSubPage(
        title = strings.get("settings:layout.storage"),
        onBack = onBack,
        hideBackButton = hideBackButton,
        modifier = modifier.testTag("settings_storage_page"),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp, vertical = 20.dp),
        ) {
            if (feedbackBanner != null) {
                val (msg, isError) = feedbackBanner
                Surface(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(bottom = 16.dp),
                    shape = RoundedCornerShape(12.dp),
                    color = if (isError) colors.error.copy(alpha = 0.12f)
                    else colors.text(0.06f),
                    tonalElevation = 0.dp,
                    shadowElevation = 0.dp,
                ) {
                    Text(
                        text = msg,
                        style = Bayaan.type.style(13.5f, FontWeight.Medium),
                        color = if (isError) colors.error else colors.text,
                        modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
                    )
                }
            }

            // Section 1: STORAGE BREAKDOWN (open layout directly on background, zero card/dividers)
            StorageSectionLabel(strings.get("settings:storage.breakdownHeader"))

            when {
                isLoading && snapshot == null -> {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 32.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(24.dp),
                            strokeWidth = 2.dp,
                            color = colors.text(0.65f),
                        )
                        Text(
                            text = strings.get("settings:storage.loading"),
                            style = Bayaan.type.style(13.5f, FontWeight.Normal),
                            color = colors.textSecondary,
                        )
                    }
                }

                snapshot == null -> {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 40.dp)
                            .testTag("storage_load_error"),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Icon(
                            imageVector = SettingsVectors.AlertCircle,
                            contentDescription = null,
                            tint = colors.error,
                            modifier = Modifier.size(48.dp),
                        )
                        Text(
                            text = strings.get("content:errors.storageLoadFailed"),
                            style = Bayaan.type.style(14f, FontWeight.Normal, lineHeight = 20f),
                            color = colors.textSecondary,
                            textAlign = TextAlign.Center,
                        )
                    }
                }

                else -> {
                    StorageFiveSegmentBar(
                        snapshot = snapshot,
                        modifier = Modifier
                            .fillMaxWidth()
                            .testTag("storage_five_segment_bar"),
                    )
                    Spacer(Modifier.height(24.dp))
                    Column(
                        modifier = Modifier.fillMaxWidth(),
                        verticalArrangement = Arrangement.spacedBy(16.dp),
                    ) {
                        snapshot.categories.forEach { cat ->
                            val bytes = snapshot.bytesFor(cat.id)
                            val dotColor = if (cat.id == FfiStorageCategoryId.FREE && colors.isDark) {
                                colors.text(0.14f)
                            } else {
                                parseHexColor(cat.colorHex, Color(0xFF8E8E93))
                            }
                            val label = strings.get(cat.labelI18nKey)
                            val formattedSize = StorageCalculator.formatBytesLocalized(bytes, engine, strings)
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .testTag("storage_legend_${cat.key}"),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                ColorDot(color = dotColor, size = 10.dp)
                                Spacer(Modifier.width(12.dp))
                                Text(
                                    text = label,
                                    style = Bayaan.type.style(13.5f, FontWeight.Normal),
                                    color = colors.text(0.85f),
                                    modifier = Modifier.weight(1f),
                                )
                                Text(
                                    text = formattedSize,
                                    style = Bayaan.type.style(13.5f, FontWeight.Medium),
                                    color = colors.text(0.85f),
                                )
                            }
                        }
                    }
                }
            }

            Spacer(Modifier.height(32.dp))

            // Section 2: MANAGE STORAGE (two separate 14dp cards with monochrome solid buttons)
            StorageSectionLabel(strings.get("settings:storage.manageHeader"))

            StorageManageActionCard(
                title = strings.get("settings:storage.removeDownloadsTitle"),
                description = strings.get("settings:storage.removeDownloadsDescription"),
                buttonLabel = strings.get("common:actions.remove"),
                enabled = !isClearing,
                busy = isClearingDownloads,
                onClick = onRequestRemoveDownloads,
                buttonTestTag = "storage_remove_downloads_row",
            )

            Spacer(Modifier.height(12.dp))

            StorageManageActionCard(
                title = strings.get("settings:storage.clearCacheTitle"),
                description = strings.get("settings:storage.clearCacheDescription"),
                buttonLabel = strings.get("common:actions.clear"),
                enabled = !isClearing,
                busy = isClearingCache,
                onClick = onRequestClearCache,
                buttonTestTag = "storage_clear_cache_row",
            )

            if (activeDownloads.isNotEmpty() && downloads != null) {
                Spacer(Modifier.height(28.dp))
                StorageSectionLabel(strings.get("common:terms.downloads"))
                Surface(
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(SettingsTokens.CardRadiusPhone),
                    color = SettingsTokens.cardFill(),
                    border = SettingsTokens.cardBorder(),
                    tonalElevation = 0.dp,
                    shadowElevation = 0.dp,
                ) {
                    Column(modifier = Modifier.fillMaxWidth()) {
                        activeDownloads.forEachIndexed { idx, task ->
                            val failed = task.state == DownloadState.FAILED
                            val statusLine = if (failed) {
                                strings.get("home:translations.downloadFailedTitle")
                            } else {
                                downloadTaskByteLabel(task, engine, strings)
                            }
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 16.dp, vertical = 12.dp),
                            ) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            text = resolveLocalizedDownloadTaskTitle(
                                                task = task,
                                                strings = strings,
                                                tafseerNamesById = tafseerNamesById,
                                            ),
                                            style = Bayaan.type.style(13.5f, FontWeight.SemiBold),
                                            color = colors.text(0.85f),
                                        )
                                        if (statusLine.isNotEmpty()) {
                                            Text(
                                                text = statusLine,
                                                style = Bayaan.type.style(11.5f, FontWeight.Normal),
                                                color = if (failed) colors.error else colors.textTertiary,
                                            )
                                        }
                                    }
                                    if (task.state == DownloadState.RUNNING) {
                                        IconButton(onClick = { runRowAction { downloads.pause(task.id) } }) {
                                            Icon(
                                                imageVector = Icons.Outlined.Pause,
                                                contentDescription = strings.get("common:actions.pause"),
                                                tint = colors.text,
                                            )
                                        }
                                    } else if (task.state == DownloadState.PAUSED || failed) {
                                        IconButton(onClick = { runRowAction { downloads.resume(task.id) } }) {
                                            Icon(
                                                imageVector = if (failed) Icons.Outlined.Refresh else Icons.Outlined.PlayArrow,
                                                contentDescription = strings.get(
                                                    if (failed) "common:actions.retry" else "common:actions.play",
                                                ),
                                                tint = colors.text,
                                            )
                                        }
                                    }
                                    IconButton(onClick = { runRowAction { downloads.cancel(task.id) } }) {
                                        Icon(
                                            imageVector = BayaanMushafIcons.Close,
                                            contentDescription = strings.get("common:actions.cancel"),
                                            tint = colors.textSecondary,
                                            modifier = Modifier.size(18.dp),
                                        )
                                    }
                                }
                                if (!failed) {
                                    Spacer(Modifier.height(6.dp))
                                    val barModifier = Modifier
                                        .fillMaxWidth()
                                        .height(4.dp)
                                        .clip(RoundedCornerShape(2.dp))
                                    if (task.totalBytes <= 0 && task.state == DownloadState.RUNNING) {
                                        LinearProgressIndicator(
                                            modifier = barModifier,
                                            color = colors.text(0.75f),
                                            trackColor = colors.text(0.10f),
                                        )
                                    } else {
                                        LinearProgressIndicator(
                                            progress = { task.progress },
                                            modifier = barModifier,
                                            color = colors.text(0.75f),
                                            trackColor = colors.text(0.10f),
                                        )
                                    }
                                }
                            }
                            if (idx < activeDownloads.lastIndex) {
                                GroupedDivider()
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun StorageSectionLabel(title: String) {
    Text(
        text = title.uppercase(),
        style = Bayaan.type.style(
            size = 10.5f,
            weight = FontWeight.SemiBold,
            letterSpacing = 1.2.sp,
        ),
        color = Bayaan.colors.textTertiary,
        modifier = Modifier.padding(start = 2.dp, bottom = 10.dp),
    )
}

@Composable
private fun StorageManageActionCard(
    title: String,
    description: String,
    buttonLabel: String,
    enabled: Boolean,
    busy: Boolean,
    onClick: () -> Unit,
    buttonTestTag: String,
) {
    val colors = Bayaan.colors
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(SettingsTokens.CardRadiusPhone),
        color = SettingsTokens.cardFill(),
        border = SettingsTokens.cardBorder(),
        tonalElevation = 0.dp,
        shadowElevation = 0.dp,
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(
                modifier = Modifier
                    .weight(1f)
                    .padding(end = 16.dp),
            ) {
                Text(
                    text = title,
                    style = Bayaan.type.style(13.5f, FontWeight.SemiBold),
                    color = colors.text(0.85f),
                )
                Spacer(Modifier.height(4.dp))
                Text(
                    text = description,
                    style = Bayaan.type.style(11.5f, FontWeight.Normal, lineHeight = 17f),
                    color = colors.textTertiary,
                )
            }
            Box(
                modifier = Modifier
                    .alpha(if (enabled && !busy) 1f else 0.55f)
                    .clip(RoundedCornerShape(8.dp))
                    .background(colors.text)
                    .clickable(enabled = enabled && !busy, role = Role.Button, onClick = onClick)
                    .padding(horizontal = 20.dp, vertical = 10.dp)
                    .testTag(buttonTestTag),
                contentAlignment = Alignment.Center,
            ) {
                if (busy) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(16.dp),
                        strokeWidth = 2.dp,
                        color = colors.background,
                    )
                } else {
                    Text(
                        text = buttonLabel,
                        style = Bayaan.type.style(14f, FontWeight.SemiBold),
                        color = colors.background,
                    )
                }
            }
        }
    }
}

/**
 * Exact 5-segment horizontal stacked storage bar (`8.dp` height, `4.dp` corner radius) rendering
 * strictly the percentages & hex colors computed by Rust (`FfiStorageUsageSummary.segments` +
 * `storageCategories()`).
 */
@Composable
fun StorageFiveSegmentBar(
    snapshot: SafeStorageSnapshot,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val activeSegments = snapshot.categories.mapNotNull { cat ->
        val pct = snapshot.percentFor(cat.id)
        if (pct > 0f) {
            val fill = if (cat.id == FfiStorageCategoryId.FREE && colors.isDark) {
                colors.text(0.14f)
            } else {
                parseHexColor(cat.colorHex, Color(0xFF8E8E93))
            }
            cat to (pct to fill)
        } else {
            null
        }
    }

    Row(
        modifier = modifier
            .height(8.dp)
            .clip(RoundedCornerShape(4.dp))
            .background(colors.text(0.08f)),
    ) {
        activeSegments.forEach { (cat, pair) ->
            val (pct, color) = pair
            Box(
                modifier = Modifier
                    .weight(pct.coerceAtLeast(0.01f))
                    .fillMaxHeight()
                    .background(color)
                    .testTag("storage_segment_${cat.key}"),
            )
        }
    }
}

private const val TAFSEER_GROUP_PREFIX = "tafseer_group:"
private const val QCF_V4_TASK_PREFIX = "qcf-v4:"
private const val QCF_TASK_PREFIX = "qcf:"
private const val SURAH_TASK_PREFIX = "surah:"
private val MUSHAF_PAGE_TITLE_REGEX = Regex("^Mushaf Page (\\d+)$", RegexOption.IGNORE_CASE)
private val UNTITLED_SURAH_TITLE_REGEX = Regex("^Surah (\\d+)$", RegexOption.IGNORE_CASE)

/**
 * Stops and resets audio playback sequentially before deleting offline MP3 or cache files,
 * awaiting [BayaanPlaybackController.dispatchSuspending] so ExoPlayer releases open file handles
 * before `SafeStorageManager` touches disk (`R2-MAJOR-4`).
 */
internal suspend fun stopPlayerSequentially(playerBridge: PlayerBridge) {
    listOf(
        AudioCommand.Stop,
        AudioCommand.MushafStop,
        AudioCommand.ClearQueue(),
        AudioCommand.Dismiss,
    ).forEach { playerBridge.dispatchAwaiting(it) }
}

/**
 * Puts the sleep timer, speed and repeat mode back to their defaults, as Clear Cache says it does
 * (`cleanup`, `services/player/store/playerStore.ts`). The engine's reset also works on an empty
 * player, which ignores the speed and repeat commands, and leaves the Mushaf player's speed alone.
 * The saved values are reset too, so the next queue does not bring them back.
 */
internal suspend fun resetPlayerForClearCache(
    playerBridge: PlayerBridge,
    engine: BayaanEngine?,
    repository: BayaanRepository,
    audioFocus: AudioFocusCoordinator,
) {
    playerBridge.dispatchAwaiting(AudioCommand.SetSleepTimer(durationMs = null))
    // The playback controller follows the transitions that the focus coordinator hands on.
    engine?.let { audioFocus.applyTransition(it.audioResetPlaybackSettings()) }
    PlaybackSessionStore(repository, Dispatchers.IO).saveRepeatMode(RepeatMode.OFF)
    // This write can fail on a full disk, a common reason to clear the cache. The player must
    // still be stopped afterwards.
    try {
        repository.updatePreferences { it.copy(playbackSpeed = 1f) }
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (error: Exception) {
        Log.w("StoragePage", "Could not save the default playback speed", error)
    }
}

private suspend fun PlayerBridge.dispatchAwaiting(command: AudioCommand) {
    if (this is BayaanPlaybackController) dispatchSuspending(command) else dispatch(command)
}

/**
 * Cancels surah downloads WorkManager still holds, including any that this process did not register
 * again and that [DownloadsController.tasks] therefore does not list.
 */
internal suspend fun cancelQueuedSurahDownloads(context: Context) {
    withContext(Dispatchers.IO) {
        runCatching {
            WorkManager.getInstance(context.applicationContext)
                .cancelAllWorkByTag(DownloadKind.SURAH_AUDIO.name)
                .result
                .get()
        }
    }
}

/** "done / total"; only what has arrived when the total is unknown, and empty before that. */
internal fun downloadTaskByteLabel(task: DownloadTask, engine: BayaanEngine?, strings: BayaanStrings): String {
    fun format(bytes: Long) =
        StorageCalculator.formatBytesLocalized(bytes.coerceAtLeast(0L).toULong(), engine, strings)
    return when {
        task.totalBytes > 0 -> "${format(task.bytesDownloaded)} / ${format(task.totalBytes)}"
        task.bytesDownloaded > 0 -> format(task.bytesDownloaded)
        else -> ""
    }
}

/**
 * Resolves a localized display title for active download tasks in [StoragePageContent], preventing
 * raw English `"Tafseer <id>"`, `"Mushaf Page <n>"`, and untitled `"Surah <n>"` strings from
 * leaking in Arabic RTL (`R2-MAJOR-3`, `A8 R3-MINOR-1`).
 */
internal fun resolveLocalizedDownloadTaskTitle(
    task: DownloadTask,
    strings: BayaanStrings,
    tafseerNamesById: Map<String, String> = emptyMap(),
): String {
    // 1. Tafseer multi-chapter downloads (`tafseer_group:<id>` / `"Tafseer <id>"`)
    val tafseerEditionId = when {
        task.id.startsWith(TAFSEER_GROUP_PREFIX) -> task.id.removePrefix(TAFSEER_GROUP_PREFIX).trim()
        task.title.startsWith("Tafseer ", ignoreCase = true) -> task.title.substringAfter(" ").trim()
        else -> null
    }?.takeIf { it.isNotBlank() }
    if (tafseerEditionId != null) {
        val i18nName = strings.get("home:tafseerNames.$tafseerEditionId", fallback = "")
        if (i18nName.isNotBlank()) return i18nName

        val catalogName = tafseerNamesById[tafseerEditionId]?.takeIf { it.isNotBlank() }
        if (catalogName != null) return catalogName

        val localizedPrefix = strings.get(
            "common:terms.tafseer",
            fallback = if (strings.isRtl) "تفسير" else "Tafseer",
        )
        return "$localizedPrefix $tafseerEditionId"
    }

    // 2. QCF V4 Mushaf font pages (`qcf-v4:p<page>` / `qcf:<page>` / `"Mushaf Page <page>"`)
    val qcfPage = when {
        task.id.startsWith(QCF_V4_TASK_PREFIX, ignoreCase = true) ->
            task.id.substring(QCF_V4_TASK_PREFIX.length).trimStart('p', 'P').toIntOrNull()
        task.id.startsWith(QCF_TASK_PREFIX, ignoreCase = true) ->
            task.id.substring(QCF_TASK_PREFIX.length).trimStart('p', 'P').toIntOrNull()
        else -> MUSHAF_PAGE_TITLE_REGEX.matchEntire(task.title.trim())?.groupValues?.getOrNull(1)?.toIntOrNull()
    }
    if (qcfPage != null && qcfPage > 0) {
        val pageLabel = strings.pageLabel(qcfPage)
        val mushafTerm = strings.termMushaf
        return if (mushafTerm.isNotBlank() && mushafTerm != "common:terms.mushaf") {
            "$mushafTerm · $pageLabel"
        } else {
            pageLabel
        }
    }

    // 3. Untitled Surah audio downloads (`surah:<reciter>[:<rewayat>]:<surah>` with fallback `"Surah <n>"` title)
    val trimmedTitle = task.title.trim()
    val untitledMatch = UNTITLED_SURAH_TITLE_REGEX.matchEntire(trimmedTitle)
    val isUntitledSurah = untitledMatch != null ||
        (task.id.startsWith(SURAH_TASK_PREFIX, ignoreCase = true) &&
            (trimmedTitle.isBlank() || trimmedTitle == task.id))
    if (isUntitledSurah) {
        val surahNumber = untitledMatch?.groupValues?.getOrNull(1)?.toIntOrNull()
            ?: task.id.substringAfterLast(':').toIntOrNull()
        if (surahNumber != null && surahNumber > 0) {
            val formattedNum = strings.formatNumber(surahNumber)
            return strings.format(
                key = "common:labels.surahNumber",
                params = mapOf("number" to formattedNum),
                fallback = "${strings.termSurah} $formattedNum",
            )
        }
    }

    return task.title
}
