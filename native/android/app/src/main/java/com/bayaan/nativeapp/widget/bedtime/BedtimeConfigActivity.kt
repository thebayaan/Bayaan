package com.bayaan.nativeapp.widget.bedtime

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.HorizontalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.R
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.widget.BedtimeConfig
import com.bayaan.nativeapp.widget.CatalogReciter
import com.bayaan.nativeapp.widget.WidgetConfigJson
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetStorage
import com.bayaan.nativeapp.widget.WidgetSurahInfo
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.ui.BayaanWidgetConfigTheme
import com.bayaan.nativeapp.widget.ui.WidgetConfigDialogSurface
import com.bayaan.nativeapp.widget.ui.WidgetConfigHelper
import com.bayaan.nativeapp.widget.ui.WidgetConfigMenuRow
import com.bayaan.nativeapp.widget.ui.WidgetConfigOption
import com.bayaan.nativeapp.widget.ui.WidgetConfigOptionList
import com.bayaan.nativeapp.widget.ui.widgetString
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * `APPWIDGET_CONFIGURE` activity for `BedtimeWidget`.
 * Configures Surah (default 67 Al-Mulk), Reciter, Sleep timer minutes (`15, 30, 45, 60`),
 * and optional Ambient sound (`Off` or 7 bundled soundscapes), persisting under `config.<appWidgetId>`.
 */
class BedtimeConfigActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val appWidgetId = WidgetConfigHelper.begin(this) ?: return
        val initialConfig = WidgetConfigJson.decodeBedtime(WidgetStorage.readConfigJson(this, appWidgetId))
        val initialCatalog = WidgetWireModels.decodeCatalog(WidgetStorage.readCatalogJson(this))
        val initialSurahs = WidgetEngineGateway.cachedSurahs()
        val initialReciters = initialCatalog?.reciters.orEmpty()
        val initialMinutes = initialCatalog?.sleepMinuteOptions ?: WidgetConfigJson.BEDTIME_MINUTES
        val initialAmbients = initialCatalog?.ambientOptions ?: WidgetConfigJson.AMBIENT_SOUNDS

        setContent {
            var surahs by remember { mutableStateOf(initialSurahs) }
            var reciters by remember { mutableStateOf(initialReciters) }
            var minuteOptions by remember { mutableStateOf(initialMinutes) }
            var ambientOptions by remember { mutableStateOf(initialAmbients) }

            LaunchedEffect(Unit) {
                val refreshed = withContext(Dispatchers.IO) {
                    WidgetEngineGateway.refreshSnapshotFromEngine(applicationContext)
                    val loadedSurahs = WidgetEngineGateway.allSurahs(applicationContext)
                    val loadedCatalog = WidgetWireModels.decodeCatalog(
                        WidgetStorage.readCatalogJson(applicationContext),
                    )
                    loadedSurahs to loadedCatalog
                }
                if (refreshed.first.isNotEmpty()) surahs = refreshed.first
                refreshed.second?.let { cat ->
                    if (cat.reciters.isNotEmpty()) reciters = cat.reciters
                    if (cat.sleepMinuteOptions.isNotEmpty()) minuteOptions = cat.sleepMinuteOptions
                    if (cat.ambientOptions.isNotEmpty()) ambientOptions = cat.ambientOptions
                }
            }

            BayaanWidgetConfigTheme {
                BedtimeConfigContent(
                    initialConfig = initialConfig,
                    surahs = surahs,
                    reciters = reciters,
                    minuteOptions = minuteOptions,
                    ambientOptions = ambientOptions,
                    onSave = { updated ->
                        WidgetConfigHelper.save(
                            activity = this,
                            appWidgetId = appWidgetId,
                            configJson = WidgetConfigJson.encode(updated),
                            widget = BedtimeWidget(),
                        )
                    },
                    onCancel = { finish() },
                )
            }
        }
    }
}

private enum class BedtimeStep { MENU, SURAH, RECITER, MINUTES, AMBIENT }

