package com.bayaan.nativeapp.widget.ui

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import androidx.annotation.StringRes
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.appwidget.GlanceAppWidget
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import com.bayaan.nativeapp.widget.BayaanWidgetSyncManager
import com.bayaan.nativeapp.widget.WidgetEngineLocator
import com.bayaan.nativeapp.widget.WidgetStorage
import java.io.File
import java.util.Locale

/**
 * Shared Android `APPWIDGET_CONFIGURE` lifecycle helper and Material 3 Compose
 * monochrome configuration dialog surfaces styled strictly with Bayaan's bundled
 * `Manrope` / `IBMPlexSansArabic` typography (zero Material You dynamic tint bleed).
 */
object WidgetConfigHelper {
    /**
     * Reads `EXTRA_APPWIDGET_ID`, sets default `RESULT_CANCELED`, and finishes on invalid ID.
     * Returns the valid `appWidgetId`, or `null` when finishing immediately.
     */
    fun begin(activity: Activity): Int? {
        val appWidgetId = activity.intent?.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        activity.setResult(Activity.RESULT_CANCELED, resultIntent(appWidgetId))
        if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            activity.finish()
            return null
        }
        return appWidgetId
    }

    /** Persists `config.<appWidgetId>` to `bayaan_widgets`, pushes Glance state via structured process scope, and finishes `RESULT_OK`. */
    fun save(
        activity: Activity,
        appWidgetId: Int,
        configJson: String,
        widget: GlanceAppWidget,
    ) {
        WidgetStorage.writeConfig(activity, appWidgetId, configJson)
        activity.setResult(Activity.RESULT_OK, resultIntent(appWidgetId))
        BayaanWidgetSyncManager.pushWidgetAsync(activity.applicationContext, widget)
        activity.finish()
    }

    fun resultIntent(appWidgetId: Int): Intent =
        Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)

    /** Resolves a `widget_strings.xml` resource using the app's active language without blocking SQLite I/O. */
    fun widgetString(context: Context, @StringRes resId: Int, vararg formatArgs: Any): String {
        val app = (context.applicationContext as? BayaanApplication)?.takeIf { it.startupError == null }
        val lang = app?.localizationController?.activeLanguage?.value ?: LanguageCode.EN
        val localizedContext = runCatching {
            val config = Configuration(context.resources.configuration).apply {
                setLocale(Locale.forLanguageTag(lang.bcp47))
            }
            context.createConfigurationContext(config)
        }.getOrDefault(context)
        return if (formatArgs.isEmpty()) {
            localizedContext.resources.getString(resId)
        } else {
            localizedContext.resources.getString(resId, *formatArgs)
        }
    }

    /** Resolves verified Rust i18n label or returns the exact `origin/develop` English fallback. */
    fun localizedLabel(context: Context, key: String, fallback: String): String {
        val app = (context.applicationContext as? BayaanApplication)?.takeIf { it.startupError == null }
        app?.localizationController?.strings?.value?.let { strings ->
            return strings.get(key, fallback = fallback)
        }
        val engine = WidgetEngineLocator.engineOrNull(context) ?: return fallback
        val translated = runCatching { engine.translate(key) }.getOrNull()
        return if (!translated.isNullOrBlank() && translated != key) translated else fallback
    }
}

/** Resolves an Android `widget_strings.xml` resource strictly for the active [LocalBayaanStrings] locale. */
@Composable
fun widgetString(@StringRes resId: Int, vararg formatArgs: Any): String {
    val context = LocalContext.current
    val baseConfig = LocalConfiguration.current
    val lang = LocalBayaanStrings.current.language
    val localizedContext = remember(context, baseConfig, lang) {
        runCatching {
            val config = Configuration(baseConfig).apply {
                setLocale(Locale.forLanguageTag(lang.bcp47))
            }
            context.createConfigurationContext(config)
        }.getOrDefault(context)
    }
    return if (formatArgs.isEmpty()) {
        localizedContext.resources.getString(resId)
    } else {
        localizedContext.resources.getString(resId, *formatArgs)
    }
}

