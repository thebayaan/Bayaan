package com.bayaan.nativeapp.ui.navigation

import androidx.activity.compose.BackHandler
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.navigation.NavHostController
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.navArgument
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.Bayaan

@Composable
internal fun BayaanNavGraph(
    navController: NavHostController,
    destinationScope: BayaanDestinationScope,
    settingsNavNonce: Long,
    screens: BayaanScreenSlots,
    onTabRootBack: (() -> Unit)?,
    onPageBack: (() -> Unit)?,
) {
    // Read as state inside each destination, so a new nonce reaches the screen on show even
    // when the route stays the same.
    val scope by rememberUpdatedState(destinationScope)
    val currentSettingsNonce by rememberUpdatedState(settingsNavNonce)
    val currentTabRootBack by rememberUpdatedState(onTabRootBack)
    val currentPageBack by rememberUpdatedState(onPageBack)
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val strings = LocalBayaanStrings.current

    NavHost(
        navController = navController,
        startDestination = BayaanRoutes.HOME,
        modifier = Modifier.fillMaxSize(),
    ) {
        composable(BayaanRoutes.HOME) { screens.home(scope) }
        composable(BayaanRoutes.SURAHS) {
            DestinationBackHandler(currentTabRootBack)
            screens.surahs(scope)
        }
        composable(BayaanRoutes.SEARCH) {
            DestinationBackHandler(currentTabRootBack)
            screens.search(scope)
        }
        composable(BayaanRoutes.COLLECTION) {
            DestinationBackHandler(currentTabRootBack)
            screens.collection(scope)
        }
        composable(BayaanRoutes.SETTINGS) {
            DestinationBackHandler(currentTabRootBack)
            key(currentSettingsNonce) { screens.settings(scope) }
        }
        composable(BayaanRoutes.RECITERS) {
            DestinationBackHandler(currentPageBack)
            val slot = screens.reciters
            if (slot != null) {
                slot(scope)
            } else {
                UnavailableDestination(strings.get("common:terms.reciters", fallback = "Reciters"), scope.actions.back)
            }
        }

        composable(
            route = BayaanRoutes.BROWSE_RECITERS_PATTERN,
            arguments = listOf(
                navArgument(BayaanRoutes.ARG_SURAH) {
                    type = NavType.IntType
                    defaultValue = 0
                },
                navArgument(BayaanRoutes.ARG_TEACHER) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
                navArgument(BayaanRoutes.ARG_STUDENT) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
                navArgument(BayaanRoutes.ARG_COLLECTION) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
                navArgument(BayaanRoutes.ARG_TITLE) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
            ),
        ) { entry ->
            DestinationBackHandler(currentPageBack)
            val args = BayaanRoutes.parseBrowseRecitersArgs(
                surahId = entry.arguments?.getInt(BayaanRoutes.ARG_SURAH)?.takeIf { it > 0 },
                teacher = entry.arguments?.getString(BayaanRoutes.ARG_TEACHER),
                student = entry.arguments?.getString(BayaanRoutes.ARG_STUDENT),
                collectionKindName = entry.arguments?.getString(BayaanRoutes.ARG_COLLECTION),
                title = entry.arguments?.getString(BayaanRoutes.ARG_TITLE),
            )
            val slot = screens.browseReciters
            if (slot != null) {
                slot(scope, args)
            } else {
                UnavailableDestination(strings.get("common:terms.reciters", fallback = "Reciters"), scope.actions.back)
            }
        }

        composable(BayaanRoutes.BROWSE_SURAHS) {
            DestinationBackHandler(currentPageBack)
            val slot = screens.browseSurahs
            if (slot != null) {
                slot(scope)
            } else {
                UnavailableDestination(strings.get("common:tabs.surahs", fallback = "Surahs"), scope.actions.back)
            }
        }

        composable(
            route = BayaanRoutes.SYSTEM_PLAYLIST_PATTERN,
            arguments = listOf(navArgument(BayaanRoutes.ARG_PLAYLIST_ID) { type = NavType.StringType }),
        ) { entry ->
            DestinationBackHandler(currentPageBack)
            val playlistId = entry.arguments?.getString(BayaanRoutes.ARG_PLAYLIST_ID).orEmpty()
            val slot = screens.systemPlaylist
            if (slot != null && playlistId.isNotBlank()) {
                slot(scope, playlistId)
            } else {
                UnavailableDestination(strings.get("common:terms.playlist", fallback = "Playlist"), scope.actions.back)
            }
        }

        composable(
            route = BayaanRoutes.PLAYLIST_PATTERN,
            arguments = listOf(navArgument(BayaanRoutes.ARG_PLAYLIST_ID) { type = NavType.StringType }),
        ) { entry ->
            DestinationBackHandler(currentPageBack)
            PlaylistPageDestination(
                scope = scope,
                playlistId = entry.arguments?.getString(BayaanRoutes.ARG_PLAYLIST_ID).orEmpty(),
                collection = screens.collection,
            )
        }

        composable(
            route = BayaanRoutes.RECITER_DETAIL_PATTERN,
            arguments = listOf(
                navArgument(BayaanRoutes.ARG_RECITER_ID) { type = NavType.StringType },
                navArgument(BayaanRoutes.ARG_REWAYAT_ID) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
                navArgument(BayaanRoutes.ARG_SURAH_ID) {
                    type = NavType.IntType
                    defaultValue = 0
                },
                navArgument(BayaanRoutes.ARG_START_SECONDS) {
                    type = NavType.IntType
                    defaultValue = 0
                },
            ),
        ) { entry ->
            DestinationBackHandler(currentPageBack)
            val args = BayaanRoutes.parseReciterDetailArgs(
                reciterId = entry.arguments?.getString(BayaanRoutes.ARG_RECITER_ID),
                rewayatId = entry.arguments?.getString(BayaanRoutes.ARG_REWAYAT_ID),
                surahId = entry.arguments?.getInt(BayaanRoutes.ARG_SURAH_ID)?.takeIf { it > 0 },
                startSeconds = entry.arguments?.getInt(BayaanRoutes.ARG_START_SECONDS)?.takeIf { it > 0 },
            )
            val slot = screens.reciterDetail
            if (slot != null) {
                slot(scope, args)
            } else {
                UnavailableDestination(strings.get("common:terms.reciter", fallback = "Reciter"), scope.actions.back)
            }
        }

        composable(
            route = BayaanRoutes.ADHKAR_PATTERN,
            arguments = listOf(
                navArgument(BayaanRoutes.ARG_CATEGORY) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
                navArgument(BayaanRoutes.ARG_DHIKR_ID) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
                navArgument(BayaanRoutes.ARG_SAVED) {
                    type = NavType.BoolType
                    defaultValue = false
                },
                navArgument(BayaanRoutes.ARG_FOCUS) {
                    type = NavType.BoolType
                    defaultValue = false
                },
            ),
        ) { entry ->
            DestinationBackHandler(currentPageBack)
            val args = BayaanRoutes.parseAdhkarArgs(
                categoryId = entry.arguments?.getString(BayaanRoutes.ARG_CATEGORY),
                dhikrId = entry.arguments?.getString(BayaanRoutes.ARG_DHIKR_ID),
                openSaved = entry.arguments?.getBoolean(BayaanRoutes.ARG_SAVED) ?: false,
                focusInList = entry.arguments?.getBoolean(BayaanRoutes.ARG_FOCUS) ?: false,
            )
            screens.adhkar(scope, args)
        }

        composable(
            route = BayaanRoutes.UPLOADS_PATTERN,
            arguments = listOf(
                navArgument(BayaanRoutes.ARG_ORGANIZE_UPLOAD_ID) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
            ),
        ) { entry ->
            DestinationBackHandler(currentPageBack)
            val organizeUploadId = entry.arguments?.getString(BayaanRoutes.ARG_ORGANIZE_UPLOAD_ID)
                ?.takeIf { it.isNotBlank() }
            val slot = screens.uploads
            if (slot != null) {
                slot(scope, organizeUploadId)
            } else {
                UnavailableDestination(strings.get("common:terms.uploads", fallback = "Uploads"), scope.actions.back)
            }
        }

        composable(
            route = BayaanRoutes.SHARE_CARD_PATTERN,
            arguments = listOf(
                navArgument(BayaanRoutes.ARG_SURAH) { type = NavType.IntType },
                navArgument(BayaanRoutes.ARG_AYAH) { type = NavType.IntType },
                navArgument(BayaanRoutes.ARG_END) {
                    type = NavType.IntType
                    defaultValue = 0
                },
            ),
        ) { entry ->
            DestinationBackHandler(currentPageBack)
            val args = BayaanRoutes.parseShareCardArgs(
                surah = entry.arguments?.getInt(BayaanRoutes.ARG_SURAH),
                ayah = entry.arguments?.getInt(BayaanRoutes.ARG_AYAH),
                end = entry.arguments?.getInt(BayaanRoutes.ARG_END)?.takeIf { it > 0 },
            )
            val slot = screens.shareCard
            if (args != null && slot != null) {
                slot(scope, args)
            } else {
                UnavailableDestination(strings.get("common:actions.share", fallback = "Share"), scope.actions.back)
            }
        }

        composable(
            route = BayaanRoutes.SETTINGS_PAGE_PATTERN,
            arguments = listOf(navArgument(BayaanRoutes.ARG_SETTINGS_ROUTE) { type = NavType.StringType }),
        ) { entry ->
            DestinationBackHandler(currentPageBack)
            screens.settingsPage(scope, entry.arguments?.getString(BayaanRoutes.ARG_SETTINGS_ROUTE).orEmpty())
        }

        composable(
            route = BayaanRoutes.MUSHAF_PATTERN,
            arguments = listOf(
                navArgument(BayaanRoutes.ARG_PAGE) {
                    type = NavType.IntType
                    defaultValue = 1
                },
                navArgument(BayaanRoutes.ARG_SURAH) {
                    type = NavType.IntType
                    defaultValue = 0
                },
                navArgument(BayaanRoutes.ARG_AYAH) {
                    type = NavType.IntType
                    defaultValue = 0
                },
                navArgument(BayaanRoutes.ARG_WORD) {
                    type = NavType.IntType
                    defaultValue = 0
                },
                navArgument(BayaanRoutes.ARG_REWAYAH) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
                navArgument(BayaanRoutes.ARG_OPENED_SURAH) {
                    type = NavType.IntType
                    defaultValue = 0
                },
            ),
            // Exact origin/develop RTL parity (`ANDROID_SPEC.md` §3.2):
            // Slide from left in Arabic RTL vs slide from right in LTR.
            enterTransition = {
                slideInHorizontally(initialOffsetX = { fullWidth -> if (isRtl) -fullWidth else fullWidth })
            },
            popExitTransition = {
                slideOutHorizontally(targetOffsetX = { fullWidth -> if (isRtl) -fullWidth else fullWidth })
            },
        ) { entry ->
            DestinationBackHandler(currentPageBack)
            val args = BayaanRoutes.parseMushafArgs(
                page = entry.arguments?.getInt(BayaanRoutes.ARG_PAGE),
                surah = entry.arguments?.getInt(BayaanRoutes.ARG_SURAH),
                ayah = entry.arguments?.getInt(BayaanRoutes.ARG_AYAH),
                word = entry.arguments?.getInt(BayaanRoutes.ARG_WORD)?.takeIf { it > 0 },
                rewayah = entry.arguments?.getString(BayaanRoutes.ARG_REWAYAH),
                openedSurah = entry.arguments?.getInt(BayaanRoutes.ARG_OPENED_SURAH),
            )
            screens.mushaf(scope, args)
        }
    }
}

