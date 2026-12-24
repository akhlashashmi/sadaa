package com.localecho.app.worker

import android.content.Context
import androidx.work.BackoffPolicy
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import com.localecho.app.service.TranscriptionService
import java.util.concurrent.TimeUnit

/**
 * Dispatches offline transcription jobs directly to [TranscriptionService] (foreground
 * service with no 10-minute WorkManager timeout wall), falling back to expedited
 * WorkManager ONLY when Android blocks background FGS starts (e.g., right after boot).
 */
object WorkScheduler {
    const val UNIQUE_WORK_NAME = "local_echo_transcription_queue"
    const val KEY_MODEL_PATH = "model_path"
    const val KEY_ENGINE_TYPE = "engine_type"
    const val KEY_THREADS = "threads"
    const val KEY_LANGUAGE = "language"
    const val KEY_HIGH_ACCURACY = "high_accuracy"

    fun enqueue(
        context: Context,
        modelPath: String? = null,
        threads: Int? = null,
        language: String? = null,
        highAccuracy: Boolean? = null,
        engineType: String? = null
    ): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val resolvedModelPath = modelPath?.takeIf { it.isNotBlank() }
            ?: prefs.getString(PREF_MODEL_PATH, null)
        val resolvedEngineType = engineType?.takeIf { it.isNotBlank() }
            ?: prefs.getString(PREF_ENGINE_TYPE, null)
        val resolvedThreads = (threads ?: prefs.getInt(PREF_THREADS, 4)).coerceIn(1, 8)
        val resolvedLanguage = language?.takeIf { it.isNotBlank() }
            ?: prefs.getString(PREF_LANGUAGE, "en_ur")
            ?: "en_ur"
        val resolvedHighAccuracy = highAccuracy ?: prefs.getBoolean(PREF_HIGH_ACCURACY, true)

        val editor = prefs.edit()
        if (!modelPath.isNullOrBlank()) editor.putString(PREF_MODEL_PATH, modelPath)
        if (!engineType.isNullOrBlank()) editor.putString(PREF_ENGINE_TYPE, engineType)
        if (threads != null) editor.putInt(PREF_THREADS, resolvedThreads)
        if (!language.isNullOrBlank()) editor.putString(PREF_LANGUAGE, resolvedLanguage)
        if (highAccuracy != null) editor.putBoolean(PREF_HIGH_ACCURACY, resolvedHighAccuracy)
        editor.apply()

        // Prefer dedicated foreground service (no 10-minute WorkManager kill wall!).
        val started = TranscriptionService.start(
            context = context,
            modelPath = resolvedModelPath,
            engineType = resolvedEngineType,
            threads = resolvedThreads,
            language = resolvedLanguage,
            highAccuracy = resolvedHighAccuracy
        )
        if (started) {
            return true
        }

        // Background fallback via expedited WorkManager.
        return enqueueWorkManagerOnly(
            context = context,
            modelPath = resolvedModelPath,
            threads = resolvedThreads,
            language = resolvedLanguage,
            highAccuracy = resolvedHighAccuracy,
            engineType = resolvedEngineType
        )
    }

    fun enqueueWorkManagerOnly(
        context: Context,
        modelPath: String? = null,
        threads: Int? = null,
        language: String? = null,
        highAccuracy: Boolean? = null,
        engineType: String? = null
    ): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val resolvedModelPath = modelPath?.takeIf { it.isNotBlank() }
            ?: prefs.getString(PREF_MODEL_PATH, null)
        val resolvedEngineType = engineType?.takeIf { it.isNotBlank() }
            ?: prefs.getString(PREF_ENGINE_TYPE, null)
        val resolvedThreads = (threads ?: prefs.getInt(PREF_THREADS, 4)).coerceIn(1, 8)
        val resolvedLanguage = language?.takeIf { it.isNotBlank() }
            ?: prefs.getString(PREF_LANGUAGE, "en_ur")
            ?: "en_ur"
        val resolvedHighAccuracy = highAccuracy ?: prefs.getBoolean(PREF_HIGH_ACCURACY, true)

        val inputData = Data.Builder()
            .apply {
                if (!resolvedModelPath.isNullOrBlank()) {
                    putString(KEY_MODEL_PATH, resolvedModelPath)
                }
                if (!resolvedEngineType.isNullOrBlank()) {
                    putString(KEY_ENGINE_TYPE, resolvedEngineType)
                }
                putInt(KEY_THREADS, resolvedThreads)
                putString(KEY_LANGUAGE, resolvedLanguage)
                putBoolean(KEY_HIGH_ACCURACY, resolvedHighAccuracy)
            }
            .build()

        val request = OneTimeWorkRequestBuilder<TranscriptionWorker>()
            .setInputData(inputData)
            .setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
            .setBackoffCriteria(
                BackoffPolicy.EXPONENTIAL,
                15,
                TimeUnit.SECONDS
            )
            .build()

        WorkManager.getInstance(context).enqueueUniqueWork(
            UNIQUE_WORK_NAME,
            ExistingWorkPolicy.KEEP,
            request
        )
        return true
    }

    const val PREFS_NAME = "local_echo_prefs"
    const val PREF_MODEL_PATH = "active_model_path"
    const val PREF_ENGINE_TYPE = "active_engine_type"
    const val PREF_THREADS = "inference_threads"
    const val PREF_DELETE_AUDIO = "delete_audio_after_transcribe"
    const val PREF_DB_PATH = "db_path"
    const val PREF_PERSISTENT_NOTIFICATION = "persistent_quick_notification"
    const val PREF_FLOATING_BUBBLE = "floating_bubble_enabled"
    const val PREF_LANGUAGE = "transcription_language"
    const val PREF_HIGH_ACCURACY = "high_accuracy_decoding"
}
