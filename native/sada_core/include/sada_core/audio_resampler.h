#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace sada_core {

/// Converts arbitrary PCM audio (float32 or int16, mono/stereo/multi-channel,
/// any sample rate) into exact 16 kHz mono signed 16-bit PCM.
class AudioResampler {
public:
    explicit AudioResampler(uint32_t input_sample_rate = 16000, uint32_t input_channels = 1);

    void reset(uint32_t input_sample_rate, uint32_t input_channels);

    /// Resamples interleaved float32 samples in [-1, 1] into 16 kHz mono PCM16.
    void process_float(const float* samples, size_t frame_count, std::vector<int16_t>& out_pcm);

    /// Resamples interleaved signed 16-bit PCM samples into 16 kHz mono PCM16.
    void process_int16(const int16_t* samples, size_t frame_count, std::vector<int16_t>& out_pcm);

    /// Computes normalized RMS amplitude in [0.0, 1.0] for waveform visualizers.
    static double compute_rms_amplitude(const int16_t* pcm, size_t sample_count);

    static constexpr uint32_t kTargetSampleRate = 16000;

private:
    uint32_t in_rate_ = kTargetSampleRate;
    uint32_t in_channels_ = 1;
    double phase_ = 0.0;
    float last_sample_ = 0.0f;
    bool has_last_ = false;
};

}  // namespace sada_core
