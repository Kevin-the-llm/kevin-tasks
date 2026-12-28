package io.github.kevin_the_llm.kevintasks

import android.app.Activity
import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.os.Bundle
import kotlin.concurrent.thread

/**
 * Shows the widget like a home screen does, for scripts/qa-phone.sh. It is only in
 * debug builds. "adb shell appwidget grantbind" has to allow it first.
 */
class WidgetHostActivity : Activity() {
    private lateinit var host: AppWidgetHost

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        host = AppWidgetHost(applicationContext, 1)
        val widgetId = host.allocateAppWidgetId()
        val manager = AppWidgetManager.getInstance(this)
        val provider = ComponentName(this, TasksWidget::class.java)
        check(manager.bindAppWidgetIdIfAllowed(widgetId, provider)) { "No permission to show a widget" }
        val view = host.createView(applicationContext, widgetId, manager.getAppWidgetInfo(widgetId))
        view.fitsSystemWindows = true
        setContentView(view)
        val app = applicationContext
        WidgetLists(app).choose(widgetId, intent.getStringExtra("list_id")!!)
        thread { TasksWidget.draw(app, widgetId) }
    }

    override fun onStart() {
        super.onStart()
        host.startListening()
    }

    override fun onStop() {
        host.stopListening()
        super.onStop()
    }
}
