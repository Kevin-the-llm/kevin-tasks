package io.github.kevin_the_llm.kevintasks

import java.time.LocalDateTime
import java.time.ZoneId
import org.json.JSONArray
import org.json.JSONObject

/** A reminder as Dart planned it (lib/platform/reminder_watch.dart). */
data class Reminder(
    val key: String,
    /** The clock time to ring, like 2027-01-04T18:00:00, wherever the phone is. */
    val at: String,
    val taskId: String,
    /** The date that the task had, or null. */
    val date: String?,
    val title: String,
    val text: String,
    /** When to ring again, in milliseconds since 1970. */
    val snoozedUntil: Long? = null,
) {
    /**
     * When to ring, in milliseconds since 1970. It is worked out each time, so a
     * change of the time zone needs no new plan.
     */
    fun moment(): Long {
        if (snoozedUntil != null) return snoozedUntil
        return LocalDateTime.parse(at).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
    }

    /** True when it is too late to ring, as after a day without power. */
    fun isOver(now: Long): Boolean = moment() + RINGS_FOR_MILLIS <= now

    fun toJson(): JSONObject = JSONObject()
        .put("key", key)
        .put("at", at)
        .put("task_id", taskId)
        .put("date", date)
        .put("title", title)
        .put("text", text)
        .put("snoozed_until", snoozedUntil)

    companion object {
        private const val RINGS_FOR_MILLIS = 24 * 60 * 60 * 1000L

        fun fromJson(json: JSONObject) = Reminder(
            key = json.getString("key"),
            at = json.getString("at"),
            taskId = json.getString("task_id"),
            date = if (json.isNull("date")) null else json.getString("date"),
            title = json.getString("title"),
            text = json.getString("text"),
            snoozedUntil = if (json.isNull("snoozed_until")) null else json.getLong("snoozed_until"),
        )

        fun readList(text: String?): List<Reminder> {
            if (text == null) return emptyList()
            val array = JSONArray(text)
            return List(array.length()) { index -> fromJson(array.getJSONObject(index)) }
        }

        fun writeList(reminders: List<Reminder>): String {
            val array = JSONArray()
            for (reminder in reminders) array.put(reminder.toJson())
            return array.toString()
        }
    }
}
