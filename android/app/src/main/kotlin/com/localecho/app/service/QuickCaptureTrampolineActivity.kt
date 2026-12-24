package com.localecho.app.service

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.widget.Toast
import androidx.core.content.ContextCompat
import com.localecho.app.MainActivity
import com.localecho.app.notification.NotificationHelper

/**
 * Transparent, zero-flicker Activity used to legally acquire while-in-use
 * microphone foreground-service privileges on Android 14/15/16 when recording
 * is triggered from a cold/killed state (Control Center tile, home-screen widget,
 * notification shade, or strict OEM ROMs).
 */
class QuickCaptureTrampolineActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        disableTransitions()
        super.onCreate(savedInstanceState)

        val action = intent?.getStringExtra(EXTRA_CAPTURE_ACTION) ?: VoiceCaptureService.ACTION_TOGGLE
        val hasMic = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED

        if (!hasMic) {
            Toast.makeText(
                applicationContext,
                "Allow microphone permission in Sadaa to record.",
                Toast.LENGTH_SHORT
            ).show()
            val openMain = Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            startActivity(openMain)
            finishCleanly()
            return
        }

        try {
            when (action) {
                VoiceCaptureService.ACTION_START -> VoiceCaptureService.startCapture(applicationContext)
                VoiceCaptureService.ACTION_STOP -> VoiceCaptureService.stopCapture(applicationContext)
                else -> VoiceCaptureService.toggleCapture(applicationContext)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed launching VoiceCaptureService from trampoline", e)
            NotificationHelper.postCaptureErrorNotification(
                applicationContext,
                "Could not start microphone. Open Sadaa and check permissions."
            )
            Toast.makeText(
                applicationContext,
                "Could not start recording. Open Sadaa to check permissions.",
                Toast.LENGTH_SHORT
            ).show()
        }

        finishCleanly()
    }

    private fun finishCleanly() {
        finish()
        disableTransitions()
    }

    private fun disableTransitions() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            overrideActivityTransition(OVERRIDE_TRANSITION_OPEN, 0, 0)
            overrideActivityTransition(OVERRIDE_TRANSITION_CLOSE, 0, 0)
        } else {
            @Suppress("DEPRECATION")
            overridePendingTransition(0, 0)
        }
    }

    companion object {
        private const val TAG = "SadaaTrampoline"
        const val EXTRA_CAPTURE_ACTION = "extra_capture_action"

        fun createIntent(context: Context, captureAction: String): Intent {
            return Intent(context, QuickCaptureTrampolineActivity::class.java).apply {
                putExtra(EXTRA_CAPTURE_ACTION, captureAction)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_NO_ANIMATION
            }
        }

        fun launch(context: Context, captureAction: String) {
            try {
                context.startActivity(createIntent(context, captureAction))
            } catch (e: Exception) {
                Log.w(TAG, "Trampoline launch failed, attempting direct start", e)
                when (captureAction) {
                    VoiceCaptureService.ACTION_START -> VoiceCaptureService.startCapture(context)
                    VoiceCaptureService.ACTION_STOP -> VoiceCaptureService.stopCapture(context)
                    else -> VoiceCaptureService.toggleCapture(context)
                }
            }
        }
    }
}
