package io.github.kevin_the_llm.kevintasks

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/** A task as the widget shows it. Dart writes them (lib/platform/widget_writer.dart). */
data class WidgetTask(
    val id: String,
    val title: String,
    /** Like 2027-01-04, or null. */
    val date: String?,
    /** Like 18:00, or null. */
    val time: String?,
    val isSubtask: Boolean,
)

data class WidgetList(val id: String, val title: String, val tasks: List<WidgetTask>)

/**
 * What the widgets show, and which list each of them is for. Call it off the main
 * thread, because it reads files.
 */
class WidgetLists(private val context: Context) {
    private val box = SealedBox(context)
    private val chosenLists = context.getSharedPreferences("widgets", Context.MODE_PRIVATE)

    fun write(text: String) = box.write(FILE, text)

    /** Empty while nobody is signed in. */
    fun readAll(): List<WidgetList> {
        val text = box.read(FILE) ?: return emptyList()
        val ticked = Taps(context).readTicked()
        return mapObjects(JSONObject(text).getJSONArray("lists")) { readList(it, ticked) }
    }

    fun find(widgetId: Int): WidgetList? {
        val listId = chosenLists.getString("$widgetId", null)
        return readAll().find { it.id == listId }
    }

    fun choose(widgetId: Int, listId: String) =
        chosenLists.edit().putString("$widgetId", listId).apply()

    fun forget(widgetId: Int) = chosenLists.edit().remove("$widgetId").apply()

    /** Leaves out tasks that were ticked just now, until Dart has written new ones. */
    private fun readList(json: JSONObject, ticked: Set<TickedTask>): WidgetList {
        val tasks = mapObjects(json.getJSONArray("tasks")) { readTask(it) }
        val open = tasks.filter { TickedTask(it.id, it.date) !in ticked }
        return WidgetList(json.getString("id"), json.getString("title"), open)
    }

    private fun readTask(json: JSONObject) = WidgetTask(
        id = json.getString("id"),
        title = json.getString("title"),
        date = if (json.isNull("date")) null else json.getString("date"),
        time = if (json.isNull("time")) null else json.getString("time"),
        isSubtask = json.getBoolean("is_subtask"),
    )

    private fun <T> mapObjects(array: JSONArray, read: (JSONObject) -> T): List<T> =
        List(array.length()) { index -> read(array.getJSONObject(index)) }

    companion object {
        private const val FILE = "widget"
    }
}
