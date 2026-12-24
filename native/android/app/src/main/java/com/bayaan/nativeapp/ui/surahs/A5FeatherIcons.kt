@file:Suppress("ktlint:standard:max-line-length", "MaxLineLength")

package com.bayaan.nativeapp.ui.surahs

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.unit.dp

/**
 * Exact 24x24 Feather / Ionicons / two-layer SVG icons scoped to A5 surfaces (`Surahs`, `Browse`,
 * `Reciters`, `Search`), matching `develop-ref` (`@expo/vector-icons` Feather & `Icons.tsx`) 1:1.
 *
 * Directional icons (`FeatherArrowLeft`, `FeatherList`, `FeatherChevronRight`) declare
 * `autoMirror = true` directly on their [ImageVector.Builder], guaranteeing clean RTL mirroring
 * without double-flipping.
 */
object A5FeatherIcons {

    private fun buildFeather(
        name: String,
        autoMirror: Boolean = false,
        block: ImageVector.Builder.() -> Unit,
    ): ImageVector = ImageVector.Builder(
        name = "A5.$name",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
        autoMirror = autoMirror,
    ).apply(block).build()

    private fun ImageVector.Builder.strokePath(
        d: String,
        strokeWidth: Float = 2f,
        cap: StrokeCap = StrokeCap.Round,
        join: StrokeJoin = StrokeJoin.Round,
    ): ImageVector.Builder = addPath(
        pathData = PathParser().parsePathString(d).toNodes(),
        stroke = SolidColor(Color.Black),
        strokeLineWidth = strokeWidth,
        strokeLineCap = cap,
        strokeLineJoin = join,
    )

    private fun ImageVector.Builder.fillPath(
        d: String,
        evenOdd: Boolean = false,
        stroke: Boolean = false,
        strokeWidth: Float = 0f,
    ): ImageVector.Builder = addPath(
        pathData = PathParser().parsePathString(d).toNodes(),
        pathFillType = if (evenOdd) PathFillType.EvenOdd else PathFillType.NonZero,
        fill = SolidColor(Color.Black),
        stroke = if (stroke) SolidColor(Color.Black) else null,
        strokeLineWidth = strokeWidth,
    )

    /** Feather `arrow-left` (`←` in LTR, auto-mirrored to `→` in RTL). */
    val ArrowLeft: ImageVector by lazy {
        buildFeather("ArrowLeft", autoMirror = true) {
            strokePath("M19 12 H5")
            strokePath("M12 19 L5 12 L12 5")
        }
    }

    /** Feather `search` (thin 2px stroke magnifying glass). */
    val Search: ImageVector by lazy {
        buildFeather("Search") {
            strokePath("M19 11 A8 8 0 1 1 3 11 A8 8 0 1 1 19 11 Z")
            strokePath("M21 21 L16.65 16.65")
        }
    }

    /** Feather `book-open` (used in Search recent verse rows). */
    val BookOpen: ImageVector by lazy {
        buildFeather("BookOpen") {
            strokePath("M2 3 H8 A4 4 0 0 1 12 7 V21 A3 3 0 0 0 9 18 H2 V3 Z")
            strokePath("M22 3 H16 A4 4 0 0 0 12 7 V21 A3 3 0 0 1 15 18 H22 V3 Z")
        }
    }

    /** Feather `sliders` (vertical 3-column sliders matching `BrowseReciters.tsx`). */
    val Sliders: ImageVector by lazy {
        buildFeather("Sliders") {
            strokePath("M4 21 V14")
            strokePath("M4 10 V3")
            strokePath("M12 21 V12")
            strokePath("M12 8 V3")
            strokePath("M20 21 V16")
            strokePath("M20 12 V3")
            strokePath("M1 14 H7")
            strokePath("M9 8 H15")
            strokePath("M17 16 H23")
        }
    }

    /** Feather `grid` (4-square outline matching `SurahsView` / `BrowseSurahs` / `ReciterProfile`). */
    val Grid: ImageVector by lazy {
        buildFeather("Grid") {
            strokePath("M3 3 H10 V10 H3 Z")
            strokePath("M14 3 H21 V10 H14 Z")
            strokePath("M14 14 H21 V21 H14 Z")
            strokePath("M3 14 H10 V21 H3 Z")
        }
    }

    /** Feather `list` (auto-mirrored in RTL). */
    val ListIcon: ImageVector by lazy {
        buildFeather("List", autoMirror = true) {
            strokePath("M8 6 H21")
            strokePath("M8 12 H21")
            strokePath("M8 18 H21")
            strokePath("M3 6 H3.01")
            strokePath("M3 12 H3.01")
            strokePath("M3 18 H3.01")
        }
    }

