package com.localecho.app.service

import android.annotation.SuppressLint
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import android.util.Log
import android.widget.Toast
import androidx.core.content.ContextCompat
import com.localecho.app.audio.WavFileWriter
import com.localecho.app.notification.NotificationHelper
import com.localecho.app.tile.QuickCaptureTileService
import com.localecho.app.widget.QuickCaptureWidgetProvider
import com.localecho.app.worker.NativeQueueSpool
import com.localecho.app.worker.WorkScheduler
import java.io.File
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.sqrt

/**
 * Enterprise-grade foreground microphone capture service built for zero lost audio:
 * - PARTIAL_WAKE_LOCK keeps CPU active so long ideation sessions never stall in Doze.
 * - URGENT_AUDIO thread priority + 4x buffer prevent dropped PCM frames under CPU load.
 * - Periodic 2-second WAV header checkpoints ensure even an abrupt kill leaves valid audio.
 * - Automatic orphan recovery salvages interrupted `.wav.tmp` recordings instead of deleting them.
 * - Live amplitude stream feeds the floating Wispr Flow-style pill waveform in real time.
 * - Never dies silently: surfaces clear notifications/toasts on any permission or FGS error.
 */
class VoiceCaptureService : Service() {

    private var audioRecord: AudioRecord? = null
    private var recordingThread: Thread? = null
    private var wavWriter: WavFileWriter? = null
    private var currentRecordingId: String? = null
    private var currentFinalFile: File? = null
    private var startTimeMs: Long = 0L
    private var wakeLock: PowerManager.WakeLock? = null
    private val isRecordingFlag = AtomicBoolean(false)
    private val isFinalizing = AtomicBoolean(false)
    private val mainHandler = Handler(Looper.getMainLooper())

    private var audioManager: AudioManager? = null
    private var focusRequest: AudioFocusRequest? = null

    private val audioFocusListener = AudioManager.OnAudioFocusChangeListener { change ->
        // Only finalize on permanent loss (e.g., phone call / another recorder taking over).
        // Ignore transient ducking from notification chimes so ideation is never cut off.
        if (change == AudioManager.AUDIOFOCUS_LOSS) {
            if (isRecordingFlag.get()) {
                Log.i(TAG, "Permanent audio focus loss; saving recording safely.")
                stopCaptureSession(interruptedByAudioLoss = true)
                stopSelf()
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                val id = intent.getStringExtra(EXTRA_RECORDING_ID) ?: UUID.randomUUID().toString()
                startCaptureSession(id)
            }
            ACTION_STOP -> {
                if (isRecordingFlag.get() || audioRecord != null) {
                    stopCaptureSession()
                }
                stopSelf()
            }
            ACTION_TOGGLE -> {
                if (isCapturing) {
                    stopCaptureSession()
                    stopSelf()
                } else {
                    startCaptureSession(UUID.randomUUID().toString())
                }
            }
            else -> {
                if (!isCapturing) {
                    startCaptureSession(UUID.randomUUID().toString())
                }
            }
        }
        return START_NOT_STICKY
    }

    private fun reportFailure(message: String) {
        isRecordingFlag.set(false)
        isCapturingGlobal = false
        activeRecordingId = null
        captureStartTimeMs = 0L
        releaseWakeLock()
        notifyExternalUiState(false)
        emitEvent(mapOf("type" to "error", "message" to message))
        NotificationHelper.postCaptureErrorNotification(applicationContext, message)
        mainHandler.post {
            Toast.makeText(applicationContext, message, Toast.LENGTH_SHORT).show()
        }
    }

