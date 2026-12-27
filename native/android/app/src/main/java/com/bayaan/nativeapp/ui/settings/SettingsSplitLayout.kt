package com.bayaan.nativeapp.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiExternalLinkKind
import com.bayaan.core.ffi.FfiSettingsSplitNavAction
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.InterfaceDensity
import com.bayaan.nativeapp.ui.theme.RealDensity
import com.bayaan.nativeapp.ui.theme.withRnHeight

/** Canonical route slugs aligned 1:1 with Rust `crates/bayaan-content/src/settings_metadata.rs`. */
object SettingsRoutes {
    const val MUSHAF_SETTINGS = "mushaf-settings"
    const val READING_THEME = "reading-theme"
    const val TRANSLATIONS = "translations"
    const val REMINDERS = "reminders"
    const val DEFAULT_RECITER = "default-reciter"
    const val RECITER_CHOICE = "reciter-choice"
    const val LANGUAGE = "language"
    const val STORAGE = "storage"
    const val WHATS_NEW = "whats-new"
    const val ABOUT = "about"
    const val CREDITS = "credits"
    const val MIGRATION = "migration"
}

/**
 * Evaluates whether Tablet 2-pane split-view is active strictly via Rust `settingsIsSplitViewActive`.
 *
 * Asks for `minOf(widthDp, heightDp) >= 600` whenever [heightDp] is provided and [isTabletOverride] is not,
 * so landscape phones (e.g. `915x412dp`) never falsely trigger Tablet Split-View, while tablets with
 * `windowWidth >= 900dp` (even beside a `240dp` sidebar) properly activate split-view.
 */
fun isSettingsSplitViewActive(
    widthDp: Int,
    engine: BayaanEngine?,
    heightDp: Int? = null,
    isTabletOverride: Boolean? = null,
): Boolean {
    val isTablet = isTabletOverride
        ?: (minOf(widthDp, heightDp ?: widthDp) >= TabletLayout.TabletMinShortestSide.value.toInt())
    if (engine != null) {
        return runCatching {
            engine.settingsIsSplitViewActive(isTablet = isTablet, widthPt = widthDp.coerceAtLeast(0).toUInt())
        }.getOrDefault(isTablet && widthDp >= SettingsTokens.SplitMinWidthDp)
    }
    return isTablet && widthDp >= SettingsTokens.SplitMinWidthDp
}

/** Resolves which leading-pane row should highlight for [currentRoute] via Rust `settingsSelectedRoute`. */
fun resolveSelectedSplitRoute(
    currentRoute: String,
    engine: BayaanEngine?,
): String {
    if (engine != null) {
        return runCatching { engine.settingsSelectedRoute(currentRoute) }
            .getOrDefault(if (currentRoute == SettingsRoutes.READING_THEME) SettingsRoutes.MUSHAF_SETTINGS else currentRoute)
    }
    return if (currentRoute == SettingsRoutes.READING_THEME) SettingsRoutes.MUSHAF_SETTINGS else currentRoute
}

/** Plans split-pane detail stack mutation strictly via Rust `settingsPlanSplitNav`. */
fun planSplitNavigation(
    targetRoute: String,
    currentRoute: String,
    engine: BayaanEngine?,
): FfiSettingsSplitNavAction {
    if (engine != null) {
        runCatching { engine.settingsPlanSplitNav(target = targetRoute, current = currentRoute) }
            .getOrNull()
            ?.let { return it }
    }
    return when {
        targetRoute == currentRoute -> FfiSettingsSplitNavAction.None
        targetRoute == SettingsRoutes.READING_THEME -> FfiSettingsSplitNavAction.Push(targetRoute)
        currentRoute == SettingsRoutes.READING_THEME -> FfiSettingsSplitNavAction.Reset(targetRoute)
        else -> FfiSettingsSplitNavAction.Replace(targetRoute)
    }
}

