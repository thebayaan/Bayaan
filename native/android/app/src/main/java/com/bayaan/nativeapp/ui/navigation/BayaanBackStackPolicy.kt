package com.bayaan.nativeapp.ui.navigation

import android.os.Build

/**
 * Authoritative 6-level Android hardware-Back / system-gesture priority contract matching
 * `ANDROID_SPEC.md` §3.2 and `develop-ref` (`VerseActionsSheet`, `PlayerHost`, `MushafSearchView`,
 * `MainActivity.kt:52-64`):
 *
 * 1. [SUB_SHEET]: `VerseActionsSheet` sub-screen (`tafseer`, `share`, `note`, `words`, `similar`,
 *    `phrases`, etc.) -> step back to Actions Hub.
 * 2. [HUB_OR_MODAL]: Actions Hub / `ModalBottomSheet` / `AdaptiveActionSheet` / `WhatsNewModal` /
 *    `ShareCardSheet` -> dismiss modal.
 * 3. [FULL_PLAYER]: Full Player -> exit `isImmersive` / queue / control sheet first, then collapse
 *    to MiniPlayer.
 * 4. [READER_OR_DETAIL]: Mushaf `MushafSearchView` (clear focus -> close search) or active detail /
 *    reader stack route (`mushaf`, `reciterDetail`, `browseAll`, `systemPlaylist`, `adhkar`,
 *    `uploads`, sub-screen inside `Collection` or `Settings`) -> pop to tab root.
 * 5. [TAB_ROOT_TO_HOME]: Non-Home top-level tab root (`Surahs`, `Search`, `Collection`, `Settings`)
 *    -> switch back to `Home`.
 * 6. [HOME_ROOT_BACKGROUND]: Root `Home` screen -> on API <= 30 `moveTaskToBack(false)`, on
 *    API >= 31 delegate to system default backgrounding (Predictive Back safe).
 */
enum class BayaanBackStackLevel(val priority: Int) {
    SUB_SHEET(1),
    HUB_OR_MODAL(2),
    FULL_PLAYER(3),
    READER_OR_DETAIL(4),
    TAB_ROOT_TO_HOME(5),
    HOME_ROOT_BACKGROUND(6),
}

/** Snapshot of active shell layers evaluated by [BayaanBackStackPolicy.resolve]. */
data class BayaanBackStackSnapshot(
    val hasVerseActionsSubScreen: Boolean = false,
    val hasHubOrModalSheetOpen: Boolean = false,
    val isFullPlayerOpen: Boolean = false,
    val hasReaderSearchOrDetailOnStack: Boolean = false,
    val currentRoute: String? = BayaanRoutes.HOME,
)

/** Action produced by Level-6 root back handling. */
enum class RootBackAction {
    MOVE_TASK_TO_BACK,
    SYSTEM_DEFAULT,
}

/** Pure policy resolving the exact 6-level Android Back priority for runtime & unit tests. */
object BayaanBackStackPolicy {
    fun resolve(snapshot: BayaanBackStackSnapshot): BayaanBackStackLevel = when {
        snapshot.hasVerseActionsSubScreen -> BayaanBackStackLevel.SUB_SHEET
        snapshot.hasHubOrModalSheetOpen -> BayaanBackStackLevel.HUB_OR_MODAL
        snapshot.isFullPlayerOpen -> BayaanBackStackLevel.FULL_PLAYER
        snapshot.hasReaderSearchOrDetailOnStack ||
            (snapshot.currentRoute != null && !BayaanRoutes.isTopLevel(snapshot.currentRoute)) ->
            BayaanBackStackLevel.READER_OR_DETAIL
        BayaanRoutes.isTopLevel(snapshot.currentRoute) &&
            snapshot.currentRoute != BayaanRoutes.HOME ->
            BayaanBackStackLevel.TAB_ROOT_TO_HOME
        else -> BayaanBackStackLevel.HOME_ROOT_BACKGROUND
    }

    /**
     * Matches `develop-ref/android/app/src/main/java/com/bayaan/app/MainActivity.kt:52-64`:
     * API <= 30 (`Build.VERSION_CODES.R`) explicitly moves the root task to background instead of
     * finishing the Activity, aligning with Android 12+ (API >= 31) default back behavior.
     */
    fun rootBackActionForSdk(sdkInt: Int = Build.VERSION.SDK_INT): RootBackAction =
        if (sdkInt <= Build.VERSION_CODES.R) {
            RootBackAction.MOVE_TASK_TO_BACK
        } else {
            RootBackAction.SYSTEM_DEFAULT
        }
}
