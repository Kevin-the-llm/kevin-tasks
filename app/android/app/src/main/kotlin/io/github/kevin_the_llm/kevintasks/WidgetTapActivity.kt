package io.github.kevin_the_llm.kevintasks

import android.app.Activity
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle

/**
 * Takes a tap on a row of the widget, and shows nothing itself. The rows share one
 * target. It has to be a screen, because only a screen may open another one.
 */
class WidgetTapActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val taskId = intent.getStringExtra(EXTRA_TASK_ID)
        if (taskId != null && intent.getBooleanExtra(EXTRA_IS_TICK, false)) {
            sendBroadcast(TasksWidget.makeTickIntent(this, taskId, intent.getStringExtra(EXTRA_DATE)))
        } else if (taskId != null) {
            startActivity(
                Intent(this, MainActivity::class.java)
                    .setAction("open $taskId")
                    .putExtra(MainActivity.EXTRA_TASK_ID, taskId)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
        finish()
    }

    companion object {
        private const val EXTRA_TASK_ID = "task_id"
        private const val EXTRA_DATE = "date"
        private const val EXTRA_IS_TICK = "is_tick"

        /** Android fills in the row, so this one can't be immutable. */
        fun makeTemplate(context: Context): PendingIntent {
            val intent = Intent(context, WidgetTapActivity::class.java)
            var flags = PendingIntent.FLAG_UPDATE_CURRENT
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) flags = flags or PendingIntent.FLAG_MUTABLE
            return PendingIntent.getActivity(context, 0, intent, flags)
        }

        fun makeTick(task: WidgetTask): Intent = Intent()
            .putExtra(EXTRA_TASK_ID, task.id)
            .putExtra(EXTRA_DATE, task.date)
            .putExtra(EXTRA_IS_TICK, true)

        fun makeOpen(task: WidgetTask): Intent = Intent().putExtra(EXTRA_TASK_ID, task.id)
    }
}
