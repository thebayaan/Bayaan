package com.bayaan.nativeapp.ui.navigation

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.SystemTextShareCardPresenter
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import kotlinx.coroutines.launch
import com.bayaan.nativeapp.ui.adhkar.AdhkarScreen
import com.bayaan.nativeapp.ui.browse.BrowseAllScreen
import com.bayaan.nativeapp.ui.browse.BrowseAllSurahsScreen
import com.bayaan.nativeapp.ui.browse.SystemPlaylistDetailScreen
import com.bayaan.nativeapp.ui.collection.CollectionDestination
import com.bayaan.nativeapp.ui.collection.CollectionScreen
import com.bayaan.nativeapp.ui.home.HomeScreen
import com.bayaan.nativeapp.ui.mushaf.MushafScreen
import com.bayaan.nativeapp.ui.reciters.ReciterDetailScreen
import com.bayaan.nativeapp.ui.search.SearchScreen
import com.bayaan.nativeapp.ui.settings.SettingsScreen
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.surahs.SurahsScreen
import com.bayaan.nativeapp.ui.uploads.UploadsScreen
import com.bayaan.nativeapp.ui.verse.VerseActionsSheet

/** Navigation callbacks handed to every destination so screens never touch `NavController` directly. */
@Immutable
class BayaanNavActions(
    val back: () -> Unit = {},
    /** Switches to one of the 5 top-level tab routes ([BayaanRoutes.HOME]..[BayaanRoutes.SETTINGS]) preserving per-tab state. */
    val selectTab: (String) -> Unit = {},
    val openMushafPage: (page: Int, verse: VerseKey?) -> Unit = { _, _ -> },
    /** Resolves the verse's page for the active script, then opens the Mushaf highlighted on it. */
    val openVerse: (VerseKey) -> Unit = {},
    val openReciters: () -> Unit = {},
    val openReciter: (reciterId: String) -> Unit = {},
    val openReciterDetail: (
        reciterId: String,
        rewayatId: String?,
        surahId: Int?,
        startSeconds: Int?,
    ) -> Unit = { id, _, _, _ -> openReciter(id) },
    val openBrowseReciters: (BayaanRoutes.BrowseRecitersArgs) -> Unit = { _ -> openReciters() },
    val openBrowseSurahs: () -> Unit = { selectTab(BayaanRoutes.SURAHS) },
    val openSystemPlaylist: (playlistId: String) -> Unit = {},
    val openAdhkar: (categoryId: String?) -> Unit = {},
    val openAdhkarTarget: (
        categoryId: String?,
        dhikrId: String?,
        openSaved: Boolean,
    ) -> Unit = { categoryId, _, _ -> openAdhkar(categoryId) },
    val openUploads: () -> Unit = {},
    val openUploadsWithOrganize: (organizeUploadId: String?) -> Unit = { _ -> openUploads() },
    val openCollectionDestination: (CollectionDestination) -> Unit = { _ -> selectTab(BayaanRoutes.COLLECTION) },
    val openShareCard: (verse: VerseKey, endAyah: Int?) -> Unit = { _, _ -> },
    /** Opens the reading settings over the Full Player; does nothing while the player is closed. */
    val openPlayerReadingSettings: () -> Unit = {},
)

/** [BayaanNavActions] for slots that get no [BayaanDestinationScope], such as the Full Player. */
val LocalBayaanNavActions = staticCompositionLocalOf<BayaanNavActions?> { null }

/** Told which Collection section is on show, since Collection keeps its own stack inside one route. */
val LocalCollectionDestinationObserver =
    staticCompositionLocalOf<((CollectionDestination) -> Unit)?> { null }

/** Everything a destination slot needs. */
@Immutable
class BayaanDestinationScope(
    val repository: BayaanRepository,
    val playerBridge: PlayerBridge,
    val actions: BayaanNavActions,
    val onLanguageChanged: (LanguageCode) -> Unit,
    val collectionDestination: CollectionDestination = CollectionDestination.Hub,
    val collectionNavNonce: Long = 0L,
)

/**
 * Slot per destination in the strict `origin/develop` navigation graph (5 tabs + full-screen
 * A2–A10 stack routes, ZERO Hifz tab, ZERO Khatmah).
 */
