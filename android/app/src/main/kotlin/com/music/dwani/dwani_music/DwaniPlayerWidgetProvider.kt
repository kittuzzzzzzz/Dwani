package com.music.dwani.dwani_music

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent

class DwaniPlayerWidgetProvider : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action != null && DwaniWidgetBridge.dispatchWidgetBroadcast(context, action)) {
            return
        }
        super.onReceive(context, intent)
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        DwaniWidgetUpdater.updateWidgets(
            context = context,
            manager = appWidgetManager,
            appWidgetIds = appWidgetIds,
            isMini = false,
        )
    }

    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        DwaniWidgetUpdater.updateAllWidgets(context)
    }
}
