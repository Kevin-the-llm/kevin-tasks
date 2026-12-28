package io.github.kevin_the_llm.kevintasks

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import org.json.JSONObject

/** Answers the calls from Dart (lib/platform/), and calls Dart. */
class Bridge(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val mainThread = Handler(Looper.getMainLooper())
    private val diskThread = Executors.newSingleThreadExecutor()
    private val sealedBox = SealedBox(context)
    private val reminders = Reminders(context)
    private val taps = Taps(context)
    private val notices = Notices(context)
    private val channel = MethodChannel(messenger, CHANNEL)

    val googleAccess = GoogleAccess(context)

    /** The screen, or null while there is none. */
    var activity: Activity? = null

    init {
        channel.setMethodCallHandler(this)
    }

    /** Opens the task of a reminder that was tapped. */
    fun openTask(taskId: String) = channel.invokeMethod("openTask", mapOf("task_id" to taskId))

    /**
     * Opens the sheet for a new task, in a list or with text that was shared. The
     * [subject] is what some apps send with it.
     */
    fun addTask(listId: String? = null, text: String? = null, subject: String? = null) =
        channel.invokeMethod(
            "addTask", mapOf("list_id" to listId, "text" to text, "subject" to subject))

    /**
     * Asks Dart to take the taps, and to get what is new at home. Calls [whenDone]
     * whatever comes of it.
     */
    fun sync(whenDone: () -> Unit) {
        channel.invokeMethod("sync", null, object : MethodChannel.Result {
            override fun success(result: Any?) = whenDone()

            override fun error(code: String, message: String?, details: Any?) = whenDone()

            override fun notImplemented() = whenDone()
        })
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "readSealed" -> answerFromDisk(result) { sealedBox.read(nameIn(call)) }
            "writeSealed" -> answerFromDisk(result) {
                sealedBox.write(nameIn(call), call.argument<String>("text"))
                null
            }
            "clearSealed" -> answerFromDisk(result) {
                SyncJob.stop(context)
                reminders.clear()
                sealedBox.clear()
                TasksWidget.drawAll(context)
                null
            }
            "startSyncJob" -> {
                SyncJob.start(context)
                result.success(null)
            }
            "planReminders" -> answerFromDisk(result) {
                reminders.plan(remindersIn(call), textsIn(call, "valid_keys"))
                null
            }
            "readTaps" -> answerFromDisk(result) { taps.read() }
            "forgetTaps" -> answerFromDisk(result) {
                taps.forget(textsIn(call, "ids"))
                null
            }
            "writeWidget" -> answerFromDisk(result) {
                WidgetLists(context).write(call.argument<String>("text")!!)
                TasksWidget.drawAll(context)
                null
            }
            "noticeState" -> result.success(notices.state())
            "askForNotices" -> {
                activity?.let { notices.ask(it) }
                result.success(null)
            }
            "showTestNotice" -> {
                val title = call.argument<String>("title")!!
                ReminderNotifier(context).showTest(title, call.argument<String>("text")!!)
                result.success(null)
            }
            // The QA test calls these two.
            "countShownReminders" -> result.success(ReminderNotifier(context).countShown())
            "pressDone" -> {
                ReminderNotifier(context).pressDone()
                result.success(null)
            }
            "askGoogleForToken" -> askGoogleForToken(result)
            "forgetGoogleToken" -> forgetGoogleToken(call, result)
            "openLink" -> result.success(openLink(call.argument<String>("address")!!))
            else -> result.notImplemented()
        }
    }

    private fun nameIn(call: MethodCall): String = call.argument<String>("name")!!

    private fun textsIn(call: MethodCall, name: String): Set<String> =
        call.argument<List<String>>(name)!!.toSet()

    private fun remindersIn(call: MethodCall): List<Reminder> {
        val maps = call.argument<List<Map<String, Any?>>>("reminders")!!
        return maps.map { Reminder.fromJson(JSONObject(it)) }
    }

    /** Opens a web address in the browser. Another kind could start any app. */
    private fun openLink(text: String): Boolean {
        val address = Uri.parse(text)
        if (address.scheme != "https" && address.scheme != "http") return false
        val screen = activity ?: return false
        val intent = Intent(Intent.ACTION_VIEW, address).addCategory(Intent.CATEGORY_BROWSABLE)
        return try {
            screen.startActivity(intent)
            true
        } catch (error: ActivityNotFoundException) {
            false
        }
    }

    /** Answers a token, or null when the person said no. */
    private fun askGoogleForToken(result: MethodChannel.Result) {
        val screen = activity ?: return result.success(null)
        googleAccess.askForToken(screen, object : GoogleAccess.Listener {
            override fun onToken(token: String?) = result.success(token)

            override fun onFailure(error: Exception) = answerFailure(result, error)
        })
    }

    private fun forgetGoogleToken(call: MethodCall, result: MethodChannel.Result) {
        googleAccess.forgetToken(call.argument<String>("token")!!) { error ->
            if (error == null) result.success(null) else answerFailure(result, error)
        }
    }

    /** The class name only: the message could hold a title. */
    private fun answerFailure(result: MethodChannel.Result, error: Exception) {
        val kind = error.javaClass.simpleName
        Log.w(TAG, "A call from Dart failed: $kind")
        result.error("failed", kind, null)
    }

    /** Files and the Keystore are too slow for the main thread. */
    private fun answerFromDisk(result: MethodChannel.Result, work: () -> Any?) {
        diskThread.execute {
            try {
                val answer = work()
                mainThread.post { result.success(answer) }
            } catch (error: Exception) {
                mainThread.post { answerFailure(result, error) }
            }
        }
    }

    companion object {
        private const val CHANNEL = "io.github.kevin_the_llm.kevintasks/platform"
        private const val TAG = "KevinTasks"
    }
}
