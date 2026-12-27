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
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.core.ffi.FfiAudioUnitTarget
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.SystemTextShareCardPresenter
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.DEFAULT_TRANSLATION_ID
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.adhkar.AdhkarScreen
import com.bayaan.nativeapp.ui.browse.BrowseAllScreen
import com.bayaan.nativeapp.ui.browse.BrowseAllSurahsScreen
import com.bayaan.nativeapp.ui.browse.SystemPlaylistDetailScreen
import com.bayaan.nativeapp.ui.collection.CollectionDestination
import com.bayaan.nativeapp.ui.collection.CollectionScreen
import com.bayaan.nativeapp.ui.hifz.WhichAyahSheet
import com.bayaan.nativeapp.ui.home.HomeScreen
import com.bayaan.nativeapp.ui.mushaf.MushafScreen
import com.bayaan.nativeapp.ui.mushaf.toAudioUnit
import com.bayaan.nativeapp.ui.reciters.ReciterDetailScreen
import com.bayaan.nativeapp.ui.reciters.buildSurahPlaybackTrack
import com.bayaan.nativeapp.ui.reciters.localizedRewayahShortName
import com.bayaan.nativeapp.ui.search.SearchScreen
import com.bayaan.nativeapp.ui.settings.SettingsRoutes
import com.bayaan.nativeapp.ui.settings.SettingsScreen
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.surahs.SurahsScreen
import com.bayaan.nativeapp.ui.surahs.resolveBayaanEngine
import com.bayaan.nativeapp.ui.uploads.UploadsScreen
import com.bayaan.nativeapp.ui.verse.VerseActionsSheet
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** Navigation callbacks handed to every destination so screens never touch `NavController` directly. */
@Immutable
class BayaanNavActions(
    val back: () -> Unit = {},
    /** Switches to one of the 5 top-level tab routes ([BayaanRoutes.HOME]..[BayaanRoutes.SETTINGS]) preserving per-tab state. */
    val selectTab: (String) -> Unit = {},
    val openMushafPage: (page: Int, verse: VerseKey?) -> Unit = { _, _ -> },
    /** Opens the reader at a page for a surah, which it then names as the one being read. */
    val openMushafSurah: (page: Int, surah: Int) -> Unit = { page, _ -> openMushafPage(page, null) },
    /** Resolves the verse's page for the active script, then opens the Mushaf highlighted on it. */
    val openVerse: (VerseKey) -> Unit = {},
    /** Opens the Mushaf on a Quran search hit with its matched words. */
    val openQuranHit: (VerseKey, List<Int>) -> Unit = { verse, _ -> openVerse(verse) },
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
    /** Pushes a user playlist over what is open. Until a host does, it opens in Collection. */
    val openPlaylist: (playlistId: String) -> Unit = { id ->
        openCollectionDestination(CollectionDestination.PlaylistDetail(id))
    },
    val openShareCard: (verse: VerseKey, endAyah: Int?) -> Unit = { _, _ -> },
    /** Pushes one settings page (a `SettingsRoutes` value) over what is open, so Back returns there. */
    val openSettingsPage: (route: String) -> Unit = { _ -> selectTab(BayaanRoutes.SETTINGS) },
)

/** [BayaanNavActions] for slots that get no [BayaanDestinationScope], such as the Full Player. */
val LocalBayaanNavActions = staticCompositionLocalOf<BayaanNavActions?> { null }

/** Told which Collection section is on show, since Collection keeps its own stack inside one route. */
val LocalCollectionDestinationObserver =
    staticCompositionLocalOf<((CollectionDestination) -> Unit)?> { null }