@Immutable
class BayaanScreenSlots(
    val home: @Composable (BayaanDestinationScope) -> Unit = { scope ->
        HomeScreen(
            repository = scope.repository,
            playerBridge = scope.playerBridge,
            onOpenMushafPage = { page -> scope.actions.openMushafPage(page, null) },
            onOpenVerse = scope.actions.openVerse,
            onOpenAdhkar = { scope.actions.openAdhkarTarget(null, null, false) },
            onOpenSurahs = { scope.actions.selectTab(BayaanRoutes.SURAHS) },
            onOpenReciters = scope.actions.openReciters,
            onOpenCollection = { scope.actions.selectTab(BayaanRoutes.COLLECTION) },
            onOpenSettings = { scope.actions.selectTab(BayaanRoutes.SETTINGS) },
            onOpenReciter = scope.actions.openReciter,
            onOpenAdhkarCategory = { catId -> scope.actions.openAdhkarTarget(catId, null, false) },
            onOpenAdhkarSession = { listId, dhikrId ->
                scope.actions.openAdhkarTarget(
                    listId,
                    dhikrId,
                    listId.equals("saved", ignoreCase = true),
                )
            },
            onOpenPlaylist = { playlistId ->
                scope.actions.openCollectionDestination(CollectionDestination.PlaylistDetail(playlistId))
            },
            onOpenRewayah = { canonicalName ->
                scope.actions.openBrowseReciters(
                    BayaanRoutes.BrowseRecitersArgs(initialStudent = canonicalName),
                )
            },
            onOpenBrowseAll = {
                scope.actions.openBrowseReciters(BayaanRoutes.BrowseRecitersArgs())
            },
        )
    },
    val surahs: @Composable (BayaanDestinationScope) -> Unit = { scope ->
        SurahsScreen(
            repository = scope.repository,
            playerBridge = scope.playerBridge,
            onOpenSurah = { surah -> scope.actions.openVerse(VerseKey(surah.id, 1)) },
            onOpenPage = { page -> scope.actions.openMushafPage(page, null) },
        )
    },
    val search: @Composable (BayaanDestinationScope) -> Unit = { scope ->
        SearchScreen(
            repository = scope.repository,
            onOpenPage = { page -> scope.actions.openMushafPage(page, null) },
            onOpenVerse = scope.actions.openVerse,
            onOpenSurah = { surah -> scope.actions.openVerse(VerseKey(surah.id, 1)) },
            onOpenReciter = scope.actions.openReciter,
            onOpenAdhkar = { catId -> scope.actions.openAdhkarTarget(catId, null, false) },
            onOpenBrowseReciters = {
                scope.actions.openBrowseReciters(BayaanRoutes.BrowseRecitersArgs())
            },
            onOpenBrowseSurahs = scope.actions.openBrowseSurahs,
            onOpenSystemPlaylist = scope.actions.openSystemPlaylist,
        )
    },
    val collection: @Composable (BayaanDestinationScope) -> Unit = { scope ->
        key(scope.collectionNavNonce) {
            CollectionScreen(
                repository = scope.repository,
                onOpenVerse = scope.actions.openVerse,
                onOpenPage = { page -> scope.actions.openMushafPage(page, null) },
                playerBridge = scope.playerBridge,
                onOpenReciter = scope.actions.openReciter,
                onOpenAdhkar = { catId -> scope.actions.openAdhkarTarget(catId, null, false) },
                onOpenUploads = { scope.actions.openUploadsWithOrganize(null) },
                initialDestination = scope.collectionDestination,
            )
        }
    },
    val settings: @Composable (BayaanDestinationScope) -> Unit = { scope ->
        SettingsScreen(
            repository = scope.repository,
            onLanguageChanged = scope.onLanguageChanged,
        )
    },
    val adhkar: @Composable (BayaanDestinationScope, BayaanRoutes.AdhkarArgs) -> Unit = { scope, args ->
        AdhkarScreen(
            repository = scope.repository,
            playerBridge = scope.playerBridge,
            onNavigateBack = scope.actions.back,
            initialCategoryId = args.categoryId,
            initialDhikrId = args.dhikrId,
            openSavedInitially = args.openSaved,
        )
    },
    val mushaf: @Composable (BayaanDestinationScope, BayaanRoutes.MushafArgs) -> Unit = { scope, args ->
        Box(modifier = Modifier.fillMaxSize()) {
            MushafScreen(
                initialPage = args.page,
                initialHighlightedVerse = args.highlightedVerse,
                repository = scope.repository,
                playerBridge = scope.playerBridge,
                onNavigateBack = scope.actions.back,
                onShareVerseCard = { verseKey -> scope.actions.openShareCard(verseKey, null) },
            )
            DeepLinkWordStudyOverlay(
                args = args,
                scope = scope,
            )
        }
    },
    val reciters: (@Composable (BayaanDestinationScope) -> Unit)? = { scope ->
        BrowseAllScreen(
            repository = scope.repository,
            onBack = scope.actions.back,
            onOpenReciter = scope.actions.openReciter,
        )
    },
    val browseReciters: (@Composable (BayaanDestinationScope, BayaanRoutes.BrowseRecitersArgs) -> Unit)? = { scope, args ->
        BrowseAllScreen(
            repository = scope.repository,
            onBack = scope.actions.back,
            onOpenReciter = scope.actions.openReciter,
            surahId = args.surahId,
            initialTeacher = args.initialTeacher,
            initialStudent = args.initialStudent,
            collectionKind = args.collectionKind,
            title = args.title,
            onPickReciterForSurah = if (args.surahId != null) {
                { reciter, rewayah ->
                    scope.actions.openReciterDetail(reciter.id, rewayah.id, args.surahId, null)
                }
            } else {
                null
            },
        )
    },
    val browseSurahs: (@Composable (BayaanDestinationScope) -> Unit)? = { scope ->
        BrowseAllSurahsScreen(
            repository = scope.repository,
            playerBridge = scope.playerBridge,
            onBack = scope.actions.back,
            onOpenSurahInMushaf = { surah -> scope.actions.openVerse(VerseKey(surah.id, 1)) },
            onPickReciterForSurah = { surah ->
                scope.actions.openBrowseReciters(BayaanRoutes.BrowseRecitersArgs(surahId = surah.id))
            },
            onOpenPage = { page -> scope.actions.openMushafPage(page, null) },
        )
    },
    val systemPlaylist: (@Composable (BayaanDestinationScope, playlistId: String) -> Unit)? = { scope, playlistId ->
        SystemPlaylistDetailScreen(
            repository = scope.repository,
            playerBridge = scope.playerBridge,
            playlistId = playlistId,
            onBack = scope.actions.back,
            onOpenSurahInMushaf = { surah -> scope.actions.openVerse(VerseKey(surah.id, 1)) },
            onOpenReciter = scope.actions.openReciter,
        )
    },
    val reciterDetail: (@Composable (BayaanDestinationScope, BayaanRoutes.ReciterDetailArgs) -> Unit)? = { scope, args ->
        ReciterDetailScreen(
            repository = scope.repository,
            playerBridge = scope.playerBridge,
            reciterId = args.reciterId,
            onBack = scope.actions.back,
            initialRewayatId = args.initialRewayatId,
            initialSurahId = args.initialSurahId,
            initialStartSeconds = args.initialStartSeconds,
            onOpenSurah = { surah -> scope.actions.openVerse(VerseKey(surah.id, 1)) },
            onRequestImportUpload = { scope.actions.openUploadsWithOrganize(null) },
        )
    },
    val uploads: (@Composable (BayaanDestinationScope, organizeUploadId: String?) -> Unit)? = { scope, organizeUploadId ->
        UploadsScreen(
            playerBridge = scope.playerBridge,
            onBack = scope.actions.back,
            initialOrganizeUploadId = organizeUploadId,
            onNavigateToReciter = scope.actions.openReciter,
        )
    },
    val shareCard: (@Composable (BayaanDestinationScope, BayaanRoutes.ShareCardArgs) -> Unit)? = null,
)

