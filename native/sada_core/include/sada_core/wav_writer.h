#pragma once

#include <cstdint>
#include <cstdio>
#include <mutex>
#include <string>
#include <vector>

namespace sada_core {

struct WavFinalizedInfo {
    std::string final_path;
    int64_t duration_ms = 0;
    int64_t file_size_bytes = 0;
    bool valid = false;
};

/// Crash-proof 16 kHz mono PCM16 WAV writer mirroring Android's `WavFileWriter.kt`.
/// Writes into `<path>.tmp`, checkpoints the 44-byte RIFF/WAVE header every 2 seconds,
/// and atomically renames to `<path>` on finalize.
class WavWriter {
public:
    static constexpr uint32_t kSampleRate = 16000;
    static constexpr uint16_t kChannels = 1;
    static constexpr uint16_t kBitsPerSample = 16;
    static constexpr uint32_t kHeaderSize = 44;
    static constexpr int64_t kOrphanMinBytes = 32044;  // ~1.0s of 16 kHz mono PCM16

    WavWriter() = default;
    ~WavWriter();

    WavWriter(const WavWriter&) = delete;
    WavWriter& operator=(const WavWriter&) = delete;

    bool open(const std::string& final_wav_path, std::string& out_error);
    bool write_pcm(const int16_t* samples, size_t sample_count);
    void checkpoint_header();
    WavFinalizedInfo finalize(int64_t min_duration_ms = 500);
    void abort_and_delete();

    bool is_open() const;
    int64_t data_bytes() const;
    int64_t estimated_duration_ms() const;

    /// Repairs interrupted `*.wav.tmp` files in `recordings_dir`.
    /// Files >= `kOrphanMinBytes` are header-patched and promoted to `.wav`.
    static std::vector<WavFinalizedInfo> repair_orphaned_tmps(const std::string& recordings_dir);

    /// Loads any PCM16 WAV file into normalized float32 samples at 16 kHz mono.
    /// Skips unknown metadata chunks and linearly resamples if sample rate != 16 kHz.
    static bool read_wav_pcm16_as_float_16k(
        const std::string& wav_path,
        std::vector<float>& out_samples,
        std::string& out_error);

private:
    void patch_header_locked(uint32_t data_size_bytes);

    mutable std::mutex mutex_;
    FILE* file_ = nullptr;
    std::string final_path_;
    std::string tmp_path_;
    uint64_t data_bytes_ = 0;
};

}  // namespace sada_core
