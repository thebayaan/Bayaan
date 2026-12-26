package com.bayaan.nativeapp.ui.settings

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.LibraryBooks
import androidx.compose.material.icons.automirrored.outlined.MenuBook
import androidx.compose.material.icons.automirrored.outlined.PlaylistPlay
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Bedtime
import androidx.compose.material.icons.outlined.BookmarkBorder
import androidx.compose.material.icons.outlined.CloudDownload
import androidx.compose.material.icons.outlined.DirectionsCar
import androidx.compose.material.icons.outlined.GraphicEq
import androidx.compose.material.icons.outlined.Headphones
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.Mic
import androidx.compose.material.icons.outlined.Palette
import androidx.compose.material.icons.outlined.Repeat
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material.icons.outlined.Spa
import androidx.compose.material.icons.outlined.Speed
import androidx.compose.material.icons.outlined.Tablet
import androidx.compose.material.icons.outlined.Translate
import androidx.compose.material.icons.outlined.UploadFile
import androidx.compose.material.icons.outlined.Widgets
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.max
import androidx.compose.ui.unit.min
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiWhatsNewLaunchDecision
import com.bayaan.core.ffi.FfiWhatsNewPageSpec
import com.bayaan.nativeapp.BuildConfig
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.LocateOutlineVector
import com.bayaan.nativeapp.ui.components.icons.TasbihOutlineVector
import com.bayaan.nativeapp.ui.components.icons.bayaanImageVector
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Evaluates whether the 21-page What's New / Onboarding modal should present after an 800ms
 * post-launch delay, strictly delegating eligibility & version tracking to Rust
 * `BayaanEngine.settingsEvaluateWhatsNewForCurrentUser` & `whatsNewMarkSeen`.
 */
object WhatsNewController {
    const val POST_LAUNCH_DELAY_MS: Long = 800L

    /** Runs Rust's canonical launch decision and handles `SilentMarkSeen` automatically. */
    fun evaluateLaunch(
        engine: BayaanEngine,
        currentVersion: String = BuildConfig.VERSION_NAME,
    ): FfiWhatsNewLaunchDecision {
        val decision = engine.settingsEvaluateWhatsNewForCurrentUser(currentVersion)
        if (decision is FfiWhatsNewLaunchDecision.SilentMarkSeen) {
            runCatching { engine.whatsNewMarkSeen(currentVersion) }
        }
        return decision
    }

    /** Returns all 21 onboarding/whats-new pages from Rust (`settingsWhatsNewAllPages`). */
    fun allPages(engine: BayaanEngine): List<FfiWhatsNewPageSpec> =
        engine.settingsWhatsNewAllPages()

    /** Persists [currentVersion] as seen in Rust `UserDb`. */
    fun markSeen(
        engine: BayaanEngine?,
        currentVersion: String = BuildConfig.VERSION_NAME,
    ) {
        runCatching { engine?.whatsNewMarkSeen(currentVersion) }
    }
}

/**
 * Drop-in host composable that schedules the 800ms post-launch Rust evaluation and renders
 * [WhatsNewModal] whenever Rust returns `FfiWhatsNewLaunchDecision.ShowModal(pages)`.
 */
@Composable
fun WhatsNewLaunchHost(
    engine: BayaanEngine?,
    currentVersion: String = BuildConfig.VERSION_NAME,
    delayMs: Long = WhatsNewController.POST_LAUNCH_DELAY_MS,
) {
    val scope = rememberCoroutineScope()
    var modalPages by remember { mutableStateOf<List<FfiWhatsNewPageSpec>?>(null) }
    var resolvedAppName by remember { mutableStateOf("Bayaan") }

    LaunchedEffect(engine, currentVersion) {
        val eng = engine ?: return@LaunchedEffect
        delay(delayMs)
        val (decision, appName) = withContext(Dispatchers.IO) {
            val dec = runCatching { WhatsNewController.evaluateLaunch(eng, currentVersion) }.getOrNull()
            val name = runCatching { eng.settingsAboutMetadata().appName }
                .getOrNull()
                ?.takeIf { it.isNotBlank() }
                ?: "Bayaan"
            dec to name
        }
        resolvedAppName = appName
        if (decision is FfiWhatsNewLaunchDecision.ShowModal && decision.pages.isNotEmpty()) {
            modalPages = decision.pages
        }
    }

    val pages = modalPages
    if (pages != null) {
        WhatsNewModal(
            pages = pages,
            appName = resolvedAppName,
            onDismiss = {
                modalPages = null
                scope.launch(Dispatchers.IO) {
                    WhatsNewController.markSeen(engine, currentVersion)
                }
            },
        )
    }
}