    /** Feather `arrow-up` (Asc sort pill). */
    val ArrowUp: ImageVector by lazy {
        buildFeather("ArrowUp") {
            strokePath("M12 19 V5")
            strokePath("M5 12 L12 5 L19 12")
        }
    }

    /** Feather `arrow-down` (Desc sort pill). */
    val ArrowDown: ImageVector by lazy {
        buildFeather("ArrowDown") {
            strokePath("M12 5 V19")
            strokePath("M19 12 L12 19 L5 12")
        }
    }

    /** Feather `calendar` (Revelation sort pill in `SurahsView` / `BrowseSurahs`). */
    val Calendar: ImageVector by lazy {
        buildFeather("Calendar") {
            strokePath("M5 4 H19 A2 2 0 0 1 21 6 V20 A2 2 0 0 1 19 22 H5 A2 2 0 0 1 3 20 V6 A2 2 0 0 1 5 4 Z")
            strokePath("M16 2 V6")
            strokePath("M8 2 V6")
            strokePath("M3 10 H21")
        }
    }

    /** Feather `share` (box + upward arrow matching `NavigationButtons` in `ReciterProfile`). */
    val Share: ImageVector by lazy {
        buildFeather("Share") {
            strokePath("M4 12 V20 A2 2 0 0 0 6 22 H18 A2 2 0 0 0 20 20 V12")
            strokePath("M16 6 L12 2 L8 6")
            strokePath("M12 2 V15")
        }
    }

    /** Feather `music` (Uploads tab item & card icon). */
    val Music: ImageVector by lazy {
        buildFeather("Music") {
            strokePath("M9 18 V5 L21 3 V16")
            strokePath("M9 18 A3 3 0 1 1 3 18 A3 3 0 1 1 9 18 Z")
            strokePath("M21 16 A3 3 0 1 1 15 16 A3 3 0 1 1 21 16 Z")
        }
    }

    /** Feather `mic` (Uploads empty state icon). */
    val Mic: ImageVector by lazy {
        buildFeather("Mic") {
            strokePath("M12 1 A3 3 0 0 0 9 4 V12 A3 3 0 0 0 15 12 V4 A3 3 0 0 0 12 1 Z")
            strokePath("M19 10 V12 A7 7 0 0 1 5 12 V10")
            strokePath("M12 19 V23")
            strokePath("M8 23 H16")
        }
    }

    /** Feather `x` (clear / close button). */
    val Close: ImageVector by lazy {
        buildFeather("Close") {
            strokePath("M18 6 L6 18")
            strokePath("M6 6 L18 18")
        }
    }

    /** Feather `more-horizontal` (three subtle dots). */
    val MoreHorizontal: ImageVector by lazy {
        buildFeather("MoreHorizontal") {
            fillPath("M13.5 12 A1.5 1.5 0 1 1 10.5 12 A1.5 1.5 0 1 1 13.5 12 Z")
            fillPath("M20.5 12 A1.5 1.5 0 1 1 17.5 12 A1.5 1.5 0 1 1 20.5 12 Z")
            fillPath("M6.5 12 A1.5 1.5 0 1 1 3.5 12 A1.5 1.5 0 1 1 6.5 12 Z")
        }
    }

    /** Feather `chevron-right` (auto-mirrored to chevron-left in RTL). */
    val ChevronRight: ImageVector by lazy {
        buildFeather("ChevronRight", autoMirror = true) {
            strokePath("M9 18 L15 12 L9 6")
        }
    }

    /** Feather `play` (outlined triangle, 2px stroke; non-mirrored transport icon matching `TabletSearchResults.tsx:483-488`). */
    val PlayOutline: ImageVector by lazy {
        buildFeather("PlayOutline") {
            strokePath("M5 3 L19 12 L5 21 Z")
        }
    }

    /** Ionicons `arrow-down-circle` downloaded indicator (solid circle with even-odd downward arrow cutout). */
    val ArrowDownCircle: ImageVector by lazy {
        buildFeather("ArrowDownCircle") {
            fillPath(
                d = "M12 2 A10 10 0 1 0 22 12 A10 10 0 0 0 12 2 Z " +
                    "M12 16.5 L7.8 12.3 L9.2 10.9 L11 12.7 V7.5 H13 V12.7 L14.8 10.9 L16.2 12.3 Z",
                evenOdd = true,
            )
        }
    }

