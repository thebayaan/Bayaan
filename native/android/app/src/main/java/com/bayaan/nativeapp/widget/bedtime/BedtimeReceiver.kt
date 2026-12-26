package com.bayaan.nativeapp.widget.bedtime

import android.content.Context
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import com.bayaan.nativeapp.widget.WidgetStorage

open class BedtimeReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = BedtimeWidget()

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        WidgetStorage.deleteConfigs(context, appWidgetIds)
    }
}
