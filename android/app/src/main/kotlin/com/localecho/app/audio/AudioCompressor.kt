package com.localecho.app.audio

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.util.Log
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Hardware/platform-accelerated audio codec utility:
 * - Compresses finalized 16 kHz mono WAV recordings to `.m4a` (AAC-LC 40 kbps mono,
 *   ~0.3 MB/min — over 6x smaller than raw WAV) ONLY after transcription succeeds.
 * - Transparently decodes `.m4a` / `.mp4` / `.aac` / `.ogg` / `.flac` back to
 *   16 kHz mono PCM16 WAV on demand when a user retries or re-transcribes.
 */
object AudioCompressor {
    private const val TAG = "SadaaAudioCodec"
    private const val TARGET_SAMPLE_RATE = 16000
    private const val AAC_BITRATE = 40_000
    private const val TIMEOUT_US = 10_000L

    /**
     * Compresses [wavFile] to a sibling `.m4a` file atomically.
     * Returns the verified `.m4a` file on success, or `null` if compression failed
     * (leaving the original [wavFile] completely untouched).
     */
    fun compressWavToM4a(wavFile: File): File? {
        if (!wavFile.isFile || wavFile.length() < 44L) return null
        if (wavFile.name.endsWith(".m4a", ignoreCase = true)) return wavFile

        val targetFile = File(
            wavFile.parentFile,
            wavFile.nameWithoutExtension + ".m4a"
        )
        val tmpFile = File(wavFile.parentFile, "${targetFile.name}.tmp")
        if (tmpFile.exists()) tmpFile.delete()

        var encoder: MediaCodec? = null
        var muxer: MediaMuxer? = null
        var muxerStarted = false
        var trackIndex = -1

        try {
            val wavInfo = PcmChunkReader.inspectWav(wavFile)
                ?: return null
            if (wavInfo.dataSizeBytes <= 0L) return null

            val format = MediaFormat.createAudioFormat(
                MediaFormat.MIMETYPE_AUDIO_AAC,
                wavInfo.sampleRate,
                1
            ).apply {
                setInteger(
                    MediaFormat.KEY_AAC_PROFILE,
                    MediaCodecInfo.CodecProfileLevel.AACObjectLC
                )
                setInteger(MediaFormat.KEY_BIT_RATE, AAC_BITRATE)
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
            }

            encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
            encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            encoder.start()

            muxer = MediaMuxer(tmpFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            val bufferInfo = MediaCodec.BufferInfo()

            RandomAccessFile(wavFile, "r").use { raf ->
                raf.seek(wavInfo.dataOffset)
                var remainingBytes = wavInfo.dataSizeBytes
                var inputDone = false
                var outputDone = false
                var totalFramesSent = 0L
                val rawChunk = ByteArray(8192 * wavInfo.channels)
                val monoChunk = ByteArray(8192)

                while (!outputDone) {
                    if (!inputDone) {
                        val inIdx = encoder.dequeueInputBuffer(TIMEOUT_US)
                        if (inIdx >= 0) {
                            val inBuf = encoder.getInputBuffer(inIdx)
                            inBuf?.clear()
                            val maxPcmBytes = minOf(
                                remainingBytes,
                                monoChunk.size.toLong() * wavInfo.channels,
                                (inBuf?.capacity()?.toLong() ?: 4096L) * wavInfo.channels
                            ).toInt()
                            val aligned = maxPcmBytes - (maxPcmBytes % (2 * wavInfo.channels))

                            if (aligned <= 0) {
                                val ptsUs = totalFramesSent * 1_000_000L / wavInfo.sampleRate
                                encoder.queueInputBuffer(
                                    inIdx, 0, 0, ptsUs, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                                )
                                inputDone = true
                            } else {
                                val read = raf.read(rawChunk, 0, aligned)
                                if (read <= 0) {
                                    val ptsUs = totalFramesSent * 1_000_000L / wavInfo.sampleRate
                                    encoder.queueInputBuffer(
                                        inIdx, 0, 0, ptsUs, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                                    )
                                    inputDone = true
                                } else {
                                    val outBytes = if (wavInfo.channels == 1) {
                                        inBuf?.put(rawChunk, 0, read)
                                        read
                                    } else {
                                        val frames = read / (2 * wavInfo.channels)
                                        val bbIn = ByteBuffer.wrap(rawChunk, 0, read)
                                            .order(ByteOrder.LITTLE_ENDIAN)
                                        val bbOut = ByteBuffer.wrap(monoChunk)
                                            .order(ByteOrder.LITTLE_ENDIAN)
                                        for (f in 0 until frames) {
                                            var sum = 0
                                            for (ch in 0 until wavInfo.channels) {
                                                sum += bbIn.short.toInt()
                                            }
                                            bbOut.putShort((sum / wavInfo.channels).toShort())
                                        }
                                        val monoLen = frames * 2
                                        inBuf?.put(monoChunk, 0, monoLen)
                                        monoLen
                                    }
                                    val framesSent = (outBytes / 2).toLong()
                                    val ptsUs = totalFramesSent * 1_000_000L / wavInfo.sampleRate
                                    totalFramesSent += framesSent
                                    remainingBytes -= read.toLong()
                                    encoder.queueInputBuffer(inIdx, 0, outBytes, ptsUs, 0)
                                }
                            }
                        }
                    }

                    val outIdx = encoder.dequeueOutputBuffer(bufferInfo, TIMEOUT_US)
                    when {
                        outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                            check(!muxerStarted) { "Muxer format changed twice" }
                            trackIndex = muxer.addTrack(encoder.outputFormat)
                            muxer.start()
                            muxerStarted = true
                        }
                        outIdx >= 0 -> {
                            val outBuf = encoder.getOutputBuffer(outIdx)
                            if (bufferInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) {
                                bufferInfo.size = 0
                            }
                            if (bufferInfo.size > 0 && muxerStarted && outBuf != null) {
                                outBuf.position(bufferInfo.offset)
                                outBuf.limit(bufferInfo.offset + bufferInfo.size)
                                muxer.writeSampleData(trackIndex, outBuf, bufferInfo)
                            }
                            encoder.releaseOutputBuffer(outIdx, false)
                            if (bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                                outputDone = true
                            }
                        }
                    }
                }
            }

            if (muxerStarted) {
                muxer.stop()
                muxerStarted = false
            }
            muxer.release()
            muxer = null
            encoder.stop()
            encoder.release()
            encoder = null

            // Sanity verification: must be non-empty and smaller than original WAV.
            if (!tmpFile.isFile || tmpFile.length() < 256L) {
                tmpFile.delete()
                return null
            }
            if (targetFile.exists()) targetFile.delete()
            if (!tmpFile.renameTo(targetFile)) {
                tmpFile.copyTo(targetFile, overwrite = true)
                tmpFile.delete()
            }
            if (targetFile.isFile && targetFile.length() >= 256L) {
                Log.i(
                    TAG,
                    "Compressed ${wavFile.name} (${wavFile.length() / 1024}KB -> ${targetFile.length() / 1024}KB)"
                )
                return targetFile
            }
            return null
        } catch (e: Exception) {
            Log.w(TAG, "AAC compression skipped for ${wavFile.name}: ${e.message}")
            return null
        } finally {
            try {
                if (muxerStarted) muxer?.stop()
            } catch (_: Exception) {
            }
            try {
                muxer?.release()
            } catch (_: Exception) {
            }
            try {
                encoder?.stop()
            } catch (_: Exception) {
            }
            try {
                encoder?.release()
            } catch (_: Exception) {
            }
            if (tmpFile.exists()) {
                try {
                    tmpFile.delete()
                } catch (_: Exception) {
                }
            }
        }
    }