/** Neutral page for a destination whose screen slot has not been supplied by the app shell. */
@Composable
private fun UnavailableDestination(
    title: String,
    onBack: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.background)
            .statusBarsPadding()
            .padding(24.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            text = title,
            style = Bayaan.type.style(18f, FontWeight.Bold),
            color = colors.text,
        )
        Spacer(Modifier.height(8.dp))
        Text(
            text = strings.get("common:status.empty", fallback = "Nothing here yet"),
            style = Bayaan.type.style(13f, FontWeight.Normal),
            color = colors.text(0.55f),
        )
        Spacer(Modifier.height(16.dp))
        Text(
            text = strings.get("common:actions.back", fallback = "Back"),
            style = Bayaan.type.style(14f, FontWeight.SemiBold),
            color = colors.readablePrimary,
            modifier = Modifier.clickable(role = Role.Button, onClick = onBack),
        )
    }
}

/**
 * Handles Back at once, on the stack as it is. `NavHost`'s own handler waits for the next turn of the main
 * thread and still takes the page it saw last: when a tap has left that page in the meantime, which a slow
 * phone delivers together with Back, it crashes ("Cannot transition entry that is not in the back stack").
 *
 * Has to sit inside the destination, before its screen: outside it `NavHost`'s handler comes first, and
 * after it the screen's handlers could not go first.
 */
@Composable
private fun DestinationBackHandler(onBack: (() -> Unit)?) {
    BackHandler(enabled = onBack != null) { onBack?.invoke() }
}
