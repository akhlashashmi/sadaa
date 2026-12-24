package com.localecho.app.audio

import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.sqrt

/**
 * Streaming, silence-aware PCM16 WAV chunk planner and reader.
 *
 * Splits recordings of ANY length (1 minute to multiple hours) into bounded
 * 20–28s speech chunks aligned to the quietest pause boundary near the target window.
 * Keeps peak Java heap usage under ~2 MB per chunk so long clips never trigger OOM
 * or quadratic ONNX/Whisper hangs.
 */
object PcmChunkReader {
    const val TARGET_SAMPLE_RATE = 16000
    private const val MIN_CHUNK_SEC = 20
    private const val TARGET_CHUNK_SEC = 25
    private const val MAX_CHUNK_SEC = 28
    private const val SILENCE_RMS_THRESHOLD = 0.002f
    private const val ANALYSIS_WINDOW_SAMPLES = 1600  // 100 ms at 16 kHz

    data class WavInfo(
        val sampleRate: Int,
        val channels: Int,
        val bitsPerSample: Int,
        val dataOffset: Long,
        val dataSizeBytes: Long,
        val totalFrames: Long
    )

    data class ChunkSpan(
        val index: Int,
        val startFrame: Long,
        val endFrame: Long
    ) {
        val frameCount: Long get() = (endFrame - startFrame).coerceAtLeast(0L)
    }

    fun inspectWav(file: File): WavInfo? {
        if (!file.isFile || file.length() < 44L) return null
        RandomAccessFile(file, "r").use { raf ->
            val header = ByteArray(12)
            raf.readFully(header)
            val riff = String(header, 0, 4, Charsets.US_ASCII)
            val wave = String(header, 8, 4, Charsets.US_ASCII)
            if (riff != "RIFF" || wave != "WAVE") return null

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

                val nextPos = chunkStart + chunkSize + (chunkSize and 1L)
                if (nextPos <= chunkStart || nextPos > raf.length()) break
                raf.seek(nextPos)
            }

            if (dataOffset < 0 || dataSize <= 0L) return null
            if (audioFormat != 1 || bitsPerSample != 16) return null
            val bytesPerFrame = (numChannels * 2).toLong()
            val totalFrames = dataSize / bytesPerFrame
            if (totalFrames <= 0L) return null

            return WavInfo(
                sampleRate = sampleRate,
                channels = numChannels,
                bitsPerSample = bitsPerSample,
                dataOffset = dataOffset,
                dataSizeBytes = dataSize,
                totalFrames = totalFrames
            )
        }
    }

    /**
     * Plans deterministic chunk boundaries aligned to quietest 100ms dips between
     * [MIN_CHUNK_SEC] and [MAX_CHUNK_SEC] so sentences are rarely cut mid-word.
     */
    fun planChunks(wavFile: File, info: WavInfo): List<ChunkSpan> {
        val sr = info.sampleRate.coerceAtLeast(1)
        val minFrames = MIN_CHUNK_SEC.toLong() * sr
        val maxFrames = MAX_CHUNK_SEC.toLong() * sr
        val targetFrames = TARGET_CHUNK_SEC.toLong() * sr
        val tailMergeFrames = 3L * sr

        if (info.totalFrames <= maxFrames) {
            return listOf(ChunkSpan(0, 0L, info.totalFrames))
        }

        val spans = ArrayList<ChunkSpan>()
        RandomAccessFile(wavFile, "r").use { raf ->
            var cursor = 0L
            var idx = 0
            val bytesPerFrame = info.channels * 2
            val windowFrames = (ANALYSIS_WINDOW_SAMPLES * sr / TARGET_SAMPLE_RATE).coerceAtLeast(256)
            val windowBuf = ByteArray(windowFrames * bytesPerFrame)

            while (cursor < info.totalFrames) {
                val remaining = info.totalFrames - cursor
                if (remaining <= maxFrames) {
                    if (spans.isNotEmpty() && remaining <= tailMergeFrames &&
                        (info.totalFrames - spans.last().startFrame) <= 30L * sr
                    ) {
                        val last = spans.removeAt(spans.lastIndex)
                        spans.add(ChunkSpan(last.index, last.startFrame, info.totalFrames))
                    } else {
                        spans.add(ChunkSpan(idx, cursor, info.totalFrames))
                    }
                    break
                }

                // Scan [cursor + minFrames .. cursor + maxFrames] for the lowest RMS energy dip.
                val scanStart = cursor + minFrames
                val scanEnd = (cursor + maxFrames).coerceAtMost(info.totalFrames)
                var bestPos = cursor + targetFrames
                var bestRms = Float.MAX_VALUE

                var pos = scanStart
                while (pos + windowFrames <= scanEnd) {
                    raf.seek(info.dataOffset + pos * bytesPerFrame)
                    val read = raf.read(windowBuf, 0, windowBuf.size)
                    if (read <= 0) break
                    val rms = computeRmsBytes(windowBuf, read, info.channels)
                    if (rms < bestRms) {
                        bestRms = rms
                        bestPos = pos + (windowFrames / 2)
                    }
                    pos += windowFrames
                }

                spans.add(ChunkSpan(idx++, cursor, bestPos))
                cursor = bestPos
            }
        }
        return spans
    }

    /**
     * Reads one chunk span as normalized 16 kHz mono float32 samples in [-1f, 1f].
     */
    fun readChunkAs16kMono(wavFile: File, info: WavInfo, span: ChunkSpan): FloatArray {
        val frames = span.frameCount.toInt()
        if (frames <= 0) return FloatArray(0)
        val bytesPerFrame = info.channels * 2
        val byteLen = frames * bytesPerFrame
        val raw = ByteArray(byteLen)

        RandomAccessFile(wavFile, "r").use { raf ->
            raf.seek(info.dataOffset + span.startFrame * bytesPerFrame)
            raf.readFully(raw)
        }

        val shortBuf = ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        val mono = FloatArray(frames)
        if (info.channels == 1) {
            for (i in 0 until frames) {
                mono[i] = shortBuf.get(i) / 32768.0f
            }
        } else {
            val inv = 1.0f / (32768.0f * info.channels)
            var sIdx = 0
            for (i in 0 until frames) {
                var sum = 0
                for (ch in 0 until info.channels) {
                    sum += shortBuf.get(sIdx++)
                }
                mono[i] = sum * inv
            }
        }

        return if (info.sampleRate == TARGET_SAMPLE_RATE || info.sampleRate <= 0) {
            mono
        } else {
            resampleLinear(mono, info.sampleRate, TARGET_SAMPLE_RATE)
        }
    }

    fun computeRms(samples: FloatArray): Float {
        if (samples.isEmpty()) return 0f
        var sumSq = 0.0
        for (s in samples) {
            sumSq += s * s
        }
        return sqrt(sumSq / samples.size).toFloat()
    }

    fun isMostlySilent(samples: FloatArray): Boolean = computeRms(samples) < SILENCE_RMS_THRESHOLD

    private fun computeRmsBytes(bytes: ByteArray, length: Int, channels: Int): Float {
        val samples = length / 2
        if (samples <= 0) return 0f
        var sumSq = 0.0
        var i = 0
        while (i + 1 < length) {
            val lo = bytes[i].toInt() and 0xFF
            val hi = bytes[i + 1].toInt()
            val v = ((hi shl 8) or lo).toShort() / 32768.0f
            sumSq += v * v
            i += 2
        }
        return sqrt(sumSq / (samples / channels.coerceAtLeast(1)).coerceAtLeast(1)).toFloat()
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
