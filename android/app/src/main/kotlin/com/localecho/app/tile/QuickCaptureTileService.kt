package com.localecho.app.tile

import android.Manifest
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.widget.Toast
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import com.localecho.app.MainActivity
import com.localecho.app.R
import com.localecho.app.service.FloatingCaptureService
import com.localecho.app.service.QuickCaptureTrampolineActivity
import com.localecho.app.service.VoiceCaptureService

/**
 * Bulletproof Control Center / Quick Settings tile for Sada.
 *
 * When STARTING from idle on Android 14/15/16 (especially when the app process
 * is killed or swiped from recents), launches via `QuickCaptureTrampolineActivity`
 * (`startActivityAndCollapse`) so Android ALWAYS grants while-in-use microphone
 * foreground-service privileges — even on strict OEM ROMs.
 */
@RequiresApi(Build.VERSION_CODES.N)
class QuickCaptureTileService : TileService() {

    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onStartListening() {
        super.onStartListening()
        syncTileVisualState()
        val prefs = getSharedPreferences(
            com.localecho.app.worker.WorkScheduler.PREFS_NAME,
            Context.MODE_PRIVATE
        )
        if (prefs.getBoolean(com.localecho.app.worker.WorkScheduler.PREF_FLOATING_BUBBLE, false) &&
            android.provider.Settings.canDrawOverlays(this) &&
            !FloatingCaptureService.isRunning
        ) {
            try {
                FloatingCaptureService.start(applicationContext)
            } catch (_: Exception) {
            }
        }
    }

    override fun onClick() {
        super.onClick()
        val hasMic = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED

        if (!hasMic) {
            Toast.makeText(
                applicationContext,
                "Grant microphone permission in Sadaa first.",
                Toast.LENGTH_SHORT
            ).show()
            launchAndCollapse(
                Intent(this, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                },
                requestCode = 99
            )
            return
        }

        val currentlyRecording = VoiceCaptureService.isCapturing
        if (currentlyRecording) {
            // Stopping an active recording works directly without collapsing shade.
            VoiceCaptureService.stopCapture(applicationContext)
            qsTile?.let { tile ->
                applyVisualState(
                    tile,
                    recording = false,
                    transcribing = true
                )
            }
            mainHandler.postDelayed({ syncTileVisualState() }, 450L)
        } else {
            // Starting from idle: use invisible trampoline + startActivityAndCollapse
            // so Android 14/15/16 ALWAYS permits microphone FGS even when app was killed.
            qsTile?.let { tile ->
                applyVisualState(tile, recording = true, transcribing = false)
            }
            val trampolineIntent = QuickCaptureTrampolineActivity.createIntent(
                applicationContext,
                VoiceCaptureService.ACTION_START
            )
            if (isLocked) {
                unlockAndRun {
                    launchAndCollapse(trampolineIntent, requestCode = 98)
                }
            } else {
                launchAndCollapse(trampolineIntent, requestCode = 98)
            }
            mainHandler.postDelayed({ syncTileVisualState() }, 650L)
        }
    }

    private fun launchAndCollapse(intent: Intent, requestCode: Int) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startActivityAndCollapse(
                    PendingIntent.getActivity(
                        this,
                        requestCode,
                        intent,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                )
            } else {
                @Suppress("DEPRECATION")
                startActivityAndCollapse(intent)
            }
        } catch (_: Exception) {
            // Fallback: try direct start if collapse API is restricted.
            try {
                VoiceCaptureService.startCapture(applicationContext)
            } catch (_: Exception) {
            }
        }
    }

    private fun syncTileVisualState() {
        val tile = qsTile ?: return
        applyVisualState(
            tile,
            recording = VoiceCaptureService.isCapturing,
            transcribing = FloatingCaptureService.isTranscribingGlobal
        )
    }

    private fun applyVisualState(tile: Tile, recording: Boolean, transcribing: Boolean) {
        tile.state = if (recording) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = if (recording) "Stop Sadaa" else "Sadaa"
        tile.icon = Icon.createWithResource(
            this,
            if (recording) R.drawable.ic_stop_notification else R.drawable.ic_mic_notification
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = when {
                recording -> "Recording…"
                transcribing -> "Transcribing…"
                else -> "Tap to record"
            }
        }
        tile.updateTile()
    }

    companion object {
        fun requestTileSync(context: Context) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                try {
                    requestListeningState(
                        context,
                        ComponentName(context, QuickCaptureTileService::class.java)
                    )
                } catch (_: Exception) {
                }
            }
        }
    }
}
