package com.localecho.app.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import com.localecho.app.R
import com.localecho.app.service.VoiceCaptureService

/**
 * 1x1 Home-Screen Widget that starts/stops `VoiceCaptureService` directly
 * without waking the Flutter UI engine (SRS Section 1.2).
 */
class QuickCaptureWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val capturing = VoiceCaptureService.isCapturing
        for (appWidgetId in appWidgetIds) {
            updateWidget(context, appWidgetManager, appWidgetId, capturing)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_WIDGET_TOGGLE) {
            if (VoiceCaptureService.isCapturing) {
                VoiceCaptureService.stopCapture(context)
            } else {
                com.localecho.app.service.QuickCaptureTrampolineActivity.launch(
                    context,
                    VoiceCaptureService.ACTION_START
                )
            }
        }
    }

    companion object {
        const val ACTION_WIDGET_TOGGLE = "com.localecho.app.ACTION_WIDGET_TOGGLE"

        fun updateAllWidgets(context: Context, capturing: Boolean) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, QuickCaptureWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            for (id in ids) {
                updateWidget(context, manager, id, capturing)
            }
        }

        private fun updateWidget(
            context: Context,
            manager: AppWidgetManager,
            appWidgetId: Int,
            capturing: Boolean
        ) {
            val views = RemoteViews(context.packageName, R.layout.widget_quick_capture)

            val toggleIntent = Intent(context, QuickCaptureWidgetProvider::class.java).apply {
                action = ACTION_WIDGET_TOGGLE
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                appWidgetId,
                toggleIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)
            views.setImageViewResource(
                R.id.widget_icon,
                if (capturing) R.drawable.ic_stop_notification else R.drawable.ic_mic_notification
            )
            views.setInt(
                R.id.widget_root,
                "setBackgroundResource",
                if (capturing) R.drawable.widget_bg_recording else R.drawable.widget_bg_idle
            )
            views.setTextViewText(
                R.id.widget_label,
                if (capturing) "REC" else "SADAA"
            )
            views.setTextColor(
                R.id.widget_label,
                ContextCompat.getColor(
                    context,
                    if (capturing) R.color.widget_recording_text else R.color.widget_idle_text
                )
            )
            manager.updateAppWidget(appWidgetId, views)
        }
    }
}
