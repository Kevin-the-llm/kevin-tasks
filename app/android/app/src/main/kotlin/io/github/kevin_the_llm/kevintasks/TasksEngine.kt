package io.github.kevin_the_llm.kevintasks

import android.content.Context
import io.flutter.embedding.engine.FlutterEngine
import io.github.kevin_the_llm.sharedlogin.LoginProvider
import io.github.kevin_the_llm.signin.KevinEngine

/**
 * The app's one Flutter engine, with the bridge that Dart needs. Whatever starts
 * the engine has to do it here. Use it on the main thread only.
 */
object TasksEngine {
    lateinit var bridge: Bridge
        private set

    fun get(context: Context): FlutterEngine {
        val engine = KevinEngine.get(context)
        // Dart's main() runs after this, so its first calls find the bridge.
        if (!::bridge.isInitialized) {
            bridge = Bridge(context.applicationContext, engine.dartExecutor.binaryMessenger)
        }
        return engine
    }
}

/** Lets the other Kevin apps on this phone use this app's login. */
class TasksLoginProvider : LoginProvider() {
    override fun startEngine(context: Context) {
        TasksEngine.get(context)
    }
}
