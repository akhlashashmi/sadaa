package com.localecho.app.worker

import android.util.Log
import com.k2fsa.sherpa.onnx.FeatureConfig
import com.k2fsa.sherpa.onnx.OfflineModelConfig
import com.k2fsa.sherpa.onnx.OfflineMoonshineModelConfig
import com.k2fsa.sherpa.onnx.OfflineOmnilingualAsrCtcModelConfig
import com.k2fsa.sherpa.onnx.OfflineRecognizer
import com.k2fsa.sherpa.onnx.OfflineRecognizerConfig
import com.k2fsa.sherpa.onnx.OfflineSenseVoiceModelConfig
import com.k2fsa.sherpa.onnx.OfflineTransducerModelConfig
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Native on-device speech-to-text engine backed by `sherpa-onnx` v2.0.4.
 * Supports Moonshine v1 & v2 (.ort), NVIDIA Parakeet TDT, Zipformer Transducer,
 * SenseVoice Small, and Meta Omnilingual ASR 300M CTC.
 *
 * Works completely independently of Flutter so background captures (edge handle,
 * quick-settings tile, persistent notification) transcribe reliably when the UI is closed.
 */
object SherpaOnnxEngine {
    private const val TAG = "LocalEchoSherpa"
    const val ENGINE_WHISPER = "whisper_cpp"
    const val ENGINE_MOONSHINE = "moonshine"
    const val ENGINE_PARAKEET_TDT = "parakeet_tdt"
    const val ENGINE_ZIPFORMER = "zipformer"
    const val ENGINE_SENSE_VOICE = "sense_voice"
    const val ENGINE_OMNILINGUAL = "omnilingual"

    private const val TARGET_SAMPLE_RATE = 16000

    /**
     * Checks whether [dir] contains a complete, runnable sherpa-onnx model bundle.
     */
    fun isValidModelDir(dir: File, engineHint: String? = null): Boolean {
        if (!dir.isDirectory) return false
        val tokens = File(dir, "tokens.txt")
        if (!tokens.isFile || tokens.length() <= 0L) return false

        val detected = detectEngine(dir, engineHint) ?: return false
        return when (detected) {
            ENGINE_MOONSHINE -> {
                val hasV2 = File(dir, "encoder_model.ort").isFile &&
                    File(dir, "decoder_model_merged.ort").isFile
                val hasV1 = File(dir, "preprocess.onnx").isFile &&
                    File(dir, "encode.int8.onnx").isFile &&
                    File(dir, "uncached_decode.int8.onnx").isFile &&
                    File(dir, "cached_decode.int8.onnx").isFile
                hasV2 || hasV1
            }

            ENGINE_PARAKEET_TDT, ENGINE_ZIPFORMER -> {
                findFileMatching(dir, "encoder", ".onnx") != null &&
                    findFileMatching(dir, "decoder", ".onnx") != null &&
                    findFileMatching(dir, "joiner", ".onnx") != null
            }

            ENGINE_SENSE_VOICE, ENGINE_OMNILINGUAL -> {
                File(dir, "model.int8.onnx").isFile || File(dir, "model.onnx").isFile
            }

            else -> false
        }
    }

    /**
     * Determines the sherpa-onnx sub-engine for a model directory using either an explicit
     * hint or deterministic inspection of the files on disk.
     */
    fun detectEngine(dir: File, engineHint: String? = null): String? {
        if (!dir.isDirectory) return null
        when (engineHint) {
            ENGINE_MOONSHINE,
            ENGINE_PARAKEET_TDT,
            ENGINE_ZIPFORMER,
            ENGINE_SENSE_VOICE,
            ENGINE_OMNILINGUAL -> return engineHint
        }

        val name = dir.name.lowercase()
        if (File(dir, "encoder_model.ort").isFile &&
            File(dir, "decoder_model_merged.ort").isFile
        ) {
            return ENGINE_MOONSHINE
        }
        if (File(dir, "preprocess.onnx").isFile &&
            File(dir, "uncached_decode.int8.onnx").isFile
        ) {
            return ENGINE_MOONSHINE
        }
        if (name.contains("moonshine")) return ENGINE_MOONSHINE
        if (name.contains("parakeet")) return ENGINE_PARAKEET_TDT
        if (name.contains("zipformer")) return ENGINE_ZIPFORMER
        if (name.contains("sense-voice") || name.contains("sensevoice")) return ENGINE_SENSE_VOICE
        if (name.contains("omnilingual")) return ENGINE_OMNILINGUAL

        if (findFileMatching(dir, "joiner", ".onnx") != null) return ENGINE_ZIPFORMER
        return null
    }

