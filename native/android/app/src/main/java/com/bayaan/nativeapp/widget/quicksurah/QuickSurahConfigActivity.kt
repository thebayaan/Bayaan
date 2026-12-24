package com.bayaan.nativeapp.widget.quicksurah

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
import com.bayaan.nativeapp.widget.CatalogReciter
import com.bayaan.nativeapp.widget.QuickSurahConfig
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
 * `APPWIDGET_CONFIGURE` activity for `QuickSurahWidget`.
 * Configures up to 4 quick-play surahs (defaults `[18, 36, 67, 56]` from Rust) + optional reciter,
 * persisting JSON under `bayaan_widgets` key `config.<appWidgetId>`.
 */
class QuickSurahConfigActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val appWidgetId = WidgetConfigHelper.begin(this) ?: return
        val initialConfig = WidgetConfigJson.decodeQuickSurah(WidgetStorage.readConfigJson(this, appWidgetId))
        val initialSurahs = WidgetEngineGateway.cachedSurahs()
        val initialReciters = WidgetWireModels.decodeCatalog(WidgetStorage.readCatalogJson(this))?.reciters.orEmpty()

        setContent {
            var surahs by remember { mutableStateOf(initialSurahs) }
            var reciters by remember { mutableStateOf(initialReciters) }

            LaunchedEffect(Unit) {
                val refreshed = withContext(Dispatchers.IO) {
                    WidgetEngineGateway.refreshSnapshotFromEngine(applicationContext)
                    val loadedSurahs = WidgetEngineGateway.allSurahs(applicationContext)
                    val loadedReciters = WidgetWireModels.decodeCatalog(
                        WidgetStorage.readCatalogJson(applicationContext),
                    )?.reciters.orEmpty()
                    loadedSurahs to loadedReciters
                }
                if (refreshed.first.isNotEmpty()) surahs = refreshed.first
                if (refreshed.second.isNotEmpty()) reciters = refreshed.second
            }

            BayaanWidgetConfigTheme {
                QuickSurahConfigContent(
                    initialConfig = initialConfig,
                    surahs = surahs,
                    reciters = reciters,
                    onSave = { updated ->
                        WidgetConfigHelper.save(
                            activity = this,
                            appWidgetId = appWidgetId,
                            configJson = WidgetConfigJson.encode(updated),
                            widget = QuickSurahWidget(),
                        )
                    },
                    onCancel = { finish() },
                )
            }
        }
    }
}

private sealed interface QuickSurahStep {
    data object Menu : QuickSurahStep
    data class PickSurah(val slotIndex: Int) : QuickSurahStep
    data object PickReciter : QuickSurahStep
}

private val QuickSurahConfigSaver = Saver<QuickSurahConfig, String>(
    save = { WidgetConfigJson.encode(it) },
    restore = { WidgetConfigJson.decodeQuickSurah(it) },
)

private const val SAVED_STEP_MENU = -1
private const val SAVED_STEP_RECITER = -2

private val QuickSurahStepSaver = Saver<QuickSurahStep, Int>(
    save = { step ->
        when (step) {
            QuickSurahStep.Menu -> SAVED_STEP_MENU
            QuickSurahStep.PickReciter -> SAVED_STEP_RECITER
            is QuickSurahStep.PickSurah -> step.slotIndex
        }
    },
    restore = { saved ->
        when (saved) {
            SAVED_STEP_MENU -> QuickSurahStep.Menu
            SAVED_STEP_RECITER -> QuickSurahStep.PickReciter
            else -> QuickSurahStep.PickSurah(saved)
        }
    },
)

