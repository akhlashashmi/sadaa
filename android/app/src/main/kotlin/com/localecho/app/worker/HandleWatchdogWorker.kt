package com.localecho.app.worker

import android.content.Context
import android.provider.Settings
import android.util.Log
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.localecho.app.service.FloatingCaptureService
import java.util.concurrent.TimeUnit

/**
 * Lightweight 15-minute watchdog ensuring:
 * 1. The edge capture handle is revived if an aggressive OEM task killer stopped it.
 * 2. Any pending transcriptions left in `pending_queue` are never forgotten.
 */
class HandleWatchdogWorker(
    appContext: Context,
    params: WorkerParameters
) : CoroutineWorker(appContext, params) {

    override suspend fun doWork(): Result {
        val prefs = applicationContext.getSharedPreferences(WorkScheduler.PREFS_NAME, Context.MODE_PRIVATE)
        val handleEnabled = prefs.getBoolean(WorkScheduler.PREF_FLOATING_BUBBLE, false)

        if (handleEnabled && Settings.canDrawOverlays(applicationContext) && !FloatingCaptureService.isRunning) {
            Log.i(TAG, "Watchdog reviving FloatingCaptureService.")
            try {
                FloatingCaptureService.start(applicationContext)
            } catch (e: Exception) {
                Log.w(TAG, "Watchdog could not revive handle: ${e.message}")
            }
        }

        try {
            val pending = NativeQueueSpool.readPendingSorted(applicationContext)
            if (pending.isNotEmpty() && !TranscriptionRunner.isRunning) {
                Log.i(TAG, "Watchdog resuming ${pending.size} pending transcription(s).")
                WorkScheduler.enqueueWorkManagerOnly(applicationContext)
            }
        } catch (_: Exception) {
        }

        return Result.success()
    }

    companion object {
        private const val TAG = "SadaaWatchdog"
        private const val UNIQUE_NAME = "sadaa_reliability_watchdog"

        fun schedule(context: Context) {
            val request = PeriodicWorkRequestBuilder<HandleWatchdogWorker>(
                15,
                TimeUnit.MINUTES
            ).build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                UNIQUE_NAME,
                ExistingPeriodicWorkPolicy.KEEP,
                request
            )
        }

        fun cancelIfUnused(context: Context) {
            val prefs = context.getSharedPreferences(WorkScheduler.PREFS_NAME, Context.MODE_PRIVATE)
            if (!prefs.getBoolean(WorkScheduler.PREF_FLOATING_BUBBLE, false)) {
                WorkManager.getInstance(context).cancelUniqueWork(UNIQUE_NAME)
            }
        }
    }
}
