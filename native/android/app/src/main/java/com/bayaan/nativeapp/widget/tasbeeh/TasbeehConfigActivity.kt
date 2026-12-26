package com.bayaan.nativeapp.widget.tasbeeh

import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDirection
import com.bayaan.nativeapp.R
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.widget.AppBrand
import com.bayaan.nativeapp.widget.CatalogDhikr
import com.bayaan.nativeapp.widget.TasbeehConfig
import com.bayaan.nativeapp.widget.WidgetConfigJson
import com.bayaan.nativeapp.widget.WidgetDhikrText
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetStorage
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.ui.BayaanWidgetConfigTheme
import com.bayaan.nativeapp.widget.ui.WidgetConfigDialogSurface
import com.bayaan.nativeapp.widget.ui.WidgetConfigHelper
import com.bayaan.nativeapp.widget.ui.WidgetConfigOption
import com.bayaan.nativeapp.widget.ui.WidgetConfigOptionList
import com.bayaan.nativeapp.widget.ui.widgetString
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

/**
 * `APPWIDGET_CONFIGURE` activity for `TasbeehWidget`.
 * Picks any dhikr from Rust's filtered Tasbeeh catalog (default `"91"`) and persists
 * JSON under `bayaan_widgets` key `config.<appWidgetId>`.
 */
class TasbeehConfigActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val appWidgetId = WidgetConfigHelper.begin(this) ?: return
        val currentConfig = WidgetConfigJson.decodeTasbeeh(WidgetStorage.readConfigJson(this, appWidgetId))
        val initialAdhkar = WidgetWireModels.decodeCatalog(WidgetStorage.readCatalogJson(this))?.adhkar.orEmpty()

        setContent {
            var adhkar by remember { mutableStateOf(initialAdhkar) }

            LaunchedEffect(Unit) {
                val refreshed = withContext(Dispatchers.IO) {
                    WidgetEngineGateway.refreshSnapshotFromEngine(applicationContext)
                    WidgetWireModels.decodeCatalog(
                        WidgetStorage.readCatalogJson(applicationContext),
                    )?.adhkar.orEmpty()
                }
                if (refreshed.isNotEmpty()) {
                    adhkar = refreshed
                } else if (adhkar.isEmpty()) {
                    Toast.makeText(
                        this@TasbeehConfigActivity,
                        WidgetConfigHelper.widgetString(
                            this@TasbeehConfigActivity,
                            R.string.bayaan_widget_config_open_app_adhkar,
                            AppBrand.name(this@TasbeehConfigActivity),
                        ),
                        Toast.LENGTH_LONG,
                    ).show()
                    WidgetConfigHelper.save(
                        activity = this@TasbeehConfigActivity,
                        appWidgetId = appWidgetId,
                        configJson = WidgetConfigJson.encode(TasbeehConfig(WidgetConfigJson.DEFAULT_DHIKR_ID)),
                        widget = TasbeehWidget(),
                    )
                }
            }

            BayaanWidgetConfigTheme {
                TasbeehConfigContent(
                    initialConfig = currentConfig,
                    adhkar = adhkar,
                    onPick = { updated ->
                        WidgetConfigHelper.save(
                            activity = this,
                            appWidgetId = appWidgetId,
                            configJson = WidgetConfigJson.encode(updated),
                            widget = TasbeehWidget(),
                        )
                    },
                    onCancel = { finish() },
                )
            }
        }
    }
}

@Composable
fun TasbeehConfigContent(
    initialConfig: TasbeehConfig,
    adhkar: List<CatalogDhikr>,
    cancelLabel: String? = null,
    showScrim: Boolean = true,
    onPick: (TasbeehConfig) -> Unit,
    onCancel: () -> Unit,
) {
    val context = LocalContext.current
    val strings = LocalBayaanStrings.current
    val isArabicLocale = strings.language == LanguageCode.AR
    val resolvedCancel = cancelLabel ?: strings.get("common:actions.cancel", fallback = "Cancel")
    val title = widgetString(R.string.bayaan_widget_tasbeeh_label)
    val subtitle = widgetString(R.string.bayaan_widget_config_tasbeeh_subtitle)

    val dhikrFontFamily = remember(context) {
        val extracted = File(context.filesDir, "bayaan_data/fonts/ScheherazadeNew-Regular.ttf")
        when {
            extracted.isFile && extracted.length() > 0L ->
                runCatching { FontFamily(Font(extracted, FontWeight.Normal)) }.getOrNull()
            else -> runCatching {
                context.assets.open("fonts/ScheherazadeNew-Regular.ttf").close()
                FontFamily(Font("fonts/ScheherazadeNew-Regular.ttf", context.assets, FontWeight.Normal))
            }.getOrNull()
        }
    }
    val selectedIdx = adhkar.indexOfFirst { it.id == initialConfig.dhikrId }.takeIf { it >= 0 }

    WidgetConfigDialogSurface(
        title = title,
        subtitle = subtitle,
        doneLabel = null,
        cancelLabel = resolvedCancel,
        onCancel = onCancel,
        showScrim = showScrim,
    ) {
        WidgetConfigOptionList(
            items = adhkar.map { d ->
                val cleanArabic = WidgetDhikrText.tasbeehDisplayText(d.arabic)
                val detail: String
                val secondaryDir: TextDirection
                if (isArabicLocale) {
                    detail = strings.plural(
                        key = "player:adhkar.reciteTimes",
                        count = d.repeatCount.toLong(),
                        fallback = "${strings.formatNumber(d.repeatCount)}×",
                    )
                    secondaryDir = TextDirection.Rtl
                } else {
                    val cleanTranslation = WidgetDhikrText.tasbeehTranslation(d.translation)
                    detail = listOfNotNull("${d.repeatCount}×", cleanTranslation).joinToString(" · ")
                    secondaryDir = TextDirection.Ltr
                }
                WidgetConfigOption(
                    primary = cleanArabic,
                    secondary = detail,
                    isArabic = true,
                    secondaryTextDirection = secondaryDir,
                )
            },
            selectedIndex = selectedIdx,
            onSelect = { idx -> onPick(TasbeehConfig(adhkar[idx].id)) },
            arabicFontFamily = dhikrFontFamily,
        )
    }
}
