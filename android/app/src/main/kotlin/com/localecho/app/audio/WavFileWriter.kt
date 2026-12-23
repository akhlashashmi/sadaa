package com.localecho.app.audio

import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile

/**
 * Crash-safe 16 kHz mono 16-bit PCM RIFF/WAVE writer with periodic header
 * checkpointing so even a sudden OOM kill or reboot leaves a playable WAV file.
 */
class WavFileWriter(
    private val tmpFile: File,
    private val sampleRate: Int = SAMPLE_RATE_HZ,
    private val channels: Short = 1,
    private val bitsPerSample: Short = 16
) {
    private var outputStream: FileOutputStream? = null
    private var pcmBytesWritten: Long = 0

    @Synchronized
    fun open() {
        tmpFile.parentFile?.mkdirs()
        val fos = FileOutputStream(tmpFile, false)
        // Reserve 44 bytes for the RIFF/WAVE header.
        fos.write(ByteArray(HEADER_SIZE_BYTES))
        fos.flush()
        outputStream = fos
        pcmBytesWritten = 0
    }

    @Synchronized
    fun writePcm(buffer: ByteArray, length: Int) {
        if (length <= 0) return
        val fos = outputStream ?: return
        fos.write(buffer, 0, length)
        pcmBytesWritten += length.toLong()
    }

    /**
     * Periodically flushes buffered PCM and patches the 44-byte RIFF/WAVE header
     * on disk so an abrupt process kill preserves virtually every spoken word.
     */
    @Synchronized
    fun checkpointHeader() {
        val fos = outputStream ?: return
        if (pcmBytesWritten <= 0L || !tmpFile.exists()) return
        try {
            fos.flush()
            RandomAccessFile(tmpFile, "rw").use { raf ->
                raf.seek(0)
                raf.write(buildWavHeader(pcmBytesWritten, sampleRate, channels, bitsPerSample))
            }
        } catch (_: Exception) {
        }
    }

    /**
     * Patches the 44-byte RIFF/WAVE header, syncs to disk, and atomically renames
     * `*.wav.tmp` to [finalFile]. Returns final file size in bytes.
     */
    @Synchronized
    fun finalizeTo(finalFile: File): Long {
        val fos = outputStream
        outputStream = null
        try {
            fos?.flush()
            fos?.fd?.sync()
        } catch (_: Exception) {
        } finally {
            try {
                fos?.close()
            } catch (_: Exception) {
            }
        }

        if (!tmpFile.exists()) return 0L

        RandomAccessFile(tmpFile, "rw").use { raf ->
            raf.seek(0)
            raf.write(buildWavHeader(pcmBytesWritten, sampleRate, channels, bitsPerSample))
            raf.fd.sync()
        }

        if (finalFile.exists()) {
            finalFile.delete()
        }
        val renamed = tmpFile.renameTo(finalFile)
        if (!renamed) {
            tmpFile.copyTo(finalFile, overwrite = true)
            tmpFile.delete()
        }
        return finalFile.length()
    }

    @Synchronized
    fun abortAndDelete() {
        val fos = outputStream
        outputStream = null
        try {
            fos?.close()
        } catch (_: Exception) {
        }
        if (tmpFile.exists()) {
            tmpFile.delete()
        }
    }

    val bytesWritten: Long
        @Synchronized get() = pcmBytesWritten

    companion object {
        const val SAMPLE_RATE_HZ = 16000
        const val HEADER_SIZE_BYTES = 44

        /**
         * Repairs an orphaned `.wav.tmp` file left behind by an abrupt process kill,
         * patches its RIFF/WAVE header from actual bytes on disk, and promotes it to
         * [finalFile]. Returns `(finalSizeBytes, durationMs)` or null if too small.
         */
        fun repairOrphanedTmp(
            tmpFile: File,
            finalFile: File,
            sampleRate: Int = SAMPLE_RATE_HZ,
            channels: Short = 1,
            bitsPerSample: Short = 16
        ): Pair<Long, Long>? {
            if (!tmpFile.isFile) return null
            val rawLength = tmpFile.length()
            val pcmBytes = (rawLength - HEADER_SIZE_BYTES).coerceAtLeast(0L)
            // Require at least ~1.0s of audio (32,000 bytes at 16 kHz mono PCM16).
            if (pcmBytes < 32_000L) return null

            RandomAccessFile(tmpFile, "rw").use { raf ->
                raf.seek(0)
                raf.write(buildWavHeader(pcmBytes, sampleRate, channels, bitsPerSample))
                raf.fd.sync()
            }

            if (finalFile.exists()) {
                finalFile.delete()
            }
            val promoted = tmpFile.renameTo(finalFile)
            if (!promoted) {
                tmpFile.copyTo(finalFile, overwrite = true)
                tmpFile.delete()
            }

            val bytesPerMs = (sampleRate.toLong() * channels * (bitsPerSample / 8)) / 1000L
            val durationMs = if (bytesPerMs > 0L) pcmBytes / bytesPerMs else 0L
            return Pair(finalFile.length(), durationMs)
        }

        fun buildWavHeader(
            pcmDataLength: Long,
            sampleRate: Int,
            channels: Short,
            bitsPerSample: Short
        ): ByteArray {
            val totalDataLen = pcmDataLength + 36L
            val byteRate = sampleRate.toLong() * channels * (bitsPerSample / 8)
            val blockAlign = (channels * (bitsPerSample / 8)).toShort()

            val header = ByteArray(HEADER_SIZE_BYTES)
            header[0] = 'R'.code.toByte()
            header[1] = 'I'.code.toByte()
            header[2] = 'F'.code.toByte()
            header[3] = 'F'.code.toByte()
            writeLeInt(header, 4, totalDataLen.toInt())
            header[8] = 'W'.code.toByte()
            header[9] = 'A'.code.toByte()
            header[10] = 'V'.code.toByte()
            header[11] = 'E'.code.toByte()

            header[12] = 'f'.code.toByte()
            header[13] = 'm'.code.toByte()
            header[14] = 't'.code.toByte()
            header[15] = ' '.code.toByte()
            writeLeInt(header, 16, 16)
            writeLeShort(header, 20, 1)
            writeLeShort(header, 22, channels)
            writeLeInt(header, 24, sampleRate)
            writeLeInt(header, 28, byteRate.toInt())
            writeLeShort(header, 32, blockAlign)
            writeLeShort(header, 34, bitsPerSample)

            header[36] = 'd'.code.toByte()
            header[37] = 'a'.code.toByte()
            header[38] = 't'.code.toByte()
            header[39] = 'a'.code.toByte()
            writeLeInt(header, 40, pcmDataLength.toInt())
            return header
        }

        private fun writeLeInt(dest: ByteArray, offset: Int, value: Int) {
            dest[offset] = (value and 0xFF).toByte()
            dest[offset + 1] = ((value ushr 8) and 0xFF).toByte()
            dest[offset + 2] = ((value ushr 16) and 0xFF).toByte()
            dest[offset + 3] = ((value ushr 24) and 0xFF).toByte()
        }

        private fun writeLeShort(dest: ByteArray, offset: Int, value: Short) {
            val v = value.toInt()
            dest[offset] = (v and 0xFF).toByte()
            dest[offset + 1] = ((v ushr 8) and 0xFF).toByte()
        }
    }
}