/**
 * 2-pane Tablet Split-View Settings container matching `develop-ref/components/settings/TabletSettingsList.tsx`
 * & `app/(tabs)/(d.settings)/_layout.tsx`:
 * - Active strictly when `isTablet && windowWidth >= 900.dp` (via Rust `settingsIsSplitViewActive`).
 * - Leading pane: `340.dp` width (`settingsAboutMetadata().listWidth`), grouped `12.dp` cards
 *   (`text@4%` fill, `1.dp text@6%` border), `28x28.dp` monochrome icon tiles (`7.dp` radius),
 *   full-bleed `text@8%` row selection, `0.5.dp` `52.dp`-inset row dividers, vertical `1.dp` split hairline.
 * - Detail pane: fills remaining width, renders active subpage capped to `640.dp`, defaulting to
 *   `mushaf-settings`, sibling swaps have NO back arrow, nested `reading-theme` retains back arrow.
 */
@Composable
fun SettingsSplitLayout(
    selectedRoute: String,
    appearanceMode: AppearanceMode,
    analyticsConsent: Boolean,
    appName: String,
    canRateApp: Boolean,
    showMigrationRow: Boolean,
    listWidth: Dp,
    onSelectAppearanceMode: (AppearanceMode) -> Unit,
    onSelectRoute: (String) -> Unit,
    onOpenExternalLink: (FfiExternalLinkKind) -> Unit,
    onToggleAnalyticsConsent: (Boolean) -> Unit,
    detailPane: @Composable () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors

    Row(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .testTag("settings_split_layout"),
    ) {
        // Leading 340dp Settings Master List
        RealDensity {
            TabletSettingsListColumn(
                isSplitMode = true,
                selectedRoute = selectedRoute,
                appearanceMode = appearanceMode,
                analyticsConsent = analyticsConsent,
                appName = appName,
                canRateApp = canRateApp,
                showMigrationRow = showMigrationRow,
                onSelectAppearanceMode = onSelectAppearanceMode,
                onSelectRoute = onSelectRoute,
                onOpenExternalLink = onOpenExternalLink,
                onToggleAnalyticsConsent = onToggleAnalyticsConsent,
                modifier = Modifier
                    .width(listWidth)
                    .fillMaxHeight()
                    .testTag("settings_split_master_pane"),
            )
        }

        // Vertical Hairline Split Divider (`0.5.dp`, `text@8%`, matching StyleSheet.hairlineWidth)
        Box(
            modifier = Modifier
                .width(0.5.dp)
                .fillMaxHeight()
                .background(SettingsTokens.tabletDividerColor()),
        )

        // Trailing Detail Pane
        Box(
            modifier = Modifier
                .weight(1f)
                .fillMaxHeight()
                .testTag("settings_split_detail_pane"),
        ) {
            detailPane()
        }
    }
}

/**
 * Tablet grouped Settings list shared between 2-pane Split-View (`isSplitMode = true`, `340.dp`
 * leading pane, descriptions & chevrons hidden) and narrow tablet stacked mode (`isSplitMode = false`,
 * `600..899.dp`, centered `640.dp` max-width, descriptions & chevrons visible), matching
 * `develop-ref/components/settings/TabletSettingsList.tsx`.
 */