/**
 * What's New / Onboarding modal matching `develop-ref/components/modals/WhatsNewOnboarding/`
 * (`index.tsx`, `OnboardingPage.tsx`, `DotIndicator.tsx`):
 * - A rounded card over a dimmed background, as wide and tall as [whatsNewCardSize] allows
 * - `Skip` button top-trailing (`settings:onboarding.skip`)
 * - RTL-native `HorizontalPager` over Rust-hydrated [FfiWhatsNewPageSpec] pages (up to 21 pages)
 * - `100.dp` gradient icon circles using Rust `gradientStartHex` / `gradientEndHex`
 * - Shrink-to-fit animated dot indicator (`WhatsNewDotIndicator`)
 * - Full-width button without a fill (`common:actions.next` -> `settings:onboarding.getStarted`)
 */
@Composable
fun WhatsNewModal(
    pages: List<FfiWhatsNewPageSpec>,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    appName: String = "Bayaan",
) {
    if (pages.isEmpty()) return

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false,
        ),
    ) {
        WhatsNewDialogWindow()
        WhatsNewModalContent(
            pages = pages,
            appName = appName,
            onDismiss = onDismiss,
            modifier = modifier,
        )
    }
}

/**
 * The content draws the only dimming, and it is dark in every theme, so the bar icons are light.
 * Set once: `DialogSystemBars` sets them after every composition, which never ends in a full-window
 * dialog.
 */
@Composable
private fun WhatsNewDialogWindow() {
    val view = LocalView.current
    DisposableEffect(view) {
        (view.parent as? DialogWindowProvider)?.window?.let { window ->
            window.setDimAmount(0f)
            WindowCompat.getInsetsController(window, window.decorView).run {
                isAppearanceLightStatusBars = false
                isAppearanceLightNavigationBars = false
            }
        }
        onDispose {}
    }
}

/** `modalWidth` and `modalMaxHeight` of `WhatsNewOnboarding/index.tsx`. */
internal fun whatsNewCardSize(windowWidth: Dp, windowHeight: Dp): DpSize =
    DpSize(min(windowWidth - 48.dp, 420.dp), windowHeight * 0.72f)

/** Testable body of [WhatsNewModal]: the dimmed background and the card on it. */
@Composable
fun WhatsNewModalContent(
    pages: List<FfiWhatsNewPageSpec>,
    appName: String,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    if (pages.isEmpty()) return
    // The card zooms in (`ZoomIn.springify()`); Compose applies the system's animation scale.
    val zoom = remember { Animatable(0f) }
    LaunchedEffect(Unit) {
        zoom.animateTo(1f, spring(dampingRatio = 0.75f, stiffness = Spring.StiffnessMediumLow))
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .testTag("whats_new_modal")
            .background(Color.Black.copy(alpha = 0.6f)),
        contentAlignment = Alignment.Center,
    ) {
        val size = whatsNewCardSize(maxWidth, maxHeight)
        Surface(
            modifier = Modifier
                .width(size.width)
                .heightIn(max = size.height)
                .graphicsLayer {
                    scaleX = zoom.value
                    scaleY = zoom.value
                }
                .testTag("whats_new_card"),
            shape = RoundedCornerShape(24.dp),
            color = Bayaan.colors.backgroundSecondary,
            shadowElevation = 24.dp,
        ) {
            WhatsNewCard(pages = pages, appName = appName, onDismiss = onDismiss)
        }
    }
}

