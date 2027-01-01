package io.github.kevin_the_llm.kevintasks

import android.content.Context
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

/** A task on one of its dates. A repeating one comes back with the next. */
data class TickedTask(val taskId: String, val date: String?)

/**
 * Tasks that were ticked outside the app, like with Done on a reminder. They are
 * kept in a sealed file until Dart has them (lib/platform/taps.dart), because
 * Android can stop the app at any moment. Call it off the main thread.
 */
class Taps(private val context: Context) {
    private val box = SealedBox(context)

    /** Keeps a tick on a task that had this [date], and lets Dart send it. */
    fun complete(taskId: String, date: String?) {
        synchronized(LOCK) {
            val tap = JSONObject()
                .put("id", UUID.randomUUID().toString())
                .put("task_id", taskId)
                .put("date", date ?: JSONObject.NULL)
            box.write(FILE, readAll().put(tap).toString())
        }
        // The widget leaves it out from now on.
        TasksWidget.drawAll(context)
        TasksEngine.syncAndWait(context)
    }

    fun read(): String? = synchronized(LOCK) { box.read(FILE) }

    /** The tasks that were ticked and that Dart doesn't have yet. */
    fun readTicked(): Set<TickedTask> = synchronized(LOCK) {
        val all = readAll()
        val ticked = mutableSetOf<TickedTask>()
        for (index in 0 until all.length()) {
            val tap = all.getJSONObject(index)
            val date = if (tap.isNull("date")) null else tap.getString("date")
            ticked.add(TickedTask(tap.getString("task_id"), date))
        }
        ticked
    }

    /** Dart has these now. Others can have come meanwhile. */
    fun forget(ids: Set<String>) = synchronized(LOCK) {
        val all = readAll()
        val left = JSONArray()
        for (index in 0 until all.length()) {
            val tap = all.getJSONObject(index)
            if (tap.getString("id") !in ids) left.put(tap)
        }
        box.write(FILE, if (left.length() == 0) null else left.toString())
    }

    private fun readAll(): JSONArray = JSONArray(box.read(FILE) ?: "[]")

    companion object {
        private val LOCK = Any()
        private const val FILE = "taps"
    }
}