@Composable
fun QuickSurahConfigContent(
    initialConfig: QuickSurahConfig,
    surahs: List<WidgetSurahInfo>,
    reciters: List<CatalogReciter>,
    doneLabel: String? = null,
    cancelLabel: String? = null,
    showScrim: Boolean = true,
    onSave: (QuickSurahConfig) -> Unit,
    onCancel: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val isArabicLocale = strings.language == LanguageCode.AR
    val resolvedDone = doneLabel ?: strings.get("common:actions.done", fallback = "Done")
    val resolvedCancel = cancelLabel ?: strings.get("common:actions.cancel", fallback = "Cancel")
    val defaultReciterLabel = widgetString(R.string.bayaan_widget_config_default_reciter)
    val reciterFieldLabel = strings.get("common:terms.reciter", fallback = "Reciter")
    val title = widgetString(R.string.bayaan_widget_quick_surah_label)
    val subtitle = widgetString(R.string.bayaan_widget_config_quick_surah_subtitle)

    var config by rememberSaveable(initialConfig, stateSaver = QuickSurahConfigSaver) { mutableStateOf(initialConfig) }
    var step by rememberSaveable(stateSaver = QuickSurahStepSaver) { mutableStateOf<QuickSurahStep>(QuickSurahStep.Menu) }

    BackHandler(enabled = step != QuickSurahStep.Menu) {
        step = QuickSurahStep.Menu
    }

    fun slotLabel(slotIndex: Int): String = strings.format(
        key = "common:labels.surahNumber",
        params = mapOf("number" to strings.formatNumber(slotIndex + 1)),
        fallback = "Surah ${slotIndex + 1}",
    )

    fun surahLabel(id: Int): String = surahs.firstOrNull { it.id == id }?.let { s ->
        val display = if (isArabicLocale && s.nameArabic.isNotBlank()) s.nameArabic else s.name
        "${strings.formatNumber(s.id)}. $display"
    } ?: strings.formatNumber(id)

    fun reciterLabel(): String =
        reciters.firstOrNull { it.id == config.reciterId }?.name ?: defaultReciterLabel

    when (val current = step) {
        QuickSurahStep.Menu -> WidgetConfigDialogSurface(
            title = title,
            subtitle = subtitle,
            doneLabel = resolvedDone,
            cancelLabel = resolvedCancel,
            onDone = { onSave(config) },
            onCancel = onCancel,
            showScrim = showScrim,
        ) {
            Column(modifier = Modifier.fillMaxWidth()) {
                config.surahIds.forEachIndexed { index, surahId ->
                    WidgetConfigMenuRow(
                        label = slotLabel(index),
                        value = surahLabel(surahId),
                        onClick = { step = QuickSurahStep.PickSurah(index) },
                    )
                    HorizontalDivider(color = Bayaan.colors.text(0.08f), thickness = 0.5.dp)
                }
                WidgetConfigMenuRow(
                    label = reciterFieldLabel,
                    value = reciterLabel(),
                    onClick = { step = QuickSurahStep.PickReciter },
                )
            }
        }

        is QuickSurahStep.PickSurah -> WidgetConfigDialogSurface(
            title = slotLabel(current.slotIndex),
            showBack = true,
            onBack = { step = QuickSurahStep.Menu },
            doneLabel = null,
            cancelLabel = resolvedCancel,
            onCancel = { step = QuickSurahStep.Menu },
            showScrim = showScrim,
        ) {
            val selectedId = config.surahIds.getOrNull(current.slotIndex)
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
                selectedIndex = surahs.indexOfFirst { it.id == selectedId }.takeIf { it >= 0 },
                onSelect = { idx ->
                    val chosen = surahs[idx]
                    val next = config.surahIds.toMutableList().apply { this[current.slotIndex] = chosen.id }
                    config = config.copy(surahIds = next)
                    step = QuickSurahStep.Menu
                },
            )
        }

        QuickSurahStep.PickReciter -> WidgetConfigDialogSurface(
            title = reciterFieldLabel,
            showBack = true,
            onBack = { step = QuickSurahStep.Menu },
            doneLabel = null,
            cancelLabel = resolvedCancel,
            onCancel = { step = QuickSurahStep.Menu },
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
                    step = QuickSurahStep.Menu
                },
            )
        }
    }
}
