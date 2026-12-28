package io.github.kevin_the_llm.kevintasks

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent

/**
 * Shows reminders as Android notifications. When the person hides private
 * notifications on the lock screen, that shows only "Reminder" there.
 */
class ReminderNotifier(private val context: Context) {
    private val manager = context.getSystemService(NotificationManager::class.java)

    init {
        val channel = NotificationChannel(CHANNEL, "Reminders", NotificationManager.IMPORTANCE_HIGH)
        channel.description = "When your tasks are due."
        manager.createNotificationChannel(channel)
    }

    fun show(reminder: Reminder) {
        val publicVersion = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_reminder)
            .setContentTitle("Reminder")
            .build()
        val notification = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_reminder)
            .setContentTitle(reminder.title)
            .setContentText(reminder.text)
            .setStyle(Notification.BigTextStyle().bigText(reminder.text))
            .setCategory(Notification.CATEGORY_REMINDER)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion)
            .setAutoCancel(true)
            .setContentIntent(makeOpenIntent(reminder))
            .addAction(makeButton("Done", ReminderReceiver.DONE, reminder))
            .addAction(makeButton("Snooze 1 hour", ReminderReceiver.SNOOZE, reminder))
            .build()
        // Android drops it by itself when the person didn't allow notifications.
        manager.notify(reminder.key, ID, notification)
    }

    /** Shows what a reminder looks like. Its buttons would have no task. */
    fun showTest(title: String, text: String) {
        val notification = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_reminder)
            .setContentTitle(title)
            .setContentText(text)
            .setAutoCancel(true)
            .build()
        manager.notify("test", ID, notification)
    }

    fun cancel(key: String) = manager.cancel(key, ID)

    fun cancelAll() = manager.cancelAll()

    fun countShown(): Int = manager.activeNotifications.size

    /** Presses Done on the reminder that is shown, for the QA test. */
    fun pressDone() = manager.activeNotifications.first().notification.actions.first().actionIntent.send()

    private fun makeOpenIntent(reminder: Reminder): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .setAction("open ${reminder.key}")
            .putExtra(MainActivity.EXTRA_TASK_ID, reminder.taskId)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return PendingIntent.getActivity(context, 0, intent, FLAGS)
    }

    private fun makeButton(label: String, action: String, reminder: Reminder): Notification.Action {
        val intent = ReminderReceiver.makeButtonIntent(context, action, reminder)
        val press = PendingIntent.getBroadcast(context, 0, intent, FLAGS)
        return Notification.Action.Builder(null, label, press).build()
    }

    companion object {
        private const val CHANNEL = "reminders"

        /** Notifications are told apart by their reminder's key. */
        private const val ID = 1
        private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    }
}
