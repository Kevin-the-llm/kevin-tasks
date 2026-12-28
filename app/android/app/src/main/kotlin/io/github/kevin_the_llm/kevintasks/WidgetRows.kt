package io.github.kevin_the_llm.kevintasks

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.text.format.DateFormat
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Makes the rows of the widget when the home screen asks for them. */
class WidgetRows : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory = Rows(
        applicationContext,
        intent.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID))

    companion object {
        /** The address tells two widgets apart. Android ignores extras there. */
        fun makeIntent(context: Context, widgetId: Int): Intent =
            Intent(context, WidgetRows::class.java)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                .setData(Uri.fromParts("widget", "$widgetId", null))
    }
}

/** The rows of one widget. Android calls it off the main thread. */
private class Rows(private val context: Context, private val widgetId: Int) :
    RemoteViewsService.RemoteViewsFactory {

    private var tasks = emptyList<WidgetTask>()

    override fun onDataSetChanged() {
        tasks = WidgetLists(context).find(widgetId)?.tasks ?: emptyList()
    }

    override fun getCount(): Int = tasks.size

    override fun getViewAt(position: Int): RemoteViews {
        val row = RemoteViews(context.packageName, R.layout.tasks_widget_row)
        // The list can get shorter while Android still asks for the old rows.
        val task = tasks.getOrNull(position) ?: return row
        row.setTextViewText(R.id.row_title, task.title)
        row.setViewVisibility(R.id.row_indent, if (task.isSubtask) View.VISIBLE else View.GONE)
        row.setContentDescription(R.id.row_tick, "Complete ${task.title}")
        showDay(row, task)
        row.setOnClickFillInIntent(R.id.row_tick, WidgetTapActivity.makeTick(task))
        row.setOnClickFillInIntent(R.id.row_title, WidgetTapActivity.makeOpen(task))
        return row
    }

    private fun showDay(row: RemoteViews, task: WidgetTask) {
        val today = LocalDate.now()
        val date = task.date?.let { LocalDate.parse(it) }
        val isLate = date != null && date < today
        row.setTextViewText(R.id.row_day, if (date == null) "" else describeDay(date, today, task.time))
        row.setTextColor(
            R.id.row_day, context.getColor(if (isLate) R.color.widget_late else R.color.widget_soft))
    }

    /** Like "Late", "18:00", "Tomorrow" or "Sat 9 Jan". */
    private fun describeDay(date: LocalDate, today: LocalDate, time: String?): String {
        if (date < today) return "Late"
        if (date == today) return if (time == null) "Today" else describeTime(LocalTime.parse(time))
        if (date == today.plusDays(1)) return "Tomorrow"
        return DateTimeFormatter.ofPattern("EEE d MMM", Locale.ENGLISH).format(date)
    }

    private fun describeTime(time: LocalTime): String {
        val pattern = if (DateFormat.is24HourFormat(context)) "HH:mm" else "h:mm a"
        return DateTimeFormatter.ofPattern(pattern, Locale.ENGLISH).format(time).lowercase()
    }

    override fun getItemId(position: Int): Long =
        tasks.getOrNull(position)?.id.hashCode().toLong()

    override fun hasStableIds(): Boolean = true

    override fun getViewTypeCount(): Int = 1

    override fun getLoadingView(): RemoteViews? = null

    override fun onCreate() = Unit

    override fun onDestroy() = Unit
}