@Composable
private fun WhatsNewCard(
    pages: List<FfiWhatsNewPageSpec>,
    appName: String,
    onDismiss: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val scope = rememberCoroutineScope()
    val pagerState = rememberPagerState(initialPage = 0, pageCount = { pages.size })
    val isLastPage = pagerState.currentPage >= pages.lastIndex
    val appNameParams = remember(appName) { mapOf("appName" to appName) }
    // The pager is as tall as its tallest page; a full card shrinks it, and then a page scrolls.
    val pageHeights = remember(pages) { mutableStateMapOf<Int, Int>() }
    val pagesHeight = max(
        280.dp,
        with(LocalDensity.current) { (pageHeights.values.maxOrNull() ?: 0).toDp() },
    )

    Box {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 32.dp, end = 32.dp, top = 20.dp, bottom = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            HorizontalPager(
                state = pagerState,
                // Every page is measured at once, so the tallest one is known.
                beyondViewportPageCount = pages.size,
                verticalAlignment = Alignment.Top,
                modifier = Modifier
                    .padding(top = 24.dp)
                    .weight(1f, fill = false)
                    .height(pagesHeight)
                    .fillMaxWidth(),
            ) { pageIndex ->
                val spec = pages[pageIndex]
                val title = if (spec.interpolatesAppName) {
                    strings.format(spec.titleI18nKey, appNameParams)
                } else {
                    strings.get(spec.titleI18nKey)
                }
                val subtitle = spec.subtitleI18nKey?.takeIf { it.isNotBlank() }?.let { key ->
                    if (spec.interpolatesAppName) strings.format(key, appNameParams) else strings.get(key)
                }
                val description = if (spec.interpolatesAppName) {
                    strings.format(spec.descriptionI18nKey, appNameParams)
                } else {
                    strings.get(spec.descriptionI18nKey)
                }
                val startColor = parseHexColor(spec.gradientStartHex, colors.readablePrimary)
                val endColor = parseHexColor(spec.gradientEndHex, colors.accent)

                // Each page scrolls on its own: a short window or large text must not cut it off.
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState()),
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .onSizeChanged { pageHeights[pageIndex] = it.height }
                            .padding(horizontal = 24.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        if (spec.id == "welcome" || spec.icon == "app-icon") {
                            BayaanAppIcon(
                                size = 80.dp,
                                cornerRadius = 20.dp,
                                contentDescription = null,
                                modifier = Modifier.testTag("whats_new_app_icon"),
                            )
                        } else {
                            Box(
                                modifier = Modifier
                                    .size(100.dp)
                                    .clip(CircleShape)
                                    .background(
                                        Brush.linearGradient(listOf(startColor, endColor)),
                                    ),
                                contentAlignment = Alignment.Center,
                            ) {
                                Icon(
                                    imageVector = resolveWhatsNewIcon(spec.icon, spec.customIconName),
                                    contentDescription = null,
                                    tint = Color.White,
                                    modifier = Modifier.size(whatsNewIconSize(spec.customIconName)),
                                )
                            }
                        }
                        Spacer(Modifier.height(20.dp))
                        Text(
                            text = title,
                            style = Bayaan.type.style(24f, FontWeight.Bold, lineHeight = 31f),
                            color = colors.text,
                            textAlign = TextAlign.Center,
                            modifier = Modifier.testTag("whats_new_page_title_$pageIndex"),
                        )
                        if (!subtitle.isNullOrBlank()) {
                            Spacer(Modifier.height(8.dp))
                            Text(
                                text = subtitle,
                                style = Bayaan.type.style(15f, FontWeight.SemiBold),
                                color = colors.textSecondary,
                                textAlign = TextAlign.Center,
                            )
                        }
                        Spacer(Modifier.height(8.dp))
                        Text(
                            text = description,
                            style = Bayaan.type.style(15f, FontWeight.Normal, lineHeight = 22f),
                            color = colors.text(0.68f),
                            textAlign = TextAlign.Center,
                            modifier = Modifier.testTag("whats_new_page_description_$pageIndex"),
                        )
                    }
                }
            }

            // Shrink-to-fit animated dot indicator
            WhatsNewDotIndicator(
                pageCount = pages.size,
                currentPage = pagerState.currentPage,
                modifier = Modifier
                    .padding(vertical = 16.dp)
                    .testTag("whats_new_dot_indicator"),
            )

            // Next / Get Started: words only (`styles.button`)
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(999.dp))
                    .clickable(role = Role.Button) {
                        if (isLastPage) {
                            onDismiss()
                        } else {
                            scope.launch {
                                pagerState.animateScrollToPage(pagerState.currentPage + 1)
                            }
                        }
                    }
                    .padding(vertical = 13.dp)
                    .testTag("whats_new_cta_button"),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = if (isLastPage) {
                        strings.get("settings:onboarding.getStarted")
                    } else {
                        strings.get("common:actions.next")
                    },
                    style = Bayaan.type.style(16f, FontWeight.SemiBold),
                    color = colors.textSecondary,
                )
            }
        }

        TextButton(
            onClick = onDismiss,
            modifier = Modifier
                .align(Alignment.TopEnd)
                .padding(top = 8.dp, end = 12.dp)
                .testTag("whats_new_skip_button"),
        ) {
            Text(
                text = strings.get("settings:onboarding.skip"),
                style = Bayaan.type.style(14f, FontWeight.SemiBold),
                color = colors.textSecondary,
            )
        }
    }
}