private val BedtimeConfigSaver = Saver<BedtimeConfig, String>(
    save = { WidgetConfigJson.encode(it) },
    restore = { WidgetConfigJson.decodeBedtime(it) },
)

@Composable
fun BedtimeConfigContent(
    initialConfig: BedtimeConfig,
    surahs: List<WidgetSurahInfo>,
    reciters: List<CatalogReciter>,
    minuteOptions: List<Int> = WidgetConfigJson.BEDTIME_MINUTES,
    ambientOptions: List<String> = WidgetConfigJson.AMBIENT_SOUNDS,
    doneLabel: String? = null,
    cancelLabel: String? = null,
    showScrim: Boolean = true,
    onSave: (BedtimeConfig) -> Unit,
    onCancel: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val isArabicLocale = strings.language == LanguageCode.AR
    val resolvedDone = doneLabel ?: strings.get("common:actions.done", fallback = "Done")
    val resolvedCancel = cancelLabel ?: strings.get("common:actions.cancel", fallback = "Cancel")
    val title = widgetString(R.string.bayaan_widget_bedtime_label)
    val subtitle = widgetString(R.string.bayaan_widget_config_bedtime_subtitle)
    val surahFieldLabel = strings.get("common:terms.surah", fallback = "Surah")
    val reciterFieldLabel = strings.get("common:terms.reciter", fallback = "Reciter")
    val defaultReciterLabel = widgetString(R.string.bayaan_widget_config_default_reciter)
    val sleepTimerLabel = strings.get("sheets:sleepTimer.title", fallback = "Sleep timer")
    val ambientFieldLabel = strings.get("sheets:ambient.title", fallback = "Ambient sound")
    val ambientOffLabel = strings.get("sheets:ambient.none", fallback = "Off")

    var config by rememberSaveable(initialConfig, stateSaver = BedtimeConfigSaver) { mutableStateOf(initialConfig) }
    var step by rememberSaveable { mutableStateOf(BedtimeStep.MENU) }

    BackHandler(enabled = step != BedtimeStep.MENU) {
        step = BedtimeStep.MENU
    }

    fun formatMinutes(mins: Int): String = strings.plural(
        key = "sheets:sleepTimer.minutesOption",
        count = mins.toLong(),
        fallback = "$mins min",
    )

    fun formatAmbient(sound: String?): String = if (sound.isNullOrBlank() || sound.equals("off", ignoreCase = true)) {
        ambientOffLabel
    } else {
        strings.get("sheets:ambient.sounds.$sound", fallback = WidgetConfigJson.ambientLabel(sound))
    }

    val surahLabel = surahs.firstOrNull { it.id == config.surahId }?.let { s ->
        val display = if (isArabicLocale && s.nameArabic.isNotBlank()) s.nameArabic else s.name
        "${strings.formatNumber(s.id)}. $display"
    } ?: strings.formatNumber(config.surahId)
    val reciterLabel = reciters.firstOrNull { it.id == config.reciterId }?.name ?: defaultReciterLabel

    when (step) {
        BedtimeStep.MENU -> WidgetConfigDialogSurface(
            title = title,
            subtitle = subtitle,
            doneLabel = resolvedDone,
            cancelLabel = resolvedCancel,
            onDone = { onSave(config) },
            onCancel = onCancel,
            showScrim = showScrim,
        ) {
            Column(modifier = Modifier.fillMaxWidth()) {
                WidgetConfigMenuRow(
                    label = surahFieldLabel,
                    value = surahLabel,
                    onClick = { step = BedtimeStep.SURAH },
                )
                HorizontalDivider(color = Bayaan.colors.text(0.08f), thickness = 0.5.dp)
                WidgetConfigMenuRow(
                    label = reciterFieldLabel,
                    value = reciterLabel,
                    onClick = { step = BedtimeStep.RECITER },
                )
                HorizontalDivider(color = Bayaan.colors.text(0.08f), thickness = 0.5.dp)
                WidgetConfigMenuRow(
                    label = sleepTimerLabel,
                    value = formatMinutes(config.minutes),
                    onClick = { step = BedtimeStep.MINUTES },
                )
                HorizontalDivider(color = Bayaan.colors.text(0.08f), thickness = 0.5.dp)
                WidgetConfigMenuRow(
                    label = ambientFieldLabel,
                    value = formatAmbient(config.ambient),
                    onClick = { step = BedtimeStep.AMBIENT },
                )
            }
        }

        BedtimeStep.SURAH -> WidgetConfigDialogSurface(
            title = surahFieldLabel,
            showBack = true,
            onBack = { step = BedtimeStep.MENU },
            doneLabel = null,
            cancelLabel = resolvedCancel,
            onCancel = { step = BedtimeStep.MENU },
            showScrim = showScrim,
        ) {
            WidgetConfigOptionList(
                items = surahs.map { s ->
                    if (isArabicLocale && s.nameArabic.isNotBlank()) {
                        WidgetConfigOption(
                            primary = "${strings.formatNumber(s.id)}. ${s.nameArabic}",
                            isArabic = true,
                        )
                    } else {
                        WidgetConfigOption(
                            primary = "${strings.formatNumber(s.id)}. ${s.name}",
                            secondary = s.translatedName,
                        )
                    }
                },
                selectedIndex = surahs.indexOfFirst { it.id == config.surahId }.takeIf { it >= 0 },
                onSelect = { idx ->
                    config = config.copy(surahId = surahs[idx].id)
                    step = BedtimeStep.MENU
                },
            )
        }

        BedtimeStep.RECITER -> WidgetConfigDialogSurface(
            title = reciterFieldLabel,
            showBack = true,
            onBack = { step = BedtimeStep.MENU },
            doneLabel = null,
            cancelLabel = resolvedCancel,
            onCancel = { step = BedtimeStep.MENU },
            showScrim = showScrim,
        ) {
            val options = listOf(WidgetConfigOption(primary = defaultReciterLabel)) +
                reciters.map { WidgetConfigOption(primary = it.name) }
            val selectedIdx = if (config.reciterId == null) {
                0
            } else {
                val idx = reciters.indexOfFirst { it.id == config.reciterId }
                if (idx >= 0) idx + 1 else 0
            }
            WidgetConfigOptionList(
                items = options,
                selectedIndex = selectedIdx,
                onSelect = { idx ->
                    config = config.copy(reciterId = if (idx == 0) null else reciters[idx - 1].id)
                    step = BedtimeStep.MENU
                },
            )
        }

        BedtimeStep.MINUTES -> WidgetConfigDialogSurface(
            title = sleepTimerLabel,
            showBack = true,
            onBack = { step = BedtimeStep.MENU },
            doneLabel = null,
            cancelLabel = resolvedCancel,
            onCancel = { step = BedtimeStep.MENU },
            showScrim = showScrim,
        ) {
            WidgetConfigOptionList(
                items = minuteOptions.map { WidgetConfigOption(primary = formatMinutes(it)) },
                selectedIndex = minuteOptions.indexOf(config.minutes).takeIf { it >= 0 },
                onSelect = { idx ->
                    config = config.copy(minutes = minuteOptions[idx])
                    step = BedtimeStep.MENU
                },
            )
        }

        BedtimeStep.AMBIENT -> WidgetConfigDialogSurface(
            title = ambientFieldLabel,
            showBack = true,
            onBack = { step = BedtimeStep.MENU },
            doneLabel = null,
            cancelLabel = resolvedCancel,
            onCancel = { step = BedtimeStep.MENU },
            showScrim = showScrim,
        ) {
            val soundChoices = listOf<String?>(null) + ambientOptions
            WidgetConfigOptionList(
                items = soundChoices.map { WidgetConfigOption(primary = formatAmbient(it)) },
                selectedIndex = soundChoices.indexOf(config.ambient).takeIf { it >= 0 } ?: 0,
                onSelect = { idx ->
                    config = config.copy(ambient = soundChoices[idx])
                    step = BedtimeStep.MENU
                },
            )
        }
    }
}
