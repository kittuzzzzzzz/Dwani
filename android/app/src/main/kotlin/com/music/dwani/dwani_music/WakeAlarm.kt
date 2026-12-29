package com.music.dwani.dwani_music

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import java.util.Calendar

/**
 * Native wake-up alarm scheduling.
 *
 * Dart owns the user-facing config; this object persists the minimal
 * schedule spec (time, repeat days, snooze length) so the alarm can
 * fire, re-arm repeats, snooze from the notification, and reschedule
 * after reboot without the Flutter engine running.
 *
 * Exactness is policy-aware: SCHEDULE_EXACT_ALARM (user-grantable in
 * system settings) is declared, not USE_EXACT_ALARM (Play restricts
 * that to apps whose core function is alarms/calendars). When the
 * exact permission is denied the alarm falls back to an inexact
 * allow-while-idle alarm and Dart prompts the user to grant it.
 */
object WakeAlarmScheduler {
    const val ACTION_FIRE = "com.music.dwani.dwani_music.WAKE_ALARM_FIRE"
    const val ACTION_SNOOZE = "com.music.dwani.dwani_music.WAKE_ALARM_SNOOZE"
    const val ACTION_DISMISS = "com.music.dwani.dwani_music.WAKE_ALARM_DISMISS"
    const val EXTRA_TRIGGER_MS = "triggerAtMs"
    const val EXTRA_OPEN_ALARM = "com.music.dwani.dwani_music.OPEN_WAKE_ALARM"

    private const val PREFS = "dwani_wake_alarm"
    private const val CHANNEL_ID = "dwani_wake_alarm"
    private const val NOTIFICATION_ID = 4910
    private const val REQUEST_FIRE = 4911
    private const val REQUEST_SNOOZE = 4912
    private const val REQUEST_DISMISS = 4913
    private const val REQUEST_OPEN = 4914

    /** A trigger missed by at most this long (reboot/clock change) still fires. */
    private const val MISSED_WINDOW_MS = 60L * 60L * 1000L

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun saveSpec(
        context: Context,
        enabled: Boolean,
        hour: Int,
        minute: Int,
        repeatDays: List<Int>,
        snoozeMinutes: Int,
        title: String,
        body: String,
    ) {
        prefs(context).edit()
            .putBoolean("enabled", enabled)
            .putInt("hour", hour.coerceIn(0, 23))
            .putInt("minute", minute.coerceIn(0, 59))
            .putString("repeatDays", repeatDays.filter { it in 1..7 }.joinToString(","))
            .putInt("snoozeMinutes", if (snoozeMinutes == 10) 10 else 5)
            .putString("title", title)
            .putString("body", body)
            .putBoolean("spentOneTime", false)
            .apply()
    }

    private fun repeatDays(context: Context): List<Int> =
        (prefs(context).getString("repeatDays", "") ?: "")
            .split(",")
            .mapNotNull { it.trim().toIntOrNull() }
            .filter { it in 1..7 }