/**
 * Presents [VerseActionsSheet] directly on [VerseSheetScreen.WORD_STUDY] when a Quran deep link
 * carries `?word=W` (e.g. `bayaan://quran/2/255?word=4`), fully wired with Mushaf playback,
 * verse repeat, word pronunciation audio, share-card presentation, and persisted user reading
 * preferences (`rewayah`, `selectedTranslationIds`, `tajweedEnabled`, translation toggles/reorders).
 */
@Composable
internal fun DeepLinkWordStudyOverlay(
    args: BayaanRoutes.MushafArgs,
    scope: BayaanDestinationScope,
    readingTheme: com.bayaan.nativeapp.ui.theme.ReadingThemeSpec? = null,
) {
    val verse = args.highlightedVerse ?: return
    val initialWord = args.wordPosition?.takeIf { it > 0 } ?: return
    // Keep coroutineScope above the conditional sheet mount so dismissing the sheet after
    // tapping Play/Repeat never cancels the in-flight repository track build or playback dispatch.
    val coroutineScope = rememberCoroutineScope()
    val context = LocalContext.current
    var activeWordPosition by remember(verse, initialWord) { mutableStateOf<Int?>(initialWord) }
    val wordPos = activeWordPosition ?: return

    val prefs by scope.repository.observePreferences().collectAsStateWithLifecycle()
    val appSettings by scope.repository.observeAppSettings().collectAsStateWithLifecycle()
    val bookmarks by scope.repository.observeBookmarks().collectAsStateWithLifecycle(initialValue = emptyList())
    val highlights by scope.repository.observeHighlights().collectAsStateWithLifecycle(initialValue = emptyList())
    val isBookmarked = remember(bookmarks, verse) { bookmarks.any { it.verseKey == verse } }
    val activeHighlight = remember(highlights, verse) { highlights.firstOrNull { it.verseKey == verse } }
    val activeRewayah = prefs.rewayah
    val selectedTranslationIds = remember(
        appSettings.activeTranslationIds,
        prefs.activeTranslationIds,
        prefs.translationEditionId,
    ) {
        appSettings.activeTranslationIds.takeIf { it.isNotEmpty() }
            ?: prefs.activeTranslationIds.takeIf { it.isNotEmpty() }
            ?: listOf(prefs.translationEditionId.ifBlank { "saheeh" })
    }
    val tajweedEnabled = appSettings.tajweedEnabled && activeRewayah == RewayahId.HAFS
    val shareCardPresenter = remember(context, scope.actions) {
        (context.applicationContext as? BayaanApplication)?.shareCardPresenter
            ?: SystemTextShareCardPresenter { _, request ->
                scope.actions.openShareCard(VerseKey(request.surahNumber, request.ayahStart), null)
            }
    }

    fun startMushafPlaybackFromVerse(targetVerse: VerseKey, repeatVerse: Boolean) {
        scope.playerBridge.dispatch(mushafPlaybackFromVerseCommand(targetVerse, repeatVerse))
    }

    VerseActionsSheet(
        verseKey = verse,
        pageNumber = args.page,
        isBookmarked = isBookmarked,
        activeHighlight = activeHighlight,
        repository = scope.repository,
        onPlayVerse = {
            startMushafPlaybackFromVerse(verse, repeatVerse = false)
            activeWordPosition = null
        },
        onJumpToVerse = { target ->
            activeWordPosition = null
            scope.actions.openVerse(target)
        },
        onDismiss = { activeWordPosition = null },
        initialWordPosition = wordPos,
        initialScreen = VerseSheetScreen.WORD_STUDY,
        rewayah = activeRewayah,
        readingTheme = readingTheme,
        selectedTranslationIds = selectedTranslationIds,
        tajweedEnabled = tajweedEnabled,
        shareCardPresenter = shareCardPresenter,
        onToggleTranslationEdition = { editionId ->
            val updated = selectedTranslationIds.toMutableList()
            if (editionId in updated) {
                if (updated.size > 1) updated.remove(editionId)
            } else {
                updated.add(editionId)
            }
            coroutineScope.launch {
                runCatching {
                    scope.repository.updateAppSettings(
                        appSettingsPatch(activeTranslationIds = updated),
                    )
                }
            }
        },
        onReorderTranslationEdition = { fromIndex, toIndex ->
            val updated = selectedTranslationIds.toMutableList()
            if (fromIndex in updated.indices && toIndex in updated.indices && fromIndex != toIndex) {
                val moved = updated.removeAt(fromIndex)
                updated.add(toIndex, moved)
                coroutineScope.launch {
                    runCatching {
                        scope.repository.updateAppSettings(
                            appSettingsPatch(activeTranslationIds = updated),
                        )
                    }
                }
            }
        },
        onRepeatVerse = { targetVerse ->
            startMushafPlaybackFromVerse(targetVerse, repeatVerse = true)
            activeWordPosition = null
        },
        onPlayWordAudio = { wordVerseKey, wordPosition, url ->
            scope.playerBridge.dispatch(
                AudioCommand.PlayWord(
                    verseKey = wordVerseKey,
                    wordPosition = wordPosition,
                    urlOverride = url.takeIf { it.isNotBlank() },
                ),
            )
        },
        onOpenContentSettings = {
            activeWordPosition = null
            scope.actions.selectTab(BayaanRoutes.SETTINGS)
        },
    )
}

/**
 * Play starts at [verse] and reads on. Repeat keeps to that one verse and loops it until stopped,
 * like the Mushaf verse sheet in the React Native app (range = the verse, both counts `0`).
 */
internal fun mushafPlaybackFromVerseCommand(
    verse: VerseKey,
    repeatVerse: Boolean,
): AudioCommand.PlayMushafFromVerse =
    if (repeatVerse) {
        AudioCommand.PlayMushafFromVerse(
            start = verse,
            rangeStart = verse,
            rangeEnd = verse,
            verseRepeat = 0,
            rangeRepeat = 0,
        )
    } else {
        AudioCommand.PlayMushafFromVerse(start = verse)
    }