/** True on a page pushed outside Collection, which shows no list of Collection's sections beside it. */
val LocalCollectionSinglePane = staticCompositionLocalOf { false }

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
        val context = LocalContext.current
        val strings = LocalBayaanStrings.current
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
            onOpenPlaylist = scope.actions.openPlaylist,
            onOpenRewayah = { canonicalName ->
                scope.actions.openBrowseReciters(
                    BayaanRoutes.BrowseRecitersArgs(
                        initialStudent = canonicalName,
                        title = localizedRewayahShortName(
                            rawName = canonicalName,
                            slug = null,
                            fallbackDisplayName = canonicalName,
                            engine = resolveBayaanEngine(context, null),
                            strings = strings,
                        ),
                    ),
                )
            },
            onOpenBrowseAll = {
                scope.actions.openBrowseReciters(BayaanRoutes.BrowseRecitersArgs())
            },
        )
    },
    val surahs: @Composable (BayaanDestinationScope) -> Unit = { scope ->
        val openSurah = rememberOpenSurah(scope)
        SurahsScreen(
            repository = scope.repository,
            playerBridge = scope.playerBridge,
            onOpenSurah = openSurah,
            onOpenPage = { page -> scope.actions.openMushafPage(page, null) },
            onBrowseRecitersForSurah = { surah ->
                scope.actions.openBrowseReciters(BayaanRoutes.BrowseRecitersArgs(surahId = surah.id))
            },
        )
    },
    val search: @Composable (BayaanDestinationScope) -> Unit = { scope ->
        val openSurah = rememberOpenSurah(scope)
        var isWhichAyahOpen by rememberSaveable { mutableStateOf(false) }
        SearchScreen(
            repository = scope.repository,
            onOpenPage = { page -> scope.actions.openMushafPage(page, null) },
            onOpenVerse = scope.actions.openVerse,
            onOpenQuranHit = scope.actions.openQuranHit,
            onOpenSurah = openSurah,
            onOpenReciter = scope.actions.openReciter,
            onOpenAdhkar = { catId -> scope.actions.openAdhkarTarget(catId, null, false) },
            onOpenBrowseReciters = {
                scope.actions.openBrowseReciters(BayaanRoutes.BrowseRecitersArgs())
            },
            onOpenBrowseSurahs = scope.actions.openBrowseSurahs,
            onOpenSystemPlaylist = scope.actions.openSystemPlaylist,
            onBrowseRecitersForSurah = { surah ->
                scope.actions.openBrowseReciters(BayaanRoutes.BrowseRecitersArgs(surahId = surah.id))
            },
            onReciteToSearch = { isWhichAyahOpen = true },
            playerBridge = scope.playerBridge,
        )
        if (isWhichAyahOpen) {
            WhichAyahSheet(
                repository = scope.repository,
                onOpenVerse = scope.actions.openVerse,
                onDismiss = { isWhichAyahOpen = false },
            )
        }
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
            focusDhikrInList = args.focusInList,
        )
    },
    val mushaf: @Composable (BayaanDestinationScope, BayaanRoutes.MushafArgs) -> Unit = { scope, args ->
        Box(modifier = Modifier.fillMaxSize()) {
            MushafScreen(
                initialPage = args.page,
                initialHighlightedVerse = args.highlightedVerse,
                initialRewayah = args.rewayah,
                initialSurah = args.openedSurah ?: args.highlightedVerse?.surah,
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
        val playPicked = rememberPlayPickedSurah(scope, args.surahId)
        BrowseAllScreen(
            repository = scope.repository,
            onBack = scope.actions.back,
            onOpenReciter = scope.actions.openReciter,
            surahId = args.surahId,
            initialTeacher = args.initialTeacher,
            initialStudent = args.initialStudent,
            collectionKind = args.collectionKind,
            title = args.title,
            onPickReciterForSurah = playPicked,
        )
    },
    val browseSurahs: (@Composable (BayaanDestinationScope) -> Unit)? = { scope ->
        val openSurah = rememberOpenSurah(scope)
        BrowseAllSurahsScreen(
            repository = scope.repository,
            playerBridge = scope.playerBridge,
            onBack = scope.actions.back,
            onOpenSurahInMushaf = openSurah,
            onPickReciterForSurah = { surah ->
                scope.actions.openBrowseReciters(BayaanRoutes.BrowseRecitersArgs(surahId = surah.id))
            },
            onOpenPage = { page -> scope.actions.openMushafPage(page, null) },
        )
    },
    val systemPlaylist: (@Composable (BayaanDestinationScope, playlistId: String) -> Unit)? = { scope, playlistId ->
        val openSurah = rememberOpenSurah(scope)
        SystemPlaylistDetailScreen(
            repository = scope.repository,
            playerBridge = scope.playerBridge,
            playlistId = playlistId,
            onBack = scope.actions.back,
            onOpenSurahInMushaf = openSurah,
            onOpenReciter = scope.actions.openReciter,
        )
    },
    val reciterDetail: (@Composable (BayaanDestinationScope, BayaanRoutes.ReciterDetailArgs) -> Unit)? = { scope, args ->
        val openSurah = rememberOpenSurah(scope)
        ReciterDetailScreen(
            repository = scope.repository,
            playerBridge = scope.playerBridge,
            reciterId = args.reciterId,
            onBack = scope.actions.back,
            initialRewayatId = args.initialRewayatId,
            initialSurahId = args.initialSurahId,
            initialStartSeconds = args.initialStartSeconds,
            onOpenSurah = openSurah,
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
    /** The content of [BayaanRoutes.SETTINGS_PAGE_PATTERN]. */
    val settingsPage: @Composable (BayaanDestinationScope, route: String) -> Unit = { scope, route ->
        SettingsPageDestination(scope, route)
    },
)

/** Opens the reader where [surahId] starts; only a verse the user asked for is flashed. */
internal suspend fun openSurahInReader(
    repository: BayaanRepository,
    actions: BayaanNavActions,
    surahId: Int,
) {
    val script = repository.observePreferences().value.mushafScript
    actions.openMushafSurah(repository.getPageForVerse(VerseKey(surahId, 1), script), surahId)
}

@Composable
private fun rememberOpenSurah(scope: BayaanDestinationScope): (SurahMeta) -> Unit {
    val coroutineScope = rememberCoroutineScope()
    return { surah ->
        coroutineScope.launch { openSurahInReader(scope.repository, scope.actions, surah.id) }
    }
}

/**
 * What picking a reciter for [surahId] does: plays that surah and closes the picker.
 * `null` when no surah is being picked for.
 */
@Composable
private fun rememberPlayPickedSurah(
    scope: BayaanDestinationScope,
    surahId: Int?,
): ((FfiCatalogReciter, FfiCatalogRewayahStream) -> Unit)? {
    val context = LocalContext.current
    val strings = LocalBayaanStrings.current
    val coroutineScope = rememberCoroutineScope()
    // A second tap before the picker has closed would pop one more screen.
    var picked by remember { mutableStateOf(false) }
    if (surahId == null) return null
    return pick@{ reciter, stream ->
        if (picked) return@pick
        picked = true
        coroutineScope.launch {
            val surah = RustQuranMetadata.surahById(surahId)
            val engine = resolveBayaanEngine(context, null)
            if (surah != null && engine != null) {
                buildSurahPlaybackTrack(surah, reciter, stream, engine, scope.repository, strings)?.let { track ->
                    scope.playerBridge.dispatch(
                        AudioCommand.LoadQueue(
                            source = AudioSourceKind.MAIN,
                            tracks = listOf(track),
                            startIndex = 0,
                            autoPlay = true,
                        ),
                    )
                }
            }
            scope.actions.back()
        }
    }
}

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
    var activeWordPosition by rememberSaveable(verse.surah, verse.ayah, initialWord) {
        mutableStateOf<Int?>(initialWord)
    }
    val wordPos = activeWordPosition ?: return

    val prefs by scope.repository.observePreferences().collectAsStateWithLifecycle()
    val appSettings by scope.repository.observeAppSettings().collectAsStateWithLifecycle()
    val bookmarks by scope.repository.observeBookmarks().collectAsStateWithLifecycle(initialValue = emptyList())
    val highlights by scope.repository.observeHighlights().collectAsStateWithLifecycle(initialValue = emptyList())
    val isBookmarked = remember(bookmarks, verse) { bookmarks.any { it.verseKey == verse } }
    val activeHighlight = remember(highlights, verse) { highlights.firstOrNull { it.verseKey == verse } }
    // A link's rewayah is for this reader only; the saved one is untouched.
    val activeRewayah = args.rewayah ?: prefs.rewayah
    val selectedTranslationIds = remember(
        appSettings.activeTranslationIds,
        prefs.activeTranslationIds,
        prefs.translationEditionId,
    ) {
        appSettings.activeTranslationIds.takeIf { it.isNotEmpty() }
            ?: prefs.activeTranslationIds.takeIf { it.isNotEmpty() }
            ?: listOf(prefs.translationEditionId.ifBlank { DEFAULT_TRANSLATION_ID })
    }
    val tajweedEnabled = appSettings.tajweedEnabled && activeRewayah == RewayahId.HAFS
    val shareCardPresenter = remember(context, scope.actions) {
        (context.applicationContext as? BayaanApplication)?.shareCardPresenter
            ?: SystemTextShareCardPresenter { _, request ->
                scope.actions.openShareCard(VerseKey(request.surahNumber, request.ayahStart), null)
            }
    }

    fun startMushafPlaybackFromVerse(targetVerse: VerseKey, repeatVerse: Boolean) {
        coroutineScope.launch {
            val units = scope.repository.unitsOfHafsVerse(activeRewayah, targetVerse)
            scope.playerBridge.dispatch(mushafPlaybackFromVerseCommand(targetVerse, repeatVerse, units))
        }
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
        onJumpToWords = { verseKey, positions ->
            activeWordPosition = null
            scope.actions.openQuranHit(verseKey, positions.toList())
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
            scope.actions.openSettingsPage(SettingsRoutes.TRANSLATIONS)
        },
    )
}

/** The verses of [rewayah] that hold the Hafs verse [verse]; none in Hafs or when they cannot be read. */
private suspend fun BayaanRepository.unitsOfHafsVerse(
    rewayah: RewayahId,
    verse: VerseKey,
): List<FfiAudioUnitTarget> {
    if (rewayah == RewayahId.HAFS) return emptyList()
    return try {
        rewayahVerseUnitsForSurah(rewayah, verse.surah)
            .filter { verse.asKeyString() in it.hafsKeys }
            .mapNotNull { it.toAudioUnit(rewayah) }
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: Exception) {
        emptyList()
    }
}

/**
 * Play starts at [verse] and reads on. Repeat keeps to that one verse and loops it until stopped,
 * like the Mushaf verse sheet in the React Native app (range = the verse, both counts `0`).
 * [units] are the verses of another rewayah that hold it: playback starts where the first begins.
 */
internal fun mushafPlaybackFromVerseCommand(
    verse: VerseKey,
    repeatVerse: Boolean,
    units: List<FfiAudioUnitTarget> = emptyList(),
): AudioCommand.PlayMushafFromVerse {
    val first = units.firstOrNull()
    val start = first?.let { VerseKey(verse.surah, it.hafsFirstAyah.toInt()) } ?: verse
    if (!repeatVerse) return AudioCommand.PlayMushafFromVerse(start = start, startUnit = first)
    return AudioCommand.PlayMushafFromVerse(
        start = start,
        rangeStart = start,
        rangeEnd = verse,
        verseRepeat = 0,
        rangeRepeat = 0,
        startUnit = first,
        rangeStartUnit = first,
        rangeEndUnit = units.lastOrNull(),
    )
}
