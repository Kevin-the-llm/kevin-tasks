package io.github.kevin_the_llm.kevintasks

import android.app.Activity
import android.app.AlertDialog
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import kotlin.concurrent.thread

/** Asks which list a widget is for, when the person places it. */
class WidgetListActivity : Activity() {
    private var widgetId = AppWidgetManager.INVALID_APPWIDGET_ID

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Going back takes a new widget away again.
        setResult(RESULT_CANCELED)
        widgetId = intent.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        thread {
            val lists = WidgetLists(applicationContext).readAll()
            runOnUiThread { if (!isFinishing) ask(lists) }
        }
    }

    private fun ask(lists: List<WidgetList>) {
        val question = AlertDialog.Builder(this).setOnDismissListener { finish() }
        if (lists.isEmpty()) {
            question.setMessage("Open Kevin Tasks and sign in first.")
                .setPositiveButton("OK", null)
                .show()
            return
        }
        val titles = lists.map { it.title }.toTypedArray()
        question.setTitle("Which list?")
            .setItems(titles) { _, index -> choose(lists[index]) }
            .show()
    }

    private fun choose(list: WidgetList) {
        val app = applicationContext
        WidgetLists(app).choose(widgetId, list.id)
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId))
        thread { TasksWidget.draw(app, widgetId) }
    }
}
