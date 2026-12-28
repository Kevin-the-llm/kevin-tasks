package io.github.kevin_the_llm.kevintasks

import android.content.Context
import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.engine.FlutterEngine
import io.github.kevin_the_llm.signin.KevinActivity

class MainActivity : KevinActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine = TasksEngine.get(context)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        TasksEngine.bridge.activity = this
        // From the list of recent apps the intent is an old one.
        val isFromHistory = (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        if (savedInstanceState == null && !isFromHistory) follow(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        follow(intent)
    }

    /** Does what a reminder, the widget or another app started this for. */
    private fun follow(intent: Intent) {
        val taskId = intent.getStringExtra(EXTRA_TASK_ID)
        when {
            // Dart ignores a task that is gone.
            taskId != null -> TasksEngine.bridge.openTask(taskId)
            intent.action == ADD_TASK ->
                TasksEngine.bridge.addTask(listId = intent.getStringExtra(EXTRA_LIST_ID))
            intent.action == Intent.ACTION_SEND -> TasksEngine.bridge.addTask(
                text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString(),
                subject = intent.getStringExtra(Intent.EXTRA_SUBJECT))
        }
    }

    /** Google's window closed. */
    @Deprecated("Android's newer way needs another kind of activity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        TasksEngine.bridge.googleAccess.onActivityResult(requestCode, data)
    }

    override fun onDestroy() {
        if (TasksEngine.bridge.activity === this) TasksEngine.bridge.activity = null
        super.onDestroy()
    }

    companion object {
        const val EXTRA_TASK_ID = "task_id"
        const val EXTRA_LIST_ID = "list_id"
        const val ADD_TASK = "add task"
    }
}
