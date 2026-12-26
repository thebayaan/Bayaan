package com.bayaan.nativeapp.widget.quicksurah

import android.content.Context
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import com.bayaan.nativeapp.widget.WidgetStorage

open class QuickSurahReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = QuickSurahWidget()

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        WidgetStorage.deleteConfigs(context, appWidgetIds)
    }
}
