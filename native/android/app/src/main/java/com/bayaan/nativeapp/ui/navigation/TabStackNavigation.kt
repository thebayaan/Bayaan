package com.bayaan.nativeapp.ui.navigation

import android.annotation.SuppressLint
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.navigation.NavController
import androidx.navigation.NavDestination
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.navOptions

/**
 * Per-tab stacks on top of the single root `NavHost` (`components/tablet/sidebarNav.ts`):
 * the back stack is always `[home, home pages...]` or `[home, tab, tab pages...]`.
 *
 * - Pressing the tab on show returns to its first screen; pressing another tab brings back the
 *   pages that were open there.
 * - Home is the start destination, so Navigation also files the stack of any other tab under
 *   Home's id. Restoring `home` would bring that tab back. Pages opened over Home are therefore
 *   restored through the id of the first of them ([parkedHomeChild]).
 */
@SuppressLint("ResourceType") // Destination ids here are route hashes, not `R.id` values.
internal class TabStackNavigator(
    private val navController: NavController,
    private val homeChild: MutableState<Int?>,
    private val parkedHomeChild: MutableState<Int?>,
) {
    /** The tab whose stack is on show; pages pushed over a tab belong to it. */
    fun ownerTab(): String = BayaanRoutes.TOP_LEVEL_TABS.firstOrNull { tab ->
        tab != BayaanRoutes.HOME && runCatching { navController.getBackStackEntry(tab) }.isSuccess
    } ?: BayaanRoutes.HOME

    /** Keeps track of the first page over Home. Call from the destination-changed listener. */
    fun onDestinationChanged(destination: NavDestination) {
        val route = destination.route
        when {
            route == BayaanRoutes.HOME -> homeChild.value = null
            navController.previousBackStackEntry?.destination?.route == BayaanRoutes.HOME &&
                !BayaanRoutes.isTopLevel(route) &&
                route !in FULL_SCREEN_PATTERNS -> homeChild.value = destination.id
        }
    }

    /** Shows [route]'s stack, or its first screen when the tab is already on show. */
    fun selectTab(route: String) {
        popFullScreenRoutes()
        val owner = ownerTab()
        when (route) {
            owner -> popToRoot(route)
            BayaanRoutes.HOME -> {
                navController.popBackStack(BayaanRoutes.HOME, inclusive = false, saveState = true)
                restoreHomeChild()
            }
            else -> {
                if (owner == BayaanRoutes.HOME) parkHomeChild()
                navigateToTab(route, restore = true)
            }
        }
    }

    /** Shows the first screen of [route] and forgets the pages that were open in that tab. */
    fun openTabAtRoot(route: String) {
        popFullScreenRoutes()
        val owner = ownerTab()
        if (owner == route) {
            popToRoot(route)
        } else {
            navController.clearBackStack(route)
            if (owner == BayaanRoutes.HOME) parkHomeChild()
            navigateToTab(route, restore = false)
        }
    }

    /** Leaves the page on show. Home stays, or no page would be left. */
    fun leavePage() {
        if (navController.previousBackStackEntry != null) navController.popBackStack()
    }

    /** Forgets the pages kept for [route] while another tab is on show. */
    fun forgetTab(route: String) {
        if (ownerTab() != route) navController.clearBackStack(route)
    }

    /** Shows Home itself, without the pages that were open over it. */
    fun goToHomeRoot() {
        popToRoot(BayaanRoutes.HOME)
        dropParkedHomeChild()
    }

    /**
     * Home's first screen, for Adhkar picked in the sidebar: the pages of the tab on show are kept,
     * the pages left open over Home are dropped.
     */
    fun showHomeRootKeepingTabs() {
        popFullScreenRoutes()
        if (ownerTab() == BayaanRoutes.HOME) {
            popToRoot(BayaanRoutes.HOME)
        } else {
            navController.popBackStack(BayaanRoutes.HOME, inclusive = false, saveState = true)
        }
        dropParkedHomeChild()
        homeChild.value = null
    }

    private fun popToRoot(route: String) {
        val popped = navController.popBackStack(route, inclusive = false)
        if (!popped && route == BayaanRoutes.HOME && navController.currentDestination?.route != BayaanRoutes.HOME) {
            navController.navigate(BayaanRoutes.HOME) {
                popUpTo(navController.graph.findStartDestination().id) { inclusive = true }
                launchSingleTop = true
            }
        }
    }

    private fun navigateToTab(route: String, restore: Boolean) {
        navController.navigate(route) {
            popUpTo(navController.graph.findStartDestination().id) { saveState = true }
            launchSingleTop = true
            restoreState = restore
        }
    }

    /** The reader, its pages and the share card cover the tabs, so no tab's stack keeps them. */
    private fun popFullScreenRoutes() {
        FULL_SCREEN_PATTERNS.forEach { pattern ->
            navController.popBackStack(pattern, inclusive = true)
        }
    }

    /** Called right before the pages over Home are saved by [navigateToTab]. */
    private fun parkHomeChild() {
        val child = homeChild.value
        dropParkedHomeChild()
        homeChild.value = null
        if (child == null) return
        if (runCatching { navController.getBackStackEntry(BayaanRoutes.ADHKAR_PATTERN) }.isSuccess) {
            // `sidebarNav.ts`: pressing Home from another tab leaves Adhkar, wherever it is in the stack.
            navController.popBackStack(BayaanRoutes.HOME, inclusive = false)
            return
        }
        // Navigation does not overwrite an entry that is already saved under this id.
        navController.clearBackStack(child)
        parkedHomeChild.value = child
    }

    private fun restoreHomeChild() {
        val child = parkedHomeChild.value ?: return
        parkedHomeChild.value = null
        navController.navigate(
            child,
            null,
            navOptions {
                launchSingleTop = true
                restoreState = true
            },
        )
        homeChild.value = child
    }

    private fun dropParkedHomeChild() {
        parkedHomeChild.value?.let { navController.clearBackStack(it) }
        parkedHomeChild.value = null
    }

    private companion object {
        val FULL_SCREEN_PATTERNS = listOf(
            BayaanRoutes.MUSHAF_PATTERN,
            BayaanRoutes.SHARE_CARD_PATTERN,
            BayaanRoutes.SETTINGS_PAGE_PATTERN,
        )
    }
}

@Composable
internal fun rememberTabStackNavigator(navController: NavController): TabStackNavigator {
    val homeChild = rememberSaveable { mutableStateOf<Int?>(null) }
    val parkedHomeChild = rememberSaveable { mutableStateOf<Int?>(null) }
    return remember(navController, homeChild, parkedHomeChild) {
        TabStackNavigator(navController, homeChild, parkedHomeChild)
    }
}
