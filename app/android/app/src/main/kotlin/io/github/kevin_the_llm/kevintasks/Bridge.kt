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

/** Answers the calls from Dart (lib/platform/). */
class Bridge(context: Context, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {

    private val mainThread = Handler(Looper.getMainLooper())
    private val diskThread = Executors.newSingleThreadExecutor()
    private val sealedBox = SealedBox(context)
    private val channel = MethodChannel(messenger, CHANNEL)

    /** The screen, or null while there is none. */
    var activity: Activity? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "readSealed" -> answerFromDisk(result) { sealedBox.read(nameIn(call)) }
            "writeSealed" -> answerFromDisk(result) {
                sealedBox.write(nameIn(call), call.argument<String>("text"))
                null
            }
            "clearSealed" -> answerFromDisk(result) {
                sealedBox.clear()
                null
            }
            "openLink" -> result.success(openLink(call.argument<String>("address")!!))
            else -> result.notImplemented()
        }
    }

    private fun nameIn(call: MethodCall): String = call.argument<String>("name")!!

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

    /** Files and the Keystore are too slow for the main thread. */
    private fun answerFromDisk(result: MethodChannel.Result, work: () -> Any?) {
        diskThread.execute {
            try {
                val answer = work()
                mainThread.post { result.success(answer) }
            } catch (error: Exception) {
                val kind = error.javaClass.simpleName
                Log.w(TAG, "A call from Dart failed: $kind")
                mainThread.post { result.error("failed", kind, null) }
            }
        }
    }

    companion object {
        private const val CHANNEL = "io.github.kevin_the_llm.kevintasks/platform"
        private const val TAG = "KevinTasks"
    }
}
