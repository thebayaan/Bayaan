package com.bayaan.nativeapp.ui.components.icons

import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import java.util.concurrent.ConcurrentHashMap

/**
 * Production Bayaan custom icon set, ported 1:1 from `Bayaan-hifz/components/Icons.tsx`
 * (plus clean 2px round-stroke Ionicons-style chevron/close/more/locate/stop/arrow-back equivalents).
 */
enum class BayaanIcon {
    Home,
    Search,
    Collection,
    Settings,
    Quran,
    Play,
    Pause,
    Previous,
    Next,
    SeekForward15,
    SeekBackward15,
    Timer,
    Heart,
    Repeat,
    RepeatAll,
    RepeatOne,
    Queue,
    Ambient,
    Shuffle,
    Download,
    Playlist,
    Check,
    Trash,
    Microphone,
    Tafseer,
    Highlight,
    Star,
    Makkah,
    Madinah,
    Share,
    Copy,
    Sun,
    Moon,
    Tasbih,

    /** Backed by `MushafPagePillIcon`. */
    ReaderOptions,
    ChevronDown,
    ChevronRight,
    ChevronLeft,
    Close,
    MoreHorizontal,
    Locate,
    Stop,
    ArrowBack,

    /** SF `book.closed` look; Hifz tab icon (outline + filled). */
    Hifz,
    Plus,

    /** Three horizontal lines (queue reorder handle). */
    Menu,

    /** Feather `sidebar`. */
    Sidebar,

    /** The Bayaan star of the sidebar header. */
    Logo,
}

private val iconCache = ConcurrentHashMap<Int, ImageVector>()

/**
 * Returns the cached 24dp [ImageVector] for [icon]. [filled] falls back to the outline variant when
 * the production icon has no filled variant. Paths are opaque black; tint via `Icon(tint = ...)`.
 */
fun bayaanImageVector(
    icon: BayaanIcon,
    filled: Boolean = false,
): ImageVector {
    val useFilled = filled && icon in BayaanIconsWithFilledVariant
    val key = icon.ordinal * 2 + (if (useFilled) 1 else 0)
    return iconCache.computeIfAbsent(key) { resolveBayaanIcon(icon, useFilled) }
}

/** Material3 [Icon] wrapper that renders a [BayaanIcon] tinted with [tint]. */
@Composable
fun BayaanIconImage(
    icon: BayaanIcon,
    contentDescription: String?,
    modifier: Modifier = Modifier,
    tint: Color = LocalContentColor.current,
    filled: Boolean = false,
) {
    Icon(
        imageVector = bayaanImageVector(icon, filled),
        contentDescription = contentDescription,
        modifier = modifier,
        tint = tint,
    )
}
