package com.bayaan.nativeapp.ui.settings

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.compose.runtime.toMutableStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiExternalLinkKind
import com.bayaan.core.ffi.FfiSettingsSplitNavAction
import com.bayaan.core.ffi.FfiWhatsNewPageSpec
import com.bayaan.nativeapp.analytics.BayaanAnalyticsCoordinator
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.migration.AndroidMigrationRequirement
import com.bayaan.nativeapp.migration.AndroidUpgradeMigrator
import com.bayaan.nativeapp.reminders.Reminders
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.resilience.PlayReviewHelper
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.RealDensity
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Complete Settings Hub + Tablet Split-View (`isTablet && windowWidth >= 900.dp`) + all canonical
 * subpages matching `origin/develop@e7495f2e` Android (`VISUAL_SPEC_M8_M9_ANDROID.json`), hydrated
 * strictly from Rust `BayaanEngine` & `UserDb`.
 */
@Composable
fun SettingsScreen(
    repository: BayaanRepository,
    onLanguageChanged: (LanguageCode) -> Unit,
    modifier: Modifier = Modifier,
    settingsBridge: RustSettingsBridge? = null,
    downloads: DownloadsController? = null,
    migrationRunner: LegacyMigrationRunner? = null,
    engine: BayaanEngine? = null,
    localizationController: BayaanLocalizationController? = null,
    analyticsCoordinator: BayaanAnalyticsCoordinator? = null,
    initialRoute: String? = null,
    upgradeMigrator: AndroidUpgradeMigrator? = null,
    reminders: Reminders? = null,
) {
    val context = LocalContext.current
    val app = context.applicationContext as? BayaanApplication
    val appBridge = app?.settingsBridge
    val ownedFallbackBridge = remember(settingsBridge, appBridge, repository, engine) {
        if (settingsBridge == null && appBridge == null) {
            if (engine != null) {
                RustSettingsBridge(repository = repository, engineProvider = { engine })
            } else {
                RustSettingsBridge.forContext(context, repository)
            }
        } else {
            null
        }
    }
    DisposableEffect(ownedFallbackBridge) {
        onDispose { ownedFallbackBridge?.close() }
    }
    val bridge = settingsBridge ?: appBridge ?: requireNotNull(ownedFallbackBridge)
    val resolvedEngine = engine ?: bridge.engineOrNull() ?: app?.nativeEngine?.engine
    val resolvedDownloads = downloads ?: app?.downloadsController
    val resolvedReminders = reminders ?: app?.reminders
    val resolvedMigrationRunner = migrationRunner ?: app?.legacyMigrationRunner
    val resolvedUpgradeMigrator = upgradeMigrator ?: app?.upgradeMigrator
    val resolvedLocalization = localizationController ?: app?.localizationController
    val resolvedAnalytics = analyticsCoordinator ?: app?.analyticsCoordinator

    val strings = LocalBayaanStrings.current
    val settings by bridge.state.collectAsState()
    val scope = rememberCoroutineScope()

    val aboutMeta = remember(resolvedEngine) {
        runCatching { resolvedEngine?.settingsAboutMetadata() }.getOrNull()
    }
    val appName = aboutMeta?.appName?.takeIf { it.isNotBlank() } ?: "Bayaan"
    val defaultSplitRoute = aboutMeta?.defaultRoute?.takeIf { it.isNotBlank() } ?: SettingsRoutes.MUSHAF_SETTINGS
    val splitListWidth = (aboutMeta?.listWidth?.toInt() ?: 340).dp
    val canRateApp = remember(resolvedEngine) { PlayReviewHelper.canOpenStoreForReview(resolvedEngine) }

    var showMigrationRow by remember { mutableStateOf(false) }
    LaunchedEffect(resolvedUpgradeMigrator, resolvedMigrationRunner) {
        // The same rule as the startup upgrade, so the row and the upgrade screen agree.
        val isRequired = runCatching { resolvedUpgradeMigrator?.evaluateRequirement() }
            .getOrNull() is AndroidMigrationRequirement.Required
        showMigrationRow = isRequired || resolvedMigrationRunner?.isCompleted() == true
    }

    // Optional replayed WhatsNewModal triggered from WhatsNewPage
    var replayModalPages by remember { mutableStateOf<List<FfiWhatsNewPageSpec>?>(null) }

    // Unified navigation stack preserved across orientation / foldable 900dp transitions:
    // - Empty when on Hub in single-pane mode (renders defaultSplitRoute in 2-pane split mode).
    // - Preserves open subpage (and nested `[mushaf-settings, reading-theme]`) across layout changes.
    // - Saved, so the open page is still there after switching tabs.
    val navStack = rememberSaveable(
        initialRoute,
        saver = listSaver<SnapshotStateList<String>, String>(
            save = { it.toList() },
            restore = { it.toMutableStateList() },
        ),
    ) {
        mutableStateListOf<String>().apply {
            val start = initialRoute?.takeIf { it.isNotBlank() }
            if (start == SettingsRoutes.READING_THEME) {
                add(SettingsRoutes.MUSHAF_SETTINGS)
                add(SettingsRoutes.READING_THEME)
            } else if (start != null) {
                add(start)
            }
        }
    }

    // Only the mode changes; each mode keeps the reading theme saved for it (`ThemePicker.tsx`).
    fun selectAppearanceMode(mode: AppearanceMode) {
        if (mode == settings.appearanceMode) return
        bridge.update { it.copy(appearanceMode = mode) }
    }

    fun openExternalLink(kind: FfiExternalLinkKind) {
        val eng = resolvedEngine ?: return
        PlayReviewHelper.openExternalSettingsLink(context = context, engine = eng, kind = kind)
    }

    fun toggleAnalyticsConsent(enabled: Boolean) {
        bridge.setAnalyticsConsent(enabled)
        resolvedAnalytics?.onConsentChanged(enabled)
    }

    // Keeps each page's scroll position while another one covers it, as RN's native stack does.
    val pageStates = rememberSaveableStateHolder()

    /** Forgets the state of the pages that left the stack, so they open at the top next time. */
    fun forgetClosedPages(routes: List<String>) {
        routes.filter { it !in navStack }.forEach(pageStates::removeState)
    }

    fun popPage() {
        val closed = navStack.lastOrNull() ?: return
        navStack.removeAt(navStack.lastIndex)
        forgetClosedPages(listOf(closed))
    }

    fun navigateInSplit(targetRoute: String) {
        val before = navStack.toList().ifEmpty { listOf(defaultSplitRoute) }
        val current = navStack.lastOrNull() ?: defaultSplitRoute
        when (val action = planSplitNavigation(targetRoute, current, resolvedEngine)) {
            FfiSettingsSplitNavAction.None -> Unit
            FfiSettingsSplitNavAction.Home -> {
                navStack.clear()
                navStack.add(defaultSplitRoute)
            }
            is FfiSettingsSplitNavAction.Push -> {
                if (navStack.isEmpty()) navStack.add(defaultSplitRoute)
                navStack.add(action.routeName)
            }
            is FfiSettingsSplitNavAction.Replace -> {
                if (navStack.isEmpty()) {
                    navStack.add(action.routeName)
                } else {
                    navStack[navStack.lastIndex] = action.routeName
                }
            }
            is FfiSettingsSplitNavAction.Reset -> {
                navStack.clear()
                navStack.add(action.routeName)
            }
        }
        if (navStack.isNotEmpty()) forgetClosedPages(before)
    }

    fun pushReadingThemeInSplit() {
        if (navStack.isEmpty()) navStack.add(defaultSplitRoute)
        if (navStack.lastOrNull() != SettingsRoutes.READING_THEME) {
            navStack.add(SettingsRoutes.READING_THEME)
        }
    }

    @Composable
    fun RenderSubpage(
        route: String,
        hideBackButton: Boolean,
        onBack: () -> Unit,
        onPushReadingTheme: () -> Unit,
    ) {
        when (route) {
            SettingsRoutes.MUSHAF_SETTINGS -> MushafSettingsPage(
                repository = repository,
                bridge = bridge,
                onOpenReadingTheme = onPushReadingTheme,
                onBack = onBack,
                hideBackButton = hideBackButton,
                engine = resolvedEngine,
            )
            SettingsRoutes.READING_THEME -> ReadingThemePage(
                repository = repository,
                bridge = bridge,
                onBack = onBack,
                hideBackButton = hideBackButton,
                engine = resolvedEngine,
            )
            SettingsRoutes.TRANSLATIONS -> ContentManagerPage(
                repository = repository,
                bridge = bridge,
                downloads = resolvedDownloads,
                onBack = onBack,
                hideBackButton = hideBackButton,
                engine = resolvedEngine,
            )
            SettingsRoutes.REMINDERS -> RemindersPage(
                reminders = resolvedReminders,
                appName = appName,
                onBack = onBack,
                hideBackButton = hideBackButton,
            )
            SettingsRoutes.DEFAULT_RECITER -> DefaultReciterPage(
                repository = repository,
                bridge = bridge,
                onBack = onBack,
                hideBackButton = hideBackButton,
                engine = resolvedEngine,
            )
            SettingsRoutes.RECITER_CHOICE -> ReciterChoicePage(
                bridge = bridge,
                onBack = onBack,
                hideBackButton = hideBackButton,
            )
            SettingsRoutes.LANGUAGE -> LanguageSettingsPage(
                bridge = bridge,
                onLanguageChanged = onLanguageChanged,
                onBack = onBack,
                hideBackButton = hideBackButton,
                engine = resolvedEngine,
                localizationController = resolvedLocalization,
            )
            SettingsRoutes.STORAGE -> StoragePage(
                downloads = resolvedDownloads,
                onBack = onBack,
                hideBackButton = hideBackButton,
                engine = resolvedEngine,
            )
            SettingsRoutes.WHATS_NEW -> WhatsNewPage(
                onBack = onBack,
                hideBackButton = hideBackButton,
                engine = resolvedEngine,
                onReplayOnboarding = resolvedEngine?.let { eng ->
                    {
                        scope.launch {
                            val pages = withContext(Dispatchers.IO) {
                                runCatching { WhatsNewController.allPages(eng) }.getOrDefault(emptyList())
                            }
                            if (pages.isNotEmpty()) replayModalPages = pages
                        }
                    }
                },
            )
            SettingsRoutes.ABOUT -> AboutPage(
                onBack = onBack,
                hideBackButton = hideBackButton,
                engine = resolvedEngine,
            )
            SettingsRoutes.CREDITS -> CreditsPage(
                onBack = onBack,
                hideBackButton = hideBackButton,
                engine = resolvedEngine,
            )
            SettingsRoutes.MIGRATION -> MigrationPage(
                runner = resolvedMigrationRunner,
                onBack = onBack,
                hideBackButton = hideBackButton,
                upgradeMigrator = resolvedUpgradeMigrator,
                settingsBridge = bridge,
                analyticsCoordinator = resolvedAnalytics,
                engine = resolvedEngine,
            )
            else -> MushafSettingsPage(
                repository = repository,
                bridge = bridge,
                onOpenReadingTheme = onPushReadingTheme,
                onBack = onBack,
                hideBackButton = hideBackButton,
                engine = resolvedEngine,
            )
        }
    }

    val configuration = LocalConfiguration.current
    BoxWithConstraints(modifier = modifier.fillMaxSize()) {
        val windowWidthDp = configuration.screenWidthDp.takeIf { it > 0 } ?: maxWidth.value.toInt()
        val isTablet = TabletLayout.isTablet(configuration)
        val splitActive = isSettingsSplitViewActive(
            widthDp = windowWidthDp,
            engine = resolvedEngine,
            isTabletOverride = isTablet,
        )

        if (splitActive) {
            val activeDetailRoute = navStack.lastOrNull() ?: defaultSplitRoute
            val highlightedSidebarRoute = resolveSelectedSplitRoute(activeDetailRoute, resolvedEngine)
            val canPopDetail = navStack.size > 1

            BackHandler(enabled = canPopDetail) {
                if (navStack.size > 1) popPage()
            }

            SettingsSplitLayout(
                selectedRoute = highlightedSidebarRoute,
                appearanceMode = settings.appearanceMode,
                analyticsConsent = settings.analyticsConsent,
                appName = appName,
                canRateApp = canRateApp,
                showMigrationRow = showMigrationRow,
                listWidth = splitListWidth,
                onSelectAppearanceMode = ::selectAppearanceMode,
                onSelectRoute = ::navigateInSplit,
                onOpenExternalLink = ::openExternalLink,
                onToggleAnalyticsConsent = ::toggleAnalyticsConsent,
                detailPane = {
                    pageStates.SaveableStateProvider(activeDetailRoute) {
                        RenderSubpage(
                            route = activeDetailRoute,
                            // Sibling detail roots hide back button; nested `reading-theme` retains it!
                            hideBackButton = !canPopDetail,
                            onBack = {
                                if (navStack.size > 1) popPage()
                            },
                            onPushReadingTheme = ::pushReadingThemeInSplit,
                        )
                    }
                },
            )
        } else {
            val currentSinglePaneRoute = navStack.lastOrNull()
            BackHandler(enabled = currentSinglePaneRoute != null) {
                popPage()
            }

            if (currentSinglePaneRoute != null) {
                pageStates.SaveableStateProvider(currentSinglePaneRoute) {
                    RenderSubpage(
                        route = currentSinglePaneRoute,
                        hideBackButton = false,
                        onBack = { popPage() },
                        onPushReadingTheme = { navStack.add(SettingsRoutes.READING_THEME) },
                    )
                }
            } else {
                pageStates.SaveableStateProvider(HUB_STATE_KEY) {
                    if (isTablet) {
                        // Narrow tablet (`600..899dp`, e.g. portrait tablet): centered `640dp` TabletSettingsList
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .background(Bayaan.colors.background),
                            contentAlignment = Alignment.TopCenter,
                        ) {
                            RealDensity {
                                TabletSettingsListColumn(
                                    isSplitMode = false,
                                    selectedRoute = null,
                                    appearanceMode = settings.appearanceMode,
                                    analyticsConsent = settings.analyticsConsent,
                                    appName = appName,
                                    canRateApp = canRateApp,
                                    showMigrationRow = showMigrationRow,
                                    onSelectAppearanceMode = ::selectAppearanceMode,
                                    onSelectRoute = { route -> navStack.add(route) },
                                    onOpenExternalLink = ::openExternalLink,
                                    onToggleAnalyticsConsent = ::toggleAnalyticsConsent,
                                    modifier = Modifier
                                        .widthIn(max = SettingsTokens.DetailMaxWidth)
                                        .fillMaxWidth()
                                        .fillMaxHeight()
                                        .testTag("settings_hub_phone"),
                                )
                            }
                        }
                    } else {
                        SettingsHubPhoneContent(
                            appearanceMode = settings.appearanceMode,
                            analyticsConsent = settings.analyticsConsent,
                            appName = appName,
                            canRateApp = canRateApp,
                            showMigrationRow = showMigrationRow,
                            onSelectAppearanceMode = ::selectAppearanceMode,
                            onNavigate = { route -> navStack.add(route) },
                            onOpenExternalLink = ::openExternalLink,
                            onToggleAnalyticsConsent = ::toggleAnalyticsConsent,
                        )
                    }
                }
            }
        }
    }

    replayModalPages?.let { pages ->
        WhatsNewModal(
            pages = pages,
            appName = appName,
            onDismiss = { replayModalPages = null },
        )
    }
}

