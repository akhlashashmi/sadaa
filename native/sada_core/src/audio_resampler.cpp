#include "sada_core/audio_resampler.h"

#include <algorithm>
#include <cmath>

namespace sada_core {

namespace {

inline int16_t float_to_pcm16(float x) {
    const float clamped = std::clamp(x, -1.0f, 1.0f);
    return static_cast<int16_t>(std::lround(clamped * 32767.0f));
}

}  // namespace

AudioResampler::AudioResampler(uint32_t input_sample_rate, uint32_t input_channels) {
    reset(input_sample_rate, input_channels);
}

void AudioResampler::reset(uint32_t input_sample_rate, uint32_t input_channels) {
    in_rate_ = input_sample_rate > 0 ? input_sample_rate : kTargetSampleRate;
    in_channels_ = input_channels > 0 ? input_channels : 1;
    phase_ = 0.0;
    last_sample_ = 0.0f;
    has_last_ = false;
}

void AudioResampler::process_float(
    const float* samples,
    size_t frame_count,
    std::vector<int16_t>& out_pcm) {
    out_pcm.clear();
    if (!samples || frame_count == 0) return;

    // Fast path: already 16 kHz mono.
    if (in_rate_ == kTargetSampleRate && in_channels_ == 1) {
        out_pcm.reserve(frame_count);
        for (size_t i = 0; i < frame_count; ++i) {
            out_pcm.push_back(float_to_pcm16(samples[i]));
        }
        return;
    }

    // Downmix interleaved channels to mono float buffer.
    std::vector<float> mono;
    mono.reserve(frame_count);
    if (in_channels_ == 1) {
        mono.assign(samples, samples + frame_count);
    } else {
        const float inv_ch = 1.0f / static_cast<float>(in_channels_);
        for (size_t i = 0; i < frame_count; ++i) {
            float sum = 0.0f;
            for (uint32_t ch = 0; ch < in_channels_; ++ch) {
                sum += samples[i * in_channels_ + ch];
            }
            mono.push_back(sum * inv_ch);
        }
    }

    if (in_rate_ == kTargetSampleRate) {
        out_pcm.reserve(mono.size());
        for (float s : mono) {
            out_pcm.push_back(float_to_pcm16(s));
        }
        return;
    }

    const double step = static_cast<double>(in_rate_) / static_cast<double>(kTargetSampleRate);
    const size_t est = static_cast<size_t>(std::ceil(static_cast<double>(mono.size()) / step)) + 2;
    out_pcm.reserve(est);

    while (phase_ < static_cast<double>(mono.size())) {
        float sample = 0.0f;
        if (phase_ < 0.0) {
            const double frac = phase_ + 1.0;
            const float prev = has_last_ ? last_sample_ : mono[0];
            sample = static_cast<float>(prev + (mono[0] - prev) * frac);
        } else {
            const size_t idx = static_cast<size_t>(phase_);
            const double frac = phase_ - static_cast<double>(idx);
            const float s0 = mono[idx];
            const float s1 = (idx + 1 < mono.size()) ? mono[idx + 1] : s0;
            sample = static_cast<float>(s0 + (s1 - s0) * frac);
        }
        out_pcm.push_back(float_to_pcm16(sample));
        phase_ += step;
    }

    phase_ -= static_cast<double>(mono.size());
    last_sample_ = mono.back();
    has_last_ = true;
}

void AudioResampler::process_int16(
    const int16_t* samples,
    size_t frame_count,
    std::vector<int16_t>& out_pcm) {
    out_pcm.clear();
    if (!samples || frame_count == 0) return;

    if (in_rate_ == kTargetSampleRate && in_channels_ == 1) {
        out_pcm.assign(samples, samples + frame_count);
        return;
    }

    std::vector<float> tmp(frame_count * in_channels_);
    constexpr float kInv = 1.0f / 32768.0f;
    for (size_t i = 0; i < tmp.size(); ++i) {
        tmp[i] = static_cast<float>(samples[i]) * kInv;
    }
    process_float(tmp.data(), frame_count, out_pcm);
}

double AudioResampler::compute_rms_amplitude(const int16_t* pcm, size_t sample_count) {
    if (!pcm || sample_count == 0) return 0.0;
    double sum_sq = 0.0;
    for (size_t i = 0; i < sample_count; ++i) {
        const double norm = static_cast<double>(pcm[i]) / 32768.0;
        sum_sq += norm * norm;
    }
    const double rms = std::sqrt(sum_sq / static_cast<double>(sample_count));
    // Boost gentle speech levels so the 4-bar waveform feels lively and natural.
    return std::clamp(rms * 3.8, 0.0, 1.0);
}

}  // namespace sada_core