/** Wraps widget configuration Composables in Bayaan's real bundled theme & font stack. */
@Composable
fun BayaanWidgetConfigTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    content: @Composable () -> Unit,
) {
    val context = LocalContext.current
    val app = (context.applicationContext as? BayaanApplication)?.takeIf { it.startupError == null }
    val engine = remember(context) { WidgetEngineLocator.engineOrNull(context) }
    val language = remember(engine, app) {
        app?.localizationController?.activeLanguage?.value
            ?: when (runCatching { engine?.getAppSettings()?.language }.getOrNull()) {
                FfiLanguageCode.AR -> LanguageCode.AR
                else -> LanguageCode.EN
            }
    }
    val catalog = remember(engine, app) {
        app?.readingThemeCatalog?.value?.takeIf { it.all.isNotEmpty() }
            ?: engine?.let { eng ->
                runCatching { ReadingThemeCatalog.fromFfi(eng.getReadingThemes()) }.getOrNull()
            }
            ?: ReadingThemeCatalog.Empty
    }
    val readingTheme = if (darkTheme) catalog.defaultDark else catalog.defaultLight
    val fontProvider = remember(context, app) {
        app?.localeFontProvider ?: LocaleFontProvider(
            fontsDir = File(context.filesDir, "bayaan_data/fonts"),
            assetManager = context.assets,
        )
    }
    val i18n = remember(engine, app, language) {
        app?.localizationController ?: engine?.let { eng ->
            BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { eng },
                initialLanguage = language,
            )
        }
    }

    if (i18n != null) {
        BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
            BayaanTheme(
                readingTheme = readingTheme,
                language = language,
                themeCatalog = catalog,
            ) {
                content()
            }
        }
    } else {
        BayaanTheme(
            readingTheme = readingTheme,
            language = language,
            themeCatalog = catalog,
            fontFamily = fontProvider.uiFontFamilyFor(language),
        ) {
            content()
        }
    }
}

/** Centered Material 3 card container for all 5 Android `APPWIDGET_CONFIGURE` screens. */
@Composable
fun WidgetConfigDialogSurface(
    title: String,
    subtitle: String? = null,
    showBack: Boolean = false,
    onBack: (() -> Unit)? = null,
    doneLabel: String? = null,
    cancelLabel: String? = null,
    onDone: (() -> Unit)? = null,
    onCancel: () -> Unit,
    showScrim: Boolean = true,
    scrimColor: Color? = null,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val resolvedCancel = cancelLabel ?: strings.get("common:actions.cancel", fallback = "Cancel")
    val resolvedDone = doneLabel ?: if (onDone != null) strings.get("common:actions.done", fallback = "Done") else null
    val backContentDescription = strings.get("common:actions.back", fallback = "Back")

    val cardContent: @Composable () -> Unit = {
        Surface(
            modifier = Modifier
                .widthIn(max = 520.dp)
                .fillMaxWidth()
                .heightIn(max = 680.dp),
            shape = RoundedCornerShape(24.dp),
            color = colors.background,
            tonalElevation = 0.dp,
            shadowElevation = if (showScrim) 12.dp else 6.dp,
            border = BorderStroke(1.dp, colors.text(0.12f)),
        ) {
            Column(modifier = Modifier.fillMaxWidth()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = if (showBack) 8.dp else 20.dp, end = 20.dp, top = 16.dp, bottom = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (showBack && onBack != null) {
                        IconButton(onClick = onBack) {
                            Icon(
                                imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                                contentDescription = backContentDescription,
                                tint = colors.text,
                            )
                        }
                    }
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = title,
                            style = Bayaan.type.style(18f, FontWeight.Bold),
                            color = colors.text,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (!subtitle.isNullOrBlank()) {
                            Spacer(Modifier.height(2.dp))
                            Text(
                                text = subtitle,
                                style = Bayaan.type.style(12f, FontWeight.Medium),
                                color = colors.textSecondary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
                HorizontalDivider(color = colors.text(0.10f), thickness = 1.dp)
                Box(modifier = Modifier.weight(1f, fill = false).fillMaxWidth()) {
                    content()
                }
                HorizontalDivider(color = colors.text(0.10f), thickness = 1.dp)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 12.dp),
                    horizontalArrangement = Arrangement.End,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    TextButton(onClick = onCancel) {
                        Text(
                            text = resolvedCancel,
                            style = Bayaan.type.style(14f, FontWeight.SemiBold),
                            color = colors.textSecondary,
                        )
                    }
                    if (resolvedDone != null && onDone != null) {
                        Spacer(Modifier.width(8.dp))
                        Button(
                            onClick = onDone,
                            shape = RoundedCornerShape(14.dp),
                            colors = ButtonDefaults.buttonColors(
                                containerColor = colors.text,
                                contentColor = colors.background,
                            ),
                        ) {
                            Text(
                                text = resolvedDone,
                                style = Bayaan.type.style(14f, FontWeight.Bold),
                            )
                        }
                    }
                }
            }
        }
    }

    if (showScrim) {
        val resolvedScrim = scrimColor ?: Color.Black.copy(alpha = if (colors.isDark) 0.65f else 0.45f)
        Box(
            modifier = modifier
                .fillMaxSize()
                .background(resolvedScrim)
                .padding(horizontal = 20.dp, vertical = 28.dp),
            contentAlignment = Alignment.Center,
        ) {
            cardContent()
        }
    } else {
        Box(
            modifier = modifier.fillMaxWidth(),
            contentAlignment = Alignment.Center,
        ) {
            cardContent()
        }
    }
}