/** [SettingsScreen]'s saved-state key for the hub; no page route has this name. */
private const val HUB_STATE_KEY = "settings-hub"

/**
 * Phone Settings Hub matching `develop-ref/app/(tabs)/(d.settings)/index.tsx`:
 * - Starts directly with `APPEARANCE` (`ThemePicker`: Light / Dark / Auto) — zero redundant top
 *   "Settings" page title and zero bottom version footer.
 * - Bare monochrome icons (`22.dp` custom SVG / `20.dp` Feather) with zero icon box containers.
 * - 5 grouped flat cards (`Quran`, `Audio & Playback`, `App & Data`, `Feedback`, `About Bayaan`)
 *   + `Privacy` (`Share anonymous usage data` opt-out toggle with `BarChart2` icon).
 * - ZERO Khatmah rows.
 */
@Composable
internal fun SettingsHubPhoneContent(
    appearanceMode: AppearanceMode,
    analyticsConsent: Boolean,
    appName: String,
    canRateApp: Boolean,
    showMigrationRow: Boolean,
    onSelectAppearanceMode: (AppearanceMode) -> Unit,
    onNavigate: (String) -> Unit,
    onOpenExternalLink: (FfiExternalLinkKind) -> Unit,
    onToggleAnalyticsConsent: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val bottomClearance = LocalFloatingChromeBottomPadding.current
    val appNameParams = mapOf("appName" to appName)

    val migrationTitle = if (strings.isRtl) "نقل البيانات" else "Data Migration"
    val migrationSubtitle = if (strings.isRtl) {
        "استيراد الإشارات المرجعية والملاحظات والقوائم والإعدادات من الإصدار ٢"
    } else {
        "Import bookmarks, notes, playlists & settings from v2"
    }

    Column(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .verticalScroll(rememberScrollState())
            .statusBarsPadding()
            .padding(top = 10.dp, bottom = bottomClearance + 28.dp)
            .testTag("settings_hub_phone"),
    ) {
        // Appearance (Light / Dark / Auto) — exact 10dp top margin, zero redundant top header spacing
        SettingsSectionHeader(
            title = strings.get("settings:index.appearance"),
            topPadding = 0.dp,
            bottomPadding = 6.dp,
            horizontalPadding = 18.dp,
        )
        SettingsThemePicker(
            selectedMode = appearanceMode,
            onSelectMode = onSelectAppearanceMode,
        )

        // Quran
        PhoneHubSection(title = strings.get("settings:index.sections.quran")) {
            val mushafIcon = SettingsHubIcons.specForItem(SettingsRoutes.MUSHAF_SETTINGS)
            val translationsIcon = SettingsHubIcons.specForItem(SettingsRoutes.TRANSLATIONS)
            PhoneHubRow(
                title = strings.get("settings:index.items.mushafSettings.title"),
                subtitle = strings.get("settings:index.items.mushafSettings.description"),
                iconSpec = mushafIcon,
                showChevron = true,
                onClick = { onNavigate(SettingsRoutes.MUSHAF_SETTINGS) },
                modifier = Modifier.testTag("hub_row_${SettingsRoutes.MUSHAF_SETTINGS}"),
            )
            GroupedDivider()
            PhoneHubRow(
                title = strings.get("settings:index.items.translations.title"),
                subtitle = strings.get("settings:index.items.translations.description"),
                iconSpec = translationsIcon,
                showChevron = true,
                onClick = { onNavigate(SettingsRoutes.TRANSLATIONS) },
                modifier = Modifier.testTag("hub_row_${SettingsRoutes.TRANSLATIONS}"),
            )
            GroupedDivider()
            PhoneHubRow(
                title = strings.get("settings:index.items.reminders.title"),
                subtitle = strings.get("settings:index.items.reminders.description"),
                iconSpec = SettingsHubIcons.specForItem(SettingsRoutes.REMINDERS),
                showChevron = true,
                onClick = { onNavigate(SettingsRoutes.REMINDERS) },
                modifier = Modifier.testTag("hub_row_${SettingsRoutes.REMINDERS}"),
            )
        }

        // Audio & Playback
        PhoneHubSection(title = strings.get("settings:index.sections.audio")) {
            val defaultReciterIcon = SettingsHubIcons.specForItem(SettingsRoutes.DEFAULT_RECITER)
            val reciterChoiceIcon = SettingsHubIcons.specForItem(SettingsRoutes.RECITER_CHOICE)
            PhoneHubRow(
                title = strings.get("settings:index.items.defaultReciter.title"),
                subtitle = strings.get("settings:index.items.defaultReciter.description"),
                iconSpec = defaultReciterIcon,
                showChevron = true,
                onClick = { onNavigate(SettingsRoutes.DEFAULT_RECITER) },
                modifier = Modifier.testTag("hub_row_${SettingsRoutes.DEFAULT_RECITER}"),
            )
            GroupedDivider()
            PhoneHubRow(
                title = strings.get("settings:index.items.reciterChoice.title"),
                subtitle = strings.get("settings:index.items.reciterChoice.description"),
                iconSpec = reciterChoiceIcon,
                showChevron = true,
                onClick = { onNavigate(SettingsRoutes.RECITER_CHOICE) },
                modifier = Modifier.testTag("hub_row_${SettingsRoutes.RECITER_CHOICE}"),
            )
        }

        // App & Data
        PhoneHubSection(title = strings.get("settings:index.sections.appData")) {
            val languageIcon = SettingsHubIcons.specForItem(SettingsRoutes.LANGUAGE)
            val storageIcon = SettingsHubIcons.specForItem(SettingsRoutes.STORAGE)
            PhoneHubRow(
                title = strings.get("common:language.title"),
                subtitle = strings.get("common:language.description"),
                iconSpec = languageIcon,
                showChevron = true,
                onClick = { onNavigate(SettingsRoutes.LANGUAGE) },
                modifier = Modifier.testTag("hub_row_${SettingsRoutes.LANGUAGE}"),
            )
            GroupedDivider()
            PhoneHubRow(
                title = strings.get("settings:index.items.storage.title"),
                subtitle = strings.get("settings:index.items.storage.description"),
                iconSpec = storageIcon,
                showChevron = true,
                onClick = { onNavigate(SettingsRoutes.STORAGE) },
                modifier = Modifier.testTag("hub_row_${SettingsRoutes.STORAGE}"),
            )
            if (showMigrationRow) {
                val migrationIcon = SettingsHubIcons.specForItem(SettingsRoutes.MIGRATION)
                GroupedDivider()
                PhoneHubRow(
                    title = migrationTitle,
                    subtitle = migrationSubtitle,
                    iconSpec = migrationIcon,
                    showChevron = true,
                    onClick = { onNavigate(SettingsRoutes.MIGRATION) },
                    modifier = Modifier.testTag("hub_row_${SettingsRoutes.MIGRATION}"),
                )
            }
        }

        // Feedback
        PhoneHubSection(title = strings.get("settings:index.sections.feedback")) {
            if (canRateApp) {
                val rateIcon = SettingsHubIcons.specForItem("rate")
                PhoneHubRow(
                    title = strings.get("settings:index.items.rateApp.title"),
                    subtitle = strings.get("settings:index.items.rateApp.description"),
                    iconSpec = rateIcon,
                    isExternalLink = true,
                    onClick = { onOpenExternalLink(FfiExternalLinkKind.RATE_APP) },
                )
                GroupedDivider()
            }
            val featureIcon = SettingsHubIcons.specForItem("feature-request")
            val supportIcon = SettingsHubIcons.specForItem("feedback")
            PhoneHubRow(
                title = strings.get("settings:index.items.featureRequest.title"),
                subtitle = strings.get("settings:index.items.featureRequest.description"),
                iconSpec = featureIcon,
                isExternalLink = true,
                onClick = { onOpenExternalLink(FfiExternalLinkKind.FEATURE_REQUEST) },
            )
            GroupedDivider()
            PhoneHubRow(
                title = strings.get("settings:index.items.support.title"),
                subtitle = strings.format("settings:index.items.support.description", appNameParams),
                iconSpec = supportIcon,
                isExternalLink = true,
                onClick = { onOpenExternalLink(FfiExternalLinkKind.SUPPORT) },
            )
        }

        // About Bayaan
        PhoneHubSection(title = strings.format("settings:index.sections.about", appNameParams)) {
            val whatsNewIcon = SettingsHubIcons.specForItem(SettingsRoutes.WHATS_NEW)
            val aboutIcon = SettingsHubIcons.specForItem(SettingsRoutes.ABOUT)
            val creditsIcon = SettingsHubIcons.specForItem(SettingsRoutes.CREDITS)
            val githubIcon = SettingsHubIcons.specForItem("open-source")
            val termsIcon = SettingsHubIcons.specForItem("terms")
            val privacyIcon = SettingsHubIcons.specForItem("privacy")
            PhoneHubRow(
                title = strings.get("settings:index.items.whatsNew.title"),
                subtitle = strings.get("settings:index.items.whatsNew.description"),
                iconSpec = whatsNewIcon,
                showChevron = true,
                onClick = { onNavigate(SettingsRoutes.WHATS_NEW) },
                modifier = Modifier.testTag("hub_row_${SettingsRoutes.WHATS_NEW}"),
            )
            GroupedDivider()
            PhoneHubRow(
                title = strings.format("settings:index.items.about.title", appNameParams),
                subtitle = strings.get("settings:index.items.about.description"),
                iconSpec = aboutIcon,
                showChevron = true,
                onClick = { onNavigate(SettingsRoutes.ABOUT) },
                modifier = Modifier.testTag("hub_row_${SettingsRoutes.ABOUT}"),
            )
            GroupedDivider()
            PhoneHubRow(
                title = strings.get("settings:index.items.credits.title"),
                subtitle = strings.get("settings:index.items.credits.description"),
                iconSpec = creditsIcon,
                showChevron = true,
                onClick = { onNavigate(SettingsRoutes.CREDITS) },
                modifier = Modifier.testTag("hub_row_${SettingsRoutes.CREDITS}"),
            )
            GroupedDivider()
            PhoneHubRow(
                title = strings.get("settings:index.items.github.title"),
                subtitle = strings.format("settings:index.items.github.description", appNameParams),
                iconSpec = githubIcon,
                isExternalLink = true,
                onClick = { onOpenExternalLink(FfiExternalLinkKind.GITHUB) },
            )
            GroupedDivider()
            PhoneHubRow(
                title = strings.get("settings:index.items.terms.title"),
                subtitle = strings.get("settings:index.items.terms.description"),
                iconSpec = termsIcon,
                isExternalLink = true,
                onClick = { onOpenExternalLink(FfiExternalLinkKind.TERMS) },
            )
            GroupedDivider()
            PhoneHubRow(
                title = strings.get("settings:index.items.privacy.title"),
                subtitle = strings.get("settings:index.items.privacy.description"),
                iconSpec = privacyIcon,
                isExternalLink = true,
                onClick = { onOpenExternalLink(FfiExternalLinkKind.PRIVACY) },
            )
        }

        // Privacy (Analytics Opt-Out)
        PhoneHubSection(title = strings.get("settings:index.analytics.section")) {
            SettingsToggleRow(
                title = strings.get("native:analytics.title"),
                subtitle = strings.format("native:analytics.description", appNameParams),
                icon = SettingsVectors.BarChart2,
                iconSize = 20.dp,
                switchScale = 0.8f,
                minHeight = 0.dp,
                horizontalPadding = 14.dp,
                verticalPadding = 12.dp,
                trailingSpacing = 10.dp,
                checked = analyticsConsent,
                onCheckedChange = onToggleAnalyticsConsent,
                modifier = Modifier.testTag("settings_analytics_toggle"),
            )
        }
    }
}

@Composable
private fun PhoneHubSection(
    title: String,
    content: @Composable ColumnScope.() -> Unit,
) {
    SettingsSection(
        title = title,
        headerTopPadding = 14.dp,
        headerBottomPadding = 6.dp,
        headerHorizontalPadding = 18.dp,
        content = content,
    )
}

@Composable
private fun PhoneHubRow(
    title: String,
    subtitle: String,
    iconSpec: SettingsHubIconSpec,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    showChevron: Boolean = false,
    isExternalLink: Boolean = false,
) {
    SettingsRow(
        title = title,
        subtitle = subtitle,
        icon = iconSpec.vector,
        iconSize = iconSpec.phoneSize,
        showChevron = showChevron,
        isExternalLink = isExternalLink,
        minHeight = 0.dp,
        horizontalPadding = 14.dp,
        verticalPadding = 12.dp,
        trailingSpacing = 10.dp,
        onClick = onClick,
        modifier = modifier,
    )
}
