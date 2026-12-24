package com.localecho.app.worker

import android.content.Context
import android.os.PowerManager
import android.util.Log
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import com.localecho.app.notification.NotificationHelper
import com.localecho.app.service.VoiceCaptureService
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.regex.Pattern

/**
 * Deterministic Kotlin mirror of Dart's `DeterministicTagger` (SRS Section 9).
 */
object DeterministicTagEngine {
    private data class TagRule(val tag: String, val pattern: Pattern, val priority: Int)

    private val rules = listOf(
        TagRule(
            "task",
            Pattern.compile(
                "\\b(todo|to-do|task|need to|must|follow up|assign)\\b|(کام|کرنا ہے|ضروری|ٹاسک|فالو اپ|مکمل)",
                Pattern.CASE_INSENSITIVE
            ),
            1
        ),
        TagRule(
            "reminder",
            Pattern.compile(
                "\\b(remind|schedule|calendar|appointment|dentist|alarm)\\b|(یاد|اپائنٹمنٹ|ڈاکٹر|میٹنگ|الارم|کیلنڈر|شیڈول)",
                Pattern.CASE_INSENSITIVE
            ),
            2
        ),
        TagRule(
            "shopping",
            Pattern.compile(
                "\\b(buy|purchase|order|groceries|market|store|cart)\\b|(خریدنا|خریداری|سامان|بازار|دکان|آرڈر|منگوانا|سودا)",
                Pattern.CASE_INSENSITIVE
            ),
            3
        ),
        TagRule(
            "idea",
            Pattern.compile(
                "\\b(idea|concept|what if|feature|brainstorm|invent)\\b|(خیال|آئیڈیا|سوچ|منصوبہ|فیچر|تجربہ)",
                Pattern.CASE_INSENSITIVE
            ),
            4
        )
    )

    data class TaggingResult(val primaryTag: String?, val tags: List<String>)

    fun classify(transcript: String): TaggingResult {
        val cleaned = transcript.trim()
        if (cleaned.isEmpty()) return TaggingResult(null, emptyList())
        val matched = rules.filter { it.pattern.matcher(cleaned).find() }
            .sortedBy { it.priority }
            .map { it.tag }
        return TaggingResult(
            primaryTag = matched.firstOrNull(),
            tags = matched
        )
    }
}

/**
 * Lock-free, crash-safe JSON spool for communicating captures and transcription results
 * between Android background services/workers and Flutter's Drift SQLite engine.
 *
 * By keeping Drift (`libsqlite3.so`) as the SOLE reader/writer of `local_echo.sqlite`,
 * we completely eliminate dual-library POSIX fcntl lock corruption (`SQLITE_CORRUPT`).
 */
object NativeQueueSpool {
    private const val PENDING_DIR = "pending_queue"
    private const val COMPLETED_DIR = "completed_queue"
    private val fileLock = Any()

    private fun pendingDir(context: Context): File =
        File(context.filesDir, PENDING_DIR).apply { mkdirs() }

    private fun completedDir(context: Context): File =
        File(context.filesDir, COMPLETED_DIR).apply { mkdirs() }

    private fun sanitizeId(id: String): String =
        id.replace(Regex("[^a-zA-Z0-9_-]"), "_")

    private fun writeJsonAtomic(target: File, json: JSONObject) {
        target.parentFile?.mkdirs()
        val tmp = File(target.parentFile, "${target.name}.tmp")
        tmp.writeText(json.toString(), Charsets.UTF_8)
        if (target.exists()) {
            target.delete()
        }
        if (!tmp.renameTo(target)) {
            tmp.copyTo(target, overwrite = true)
            tmp.delete()
        }
    }

    fun enqueuePending(
        context: Context,
        id: String,
        audioPath: String,
        durationMs: Long,
        fileSizeBytes: Long,
        createdAt: Long = System.currentTimeMillis(),
        retryCount: Int = 0
    ) {
        synchronized(fileLock) {
            val now = System.currentTimeMillis()
            val obj = JSONObject().apply {
                put("id", id)
                put("audioPath", audioPath)
                put("durationMs", durationMs)
                put("fileSizeBytes", fileSizeBytes)
                put("createdAt", createdAt)
                put("updatedAt", now)
                put("state", "queued")
                put("retryCount", retryCount)
            }
            writeJsonAtomic(File(pendingDir(context), "${sanitizeId(id)}.json"), obj)
        }
    }

