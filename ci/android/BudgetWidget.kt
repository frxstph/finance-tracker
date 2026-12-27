package ph.patrick.finance_tracker

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.graphics.Paint
import android.graphics.Typeface
import android.os.Bundle
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import java.text.NumberFormat
import java.util.Calendar
import java.util.Locale

// Home screen widget for the everyday budget: what's left this month, a bar
// and how much can go each day. The app writes the budget and what's spent
// (MainActivity "updateWidget"); the days and the amount a day are worked
// out here, so they stay right between app opens, and a new month starts
// again at the full budget. Three layouts, by size: wide, slim (one row) and
// small (half width). The card opens the budget, + opens Add entry.
class BudgetWidget : AppWidgetProvider() {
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

    companion object {
        private const val WHITE = 0xFFFFFFFF.toInt()
        private const val ORANGE = 0xFFFFC27A.toInt()
        private const val RED = 0xFFFF9A8F.toInt()

        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, BudgetWidget::class.java)
            )
            for (id in ids) {
                manager.updateAppWidget(id, build(context, manager, id))
            }
        }

        private fun build(
            context: Context,
            manager: AppWidgetManager,
            id: Int
        ): RemoteViews {
            // Upright, the size is the smallest width by the largest height.
            val o = manager.getAppWidgetOptions(id)
            val w = o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
            val h = o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)
            return build(context, if (w > 0) w else 328, if (h > 0) h else 150)
        }

        // [width] and [height] in dp.
        fun build(
            context: Context,
            width: Int,
            height: Int,
            today: Calendar = Calendar.getInstance()
        ): RemoteViews {
            val prefs = context.getSharedPreferences(
                SafeToSpendWidget.PREFS, Context.MODE_PRIVATE
            )
            val budget = prefs.getString("budget", null)?.toLongOrNull()
            val slim = height < 135
            val views = if (budget == null || budget <= 0) {
                empty(context, width, slim, opened = budget != null)
            } else {
                val month = String.format(
                    Locale.US, "%04d-%02d",
                    today.get(Calendar.YEAR), today.get(Calendar.MONTH) + 1
                )
                // Nothing is spent yet in a month the app hasn't seen.
                val spent = if (prefs.getString("budgetMonth", null) == month) {
                    prefs.getString("budgetSpent", null)?.toLongOrNull() ?: 0L
                } else {
                    0L
                }
                val days = today.getActualMaximum(Calendar.DAY_OF_MONTH) -
                    today.get(Calendar.DAY_OF_MONTH) + 1
                filled(
                    context, width, slim, budget, spent, days,
                    hidden = prefs.getString("budgetHidden", null) == "1"
                )
            }
            views.setOnClickPendingIntent(
                R.id.budget_root, Launch.pending(context, "budget")
            )
            return views
        }

        private fun filled(
            context: Context,
            width: Int,
            slim: Boolean,
            budget: Long,
            spent: Long,
            days: Int,
            hidden: Boolean
        ): RemoteViews {
            val small = !slim && width < 250
            val views = RemoteViews(
                context.packageName,
                when {
                    slim -> R.layout.budget_widget_slim
                    small -> R.layout.budget_widget_small
                    else -> R.layout.budget_widget
                }
            )
            val left = budget - spent
            val over = left < 0
            // The same rule as the app: 80% or more used.
            val nearly = !over && spent * 5 >= budget * 4
            val perDay = if (over) 0L else left / days / 100

            // Whole pesos: what's left rounds down, what's over rounds up.
            fun peso(pesos: Long) =
                if (hidden) "₱••••"
                else "₱" + NumberFormat.getIntegerInstance(Locale.US).format(pesos)

            val big = peso(if (over) (-left + 99) / 100 else left / 100)
            val suffix = when {
                over && small -> "over"
                over -> "over budget"
                slim -> "budget left"
                else -> "left"
            }
            val daysLeft = if (days == 1) "1 day left" else "$days days left"
            val pace = if (perDay > 0) "${peso(perDay)} a day"
                else "${peso(spent / 100)} spent"
            val color = if (over) RED else if (nearly) ORANGE else WHITE

            views.setTextViewText(R.id.budget_big, big)
            views.setTextViewText(R.id.budget_suffix, suffix)
            views.setTextColor(R.id.budget_big, color)

            // One bar per colour: a widget can't recolour a bar before
            // Android 12.
            val bar = when {
                over -> R.id.budget_bar_over
                nearly -> R.id.budget_bar_nearly
                else -> R.id.budget_bar
            }
            for (b in listOf(R.id.budget_bar, R.id.budget_bar_nearly, R.id.budget_bar_over)) {
                views.setViewVisibility(b, if (b == bar) View.VISIBLE else View.GONE)
            }
            // At least a dot once something is spent.
            val used = when {
                over -> 1000
                spent <= 0 -> 0
                else -> (spent * 1000 / budget).toInt().coerceAtLeast(40)
            }
            views.setProgressBar(bar, 1000, used, false)

            if (slim) {
                val side = if (over) daysLeft else pace
                val all = width - 18 - 14 - 46 - 14
                val beside = all - 8 - textDp(context, side, 12f, false)
                val words = 5 + textDp(context, suffix, 13f, false)
                // The amount comes first: with large text or a narrow
                // widget, the text on the right goes, then the words.
                val showSide = textDp(context, big, 20f, true) + words <= beside
                val showWords =
                    showSide || textDp(context, big, 18f, true) + words <= all
                views.setTextViewText(R.id.budget_side, side)
                views.setViewVisibility(
                    R.id.budget_side, if (showSide) View.VISIBLE else View.GONE
                )
                if (!showWords) views.setTextViewText(R.id.budget_suffix, "")
                fitBig(
                    context, views, big, if (showWords) suffix else "", 13f,
                    if (showSide) beside else all, 27f, 16f
                )
            } else if (small) {
                val both = "$pace · $days ${if (days == 1) "day" else "days"}"
                views.setTextViewText(
                    R.id.budget_side,
                    when {
                        over -> daysLeft
                        textDp(context, both, 12f, false) <= width - 28 -> both
                        else -> pace
                    }
                )
                fitBig(context, views, big, suffix, 14f, width - 28, 34f, 20f)
            } else {
                val month = "${peso(budget / 100)} a month"
                views.setTextViewText(R.id.budget_month, month)
                // The title is in capitals, spaced by a tenth of their size.
                val title = "Everyday budget"
                val titleRoom = width - 36 - 8 - textDp(context, month, 12f, false)
                val titleWidth =
                    textDp(context, title.uppercase(Locale.US), 12f, false) * 6 / 5
                views.setTextViewText(
                    R.id.budget_title, if (titleWidth <= titleRoom) title else "Budget"
                )
                views.setTextViewText(R.id.budget_pill, pace)
                views.setInt(
                    R.id.budget_pill, "setBackgroundResource",
                    when {
                        over -> R.drawable.widget_pill_red
                        nearly -> R.drawable.widget_pill_orange
                        else -> R.drawable.widget_pill
                    }
                )
                views.setTextColor(
                    R.id.budget_pill,
                    when {
                        over -> 0xFF4D0F08.toInt()
                        nearly -> 0xFF4A2A00.toInt()
                        else -> 0xFF0F3D26.toInt()
                    }
                )
                views.setTextViewText(R.id.budget_side, daysLeft)
                fitBig(context, views, big, suffix, 16f, width - 36 - 56 - 16, 40f, 22f)
            }
            views.setOnClickPendingIntent(R.id.budget_add, Launch.pending(context, "add"))
            return views
        }

        // No budget yet, or the app hasn't been opened since the update.
        private fun empty(
            context: Context,
            width: Int,
            slim: Boolean,
            opened: Boolean
        ): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.budget_widget_empty)
            val big = if (opened) "Set a budget" else "Open the app"
            views.setTextViewText(R.id.budget_big, big)
            val narrow = width < 250
            views.setTextViewText(
                R.id.budget_title, if (narrow) "Budget" else "Everyday budget"
            )
            views.setTextViewText(
                R.id.budget_hint,
                when {
                    !opened -> "Your budget shows here"
                    narrow -> "Tap to pick an amount"
                    else -> "Tap to pick a monthly amount"
                }
            )
            views.setViewVisibility(
                R.id.budget_title, if (slim) View.GONE else View.VISIBLE
            )
            val max = if (slim) 24f else 30f
            views.setTextViewTextSize(
                R.id.budget_big, TypedValue.COMPLEX_UNIT_SP,
                fit(context, big, width - 36, max, 16f)
            )
            return views
        }

        // Makes the amount smaller when it and the words after it don't fit
        // in [room] dp, so neither is ever cut.
        private fun fitBig(
            context: Context,
            views: RemoteViews,
            big: String,
            suffix: String,
            suffixSize: Float,
            room: Int,
            max: Float,
            min: Float
        ) {
            val left = room - 6 - textDp(context, suffix, suffixSize, false)
            views.setTextViewTextSize(
                R.id.budget_big, TypedValue.COMPLEX_UNIT_SP,
                fit(context, big, left, max, min)
            )
        }

        private fun fit(
            context: Context, text: String, room: Int, max: Float, min: Float
        ): Float {
            var size = max
            while (size > min && textDp(context, text, size, true) > room) size -= 1f
            return size
        }

        // How wide [text] is in dp at [size] sp.
        private fun textDp(
            context: Context, text: String, size: Float, big: Boolean
        ): Int {
            val metrics = context.resources.displayMetrics
            val paint = Paint()
            paint.typeface = if (big) {
                Typeface.create("sans-serif-condensed", Typeface.BOLD)
            } else {
                Typeface.create("sans-serif-medium", Typeface.NORMAL)
            }
            paint.textSize =
                TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, size, metrics)
            return Math.ceil((paint.measureText(text) / metrics.density).toDouble()).toInt() + 1
        }
    }
}
