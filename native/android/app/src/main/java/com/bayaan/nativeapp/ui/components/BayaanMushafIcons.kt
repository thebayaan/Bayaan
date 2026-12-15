package com.bayaan.nativeapp.ui.components

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.unit.dp

/**
 * Exact custom Mushaf, Reader Settings, and Verse Actions vector icons ported 1:1 from
 * `origin/develop@e7495f2e` (`components/Icons.tsx`).
 *
 * Every icon uses a normalized `24x24` viewport and opaque black paths so Compose
 * `Icon(imageVector = ..., tint = ...)` applies exact theme colors and alpha multipliers.
 */
object BayaanMushafIcons {

    /** Classic Mushaf page preview pill icon (`MushafPagePillIcon` — `Icons.tsx:1050-1178`). */
    val MushafPagePill: ImageVector by lazy {
        mushafIcon("MushafPagePill") {
            roundedRect(3f, 1.5f, 18f, 21f, 1.5f, stroke = true, strokeWidth = 1.3f)
            // Divider 1 + Surah 1 lines
            line(6f, 4f, 18f, 4f, strokeWidth = 1.4f, alpha = 0.9f)
            line(7f, 5.8f, 17f, 5.8f, strokeWidth = 0.7f, alpha = 0.45f)
            line(8f, 7.2f, 16f, 7.2f, strokeWidth = 0.7f, alpha = 0.45f)
            // Divider 2 + Surah 2 lines
            line(6f, 9f, 18f, 9f, strokeWidth = 1.4f, alpha = 0.9f)
            line(7f, 10.8f, 17f, 10.8f, strokeWidth = 0.7f, alpha = 0.45f)
            line(7.5f, 12.2f, 16.5f, 12.2f, strokeWidth = 0.7f, alpha = 0.45f)
            line(9f, 13.6f, 15f, 13.6f, strokeWidth = 0.7f, alpha = 0.45f)
            // Divider 3 + Surah 3 lines
            line(6f, 15.4f, 18f, 15.4f, strokeWidth = 1.4f, alpha = 0.9f)
            line(7f, 17.2f, 17f, 17.2f, strokeWidth = 0.7f, alpha = 0.45f)
            line(8f, 18.6f, 16f, 18.6f, strokeWidth = 0.7f, alpha = 0.45f)
            line(9f, 20f, 15f, 20f, strokeWidth = 0.7f, alpha = 0.45f)
        }
    }

    /** Verse-by-Verse / Reading List view pill icon (`ListViewPillIcon` — `Icons.tsx:1243-1290`). */
    val ListViewPill: ImageVector by lazy {
        mushafIcon("ListViewPill") {
            roundedRect(10f, 2.5f, 11f, 3f, 1.5f, fill = true, stroke = true, strokeWidth = 0.8f, fillAlpha = 0.15f, strokeAlpha = 1f)
            roundedRect(3f, 7.5f, 12f, 3f, 1.5f, fill = true, stroke = true, strokeWidth = 0.8f, alpha = 0.5f)
            roundedRect(9f, 12.5f, 12f, 3f, 1.5f, fill = true, stroke = true, strokeWidth = 0.8f, fillAlpha = 0.15f, strokeAlpha = 1f)
            roundedRect(3f, 17.5f, 11f, 3f, 1.5f, fill = true, stroke = true, strokeWidth = 0.8f, alpha = 0.5f)
        }
    }

