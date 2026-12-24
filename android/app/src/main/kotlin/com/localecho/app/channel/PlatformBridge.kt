package com.localecho.app.channel

import android.content.Context
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import com.localecho.app.hardware.HardwareProfiler
import com.localecho.app.service.VoiceCaptureService
import com.localecho.app.worker.WorkScheduler
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Registers MethodChannel (`com.localecho.app/native_bridge`) and
 * EventChannel (`com.localecho.app/capture_events`) per SRS Section 8.1.
 */
class PlatformBridge(
    private val context: Context,
    messenger: BinaryMessenger
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL_NAME)
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL_NAME)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var mediaPlayer: MediaPlayer? = null
    private var playbackTicker: Runnable? = null
    private var activityRef: java.lang.ref.WeakReference<android.app.Activity>? = null
    private var pendingBackupPickResult: MethodChannel.Result? = null

    fun attachActivity(activity: android.app.Activity?) {
        activityRef = activity?.let { java.lang.ref.WeakReference(it) }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?): Boolean {
        if (requestCode != REQ_PICK_BACKUP_ZIP) return false
        val pending = pendingBackupPickResult ?: return true
        pendingBackupPickResult = null

        val uri = if (resultCode == android.app.Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            pending.success(null)
            return true
        }

        Thread {
            try {
                val importsDir = File(context.cacheDir, "imports")
                if (!importsDir.exists()) importsDir.mkdirs()
                val outFile = File(importsDir, "backup_import_${System.currentTimeMillis()}.zip")
                context.contentResolver.openInputStream(uri)?.use { input ->
                    outFile.outputStream().use { output ->
                        input.copyTo(output, bufferSize = 64 * 1024)
                    }
                } ?: throw IllegalStateException("Unable to read selected backup file.")
                mainHandler.post { pending.success(outFile.absolutePath) }
            } catch (e: Exception) {
                mainHandler.post {
                    pending.error("IMPORT_PICK_ERROR", e.message ?: "Failed to read backup ZIP.", null)
                }
            }
        }.start()
        return true
    }

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
        VoiceCaptureService.eventListener = { event ->
            mainHandler.post {
                eventSink?.success(event)
            }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getDeviceProfile" -> {
                try {
                    result.success(HardwareProfiler.getProfile(context))
                } catch (e: Exception) {
                    result.error("PROFILE_ERROR", e.message, null)
                }
            }

            "startCapture" -> {
                try {
                    val recordingId = VoiceCaptureService.startCapture(context)
                    result.success(recordingId)
                } catch (e: Exception) {
                    result.error("START_CAPTURE_ERROR", e.message, null)
                }
            }

            "stopCapture" -> {
                try {
                    VoiceCaptureService.stopCapture(context)
                    // Wait briefly on a background thread for the 44-byte WAV header flush.
                    Thread {
                        var waited = 0
                        while (VoiceCaptureService.isCapturing && waited < 2500) {
                            Thread.sleep(50)
                            waited += 50
                        }
                        // Give service finalize a short window to publish lastStopResult.
                        var resultWait = 0
                        while (VoiceCaptureService.lastStopResult == null && resultWait < 1000) {
                            Thread.sleep(25)
                            resultWait += 25
                        }
                        val stopMap = VoiceCaptureService.lastStopResult ?: mapOf(
                            "id" to "",
                            "audioPath" to "",
                            "durationMs" to 0L,
                            "fileSizeBytes" to 0L
                        )
                        mainHandler.post { result.success(stopMap) }
                    }.start()
                } catch (e: Exception) {
                    result.error("STOP_CAPTURE_ERROR", e.message, null)
                }
            }

            "enqueueTranscription" -> {
                try {
                    val modelPath = call.argument<String>("modelPath")
                    val engineType = call.argument<String>("engineType")
                    val threads = call.argument<Int>("threads")
                    val language = call.argument<String>("language")
                    val highAccuracy = call.argument<Boolean>("highAccuracy")
                    val enqueued = WorkScheduler.enqueue(
                        context,
                        modelPath = modelPath,
                        threads = threads,
                        language = language,
                        highAccuracy = highAccuracy,
                        engineType = engineType
                    )
                    result.success(enqueued)
                } catch (e: Exception) {
                    result.error("ENQUEUE_ERROR", e.message, null)
                }
            }

            "isCapturing" -> {
                result.success(VoiceCaptureService.isCapturing)
            }

            "syncNativeConfig" -> {
                try {
                    val prefs = context.getSharedPreferences(
                        WorkScheduler.PREFS_NAME,
                        Context.MODE_PRIVATE
                    )
                    val editor = prefs.edit()
                    call.argument<String>("modelPath")?.let {
                        editor.putString(WorkScheduler.PREF_MODEL_PATH, it)
                    }
                    call.argument<String>("engineType")?.let {
                        editor.putString(WorkScheduler.PREF_ENGINE_TYPE, it)
                    }
                    call.argument<Int>("threads")?.let {
                        editor.putInt(WorkScheduler.PREF_THREADS, it.coerceIn(1, 8))
                    }
                    call.argument<Boolean>("deleteAudioAfterTranscribe")?.let {
                        editor.putBoolean(WorkScheduler.PREF_DELETE_AUDIO, it)
                    }
                    call.argument<String>("language")?.let {
                        editor.putString(WorkScheduler.PREF_LANGUAGE, it)
                    }
                    call.argument<Boolean>("highAccuracy")?.let {
                        editor.putBoolean(WorkScheduler.PREF_HIGH_ACCURACY, it)
                    }
                    call.argument<String>("dbPath")?.let {
                        editor.putString(WorkScheduler.PREF_DB_PATH, it)
                    }
                    editor.apply()
                    result.success(null)
                } catch (e: Exception) {
                    result.error("SYNC_ERROR", e.message, null)
                }
            }

            "drainQueueEvents" -> {
                try {
                    result.success(com.localecho.app.worker.NativeQueueSpool.drainSnapshot(context))
                } catch (e: Exception) {
                    result.error("DRAIN_ERROR", e.message, null)
                }
            }

            "ackCompletedEvents" -> {
                try {
                    val ids = call.argument<List<String>>("ids") ?: emptyList()
                    com.localecho.app.worker.NativeQueueSpool.acknowledgeCompleted(context, ids)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("ACK_ERROR", e.message, null)
                }
            }

            "removeQueuedRecording" -> {
                try {
                    val id = call.argument<String>("id") ?: ""
                    if (id.isNotBlank()) {
                        com.localecho.app.worker.NativeQueueSpool.removeEverywhere(context, id)
                        com.localecho.app.worker.TranscriptionRunner.deleteCheckpoint(context, id)
                    }
                    result.success(null)
                } catch (e: Exception) {
                    result.error("REMOVE_QUEUED_ERROR", e.message, null)
                }
            }

            "getTranscriptionStatus" -> {
                result.success(com.localecho.app.worker.TranscriptionRunner.getStatusMap())
            }

            "cancelTranscription" -> {
                com.localecho.app.service.TranscriptionService.cancel(context)
                result.success(null)
            }

            "getQuickCaptureStatus" -> {
                val prefs = context.getSharedPreferences(WorkScheduler.PREFS_NAME, Context.MODE_PRIVATE)
                val canDraw = android.provider.Settings.canDrawOverlays(context)
                val micGranted = androidx.core.content.ContextCompat.checkSelfPermission(
                    context,
                    android.Manifest.permission.RECORD_AUDIO
                ) == android.content.pm.PackageManager.PERMISSION_GRANTED
                val notificationsGranted = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
                    androidx.core.content.ContextCompat.checkSelfPermission(
                        context,
                        android.Manifest.permission.POST_NOTIFICATIONS
                    ) == android.content.pm.PackageManager.PERMISSION_GRANTED
                } else {
                    androidx.core.app.NotificationManagerCompat.from(context).areNotificationsEnabled()
                }
                val pm = context.getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
                val batteryUnrestricted = pm.isIgnoringBatteryOptimizations(context.packageName)

                result.success(
                    mapOf(
                        "canDrawOverlays" to canDraw,
                        "micGranted" to micGranted,
                        "notificationsGranted" to notificationsGranted,
                        "batteryUnrestricted" to batteryUnrestricted,
                        "floatingBubbleEnabled" to (
                            prefs.getBoolean(WorkScheduler.PREF_FLOATING_BUBBLE, false) && canDraw
                        ),
                        "persistentNotificationEnabled" to prefs.getBoolean(
                            WorkScheduler.PREF_PERSISTENT_NOTIFICATION,
                            false
                        )
                    )
                )
            }

            "setFloatingBubbleEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                try {
                    if (enabled) {
                        if (!android.provider.Settings.canDrawOverlays(context)) {
                            result.success(false)
                            return
                        }
                        com.localecho.app.service.FloatingCaptureService.start(context)
                    } else {
                        com.localecho.app.service.FloatingCaptureService.stop(context)
                    }
                    result.success(true)
                } catch (e: Exception) {
                    result.error("OVERLAY_ERROR", e.message, null)
                }
            }

            "requestOverlayPermission" -> {
                try {
                    val intent = android.content.Intent(
                        android.provider.Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        android.net.Uri.parse("package:${context.packageName}")
                    ).apply {
                        flags = android.content.Intent.FLAG_ACTIVITY_NEW_TASK
                    }
                    context.startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("OVERLAY_SETTINGS_ERROR", e.message, null)
                }
            }

            "setPersistentNotificationEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                try {
                    context.getSharedPreferences(WorkScheduler.PREFS_NAME, Context.MODE_PRIVATE)
                        .edit()
                        .putBoolean(WorkScheduler.PREF_PERSISTENT_NOTIFICATION, enabled)
                        .apply()
                    if (enabled) {
                        com.localecho.app.notification.NotificationHelper.postPersistentQuickCaptureNotification(
                            context,
                            isRecording = VoiceCaptureService.isCapturing,
                            isTranscribing = com.localecho.app.service.FloatingCaptureService.isTranscribingGlobal
                        )
                    } else {
                        com.localecho.app.notification.NotificationHelper.cancelPersistentQuickCaptureNotification(context)
                    }
                    result.success(true)
                } catch (e: Exception) {
                    result.error("NOTIFICATION_TOGGLE_ERROR", e.message, null)
                }
            }

            "openBatterySettings" -> {
                try {
                    val pm = context.getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
                    val intent = if (!pm.isIgnoringBatteryOptimizations(context.packageName)) {
                        android.content.Intent(
                            android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                            android.net.Uri.parse("package:${context.packageName}")
                        )
                    } else {
                        android.content.Intent(
                            android.provider.Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS
                        )
                    }.apply {
                        flags = android.content.Intent.FLAG_ACTIVITY_NEW_TASK
                    }
                    context.startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    try {
                        val fallback = android.content.Intent(
                            android.provider.Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS
                        ).apply {
                            flags = android.content.Intent.FLAG_ACTIVITY_NEW_TASK
                        }
                        context.startActivity(fallback)
                        result.success(true)
                    } catch (e2: Exception) {
                        result.error("BATTERY_SETTINGS_ERROR", e2.message, null)
                    }
                }
            }

            "requestAddQuickTile" -> {
                if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
                    try {
                        val sbm = context.getSystemService(android.app.StatusBarManager::class.java)
                        val component = android.content.ComponentName(
                            context,
                            com.localecho.app.tile.QuickCaptureTileService::class.java
                        )
                        val icon = android.graphics.drawable.Icon.createWithResource(
                            context,
                            com.localecho.app.R.drawable.ic_mic_notification
                        )
                        sbm?.requestAddTileService(
                            component,
                            "Sadaa",
                            icon,
                            androidx.core.content.ContextCompat.getMainExecutor(context)
                        ) { status ->
                            result.success(status)
                        } ?: result.success(-1)
                    } catch (e: Exception) {
                        result.success(-1)
                    }
                } else {
                    result.success(-2)
                }
            }

            "enqueueRecordingJob" -> {
                try {
                    val id = call.argument<String>("id") ?: ""
                    val audioPath = call.argument<String>("audioPath") ?: ""
                    val durationMs = (call.argument<Number>("durationMs") ?: 0L).toLong()
                    val fileSizeBytes = (call.argument<Number>("fileSizeBytes") ?: 0L).toLong()
                    val createdAt = (call.argument<Number>("createdAt") ?: System.currentTimeMillis()).toLong()
                    val modelPath = call.argument<String>("modelPath")
                    val engineType = call.argument<String>("engineType")
                    val threads = call.argument<Int>("threads")
                    if (id.isNotBlank() && audioPath.isNotBlank()) {
                        com.localecho.app.worker.NativeQueueSpool.enqueuePending(
                            context = context,
                            id = id,
                            audioPath = audioPath,
                            durationMs = durationMs,
                            fileSizeBytes = fileSizeBytes,
                            createdAt = createdAt,
                            retryCount = 0
                        )
                    }
                    val enqueued = WorkScheduler.enqueue(
                        context,
                        modelPath = modelPath,
                        threads = threads,
                        engineType = engineType
                    )
                    result.success(enqueued)
                } catch (e: Exception) {
                    result.error("ENQUEUE_JOB_ERROR", e.message, null)
                }
            }

            // Native MediaPlayer audio playback
            "playAudio" -> handlePlayAudio(call, result)
            "pauseAudio" -> handlePauseAudio(result)
            "stopAudio" -> handleStopAudio(result)
            "seekAudio" -> handleSeekAudio(call, result)
            "getAudioPlaybackState" -> handleGetPlaybackState(result)

            // Native Scoped Storage backup ZIP picker
            "pickBackupZip" -> handlePickBackupZip(result)

            else -> result.notImplemented()
        }
    }

    private fun handlePickBackupZip(result: MethodChannel.Result) {
        val activity = activityRef?.get()
        if (activity == null || activity.isFinishing) {
            result.error("NO_ACTIVITY", "Cannot open file picker without an active screen.", null)
            return
        }
        if (pendingBackupPickResult != null) {
            result.error("PICK_IN_PROGRESS", "A file picker dialog is already open.", null)
            return
        }
        pendingBackupPickResult = result
        try {
            val intent = android.content.Intent(android.content.Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(android.content.Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(
                    android.content.Intent.EXTRA_MIME_TYPES,
                    arrayOf(
                        "application/zip",
                        "application/x-zip-compressed",
                        "application/octet-stream"
                    )
                )
            }
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQ_PICK_BACKUP_ZIP)
        } catch (e: Exception) {
            pendingBackupPickResult = null
            result.error("PICK_ERROR", e.message ?: "Failed to launch file picker.", null)
        }
    }

    private fun handlePlayAudio(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("audioPath")
        if (path.isNullOrBlank() || !File(path).exists()) {
            result.error("AUDIO_NOT_FOUND", "Audio file does not exist on disk.", null)
            return
        }

        try {
            if (mediaPlayer != null && currentAudioPath == path) {
                mediaPlayer?.start()
                startPlaybackTicker()
                result.success(mediaPlayer?.duration ?: 0)
                return
            }

            releasePlayer()
            val player = MediaPlayer().apply {
                setDataSource(path)
                prepare()
                setOnCompletionListener {
                    stopPlaybackTicker()
                    eventSink?.success(
                        mapOf(
                            "type" to "playback_completed",
                            "positionMs" to it.duration,
                            "durationMs" to it.duration
                        )
                    )
                }
                start()
            }
            mediaPlayer = player
            currentAudioPath = path
            startPlaybackTicker()
            result.success(player.duration)
        } catch (e: Exception) {
            releasePlayer()
            result.error("PLAYBACK_ERROR", e.message, null)
        }
    }

    private fun handlePauseAudio(result: MethodChannel.Result) {
        try {
            mediaPlayer?.pause()
            stopPlaybackTicker()
            result.success(null)
        } catch (e: Exception) {
            result.error("PAUSE_ERROR", e.message, null)
        }
    }

    private fun handleStopAudio(result: MethodChannel.Result) {
        releasePlayer()
        result.success(null)
    }

    private fun handleSeekAudio(call: MethodCall, result: MethodChannel.Result) {
        val positionMs = call.argument<Int>("positionMs") ?: 0
        try {
            mediaPlayer?.seekTo(positionMs.coerceAtLeast(0))
            result.success(null)
        } catch (e: Exception) {
            result.error("SEEK_ERROR", e.message, null)
        }
    }

    private fun handleGetPlaybackState(result: MethodChannel.Result) {
        val player = mediaPlayer
        result.success(
            mapOf(
                "positionMs" to (player?.currentPosition ?: 0),
                "durationMs" to (player?.duration ?: 0),
                "isPlaying" to (player?.isPlaying ?: false)
            )
        )
    }

    private var currentAudioPath: String? = null

    private fun startPlaybackTicker() {
        stopPlaybackTicker()
        val runnable = object : Runnable {
            override fun run() {
                val player = mediaPlayer ?: return
                if (player.isPlaying) {
                    eventSink?.success(
                        mapOf(
                            "type" to "playback_tick",
                            "positionMs" to player.currentPosition,
                            "durationMs" to player.duration
                        )
                    )
                    mainHandler.postDelayed(this, 100L)
                }
            }
        }
        playbackTicker = runnable
        mainHandler.post(runnable)
    }

    private fun stopPlaybackTicker() {
        playbackTicker?.let { mainHandler.removeCallbacks(it) }
        playbackTicker = null
    }

    private fun releasePlayer() {
        stopPlaybackTicker()
        currentAudioPath = null
        try {
            mediaPlayer?.stop()
        } catch (_: Exception) {
        }
        try {
            mediaPlayer?.release()
        } catch (_: Exception) {
        }
        mediaPlayer = null
    }

    fun dispose() {
        releasePlayer()
        pendingBackupPickResult = null
        activityRef = null
        VoiceCaptureService.eventListener = null
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
    }

    companion object {
        const val METHOD_CHANNEL_NAME = "com.localecho.app/native_bridge"
        const val EVENT_CHANNEL_NAME = "com.localecho.app/capture_events"
        private const val REQ_PICK_BACKUP_ZIP = 4091
    }
}
