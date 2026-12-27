package ph.patrick.finance_tracker

import android.Manifest
import android.app.NotificationManager
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import java.io.File
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity is needed for fingerprint / face unlock
// (local_auth). The "finance_tracker/window" channel:
// - hidePreview: hides the app in the recent-apps screen while App lock is
//   on, without blocking screenshots (Android 13 and up)
// - updateWidget: data for the Safe to spend and Everyday budget widgets
// - setReminders / notificationsAllowed / askNotifications: due date
//   reminders, payday nudge and night check-in
// - takeLaunch: what a widget, shortcut or notification opened the app for
//   ("scan", "add", "count", "monthly", "budget"), once; the app is told "launch"
//   when one arrives while it's running
// - saveBackup: copies a backup zip into Download/Finance backups and keeps
//   the newest four for that book
class MainActivity : FlutterFragmentActivity() {
    companion object {
        private var pendingLaunch: String? = null
    }

    private var channel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Only a fresh start: a restored activity would repeat the action.
        if (savedInstanceState == null) takeLaunchFrom(intent)
        publishShortcuts()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (takeLaunchFrom(intent)) channel?.invokeMethod("launch", null)
    }

    private fun takeLaunchFrom(i: Intent?): Boolean {
        if (i == null) return false
        val action = i.getStringExtra(Launch.EXTRA) ?: return false
        pendingLaunch = action
        i.removeExtra(Launch.EXTRA)
        val notification = i.getIntExtra("notification", 0)
        if (notification != 0) {
            (getSystemService(NOTIFICATION_SERVICE) as NotificationManager)
                .cancel(notification)
        }
        return true
    }

    // Long-press the app icon: Scan a receipt, Add a spend, Count my cash.
    private fun publishShortcuts() {
        if (Build.VERSION.SDK_INT < 25) return
        try {
            val sm = getSystemService(ShortcutManager::class.java) ?: return
            fun make(id: String, label: String, icon: Int, rank: Int) =
                ShortcutInfo.Builder(this, id)
                    .setShortLabel(label)
                    .setLongLabel(label)
                    .setIcon(Icon.createWithResource(this, icon))
                    .setIntent(Launch.intent(this, id))
                    .setRank(rank)
                    .build()
            sm.dynamicShortcuts = listOf(
                make("scan", "Scan a receipt", R.drawable.ic_shortcut_scan, 0),
                make("add", "Add a spend", R.drawable.ic_shortcut_add, 1),
                make("count", "Count my cash", R.drawable.ic_shortcut_count, 2),
            )
        } catch (e: Exception) {
            // Some launchers refuse shortcuts; the app works without them.
        }
    }

    // Copies [path] to Download/Finance backups as [name], then deletes
    // older files that start with [prefix] past the newest [keep].
    // Android 10 and up only (no storage permission needed there).
    private fun saveBackup(path: String, name: String, prefix: String, keep: Int): Boolean {
        if (Build.VERSION.SDK_INT < 29) return false
        val folder = "Download/Finance backups/"
        val resolver = contentResolver
        val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "application/zip")
            put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(collection, values) ?: return false
        try {
            resolver.openOutputStream(uri)?.use { out ->
                File(path).inputStream().use { it.copyTo(out) }
            } ?: throw IllegalStateException("no stream")
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            return false
        }
        // Only files this app made are visible here, so only ours are removed.
        try {
            val found = mutableListOf<Pair<Long, String>>()
            resolver.query(
                collection,
                arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME),
                "${MediaStore.MediaColumns.RELATIVE_PATH}=? AND ${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ?",
                arrayOf(folder, "$prefix%"),
                null
            )?.use { c ->
                while (c.moveToNext()) found.add(c.getLong(0) to c.getString(1))
            }
            // Names end in yyyy-MM-dd, so newest sorts last.
            val old = found.sortedBy { it.second }.dropLast(keep)
            for ((id, _) in old) {
                resolver.delete(
                    android.content.ContentUris.withAppendedId(collection, id), null, null
                )
            }
        } catch (e: Exception) {
            // Tidying up is optional.
        }
        return true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "finance_tracker/window"
        )
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeLaunch" -> {
                    val action = pendingLaunch
                    pendingLaunch = null
                    result.success(action)
                }
                "saveBackup" -> {
                    val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                    val path = args["path"] as? String
                    val name = args["name"] as? String
                    val prefix = args["prefix"] as? String ?: "finance-"
                    val keep = (args["keep"] as? Number)?.toInt() ?: 4
                    if (path == null || name == null) {
                        result.success(false)
                    } else {
                        Thread {
                            val ok = try {
                                saveBackup(path, name, prefix, keep)
                            } catch (e: Exception) {
                                false
                            }
                            runOnUiThread { result.success(ok) }
                        }.start()
                    }
                }
                "hidePreview" -> {
                    val hide = call.arguments as? Boolean ?: false
                    if (Build.VERSION.SDK_INT >= 33) {
                        setRecentsScreenshotEnabled(!hide)
                    }
                    result.success(null)
                }
                "updateWidget" -> {
                    val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                    val edit = getSharedPreferences(SafeToSpendWidget.PREFS, MODE_PRIVATE).edit()
                    val keys = listOf(
                        "title", "big", "suffix", "tone", "payday", "date", "nextDue",
                        "budget", "budgetSpent", "budgetMonth", "budgetHidden"
                    )
                    for (key in keys) {
                        val value = args[key] as? String
                        if (value == null) edit.remove(key) else edit.putString(key, value)
                    }
                    edit.apply()
                    SafeToSpendWidget.refresh(this)
                    BudgetWidget.refresh(this)
                    result.success(null)
                }
                "setReminders" -> {
                    val items = (call.arguments as? List<*>)
                        ?.mapNotNull { it as? Map<*, *> }
                        ?: emptyList()
                    Reminders.replaceAll(this, items)
                    result.success(null)
                }
                "notificationsAllowed" -> {
                    val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                    val granted = Build.VERSION.SDK_INT < 33 ||
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                        PackageManager.PERMISSION_GRANTED
                    result.success(granted && nm.areNotificationsEnabled())
                }
                "askNotifications" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                        PackageManager.PERMISSION_GRANTED
                    ) {
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7101)
                        result.success(true)
                    } else {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