    /** Horizontal page-flip mode icon (`HorizontalScrollPillIcon` — `Icons.tsx:1293-1384`). */
    val HorizontalScrollPill: ImageVector by lazy {
        mushafIcon("HorizontalScrollPill") {
            roundedRect(2f, 4f, 8f, 12f, 1.2f, stroke = true, strokeWidth = 1.2f)
            line(4f, 7f, 8f, 7f, strokeWidth = 0.8f, alpha = 0.5f)
            line(4f, 9.5f, 8f, 9.5f, strokeWidth = 0.8f, alpha = 0.5f)
            line(4f, 12f, 7f, 12f, strokeWidth = 0.8f, alpha = 0.5f)
            roundedRect(14f, 4f, 8f, 12f, 1.2f, stroke = true, strokeWidth = 1.2f)
            line(16f, 7f, 20f, 7f, strokeWidth = 0.8f, alpha = 0.5f)
            line(16f, 9.5f, 20f, 9.5f, strokeWidth = 0.8f, alpha = 0.5f)
            line(16f, 12f, 19f, 12f, strokeWidth = 0.8f, alpha = 0.5f)
            path("M10.5 20H13.5M12 18.5L13.5 20L12 21.5", stroke = true, strokeWidth = 1.2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    /** Vertical continuous scroll mode icon (`VerticalScrollPillIcon` — `Icons.tsx:1387-1446`). */
    val VerticalScrollPill: ImageVector by lazy {
        mushafIcon("VerticalScrollPill") {
            roundedRect(4f, 2f, 16f, 20f, 2f, stroke = true, strokeWidth = 1.3f)
            line(8f, 6f, 16f, 6f, strokeWidth = 1f, alpha = 0.5f)
            line(8f, 9f, 16f, 9f, strokeWidth = 1f, alpha = 0.5f)
            line(8f, 12f, 16f, 12f, strokeWidth = 1f, alpha = 0.5f)
            line(8f, 15f, 14f, 15f, strokeWidth = 1f, alpha = 0.5f)
            path("M12 18V22M10 20L12 22L14 20", stroke = true, strokeWidth = 1.2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    /** Book layout pill icon (`BookLayoutPillIcon` — `Icons.tsx:1449-1478`). */
    val BookLayoutPill: ImageVector by lazy {
        mushafIcon("BookLayoutPill") {
            roundedRect(2f, 3f, 20f, 17f, 1.5f, stroke = true, strokeWidth = 1.3f)
            line(12f, 4f, 12f, 7f, strokeWidth = 1.2f, alpha = 0.4f)
            line(12f, 9.5f, 12f, 12.5f, strokeWidth = 1.2f, alpha = 0.4f)
            line(12f, 15f, 12f, 18.5f, strokeWidth = 1.2f, alpha = 0.4f)
            path("M8 21L12 20L16 21", stroke = true, strokeWidth = 1.2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    /** Fullscreen layout pill icon (`FullscreenPillIcon` — `Icons.tsx:1481-1500`). */
    val FullscreenPill: ImageVector by lazy {
        mushafIcon("FullscreenPill") {
            roundedRect(3f, 3f, 18f, 18f, 2f, stroke = true, strokeWidth = 1.3f)
            path("M3 3L9 9M21 3L15 9M3 21L9 15M21 21L15 15", stroke = true, strokeWidth = 1.2f, cap = StrokeCap.Round, alpha = 0.5f)
        }
    }

    /** Dual-page tablet spread icon (`DualPagesIcon` — `Icons.tsx:1529-1604`). */
    val DualPages: ImageVector by lazy {
        mushafIcon("DualPages") {
            roundedRect(2f, 4f, 9f, 16f, 2f, stroke = true, strokeWidth = 1.5f)
            roundedRect(13f, 4f, 9f, 16f, 2f, stroke = true, strokeWidth = 1.5f)
            line(5f, 8f, 8f, 8f, strokeWidth = 1f)
            line(5f, 10.5f, 8f, 10.5f, strokeWidth = 1f)
            line(5f, 13f, 7f, 13f, strokeWidth = 1f)
            line(16f, 8f, 19f, 8f, strokeWidth = 1f)
            line(16f, 10.5f, 19f, 10.5f, strokeWidth = 1f)
            line(16f, 13f, 18f, 13f, strokeWidth = 1f)
        }
    }

    /** Tafseer stacked volumes icon (`StackedVolumesIcon` — `Icons.tsx:885-917`). */
    val StackedVolumes: ImageVector by lazy {
        mushafIcon("StackedVolumes") {
            roundedRect(2f, 4f, 13f, 17f, 1.5f, stroke = true, strokeWidth = 1.2f, alpha = 0.35f)
            roundedRect(5f, 2.5f, 13f, 17f, 1.5f, stroke = true, strokeWidth = 1.2f, alpha = 0.6f)
            roundedRect(8f, 1f, 13f, 17f, 1.5f, stroke = true, strokeWidth = 1.3f)
        }
    }

    /** Personal Note page + quill icon (`PageQuillIcon` — `Icons.tsx:920-977`). */
    val PageQuill: ImageVector by lazy {
        mushafIcon("PageQuill") {
            roundedRect(3f, 2f, 14f, 20f, 1.5f, stroke = true, strokeWidth = 1.3f)
            line(6f, 6f, 14f, 6f, strokeWidth = 0.8f, alpha = 0.4f)
            line(6f, 8.5f, 14f, 8.5f, strokeWidth = 0.8f, alpha = 0.4f)
            line(6f, 11f, 12f, 11f, strokeWidth = 0.8f, alpha = 0.4f)
            path(
                "M21 2C21 2 18 5 16 9C15 11 14.5 13 14 15L15 15.5C16.5 13.5 18 11 19.5 8C21 5 22 3 21 2Z",
                fill = true,
                stroke = true,
                strokeWidth = 1.2f,
                join = StrokeJoin.Round,
                fillAlpha = 0.15f,
                strokeAlpha = 1f,
            )
            path("M14 15L13 19L15 15.5", stroke = true, strokeWidth = 1.2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    /** Similar Verses mirror waves icon (`MirrorWavesIcon` — `Icons.tsx:980-997`). */
    val MirrorWaves: ImageVector by lazy {
        mushafIcon("MirrorWaves") {
            path("M10 4L4 8L10 12L4 16L10 20", stroke = true, strokeWidth = 1.3f, cap = StrokeCap.Round, join = StrokeJoin.Round)
            path("M14 4L20 8L14 12L20 16L14 20", stroke = true, strokeWidth = 1.3f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    /** Text Highlight bar icon (`HighlightIcon` — `Icons.tsx:1000-1047`). */
    val Highlight: ImageVector by lazy {
        mushafIcon("Highlight") {
            roundedRect(4f, 8f, 16f, 6f, 1.5f, fill = true, stroke = true, strokeWidth = 1.5f, alpha = 0.35f)
            path("M6 8V5", stroke = true, strokeWidth = 1.5f, cap = StrokeCap.Round)
            path("M10 8V6", stroke = true, strokeWidth = 1.5f, cap = StrokeCap.Round)
            path("M14 8V5.5", stroke = true, strokeWidth = 1.5f, cap = StrokeCap.Round)
            path("M18 8V6.5", stroke = true, strokeWidth = 1.5f, cap = StrokeCap.Round)
            path("M6 14V18", stroke = true, strokeWidth = 1.5f, cap = StrokeCap.Round)
            path("M10 14V17", stroke = true, strokeWidth = 1.5f, cap = StrokeCap.Round)
            path("M14 14V18", stroke = true, strokeWidth = 1.5f, cap = StrokeCap.Round)
            path("M18 14V16.5", stroke = true, strokeWidth = 1.5f, cap = StrokeCap.Round)
        }
    }

    /** Shared Phrases chain links icon (`ChainLinksIcon` — `Icons.tsx:1503-1525`). */
    val ChainLinks: ImageVector by lazy {
        mushafIcon("ChainLinks") {
            path("M9 12H15", stroke = true, strokeWidth = 1.5f, cap = StrokeCap.Round)
            roundedRect(3f, 8f, 8f, 8f, 4f, stroke = true, strokeWidth = 1.5f)
            roundedRect(13f, 8f, 8f, 8f, 4f, stroke = true, strokeWidth = 1.5f)
        }
    }

    /** Ayah Themes grouped lines icon (`GroupedLinesIcon` — `Icons.tsx:1868-1925`). */
    val GroupedLines: ImageVector by lazy {
        mushafIcon("GroupedLines") {
            roundedRect(3f, 2f, 3f, 8f, 1.5f, fill = true, fillAlpha = 0.15f)
            line(9f, 4f, 20f, 4f, strokeWidth = 1.5f)
            line(9f, 8f, 17f, 8f, strokeWidth = 1.5f)
            roundedRect(3f, 14f, 3f, 8f, 1.5f, fill = true, fillAlpha = 0.15f)
            line(9f, 16f, 20f, 16f, strokeWidth = 1.5f)
            line(9f, 20f, 15f, 20f, strokeWidth = 1.5f)
        }
    }

    /** Word Study breakdown icon (`BreakdownIcon` — `Icons.tsx:1927-2038`). */
    val Breakdown: ImageVector by lazy {
        mushafIcon("Breakdown") {
            roundedRect(3f, 2f, 18f, 6f, 2f, stroke = true, strokeWidth = 1.4f)
            line(7f, 5f, 17f, 5f, strokeWidth = 1.5f)
            line(8f, 8f, 8f, 11f, strokeWidth = 1.2f, alpha = 0.4f)
            line(12f, 8f, 12f, 11f, strokeWidth = 1.2f, alpha = 0.4f)
            line(16f, 8f, 16f, 11f, strokeWidth = 1.2f, alpha = 0.4f)
            roundedRect(2f, 11f, 5.5f, 5f, 1.5f, fill = true, stroke = true, strokeWidth = 1.2f, fillAlpha = 0.10f, strokeAlpha = 1f)
            roundedRect(9.25f, 11f, 5.5f, 5f, 1.5f, fill = true, stroke = true, strokeWidth = 1.2f, fillAlpha = 0.10f, strokeAlpha = 1f)
            roundedRect(16.5f, 11f, 5.5f, 5f, 1.5f, fill = true, stroke = true, strokeWidth = 1.2f, fillAlpha = 0.10f, strokeAlpha = 1f)
            line(3f, 19f, 6.5f, 19f, strokeWidth = 1.1f, alpha = 0.4f)
            line(10.25f, 19f, 13.75f, 19f, strokeWidth = 1.1f, alpha = 0.4f)
            line(17.5f, 19f, 21f, 19f, strokeWidth = 1.1f, alpha = 0.4f)
        }
    }

    /** Copy icon (`CopyIcon` — `Icons.tsx:2211-2233`). */
    val Copy: ImageVector by lazy {
        mushafIcon("Copy") {
            roundedRect(2f, 6f, 13f, 15f, 2f, stroke = true, strokeWidth = 1.2f, alpha = 0.35f)
            roundedRect(7f, 3f, 13f, 15f, 2f, stroke = true, strokeWidth = 1.3f)
        }
    }

    /** Share icon (`ShareIcon` — `Icons.tsx:2235-2260`). */
    val Share: ImageVector by lazy {
        mushafIcon("Share") {
            line(12f, 3f, 12f, 15f, strokeWidth = 1.4f)
            path("M8 7L12 3L16 7", stroke = true, strokeWidth = 1.3f, cap = StrokeCap.Round, join = StrokeJoin.Round)
            path("M5 12V19C5 19.55 5.45 20 6 20H18C18.55 20 19 19.55 19 19V12", stroke = true, strokeWidth = 1.3f, cap = StrokeCap.Round)
        }
    }

    /** Feather `chevrons-left` icon used in Mushaf audio transport bar (`MushafPlayerBar.tsx`). */
    val ChevronsLeft: ImageVector by lazy {
        mushafIcon("ChevronsLeft") {
            path("M11 17L6 12L11 7", stroke = true, strokeWidth = 1.9f, cap = StrokeCap.Round, join = StrokeJoin.Round)
            path("M18 17L13 12L18 7", stroke = true, strokeWidth = 1.9f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    /** Feather `chevrons-right` icon used in Mushaf audio transport bar (`MushafPlayerBar.tsx`). */
    val ChevronsRight: ImageVector by lazy {
        mushafIcon("ChevronsRight") {
            path("M13 17L18 12L13 7", stroke = true, strokeWidth = 1.9f, cap = StrokeCap.Round, join = StrokeJoin.Round)
            path("M6 17L11 12L6 7", stroke = true, strokeWidth = 1.9f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    /** Exact Ionicons `options-outline` (3 horizontal slider tracks with knobs) used in Mushaf top bar & Full Player button #1. */
    val OptionsOutline: ImageVector by lazy {
        mushafIcon("OptionsOutline") {
            // Top slider track (y = 6, knob at x = 15.75)
            line(3f, 6f, 14.25f, 6f, strokeWidth = 1.5f)
            line(17.25f, 6f, 21f, 6f, strokeWidth = 1.5f)
            circle(15.75f, 6f, 1.5f, strokeWidth = 1.5f)
            // Middle slider track (y = 12, knob at x = 8.25)
            line(3f, 12f, 6.75f, 12f, strokeWidth = 1.5f)
            line(9.75f, 12f, 21f, 12f, strokeWidth = 1.5f)
            circle(8.25f, 12f, 1.5f, strokeWidth = 1.5f)
            // Bottom slider track (y = 18, knob at x = 15.75)
            line(3f, 18f, 14.25f, 18f, strokeWidth = 1.5f)
            line(17.25f, 18f, 21f, 18f, strokeWidth = 1.5f)
            circle(15.75f, 18f, 1.5f, strokeWidth = 1.5f)
        }
    }

    /** Feather `bookmark` outline icon (1.6px stroke). */
    val BookmarkOutline: ImageVector by lazy {
        mushafIcon("BookmarkOutline") {
            path(
                "M19 21L12 16L5 21V5C5 3.895 5.895 3 7 3H17C18.105 3 19 3.895 19 5V21Z",
                stroke = true,
                strokeWidth = 1.6f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
        }
    }

    /** Feather `bookmark` filled icon. */
    val BookmarkFilled: ImageVector by lazy {
        mushafIcon("BookmarkFilled") {
            path(
                "M19 21L12 16L5 21V5C5 3.895 5.895 3 7 3H17C18.105 3 19 3.895 19 5V21Z",
                fill = true,
                stroke = true,
                strokeWidth = 1.2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
        }
    }

    /** MaterialCommunityIcons `file-tree-outline` (VerseActionsSheet Word Study Hub row — `VerseActionsSheet.tsx:1487`). */
    val FileTreeOutline: ImageVector by lazy {
        mushafIcon("FileTreeOutline") {
            path(
                "M12 13H7V18H12V20H5V10H7V11H12V13ZM8 4V6H4V4H8ZM10 2H2V8H10V2ZM20 11V13H16V11H20ZM22 9H14V15H22V9ZM20 18V20H16V18H20ZM22 16H14V22H22V16Z",
                fill = true,
            )
        }
    }

    /** Feather `chevron-left` (2px stroke). */
    val ChevronLeft: ImageVector by lazy {
        mushafIcon("ChevronLeft") {
            path("M15 18L9 12L15 6", stroke = true, strokeWidth = 2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    /** Feather `chevron-right` (2px stroke). */
    val ChevronRight: ImageVector by lazy {
        mushafIcon("ChevronRight") {
            path("M9 18L15 12L9 6", stroke = true, strokeWidth = 2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    /** Feather `chevron-down` (2px stroke). */
    val ChevronDown: ImageVector by lazy {
        mushafIcon("ChevronDown") {
            path("M6 9L12 15L18 9", stroke = true, strokeWidth = 2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    /** Feather `chevron-up` (2px stroke). */
    val ChevronUp: ImageVector by lazy {
        mushafIcon("ChevronUp") {
            path("M18 15L12 9L6 15", stroke = true, strokeWidth = 2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    /** Feather `arrow-left` (2px stroke — Android Mushaf top bar Back arrow). */
    val ArrowLeft: ImageVector by lazy {
        mushafIcon("ArrowLeft") {
            path("M19 12H5", stroke = true, strokeWidth = 2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
            path("M12 19L5 12L12 5", stroke = true, strokeWidth = 2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    /** Feather `arrow-up` (Quick Jump Asc sort). */
    val ArrowUp: ImageVector by lazy {
        mushafIcon("ArrowUp") {
            path("M12 19V5", stroke = true, strokeWidth = 2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
            path("M5 12L12 5L19 12", stroke = true, strokeWidth = 2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    /** Feather `arrow-down` (Quick Jump Desc sort). */
    val ArrowDown: ImageVector by lazy {
        mushafIcon("ArrowDown") {
            path("M12 5V19", stroke = true, strokeWidth = 2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
            path("M19 12L12 19L5 12", stroke = true, strokeWidth = 2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    /** Feather `calendar` (Quick Jump Rev sort). */
    val Calendar: ImageVector by lazy {
        mushafIcon("Calendar") {
            roundedRect(3f, 4f, 18f, 18f, 2f, stroke = true, strokeWidth = 1.8f)
            line(16f, 2f, 16f, 6f, strokeWidth = 1.8f)
            line(8f, 2f, 8f, 6f, strokeWidth = 1.8f)
            line(3f, 10f, 21f, 10f, strokeWidth = 1.8f)
        }
    }

    /** Feather `search` (Mushaf bottom bar & Quick Jump search input). */
    val Search: ImageVector by lazy {
        mushafIcon("Search") {
            circle(11f, 11f, 7.5f, strokeWidth = 1.9f)
            path("M21 21L16.65 16.65", stroke = true, strokeWidth = 1.9f, cap = StrokeCap.Round)
        }
    }

    /** Feather `file-text` (Reading List verse note indicator). */
    val FileText: ImageVector by lazy {
        mushafIcon("FileText") {
            path(
                "M14 2H6C4.895 2 4 2.895 4 4V20C4 21.105 4.895 22 6 22H18C19.105 22 20 21.105 20 20V8L14 2Z",
                stroke = true,
                strokeWidth = 1.8f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            path("M14 2V8H20", stroke = true, strokeWidth = 1.8f, cap = StrokeCap.Round, join = StrokeJoin.Round)
            line(8f, 13f, 16f, 13f, strokeWidth = 1.6f)
            line(8f, 17f, 16f, 17f, strokeWidth = 1.6f)
            line(8f, 9f, 10f, 9f, strokeWidth = 1.6f)
        }
    }

    /** Ionicons `ellipsis-horizontal` (Mushaf bottom bar & Reading List verse menu). */
    val EllipsisHorizontal: ImageVector by lazy {
        mushafIcon("EllipsisHorizontal") {
            path("M5 10.2A1.8 1.8 0 1 0 5 13.8A1.8 1.8 0 1 0 5 10.2Z", fill = true)
            path("M12 10.2A1.8 1.8 0 1 0 12 13.8A1.8 1.8 0 1 0 12 10.2Z", fill = true)
            path("M19 10.2A1.8 1.8 0 1 0 19 13.8A1.8 1.8 0 1 0 19 10.2Z", fill = true)
        }
    }

    /** Feather `x` close icon. */
    val Close: ImageVector by lazy {
        mushafIcon("Close") {
            path("M18 6L6 18", stroke = true, strokeWidth = 2f, cap = StrokeCap.Round)
            path("M6 6L18 18", stroke = true, strokeWidth = 2f, cap = StrokeCap.Round)
        }
    }

    /** Feather `check` icon. */
    val Check: ImageVector by lazy {
        mushafIcon("Check") {
            path("M20 6L9 17L4 12", stroke = true, strokeWidth = 2.2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        }
    }

    private fun mushafIcon(
        name: String,
        block: ImageVector.Builder.() -> Unit,
    ): ImageVector = ImageVector.Builder(
        name = "BayaanMushaf.$name",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply(block).build()

    private fun ImageVector.Builder.path(
        d: String,
        fill: Boolean = false,
        stroke: Boolean = false,
        strokeWidth: Float = 1.4f,
        cap: StrokeCap = StrokeCap.Butt,
        join: StrokeJoin = StrokeJoin.Miter,
        alpha: Float = 1f,
        fillAlpha: Float = alpha,
        strokeAlpha: Float = alpha,
        evenOdd: Boolean = false,
    ) {
        addPath(
            pathData = PathParser().parsePathString(d).toNodes(),
            pathFillType = if (evenOdd) PathFillType.EvenOdd else PathFillType.NonZero,
            fill = if (fill) SolidColor(Color.Black) else null,
            fillAlpha = fillAlpha,
            stroke = if (stroke) SolidColor(Color.Black) else null,
            strokeAlpha = strokeAlpha,
            strokeLineWidth = strokeWidth,
            strokeLineCap = cap,
            strokeLineJoin = join,
        )
    }

    private fun ImageVector.Builder.line(
        x1: Float,
        y1: Float,
        x2: Float,
        y2: Float,
        strokeWidth: Float = 1.2f,
        alpha: Float = 1f,
    ) {
        path(
            d = "M$x1 $y1 L$x2 $y2",
            stroke = true,
            strokeWidth = strokeWidth,
            cap = StrokeCap.Round,
            alpha = alpha,
        )
    }

    private fun ImageVector.Builder.circle(
        cx: Float,
        cy: Float,
        r: Float,
        strokeWidth: Float = 1.5f,
        alpha: Float = 1f,
    ) {
        val left = cx - r
        val right = cx + r
        path(
            d = "M$left $cy A$r $r 0 1 0 $right $cy A$r $r 0 1 0 $left $cy Z",
            stroke = true,
            strokeWidth = strokeWidth,
            alpha = alpha,
        )
    }

    private fun ImageVector.Builder.roundedRect(
        x: Float,
        y: Float,
        width: Float,
        height: Float,
        rx: Float,
        fill: Boolean = false,
        stroke: Boolean = false,
        strokeWidth: Float = 1.3f,
        alpha: Float = 1f,
        fillAlpha: Float = alpha,
        strokeAlpha: Float = alpha,
    ) {
        val r = rx.coerceAtMost(minOf(width, height) / 2f)
        val x1 = x + width
        val y1 = y + height
        val d = buildString {
            append("M${x + r} $y ")
            append("H${x1 - r} ")
            append("A$r $r 0 0 1 $x1 ${y + r} ")
            append("V${y1 - r} ")
            append("A$r $r 0 0 1 ${x1 - r} $y1 ")
            append("H${x + r} ")
            append("A$r $r 0 0 1 $x ${y1 - r} ")
            append("V${y + r} ")
            append("A$r $r 0 0 1 ${x + r} $y Z")
        }
        path(
            d = d,
            fill = fill,
            stroke = stroke,
            strokeWidth = strokeWidth,
            alpha = alpha,
            fillAlpha = fillAlpha,
            strokeAlpha = strokeAlpha,
        )
    }
}