@Composable
internal fun TabletSettingsListColumn(
    isSplitMode: Boolean,
    selectedRoute: String?,
    appearanceMode: AppearanceMode,
    analyticsConsent: Boolean,
    appName: String,
    canRateApp: Boolean,
    showMigrationRow: Boolean,
    onSelectAppearanceMode: (AppearanceMode) -> Unit,
    onSelectRoute: (String) -> Unit,
    onOpenExternalLink: (FfiExternalLinkKind) -> Unit,
    onToggleAnalyticsConsent: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val bottomClearance = LocalFloatingChromeBottomPadding.current
    val appNameParams = mapOf("appName" to appName)
    val rowTagPrefix = if (isSplitMode) "split_row_" else "hub_row_"

    val migrationTitle = if (strings.isRtl) "نقل البيانات" else "Data Migration"
    val migrationSubtitle = if (strings.isRtl) {
        "استيراد الإشارات المرجعية والملاحظات والقوائم والإعدادات من الإصدار ٢"
    } else {
        "Import bookmarks, notes, playlists & settings from v2"
    }

    val horizontalPad = if (isSplitMode) 16.dp else 24.dp
    Column(
        modifier = modifier
            .background(colors.background)
            .statusBarsPadding()
            .verticalScroll(rememberScrollState())
            .padding(start = horizontalPad, end = horizontalPad, top = 16.dp, bottom = bottomClearance + 24.dp),
    ) {
        Text(
            text = strings.get("common:tabs.settings"),
            style = Bayaan.type.style(28f, FontWeight.Bold).withRnHeight(),
            color = colors.text,
            modifier = Modifier
                .padding(start = 4.dp, end = 4.dp, bottom = 4.dp)
                .semantics { heading() },
        )

        // Appearance (Light / Dark / Auto) — exact 28dp gap (4dp title bottom + 24dp header top)
        TabletSectionHeader(
            title = strings.get("settings:index.appearance"),
            topPadding = 24.dp,
        )
        InterfaceDensity(PaddingValues(0.dp)) {
            SettingsThemePicker(
                selectedMode = appearanceMode,
                onSelectMode = onSelectAppearanceMode,
                horizontalPadding = 0.dp,
            )
        }

        // Quran
        TabletSectionHeader(strings.get("settings:index.sections.quran"))
        TabletSettingsCard {
            TabletSettingsCardRow(
                title = strings.get("settings:index.items.mushafSettings.title"),
                description = strings.get("settings:index.items.mushafSettings.description"),
                iconSpec = SettingsHubIcons.specForItem(SettingsRoutes.MUSHAF_SETTINGS),
                selected = isSplitMode && selectedRoute == SettingsRoutes.MUSHAF_SETTINGS,
                isSplitMode = isSplitMode,
                onClick = { onSelectRoute(SettingsRoutes.MUSHAF_SETTINGS) },
                testTag = "${rowTagPrefix}${SettingsRoutes.MUSHAF_SETTINGS}",
            )
            TabletCardDivider()
            TabletSettingsCardRow(
                title = strings.get("settings:index.items.translations.title"),
                description = strings.get("settings:index.items.translations.description"),
                iconSpec = SettingsHubIcons.specForItem(SettingsRoutes.TRANSLATIONS),
                selected = isSplitMode && selectedRoute == SettingsRoutes.TRANSLATIONS,
                isSplitMode = isSplitMode,
                onClick = { onSelectRoute(SettingsRoutes.TRANSLATIONS) },
                testTag = "${rowTagPrefix}${SettingsRoutes.TRANSLATIONS}",
            )
            TabletCardDivider()
            TabletSettingsCardRow(
                title = strings.get("settings:index.items.reminders.title"),
                description = strings.get("settings:index.items.reminders.description"),
                iconSpec = SettingsHubIcons.specForItem(SettingsRoutes.REMINDERS),
                selected = isSplitMode && selectedRoute == SettingsRoutes.REMINDERS,
                isSplitMode = isSplitMode,
                onClick = { onSelectRoute(SettingsRoutes.REMINDERS) },
                testTag = "${rowTagPrefix}${SettingsRoutes.REMINDERS}",
            )
        }

        // Audio & Playback
        TabletSectionHeader(strings.get("settings:index.sections.audio"))
        TabletSettingsCard {
            TabletSettingsCardRow(
                title = strings.get("settings:index.items.defaultReciter.title"),
                description = strings.get("settings:index.items.defaultReciter.description"),
                iconSpec = SettingsHubIcons.specForItem(SettingsRoutes.DEFAULT_RECITER),
                selected = isSplitMode && selectedRoute == SettingsRoutes.DEFAULT_RECITER,
                isSplitMode = isSplitMode,
                onClick = { onSelectRoute(SettingsRoutes.DEFAULT_RECITER) },
                testTag = "${rowTagPrefix}${SettingsRoutes.DEFAULT_RECITER}",
            )
            TabletCardDivider()
            TabletSettingsCardRow(
                title = strings.get("settings:index.items.reciterChoice.title"),
                description = strings.get("settings:index.items.reciterChoice.description"),
                iconSpec = SettingsHubIcons.specForItem(SettingsRoutes.RECITER_CHOICE),
                selected = isSplitMode && selectedRoute == SettingsRoutes.RECITER_CHOICE,
                isSplitMode = isSplitMode,
                onClick = { onSelectRoute(SettingsRoutes.RECITER_CHOICE) },
                testTag = "${rowTagPrefix}${SettingsRoutes.RECITER_CHOICE}",
            )
        }

        // App & Data
        TabletSectionHeader(strings.get("settings:index.sections.appData"))
        TabletSettingsCard {
            TabletSettingsCardRow(
                title = strings.get("common:language.title"),
                description = strings.get("common:language.description"),
                iconSpec = SettingsHubIcons.specForItem(SettingsRoutes.LANGUAGE),
                selected = isSplitMode && selectedRoute == SettingsRoutes.LANGUAGE,
                isSplitMode = isSplitMode,
                onClick = { onSelectRoute(SettingsRoutes.LANGUAGE) },
                testTag = "${rowTagPrefix}${SettingsRoutes.LANGUAGE}",
            )
            TabletCardDivider()
            TabletSettingsCardRow(
                title = strings.get("settings:index.items.storage.title"),
                description = strings.get("settings:index.items.storage.description"),
                iconSpec = SettingsHubIcons.specForItem(SettingsRoutes.STORAGE),
                selected = isSplitMode && selectedRoute == SettingsRoutes.STORAGE,
                isSplitMode = isSplitMode,
                onClick = { onSelectRoute(SettingsRoutes.STORAGE) },
                testTag = "${rowTagPrefix}${SettingsRoutes.STORAGE}",
            )
            if (showMigrationRow) {
                TabletCardDivider()
                TabletSettingsCardRow(
                    title = migrationTitle,
                    description = migrationSubtitle,
                    iconSpec = SettingsHubIcons.specForItem(SettingsRoutes.MIGRATION),
                    selected = isSplitMode && selectedRoute == SettingsRoutes.MIGRATION,
                    isSplitMode = isSplitMode,
                    onClick = { onSelectRoute(SettingsRoutes.MIGRATION) },
                    testTag = "${rowTagPrefix}${SettingsRoutes.MIGRATION}",
                )
            }
        }

        // Feedback
        TabletSectionHeader(strings.get("settings:index.sections.feedback"))
        TabletSettingsCard {
            if (canRateApp) {
                TabletSettingsCardRow(
                    title = strings.get("settings:index.items.rateApp.title"),
                    description = strings.get("settings:index.items.rateApp.description"),
                    iconSpec = SettingsHubIcons.specForItem("rate"),
                    selected = false,
                    isSplitMode = isSplitMode,
                    isExternal = true,
                    onClick = { onOpenExternalLink(FfiExternalLinkKind.RATE_APP) },
                )
                TabletCardDivider()
            }
            TabletSettingsCardRow(
                title = strings.get("settings:index.items.featureRequest.title"),
                description = strings.get("settings:index.items.featureRequest.description"),
                iconSpec = SettingsHubIcons.specForItem("feature-request"),
                selected = false,
                isSplitMode = isSplitMode,
                isExternal = true,
                onClick = { onOpenExternalLink(FfiExternalLinkKind.FEATURE_REQUEST) },
            )
            TabletCardDivider()
            TabletSettingsCardRow(
                title = strings.get("settings:index.items.support.title"),
                description = strings.format("settings:index.items.support.description", appNameParams),
                iconSpec = SettingsHubIcons.specForItem("feedback"),
                selected = false,
                isSplitMode = isSplitMode,
                isExternal = true,
                onClick = { onOpenExternalLink(FfiExternalLinkKind.SUPPORT) },
            )
        }

        // About Bayaan
        TabletSectionHeader(strings.format("settings:index.sections.about", appNameParams))
        TabletSettingsCard {
            TabletSettingsCardRow(
                title = strings.get("settings:index.items.whatsNew.title"),
                description = strings.get("settings:index.items.whatsNew.description"),
                iconSpec = SettingsHubIcons.specForItem(SettingsRoutes.WHATS_NEW),
                selected = isSplitMode && selectedRoute == SettingsRoutes.WHATS_NEW,
                isSplitMode = isSplitMode,
                onClick = { onSelectRoute(SettingsRoutes.WHATS_NEW) },
                testTag = "${rowTagPrefix}${SettingsRoutes.WHATS_NEW}",
            )
            TabletCardDivider()
            TabletSettingsCardRow(
                title = strings.format("settings:index.items.about.title", appNameParams),
                description = strings.get("settings:index.items.about.description"),
                iconSpec = SettingsHubIcons.specForItem(SettingsRoutes.ABOUT),
                selected = isSplitMode && selectedRoute == SettingsRoutes.ABOUT,
                isSplitMode = isSplitMode,
                onClick = { onSelectRoute(SettingsRoutes.ABOUT) },
                testTag = "${rowTagPrefix}${SettingsRoutes.ABOUT}",
            )
            TabletCardDivider()
            TabletSettingsCardRow(
                title = strings.get("settings:index.items.credits.title"),
                description = strings.get("settings:index.items.credits.description"),
                iconSpec = SettingsHubIcons.specForItem(SettingsRoutes.CREDITS),
                selected = isSplitMode && selectedRoute == SettingsRoutes.CREDITS,
                isSplitMode = isSplitMode,
                onClick = { onSelectRoute(SettingsRoutes.CREDITS) },
                testTag = "${rowTagPrefix}${SettingsRoutes.CREDITS}",
            )
            TabletCardDivider()
            TabletSettingsCardRow(
                title = strings.get("settings:index.items.github.title"),
                description = strings.format("settings:index.items.github.description", appNameParams),
                iconSpec = SettingsHubIcons.specForItem("open-source"),
                selected = false,
                isSplitMode = isSplitMode,
                isExternal = true,
                onClick = { onOpenExternalLink(FfiExternalLinkKind.GITHUB) },
            )
            TabletCardDivider()
            TabletSettingsCardRow(
                title = strings.get("settings:index.items.terms.title"),
                description = strings.get("settings:index.items.terms.description"),
                iconSpec = SettingsHubIcons.specForItem("terms"),
                selected = false,
                isSplitMode = isSplitMode,
                isExternal = true,
                onClick = { onOpenExternalLink(FfiExternalLinkKind.TERMS) },
            )
            TabletCardDivider()
            TabletSettingsCardRow(
                title = strings.get("settings:index.items.privacy.title"),
                description = strings.get("settings:index.items.privacy.description"),
                iconSpec = SettingsHubIcons.specForItem("privacy"),
                selected = false,
                isSplitMode = isSplitMode,
                isExternal = true,
                onClick = { onOpenExternalLink(FfiExternalLinkKind.PRIVACY) },
            )
        }

        // Privacy (Analytics Opt-Out)
        TabletSectionHeader(strings.get("settings:index.analytics.section"))
        val analyticsDescription = strings.format("native:analytics.description", appNameParams)
        TabletSettingsCard {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .toggleable(
                        value = analyticsConsent,
                        role = Role.Switch,
                        onValueChange = onToggleAnalyticsConsent,
                    )
                    .testTag("settings_analytics_toggle")
                    .heightIn(min = 52.dp)
                    .padding(horizontal = 12.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .size(28.dp)
                        .clip(RoundedCornerShape(7.dp))
                        .background(SettingsTokens.iconTileFill()),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = SettingsVectors.BarChart2,
                        contentDescription = null,
                        tint = colors.text,
                        modifier = Modifier.size(16.dp),
                    )
                }
                Spacer(Modifier.width(12.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = strings.get("native:analytics.title"),
                        style = Bayaan.type.style(16f, FontWeight.Medium).withRnHeight(),
                        color = colors.text,
                    )
                    if (!isSplitMode) {
                        Spacer(Modifier.height(2.dp))
                        Text(
                            text = analyticsDescription,
                            style = Bayaan.type.style(13f, FontWeight.Normal).withRnHeight(),
                            color = colors.textSecondary,
                        )
                    }
                }
                Spacer(Modifier.width(8.dp))
                BayaanSwitch(
                    checked = analyticsConsent,
                    onCheckedChange = null,
                    scale = 0.8f,
                    modifier = Modifier.minimumInteractiveComponentSize(),
                )
            }
        }
        if (isSplitMode) {
            Text(
                text = analyticsDescription,
                style = Bayaan.type.style(13f, FontWeight.Normal).withRnHeight(),
                color = colors.textSecondary,
                modifier = Modifier.padding(start = 4.dp, end = 4.dp, top = 8.dp),
            )
        }
    }
}

