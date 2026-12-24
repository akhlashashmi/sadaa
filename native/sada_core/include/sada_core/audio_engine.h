#pragma once

#include <atomic>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include "sada_core/audio_resampler.h"
#include "sada_core/wav_writer.h"

namespace sada_core {

struct PlaybackState {
    int64_t position_ms = 0;
    int64_t duration_ms = 0;
    bool is_playing = false;
};

struct AudioEngineCallbacks {
    std::function<void(int64_t duration_ms, double amplitude)> on_capture_tick;
    std::function<void(int64_t position_ms, int64_t duration_ms)> on_playback_tick;
    std::function<void(int64_t duration_ms)> on_playback_completed;
    std::function<void(const std::string& error)> on_capture_error;
};

/// Cross-platform native audio capture & playback engine backed by `miniaudio`
/// (WASAPI on Windows, PulseAudio/PipeWire/ALSA on Linux, CoreAudio on macOS).
class AudioEngine {
public:
    explicit AudioEngine(AudioEngineCallbacks callbacks = {});
    ~AudioEngine();

    AudioEngine(const AudioEngine&) = delete;
    AudioEngine& operator=(const AudioEngine&) = delete;

    bool start_capture(const std::string& wav_output_path, std::string& out_error);
    WavFinalizedInfo stop_capture(int64_t min_duration_ms = 500);
    bool is_capturing() const noexcept { return capturing_.load(); }
    int64_t current_capture_duration_ms() const;

    /// Flushes WAV header immediately (called on OS shutdown/suspend events).
    void checkpoint_active_capture();

    bool play_file(const std::string& wav_path, int64_t& out_duration_ms, std::string& out_error);
    void pause_playback();
    void stop_playback();
    void seek_playback(int64_t position_ms);
    PlaybackState playback_state() const;

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
    AudioEngineCallbacks callbacks_;
    std::atomic<bool> capturing_{false};
};

}  // namespace sada_core