    fun readPendingSorted(context: Context): List<JSONObject> {
        synchronized(fileLock) {
            val files = pendingDir(context).listFiles { f -> f.isFile && f.name.endsWith(".json") }
                ?: return emptyList()
            val items = mutableListOf<JSONObject>()
            for (file in files) {
                try {
                    items.add(JSONObject(file.readText(Charsets.UTF_8)))
                } catch (_: Exception) {
                    // Skip/remove unreadable corrupt spool file.
                    file.delete()
                }
            }
            return items.sortedBy { it.optLong("createdAt", 0L) }
        }
    }

    fun removePending(context: Context, id: String) {
        synchronized(fileLock) {
            val file = File(pendingDir(context), "${sanitizeId(id)}.json")
            if (file.exists()) file.delete()
        }
    }

    fun writeUpdate(
        context: Context,
        id: String,
        audioPath: String,
        durationMs: Long,
        fileSizeBytes: Long,
        createdAt: Long,
        state: String,
        retryCount: Int,
        lastError: String? = null,
        modelId: String? = null,
        transcriptText: String? = null,
        primaryTag: String? = null,
        tags: List<String> = emptyList()
    ) {
        synchronized(fileLock) {
            val obj = JSONObject().apply {
                put("id", id)
                put("audioPath", audioPath)
                put("durationMs", durationMs)
                put("fileSizeBytes", fileSizeBytes)
                put("createdAt", createdAt)
                put("updatedAt", System.currentTimeMillis())
                put("state", state)
                put("retryCount", retryCount)
                if (lastError != null) put("lastError", lastError) else put("lastError", JSONObject.NULL)
                if (modelId != null) put("modelId", modelId) else put("modelId", JSONObject.NULL)
                if (transcriptText != null) put("transcriptText", transcriptText) else put("transcriptText", JSONObject.NULL)
                if (primaryTag != null) put("primaryTag", primaryTag) else put("primaryTag", JSONObject.NULL)
                put("tags", JSONArray(tags))
            }
            writeJsonAtomic(File(completedDir(context), "${sanitizeId(id)}.json"), obj)
        }
    }

    /**
     * Returns a snapshot of all pending and completed spool records as maps
     * suitable for MethodChannel transport to Flutter.
     */
    fun drainSnapshot(context: Context): Map<String, Any> {
        synchronized(fileLock) {
            val completedList = mutableListOf<Map<String, Any?>>()
            val completedFiles = completedDir(context).listFiles { f -> f.isFile && f.name.endsWith(".json") }
                ?: emptyArray()
            for (file in completedFiles) {
                try {
                    completedList.add(jsonToMap(JSONObject(file.readText(Charsets.UTF_8))))
                } catch (_: Exception) {
                    file.delete()
                }
            }

            val pendingList = mutableListOf<Map<String, Any?>>()
            val pendingFiles = pendingDir(context).listFiles { f -> f.isFile && f.name.endsWith(".json") }
                ?: emptyArray()
            for (file in pendingFiles) {
                try {
                    pendingList.add(jsonToMap(JSONObject(file.readText(Charsets.UTF_8))))
                } catch (_: Exception) {
                    file.delete()
                }
            }

            return mapOf(
                "completed" to completedList,
                "pending" to pendingList
            )
        }
    }

    fun acknowledgeCompleted(context: Context, ids: List<String>) {
        synchronized(fileLock) {
            val dir = completedDir(context)
            for (id in ids) {
                val file = File(dir, "${sanitizeId(id)}.json")
                if (file.exists()) file.delete()
            }
        }
    }

    fun removeEverywhere(context: Context, id: String) {
        synchronized(fileLock) {
            val safe = sanitizeId(id)
            val pending = File(pendingDir(context), "$safe.json")
            if (pending.exists()) pending.delete()
            val completed = File(completedDir(context), "$safe.json")
            if (completed.exists()) completed.delete()
        }
    }

    private fun jsonToMap(obj: JSONObject): Map<String, Any?> {
        val tagsArr = obj.optJSONArray("tags")
        val tags = mutableListOf<String>()
        if (tagsArr != null) {
            for (i in 0 until tagsArr.length()) {
                tags.add(tagsArr.optString(i))
            }
        }
        return mapOf(
            "id" to obj.optString("id"),
            "audioPath" to obj.optString("audioPath"),
            "durationMs" to obj.optLong("durationMs", 0L),
            "fileSizeBytes" to obj.optLong("fileSizeBytes", 0L),
            "createdAt" to obj.optLong("createdAt", System.currentTimeMillis()),
            "updatedAt" to obj.optLong("updatedAt", System.currentTimeMillis()),
            "state" to obj.optString("state", "queued"),
            "retryCount" to obj.optInt("retryCount", 0),
            "lastError" to if (obj.isNull("lastError")) null else obj.optString("lastError"),
            "modelId" to if (obj.isNull("modelId")) null else obj.optString("modelId"),
            "transcriptText" to if (obj.isNull("transcriptText")) null else obj.optString("transcriptText"),
            "primaryTag" to if (obj.isNull("primaryTag")) null else obj.optString("primaryTag"),
            "tags" to tags
        )
    }
}

