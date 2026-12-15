package com.bayaan.nativeapp.widget

import android.content.Context
import androidx.datastore.preferences.core.MutablePreferences
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.glance.GlanceId
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.state.updateAppWidgetState

/** Immutable stored inputs from which every Android Glance AppWidget composes. */
data class WidgetInputs(
    val snapshotJson: String?,
    val catalogJson: String?,
    val configJson: String?,
    val pendingTasbeehJson: String?,
    val pushedAt: Long? = null,
    val contentJson: String? = null,
    val situationalJson: String? = null,
)

/**
 * Copies Rust-generated widget JSON payloads from [WidgetStorage] into each Glance
 * instance's `PreferencesGlanceStateDefinition` so active Glance sessions recompose
 * deterministically on every update.
 */
object GlanceState {
    private val SNAPSHOT = stringPreferencesKey("snapshot")
    private val CATALOG = stringPreferencesKey("catalog")
    private val CONFIG = stringPreferencesKey("config")
    private val PENDING_TASBEEH = stringPreferencesKey("pendingTasbeeh")
    private val CONTENT = stringPreferencesKey("content")
    private val SITUATIONAL = stringPreferencesKey("situational")
    private val PUSHED_AT = longPreferencesKey("pushedAt")

    fun appWidgetId(context: Context, id: GlanceId): Int =
        GlanceAppWidgetManager(context).getAppWidgetId(id)

    fun stored(context: Context, appWidgetId: Int): WidgetInputs = WidgetInputs(
        snapshotJson = WidgetStorage.readSnapshotJson(context),
        catalogJson = WidgetStorage.readCatalogJson(context),
        configJson = WidgetStorage.readConfigJson(context, appWidgetId),
        pendingTasbeehJson = WidgetStorage.readPendingTasbeehJson(context),
        contentJson = WidgetStorage.readContentJson(context),
        situationalJson = WidgetStorage.readSituationalJson(context),
    )

    /** Returns pushed Glance state after first push, else stored fallback. */
    fun current(prefs: Preferences, fallback: WidgetInputs): WidgetInputs =
        if (prefs[PUSHED_AT] == null) {
            fallback
        } else {
            WidgetInputs(
                snapshotJson = prefs[SNAPSHOT],
                catalogJson = prefs[CATALOG],
                configJson = prefs[CONFIG],
                pendingTasbeehJson = prefs[PENDING_TASBEEH],
                pushedAt = prefs[PUSHED_AT],
                contentJson = prefs[CONTENT],
                situationalJson = prefs[SITUATIONAL],
            )
        }

    suspend fun push(context: Context, widget: GlanceAppWidget) {
        val manager = GlanceAppWidgetManager(context)
        for (id in manager.getGlanceIds(widget.javaClass)) {
            val inputs = stored(context, manager.getAppWidgetId(id))
            updateAppWidgetState(context, id) { prefs ->
                put(prefs, SNAPSHOT, inputs.snapshotJson)
                put(prefs, CATALOG, inputs.catalogJson)
                put(prefs, CONFIG, inputs.configJson)
                put(prefs, PENDING_TASBEEH, inputs.pendingTasbeehJson)
                put(prefs, CONTENT, inputs.contentJson)
                put(prefs, SITUATIONAL, inputs.situationalJson)
                prefs[PUSHED_AT] = System.currentTimeMillis()
            }
            widget.update(context, id)
        }
    }

    private fun put(prefs: MutablePreferences, key: Preferences.Key<String>, value: String?) {
        if (value != null) prefs[key] = value else prefs.remove(key)
    }
}
