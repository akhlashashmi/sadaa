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
 * surfaces (persistent notification & floating edge handle) after device reboot,
 * app update, or unexpected OEM task kill.
 */
class QueueRecoveryReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action != Intent.ACTION_BOOT_COMPLETED &&
            action != Intent.ACTION_MY_PACKAGE_REPLACED &&
            action != ACTION_RESTART_HANDLE
        ) {
            return
        }

        val prefs = context.getSharedPreferences(WorkScheduler.PREFS_NAME, Context.MODE_PRIVATE)

        // Salvage any interrupted recordings stranded before reboot/update/kill.
        try {
            com.localecho.app.service.VoiceCaptureService.recoverOrphanedTempFiles(context)
        } catch (e: Exception) {
            Log.w(TAG, "Failed to recover orphaned recordings", e)
        }

        // Resume any pending audio transcriptions stranded before reboot/update.
        if (action != ACTION_RESTART_HANDLE) {
            try {
                val pending = NativeQueueSpool.readPendingSorted(context)
                if (pending.isNotEmpty()) {
                    Log.i(TAG, "Recovering ${pending.size} pending transcription(s) after $action")
                    WorkScheduler.enqueue(context)
                }
            } catch (e: Exception) {
                Log.w(TAG, "Failed to recover transcription queue", e)
            }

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
        }

        // Restore floating edge handle if enabled AND permission is still granted.
        if (prefs.getBoolean(WorkScheduler.PREF_FLOATING_BUBBLE, false) &&
            Settings.canDrawOverlays(context)
        ) {
            try {
                FloatingCaptureService.start(context)
                HandleWatchdogWorker.schedule(context)
            } catch (e: Exception) {
                Log.w(TAG, "Failed to restore edge handle after $action", e)
            }
        }
    }

    companion object {
        private const val TAG = "SadaaRecovery"
        const val ACTION_RESTART_HANDLE = "com.localecho.app.ACTION_RESTART_HANDLE"
    }
}