/**
 * Serialized background worker invoking `whisper.cpp` via JNI with strict
 * WakeLock timeout, retry cap (max 3), deterministic tagging, and lock-free JSON spooling.
 */
class TranscriptionWorker(
    appContext: Context,
    workerParams: WorkerParameters
) : CoroutineWorker(appContext, workerParams) {

    private external fun nativeTranscribe(
        modelPath: String,
        wavPath: String,
        threads: Int,
        language: String,
        highAccuracy: Boolean
    ): String

    override suspend fun getForegroundInfo(): androidx.work.ForegroundInfo {
        val count = NativeQueueSpool.readPendingSorted(applicationContext).size.coerceAtLeast(1)
        val notification = NotificationHelper.buildTranscribingNotification(applicationContext, count)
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
        val pm = applicationContext.getSystemService(Context.POWER_SERVICE) as PowerManager
        val wakeLock = pm.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "LocalEcho::TranscriptionWakeLock"
        )
        wakeLock.acquire(WAKE_LOCK_TIMEOUT_MS)

        try {
            setForeground(getForegroundInfo())
        } catch (e: Exception) {
            // Non-fatal on older/restricted devices; expedited worker still executes.
            Log.w(TAG, "setForeground unavailable: ${e.message}")
        }

        syncTranscribingSurfaceState(true)

        try {
            processQueue()
        } catch (t: Throwable) {
            Log.e(TAG, "Unexpected worker failure", t)
            Result.retry()
        } finally {
            syncTranscribingSurfaceState(false)
            if (wakeLock.isHeld) {
                try {
                    wakeLock.release()
                } catch (_: Exception) {
                }
            }
        }
    }

    private fun syncTranscribingSurfaceState(transcribing: Boolean) {
        try {
            com.localecho.app.service.FloatingCaptureService.notifyStateChanged(
                applicationContext,
                transcribing = transcribing
            )
        } catch (_: Exception) {
        }
        try {
            com.localecho.app.tile.QuickCaptureTileService.requestTileSync(applicationContext)
        } catch (_: Exception) {
        }
        try {
            val prefs = applicationContext.getSharedPreferences(
                WorkScheduler.PREFS_NAME,
                Context.MODE_PRIVATE
            )
            if (prefs.getBoolean(WorkScheduler.PREF_PERSISTENT_NOTIFICATION, false)) {
                NotificationHelper.postPersistentQuickCaptureNotification(
                    applicationContext,
                    isRecording = VoiceCaptureService.isCapturing,
                    isTranscribing = transcribing
                )
            }
        } catch (_: Exception) {
        }
    }

    private fun isUsableModelPath(path: String?): Boolean {
        if (path.isNullOrBlank()) return false
        val target = File(path)
        return when {
            target.isFile && target.name.endsWith(".bin") && target.length() > 0L -> true
            target.isDirectory -> SherpaOnnxEngine.isValidModelDir(target)
            else -> false
        }
    }

    private fun findFallbackModelOnDisk(): String? {
        val candidates = listOf(
            File(applicationContext.filesDir, "whisper_models"),
            File(applicationContext.filesDir.parentFile, "files/whisper_models")
        )
        val allBins = mutableListOf<File>()
        val allDirs = mutableListOf<File>()
        for (dir in candidates) {
            dir.listFiles()?.forEach { entry ->
                when {
                    entry.isFile && entry.name.endsWith(".bin") && entry.length() > 0L ->
                        allBins.add(entry)
                    entry.isDirectory && SherpaOnnxEngine.isValidModelDir(entry) ->
                        allDirs.add(entry)
                }
            }
        }
        if (allBins.isNotEmpty()) {
            // Strongly prefer multilingual UR+EN models over legacy English-only (.en) models.
            val multilingual = allBins.filterNot { it.name.contains(".en") }
            val pool = if (multilingual.isNotEmpty()) multilingual else allBins
            return pool.maxByOrNull { it.length() }?.absolutePath
        }
        return allDirs.firstOrNull()?.absolutePath
    }

    private fun processQueue(): Result {
        val prefs = applicationContext.getSharedPreferences(
            WorkScheduler.PREFS_NAME,
            Context.MODE_PRIVATE
        )
        val inputModelPath = inputData.getString(WorkScheduler.KEY_MODEL_PATH)
        val modelPath = inputModelPath?.takeIf { isUsableModelPath(it) }
            ?: prefs.getString(WorkScheduler.PREF_MODEL_PATH, null)?.takeIf { isUsableModelPath(it) }
            ?: findFallbackModelOnDisk()

        val modelTarget = modelPath?.let { File(it) }
        val isSherpaModel = modelTarget?.isDirectory == true
        val rawEngineHint = inputData.getString(WorkScheduler.KEY_ENGINE_TYPE)
            ?.takeIf { it.isNotBlank() }
            ?: prefs.getString(WorkScheduler.PREF_ENGINE_TYPE, null)
        val resolvedEngine = if (isSherpaModel && modelTarget != null) {
            SherpaOnnxEngine.detectEngine(modelTarget, rawEngineHint) ?: SherpaOnnxEngine.ENGINE_MOONSHINE
        } else {
            SherpaOnnxEngine.ENGINE_WHISPER
        }
        val modelId = modelTarget?.let {
            if (it.isDirectory) it.name else it.nameWithoutExtension.removePrefix("ggml-")
        } ?: "unknown"

        val threads = inputData.getInt(
            WorkScheduler.KEY_THREADS,
            prefs.getInt(WorkScheduler.PREF_THREADS, 4)
        ).coerceIn(1, 8)
        val language = inputData.getString(WorkScheduler.KEY_LANGUAGE)
            ?.takeIf { it.isNotBlank() }
            ?: prefs.getString(WorkScheduler.PREF_LANGUAGE, "en_ur")
            ?: "en_ur"
        val highAccuracy = inputData.getBoolean(
            WorkScheduler.KEY_HIGH_ACCURACY,
            prefs.getBoolean(WorkScheduler.PREF_HIGH_ACCURACY, true)
        )

        val deleteAudioAfter = prefs.getBoolean(WorkScheduler.PREF_DELETE_AUDIO, false)

        val pending = NativeQueueSpool.readPendingSorted(applicationContext)
        if (pending.isEmpty()) return Result.success()

        if (modelPath == null) {
            Log.w(TAG, "No downloaded speech model available; leaving ${pending.size} item(s) queued.")
            NotificationHelper.postTranscriptionFailedNotification(
                applicationContext,
                pending.first().optString("id", "pending"),
                "Download a speech model in Sadaa to transcribe ${pending.size} queued note(s)."
            )
            return Result.success()
        }

        if (!isSherpaModel) {
            ensureNativeLibraryLoaded()
        }

        for (item in pending) {
            val id = item.optString("id")
            val audioPath = item.optString("audioPath")
            val durationMs = item.optLong("durationMs", 0L)
            val fileSizeBytes = item.optLong("fileSizeBytes", 0L)
            val createdAt = item.optLong("createdAt", System.currentTimeMillis())
            val retryCount = item.optInt("retryCount", 0)

            if (id.isBlank()) {
                continue
            }

            if (retryCount >= MAX_RETRIES) {
                NativeQueueSpool.writeUpdate(
                    context = applicationContext,
                    id = id,
                    audioPath = audioPath,
                    durationMs = durationMs,
                    fileSizeBytes = fileSizeBytes,
                    createdAt = createdAt,
                    state = "failed",
                    retryCount = retryCount,
                    lastError = "Max retries exceeded"
                )
                NativeQueueSpool.removePending(applicationContext, id)
                NotificationHelper.postTranscriptionFailedNotification(
                    applicationContext,
                    id,
                    "Transcription failed after $MAX_RETRIES attempts."
                )
                VoiceCaptureService.emitExternalEvent(
                    mapOf("type" to "transcription_updated", "recordingId" to id)
                )
                continue
            }

            val wavFile = File(audioPath)
            if (!wavFile.exists()) {
                NativeQueueSpool.writeUpdate(
                    context = applicationContext,
                    id = id,
                    audioPath = audioPath,
                    durationMs = durationMs,
                    fileSizeBytes = fileSizeBytes,
                    createdAt = createdAt,
                    state = "failed",
                    retryCount = retryCount,
                    lastError = "Audio file missing on disk"
                )
                NativeQueueSpool.removePending(applicationContext, id)
                NotificationHelper.postTranscriptionFailedNotification(
                    applicationContext,
                    id,
                    "Audio file was missing before transcription."
                )
                VoiceCaptureService.emitExternalEvent(
                    mapOf("type" to "transcription_updated", "recordingId" to id)
                )
                continue
            }

            NativeQueueSpool.writeUpdate(
                context = applicationContext,
                id = id,
                audioPath = audioPath,
                durationMs = durationMs,
                fileSizeBytes = fileSizeBytes,
                createdAt = createdAt,
                state = "transcribing",
                retryCount = retryCount
            )
            VoiceCaptureService.emitExternalEvent(
                mapOf("type" to "transcription_updated", "recordingId" to id)
            )

            try {
                val transcript = if (isSherpaModel) {
                    SherpaOnnxEngine.transcribe(
                        modelDirPath = modelPath,
                        wavPath = audioPath,
                        threads = threads,
                        language = language,
                        engineHint = resolvedEngine
                    ).trim()
                } else {
                    nativeTranscribe(
                        modelPath,
                        audioPath,
                        threads,
                        language,
                        highAccuracy
                    ).trim()
                }
                val tagResult = DeterministicTagEngine.classify(transcript)

                NativeQueueSpool.writeUpdate(
                    context = applicationContext,
                    id = id,
                    audioPath = audioPath,
                    durationMs = durationMs,
                    fileSizeBytes = fileSizeBytes,
                    createdAt = createdAt,
                    state = "completed",
                    retryCount = retryCount,
                    modelId = modelId,
                    transcriptText = transcript,
                    primaryTag = tagResult.primaryTag,
                    tags = tagResult.tags
                )
                NativeQueueSpool.removePending(applicationContext, id)
                VoiceCaptureService.emitExternalEvent(
                    mapOf("type" to "transcription_updated", "recordingId" to id)
                )

                NotificationHelper.postTranscriptReadyNotification(
                    context = applicationContext,
                    recordingId = id,
                    transcript = transcript,
                    primaryTag = tagResult.primaryTag
                )

                if (deleteAudioAfter) {
                    try {
                        wavFile.delete()
                    } catch (e: Exception) {
                        Log.w(TAG, "Failed to auto-delete WAV for $id", e)
                    }
                }
            } catch (e: Throwable) {
                Log.e(TAG, "Transcription failed for $id", e)
                val nextRetries = retryCount + 1
                if (nextRetries >= MAX_RETRIES) {
                    NativeQueueSpool.writeUpdate(
                        context = applicationContext,
                        id = id,
                        audioPath = audioPath,
                        durationMs = durationMs,
                        fileSizeBytes = fileSizeBytes,
                        createdAt = createdAt,
                        state = "failed",
                        retryCount = nextRetries,
                        lastError = e.message ?: "Max retries exceeded"
                    )
                    NativeQueueSpool.removePending(applicationContext, id)
                    VoiceCaptureService.emitExternalEvent(
                        mapOf("type" to "transcription_updated", "recordingId" to id)
                    )
                } else {
                    NativeQueueSpool.enqueuePending(
                        context = applicationContext,
                        id = id,
                        audioPath = audioPath,
                        durationMs = durationMs,
                        fileSizeBytes = fileSizeBytes,
                        createdAt = createdAt,
                        retryCount = nextRetries
                    )
                    NativeQueueSpool.writeUpdate(
                        context = applicationContext,
                        id = id,
                        audioPath = audioPath,
                        durationMs = durationMs,
                        fileSizeBytes = fileSizeBytes,
                        createdAt = createdAt,
                        state = "queued",
                        retryCount = nextRetries,
                        lastError = e.message ?: "Inference error"
                    )
                    VoiceCaptureService.emitExternalEvent(
                        mapOf("type" to "transcription_updated", "recordingId" to id)
                    )
                    return Result.retry()
                }
            }
        }

        return Result.success()
    }

    companion object {
        private const val TAG = "LocalEchoWorker"
        private const val MAX_RETRIES = 3
        private const val WAKE_LOCK_TIMEOUT_MS = 10L * 60L * 1000L

        @Volatile
        private var libraryLoaded = false

        private fun ensureNativeLibraryLoaded() {
            if (!libraryLoaded) {
                synchronized(this) {
                    if (!libraryLoaded) {
                        System.loadLibrary("whisper_jni")
                        libraryLoaded = true
                    }
                }
            }
        }
    }
}
