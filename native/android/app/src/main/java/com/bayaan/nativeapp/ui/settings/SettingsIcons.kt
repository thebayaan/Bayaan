package com.bayaan.nativeapp.ui.settings

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.bayaanImageVector

/**
 * Exact Settings custom SVG & Feather vector icons ported 1:1 from
 * `origin/develop@e7495f2e` (`components/Icons.tsx` & `@expo/vector-icons/Feather`).
 *
 * Every vector uses a normalized `24x24` viewport and opaque black paths so Compose
 * `Icon(imageVector = ..., tint = ...)` applies theme colors and alpha cleanly.
 */
object SettingsVectors {

    // ── Custom Bayaan Settings SVG Icons (develop-ref/components/Icons.tsx) ───

    /**
     * List View flowing text lines pill icon (`ListViewPillIcon`, `Icons.tsx:1243-1290`)
     * applying exact `opacity={0.15}` to BOTH fill and stroke on bars 1 & 3 and `0.5` on bars 2 & 4.
     */
    val ListViewPill: ImageVector by lazy {
        vectorIcon("ListViewPill") {
            roundedRect(
                x = 10f,
                y = 2.5f,
                width = 11f,
                height = 3f,
                rx = 1.5f,
                fill = true,
                stroke = true,
                strokeWidth = 0.8f,
                fillAlpha = 0.15f,
                strokeAlpha = 0.15f,
            )
            roundedRect(
                x = 3f,
                y = 7.5f,
                width = 12f,
                height = 3f,
                rx = 1.5f,
                fill = true,
                stroke = true,
                strokeWidth = 0.8f,
                fillAlpha = 0.5f,
                strokeAlpha = 0.5f,
            )
            roundedRect(
                x = 9f,
                y = 12.5f,
                width = 12f,
                height = 3f,
                rx = 1.5f,
                fill = true,
                stroke = true,
                strokeWidth = 0.8f,
                fillAlpha = 0.15f,
                strokeAlpha = 0.15f,
            )
            roundedRect(
                x = 3f,
                y = 17.5f,
                width = 11f,
                height = 3f,
                rx = 1.5f,
                fill = true,
                stroke = true,
                strokeWidth = 0.8f,
                fillAlpha = 0.5f,
                strokeAlpha = 0.5f,
            )
        }
    }

    /** Split light/dark circle with cutout stars (`AutoThemeIcon`, `Icons.tsx:2167-2177`). */
    val AutoTheme: ImageVector by lazy {
        vectorIcon("AutoTheme") {
            circle(cx = 12f, cy = 12f, r = 8.5f, stroke = true, strokeWidth = 1.5f)
            // Right dark semicircle with the two star dots punched out using EvenOdd fill
            // so stars remain cleanly visible on both light and dark surfaces.
            path(
                d = "M12 3.5 A8.5 8.5 0 0 1 12 20.5 Z " +
                    "M15.5 10 A1 1 0 1 0 13.5 10 A1 1 0 1 0 15.5 10 Z " +
                    "M16.6 13.5 A0.6 0.6 0 1 0 15.4 13.5 A0.6 0.6 0 1 0 16.6 13.5 Z",
                fill = true,
                fillAlpha = 0.85f,
                evenOdd = true,
            )
        }
    }

    /** Person + audio waveform (`PersonAudioIcon`, `Icons.tsx:1606-1632`). */
    val PersonAudio: ImageVector by lazy {
        vectorIcon("PersonAudio") {
            circle(cx = 9f, cy = 7f, r = 4f, stroke = true, strokeWidth = 1.5f)
            path(
                d = "M2 21 C2 17.134 5.13401 14 9 14 C10.074 14 11.089 14.247 12 14.69",
                stroke = true,
                strokeWidth = 1.5f,
                cap = StrokeCap.Round,
            )
            path(
                d = "M18 14 V20",
                stroke = true,
                strokeWidth = 1.5f,
                cap = StrokeCap.Round,
            )
            path(
                d = "M15.5 16 C15.5 14.619 16.619 13.5 18 13.5 C19.381 13.5 20.5 14.619 20.5 16 " +
                    "V16.5 C20.5 17.052 20.052 17.5 19.5 17.5 H16.5 C15.948 17.5 15.5 17.052 15.5 16.5 V16 Z",
                stroke = true,
                strokeWidth = 1.5f,
            )
            path(
                d = "M15.5 20 C15.5 20.552 15.948 21 16.5 21 H19.5 C20.052 21 20.5 20.552 20.5 20 " +
                    "V19.5 C20.5 18.119 19.381 17 18 17 C16.619 17 15.5 18.119 15.5 19.5 V20 Z",
                stroke = true,
                strokeWidth = 1.5f,
            )
        }
    }

