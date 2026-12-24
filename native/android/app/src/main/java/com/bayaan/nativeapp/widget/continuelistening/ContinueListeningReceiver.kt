package com.bayaan.nativeapp.widget.continuelistening

import android.appwidget.AppWidgetManager
import android.content.Context
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import com.bayaan.nativeapp.widget.WidgetStorage

open class ContinueListeningReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = ContinueListeningWidget()

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        super.onUpdate(context, appWidgetManager, appWidgetIds)
        runCatching {
            ContinueListeningWidget.syncTrackEndRefresh(
                context = context,
                json = WidgetStorage.readSnapshotJson(context),
                overrideJson = WidgetStorage.readPlaybackOverrideJson(context),
            )
        }
    }
}
