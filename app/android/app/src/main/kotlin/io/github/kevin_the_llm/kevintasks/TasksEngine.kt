package io.github.kevin_the_llm.kevintasks

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.github.kevin_the_llm.sharedlogin.LoginProvider
import io.github.kevin_the_llm.signin.KevinEngine
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * The app's one Flutter engine, with the bridge that Dart needs. Whatever starts
 * the engine has to do it here. Use it on the main thread only, but for syncAndWait.
 */
object TasksEngine {
    /** Android gives a receiver ten seconds. */
    private const val LONGEST_WAIT_SECONDS = 8L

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

    /**
     * Asks Dart to sync, and waits a little, so that Android lets it finish. Call
     * it off the main thread.
     */
    fun syncAndWait(context: Context) {
        val isDone = CountDownLatch(1)
        Handler(Looper.getMainLooper()).post {
            get(context)
            bridge.sync { isDone.countDown() }
        }
        isDone.await(LONGEST_WAIT_SECONDS, TimeUnit.SECONDS)
    }
}

/** Lets the other Kevin apps on this phone use this app's login. */
class TasksLoginProvider : LoginProvider() {
    override fun startEngine(context: Context) {
        TasksEngine.get(context)
    }
}