    fun transcribe(
        modelDirPath: String,
        wavPath: String,
        threads: Int,
        language: String,
        engineHint: String? = null
    ): String {
        val modelDir = File(modelDirPath)
        if (!modelDir.isDirectory) {
            throw IllegalArgumentException("sherpa-onnx model directory missing: $modelDirPath")
        }

        val engine = detectEngine(modelDir, engineHint)
            ?: throw IllegalStateException("Unsupported sherpa-onnx model layout in ${modelDir.name}")
        val tokensPath = File(modelDir, "tokens.txt").takeIf { it.isFile }?.absolutePath
            ?: throw IllegalStateException("tokens.txt missing in ${modelDir.name}")

        val samples = readWavPcm16(wavPath)
        if (samples.isEmpty()) {
            return ""
        }

        val safeThreads = threads.coerceIn(1, 4)
        val modelConfig = buildModelConfig(
            engine = engine,
            modelDir = modelDir,
            tokensPath = tokensPath,
            threads = safeThreads,
            language = language
        )

        val config = OfflineRecognizerConfig(
            featConfig = FeatureConfig(sampleRate = TARGET_SAMPLE_RATE, featureDim = 80),
            modelConfig = modelConfig,
            decodingMethod = "greedy_search"
        )

        Log.i(TAG, "Initializing OfflineRecognizer engine=$engine dir=${modelDir.name} threads=$safeThreads")
        var recognizer: OfflineRecognizer? = null
        try {
            recognizer = OfflineRecognizer(assetManager = null, config = config)
            val stream = recognizer.createStream()
            try {
                stream.acceptWaveform(samples, TARGET_SAMPLE_RATE)
                recognizer.decode(stream)
                val result = recognizer.getResult(stream)
                return result.text.trim()
            } finally {
                try {
                    stream.release()
                } catch (_: Exception) {
                }
            }
        } finally {
            try {
                recognizer?.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun buildModelConfig(
        engine: String,
        modelDir: File,
        tokensPath: String,
        threads: Int,
        language: String
    ): OfflineModelConfig {
        return when (engine) {
            ENGINE_MOONSHINE -> {
                val encV2 = File(modelDir, "encoder_model.ort")
                val mergedV2 = File(modelDir, "decoder_model_merged.ort")
                val moonshine = if (encV2.isFile && mergedV2.isFile) {
                    OfflineMoonshineModelConfig(
                        encoder = encV2.absolutePath,
                        mergedDecoder = mergedV2.absolutePath
                    )
                } else {
                    val pre = File(modelDir, "preprocess.onnx")
                    val enc = File(modelDir, "encode.int8.onnx")
                    val uncached = File(modelDir, "uncached_decode.int8.onnx")
                    val cached = File(modelDir, "cached_decode.int8.onnx")
                    require(pre.isFile && enc.isFile && uncached.isFile && cached.isFile) {
                        "Incomplete Moonshine model files in ${modelDir.name}"
                    }
                    OfflineMoonshineModelConfig(
                        preprocessor = pre.absolutePath,
                        encoder = enc.absolutePath,
                        uncachedDecoder = uncached.absolutePath,
                        cachedDecoder = cached.absolutePath
                    )
                }
                OfflineModelConfig(
                    moonshine = moonshine,
                    tokens = tokensPath,
                    numThreads = threads,
                    provider = "cpu",
                    debug = false
                )
            }

            ENGINE_PARAKEET_TDT, ENGINE_ZIPFORMER -> {
                val encoder = findFileMatching(modelDir, "encoder", ".onnx")
                    ?: error("Transducer encoder missing in ${modelDir.name}")
                val decoder = findFileMatching(modelDir, "decoder", ".onnx")
                    ?: error("Transducer decoder missing in ${modelDir.name}")
                val joiner = findFileMatching(modelDir, "joiner", ".onnx")
                    ?: error("Transducer joiner missing in ${modelDir.name}")
                OfflineModelConfig(
                    transducer = OfflineTransducerModelConfig(
                        encoder = encoder.absolutePath,
                        decoder = decoder.absolutePath,
                        joiner = joiner.absolutePath
                    ),
                    tokens = tokensPath,
                    numThreads = threads,
                    provider = "cpu",
                    debug = false,
                    modelType = if (engine == ENGINE_PARAKEET_TDT) "nemo_transducer" else ""
                )
            }

            ENGINE_SENSE_VOICE -> {
                val modelFile = File(modelDir, "model.int8.onnx").takeIf { it.isFile }
                    ?: File(modelDir, "model.onnx").takeIf { it.isFile }
                    ?: error("SenseVoice model.onnx missing in ${modelDir.name}")
                val mappedLang = when (language.lowercase()) {
                    "en" -> "en"
                    else -> "auto"
                }
                OfflineModelConfig(
                    senseVoice = OfflineSenseVoiceModelConfig(
                        model = modelFile.absolutePath,
                        language = mappedLang,
                        useInverseTextNormalization = true
                    ),
                    tokens = tokensPath,
                    numThreads = threads,
                    provider = "cpu",
                    debug = false
                )
            }

            ENGINE_OMNILINGUAL -> {
                val modelFile = File(modelDir, "model.int8.onnx").takeIf { it.isFile }
                    ?: File(modelDir, "model.onnx").takeIf { it.isFile }
                    ?: error("Omnilingual model.onnx missing in ${modelDir.name}")
                OfflineModelConfig(
                    omnilingual = OfflineOmnilingualAsrCtcModelConfig(
                        model = modelFile.absolutePath
                    ),
                    tokens = tokensPath,
                    numThreads = threads,
                    provider = "cpu",
                    debug = false
                )
            }

            else -> error("Unsupported sherpa-onnx engine: $engine")
        }
    }

    private fun findFileMatching(dir: File, prefix: String, suffix: String): File? {
        val candidates = dir.listFiles { f ->
            f.isFile &&
                f.name.startsWith(prefix) &&
                f.name.endsWith(suffix)
        } ?: return null
        // Prefer quantized int8 ONNX files when both float and int8 exist.
        return candidates.firstOrNull { it.name.contains(".int8.") } ?: candidates.firstOrNull()
    }

    /**
     * Parses a RIFF/WAVE PCM16 file into normalized mono float32 samples at 16 kHz.
     * Safely skips arbitrary metadata chunks (`LIST`, `INFO`, `JUNK`, `fact`).
     */
    private fun readWavPcm16(wavPath: String): FloatArray {
        val file = File(wavPath)
        if (!file.isFile || file.length() < 44L) {
            throw IllegalArgumentException("Invalid or empty WAV file: $wavPath")
        }

        RandomAccessFile(file, "r").use { raf ->
            val header = ByteArray(12)
            raf.readFully(header)
            val riff = String(header, 0, 4, Charsets.US_ASCII)
            val wave = String(header, 8, 4, Charsets.US_ASCII)
            if (riff != "RIFF" || wave != "WAVE") {
                throw IllegalArgumentException("Unsupported audio container (expected RIFF/WAVE)")
            }

            var audioFormat = 1
            var numChannels = 1
            var sampleRate = TARGET_SAMPLE_RATE
            var bitsPerSample = 16
            var dataOffset = -1L
            var dataSize = 0L

            val chunkHeader = ByteArray(8)
            while (raf.filePointer + 8 <= raf.length()) {
                raf.readFully(chunkHeader)
                val chunkId = String(chunkHeader, 0, 4, Charsets.US_ASCII)
                val chunkSize = ByteBuffer.wrap(chunkHeader, 4, 4)
                    .order(ByteOrder.LITTLE_ENDIAN)
                    .int.toLong() and 0xFFFFFFFFL
                val chunkStart = raf.filePointer

                when (chunkId) {
                    "fmt " -> {
                        if (chunkSize >= 16) {
                            val fmt = ByteArray(16)
                            raf.readFully(fmt)
                            val bb = ByteBuffer.wrap(fmt).order(ByteOrder.LITTLE_ENDIAN)
                            audioFormat = bb.short.toInt() and 0xFFFF
                            numChannels = (bb.short.toInt() and 0xFFFF).coerceAtLeast(1)
                            sampleRate = bb.int
                            bb.int // byteRate
                            bb.short // blockAlign
                            bitsPerSample = bb.short.toInt() and 0xFFFF
                        }
                    }

                    "data" -> {
                        dataOffset = chunkStart
                        dataSize = minOf(chunkSize, raf.length() - chunkStart)
                        break
                    }
                }

                // RIFF chunks are word-aligned (even byte boundary).
                val nextPos = chunkStart + chunkSize + (chunkSize and 1L)
                if (nextPos <= chunkStart || nextPos > raf.length()) break
                raf.seek(nextPos)
            }

            if (dataOffset < 0 || dataSize <= 0) {
                return FloatArray(0)
            }
            if (audioFormat != 1 || bitsPerSample != 16) {
                throw IllegalArgumentException(
                    "Unsupported WAV encoding (format=$audioFormat, bits=$bitsPerSample)"
                )
            }

            raf.seek(dataOffset)
            val rawBytes = ByteArray(dataSize.toInt())
            raf.readFully(rawBytes)

            val shortBuf = ByteBuffer.wrap(rawBytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
            val totalShorts = shortBuf.remaining()
            val frameCount = totalShorts / numChannels
            if (frameCount <= 0) return FloatArray(0)

            val mono = FloatArray(frameCount)
            if (numChannels == 1) {
                for (i in 0 until frameCount) {
                    mono[i] = shortBuf.get(i) / 32768.0f
                }
            } else {
                val invChannels = 1.0f / (32768.0f * numChannels)
                var idx = 0
                for (i in 0 until frameCount) {
                    var sum = 0
                    for (ch in 0 until numChannels) {
                        sum += shortBuf.get(idx++)
                    }
                    mono[i] = sum * invChannels
                }
            }

            return if (sampleRate == TARGET_SAMPLE_RATE || sampleRate <= 0) {
                mono
            } else {
                resampleLinear(mono, sampleRate, TARGET_SAMPLE_RATE)
            }
        }
    }

    private fun resampleLinear(input: FloatArray, srcRate: Int, dstRate: Int): FloatArray {
        val ratio = srcRate.toDouble() / dstRate.toDouble()
        val outLen = (input.size / ratio).toInt().coerceAtLeast(1)
        val out = FloatArray(outLen)
        for (i in 0 until outLen) {
            val pos = i * ratio
            val idx = pos.toInt().coerceAtMost(input.size - 1)
            val next = (idx + 1).coerceAtMost(input.size - 1)
            val frac = (pos - idx).toFloat()
            out[i] = input[idx] * (1f - frac) + input[next] * frac
        }
        return out
    }
}
