package com.localecho.app.worker

/**
 * JNI wrapper for persistent, cancellable, chunk-by-chunk whisper.cpp sessions.
 * Loads model weights once per recording instead of reloading per chunk or loading
 * the entire multi-minute WAV into memory at once.
 */
object WhisperNativeBridge {
    @Volatile
    private var loaded = false

    fun ensureLoaded() {
        if (!loaded) {
            synchronized(this) {
                if (!loaded) {
                    System.loadLibrary("whisper_jni")
                    loaded = true
                }
            }
        }
    }

    external fun nativeInitSession(modelPath: String): Long

    external fun nativeDetectLanguage(
        handle: Long,
        pcmSamples: FloatArray,
        threads: Int,
        requestedLang: String
    ): String

    external fun nativeTranscribeChunk(
        handle: Long,
        pcmSamples: FloatArray,
        threads: Int,
        language: String,
        highAccuracy: Boolean
    ): String

    external fun nativeReleaseSession(handle: Long)

    external fun nativeRequestCancel()

    external fun nativeClearCancel()

    class Session(modelPath: String) : AutoCloseable {
        private var handle: Long

        init {
            ensureLoaded()
            handle = nativeInitSession(modelPath)
            if (handle == 0L) {
                throw IllegalStateException("Failed to initialize Whisper model session.")
            }
        }

        fun detectLanguage(pcmSamples: FloatArray, threads: Int, requestedLang: String): String {
            check(handle != 0L) { "Whisper session already closed" }
            return nativeDetectLanguage(handle, pcmSamples, threads, requestedLang)
        }

        fun transcribeChunk(
            pcmSamples: FloatArray,
            threads: Int,
            language: String,
            highAccuracy: Boolean
        ): String {
            check(handle != 0L) { "Whisper session already closed" }
            return nativeTranscribeChunk(handle, pcmSamples, threads, language, highAccuracy).trim()
        }

        override fun close() {
            val h = handle
            handle = 0L
            if (h != 0L) {
                nativeReleaseSession(h)
            }
        }
    }
}
