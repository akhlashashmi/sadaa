package com.localecho.app.notification

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import com.localecho.app.MainActivity
import com.localecho.app.R
import com.localecho.app.service.FloatingCaptureService
import com.localecho.app.service.VoiceCaptureService

object NotificationHelper {
    const val CHANNEL_CAPTURE = "local_echo_capture"
    const val CHANNEL_QUICK_CAPTURE = "local_echo_quick_capture"
    const val CHANNEL_TRANSCRIPTION = "local_echo_transcription"

    const val NOTIFICATION_ID_CAPTURE = 1001
    const val NOTIFICATION_ID_OVERLAY = 1002
    const val NOTIFICATION_ID_QUICK_CAPTURE = 1003
    const val NOTIFICATION_ID_TRANSCRIBING = 1004
    private const val BASE_TRANSCRIPT_NOTIFICATION_ID = 2000

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val captureChannel = NotificationChannel(
            CHANNEL_CAPTURE,
            "Active Recording",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Active offline microphone recording indicator"
            setShowBadge(false)
        }

        val quickChannel = NotificationChannel(
            CHANNEL_QUICK_CAPTURE,
            "Quick Capture Controls",
            NotificationManager.IMPORTANCE_MIN
        ).apply {
            description = "Silent persistent toggle and floating bubble service status"
            setShowBadge(false)
        }

        val transcriptChannel = NotificationChannel(
            CHANNEL_TRANSCRIPTION,
            "Transcripts Ready",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Notifications when offline Whisper transcription completes"
        }

