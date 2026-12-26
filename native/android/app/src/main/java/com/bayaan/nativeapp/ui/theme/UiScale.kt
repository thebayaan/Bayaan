package com.bayaan.nativeapp.ui.theme

import android.content.Context
import android.content.res.Configuration
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * `moderateScale` of `utils/scale.ts`: the React Native app draws nearly every size larger on a wide phone
 * and smaller on a narrow one. The factor is the same for every size, so [MainActivity] gets it as a denser
 * screen, and its dialogs, sheets and menus with it. Sizes in code stay the numbers RN writes.
 *
 * The window keeps its real size in `LocalConfiguration`, which is what breakpoints compare. A width measured
 * inside the app is in scaled dp: [inWindowDp] makes it real, [windowDp] goes the other way.
 */
object UiScale {
    private const val GUIDELINE_WIDTH_DP = 350f
    private const val PHONE_CAP_DP = 430f
    internal const val TABLET_MIN_SHORT_SIDE_DP = 600f
    internal const val TALL_PHONE_DP = 932f

    /** Read once per start and display size, so that sizes do not change when the phone turns. */
    @Volatile
    private var ofThisStart: Pair<Int, Float>? = null

    fun factorFor(shortSideDp: Float): Float {
        if (shortSideDp <= 0f) return 1f
        val side = if (shortSideDp >= TABLET_MIN_SHORT_SIDE_DP) PHONE_CAP_DP else shortSideDp
        return 1f + (side / GUIDELINE_WIDTH_DP - 1f) * 0.5f
    }

    internal fun factorFor(configuration: Configuration): Float {
        ofThisStart?.let { (density, factor) -> if (density == configuration.densityDpi) return factor }
        val factor = factorFor(configuration.shortSideDp.toFloat())
        ofThisStart = configuration.densityDpi to factor
        return factor
    }

    /** A context whose dp and sp are larger by the factor, on top of Android's own font and display size. */
    fun wrap(base: Context): Context {
        val real = base.resources.configuration
        if (real.densityDpi == Configuration.DENSITY_DPI_UNDEFINED) return base
        val scaled = Configuration().apply { densityDpi = (real.densityDpi * factorFor(real)).roundToInt() }
        // Only the density is set: everything else, the font size and the window included, stays the system's.
        scaled.fontScale = 0f
        return base.createConfigurationContext(scaled)
    }

    internal fun forgetStart() {
        ofThisStart = null
    }
}

/**
 * The shorter side of the window, the same upright and sideways. Before Android 15 [Configuration.screenHeightDp]
 * leaves out the system bars: a tablet 600 dp wide is lower than that when it is turned, and counted as a phone.
 */
val Configuration.shortSideDp: Int
    get() = max(min(screenWidthDp, screenHeightDp), smallestScreenWidthDp)

/** The system's own density, or null where nothing is scaled, as in tests of single screens. */
val LocalRealDensity = staticCompositionLocalOf<Float?> { null }

/** How much larger than the system's a dp is here. Taken from the density itself, which every dialog brings along. */
val currentUiScale: Float
    @Composable @ReadOnlyComposable
    get() = LocalRealDensity.current?.let { LocalDensity.current.density / it } ?: 1f

/** At the root of the activity whose context [UiScale.wrap] made. */
@Composable
fun ProvideRealDensity(content: @Composable () -> Unit) {
    val real = LocalContext.current.applicationContext.resources.displayMetrics.density
    CompositionLocalProvider(LocalRealDensity provides real, content = content)
}

/** This measured size in the dp of the window, for a comparison with a breakpoint. */
val Dp.inWindowDp: Dp
    @Composable @ReadOnlyComposable
    get() = this * currentUiScale

/** A share of the window, such as `screenHeightDp * 0.8f`, as a size to lay out with. */
@Composable
@ReadOnlyComposable
fun windowDp(dp: Float): Dp = (dp / currentUiScale).dp

/** RN's `verticalScale`: gaps that grow with the window's long side, as a size to lay out with. */
@Composable
@ReadOnlyComposable
fun verticalDp(size: Float): Dp {
    val configuration = LocalConfiguration.current
    val short = configuration.shortSideDp
    val long = max(configuration.screenWidthDp, configuration.screenHeightDp)
    return windowDp(size * (if (short >= UiScale.TABLET_MIN_SHORT_SIDE_DP) UiScale.TALL_PHONE_DP else long.toFloat()) / 680f)
}

/** For what RN draws without `moderateScale`, and for what is fitted to the screen, like a page of the mushaf. */
@Composable
fun RealDensity(enabled: Boolean = true, content: @Composable () -> Unit) {
    val scale = currentUiScale
    val scaled = LocalDensity.current
    val here = remember(scaled, scale, enabled) { if (scale == 1f || !enabled) scaled else UnscaledDensity(scaled, scale) }
    CompositionLocalProvider(LocalDensity provides here, content = content)
}

/** Inside [RealDensity]: how much larger the interface around it is drawn. */
val scaleAroundRealDensity: Float
    @Composable @ReadOnlyComposable
    get() = (LocalDensity.current as? UnscaledDensity)?.scale ?: 1f

/** Undoes [RealDensity] for a part inside it that RN scales; [padding] is measured outside. */
@Composable
fun InterfaceDensity(padding: PaddingValues, content: @Composable (PaddingValues) -> Unit) {
    val outer = LocalDensity.current
    val context = LocalContext.current
    val isUnscaled = LocalRealDensity.current != null && outer is UnscaledDensity
    if (!isUnscaled) {
        content(padding)
        return
    }
    val scaled = remember(context, outer) { Density(context) }
    val direction = LocalLayoutDirection.current
    val ratio = outer.density / scaled.density
    val converted = PaddingValues(
        start = padding.calculateStartPadding(direction) * ratio,
        top = padding.calculateTopPadding() * ratio,
        end = padding.calculateEndPadding(direction) * ratio,
        bottom = padding.calculateBottomPadding() * ratio,
    )
    CompositionLocalProvider(LocalDensity provides scaled) { content(converted) }
}

/** The text conversion stays [scaled]'s own: from Android 14 on it is not linear. */
private class UnscaledDensity(private val scaled: Density, val scale: Float) : Density {
    override val density: Float = scaled.density / scale
    override val fontScale: Float = scaled.fontScale
    override fun Dp.toSp(): TextUnit = with(scaled) { this@toSp.toSp() }
    override fun TextUnit.toDp(): Dp = with(scaled) { this@toDp.toDp() }
}
