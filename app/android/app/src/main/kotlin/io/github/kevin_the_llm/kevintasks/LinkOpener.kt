package io.github.kevin_the_llm.kevintasks

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Answers the calls of lib/platform/link_opener_android.dart. */
class LinkOpener(private val screen: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "io.github.kevin_the_llm.kevintasks/links")

    init {
        channel.setMethodCallHandler(this)
    }

    fun close() = channel.setMethodCallHandler(null)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "open") {
            result.success(open(Uri.parse(call.arguments<String>())))
        } else {
            result.notImplemented()
        }
    }

    /** Opens a web address in the browser. Another kind could start any app. */
    private fun open(address: Uri): Boolean {
        if (address.scheme != "https" && address.scheme != "http") return false
        val intent = Intent(Intent.ACTION_VIEW, address).addCategory(Intent.CATEGORY_BROWSABLE)
        return try {
            screen.startActivity(intent)
            true
        } catch (error: ActivityNotFoundException) {
            false
        }
    }
}