    /** `components/Icons.tsx` `LearnAboutIcon` (light bulb) for the "Learn About Surah" option. */
    val LearnAbout: ImageVector by lazy {
        buildFeather("LearnAbout") {
            strokePath(
                d = "M12 2 C8 2 5 5 5 9 C5 12 7 14 8 15.5 V18 C8 18.55 8.45 19 9 19 H15 C15.55 19 16 18.55 16 18 V15.5 C17 14 19 12 19 9 C19 5 16 2 12 2 Z",
                strokeWidth = 1.3f,
            )
            strokePath("M9 21 L15 21", strokeWidth = 1.2f)
            strokePath("M10 23 L14 23", strokeWidth = 1.2f)
            strokePath("M10 12 C10 12 11 10 12 10 C13 10 14 12 14 12", strokeWidth = 1f)
        }
    }

    /** Exact `develop-ref/components/Icons.tsx:147-161` outline `ProfileIcon` for reciter photo fallbacks. */
    val ProfileOutline: ImageVector by lazy {
        buildFeather("ProfileOutline") {
            strokePath(
                d = "M4 18 C4 15.7908 5.79086 14 8 14 H16 C18.2091 14 20 15.7908 20 18 V18 C20 19.1045 19.1046 20 18 20 H6 C4.89543 20 4 19.1045 4 18 V18 Z",
                strokeWidth = 2.5f,
                cap = StrokeCap.Butt,
                join = StrokeJoin.Round,
            )
            strokePath(
                d = "M15 7 A3 3 0 1 1 9 7 A3 3 0 1 1 15 7 Z",
                strokeWidth = 2.5f,
                cap = StrokeCap.Butt,
                join = StrokeJoin.Round,
            )
        }
    }

    /** Layer 1 (main Kaaba body) of `develop-ref/components/Icons.tsx:91-134` `MakkahIcon`. */
    internal val MakkahPrimary: ImageVector by lazy {
        buildFeather("MakkahPrimary") {
            fillPath(
                d = "M18.75 9.5 C18.76 9.46 18.75 9.41 18.75 9.35 Q18.75 8.16 18.75 7.98 C18.76 7.87 18.7 7.83 18.61 7.79 Q18.55 7.76 18.44 7.72 Q18.31 7.67 17.44 7.34 Q17.06 7.22 16.44 7 Q13.73 6 12.23 5.46 C11.98 5.37 11.82 5.44 11.52 5.55 Q10.53 5.9 7.95 6.85 Q6.83 7.26 5.72 7.67 C5.58 7.72 5.44 7.77 5.32 7.83 Q5.24 7.87 5.24 7.98 Q5.25 8.63 5.25 9.46 A0.05 0.05 0 0 0 5.28 9.51 Q6.8 10.12 8.16 10.65 Q8.75 10.89 11.43 11.96 C11.7 12.07 11.92 12.22 12.21 12.1 Q12.39 12.03 12.55 11.97 Q13.64 11.52 14.65 11.11 Q16.66 10.32 18.72 9.53 A0.05 0.05 0 0 0 18.75 9.5 Z",
                stroke = true,
                strokeWidth = 0.05f,
            )
            fillPath(
                d = "M18.74 11.52 Q18.72 11.52 18.7 11.53 Q18.6 11.57 18.3 11.7 Q18.16 11.78 18.03 11.73 C17.84 11.66 17.79 11.45 17.9 11.29 C17.95 11.22 18.03 11.19 18.13 11.15 Q18.25 11.11 18.74 10.89 A0.04 0.04 0 0 0 18.77 10.85 L18.77 10.24 A0.01 0.01 0 0 0 18.75 10.23 C17.47 10.78 16.19 11.28 14.87 11.82 Q13.92 12.22 12.39 12.82 Q12.16 12.91 12.1 12.92 Q11.93 12.95 11.8 12.9 Q11.64 12.85 10.94 12.57 C8.4 11.54 6.98 10.97 5.26 10.24 A0.01 0.01 0 0 0 5.25 10.25 L5.25 10.85 A0.06 0.06 0 0 0 5.28 10.9 Q5.61 11.04 5.93 11.18 Q6.06 11.24 6.11 11.36 C6.19 11.55 6.06 11.74 5.86 11.74 Q5.77 11.75 5.59 11.66 Q5.36 11.55 5.27 11.51 A0.01 0.01 0 0 0 5.25 11.52 Q5.25 11.58 5.25 11.62 Q5.25 14.95 5.25 16.3 C5.25 16.38 5.25 16.49 5.32 16.54 Q5.41 16.62 5.53 16.67 Q6.9 17.33 7.95 17.86 A0.01 0.01 0 0 0 7.96 17.85 L7.96 14.66 A0.03 0.03 0 0 1 7.99 14.63 Q8.04 14.64 8.06 14.65 Q8.78 14.97 9.58 15.34 C9.65 15.38 9.64 15.41 9.64 15.49 Q9.63 16.59 9.63 18.54 A0.05 0.05 0 0 0 9.66 18.59 Q9.81 18.65 10.01 18.74 Q10.85 19.13 11.71 19.55 Q11.87 19.63 12.05 19.61 Q12.15 19.6 12.38 19.49 Q12.69 19.34 13.46 18.98 Q16.01 17.78 18.39 16.72 C18.48 16.68 18.72 16.57 18.74 16.48 Q18.77 16.36 18.76 16.25 Q18.76 16.12 18.75 15.8 Q18.75 13.71 18.77 11.53 A0.01 0.01 0 0 0 18.74 11.52 Z",
                stroke = true,
                strokeWidth = 0.05f,
            )
        }
    }

