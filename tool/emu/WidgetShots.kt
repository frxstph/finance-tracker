package ph.patrick.finance_tracker

import android.app.Activity
import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.graphics.Color
import android.os.Bundle
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import java.util.Calendar

// Temporary, test branch only: shows the budget widget at every size and
// state, and really hosts one ("live").
class WidgetShots : Activity() {
    private var host: AppWidgetHost? = null
    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        val col = LinearLayout(this)
        col.orientation = LinearLayout.VERTICAL
        col.setPadding(dp(16), dp(44), dp(16), dp(50))
        val scroll = ScrollView(this)
        scroll.setBackgroundColor(Color.rgb(185, 205, 189))
        scroll.addView(col)
        setContentView(scroll)
        fun set(budget: Long?, spent: Long, month: String = "2026-12", hidden: Boolean = false) {
            val e = getSharedPreferences("finance_widget", MODE_PRIVATE).edit()
            if (budget == null) e.remove("budget") else e.putString("budget", "$budget")
            e.putString("budgetSpent", "$spent").putString("budgetMonth", month)
                .putString("budgetHidden", if (hidden) "1" else "0").commit()
        }
        fun show(w: Int, h: Int, y: Int = 2026, m: Int = 11, d: Int = 27) {
            val c = Calendar.getInstance(); c.set(y, m, d)
            val frame = FrameLayout(this)
            frame.addView(BudgetWidget.build(this, w, h, c).apply(this, frame),
                FrameLayout.LayoutParams(-1, -1))
            val lp = LinearLayout.LayoutParams(dp(w), dp(h)); lp.bottomMargin = dp(10)
            col.addView(frame, lp)
        }
        when (intent.getStringExtra("page")) {
            "sizes" -> { set(1200000, 775000); show(328, 150); show(328, 180); show(328, 76); show(158, 158); show(158, 76); set(0, 0); show(158, 158) }
            "states" -> {
                set(1200000, 1050000); show(328, 150)
                set(1200000, 1290000); show(328, 150)
                set(1200000, 775000); show(328, 150, 2027, 0, 1)
                set(1200000, 775000, hidden = true); show(328, 150)
            }
            "slim" -> {
                set(1200000, 1050000); show(328, 76)
                set(1200000, 1290000); show(328, 76)
                set(1200000, 775000, hidden = true); show(328, 76)
                set(0, 0); show(328, 76); show(328, 150); show(158, 158)
                set(null, 0); show(328, 76)
            }
            "small" -> {
                set(1200000, 1050000); show(158, 158)
                set(1200000, 1290000); show(158, 158)
                set(1200000, 1200000); show(158, 158); show(328, 150)
            }
            "big" -> {
                set(12345600, 1234599); show(328, 150); show(328, 76); show(158, 158)
                set(1200000, 13579000); show(328, 150); show(328, 76)
                set(1200000, 775000); show(328, 150, 2026, 11, 31); show(158, 76)
            }
            "live" -> {
                val h = AppWidgetHost(this, 77); host = h
                h.deleteHost()
                val m = AppWidgetManager.getInstance(this)
                val cn = ComponentName(this, BudgetWidget::class.java)
                for ((w, ht) in listOf(328 to 150, 328 to 76, 158 to 158)) {
                    val id = h.allocateAppWidgetId()
                    val o = Bundle()
                    o.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, w)
                    o.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, w)
                    o.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, ht)
                    o.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, ht)
                    val ok = m.bindAppWidgetIdIfAllowed(id, cn, o)
                    android.util.Log.i("WidgetShots", "bound $id $ok")
                    val v = h.createView(this, id, m.getAppWidgetInfo(id))
                    v.setPadding(0, 0, 0, 0)
                    val lp = LinearLayout.LayoutParams(dp(w), dp(ht)); lp.bottomMargin = dp(16)
                    col.addView(v, lp)
                }
                h.startListening()
            }
        }
    }
}
