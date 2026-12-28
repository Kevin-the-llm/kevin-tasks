package io.github.kevin_the_llm.kevintasks

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Log
import android.widget.RemoteViews
import kotlin.concurrent.thread

/** The widget on the home screen: one list, or the tasks with a star. */
class TasksWidget : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != TICK) {
            super.onReceive(context, intent)
            return
        }
        val taskId = intent.getStringExtra(EXTRA_TASK_ID) ?: return
        val app = context.applicationContext
        workInBackground { Taps(app).complete(taskId, intent.getStringExtra(EXTRA_DATE)) }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, widgetIds: IntArray) {
        val app = context.applicationContext
        workInBackground { for (widgetId in widgetIds) draw(app, widgetId) }
    }

    override fun onDeleted(context: Context, widgetIds: IntArray) {
        val lists = WidgetLists(context.applicationContext)
        for (widgetId in widgetIds) lists.forget(widgetId)
    }

    /** Files are too slow for the main thread. */
    private fun workInBackground(work: () -> Unit) {
        val pending = goAsync()
        thread {
            try {
                work()
            } catch (error: Exception) {
                // The class name only: the message could hold a title.
                Log.w("KevinTasks", "The widget failed: ${error.javaClass.simpleName}")
            } finally {
                pending.finish()
            }
        }
    }

    companion object {
        private const val TICK = "tick"
        const val EXTRA_TASK_ID = "task_id"
        const val EXTRA_DATE = "date"
        private const val OPENS_SCREEN = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

        fun makeTickIntent(context: Context, taskId: String, date: String?): Intent =
            Intent(context, TasksWidget::class.java)
                .setAction(TICK)
                .putExtra(EXTRA_TASK_ID, taskId)
                .putExtra(EXTRA_DATE, date)

        /** Draws every widget again. Call it off the main thread. */
        fun drawAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val widgetIds = manager.getAppWidgetIds(ComponentName(context, TasksWidget::class.java))
            for (widgetId in widgetIds) draw(context, widgetId)
        }

        /** Draws one widget again. Call it off the main thread. */
        fun draw(context: Context, widgetId: Int) {
            val lists = WidgetLists(context)
            val list = lists.find(widgetId)
            val views = RemoteViews(context.packageName, R.layout.tasks_widget)
            if (list != null) {
                views.setTextViewText(R.id.widget_title, list.title)
                views.setTextViewText(R.id.widget_empty, "Nothing to do here.")
                views.setOnClickPendingIntent(R.id.widget_title, makeOpenApp(context))
                views.setOnClickPendingIntent(R.id.widget_empty, makeOpenApp(context))
            } else {
                views.setTextViewText(R.id.widget_title, "Kevin Tasks")
                showWhyEmpty(context, views, widgetId, isSignedIn = lists.readAll().isNotEmpty())
            }
            views.setOnClickPendingIntent(R.id.widget_add, makeAddTask(context, widgetId, list?.id))
            views.setRemoteAdapter(R.id.widget_tasks, WidgetRows.makeIntent(context, widgetId))
            views.setEmptyView(R.id.widget_tasks, R.id.widget_empty)
            views.setPendingIntentTemplate(R.id.widget_tasks, WidgetTapActivity.makeTemplate(context))
            val manager = AppWidgetManager.getInstance(context)
            manager.updateAppWidget(widgetId, views)
            manager.notifyAppWidgetViewDataChanged(widgetId, R.id.widget_tasks)
        }

        private fun showWhyEmpty(
            context: Context, views: RemoteViews, widgetId: Int, isSignedIn: Boolean,
        ) {
            var words = "Sign in to see your tasks."
            var whenTapped = makeOpenApp(context)
            if (isSignedIn) {
                words = "Tap to choose a list."
                whenTapped = makeChooseList(context, widgetId)
            }
            views.setTextViewText(R.id.widget_empty, words)
            views.setOnClickPendingIntent(R.id.widget_title, whenTapped)
            views.setOnClickPendingIntent(R.id.widget_empty, whenTapped)
        }

        private fun makeOpenApp(context: Context): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).setAction("open app")
            return PendingIntent.getActivity(context, 0, intent, OPENS_SCREEN)
        }

        private fun makeChooseList(context: Context, widgetId: Int): PendingIntent {
            val intent = Intent(context, WidgetListActivity::class.java)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
            return PendingIntent.getActivity(context, widgetId, intent, OPENS_SCREEN)
        }

        private fun makeAddTask(context: Context, widgetId: Int, listId: String?): PendingIntent {
            val intent = Intent(context, MainActivity::class.java)
                .setAction(MainActivity.ADD_TASK)
                // Tells the buttons of two widgets apart.
                .setData(Uri.fromParts("widget", "$widgetId", null))
                .putExtra(MainActivity.EXTRA_LIST_ID, listId)
            return PendingIntent.getActivity(context, 0, intent, OPENS_SCREEN)
        }
    }
}
