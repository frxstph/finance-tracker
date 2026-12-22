package ph.patrick.finance_tracker

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

// Reminders (due dates, payday nudge, night check-in). The app sends the
// full list ({id, at, title, body, action?, button?, buttonAction?});
// it's saved so the alarms can be set again after a restart.
object Reminders {
    private const val PREFS = "finance_reminders"
    private const val KEY = "items"
    const val CHANNEL = "due_reminders"

    fun replaceAll(context: Context, items: List<Map<*, *>>) {
        cancelSaved(context)
        val arr = JSONArray()
        for (item in items) {
            val id = (item["id"] as? Number)?.toInt() ?: continue
            val at = (item["at"] as? Number)?.toLong() ?: continue
            val o = JSONObject()
            o.put("id", id)
            o.put("at", at)
            o.put("title", item["title"] as? String ?: "")
            o.put("body", item["body"] as? String ?: "")
            o.put("action", item["action"] as? String ?: "")
            o.put("button", item["button"] as? String ?: "")
            o.put("buttonAction", item["buttonAction"] as? String ?: "")
            o.put("dismiss", item["dismiss"] as? String ?: "")
            arr.put(o)
        }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putString(KEY, arr.toString()).apply()
        scheduleSaved(context)
    }

    fun scheduleSaved(context: Context) {
        val now = System.currentTimeMillis()
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        for (o in saved(context)) {
            val at = o.optLong("at")
            if (at <= now) continue
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending(context, o))
        }
    }

    private fun cancelSaved(context: Context) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        for (o in saved(context)) {
            am.cancel(pending(context, o))
        }
    }

    private fun saved(context: Context): List<JSONObject> {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY, null) ?: return emptyList()
        return try {
            val arr = JSONArray(raw)
            (0 until arr.length()).map { arr.getJSONObject(it) }
        } catch (e: Exception) {
            emptyList()
        }
    }

    private fun pending(context: Context, o: JSONObject): PendingIntent {
        val intent = Intent(context, ReminderReceiver::class.java)
            .putExtra("id", o.optInt("id"))
            .putExtra("title", o.optString("title"))
            .putExtra("body", o.optString("body"))
            .putExtra("action", o.optString("action"))
            .putExtra("button", o.optString("button"))
            .putExtra("buttonAction", o.optString("buttonAction"))
            .putExtra("dismiss", o.optString("dismiss"))
        return PendingIntent.getBroadcast(
            context,
            o.optInt("id"),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}

class ReminderReceiver : BroadcastReceiver() {
    companion object {
        const val DISMISS = "finance_tracker.DISMISS"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        // "Nothing today": just close the notification.
        if (intent.action == DISMISS) {
            nm.cancel(intent.getIntExtra("id", 0))
            return
        }
        val id = intent.getIntExtra("id", 1)
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(
                    Reminders.CHANNEL,
                    "Reminders",
                    NotificationManager.IMPORTANCE_DEFAULT
                )
            )
        }
        // Tapping opens the app, straight to an action when the reminder
        // has one (the check-in opens Add entry).
        val action = intent.getStringExtra("action") ?: ""
        val contentIntent = if (action.isNotEmpty()) {
            Launch.pending(context, action)
        } else {
            PendingIntent.getActivity(
                context,
                0,
                Intent(context, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
        val body = intent.getStringExtra("body") ?: ""
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(context, Reminders.CHANNEL)
        } else {
            Notification.Builder(context)
        }
        val button = intent.getStringExtra("button") ?: ""
        val buttonAction = intent.getStringExtra("buttonAction") ?: ""
        if (button.isNotEmpty() && buttonAction.isNotEmpty() && Build.VERSION.SDK_INT >= 23) {
            builder.addAction(
                Notification.Action.Builder(
                    null as Icon?,
                    button,
                    Launch.pending(context, buttonAction, id)
                ).build()
            )
        }
        val dismiss = intent.getStringExtra("dismiss") ?: ""
        if (dismiss.isNotEmpty() && Build.VERSION.SDK_INT >= 23) {
            val close = PendingIntent.getBroadcast(
                context,
                id,
                Intent(context, ReminderReceiver::class.java)
                    .setAction(DISMISS)
                    .putExtra("id", id),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            builder.addAction(
                Notification.Action.Builder(null as Icon?, dismiss, close).build()
            )
        }
        val notification = builder
            .setSmallIcon(R.drawable.ic_stat_coin)
            .setContentTitle(intent.getStringExtra("title") ?: "Due soon")
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(contentIntent)
            .setAutoCancel(true)
            .build()
        try {
            nm.notify(id, notification)
        } catch (e: SecurityException) {
            // Notifications were turned off.
        }
    }
}

// Alarms are cleared when the phone restarts or the app is updated: set
// them again from the saved list.
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Reminders.scheduleSaved(context)
    }
}
