package io.github.kevin_the_llm.kevintasks

import io.flutter.embedding.engine.FlutterEngine
import io.github.kevin_the_llm.signin.KevinActivity

class MainActivity : KevinActivity() {
    private var linkOpener: LinkOpener? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        linkOpener = LinkOpener(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        linkOpener?.close()
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
