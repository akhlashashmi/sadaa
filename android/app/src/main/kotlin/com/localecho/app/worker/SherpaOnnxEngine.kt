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

/**
 * Native on-device speech-to-text engine backed by `sherpa-onnx` v2.0.4.
 * Supports Moonshine v1 & v2 (.ort), NVIDIA Parakeet TDT, Zipformer Transducer,
 * SenseVoice Small, and Meta Omnilingual ASR 300M CTC.
 *
 * Uses a reusable [Session] so long recordings (10–60+ min) decode in bounded
 * 20–28s chunks with constant RAM instead of quadratic attention hang/OOM.
 */
object SherpaOnnxEngine {
    private const val TAG = "SadaaSherpa"
    const val ENGINE_WHISPER = "whisper_cpp"
    const val ENGINE_MOONSHINE = "moonshine"
    const val ENGINE_PARAKEET_TDT = "parakeet_tdt"
    const val ENGINE_ZIPFORMER = "zipformer"
    const val ENGINE_SENSE_VOICE = "sense_voice"
    const val ENGINE_OMNILINGUAL = "omnilingual"

    const val TARGET_SAMPLE_RATE = 16000

    class Session(
        modelDirPath: String,
        threads: Int,
        language: String,
        engineHint: String? = null
    ) : AutoCloseable {
        private var recognizer: OfflineRecognizer? = null
        val engine: String

        init {
            val modelDir = File(modelDirPath)
            if (!modelDir.isDirectory) {
                throw IllegalArgumentException("sherpa-onnx model directory missing: $modelDirPath")
            }
            engine = detectEngine(modelDir, engineHint)
                ?: throw IllegalStateException("Unsupported sherpa-onnx model layout in ${modelDir.name}")
            val tokensPath = File(modelDir, "tokens.txt").takeIf { it.isFile }?.absolutePath
                ?: throw IllegalStateException("tokens.txt missing in ${modelDir.name}")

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
            recognizer = OfflineRecognizer(assetManager = null, config = config)
        }

        fun transcribeChunk(samples: FloatArray): String {
            if (samples.isEmpty()) return ""
            val rec = recognizer ?: throw IllegalStateException("Sherpa session already closed")
            val stream = rec.createStream()
            try {
                stream.acceptWaveform(samples, TARGET_SAMPLE_RATE)
                rec.decode(stream)
                return rec.getResult(stream).text.trim()
            } finally {
                try {
                    stream.release()
                } catch (_: Exception) {
                }
            }
        }

        override fun close() {
            val rec = recognizer
            recognizer = null
            try {
                rec?.release()
            } catch (_: Exception) {
            }
        }
    }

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
        return candidates.firstOrNull { it.name.contains(".int8.") } ?: candidates.firstOrNull()
    }
}
