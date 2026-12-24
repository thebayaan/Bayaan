package com.bayaan.nativeapp.ui.navigation

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.collection.CollectionDestination
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.BayaanTabletSidebar
import com.bayaan.nativeapp.ui.components.SidebarSection
import com.bayaan.nativeapp.ui.components.TabBarItem
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.ProfileFilledVector
import com.bayaan.nativeapp.ui.components.icons.ProfileOutlineVector
import com.bayaan.nativeapp.ui.components.icons.bayaanImageVector

/** What the chrome around the pages decides: the marked tab, the player on show and the sidebar. */

/** A tab's first screen marks its own tab, a pushed page the tab whose stack it is in. */
internal fun activeTabKey(currentRoute: String?, ownerTab: String): String =
    currentRoute?.takeIf { BayaanRoutes.isTopLevel(it) } ?: ownerTab

/** Adhkar has its own player: the mini-player and the full player are the Quran's (`FloatingPlayer`). */
internal val PlayerUiState.hasQuranTrack: Boolean
    get() = currentTrack != null && activeSource != AudioSourceKind.ADHKAR

internal val MiniPlayerState.showsQuranPlayer: Boolean
    get() = isVisible && source != AudioSourceKind.ADHKAR

internal const val SIDEBAR_ADHKAR = "adhkar"
internal const val SIDEBAR_UPLOADS = "uploads"

/** Collection's sections in sidebar order (`sidebarNav.ts` `LIBRARY_SECTIONS`) with their labels. */
private val SIDEBAR_SECTION_LABELS = listOf(
    "loved" to "collection:collectionScreen.loved",
    "downloads" to "common:terms.downloads",
    "bookmarks" to "common:terms.bookmarks",
    "notes" to "collection:collectionScreen.notes",
    "playlists" to "common:terms.playlists",
    "reciters" to "common:terms.reciters",
    SIDEBAR_UPLOADS to "common:terms.uploads",
)

private fun sidebarSection(key: String, label: String): SidebarSection = when (key) {
    "loved" -> SidebarSection(
        key,
        label,
        bayaanImageVector(BayaanIcon.Heart),
        bayaanImageVector(BayaanIcon.Heart, filled = true),
    )
    "downloads" -> SidebarSection(key, label, bayaanImageVector(BayaanIcon.Download))
    "bookmarks" -> SidebarSection(key, label, BayaanMushafIcons.BookmarkOutline)
    "notes" -> SidebarSection(key, label, BayaanMushafIcons.FileText)
    "playlists" -> SidebarSection(key, label, bayaanImageVector(BayaanIcon.Playlist))
    "reciters" -> SidebarSection(key, label, ProfileOutlineVector, ProfileFilledVector)
    else -> SidebarSection(key, label, bayaanImageVector(BayaanIcon.Microphone))
}

private fun sectionKeyOf(destination: CollectionDestination): String? = when (destination) {
    CollectionDestination.Hub -> null
    CollectionDestination.Loved -> "loved"
    CollectionDestination.Downloads, is CollectionDestination.ReciterDownloads -> "downloads"
    CollectionDestination.Bookmarks, CollectionDestination.Highlights -> "bookmarks"
    CollectionDestination.Notes -> "notes"
    CollectionDestination.Playlists, is CollectionDestination.PlaylistDetail -> "playlists"
    CollectionDestination.FavoriteReciters -> "reciters"
}

/**
 * The sidebar item to mark, or null for Collection's own home in the labelled sidebar
 * (`selectedSidebarItem`). [visibleSection] is what Collection last showed, [requestedSection] what
 * it was last asked to open.
 */
internal fun sidebarSelectedKey(
    currentRoute: String?,
    ownerTab: String,
    labelled: Boolean,
    visibleSection: CollectionDestination?,
    requestedSection: CollectionDestination,
): String? = when (BayaanRoutes.routeBase(currentRoute)) {
    BayaanRoutes.ADHKAR -> SIDEBAR_ADHKAR
    BayaanRoutes.UPLOADS -> if (labelled) SIDEBAR_UPLOADS else BayaanRoutes.COLLECTION
    else -> {
        val tab = activeTabKey(currentRoute, ownerTab)
        if (tab == BayaanRoutes.COLLECTION && labelled) {
            sectionKeyOf(visibleSection ?: requestedSection)
        } else {
            tab
        }
    }
}

/** A press on the sidebar's Adhkar or on one of Collection's sections (`sidebarPress`). */
internal fun onSidebarItem(
    key: String,
    currentRoute: String?,
    visibleSection: CollectionDestination?,
    actions: BayaanNavActions,
    showHomeRoot: () -> Unit,
) {
    when (key) {
        // Adhkar lives over Home, so Back returns to Home.
        SIDEBAR_ADHKAR -> {
            showHomeRoot()
            actions.openAdhkarTarget(null, null, false)
        }
        SIDEBAR_UPLOADS -> {
            actions.openCollectionDestination(CollectionDestination.Hub)
            actions.openUploadsWithOrganize(null)
        }
        else -> {
            val section = CollectionDestination.fromDeepLinkSection(key)
            if (currentRoute == BayaanRoutes.COLLECTION && visibleSection == section) return
            actions.openCollectionDestination(section)
        }
    }
}

/** The tablet sidebar of the shell: the tabs, Adhkar and, when labelled, Collection's sections. */
@Composable
internal fun BayaanShellSidebar(
    items: List<TabBarItem>,
    currentRoute: String?,
    ownerTab: String,
    visibleSection: CollectionDestination?,
    requestedSection: CollectionDestination,
    actions: BayaanNavActions,
    onTabPress: (String) -> Unit,
    showHomeRoot: () -> Unit,
    labelled: Boolean,
    widthDp: Int,
    modifier: Modifier = Modifier,
    canToggleCollapse: Boolean = false,
    onToggleCollapsed: (() -> Unit)? = null,
    dockedPlayer: (@Composable () -> Unit)? = null,
) {
    val strings = LocalBayaanStrings.current
    val press: (String) -> Unit = { key ->
        onSidebarItem(key, currentRoute, visibleSection, actions, showHomeRoot)
    }
    BayaanTabletSidebar(
        items = items,
        selectedKey = sidebarSelectedKey(currentRoute, ownerTab, labelled, visibleSection, requestedSection),
        onSelect = { item -> onTabPress(item.key) },
        labelled = labelled,
        modifier = modifier,
        widthDp = widthDp,
        canToggleCollapse = canToggleCollapse,
        onToggleCollapsed = onToggleCollapsed,
        dockedPlayer = dockedPlayer,
        adhkarLabel = strings.get("common:terms.adhkar"),
        onOpenAdhkar = { press(SIDEBAR_ADHKAR) },
        sections = SIDEBAR_SECTION_LABELS.map { (key, labelKey) -> sidebarSection(key, strings.get(labelKey)) },
        onSelectSection = press,
    )
}