        manager.createNotificationChannel(captureChannel)
        manager.createNotificationChannel(quickChannel)
        manager.createNotificationChannel(transcriptChannel)
    }

    private fun openAppPendingIntent(context: Context, requestCode: Int, recordingId: String? = null): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (recordingId != null) {
                putExtra("open_recording_id", recordingId)
            }
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun foregroundServicePendingIntent(
        context: Context,
        requestCode: Int,
        action: String
    ): PendingIntent {
        val intent = Intent(context, VoiceCaptureService::class.java).apply {
            this.action = action
        }
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            PendingIntent.getForegroundService(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        } else {
            PendingIntent.getService(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
    }

    fun buildRecordingNotification(context: Context): Notification {
        ensureChannels(context)
        val stopPending = foregroundServicePendingIntent(context, 11, VoiceCaptureService.ACTION_STOP)

        return NotificationCompat.Builder(context, CHANNEL_CAPTURE)
            .setSmallIcon(R.drawable.ic_mic_notification)
            .setContentTitle("Sadaa is recording")
            .setContentText("Tap Stop to transcribe immediately offline")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setUsesChronometer(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setContentIntent(openAppPendingIntent(context, 10))
            .addAction(R.drawable.ic_stop_notification, "Stop & Transcribe", stopPending)
            .build()
    }

    fun buildOverlayServiceNotification(context: Context): Notification {
        ensureChannels(context)
        val hideIntent = Intent(context, FloatingCaptureService::class.java).apply {
            action = FloatingCaptureService.ACTION_HIDE
        }
        val hidePending = PendingIntent.getService(
            context,
            21,
            hideIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        return NotificationCompat.Builder(context, CHANNEL_QUICK_CAPTURE)
            .setSmallIcon(R.drawable.ic_mic_notification)
            .setContentTitle("Sadaa edge handle active")
            .setContentText("Tap or swipe inward from the edge handle to record")
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setContentIntent(openAppPendingIntent(context, 20))
            .addAction(0, "Hide", hidePending)
            .build()
    }

    fun postPersistentQuickCaptureNotification(
        context: Context,
        isRecording: Boolean,
        isTranscribing: Boolean
    ) {
        ensureChannels(context)
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val actionLabel = if (isRecording) "Stop" else "Record"
        val actionIcon = if (isRecording) R.drawable.ic_stop_notification else R.drawable.ic_mic_notification
        val togglePending = if (isRecording) {
            foregroundServicePendingIntent(context, 31, VoiceCaptureService.ACTION_STOP)
        } else {
            PendingIntent.getActivity(
                context,
                32,
                com.localecho.app.service.QuickCaptureTrampolineActivity.createIntent(
                    context,
                    VoiceCaptureService.ACTION_START
                ),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        val subtitle = when {
            isRecording -> "Recording active · tap Stop to transcribe"
            isTranscribing -> "Transcribing last recording locally…"
            else -> "Tap Record from any screen or lock screen"
        }

        val notification = NotificationCompat.Builder(context, CHANNEL_QUICK_CAPTURE)
            .setSmallIcon(actionIcon)
            .setContentTitle("Sadaa")
            .setContentText(subtitle)
            .setOngoing(true)
            .setSilent(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(openAppPendingIntent(context, 30))
            .addAction(actionIcon, actionLabel, togglePending)
            .build()

        try {
            manager.notify(NOTIFICATION_ID_QUICK_CAPTURE, notification)
        } catch (_: SecurityException) {
        }
    }

    fun cancelPersistentQuickCaptureNotification(context: Context) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(NOTIFICATION_ID_QUICK_CAPTURE)
    }

    fun buildTranscribingNotification(
        context: Context,
        pendingCount: Int,
        chunkDone: Int = 0,
        totalChunks: Int = 0
    ): Notification {
        ensureChannels(context)
        val hasProgress = totalChunks > 0
        val percent = if (hasProgress) ((chunkDone * 100) / totalChunks).coerceIn(0, 100) else 0
        val title = if (hasProgress) {
            "Transcribing offline · $percent%"
        } else {
            "Transcribing locally"
        }
        val text = when {
            hasProgress && pendingCount > 1 -> "Part $chunkDone/$totalChunks · $pendingCount note(s) queued"
            hasProgress -> "Part $chunkDone of $totalChunks · saved safely after each part"
            pendingCount > 1 -> "Processing $pendingCount voice note(s) offline…"
            else -> "Preparing speech audio offline…"
        }
        val cancelIntent = Intent(context, com.localecho.app.service.TranscriptionService::class.java).apply {
            action = com.localecho.app.service.TranscriptionService.ACTION_CANCEL
        }
        val cancelPending = PendingIntent.getService(
            context,
            41,
            cancelIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        return NotificationCompat.Builder(context, CHANNEL_CAPTURE)
            .setSmallIcon(R.drawable.ic_mic_notification)
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setProgress(if (hasProgress) totalChunks else 0, if (hasProgress) chunkDone else 0, !hasProgress)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setContentIntent(openAppPendingIntent(context, 40))
            .addAction(0, "Pause", cancelPending)
            .build()
    }

    fun postTranscriptReadyNotification(
        context: Context,
        recordingId: String,
        transcript: String,
        primaryTag: String?
    ) {
        ensureChannels(context)
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val snippet = transcript.trim().ifEmpty { "Empty transcript" }.let {
            if (it.length > 140) it.take(140) + "…" else it
        }
        val title = if (!primaryTag.isNullOrBlank()) {
            "Transcript Ready · #$primaryTag"
        } else {
            "Transcript Ready"
        }

        val copyIntent = Intent(context, CopyTranscriptReceiver::class.java).apply {
            action = CopyTranscriptReceiver.ACTION_COPY_TRANSCRIPT
            putExtra(CopyTranscriptReceiver.EXTRA_RECORDING_ID, recordingId)
            putExtra(CopyTranscriptReceiver.EXTRA_TRANSCRIPT, transcript)
        }
        val copyPending = PendingIntent.getBroadcast(
            context,
            recordingId.hashCode(),
            copyIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(context, CHANNEL_TRANSCRIPTION)
            .setSmallIcon(R.drawable.ic_mic_notification)
            .setContentTitle(title)
            .setContentText(snippet)
            .setStyle(NotificationCompat.BigTextStyle().bigText(transcript.trim()))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(openAppPendingIntent(context, recordingId.hashCode() + 1, recordingId))
            .addAction(0, "Copy", copyPending)
            .build()

        val notificationId = BASE_TRANSCRIPT_NOTIFICATION_ID + (recordingId.hashCode() and 0x0FFF)
        try {
            manager.notify(notificationId, notification)
        } catch (_: SecurityException) {
        }
    }

    fun postTranscriptionFailedNotification(
        context: Context,
        recordingId: String,
        reason: String
    ) {
        ensureChannels(context)
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val notification = NotificationCompat.Builder(context, CHANNEL_TRANSCRIPTION)
            .setSmallIcon(R.drawable.ic_mic_notification)
            .setContentTitle("Transcription paused")
            .setContentText(reason)
            .setAutoCancel(true)
            .setContentIntent(openAppPendingIntent(context, recordingId.hashCode() + 2, recordingId))
            .build()

        val notificationId = BASE_TRANSCRIPT_NOTIFICATION_ID + (recordingId.hashCode() and 0x0FFF)
        try {
            manager.notify(notificationId, notification)
        } catch (_: SecurityException) {
        }
    }

    fun postCaptureErrorNotification(context: Context, reason: String) {
        ensureChannels(context)
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val notification = NotificationCompat.Builder(context, CHANNEL_TRANSCRIPTION)
            .setSmallIcon(R.drawable.ic_mic_notification)
            .setContentTitle("Could not start recording")
            .setContentText(reason)
            .setStyle(NotificationCompat.BigTextStyle().bigText(reason))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(openAppPendingIntent(context, 50))
            .build()
        try {
            manager.notify(1005, notification)
        } catch (_: SecurityException) {
        }
    }

    fun postRecoveredRecordingNotification(context: Context, message: String) {
        ensureChannels(context)
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val notification = NotificationCompat.Builder(context, CHANNEL_TRANSCRIPTION)
            .setSmallIcon(R.drawable.ic_mic_notification)
            .setContentTitle("Recording saved safely")
            .setContentText(message)
            .setStyle(NotificationCompat.BigTextStyle().bigText(message))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(openAppPendingIntent(context, 51))
            .build()
        try {
            manager.notify(1006, notification)
        } catch (_: SecurityException) {
        }
    }
}
