package ph.patrick.finance_tracker

import android.app.PendingIntent
import android.content.Context
import android.content.Intent

// Opens the app straight into one action: "scan" (the scan camera), "add"
// (Add entry), "count" (Count my cash), "monthly" (the Monthly tab) or
// "budget" (the everyday budget).
// MainActivity keeps it until the app asks for it ("takeLaunch").
object Launch {
    const val EXTRA = "launch"

    fun intent(context: Context, action: String): Intent =
        Intent(context, MainActivity::class.java)
            .setAction("finance_tracker.$action")
            .putExtra(EXTRA, action)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)

    // A different request code per action, so their extras never mix.
    // [notification]: the notification to close once the app opens (a
    // notification button doesn't close it by itself).
    fun pending(context: Context, action: String, notification: Int = 0): PendingIntent =
        PendingIntent.getActivity(
            context,
            100 + listOf("scan", "add", "count", "monthly", "budget").indexOf(action).coerceAtLeast(0),
            intent(context, action).putExtra("notification", notification),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
}