    /** Mirrors WakeAlarmLogic.nextOccurrence in Dart; keep in step. */
    fun nextOccurrenceMs(
        hour: Int,
        minute: Int,
        repeatDays: List<Int>,
        fromMs: Long,
    ): Long? {
        for (offset in 0..8) {
            val day = Calendar.getInstance().apply {
                timeInMillis = fromMs
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
                add(Calendar.DAY_OF_YEAR, offset)
            }
            // Calendar SUNDAY=1..SATURDAY=7 -> Dart weekday MONDAY=1..SUNDAY=7.
            val dartWeekday = (day.get(Calendar.DAY_OF_WEEK) + 5) % 7 + 1
            if (repeatDays.isNotEmpty() && dartWeekday !in repeatDays) continue
            val candidate = (day.clone() as Calendar).apply {
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, minute)
            }.timeInMillis
            if (candidate > fromMs) return candidate
        }
        return null
    }

    private fun firePendingIntent(context: Context, triggerMs: Long): PendingIntent {
        val intent = Intent(context, WakeAlarmReceiver::class.java).apply {
            action = ACTION_FIRE
            putExtra(EXTRA_TRIGGER_MS, triggerMs)
        }
        return PendingIntent.getBroadcast(
            context,
            REQUEST_FIRE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /** Arms one trigger; returns whether it was armed exact. */
    fun arm(context: Context, triggerMs: Long, isSnooze: Boolean): Boolean {
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pendingIntent = firePendingIntent(context, triggerMs)
        val canExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            alarmManager.canScheduleExactAlarms()
        var exact = false
        try {
            if (canExact) {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerMs,
                    pendingIntent,
                )
                exact = true
            } else {
                // Graceful fallback: inexact allow-while-idle. May be
                // delayed by Doze batching; Dart shows a settings
                // prompt for the exact-alarm permission.
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerMs,
                    pendingIntent,
                )
            }
        } catch (_: SecurityException) {
            try {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerMs,
                    pendingIntent,
                )
            } catch (_: Throwable) {
            }
        }
        prefs(context).edit()
            .putLong("nextTriggerMs", triggerMs)
            .putBoolean("isSnoozeTrigger", isSnooze)
            .putBoolean("scheduledExact", exact)
            .apply()
        return exact
    }

    /** Computes and arms the next regular occurrence from the spec. */
    fun scheduleNext(context: Context, fromMs: Long = System.currentTimeMillis()) {
        val p = prefs(context)
        if (!p.getBoolean("enabled", false)) {
            cancelArmed(context)
            return
        }
        val next = nextOccurrenceMs(
            p.getInt("hour", 7),
            p.getInt("minute", 0),
            repeatDays(context),
            fromMs,
        )
        if (next == null) {
            cancelArmed(context)
            return
        }
        arm(context, next, isSnooze = false)
    }

    private fun cancelArmed(context: Context) {
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        try {
            alarmManager.cancel(firePendingIntent(context, 0L))
        } catch (_: Throwable) {
        }
        prefs(context).edit()
            .putLong("nextTriggerMs", 0L)
            .putBoolean("isSnoozeTrigger", false)
            .apply()
    }

    fun cancel(context: Context) {
        prefs(context).edit()
            .putBoolean("enabled", false)
            .remove("pendingAction")
            .apply()
        cancelArmed(context)
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
    }

    fun snooze(context: Context, minutes: Int) {
        val trigger = System.currentTimeMillis() + minutes.coerceIn(1, 60) * 60_000L
        prefs(context).edit()
            .putBoolean("spentOneTime", false)
            .remove("pendingAction")
            .apply()
        arm(context, trigger, isSnooze = true)
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
    }

    /**
     * Dart already handled this trigger (in-app timer beat a delayed
     * inexact alarm): suppress the late duplicate notification. The
     * receiver still re-arms the next repeat when the trigger lands.
     */
    fun acknowledge(context: Context, triggerMs: Long) {
        val p = prefs(context)
        val edit = p.edit().putLong("ackedTriggerMs", triggerMs)
        if (p.getLong("pendingTriggerMs", 0L) == triggerMs) {
            edit.remove("pendingAction")
        }
        edit.apply()
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
    }

    fun consumePending(context: Context): Map<String, Any>? {
        val p = prefs(context)
        val action = p.getString("pendingAction", null) ?: return null
        val result = mutableMapOf<String, Any>(
            "action" to action,
            "triggerAtMs" to p.getLong("pendingTriggerMs", 0L),
            "firedAtMs" to p.getLong("pendingFiredAtMs", 0L),
            "snoozeMinutes" to p.getInt("snoozeMinutes", 5),
            "snoozeUntilMs" to p.getLong("pendingSnoozeUntilMs", 0L),
        )
        p.edit().remove("pendingAction").apply()
        if (action == "fire") {
            NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
        }
        return result
    }

    fun status(context: Context): Map<String, Any> {
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val notificationManager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val p = prefs(context)
        return mapOf(
            "supported" to true,
            "exactAlarmGranted" to (
                Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                    alarmManager.canScheduleExactAlarms()
                ),
            "notificationGranted" to (
                Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                    context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                    PackageManager.PERMISSION_GRANTED
                ),
            "fullScreenIntentGranted" to (
                Build.VERSION.SDK_INT < 34 ||
                    notificationManager.canUseFullScreenIntent()
                ),
            "scheduledExact" to (
                p.getLong("nextTriggerMs", 0L) > 0L &&
                    p.getBoolean("scheduledExact", false)
                ),
            "sdkInt" to Build.VERSION.SDK_INT,
        )
    }

    /** After a firing: re-arm the next repeat, or mark a one-time spent. */
    private fun rearmAfterFire(context: Context) {
        val p = prefs(context)
        if (repeatDays(context).isNotEmpty() && p.getBoolean("enabled", false)) {
            scheduleNext(context)
        } else {
            // One-time: nothing further armed. `enabled` stays true
            // until dismiss so a snooze (and reboot during it) still
            // works; spentOneTime stops boot/clock handling from
            // resurrecting it tomorrow.
            p.edit()
                .putLong("nextTriggerMs", 0L)
                .putBoolean("isSnoozeTrigger", false)
                .putBoolean("spentOneTime", true)
                .apply()
        }
    }

    fun onFire(context: Context, triggerMs: Long) {
        val p = prefs(context)
        val storedTrigger = p.getLong("nextTriggerMs", 0L)
        // The receiver is exported for BOOT_COMPLETED; ignore spoofed
        // firings that do not match the armed trigger.
        if (triggerMs != 0L && storedTrigger != 0L && triggerMs != storedTrigger) {
            return
        }
        val effectiveTrigger = if (triggerMs != 0L) triggerMs else storedTrigger
        if (effectiveTrigger != 0L &&
            p.getLong("ackedTriggerMs", 0L) == effectiveTrigger
        ) {
            rearmAfterFire(context)
            return
        }
        p.edit()
            .putString("pendingAction", "fire")
            .putLong("pendingTriggerMs", effectiveTrigger)
            .putLong("pendingFiredAtMs", System.currentTimeMillis())
            .apply()
        rearmAfterFire(context)
        postNotification(context, effectiveTrigger)
        // Best effort: background-activity-start rules may block this,
        // in which case the full-screen intent on the notification is
        // the sanctioned path to the ringing UI.
        try {
            context.startActivity(openAlarmIntent(context, effectiveTrigger))
        } catch (_: Throwable) {
        }
    }

    fun onSnoozeAction(context: Context) {
        val p = prefs(context)
        // Only meaningful while a firing is unhandled; also blocks
        // spoofed broadcasts from rescheduling the alarm.
        if (p.getString("pendingAction", null) != "fire") return
        val minutes = p.getInt("snoozeMinutes", 5)
        val trigger = System.currentTimeMillis() + minutes * 60_000L
        p.edit()
            .putString("pendingAction", "snooze")
            .putLong("pendingSnoozeUntilMs", trigger)
            .putBoolean("spentOneTime", false)
            .apply()
        arm(context, trigger, isSnooze = true)
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
    }

    fun onDismissAction(context: Context) {
        val p = prefs(context)
        if (p.getString("pendingAction", null) != "fire") return
        val edit = p.edit().putString("pendingAction", "dismiss")
        if (repeatDays(context).isEmpty()) {
            edit.putBoolean("enabled", false)
        }
        edit.apply()
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
    }

    /** Boot / clock-change rescheduling. */
    fun onSystemReschedule(context: Context) {
        val p = prefs(context)
        if (!p.getBoolean("enabled", false)) return
        val now = System.currentTimeMillis()
        val trigger = p.getLong("nextTriggerMs", 0L)
        val isSnooze = p.getBoolean("isSnoozeTrigger", false)
        when {
            trigger > now -> arm(context, trigger, isSnooze)
            trigger > 0L && now - trigger <= MISSED_WINDOW_MS &&
                p.getLong("ackedTriggerMs", 0L) != trigger &&
                p.getString("pendingAction", null) != "fire" ->
                onFire(context, trigger)
            repeatDays(context).isNotEmpty() -> scheduleNext(context, now)
            p.getBoolean("spentOneTime", false) -> Unit // already rang
            else -> scheduleNext(context, now)
        }
    }

    private fun openAlarmIntent(context: Context, triggerMs: Long): Intent =
        Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_OPEN_ALARM, true)
            putExtra(EXTRA_TRIGGER_MS, triggerMs)
        }

    private fun postNotification(context: Context, triggerMs: Long) {
        val p = prefs(context)
        val title = p.getString("title", "Wake up") ?: "Wake up"
        val body = p.getString("body", "") ?: ""
        val snoozeMinutes = p.getInt("snoozeMinutes", 5)

        val notificationManager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Wake-up alarm",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Wake-up alarm alerts"
                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                enableVibration(true)
                val alarmSound = RingtoneManager.getDefaultUri(
                    RingtoneManager.TYPE_ALARM,
                ) ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                setSound(
                    alarmSound,
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build(),
                )
            }
            notificationManager.createNotificationChannel(channel)
        }

        // Brief wakelock so the device does not sleep again before the
        // full-screen intent / activity launch is processed.
        try {
            val powerManager =
                context.getSystemService(Context.POWER_SERVICE) as PowerManager
            powerManager.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "dwani:wake_alarm",
            ).acquire(15_000L)
        } catch (_: Throwable) {
        }

        val openPendingIntent = PendingIntent.getActivity(
            context,
            REQUEST_OPEN,
            openAlarmIntent(context, triggerMs),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        fun actionPendingIntent(action: String, requestCode: Int): PendingIntent =
            PendingIntent.getBroadcast(
                context,
                requestCode,
                Intent(context, WakeAlarmReceiver::class.java).apply {
                    this.action = action
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

        val alarmSound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(title)
            .setContentText(body)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setWhen(if (triggerMs > 0L) triggerMs else System.currentTimeMillis())
            .setShowWhen(true)
            .setSound(alarmSound)
            .setVibrate(longArrayOf(0L, 500L, 250L, 500L, 250L, 800L))
            .setContentIntent(openPendingIntent)
            // Full-screen intent: shows the ringing UI over the lock
            // screen when granted (Android 14+ may require the user
            // to allow it in settings; Dart surfaces that prompt).
            .setFullScreenIntent(openPendingIntent, true)
            .addAction(
                android.R.drawable.ic_lock_idle_alarm,
                "Snooze $snoozeMinutes min",
                actionPendingIntent(ACTION_SNOOZE, REQUEST_SNOOZE),
            )
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "Dismiss",
                actionPendingIntent(ACTION_DISMISS, REQUEST_DISMISS),
            )
            .build()
        try {
            NotificationManagerCompat.from(context)
                .notify(NOTIFICATION_ID, notification)
        } catch (_: SecurityException) {
            // Notification permission denied: the activity launch
            // attempt in onFire is the remaining wake surface.
        }
    }
}

class WakeAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            WakeAlarmScheduler.ACTION_FIRE -> WakeAlarmScheduler.onFire(
                context,
                intent.getLongExtra(WakeAlarmScheduler.EXTRA_TRIGGER_MS, 0L),
            )
            WakeAlarmScheduler.ACTION_SNOOZE ->
                WakeAlarmScheduler.onSnoozeAction(context)
            WakeAlarmScheduler.ACTION_DISMISS ->
                WakeAlarmScheduler.onDismissAction(context)
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            -> WakeAlarmScheduler.onSystemReschedule(context)
        }
    }
}
