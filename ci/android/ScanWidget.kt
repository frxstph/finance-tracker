package ph.patrick.finance_tracker

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.os.Bundle
import android.widget.RemoteViews

// Home screen Scan widget: one tap opens the scan camera. A green square
// with Coin pal, or just the scan button when it's made very small.
class ScanWidget : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, build(context, appWidgetManager, id))
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        appWidgetManager.updateAppWidget(
            appWidgetId,
            build(context, appWidgetManager, appWidgetId)
        )
    }

    private fun build(context: Context, manager: AppWidgetManager, id: Int): RemoteViews {
        val options = manager.getAppWidgetOptions(id)
        val w = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 120)
        val h = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 120)
        val tiny = (w in 1..99) || (h in 1..99)
        val views = RemoteViews(
            context.packageName,
            if (tiny) R.layout.scan_widget_tiny else R.layout.scan_widget
        )
        views.setOnClickPendingIntent(R.id.scan_root, Launch.pending(context, "scan"))
        return views
    }
}