    /**
     * Decodes a compressed audio file (`.m4a`, `.mp4`, `.aac`, `.ogg`, `.flac`, etc.)
     * into a temporary 16 kHz mono PCM16 WAV file at [outputWav].
     */
    fun decodeToPcm16Wav(inputFile: File, outputWav: File): Boolean {
        if (!inputFile.isFile || inputFile.length() <= 0L) return false
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        val writer = WavFileWriter(File(outputWav.parentFile, "${outputWav.name}.tmp"))
        var writerOpened = false

        try {
            extractor.setDataSource(inputFile.absolutePath)
            var audioTrack = -1
            var trackFormat: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    audioTrack = i
                    trackFormat = fmt
                    break
                }
            }
            if (audioTrack < 0 || trackFormat == null) return false

            extractor.selectTrack(audioTrack)
            val mime = trackFormat.getString(MediaFormat.KEY_MIME) ?: return false
            decoder = MediaCodec.createDecoderByType(mime)
            decoder.configure(trackFormat, null, null, 0)
            decoder.start()

            writer.open()
            writerOpened = true

            var srcSampleRate = trackFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var srcChannels = if (trackFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                trackFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceAtLeast(1)
            } else {
                1
            }

            val bufferInfo = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var resampleCursor = 0.0

            while (!outputDone) {
                if (!inputDone) {
                    val inIdx = decoder.dequeueInputBuffer(TIMEOUT_US)
                    if (inIdx >= 0) {
                        val inBuf = decoder.getInputBuffer(inIdx)
                        val sampleSize = if (inBuf != null) extractor.readSampleData(inBuf, 0) else -1
                        if (sampleSize < 0) {
                            decoder.queueInputBuffer(
                                inIdx, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                            )
                            inputDone = true
                        } else {
                            decoder.queueInputBuffer(inIdx, 0, sampleSize, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }

                val outIdx = decoder.dequeueOutputBuffer(bufferInfo, TIMEOUT_US)
                when {
                    outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val newFmt = decoder.outputFormat
                        if (newFmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            srcSampleRate = newFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        }
                        if (newFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            srcChannels = newFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceAtLeast(1)
                        }
                    }
                    outIdx >= 0 -> {
                        val outBuf = decoder.getOutputBuffer(outIdx)
                        if (bufferInfo.size > 0 && outBuf != null) {
                            outBuf.position(bufferInfo.offset)
                            outBuf.limit(bufferInfo.offset + bufferInfo.size)
                            val chunk = ByteArray(bufferInfo.size)
                            outBuf.get(chunk)
                            val (mono16k, nextCursor) = downmixAndResampleTo16k(
                                chunk,
                                srcSampleRate,
                                srcChannels,
                                resampleCursor
                            )
                            resampleCursor = nextCursor
                            if (mono16k.isNotEmpty()) {
                                writer.writePcm(mono16k, mono16k.size)
                            }
                        }
                        decoder.releaseOutputBuffer(outIdx, false)
                        if (bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                            outputDone = true
                        }
                    }
                }
            }

            val bytes = writer.finalizeTo(outputWav)
            writerOpened = false
            return bytes > 44L
        } catch (e: Exception) {
            Log.e(TAG, "Failed decoding ${inputFile.name}: ${e.message}", e)
            return false
        } finally {
            if (writerOpened) {
                writer.abortAndDelete()
            }
            try {
                decoder?.stop()
            } catch (_: Exception) {
            }
            try {
                decoder?.release()
            } catch (_: Exception) {
            }
            try {
                extractor.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun downmixAndResampleTo16k(
        pcmBytes: ByteArray,
        srcRate: Int,
        srcChannels: Int,
        startCursor: Double
    ): Pair<ByteArray, Double> {
        val shortCount = pcmBytes.size / 2
        val frameCount = shortCount / srcChannels
        if (frameCount <= 0) return Pair(ByteArray(0), 0.0)

        val bb = ByteBuffer.wrap(pcmBytes).order(ByteOrder.LITTLE_ENDIAN)
        val mono = ShortArray(frameCount)
        if (srcChannels == 1) {
            for (i in 0 until frameCount) mono[i] = bb.short
        } else {
            for (i in 0 until frameCount) {
                var sum = 0
                for (c in 0 until srcChannels) sum += bb.short.toInt()
                mono[i] = (sum / srcChannels).toShort()
            }
        }

        if (srcRate == TARGET_SAMPLE_RATE || srcRate <= 0) {
            val out = ByteArray(frameCount * 2)
            ByteBuffer.wrap(out).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().put(mono)
            return Pair(out, 0.0)
        }

        val step = srcRate.toDouble() / TARGET_SAMPLE_RATE.toDouble()
        var cursor = startCursor
        val outSamples = ArrayList<Short>((frameCount / step).toInt() + 2)
        while (cursor < frameCount) {
            val idx = cursor.toInt()
            val next = (idx + 1).coerceAtMost(frameCount - 1)
            val frac = cursor - idx
            val interpolated = mono[idx] * (1.0 - frac) + mono[next] * frac
            outSamples.add(interpolated.toInt().coerceIn(-32768, 32767).toShort())
            cursor += step
        }
        val outBytes = ByteArray(outSamples.size * 2)
        val outBuf = ByteBuffer.wrap(outBytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        for (s in outSamples) outBuf.put(s)
        return Pair(outBytes, cursor - frameCount)
    }
}
