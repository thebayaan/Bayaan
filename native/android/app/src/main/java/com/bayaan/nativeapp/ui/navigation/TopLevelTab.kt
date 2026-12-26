package com.bayaan.nativeapp.ui.navigation

import com.bayaan.nativeapp.R
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon

/**
 * Strictly the 5 `origin/develop` top-level tabs hosted inside the single root `NavHost`
 * (`develop-ref/app/(tabs)/_layout.tsx:170-180`).
 *
 * Mushaf is always a full-screen stack route above tabs (never a tab), and no 6th `Hifz`
 * tab or `Khatmah` route exists in `origin/develop`.
 */
enum class TopLevelTab(
    val route: String,
    val labelResId: Int,
    val fallbackLabel: String,
    val icon: BayaanIcon,
    val i18nKey: String,
) {
    HOME(BayaanRoutes.HOME, R.string.nav_home, "Home", BayaanIcon.Home, "common:tabs.home"),
    SURAHS(BayaanRoutes.SURAHS, R.string.nav_surahs, "Surahs", BayaanIcon.Quran, "common:tabs.surahs"),
    SEARCH(BayaanRoutes.SEARCH, R.string.nav_search, "Search", BayaanIcon.Search, "common:tabs.search"),
    COLLECTION(BayaanRoutes.COLLECTION, R.string.nav_collection, "Collection", BayaanIcon.Collection, "common:tabs.collection"),
    SETTINGS(BayaanRoutes.SETTINGS, R.string.nav_settings, "Settings", BayaanIcon.Settings, "common:tabs.settings");

    companion object {
        /** Strictly the 5 `origin/develop` tabs in canonical order. */
        val all: List<TopLevelTab> = entries
    }
}
