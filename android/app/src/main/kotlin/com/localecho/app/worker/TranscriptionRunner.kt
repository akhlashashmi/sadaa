package com.localecho.app.worker

import android.content.Context
import android.os.PowerManager
import android.util.Log
import com.localecho.app.audio.AudioCompressor
import com.localecho.app.audio.PcmChunkReader
import com.localecho.app.notification.NotificationHelper
import com.localecho.app.service.FloatingCaptureService
import com.localecho.app.service.VoiceCaptureService
import org.json.JSONObject
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Shared single-flight, chunk-checkpointed offline transcription engine used by
 * both [TranscriptionService] (foreground service, immune to WorkManager's 10-min cap)
 * and [TranscriptionWorker] (boot/Doze fallback).
 *
 * Guarantees:
 * - Bounded RAM (~2 MB PCM per chunk) for recordings of ANY length.
 * - Per-chunk JSON checkpoints so OS kills/reboots resume at the exact unfinished chunk.
 * - Automatic model fallback if the active model is missing, corrupt, or triggers OOM.
 * - Post-completion AAC-LC `.m4a` compression (~6x smaller) only after verifying success.
 * - Never loses audio or leaves recordings silently wedged in `transcribing`.
 */
object TranscriptionRunner {
    private const val TAG = "SadaaTxRunner"
    private const val CHECKPOINTS_DIR = "transcript_checkpoints"
    private const val MAX_RETRIES = 3
    private const val WAKE_LOCK_TIMEOUT_MS = 30L * 60L * 1000L

    private val runningFlag = AtomicBoolean(false)
    private val cancelRequested = AtomicBoolean(false)

    @Volatile var isRunning: Boolean = false
        private set
    @Volatile var activeRecordingId: String? = null
        private set
    @Volatile var activeChunkIndex: Int = 0
        private set
    @Volatile var activeTotalChunks: Int = 0
        private set
    @Volatile var activePercent: Int = 0
        private set
    @Volatile var lastProgressMs: Long = 0L
        private set

    fun requestCancel() {
        cancelRequested.set(true)
        try {
            WhisperNativeBridge.nativeRequestCancel()
        } catch (_: Throwable) {
        }
    }

    fun getStatusMap(): Map<String, Any?> = mapOf(
        "isTranscribing" to isRunning,
        "recordingId" to activeRecordingId,
        "chunkIndex" to activeChunkIndex,
        "totalChunks" to activeTotalChunks,
        "percent" to activePercent,
        "lastProgressMs" to lastProgressMs
    )

    private fun checkpointsDir(context: Context): File =
        File(context.filesDir, CHECKPOINTS_DIR).apply { mkdirs() }

    private fun checkpointFile(context: Context, id: String): File {
        val safe = id.replace(Regex("[^a-zA-Z0-9_-]"), "_")
        return File(checkpointsDir(context), "$safe.json")
    }

    private fun loadCheckpoint(
        context: Context,
        id: String,
        modelId: String,
        language: String,
        totalChunks: Int
    ): Triple<String?, MutableMap<Int, String>, Boolean> {
        val file = checkpointFile(context, id)
        if (!file.isFile) return Triple(null, mutableMapOf(), false)
        return try {
            val obj = JSONObject(file.readText(Charsets.UTF_8))
            if (obj.optString("modelId") != modelId ||
                obj.optString("language") != language ||
                obj.optInt("totalChunks", -1) != totalChunks
            ) {
                file.delete()
                Triple(null, mutableMapOf(), false)
            } else {
                val resolvedLang = if (obj.isNull("resolvedLang")) null else obj.optString("resolvedLang")
                val chunks = mutableMapOf<Int, String>()
                val mapObj = obj.optJSONObject("chunks")
                if (mapObj != null) {
                    val keys = mapObj.keys()
                    while (keys.hasNext()) {
                        val k = keys.next()
                        val idx = k.toIntOrNull() ?: continue
                        chunks[idx] = mapObj.optString(k, "")
                    }
                }
                Triple(resolvedLang, chunks, chunks.isNotEmpty())
            }
        } catch (_: Exception) {
            file.delete()
            Triple(null, mutableMapOf(), false)
        }
    }

    private fun saveCheckpoint(
        context: Context,
        id: String,
        modelId: String,
        language: String,
        totalChunks: Int,
        resolvedLang: String?,
        chunks: Map<Int, String>
    ) {
        try {
            val file = checkpointFile(context, id)
            val tmp = File(file.parentFile, "${file.name}.tmp")
            val chunkObj = JSONObject()
            chunks.forEach { (k, v) -> chunkObj.put(k.toString(), v) }
            val root = JSONObject().apply {
                put("modelId", modelId)
                put("language", language)
                put("totalChunks", totalChunks)
                if (resolvedLang != null) put("resolvedLang", resolvedLang) else put("resolvedLang", JSONObject.NULL)
                put("chunks", chunkObj)
                put("updatedAt", System.currentTimeMillis())
            }
            tmp.writeText(root.toString(), Charsets.UTF_8)
            if (file.exists()) file.delete()
            if (!tmp.renameTo(file)) {
                tmp.copyTo(file, overwrite = true)
                tmp.delete()
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed writing checkpoint for $id: ${e.message}")
        }
    }

    fun deleteCheckpoint(context: Context, id: String) {
        try {
            val f = checkpointFile(context, id)
            if (f.exists()) f.delete()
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

    private fun collectAllModelsOnDisk(context: Context): List<File> {
        val candidates = listOf(
            File(context.filesDir, "whisper_models"),
            File(context.filesDir.parentFile, "files/whisper_models")
        ).distinctBy { it.absolutePath }

        val models = mutableListOf<File>()
        val seen = mutableSetOf<String>()
        for (dir in candidates) {
            dir.listFiles()?.forEach { entry ->
                if (!seen.add(entry.absolutePath)) return@forEach
                when {
                    entry.isFile && entry.name.endsWith(".bin") && entry.length() > 0L -> models.add(entry)
                    entry.isDirectory && SherpaOnnxEngine.isValidModelDir(entry) -> models.add(entry)
                }
            }
        }
        return models
    }

    private fun chooseOrderedModels(
        context: Context,
        preferredPath: String?,
        preferSmallest: Boolean = false
    ): List<String> {
        val ordered = mutableListOf<String>()
        if (preferredPath != null && isUsableModelPath(preferredPath)) {
            ordered.add(preferredPath)
        }
        val onDisk = collectAllModelsOnDisk(context)
        val sortedFallbacks = onDisk.sortedWith(
            compareBy<File>(
                { if (it.isDirectory) 1 else 0 },
                { if (it.name.contains(".en")) 1 else 0 },
                { if (preferSmallest) sizeOf(it) else -sizeOf(it) }
            )
        )
        for (f in sortedFallbacks) {
            if (!ordered.contains(f.absolutePath)) {
                ordered.add(f.absolutePath)
            }
        }
        return ordered
    }

    private fun sizeOf(f: File): Long =
        if (f.isFile) f.length() else f.walkTopDown().filter { it.isFile }.sumOf { it.length() }

    private fun modelDisplayId(file: File): String =
        if (file.isDirectory) file.name else file.nameWithoutExtension.removePrefix("ggml-")

    enum class QueueOutcome { COMPLETED, NEEDS_RETRY, STOPPED_EARLY, BUSY }

    fun processQueue(
        context: Context,
        inputModelPath: String? = null,
        inputEngineType: String? = null,
        inputThreads: Int? = null,
        inputLanguage: String? = null,
        inputHighAccuracy: Boolean? = null,
        shouldStop: () -> Boolean = { false },
        onProgress: (recordingId: String, doneChunks: Int, totalChunks: Int, pendingCount: Int) -> Unit = { _, _, _, _ -> }
    ): QueueOutcome {
        if (!runningFlag.compareAndSet(false, true)) {
            Log.i(TAG, "TranscriptionRunner already active; skipping duplicate launch.")
            return QueueOutcome.BUSY
        }

        cancelRequested.set(false)
        try {
            WhisperNativeBridge.nativeClearCancel()
        } catch (_: Throwable) {
        }

        val appCtx = context.applicationContext
        val pm = appCtx.getSystemService(Context.POWER_SERVICE) as PowerManager
        val wakeLock = pm.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "Sadaa::TranscriptionWakeLock"
        ).apply {
            setReferenceCounted(false)
            acquire(WAKE_LOCK_TIMEOUT_MS)
        }

        isRunning = true
        syncSurfaceState(appCtx, true)

        try {
            val prefs = appCtx.getSharedPreferences(WorkScheduler.PREFS_NAME, Context.MODE_PRIVATE)
            val preferredModel = inputModelPath?.takeIf { isUsableModelPath(it) }
                ?: prefs.getString(WorkScheduler.PREF_MODEL_PATH, null)?.takeIf { isUsableModelPath(it) }
            val rawEngineHint = inputEngineType?.takeIf { it.isNotBlank() }
                ?: prefs.getString(WorkScheduler.PREF_ENGINE_TYPE, null)
            val threads = (inputThreads ?: prefs.getInt(WorkScheduler.PREF_THREADS, 4)).coerceIn(1, 8)
            val language = inputLanguage?.takeIf { it.isNotBlank() }
                ?: prefs.getString(WorkScheduler.PREF_LANGUAGE, "en_ur")
                ?: "en_ur"
            val highAccuracy = inputHighAccuracy ?: prefs.getBoolean(WorkScheduler.PREF_HIGH_ACCURACY, true)
            val deleteAudioAfter = prefs.getBoolean(WorkScheduler.PREF_DELETE_AUDIO, false)

            var needsRetry = false
            var stoppedEarly = false

            // Loop until pending queue is completely empty (catches new notes recorded mid-run!).
            while (true) {
                if (cancelRequested.get() || shouldStop()) {
                    stoppedEarly = true
                    break
                }

                val pending = NativeQueueSpool.readPendingSorted(appCtx)
                if (pending.isEmpty()) break

                val candidateModels = chooseOrderedModels(appCtx, preferredModel)
                if (candidateModels.isEmpty()) {
                    NotificationHelper.postTranscriptionFailedNotification(
                        appCtx,
                        pending.first().optString("id", "pending"),
                        "Download a speech model in Sadaa to transcribe ${pending.size} queued note(s)."
                    )
                    break
                }

                val item = pending.first()
                val id = item.optString("id")
                val audioPath = item.optString("audioPath")
                val durationMs = item.optLong("durationMs", 0L)
                val fileSizeBytes = item.optLong("fileSizeBytes", 0L)
                val createdAt = item.optLong("createdAt", System.currentTimeMillis())
                val retryCount = item.optInt("retryCount", 0)

                if (id.isBlank()) continue

                if (retryCount >= MAX_RETRIES) {
                    markFailed(
                        appCtx, id, audioPath, durationMs, fileSizeBytes, createdAt, retryCount,
                        "Transcription failed after $MAX_RETRIES attempts. Tap Retry or switch to a smaller model."
                    )
                    continue
                }

                val sourceFile = File(audioPath)
                if (!sourceFile.isFile || sourceFile.length() <= 0L) {
                    markFailed(
                        appCtx, id, audioPath, durationMs, fileSizeBytes, createdAt, retryCount,
                        "Audio file missing on disk."
                    )
                    continue
                }

                activeRecordingId = id
                activeChunkIndex = 0
                activeTotalChunks = 0
                activePercent = 0
                lastProgressMs = System.currentTimeMillis()

                // Renew wake lock for each recording so long queues stay awake.
                try {
                    wakeLock.acquire(WAKE_LOCK_TIMEOUT_MS)
                } catch (_: Exception) {
                }

                // Decode compressed audio (e.g., .m4a) to a temporary 16 kHz mono WAV when needed.
                var tempWav: File? = null
                val wavFile = try {
                    if (sourceFile.extension.equals("wav", ignoreCase = true) &&
                        PcmChunkReader.inspectWav(sourceFile) != null
                    ) {
                        sourceFile
                    } else {
                        val cacheDir = File(appCtx.cacheDir, "tx_decode").apply { mkdirs() }
                        val decoded = File(cacheDir, "${id}_${System.currentTimeMillis()}.wav")
                        if (!AudioCompressor.decodeToPcm16Wav(sourceFile, decoded)) {
                            throw IllegalStateException("Could not decode audio file (${sourceFile.extension}).")
                        }
                        tempWav = decoded
                        decoded
                    }
                } catch (e: Exception) {
                    markFailed(
                        appCtx, id, audioPath, durationMs, fileSizeBytes, createdAt, retryCount + 1,
                        e.message ?: "Unsupported audio format."
                    )
                    continue
                }

                try {
                    val wavInfo = PcmChunkReader.inspectWav(wavFile)
                        ?: throw IllegalStateException("Unreadable WAV header.")
                    val spans = PcmChunkReader.planChunks(wavFile, wavInfo)
                    activeTotalChunks = spans.size

                    // Try candidate models in order (preferred first, falling back if corrupt/OOM).
                    var succeeded = false
                    var lastErrorMsg: String? = null
                    var usedModelId = "unknown"
                    var finalTranscript = ""

                    val modelsToTry = candidateModels.toMutableList()
                    var modelIdx = 0
                    while (modelIdx < modelsToTry.size && !succeeded) {
                        if (cancelRequested.get() || shouldStop()) {
                            stoppedEarly = true
                            break
                        }

                        val candidatePath = modelsToTry[modelIdx++]
                        val modelFile = File(candidatePath)
                        val isSherpa = modelFile.isDirectory
                        val modelId = modelDisplayId(modelFile)
                        val resolvedEngine = if (isSherpa) {
                            SherpaOnnxEngine.detectEngine(modelFile, rawEngineHint)
                                ?: SherpaOnnxEngine.ENGINE_MOONSHINE
                        } else {
                            SherpaOnnxEngine.ENGINE_WHISPER
                        }

                        try {
                            val (savedLang, chunkMap, resumed) = loadCheckpoint(
                                appCtx, id, modelId, language, spans.size
                            )
                            var resolvedLang = savedLang
                            if (resumed) {
                                Log.i(TAG, "Resuming $id at ${chunkMap.size}/${spans.size} chunks with $modelId")
                            }

                            // Notify UI that we are actively transcribing (without removing pending_queue!).
                            NativeQueueSpool.writeUpdate(
                                context = appCtx,
                                id = id,
                                audioPath = audioPath,
                                durationMs = durationMs,
                                fileSizeBytes = fileSizeBytes,
                                createdAt = createdAt,
                                state = "transcribing",
                                retryCount = retryCount,
                                modelId = modelId
                            )
                            VoiceCaptureService.emitExternalEvent(
                                mapOf(
                                    "type" to "transcription_progress",
                                    "recordingId" to id,
                                    "chunkIndex" to chunkMap.size,
                                    "totalChunks" to spans.size,
                                    "percent" to ((chunkMap.size * 100) / spans.size.coerceAtLeast(1))
                                )
                            )
                            onProgress(id, chunkMap.size, spans.size, pending.size)

                            if (isSherpa) {
                                SherpaOnnxEngine.Session(
                                    modelDirPath = candidatePath,
                                    threads = threads,
                                    language = language,
                                    engineHint = resolvedEngine
                                ).use { session ->
                                    for (span in spans) {
                                        if (cancelRequested.get() || shouldStop()) {
                                            stoppedEarly = true
                                            break
                                        }
                                        if (chunkMap.containsKey(span.index)) continue

                                        val pcm = PcmChunkReader.readChunkAs16kMono(wavFile, wavInfo, span)
                                        val chunkText = if (PcmChunkReader.isMostlySilent(pcm)) {
                                            ""
                                        } else {
                                            session.transcribeChunk(pcm)
                                        }
                                        chunkMap[span.index] = chunkText
                                        saveCheckpoint(
                                            appCtx, id, modelId, language, spans.size, resolvedLang, chunkMap
                                        )
                                        val done = chunkMap.size
                                        activeChunkIndex = done
                                        activePercent = (done * 100) / spans.size.coerceAtLeast(1)
                                        lastProgressMs = System.currentTimeMillis()
                                        onProgress(id, done, spans.size, pending.size)
                                        VoiceCaptureService.emitExternalEvent(
                                            mapOf(
                                                "type" to "transcription_progress",
                                                "recordingId" to id,
                                                "chunkIndex" to done,
                                                "totalChunks" to spans.size,
                                                "percent" to activePercent
                                            )
                                        )
                                    }
                                }
                            } else {
                                WhisperNativeBridge.Session(candidatePath).use { session ->
                                    for (span in spans) {
                                        if (cancelRequested.get() || shouldStop()) {
                                            stoppedEarly = true
                                            break
                                        }
                                        if (chunkMap.containsKey(span.index)) continue

                                        val pcm = PcmChunkReader.readChunkAs16kMono(wavFile, wavInfo, span)
                                        val chunkText = if (PcmChunkReader.isMostlySilent(pcm)) {
                                            ""
                                        } else {
                                            if (resolvedLang == null) {
                                                resolvedLang = session.detectLanguage(pcm, threads, language)
                                            }
                                            session.transcribeChunk(
                                                pcm,
                                                threads = threads,
                                                language = resolvedLang ?: language,
                                                highAccuracy = highAccuracy
                                            )
                                        }
                                        chunkMap[span.index] = chunkText
                                        saveCheckpoint(
                                            appCtx, id, modelId, language, spans.size, resolvedLang, chunkMap
                                        )
                                        val done = chunkMap.size
                                        activeChunkIndex = done
                                        activePercent = (done * 100) / spans.size.coerceAtLeast(1)
                                        lastProgressMs = System.currentTimeMillis()
                                        onProgress(id, done, spans.size, pending.size)
                                        VoiceCaptureService.emitExternalEvent(
                                            mapOf(
                                                "type" to "transcription_progress",
                                                "recordingId" to id,
                                                "chunkIndex" to done,
                                                "totalChunks" to spans.size,
                                                "percent" to activePercent
                                            )
                                        )
                                    }
                                }
                            }

                            if (stoppedEarly) {
                                break
                            }

                            // Assemble chunks in strict order with single space boundaries.
                            val parts = mutableListOf<String>()
                            for (i in spans.indices) {
                                val t = chunkMap[i]?.trim()
                                if (!t.isNullOrEmpty()) parts.add(t)
                            }
                            finalTranscript = parts.joinToString(" ").trim()
                            usedModelId = modelId
                            succeeded = true
                        } catch (oom: OutOfMemoryError) {
                            Log.e(TAG, "OOM running $modelId on $id; falling back to smaller model.", oom)
                            lastErrorMsg = "Not enough memory for $modelId."
                            // Prioritize smallest models next on OOM.
                            val smaller = chooseOrderedModels(appCtx, null, preferSmallest = true)
                            for (s in smaller) {
                                if (!modelsToTry.contains(s)) modelsToTry.add(s)
                            }
                        } catch (e: Throwable) {
                            if (cancelRequested.get() || e.message == "TRANSCRIPTION_CANCELLED") {
                                stoppedEarly = true
                                break
                            }
                            Log.e(TAG, "Model $modelId failed for $id: ${e.message}", e)
                            lastErrorMsg = e.message ?: "Inference error with $modelId"
                        }
                    }

                    if (stoppedEarly) {
                        // Put record cleanly back to queued while preserving saved chunks!
                        NativeQueueSpool.writeUpdate(
                            context = appCtx,
                            id = id,
                            audioPath = audioPath,
                            durationMs = durationMs,
                            fileSizeBytes = fileSizeBytes,
                            createdAt = createdAt,
                            state = "queued",
                            retryCount = retryCount
                        )
                        VoiceCaptureService.emitExternalEvent(
                            mapOf("type" to "transcription_updated", "recordingId" to id)
                        )
                        break
                    }

                    if (!succeeded) {
                        val nextRetry = retryCount + 1
                        if (nextRetry >= MAX_RETRIES) {
                            markFailed(
                                appCtx, id, audioPath, durationMs, fileSizeBytes, createdAt, nextRetry,
                                lastErrorMsg ?: "All downloaded models failed to transcribe this clip."
                            )
                        } else {
                            NativeQueueSpool.enqueuePending(
                                context = appCtx,
                                id = id,
                                audioPath = audioPath,
                                durationMs = durationMs,
                                fileSizeBytes = fileSizeBytes,
                                createdAt = createdAt,
                                retryCount = nextRetry
                            )
                            NativeQueueSpool.writeUpdate(
                                context = appCtx,
                                id = id,
                                audioPath = audioPath,
                                durationMs = durationMs,
                                fileSizeBytes = fileSizeBytes,
                                createdAt = createdAt,
                                state = "queued",
                                retryCount = nextRetry,
                                lastError = lastErrorMsg ?: "Retrying shortly"
                            )
                            VoiceCaptureService.emitExternalEvent(
                                mapOf("type" to "transcription_updated", "recordingId" to id)
                            )
                            needsRetry = true
                            break
                        }
                        continue
                    }

                    // Transcript succeeded! Clean up checkpoint.
                    deleteCheckpoint(appCtx, id)

                    // Compress WAV -> M4A (AAC-LC ~6x smaller) only AFTER verified success.
                    var finalAudioPath = audioPath
                    var finalFileSize = fileSizeBytes
                    if (deleteAudioAfter) {
                        try {
                            sourceFile.delete()
                        } catch (_: Exception) {
                        }
                    } else if (sourceFile.extension.equals("wav", ignoreCase = true)) {
                        val compressed = AudioCompressor.compressWavToM4a(sourceFile)
                        if (compressed != null && compressed.isFile && compressed.length() >= 256L) {
                            finalAudioPath = compressed.absolutePath
                            finalFileSize = compressed.length()
                            try {
                                sourceFile.delete()
                            } catch (_: Exception) {
                            }
                        }
                    }

                    val tagResult = DeterministicTagEngine.classify(finalTranscript)
                    NativeQueueSpool.writeUpdate(
                        context = appCtx,
                        id = id,
                        audioPath = finalAudioPath,
                        durationMs = durationMs,
                        fileSizeBytes = finalFileSize,
                        createdAt = createdAt,
                        state = "completed",
                        retryCount = retryCount,
                        modelId = usedModelId,
                        transcriptText = finalTranscript,
                        primaryTag = tagResult.primaryTag,
                        tags = tagResult.tags
                    )
                    NativeQueueSpool.removePending(appCtx, id)
                    VoiceCaptureService.emitExternalEvent(
                        mapOf("type" to "transcription_updated", "recordingId" to id)
                    )
                    NotificationHelper.postTranscriptReadyNotification(
                        context = appCtx,
                        recordingId = id,
                        transcript = finalTranscript,
                        primaryTag = tagResult.primaryTag
                    )
                } finally {
                    if (tempWav != null && tempWav.exists()) {
                        try {
                            tempWav.delete()
                        } catch (_: Exception) {
                        }
                    }
                }
            }

            return when {
                stoppedEarly -> QueueOutcome.STOPPED_EARLY
                needsRetry -> QueueOutcome.NEEDS_RETRY
                else -> QueueOutcome.COMPLETED
            }
        } finally {
            activeRecordingId = null
            activeChunkIndex = 0
            activeTotalChunks = 0
            activePercent = 0
            isRunning = false
            runningFlag.set(false)
            syncSurfaceState(appCtx, false)
            if (wakeLock.isHeld) {
                try {
                    wakeLock.release()
                } catch (_: Exception) {
                }
            }
        }
    }

    private fun markFailed(
        context: Context,
        id: String,
        audioPath: String,
        durationMs: Long,
        fileSizeBytes: Long,
        createdAt: Long,
        retryCount: Int,
        reason: String
    ) {
        NativeQueueSpool.writeUpdate(
            context = context,
            id = id,
            audioPath = audioPath,
            durationMs = durationMs,
            fileSizeBytes = fileSizeBytes,
            createdAt = createdAt,
            state = "failed",
            retryCount = retryCount,
            lastError = reason
        )
        NativeQueueSpool.removePending(context, id)
        NotificationHelper.postTranscriptionFailedNotification(context, id, reason)
        VoiceCaptureService.emitExternalEvent(
            mapOf("type" to "transcription_updated", "recordingId" to id)
        )
    }

    private fun syncSurfaceState(context: Context, transcribing: Boolean) {
        try {
            FloatingCaptureService.notifyStateChanged(context, transcribing = transcribing)
        } catch (_: Exception) {
        }
        try {
            com.localecho.app.tile.QuickCaptureTileService.requestTileSync(context)
        } catch (_: Exception) {
        }
        try {
            val prefs = context.getSharedPreferences(WorkScheduler.PREFS_NAME, Context.MODE_PRIVATE)
            if (prefs.getBoolean(WorkScheduler.PREF_PERSISTENT_NOTIFICATION, false)) {
                NotificationHelper.postPersistentQuickCaptureNotification(
                    context,
                    isRecording = VoiceCaptureService.isCapturing,
                    isTranscribing = transcribing
                )
            }
        } catch (_: Exception) {
        }
    }
}
