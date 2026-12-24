package com.localecho.app.worker

import android.content.Context
import android.util.Log
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import com.localecho.app.notification.NotificationHelper
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Fallback WorkManager entry point (e.g., after reboot/Doze when starting a foreground
 * `dataSync` service directly may be restricted). Delegates to the shared checkpointed
 * [TranscriptionRunner] and respects cooperative cancellation between chunks.
 */
class TranscriptionWorker(
    appContext: Context,
    workerParams: WorkerParameters
) : CoroutineWorker(appContext, workerParams) {

    // Legacy JNI signature kept solely in case an older caller references it.
    private external fun nativeTranscribe(
        modelPath: String,
        wavPath: String,
        threads: Int,
        language: String,
        highAccuracy: Boolean
    ): String

    override suspend fun getForegroundInfo(): androidx.work.ForegroundInfo {
        val count = NativeQueueSpool.readPendingSorted(applicationContext).size.coerceAtLeast(1)
        val notification = NotificationHelper.buildTranscribingNotification(
            applicationContext,
            pendingCount = count,
            chunkDone = TranscriptionRunner.activeChunkIndex,
            totalChunks = TranscriptionRunner.activeTotalChunks
        )
        return if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q) {
            androidx.work.ForegroundInfo(
                NotificationHelper.NOTIFICATION_ID_TRANSCRIBING,
                notification,
                android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            )
        } else {
            androidx.work.ForegroundInfo(
                NotificationHelper.NOTIFICATION_ID_TRANSCRIBING,
                notification
            )
        }
    }

    override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
        try {
            setForeground(getForegroundInfo())
        } catch (e: Exception) {
            Log.w(TAG, "setForeground unavailable: ${e.message}")
        }

        val outcome = TranscriptionRunner.processQueue(
            context = applicationContext,
            inputModelPath = inputData.getString(WorkScheduler.KEY_MODEL_PATH),
            inputEngineType = inputData.getString(WorkScheduler.KEY_ENGINE_TYPE),
            inputThreads = inputData.getInt(WorkScheduler.KEY_THREADS, -1).takeIf { it > 0 },
            inputLanguage = inputData.getString(WorkScheduler.KEY_LANGUAGE),
            inputHighAccuracy = if (inputData.keyValueMap.containsKey(WorkScheduler.KEY_HIGH_ACCURACY)) {
                inputData.getBoolean(WorkScheduler.KEY_HIGH_ACCURACY, true)
            } else null,
            shouldStop = { isStopped }
        )

        when (outcome) {
            TranscriptionRunner.QueueOutcome.NEEDS_RETRY,
            TranscriptionRunner.QueueOutcome.STOPPED_EARLY -> Result.retry()
            TranscriptionRunner.QueueOutcome.COMPLETED,
            TranscriptionRunner.QueueOutcome.BUSY -> Result.success()
        }
    }

    companion object {
        private const val TAG = "SadaaTxWorker"
    }
}