@Composable
private fun TabletSectionHeader(
    title: String,
    topPadding: Dp = 24.dp,
) {
    Text(
        text = title.uppercase(),
        style = Bayaan.type.style(
            size = 12f,
            weight = FontWeight.Bold,
            letterSpacing = 0.8.sp,
        ).withRnHeight(),
        color = Bayaan.colors.textSecondary,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        modifier = Modifier
            .padding(start = 4.dp, end = 4.dp, top = topPadding, bottom = 8.dp)
            .semantics { heading() },
    )
}

@Composable
private fun TabletSettingsCard(
    content: @Composable ColumnScope.() -> Unit,
) {
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(SettingsTokens.CardRadiusTablet),
        color = SettingsTokens.cardFill(),
        border = SettingsTokens.cardBorder(),
        tonalElevation = 0.dp,
        shadowElevation = 0.dp,
    ) {
        Column(modifier = Modifier.fillMaxWidth().padding(1.dp), content = content)
    }
}

@Composable
private fun TabletCardDivider() {
    GroupedDivider(
        insetStart = 52.dp,
        insetEnd = 0.dp,
        thickness = 0.5.dp,
        color = SettingsTokens.tabletDividerColor(),
    )
}

@Composable
private fun TabletSettingsCardRow(
    title: String,
    description: String?,
    iconSpec: SettingsHubIconSpec,
    selected: Boolean,
    isSplitMode: Boolean,
    onClick: () -> Unit,
    isExternal: Boolean = false,
    testTag: String? = null,
) {
    val colors = Bayaan.colors
    // Only the split view's page rows say whether their page is the one on show.
    val isSelected = selected
    val selectionSemantics = if (isSplitMode && !isExternal) {
        Modifier.semantics { this.selected = isSelected }
    } else {
        Modifier
    }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(if (selected) SettingsTokens.selectedTileFill() else Color.Transparent)
            .clickable(role = Role.Button, onClick = onClick)
            .then(selectionSemantics)
            .let { base -> if (testTag != null) base.testTag(testTag) else base }
            .heightIn(min = 52.dp)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(28.dp)
                .clip(RoundedCornerShape(7.dp))
                .background(SettingsTokens.iconTileFill()),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = iconSpec.vector,
                contentDescription = null,
                tint = colors.text,
                modifier = Modifier.size(iconSpec.tabletSize),
            )
        }
        Spacer(Modifier.width(12.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = Bayaan.type.style(16f, FontWeight.Medium).withRnHeight(),
                color = colors.text,
            )
            if (!isSplitMode && !description.isNullOrBlank()) {
                Spacer(Modifier.height(2.dp))
                Text(
                    text = description,
                    style = Bayaan.type.style(13f, FontWeight.Normal).withRnHeight(),
                    color = colors.textSecondary,
                )
            }
        }
        if (isExternal) {
            Spacer(Modifier.width(8.dp))
            Icon(
                imageVector = SettingsVectors.ExternalLink,
                contentDescription = null,
                tint = colors.textSecondary,
                modifier = Modifier.size(14.dp),
            )
        } else if (!isSplitMode) {
            Spacer(Modifier.width(8.dp))
            Icon(
                imageVector = SettingsVectors.ChevronRight,
                contentDescription = null,
                tint = colors.textSecondary,
                modifier = Modifier.size(14.dp),
            )
        }
    }
}
