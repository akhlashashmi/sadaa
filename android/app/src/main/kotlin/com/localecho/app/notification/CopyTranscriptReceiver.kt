package com.localecho.app.notification

import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.widget.Toast

/**
 * Handles one-tap "Copy" PendingIntent action from transcript-ready notifications.
 */
class CopyTranscriptReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_COPY_TRANSCRIPT) return
        val transcript = intent.getStringExtra(EXTRA_TRANSCRIPT).orEmpty().trim()
        if (transcript.isEmpty()) return

        val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        clipboard.setPrimaryClip(ClipData.newPlainText("Sadaa Transcript", transcript))
        Toast.makeText(context, "Transcript copied", Toast.LENGTH_SHORT).show()
    }

    companion object {
        const val ACTION_COPY_TRANSCRIPT = "com.localecho.app.ACTION_COPY_TRANSCRIPT"
        const val EXTRA_RECORDING_ID = "recording_id"
        const val EXTRA_TRANSCRIPT = "transcript"
    }
}
