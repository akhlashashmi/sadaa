package com.localecho.app.service

import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.content.ContextCompat
import com.localecho.app.notification.NotificationHelper
import com.localecho.app.worker.NativeQueueSpool
import com.localecho.app.worker.TranscriptionRunner
import com.localecho.app.worker.WorkScheduler
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Dedicated foreground transcription service immune to WorkManager's 10-minute
 * execution timeout wall. Runs [TranscriptionRunner] on a dedicated background
 * thread with live chunk-by-chunk progress notifications and clean `onTimeout`
 * checkpointing on Android 15+.
 */
class TranscriptionService : Service() {

    private val stopping = AtomicBoolean(false)
    @Volatile
    private var workerThread: Thread? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_CANCEL) {
            stopping.set(true)
            TranscriptionRunner.requestCancel()
            stopSelfResult(startId)
            return START_NOT_STICKY
        }

        val pendingCount = NativeQueueSpool.readPendingSorted(this).size.coerceAtLeast(1)
        val notification = NotificationHelper.buildTranscribingNotification(
            this,
            pendingCount = pendingCount,
            chunkDone = 0,
            totalChunks = 0
        )
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NotificationHelper.NOTIFICATION_ID_TRANSCRIBING,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                )
            } else {
                startForeground(NotificationHelper.NOTIFICATION_ID_TRANSCRIBING, notification)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Foreground promotion failed; falling back to WorkManager", e)
            WorkScheduler.enqueueWorkManagerOnly(applicationContext)
            stopSelfResult(startId)
            return START_NOT_STICKY
        }

        if (workerThread?.isAlive == true) {
            return START_REDELIVER_INTENT
        }

        stopping.set(false)
        val modelPath = intent?.getStringExtra(WorkScheduler.KEY_MODEL_PATH)
        val engineType = intent?.getStringExtra(WorkScheduler.KEY_ENGINE_TYPE)
        val threads = if (intent?.hasExtra(WorkScheduler.KEY_THREADS) == true) {
            intent.getIntExtra(WorkScheduler.KEY_THREADS, 4)
        } else null
        val language = intent?.getStringExtra(WorkScheduler.KEY_LANGUAGE)
        val highAccuracy = if (intent?.hasExtra(WorkScheduler.KEY_HIGH_ACCURACY) == true) {
            intent.getBooleanExtra(WorkScheduler.KEY_HIGH_ACCURACY, true)
        } else null

        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val t = Thread({
            try {
                val outcome = TranscriptionRunner.processQueue(
                    context = applicationContext,
                    inputModelPath = modelPath,
                    inputEngineType = engineType,
                    inputThreads = threads,
                    inputLanguage = language,
                    inputHighAccuracy = highAccuracy,
                    shouldStop = { stopping.get() },
                    onProgress = { _, done, total, remaining ->
                        val notif = NotificationHelper.buildTranscribingNotification(
                            applicationContext,
                            pendingCount = remaining,
                            chunkDone = done,
                            totalChunks = total
                        )
                        try {
                            nm.notify(NotificationHelper.NOTIFICATION_ID_TRANSCRIBING, notif)
                        } catch (_: Exception) {
                        }
                    }
                )
                if (outcome == TranscriptionRunner.QueueOutcome.NEEDS_RETRY) {
                    WorkScheduler.enqueueWorkManagerOnly(applicationContext)
                }
            } finally {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                } else {
                    @Suppress("DEPRECATION")
                    stopForeground(true)
                }
                stopSelfResult(startId)
            }
        }, "Sadaa-Transcribe")
        workerThread = t
        t.start()
        return START_REDELIVER_INTENT
    }

    // Android 15+ (API 35) 6-hour dataSync FGS timeout handler: save checkpoint cleanly and yield.
    override fun onTimeout(startId: Int, fgsType: Int) {
        Log.w(TAG, "dataSync timeout reached; checkpointing and scheduling resume.")
        stopping.set(true)
        TranscriptionRunner.requestCancel()
        WorkScheduler.enqueueWorkManagerOnly(applicationContext)
        stopSelfResult(startId)
    }

    override fun onDestroy() {
        stopping.set(true)
        super.onDestroy()
    }

    companion object {
        private const val TAG = "SadaaTxService"
        const val ACTION_RUN = "com.localecho.app.ACTION_RUN_TRANSCRIPTION"
        const val ACTION_CANCEL = "com.localecho.app.ACTION_CANCEL_TRANSCRIPTION"

        fun start(
            context: Context,
            modelPath: String? = null,
            engineType: String? = null,
            threads: Int? = null,
            language: String? = null,
            highAccuracy: Boolean? = null
        ): Boolean {
            return try {
                val intent = Intent(context, TranscriptionService::class.java).apply {
                    action = ACTION_RUN
                    if (!modelPath.isNullOrBlank()) putExtra(WorkScheduler.KEY_MODEL_PATH, modelPath)
                    if (!engineType.isNullOrBlank()) putExtra(WorkScheduler.KEY_ENGINE_TYPE, engineType)
                    if (threads != null) putExtra(WorkScheduler.KEY_THREADS, threads)
                    if (!language.isNullOrBlank()) putExtra(WorkScheduler.KEY_LANGUAGE, language)
                    if (highAccuracy != null) putExtra(WorkScheduler.KEY_HIGH_ACCURACY, highAccuracy)
                }
                ContextCompat.startForegroundService(context, intent)
                true
            } catch (e: Exception) {
                Log.w(TAG, "Could not start TranscriptionService directly: ${e.message}")
                false
            }
        }

        fun cancel(context: Context) {
            TranscriptionRunner.requestCancel()
            try {
                val intent = Intent(context, TranscriptionService::class.java).apply {
                    action = ACTION_CANCEL
                }
                context.startService(intent)
            } catch (_: Exception) {
            }
        }
    }
}
