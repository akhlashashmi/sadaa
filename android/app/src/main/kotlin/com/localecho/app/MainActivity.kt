package com.localecho.app

import android.content.Context
import android.content.Intent
import android.provider.Settings
import com.localecho.app.channel.PlatformBridge
import com.localecho.app.service.FloatingCaptureService
import com.localecho.app.worker.HandleWatchdogWorker
import com.localecho.app.worker.NativeQueueSpool
import com.localecho.app.worker.TranscriptionRunner
import com.localecho.app.worker.WorkScheduler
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

    override fun onResume() {
        super.onResume()
        val prefs = getSharedPreferences(WorkScheduler.PREFS_NAME, Context.MODE_PRIVATE)
        if (prefs.getBoolean(WorkScheduler.PREF_FLOATING_BUBBLE, false) &&
            Settings.canDrawOverlays(this) &&
            !FloatingCaptureService.isRunning
        ) {
            try {
                FloatingCaptureService.start(applicationContext)
                HandleWatchdogWorker.schedule(applicationContext)
            } catch (_: Exception) {
            }
        }
        try {
            val pending = NativeQueueSpool.readPendingSorted(applicationContext)
            if (pending.isNotEmpty() && !TranscriptionRunner.isRunning) {
                WorkScheduler.enqueue(applicationContext)
            }
        } catch (_: Exception) {
        }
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