    /** Layer 2 (roof highlight & kiswah bands) of `develop-ref/components/Icons.tsx:91-134` `MakkahIcon`. */
    internal val MakkahSecondary: ImageVector by lazy {
        buildFeather("MakkahSecondary") {
            fillPath(
                d = "M6.42 8.07 Q6.44 8.12 6.5 8.14 Q8.27 8.78 11.73 10.08 Q11.94 10.17 12.14 10.1 Q12.33 10.04 13.37 9.65 C13.97 9.43 14.89 9.09 15.4 8.9 Q16.5 8.49 17.46 8.14 Q17.51 8.12 17.75 8.08 A0.05 0.05 0 0 0 17.74 8.01 Q17.7 7.97 17.62 7.94 Q16.45 7.58 15.59 7.27 C14.35 6.84 13.5 6.53 12.44 6.15 C12.23 6.08 12.1 6.01 11.91 6.03 Q11.85 6.03 11.69 6.09 Q10.95 6.36 9.67 6.82 C8.74 7.16 7.57 7.59 6.53 7.94 C6.49 7.96 6.39 8 6.42 8.07 Z",
            )
            fillPath(
                d = "M10.0541 13.156 A0.28 0.28 0 0 0 9.8987 12.8246 L7.0528 11.5896 A0.28 0.28 0 0 0 6.7214 11.745 L6.7186 11.7532 A0.28 0.28 0 0 0 6.874 12.0846 L9.6199 13.3196 A0.28 0.28 0 0 0 9.9513 13.1642 L10.0541 13.156 Z",
            )
            fillPath(
                d = "M17.3146 11.7486 A0.28 0.28 0 0 0 16.9851 11.6013 L14.0943 12.7924 A0.28 0.28 0 0 0 13.947 13.1219 L13.9547 13.1301 A0.28 0.28 0 0 0 14.2842 13.2774 L17.175 12.0863 A0.28 0.28 0 0 0 17.3223 11.7568 L17.3146 11.7486 Z",
            )
            fillPath(
                d = "M13.41 13.47 C13.41 13.35 13.34 13.23 13.23 13.21 Q13.09 13.18 13 13.22 Q12.62 13.39 12.29 13.5 C12.14 13.55 12.02 13.59 11.88 13.56 Q11.76 13.54 11.63 13.49 Q11.39 13.4 11.08 13.24 Q10.99 13.2 10.91 13.19 C10.61 13.17 10.49 13.59 10.75 13.74 Q10.81 13.77 10.84 13.79 Q11.28 13.99 11.85 14.24 Q11.96 14.29 12.06 14.25 Q12.67 14.01 13.22 13.77 Q13.41 13.69 13.41 13.47 Z",
            )
        }
    }
}

/**
 * Two-tone Kaaba icon matching `develop-ref/components/Icons.tsx:91-134` (`MakkahIcon`),
 * painting roof/kiswah inset details with [secondaryColor] instead of opaque black/dim alpha.
 */
@Composable
fun MakkahPlaceIcon(
    color: Color,
    secondaryColor: Color,
    modifier: Modifier = Modifier,
    contentDescription: String? = null,
) {
    Box(modifier = modifier) {
        Icon(
            imageVector = A5FeatherIcons.MakkahPrimary,
            contentDescription = contentDescription,
            tint = color,
            modifier = Modifier.fillMaxSize(),
        )
        Icon(
            imageVector = A5FeatherIcons.MakkahSecondary,
            contentDescription = null,
            tint = secondaryColor,
            modifier = Modifier.fillMaxSize(),
        )
    }
}
