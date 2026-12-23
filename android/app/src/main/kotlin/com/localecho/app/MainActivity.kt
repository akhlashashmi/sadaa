package com.localecho.app

import android.content.Intent
import com.localecho.app.channel.PlatformBridge
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var platformBridge: PlatformBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        platformBridge = PlatformBridge(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger
        ).also { it.attachActivity(this) }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        val handled = platformBridge?.onActivityResult(requestCode, resultCode, data) ?: false
        if (!handled) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        platformBridge?.attachActivity(null)
        platformBridge?.dispose()
        platformBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
