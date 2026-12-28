package io.github.kevin_the_llm.kevintasks

import android.content.Context
import android.os.Bundle
import io.flutter.embedding.engine.FlutterEngine
import io.github.kevin_the_llm.signin.KevinActivity

class MainActivity : KevinActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine = TasksEngine.get(context)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        TasksEngine.bridge.activity = this
    }

    override fun onDestroy() {
        if (TasksEngine.bridge.activity === this) TasksEngine.bridge.activity = null
        super.onDestroy()
    }
}
