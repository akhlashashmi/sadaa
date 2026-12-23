package com.localecho.app.worker

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.util.Log
import com.localecho.app.notification.NotificationHelper
import com.localecho.app.service.FloatingCaptureService

/**
 * Resumes pending offline transcriptions and restores user-enabled background capture
 * surfaces (persistent notification & floating bubble) after device reboot or app update.
 */
class QueueRecoveryReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action != Intent.ACTION_BOOT_COMPLETED && action != Intent.ACTION_MY_PACKAGE_REPLACED) {
            return
        }

        val prefs = context.getSharedPreferences(WorkScheduler.PREFS_NAME, Context.MODE_PRIVATE)

        // Salvage any interrupted recordings stranded before reboot/update.
        try {
            com.localecho.app.service.VoiceCaptureService.recoverOrphanedTempFiles(context)
        } catch (e: Exception) {
            Log.w(TAG, "Failed to recover orphaned recordings", e)
        }

        // Resume any pending audio transcriptions stranded before reboot/update.
        try {
            val pending = NativeQueueSpool.readPendingSorted(context)
            if (pending.isNotEmpty()) {
                Log.i(TAG, "Recovering ${pending.size} pending transcription(s) after $action")
                WorkScheduler.enqueue(context)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed to recover transcription queue", e)
        }

        // Restore persistent quick-capture notification if enabled.
        if (prefs.getBoolean(WorkScheduler.PREF_PERSISTENT_NOTIFICATION, false)) {
            try {
                NotificationHelper.postPersistentQuickCaptureNotification(
                    context,
                    isRecording = false,
                    isTranscribing = false
                )
            } catch (e: Exception) {
                Log.w(TAG, "Failed to restore persistent capture notification", e)
            }
        }

        // Restore floating overlay toggle if enabled AND permission is still granted.
        if (prefs.getBoolean(WorkScheduler.PREF_FLOATING_BUBBLE, false) &&
            Settings.canDrawOverlays(context)
        ) {
            try {
                FloatingCaptureService.start(context)
            } catch (e: Exception) {
                Log.w(TAG, "Failed to restore floating bubble after $action", e)
            }
        }
    }

    companion object {
        private const val TAG = "LocalEchoRecovery"
    }
}