private val DOT_SIZE = 8.dp
private val DOT_ACTIVE_WIDTH = 20.dp
private val DOT_GAP = 6.dp

/** How much the dots shrink so that [pageCount] of them fit in [width]; 1 when they already do. */
internal fun whatsNewDotFit(pageCount: Int, width: Dp): Float {
    val natural = (DOT_SIZE + DOT_GAP) * (pageCount - 1) + DOT_ACTIVE_WIDTH
    return if (natural > width) width / natural else 1f
}

/**
 * Animated shrink-to-fit dot indicator (`develop-ref/components/modals/WhatsNewOnboarding/DotIndicator.tsx`)
 * scaling gracefully across up to 21 pages without horizontal overflow.
 */
@Composable
fun WhatsNewDotIndicator(
    pageCount: Int,
    currentPage: Int,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors

    BoxWithConstraints(modifier = modifier.fillMaxWidth()) {
        val fit = whatsNewDotFit(pageCount, maxWidth)
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(DOT_GAP * fit, Alignment.CenterHorizontally),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            repeat(pageCount) { index ->
                val selected = index == currentPage
                val width by animateDpAsState(
                    targetValue = (if (selected) DOT_ACTIVE_WIDTH else DOT_SIZE) * fit,
                    label = "dot_width_$index",
                )
                val color by animateColorAsState(
                    targetValue = if (selected) colors.text else colors.text(0.3f),
                    label = "dot_color_$index",
                )
                Box(
                    modifier = Modifier
                        .width(width)
                        .height(DOT_SIZE * fit)
                        .clip(CircleShape)
                        .background(color),
                )
            }
        }
    }
}

