package com.bayaan.nativeapp.widget.libraryshelf

import android.content.Context
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import com.bayaan.nativeapp.widget.WidgetStorage

open class LibraryShelfReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = LibraryShelfWidget()

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        WidgetStorage.deleteConfigs(context, appWidgetIds)
    }
}
