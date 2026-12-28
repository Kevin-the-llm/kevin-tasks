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
        if (savedInstanceState == null && !isFromHistory) openTaskOf(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        openTaskOf(intent)
    }

    /** Opens the task of a reminder that was tapped. Dart ignores unknown ones. */
    private fun openTaskOf(intent: Intent) {
        val taskId = intent.getStringExtra(EXTRA_TASK_ID) ?: return
        TasksEngine.bridge.openTask(taskId)
    }

    override fun onDestroy() {
        if (TasksEngine.bridge.activity === this) TasksEngine.bridge.activity = null
        super.onDestroy()
    }

    companion object {
        const val EXTRA_TASK_ID = "task_id"
    }
}