/** Key-value menu row inside multi-field widget config activities (`QuickSurah`, `Bedtime`). */
@Composable
fun WidgetConfigMenuRow(
    label: String,
    value: String,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 20.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = label,
                style = Bayaan.type.style(12f, FontWeight.Medium),
                color = colors.textSecondary,
                maxLines = 1,
            )
            Spacer(Modifier.height(2.dp))
            Text(
                text = value,
                style = Bayaan.type.style(15f, FontWeight.SemiBold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Icon(
            imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
            contentDescription = null,
            tint = colors.textSecondary,
            modifier = Modifier.size(20.dp),
        )
    }
}

/** Single-select option row used by all 5 widget config pickers. */
@Composable
fun WidgetConfigOptionList(
    items: List<WidgetConfigOption>,
    selectedIndex: Int?,
    onSelect: (Int) -> Unit,
    arabicFontFamily: FontFamily? = null,
) {
    val colors = Bayaan.colors
    LazyColumn(
        modifier = Modifier.fillMaxWidth(),
        contentPadding = PaddingValues(0.dp),
    ) {
        itemsIndexed(items) { index, item ->
            val selected = selectedIndex == index
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 52.dp)
                    .background(if (selected) colors.text(0.06f) else Color.Transparent)
                    .selectable(
                        selected = selected,
                        role = Role.RadioButton,
                        onClick = { onSelect(index) },
                    )
                    .padding(horizontal = 20.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = item.primary,
                        style = if (item.isArabic && arabicFontFamily != null) {
                            Bayaan.type.style(17f, FontWeight.Normal).copy(
                                fontFamily = arabicFontFamily,
                                letterSpacing = 0.sp,
                                textDirection = TextDirection.Rtl,
                            )
                        } else if (item.isArabic) {
                            Bayaan.type.style(16f, if (selected) FontWeight.Bold else FontWeight.Medium).copy(
                                letterSpacing = 0.sp,
                                textDirection = TextDirection.Rtl,
                            )
                        } else {
                            Bayaan.type.style(15f, if (selected) FontWeight.Bold else FontWeight.Medium)
                        },
                        color = colors.text,
                        maxLines = if (item.isArabic) 2 else 1,
                        overflow = TextOverflow.Ellipsis,
                        // Physical right alignment for Arabic guarantees RTL & LTR correctness alike.
                        textAlign = if (item.isArabic) TextAlign.Right else TextAlign.Start,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    if (!item.secondary.isNullOrBlank()) {
                        Spacer(Modifier.height(2.dp))
                        val baseSecondary = Bayaan.type.style(12f, FontWeight.Normal)
                        val secondaryStyle = if (item.secondaryTextDirection != null) {
                            baseSecondary.copy(textDirection = item.secondaryTextDirection)
                        } else {
                            baseSecondary
                        }
                        Text(
                            text = item.secondary,
                            style = secondaryStyle,
                            color = colors.textSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            textAlign = when (item.secondaryTextDirection) {
                                TextDirection.Ltr -> TextAlign.Left
                                TextDirection.Rtl -> TextAlign.Right
                                else -> TextAlign.Start
                            },
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }
                }
                if (selected) {
                    Spacer(Modifier.width(12.dp))
                    Box(
                        modifier = Modifier
                            .size(24.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .background(colors.text),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(
                            imageVector = Icons.Filled.Check,
                            contentDescription = null,
                            tint = colors.background,
                            modifier = Modifier.size(15.dp),
                        )
                    }
                }
            }
            if (index < items.lastIndex) {
                HorizontalDivider(
                    color = colors.text(0.08f),
                    thickness = 0.5.dp,
                )
            }
        }
    }
}

data class WidgetConfigOption(
    val primary: String,
    val secondary: String? = null,
    val isArabic: Boolean = false,
    val secondaryTextDirection: TextDirection? = null,
)
