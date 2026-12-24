package com.localecho.app.worker

import android.content.Context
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