    @SuppressLint("MissingPermission")
    private fun startCaptureSession(recordingId: String) {
        if (!isRecordingFlag.compareAndSet(false, true)) {
            return
        }

        val notification = NotificationHelper.buildRecordingNotification(this)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NotificationHelper.NOTIFICATION_ID_CAPTURE,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                )
            } else {
                startForeground(NotificationHelper.NOTIFICATION_ID_CAPTURE, notification)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Unable to start foreground microphone service", e)
            reportFailure("Could not access microphone in background. Open Sadaa once to grant permission.")
            stopSelf()
            return
        }

        val channelConfig = AudioFormat.CHANNEL_IN_MONO
        val encoding = AudioFormat.ENCODING_PCM_16BIT
        val minBuffer = AudioRecord.getMinBufferSize(
            WavFileWriter.SAMPLE_RATE_HZ,
            channelConfig,
            encoding
        )
        if (minBuffer <= 0) {
            Log.e(TAG, "AudioRecord returned invalid minBufferSize: $minBuffer")
            reportFailure("Microphone buffer unavailable. Close other recording apps and retry.")
            stopSelf()
            return
        }

        // Generous ~0.5s buffer safety cushion so concurrent transcription never drops frames.
        val bufferSize = maxOf(minBuffer * 4, 16384)
        val recorder = try {
            AudioRecord(
                MediaRecorder.AudioSource.MIC,
                WavFileWriter.SAMPLE_RATE_HZ,
                channelConfig,
                encoding,
                bufferSize
            )
        } catch (e: SecurityException) {
            Log.e(TAG, "RECORD_AUDIO permission missing", e)
            reportFailure("Allow microphone permission in Sadaa to record.")
            stopSelf()
            return
        } catch (e: Exception) {
            Log.e(TAG, "AudioRecord constructor failed", e)
            reportFailure("Microphone is currently busy.")
            stopSelf()
            return
        }

        if (recorder.state != AudioRecord.STATE_INITIALIZED) {
            recorder.release()
            reportFailure("Failed to initialize microphone. Retry in a moment.")
            stopSelf()
            return
        }

        acquireWakeLock()
        requestAudioFocus()

        val recordingsDir = File(filesDir, "recordings").apply { mkdirs() }
        // Salvage any interrupted recordings instead of deleting them!
        recoverOrphanedTempFiles(applicationContext, recordingsDir)

        val tmpFile = File(recordingsDir, "raw_$recordingId.wav.tmp")
        val finalFile = File(recordingsDir, "raw_$recordingId.wav")
        val writer = WavFileWriter(tmpFile)
        writer.open()

        currentRecordingId = recordingId
        currentFinalFile = finalFile
        wavWriter = writer
        audioRecord = recorder
        startTimeMs = System.currentTimeMillis()
        captureStartTimeMs = startTimeMs
        activeRecordingId = recordingId
        isCapturingGlobal = true

        notifyExternalUiState(true)
        emitEvent(
            mapOf(
                "type" to "capture_started",
                "recordingId" to recordingId,
                "durationMs" to 0L
            )
        )

        try {
            recorder.startRecording()
        } catch (e: Exception) {
            Log.e(TAG, "AudioRecord.startRecording failed", e)
            writer.abortAndDelete()
            recorder.release()
            abandonAudioFocus()
            reportFailure("Could not start microphone capture.")
            stopSelf()
            return
        }

        val workerThread = Thread({
            try {
                Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
            } catch (_: Exception) {
            }

            val pcmBuffer = ByteArray(bufferSize)
            var lastEmitMs = 0L
            var lastCheckpointMs = System.currentTimeMillis()

            while (isRecordingFlag.get()) {
                val bytesRead = recorder.read(pcmBuffer, 0, pcmBuffer.size)
                if (bytesRead > 0) {
                    writer.writePcm(pcmBuffer, bytesRead)

                    val now = System.currentTimeMillis()
                    if (now - lastEmitMs >= 90L) {
                        lastEmitMs = now
                        val amplitude = computeRmsAmplitude(pcmBuffer, bytesRead)
                        FloatingCaptureService.updateAmplitude(amplitude.toFloat())
                        emitEvent(
                            mapOf(
                                "type" to "capture_tick",
                                "recordingId" to recordingId,
                                "durationMs" to (now - startTimeMs),
                                "amplitude" to amplitude
                            )
                        )
                    }

                    // Flush & patch WAV header every 2 seconds for crash-proof audio safety.
                    if (now - lastCheckpointMs >= CHECKPOINT_INTERVAL_MS) {
                        lastCheckpointMs = now
                        writer.checkpointHeader()
                    }
                } else if (bytesRead < 0) {
                    Log.w(TAG, "AudioRecord.read error code: $bytesRead")
                    if (isRecordingFlag.get()) {
                        mainHandler.post {
                            if (isRecordingFlag.get()) {
                                stopCaptureSession(interruptedByAudioLoss = true)
                                stopSelf()
                            }
                        }
                    }
                    break
                }
            }
        }, "Sadaa-AudioRecord")
        recordingThread = workerThread
        workerThread.start()
    }

    private fun stopCaptureSession(interruptedByAudioLoss: Boolean = false): Map<String, Any>? {
        if (!isFinalizing.compareAndSet(false, true)) {
            return null
        }
        try {
            val wasRecording = isRecordingFlag.getAndSet(false)
            val recorder = audioRecord
            val thread = recordingThread
            val writer = wavWriter
            val id = currentRecordingId
            val finalFile = currentFinalFile
            val started = startTimeMs

            audioRecord = null
            recordingThread = null
            wavWriter = null
            currentRecordingId = null
            currentFinalFile = null
            activeRecordingId = null
            captureStartTimeMs = 0L
            isCapturingGlobal = false

            if (!wasRecording && recorder == null) {
                return null
            }

            try {
                recorder?.stop()
            } catch (_: Exception) {
            }
            try {
                thread?.join(1800L)
            } catch (_: Exception) {
            }
            try {
                recorder?.release()
            } catch (_: Exception) {
            }
            abandonAudioFocus()
            releaseWakeLock()
            FloatingCaptureService.updateAmplitude(0f)

            val elapsedMs = (System.currentTimeMillis() - started).coerceAtLeast(0L)
            val pcmDurationMs = if (writer != null) writer.bytesWritten / 32L else 0L
            val durationMs = maxOf(pcmDurationMs, elapsedMs)

            notifyExternalUiState(false)

            // Minimum Duration Guard: discard accidental pocket-taps (< 500ms).
            if (id == null || finalFile == null || writer == null || durationMs < MIN_DURATION_MS) {
                writer?.abortAndDelete()
                val abortedResult = mapOf<String, Any>(
                    "id" to (id ?: ""),
                    "audioPath" to "",
                    "durationMs" to durationMs,
                    "fileSizeBytes" to 0L,
                    "aborted" to true
                )
                lastStopResult = abortedResult
                emitEvent(
                    mapOf(
                        "type" to "capture_aborted",
                        "recordingId" to (id ?: ""),
                        "durationMs" to durationMs,
                        "message" to "Recording shorter than 0.5s discarded."
                    )
                )
                return abortedResult
            }

            val finalSize = writer.finalizeTo(finalFile)
            val createdAt = System.currentTimeMillis()
            NativeQueueSpool.enqueuePending(
                context = applicationContext,
                id = id,
                audioPath = finalFile.absolutePath,
                durationMs = durationMs,
                fileSizeBytes = finalSize,
                createdAt = createdAt
            )

            // Immediately enqueue expedited WorkManager transcription job.
            WorkScheduler.enqueue(applicationContext)

            if (interruptedByAudioLoss) {
                NotificationHelper.postRecoveredRecordingNotification(
                    applicationContext,
                    "Recording interrupted by another app or call — saved safely and queued."
                )
            }

            val result = mapOf<String, Any>(
                "id" to id,
                "audioPath" to finalFile.absolutePath,
                "durationMs" to durationMs,
                "fileSizeBytes" to finalSize,
                "createdAt" to createdAt
            )
            lastStopResult = result
            emitEvent(
                mapOf(
                    "type" to "capture_stopped",
                    "recordingId" to id,
                    "audioPath" to finalFile.absolutePath,
                    "durationMs" to durationMs,
                    "fileSizeBytes" to finalSize,
                    "createdAt" to createdAt
                )
            )
            return result
        } finally {
            isFinalizing.set(false)
            releaseWakeLock()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        }
    }

    private fun acquireWakeLock() {
        try {
            if (wakeLock?.isHeld == true) return
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "Sadaa::CaptureWakeLock"
            ).apply {
                setReferenceCounted(false)
                acquire(CAPTURE_WAKE_LOCK_TIMEOUT_MS)
            }
        } catch (_: Exception) {
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Exception) {
        }
        wakeLock = null
    }

    private fun requestAudioFocus() {
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            audioManager = am
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
                    .setOnAudioFocusChangeListener(audioFocusListener)
                    .build()
                focusRequest = req
                am.requestAudioFocus(req)
            } else {
                @Suppress("DEPRECATION")
                am.requestAudioFocus(
                    audioFocusListener,
                    AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK
                )
            }
        } catch (_: Exception) {
        }
    }

    private fun abandonAudioFocus() {
        try {
            val am = audioManager ?: return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                focusRequest?.let { am.abandonAudioFocusRequest(it) }
                focusRequest = null
            } else {
                @Suppress("DEPRECATION")
                am.abandonAudioFocus(audioFocusListener)
            }
        } catch (_: Exception) {
        }
    }

    private fun computeRmsAmplitude(buffer: ByteArray, length: Int): Double {
        if (length < 2) return 0.0
        var sumSquares = 0.0
        val sampleCount = length / 2
        var i = 0
        while (i + 1 < length) {
            val lo = buffer[i].toInt() and 0xFF
            val hi = buffer[i + 1].toInt()
            val sample = ((hi shl 8) or lo).toShort().toDouble() / 32768.0
            sumSquares += sample * sample
            i += 2
        }
        return (sqrt(sumSquares / sampleCount) * 3.4).coerceIn(0.0, 1.0)
    }

    private fun notifyExternalUiState(capturing: Boolean) {
        try {
            QuickCaptureWidgetProvider.updateAllWidgets(applicationContext, capturing)
        } catch (_: Exception) {
        }
        try {
            QuickCaptureTileService.requestTileSync(applicationContext)
        } catch (_: Exception) {
        }
        try {
            FloatingCaptureService.notifyStateChanged(applicationContext)
        } catch (_: Exception) {
        }
        try {
            val prefs = getSharedPreferences(WorkScheduler.PREFS_NAME, Context.MODE_PRIVATE)
            if (prefs.getBoolean(WorkScheduler.PREF_PERSISTENT_NOTIFICATION, false)) {
                NotificationHelper.postPersistentQuickCaptureNotification(
                    applicationContext,
                    isRecording = capturing,
                    isTranscribing = FloatingCaptureService.isTranscribingGlobal
                )
            }
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() {
        if (isRecordingFlag.get() || audioRecord != null) {
            stopCaptureSession()
        }
        releaseWakeLock()
        super.onDestroy()
    }

    companion object {
        private const val TAG = "SadaaCapture"
        private const val MIN_DURATION_MS = 500L
        private const val CHECKPOINT_INTERVAL_MS = 2000L
        private const val CAPTURE_WAKE_LOCK_TIMEOUT_MS = 60L * 60L * 1000L

        const val ACTION_START = "com.localecho.app.ACTION_START_CAPTURE"
        const val ACTION_STOP = "com.localecho.app.ACTION_STOP_CAPTURE"
        const val ACTION_TOGGLE = "com.localecho.app.ACTION_TOGGLE_CAPTURE"
        const val EXTRA_RECORDING_ID = "recording_id"

        @Volatile
        var isCapturingGlobal: Boolean = false
            private set

        @Volatile
        var captureStartTimeMs: Long = 0L
            private set

        @Volatile
        var activeRecordingId: String? = null
            private set

        @Volatile
        var lastStopResult: Map<String, Any>? = null
            private set

        @Volatile
        var eventListener: ((Map<String, Any>) -> Unit)? = null

        val isCapturing: Boolean
            get() = isCapturingGlobal

        private fun emitEvent(event: Map<String, Any>) {
            eventListener?.invoke(event)
        }

        fun emitExternalEvent(event: Map<String, Any>) {
            eventListener?.invoke(event)
        }

        /**
         * Recovers orphaned `.wav.tmp` files left after an unexpected OS kill or reboot
         * so spoken ideation is never silently discarded.
         */
        fun recoverOrphanedTempFiles(context: Context, dir: File? = null): Int {
            val recordingsDir = dir ?: File(context.filesDir, "recordings")
            if (!recordingsDir.isDirectory) return 0
            val activeId = activeRecordingId
            val cutoff = System.currentTimeMillis() - 60_000L
            var recovered = 0

            recordingsDir.listFiles { f ->
                f.isFile &&
                    f.name.endsWith(".wav.tmp") &&
                    f.lastModified() < cutoff &&
                    (activeId == null || !f.name.contains(activeId))
            }?.forEach { tmpFile ->
                try {
                    val baseName = tmpFile.name.removePrefix("raw_").removeSuffix(".wav.tmp")
                    val id = baseName.ifBlank { UUID.randomUUID().toString() }
                    val finalFile = File(recordingsDir, "raw_$id.wav")
                    val repaired = WavFileWriter.repairOrphanedTmp(tmpFile, finalFile)
                    if (repaired != null) {
                        val (finalSize, durationMs) = repaired
                        NativeQueueSpool.enqueuePending(
                            context = context.applicationContext,
                            id = id,
                            audioPath = finalFile.absolutePath,
                            durationMs = durationMs,
                            fileSizeBytes = finalSize,
                            createdAt = tmpFile.lastModified()
                        )
                        recovered++
                    } else {
                        // Tiny sub-1s residue from an aborted tap.
                        tmpFile.delete()
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "Failed recovering orphan ${tmpFile.name}", e)
                }
            }

            if (recovered > 0) {
                WorkScheduler.enqueue(context.applicationContext)
                NotificationHelper.postRecoveredRecordingNotification(
                    context.applicationContext,
                    "Recovered $recovered interrupted voice note(s) and queued for transcription."
                )
            }
            return recovered
        }

        fun startCapture(context: Context): String {
            val recordingId = UUID.randomUUID().toString()
            activeRecordingId = recordingId
            lastStopResult = null
            val intent = Intent(context, VoiceCaptureService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_RECORDING_ID, recordingId)
            }
            ContextCompat.startForegroundService(context, intent)
            return recordingId
        }

        fun stopCapture(context: Context) {
            val intent = Intent(context, VoiceCaptureService::class.java).apply {
                action = ACTION_STOP
            }
            try {
                context.startService(intent)
            } catch (_: Exception) {
                try {
                    ContextCompat.startForegroundService(context, intent)
                } catch (_: Exception) {
                }
            }
        }

        fun toggleCapture(context: Context) {
            if (isCapturingGlobal) {
                stopCapture(context)
            } else {
                startCapture(context)
            }
        }
    }
}