    /** Three stacked rows with checked middle row (`SelectionListIcon`, `Icons.tsx:1634-1673`). */
    val SelectionList: ImageVector by lazy {
        vectorIcon("SelectionList") {
            roundedRect(3f, 4f, 18f, 4.5f, 1.5f, stroke = true, strokeWidth = 1.5f)
            roundedRect(
                x = 3f,
                y = 10f,
                width = 18f,
                height = 4.5f,
                rx = 1.5f,
                fill = true,
                stroke = true,
                strokeWidth = 1.5f,
                fillAlpha = 0.15f,
                strokeAlpha = 1f,
            )
            path(
                d = "M17 11.5 L18.5 13 L20.5 10.5",
                stroke = true,
                strokeWidth = 1.5f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            roundedRect(3f, 16f, 18f, 4.5f, 1.5f, stroke = true, strokeWidth = 1.5f)
        }
    }

    /** Three-tier storage cylinder (`DatabaseIcon`, `Icons.tsx:1675-1693`). */
    val Database: ImageVector by lazy {
        vectorIcon("Database") {
            path(
                d = "M12 3 C7.582 3 4 4.343 4 6 C4 7.657 7.582 9 12 9 C16.418 9 20 7.657 20 6 C20 4.343 16.418 3 12 3 Z",
                stroke = true,
                strokeWidth = 1.5f,
            )
            path(
                d = "M4 6 V12 C4 13.657 7.582 15 12 15 C16.418 15 20 13.657 20 12 V6",
                stroke = true,
                strokeWidth = 1.5f,
            )
            path(
                d = "M4 12 V18 C4 19.657 7.582 21 12 21 C16.418 21 20 19.657 20 18 V12",
                stroke = true,
                strokeWidth = 1.5f,
            )
        }
    }

    /** Three stars above underline (`ThreeStarsReviewIcon`, `Icons.tsx:2179-2209`). */
    val ThreeStarsReview: ImageVector by lazy {
        vectorIcon("ThreeStarsReview") {
            path(
                d = "M5 10 L5.8 12.5 H8.3 L6.3 14 L7 16.5 L5 15 L3 16.5 L3.7 14 L1.7 12.5 H4.2 Z",
                stroke = true,
                strokeWidth = 1.2f,
                join = StrokeJoin.Round,
            )
            path(
                d = "M12 4 L13.2 7.5 H16.7 L13.8 9.5 L14.8 13 L12 11 L9.2 13 L10.2 9.5 L7.3 7.5 H10.8 Z",
                stroke = true,
                strokeWidth = 1.3f,
                join = StrokeJoin.Round,
            )
            path(
                d = "M19 10 L19.8 12.5 H22.3 L20.3 14 L21 16.5 L19 15 L17 16.5 L17.7 14 L15.7 12.5 H18.2 Z",
                stroke = true,
                strokeWidth = 1.2f,
                join = StrokeJoin.Round,
            )
            line(5f, 20f, 19f, 20f, strokeWidth = 1.2f)
        }
    }

    /** Lightbulb (`LightbulbIcon`, `Icons.tsx:1695-1715`). */
    val Lightbulb: ImageVector by lazy {
        vectorIcon("Lightbulb") {
            path(d = "M9 21 H15", stroke = true, strokeWidth = 1.5f, cap = StrokeCap.Round)
            path(
                d = "M12 3 C8.134 3 5 6.134 5 10 C5 12.386 6.21 14.478 8.062 15.68 " +
                    "C8.621 16.042 9 16.669 9 17.333 V18 H15 V17.333 " +
                    "C15 16.669 15.379 16.042 15.938 15.68 C17.79 14.478 19 12.386 19 10 C19 6.134 15.866 3 12 3 Z",
                stroke = true,
                strokeWidth = 1.5f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            line(9f, 18f, 15f, 18f, strokeWidth = 1.5f)
        }
    }

    /** Rounded speech bubble with three dots (`ChatBubbleIcon`, `Icons.tsx:1717-1730`). */
    val ChatBubble: ImageVector by lazy {
        vectorIcon("ChatBubble") {
            path(
                d = "M12 3 C7.029 3 3 6.582 3 11 C3 13.245 4.093 15.266 5.858 16.677 " +
                    "C5.965 17.549 5.558 18.656 4.858 19.564 C6.487 19.415 8.108 18.837 9.177 18.147 " +
                    "C10.065 18.37 11.015 18.5 12 18.5 C16.971 18.5 21 14.918 21 10.75 C21 6.582 16.971 3 12 3 Z",
                stroke = true,
                strokeWidth = 1.5f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            circle(cx = 8.5f, cy = 11f, r = 1f, fill = true)
            circle(cx = 12f, cy = 11f, r = 1f, fill = true)
            circle(cx = 15.5f, cy = 11f, r = 1f, fill = true)
        }
    }

    /** Gift box (`GiftBoxIcon`, `Icons.tsx:1732-1764`). */
    val GiftBox: ImageVector by lazy {
        vectorIcon("GiftBox") {
            roundedRect(3f, 8f, 18f, 4f, 1f, stroke = true, strokeWidth = 1.5f)
            path(
                d = "M5 12 V20 C5 20.552 5.448 21 6 21 H18 C18.552 21 19 20.552 19 20 V12",
                stroke = true,
                strokeWidth = 1.5f,
            )
            line(12f, 8f, 12f, 21f, strokeWidth = 1.5f)
            path(
                d = "M12 8 C12 8 12 5 9.5 4 C7 3 7 5.5 8.5 6.5 C10 7.5 12 8 12 8 Z",
                stroke = true,
                strokeWidth = 1.5f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            path(
                d = "M12 8 C12 8 12 5 14.5 4 C17 3 17 5.5 15.5 6.5 C14 7.5 12 8 12 8 Z",
                stroke = true,
                strokeWidth = 1.5f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
        }
    }

    /** Circular info icon (`InfoRoundedIcon`, `Icons.tsx:1766-1780`). */
    val InfoRounded: ImageVector by lazy {
        vectorIcon("InfoRounded") {
            circle(cx = 12f, cy = 12f, r = 9f, stroke = true, strokeWidth = 1.5f)
            line(12f, 11f, 12f, 17f, strokeWidth = 1.5f)
            circle(cx = 12f, cy = 8f, r = 1f, fill = true)
        }
    }

    /** Ribbon medal (`MedalIcon`, `Icons.tsx:1782-1794`). */
    val Medal: ImageVector by lazy {
        vectorIcon("Medal") {
            circle(cx = 12f, cy = 9f, r = 6f, stroke = true, strokeWidth = 1.5f)
            circle(cx = 12f, cy = 9f, r = 3f, stroke = true, strokeWidth = 1.5f)
            path(
                d = "M7.5 13.5 L5 21 L8.5 19 L12 21 L15.5 19 L19 21 L16.5 13.5",
                stroke = true,
                strokeWidth = 1.5f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
        }
    }

    /** Document with checkmark (`DocCheckIcon`, `Icons.tsx:1796-1818`). */
    val DocCheck: ImageVector by lazy {
        vectorIcon("DocCheck") {
            path(
                d = "M6 2 C4.895 2 4 2.895 4 4 V20 C4 21.105 4.895 22 6 22 H18 C19.105 22 20 21.105 20 20 V8 L14 2 H6 Z",
                stroke = true,
                strokeWidth = 1.5f,
                join = StrokeJoin.Round,
            )
            path(d = "M14 2 V8 H20", stroke = true, strokeWidth = 1.5f, join = StrokeJoin.Round)
            path(
                d = "M9 14 L11 16 L15 12",
                stroke = true,
                strokeWidth = 1.5f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
        }
    }

    /** Shield with padlock (`ShieldLockIcon`, `Icons.tsx:1820-1844`). */
    val ShieldLock: ImageVector by lazy {
        vectorIcon("ShieldLock") {
            path(
                d = "M12 3 L4 7 V12 C4 16.418 7.582 20.5 12 21.5 C16.418 20.5 20 16.418 20 12 V7 L12 3 Z",
                stroke = true,
                strokeWidth = 1.5f,
                join = StrokeJoin.Round,
            )
            roundedRect(9.5f, 11f, 5f, 4f, 1f, stroke = true, strokeWidth = 1.5f)
            path(
                d = "M10.5 11 V9.5 C10.5 8.672 11.172 8 12 8 C12.828 8 13.5 8.672 13.5 9.5 V11",
                stroke = true,
                strokeWidth = 1.5f,
                cap = StrokeCap.Round,
            )
        }
    }

    // ── Feather Monochrome Outline Icons (develop-ref @expo/vector-icons/Feather) ─

    /** Feather `globe` (`strokeWidth = 2`). */
    val Globe: ImageVector by lazy {
        vectorIcon("FeatherGlobe") {
            circle(cx = 12f, cy = 12f, r = 10f, stroke = true, strokeWidth = 2f)
            line(2f, 12f, 22f, 12f, strokeWidth = 2f)
            path(
                d = "M12 2 A15.3 15.3 0 0 1 16 12 A15.3 15.3 0 0 1 12 22 A15.3 15.3 0 0 1 8 12 A15.3 15.3 0 0 1 12 2 Z",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
        }
    }

    /** Feather `github` (`strokeWidth = 2`). */
    val GitHub: ImageVector by lazy {
        vectorIcon("FeatherGitHub") {
            path(
                d = "M9 19 C4 20.5 4 16.5 2 16 M16 22 V18.13 " +
                    "A3.37 3.37 0 0 0 15.06 15.52 C18.2 15.17 21.5 13.98 21.5 8.52 " +
                    "A5.44 5.44 0 0 0 20 4.77 A5.07 5.07 0 0 0 19.91 1 S18.73 0.65 16 2.48 " +
                    "A13.38 13.38 0 0 0 9 2.48 C6.27 0.65 5.09 1 5.09 1 A5.07 5.07 0 0 0 5 4.77 " +
                    "A5.44 5.44 0 0 0 3.5 8.55 C3.5 13.97 6.8 15.16 9.94 15.55 " +
                    "A3.37 3.37 0 0 0 9 18.13 V22",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
        }
    }

    /** Feather `bar-chart-2` (`strokeWidth = 2`). */
    val BarChart2: ImageVector by lazy {
        vectorIcon("FeatherBarChart2") {
            line(18f, 20f, 18f, 10f, strokeWidth = 2f)
            line(12f, 20f, 12f, 4f, strokeWidth = 2f)
            line(6f, 20f, 6f, 14f, strokeWidth = 2f)
        }
    }

    /** Feather `external-link` (never mirrored in RTL per `VISUAL_SPEC_M8_M9_ANDROID.json`). */
    val ExternalLink: ImageVector by lazy {
        vectorIcon("FeatherExternalLink", autoMirror = false) {
            path(
                d = "M18 13 V19 A2 2 0 0 1 16 21 H5 A2 2 0 0 1 3 19 V8 A2 2 0 0 1 5 6 H11",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            path(
                d = "M15 3 H21 V9",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            line(10f, 14f, 21f, 3f, strokeWidth = 2f)
        }
    }

    /** Feather `chevron-right` (automatically mirrored in Arabic RTL). */
    val ChevronRight: ImageVector by lazy {
        vectorIcon("FeatherChevronRight", autoMirror = true) {
            path(
                d = "M9 18 L15 12 L9 6",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
        }
    }

    /** Feather `arrow-left` (automatically mirrored in Arabic RTL for back navigation). */
    val ArrowBack: ImageVector by lazy {
        vectorIcon("FeatherArrowBack", autoMirror = true) {
            line(19f, 12f, 5f, 12f, strokeWidth = 2f)
            path(
                d = "M12 19 L5 12 L12 5",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
        }
    }

    /** Feather `alert-circle`. */
    val AlertCircle: ImageVector by lazy {
        vectorIcon("FeatherAlertCircle") {
            circle(cx = 12f, cy = 12f, r = 10f, stroke = true, strokeWidth = 2f)
            line(12f, 8f, 12f, 12f, strokeWidth = 2f)
            line(12f, 16f, 12.01f, 16f, strokeWidth = 2f)
        }
    }

    /** Feather `minus`. */
    val Minus: ImageVector by lazy {
        vectorIcon("FeatherMinus") {
            line(5f, 12f, 19f, 12f, strokeWidth = 2f)
        }
    }

    /** Feather `plus`. */
    val Plus: ImageVector by lazy {
        vectorIcon("FeatherPlus") {
            line(12f, 5f, 12f, 19f, strokeWidth = 2f)
            line(5f, 12f, 19f, 12f, strokeWidth = 2f)
        }
    }

    /** Feather `user`. */
    val User: ImageVector by lazy {
        vectorIcon("FeatherUser") {
            path(
                d = "M20 21 V19 A4 4 0 0 0 16 15 H8 A4 4 0 0 0 4 19 V21",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            circle(cx = 12f, cy = 7f, r = 4f, stroke = true, strokeWidth = 2f)
        }
    }

    /** Feather `shuffle`. */
    val Shuffle: ImageVector by lazy {
        vectorIcon("FeatherShuffle") {
            path(
                d = "M16 3 H21 V8",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            line(4f, 20f, 21f, 3f, strokeWidth = 2f)
            path(
                d = "M21 16 V21 H16",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            line(15f, 15f, 21f, 21f, strokeWidth = 2f)
            line(4f, 4f, 9f, 9f, strokeWidth = 2f)
        }
    }

    /** Feather `check-circle`. */
    val CheckCircle: ImageVector by lazy {
        vectorIcon("FeatherCheckCircle") {
            path(
                d = "M22 11.08 V12 A10 10 0 1 1 16.07 2.86",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            path(
                d = "M22 4 L12 14.01 L9 11.01",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
        }
    }

    /** Feather `download`. */
    val Download: ImageVector by lazy {
        vectorIcon("FeatherDownload") {
            path(
                d = "M21 15 V19 A2 2 0 0 1 19 21 H5 A2 2 0 0 1 3 19 V15",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            path(
                d = "M7 10 L12 15 L17 10",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            line(12f, 15f, 12f, 3f, strokeWidth = 2f)
        }
    }

    /** Feather `trash-2`. */
    val Trash2: ImageVector by lazy {
        vectorIcon("FeatherTrash2") {
            path(
                d = "M3 6 H5 H21",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            path(
                d = "M19 6 V20 A2 2 0 0 1 17 22 H7 A2 2 0 0 1 5 20 V6 M8 6 V4 A2 2 0 0 1 10 2 H14 A2 2 0 0 1 16 4 V6",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            line(10f, 11f, 10f, 17f, strokeWidth = 2f)
            line(14f, 11f, 14f, 17f, strokeWidth = 2f)
        }
    }

    /** Feather `bell` (Reminders row). */
    val Bell: ImageVector by lazy {
        vectorIcon("FeatherBell") {
            strokedPaths(
                "M18 8 A6 6 0 0 0 6 8 C6 15 3 17 3 17 H21 C21 17 18 15 18 8",
                "M13.73 21 A2 2 0 0 1 10.27 21",
            )
        }
    }

    /** Feather `bell-off` (notifications are off). */
    val BellOff: ImageVector by lazy {
        vectorIcon("FeatherBellOff") {
            strokedPaths(
                "M13.73 21 A2 2 0 0 1 10.27 21",
                "M18.63 13 A17.89 17.89 0 0 1 18 8",
                "M6.26 6.26 A5.86 5.86 0 0 0 6 8 C6 15 3 17 3 17 H17",
                "M18 8 A6 6 0 0 0 8.67 3",
                "M1 1 L23 23",
            )
        }
    }

    /** Feather `refresh-cw` (legacy migration row). */
    val RefreshCw: ImageVector by lazy {
        vectorIcon("FeatherRefreshCw") {
            path(
                d = "M23 4 V10 H17",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            path(
                d = "M1 20 V14 H7",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
            path(
                d = "M3.51 9 A9 9 0 0 1 18.36 5.64 L23 10 M1 14 L5.64 18.36 A9 9 0 0 0 20.49 15",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
        }
    }

    /** Feather `folder`. */
    val Folder: ImageVector by lazy {
        vectorIcon("FeatherFolder") {
            path(
                d = "M22 19 A2 2 0 0 1 20 21 H4 A2 2 0 0 1 2 19 V5 A2 2 0 0 1 4 3 H9 L11 6 H20 A2 2 0 0 1 22 8 Z",
                stroke = true,
                strokeWidth = 2f,
                cap = StrokeCap.Round,
                join = StrokeJoin.Round,
            )
        }
    }

    // ── Vector Builder DSL ────────────────────────────────────────────────────

    private fun vectorIcon(
        name: String,
        autoMirror: Boolean = false,
        block: ImageVector.Builder.() -> Unit,
    ): ImageVector = ImageVector.Builder(
        name = "BayaanSettings.$name",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
        autoMirror = autoMirror,
    ).apply(block).build()

    private fun ImageVector.Builder.path(
        d: String,
        fill: Boolean = false,
        stroke: Boolean = false,
        strokeWidth: Float = 1.5f,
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

    /** Feather's outline: 2 wide with round ends and corners. */
    private fun ImageVector.Builder.strokedPaths(vararg paths: String) = paths.forEach { d ->
        path(d = d, stroke = true, strokeWidth = 2f, cap = StrokeCap.Round, join = StrokeJoin.Round)
    }

    private fun ImageVector.Builder.line(
        x1: Float,
        y1: Float,
        x2: Float,
        y2: Float,
        strokeWidth: Float = 1.5f,
    ) {
        path(
            d = "M$x1 $y1 L$x2 $y2",
            stroke = true,
            strokeWidth = strokeWidth,
            cap = StrokeCap.Round,
        )
    }

    private fun ImageVector.Builder.circle(
        cx: Float,
        cy: Float,
        r: Float,
        fill: Boolean = false,
        stroke: Boolean = false,
        strokeWidth: Float = 1.5f,
    ) {
        val left = cx - r
        val right = cx + r
        path(
            d = "M$left $cy A$r $r 0 1 0 $right $cy A$r $r 0 1 0 $left $cy Z",
            fill = fill,
            stroke = stroke,
            strokeWidth = strokeWidth,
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
        strokeWidth: Float = 1.5f,
        fillAlpha: Float = 1f,
        strokeAlpha: Float = 1f,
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
            fillAlpha = fillAlpha,
            strokeAlpha = strokeAlpha,
        )
    }
}

/**
 * Icon descriptor for a Settings hub item pairing the exact [ImageVector] with whether it is a
 * custom Bayaan SVG (`22.dp` phone / `18.dp` tablet) vs Feather (`20.dp` phone / `16.dp` tablet),
 * matching `develop-ref/components/settings/settingsItems.ts` and `TabletSettingsList.tsx`.
 */
data class SettingsHubIconSpec(
    val vector: ImageVector,
    val isCustomSvg: Boolean = true,
) {
    val phoneSize: Dp get() = if (isCustomSvg) 22.dp else 20.dp
    val tabletSize: Dp get() = if (isCustomSvg) 18.dp else 16.dp
}

/** Canonical mapping from Settings item IDs (`crates/bayaan-core/src/settings_meta.rs`) to exact icons. */
object SettingsHubIcons {
    fun specForItem(itemId: String): SettingsHubIconSpec = when (itemId) {
        "mushaf-settings" -> SettingsHubIconSpec(bayaanImageVector(BayaanIcon.Quran), isCustomSvg = true)
        "translations" -> SettingsHubIconSpec(BayaanMushafIcons.DualPages, isCustomSvg = true)
        "default-reciter" -> SettingsHubIconSpec(SettingsVectors.PersonAudio, isCustomSvg = true)
        "reciter-choice" -> SettingsHubIconSpec(SettingsVectors.SelectionList, isCustomSvg = true)
        "language" -> SettingsHubIconSpec(SettingsVectors.Globe, isCustomSvg = false)
        "storage" -> SettingsHubIconSpec(SettingsVectors.Database, isCustomSvg = true)
        "reminders" -> SettingsHubIconSpec(SettingsVectors.Bell, isCustomSvg = false)
        "rate" -> SettingsHubIconSpec(SettingsVectors.ThreeStarsReview, isCustomSvg = true)
        "feature-request" -> SettingsHubIconSpec(SettingsVectors.Lightbulb, isCustomSvg = true)
        "feedback" -> SettingsHubIconSpec(SettingsVectors.ChatBubble, isCustomSvg = true)
        "open-source" -> SettingsHubIconSpec(SettingsVectors.GitHub, isCustomSvg = false)
        "whats-new" -> SettingsHubIconSpec(SettingsVectors.GiftBox, isCustomSvg = true)
        "about" -> SettingsHubIconSpec(SettingsVectors.InfoRounded, isCustomSvg = true)
        "credits" -> SettingsHubIconSpec(SettingsVectors.Medal, isCustomSvg = true)
        "terms" -> SettingsHubIconSpec(SettingsVectors.DocCheck, isCustomSvg = true)
        "privacy" -> SettingsHubIconSpec(SettingsVectors.ShieldLock, isCustomSvg = true)
        "migration" -> SettingsHubIconSpec(SettingsVectors.RefreshCw, isCustomSvg = false)
        else -> SettingsHubIconSpec(SettingsVectors.InfoRounded, isCustomSvg = true)
    }

    fun forItem(itemId: String): ImageVector = specForItem(itemId).vector
}