/** Maps Rust `FfiWhatsNewPageSpec.icon` / `FfiChangelogHighlight.icon` tokens onto vector icons. */
internal fun resolveWhatsNewIcon(
    icon: String,
    customIconName: String?,
): ImageVector {
    val key = (customIconName?.takeIf { it.isNotBlank() } ?: icon).lowercase()
    return when (key) {
        // The app's own icons (`OnboardingPage.tsx` CUSTOM_ICONS) and their Ionicons stand-ins.
        "quranicon" -> bayaanImageVector(BayaanIcon.Quran)
        "repeaticon" -> bayaanImageVector(BayaanIcon.Repeat)
        "downloadicon" -> bayaanImageVector(BayaanIcon.Download)
        "playlisticon" -> bayaanImageVector(BayaanIcon.Playlist)
        "ambienticon" -> bayaanImageVector(BayaanIcon.Ambient)
        "mushafiicon", "book-outline" -> Icons.AutoMirrored.Outlined.MenuBook
        "repeat-outline" -> Icons.Outlined.Repeat
        "download-outline" -> Icons.Outlined.CloudDownload
        "list-outline" -> Icons.AutoMirrored.Outlined.PlaylistPlay
        "leaf-outline" -> Icons.Outlined.Spa
        "breakdownicon", "text-outline" -> BayaanMushafIcons.Breakdown
        "stackedvolumesicon", "layers-outline" -> BayaanMushafIcons.StackedVolumes
        "groupedlinesicon" -> BayaanMushafIcons.GroupedLines
        "dualpagesicon" -> BayaanMushafIcons.DualPages
        "tasbihicon", "flower-outline" -> TasbihOutlineVector
        "locate-outline" -> LocateOutlineVector
        // Ionicons.
        "cloud-upload-outline" -> Icons.Outlined.UploadFile
        "bookmark-outline" -> Icons.Outlined.BookmarkBorder
        "headset-outline" -> Icons.Outlined.Headphones
        "logo-github" -> SettingsVectors.GitHub
        "refresh-outline" -> SettingsVectors.RefreshCw
        "car-outline" -> Icons.Outlined.DirectionsCar
        "grid-outline" -> Icons.Outlined.Widgets
        "language-outline", "globe-outline" -> Icons.Outlined.Language
        "color-palette-outline" -> Icons.Outlined.Palette
        "search-outline" -> Icons.Outlined.Search
        "share-outline" -> Icons.Outlined.Share
        "tablet-landscape-outline" -> Icons.Outlined.Tablet
        else -> guessWhatsNewIcon(key)
    }
}

/** The sizes of `CUSTOM_ICONS`; an Ionicon is smaller. */
private fun whatsNewIconSize(customIconName: String?): Dp = when (customIconName?.lowercase()) {
    null, "" -> 44.dp
    "quranicon", "repeaticon" -> 64.dp
    "mushafiicon" -> 52.dp
    else -> 56.dp
}

/** A best guess for a token that a later release adds. */
private fun guessWhatsNewIcon(key: String): ImageVector = when {
    "mushaf" in key || "book" in key || "quran" in key -> Icons.AutoMirrored.Outlined.MenuBook
    "mic" in key || "recit" in key -> Icons.Outlined.Mic
    "headphone" in key || "audio" in key || "musical" in key || "volume" in key -> Icons.Outlined.Headphones
    "download" in key || "cloud" in key || "offline" in key -> Icons.Outlined.CloudDownload
    "repeat" in key || "sync" in key || "loop" in key -> Icons.Outlined.Repeat
    "playlist" in key || "list" in key -> Icons.AutoMirrored.Outlined.PlaylistPlay
    "bookmark" in key || "note" in key -> Icons.Outlined.BookmarkBorder
    "search" in key -> Icons.Outlined.Search
    "share" in key -> Icons.Outlined.Share
    "palette" in key || "color" in key || "theme" in key -> Icons.Outlined.Palette
    "globe" in key || "language" in key -> Icons.Outlined.Language
    "translate" in key || "tafseer" in key || "study" in key -> Icons.Outlined.Translate
    "car" in key || "auto" in key -> Icons.Outlined.DirectionsCar
    "tablet" in key || "ipad" in key -> Icons.Outlined.Tablet
    "widget" in key || "grid" in key -> Icons.Outlined.Widgets
    "upload" in key -> Icons.Outlined.UploadFile
    "moon" in key || "sleep" in key || "timer" in key -> Icons.Outlined.Bedtime
    "leaf" in key || "ambient" in key || "rain" in key -> Icons.Outlined.Spa
    "speed" in key -> Icons.Outlined.Speed
    "wave" in key || "pulse" in key -> Icons.Outlined.GraphicEq
    "library" in key -> Icons.AutoMirrored.Outlined.LibraryBooks
    else -> Icons.Outlined.AutoAwesome
}
