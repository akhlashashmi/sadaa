#include "sada_core/audio_engine.h"

#include <atomic>
#include <chrono>
#include <thread>

#define MINIAUDIO_IMPLEMENTATION
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#define MA_NO_NODE_GRAPH
#define MA_NO_RESOURCE_MANAGER
#include "miniaudio.h"

#include "sada_core/json_value.h"

namespace sada_core {

struct AudioEngine::Impl {
    AudioEngine* owner = nullptr;
    AudioEngineCallbacks callbacks;

    // Capture state
    WavWriter wav_writer;
    AudioResampler resampler;
    ma_device capture_device{};
    bool capture_device_init = false;
    std::mutex capture_mutex;
    std::vector<int16_t> pcm_scratch;
    int64_t capture_start_ms = 0;
    int64_t last_tick_ms = 0;
    int64_t last_checkpoint_ms = 0;

    // Playback state
    ma_decoder decoder{};
    bool decoder_init = false;
    ma_device playback_device{};
    bool playback_device_init = false;
    std::mutex playback_mutex;
    std::atomic<bool> playing{false};
    std::atomic<bool> playback_stop_flag{false};
    std::atomic<bool> playback_finished{false};
    int64_t playback_duration_ms = 0;
    std::thread playback_ticker;

    static void capture_data_cb(ma_device* device, void*, const void* input, ma_uint32 frame_count) {
        auto* self = static_cast<Impl*>(device->pUserData);
        if (!self || !input || frame_count == 0) return;

        self->resampler.process_float(static_cast<const float*>(input), frame_count, self->pcm_scratch);
        if (self->pcm_scratch.empty()) return;

        self->wav_writer.write_pcm(self->pcm_scratch.data(), self->pcm_scratch.size());

        const int64_t now = now_epoch_ms();
        if (now - self->last_tick_ms >= 90) {
            self->last_tick_ms = now;
            const double amp = AudioResampler::compute_rms_amplitude(
                self->pcm_scratch.data(), self->pcm_scratch.size());
            if (self->callbacks.on_capture_tick) {
                self->callbacks.on_capture_tick(self->wav_writer.estimated_duration_ms(), amp);
            }
        }
        if (now - self->last_checkpoint_ms >= 2000) {
            self->last_checkpoint_ms = now;
            self->wav_writer.checkpoint_header();
        }
    }

    static void playback_data_cb(ma_device* device, void* output, const void*, ma_uint32 frame_count) {
        auto* self = static_cast<Impl*>(device->pUserData);
        if (!self || !output || !self->decoder_init) return;

        ma_uint64 frames_read = 0;
        const ma_result r = ma_decoder_read_pcm_frames(&self->decoder, output, frame_count, &frames_read);
        if (frames_read < frame_count) {
            const size_t bytes_per_frame = ma_get_bytes_per_frame(device->playback.format, device->playback.channels);
            auto* out_bytes = static_cast<uint8_t*>(output);
            std::fill(
                out_bytes + frames_read * bytes_per_frame,
                out_bytes + frame_count * bytes_per_frame,
                0);
        }
        if (r == MA_AT_END || frames_read == 0) {
            self->playback_finished.store(true);
            self->playing.store(false);
        }
    }

    void stop_playback_locked() {
        playback_stop_flag.store(true);
        playing.store(false);
        if (playback_device_init) {
            ma_device_uninit(&playback_device);
            playback_device_init = false;
        }
        if (decoder_init) {
            ma_decoder_uninit(&decoder);
            decoder_init = false;
        }
        playback_duration_ms = 0;
        playback_finished.store(false);
    }

    void join_ticker() {
        playback_stop_flag.store(true);
        if (playback_ticker.joinable()) {
            playback_ticker.join();
        }
    }
};

AudioEngine::AudioEngine(AudioEngineCallbacks callbacks)
    : impl_(std::make_unique<Impl>()), callbacks_(std::move(callbacks)) {
    impl_->owner = this;
    impl_->callbacks = callbacks_;
}

AudioEngine::~AudioEngine() {
    stop_capture(0);
    stop_playback();
}

bool AudioEngine::start_capture(const std::string& wav_output_path, std::string& out_error) {
    std::lock_guard<std::mutex> lock(impl_->capture_mutex);
    if (capturing_.load()) {
        out_error = "Capture already active";
        return false;
    }

    if (!impl_->wav_writer.open(wav_output_path, out_error)) {
        return false;
    }

    ma_device_config cfg = ma_device_config_init(ma_device_type_capture);
    cfg.capture.format = ma_format_f32;
    cfg.capture.channels = 1;
    cfg.sampleRate = 16000;
    cfg.dataCallback = &Impl::capture_data_cb;
    cfg.pUserData = impl_.get();

    if (ma_device_init(nullptr, &cfg, &impl_->capture_device) != MA_SUCCESS) {
        impl_->wav_writer.abort_and_delete();
        out_error = "Failed to initialize microphone capture device. Check OS microphone permissions.";
        return false;
    }

    impl_->capture_device_init = true;
    impl_->resampler.reset(
        impl_->capture_device.capture.internalSampleRate > 0
            ? impl_->capture_device.sampleRate
            : 16000,
        impl_->capture_device.capture.channels > 0
            ? impl_->capture_device.capture.channels
            : 1);
    impl_->capture_start_ms = now_epoch_ms();
    impl_->last_tick_ms = impl_->capture_start_ms;
    impl_->last_checkpoint_ms = impl_->capture_start_ms;

    if (ma_device_start(&impl_->capture_device) != MA_SUCCESS) {
        ma_device_uninit(&impl_->capture_device);
        impl_->capture_device_init = false;
        impl_->wav_writer.abort_and_delete();
        out_error = "Failed to start microphone stream.";
        return false;
    }

    capturing_.store(true);
    return true;
}

WavFinalizedInfo AudioEngine::stop_capture(int64_t min_duration_ms) {
    std::lock_guard<std::mutex> lock(impl_->capture_mutex);
    if (!capturing_.load() && !impl_->capture_device_init) {
        return WavFinalizedInfo{};
    }
    capturing_.store(false);
    if (impl_->capture_device_init) {
        ma_device_uninit(&impl_->capture_device);
        impl_->capture_device_init = false;
    }
    return impl_->wav_writer.finalize(min_duration_ms);
}

int64_t AudioEngine::current_capture_duration_ms() const {
    return impl_->wav_writer.estimated_duration_ms();
}

void AudioEngine::checkpoint_active_capture() {
    if (capturing_.load()) {
        impl_->wav_writer.checkpoint_header();
    }
}

bool AudioEngine::play_file(const std::string& wav_path, int64_t& out_duration_ms, std::string& out_error) {
    impl_->join_ticker();
    std::lock_guard<std::mutex> lock(impl_->playback_mutex);
    impl_->stop_playback_locked();

    ma_decoder_config dcfg = ma_decoder_config_init(ma_format_f32, 0, 0);
    if (ma_decoder_init_file(wav_path.c_str(), &dcfg, &impl_->decoder) != MA_SUCCESS) {
        out_error = "Unable to decode audio file for playback.";
        return false;
    }
    impl_->decoder_init = true;

    ma_uint64 total_frames = 0;
    ma_decoder_get_length_in_pcm_frames(&impl_->decoder, &total_frames);
    impl_->playback_duration_ms = impl_->decoder.outputSampleRate > 0
        ? static_cast<int64_t>((total_frames * 1000ull) / impl_->decoder.outputSampleRate)
        : 0;
    out_duration_ms = impl_->playback_duration_ms;

    ma_device_config cfg = ma_device_config_init(ma_device_type_playback);
    cfg.playback.format = impl_->decoder.outputFormat;
    cfg.playback.channels = impl_->decoder.outputChannels;
    cfg.sampleRate = impl_->decoder.outputSampleRate;
    cfg.dataCallback = &Impl::playback_data_cb;
    cfg.pUserData = impl_.get();

    if (ma_device_init(nullptr, &cfg, &impl_->playback_device) != MA_SUCCESS) {
        ma_decoder_uninit(&impl_->decoder);
        impl_->decoder_init = false;
        out_error = "Failed to open audio playback device.";
        return false;
    }
    impl_->playback_device_init = true;

    if (ma_device_start(&impl_->playback_device) != MA_SUCCESS) {
        impl_->stop_playback_locked();
        out_error = "Failed to start audio playback.";
        return false;
    }

    impl_->playing.store(true);
    impl_->playback_finished.store(false);
    impl_->playback_stop_flag.store(false);

    impl_->playback_ticker = std::thread([this] {
        while (!impl_->playback_stop_flag.load()) {
            std::this_thread::sleep_for(std::chrono::milliseconds(100));
            if (impl_->playback_stop_flag.load()) break;

            if (impl_->playback_finished.load()) {
                const int64_t dur = impl_->playback_duration_ms;
                if (impl_->callbacks.on_playback_completed) {
                    impl_->callbacks.on_playback_completed(dur);
                }
                break;
            }

            if (impl_->playing.load() && impl_->decoder_init) {
                ma_uint64 cursor = 0;
                int64_t pos_ms = 0;
                int64_t dur_ms = 0;
                {
                    std::lock_guard<std::mutex> lk(impl_->playback_mutex);
                    if (impl_->decoder_init && impl_->decoder.outputSampleRate > 0) {
                        ma_decoder_get_cursor_in_pcm_frames(&impl_->decoder, &cursor);
                        pos_ms = static_cast<int64_t>((cursor * 1000ull) / impl_->decoder.outputSampleRate);
                        dur_ms = impl_->playback_duration_ms;
                    }
                }
                if (impl_->callbacks.on_playback_tick) {
                    impl_->callbacks.on_playback_tick(pos_ms, dur_ms);
                }
            }
        }
    });

    return true;
}

void AudioEngine::pause_playback() {
    std::lock_guard<std::mutex> lock(impl_->playback_mutex);
    if (impl_->playback_device_init) {
        ma_device_stop(&impl_->playback_device);
    }
    impl_->playing.store(false);
}

void AudioEngine::stop_playback() {
    impl_->join_ticker();
    std::lock_guard<std::mutex> lock(impl_->playback_mutex);
    impl_->stop_playback_locked();
}

void AudioEngine::seek_playback(int64_t position_ms) {
    std::lock_guard<std::mutex> lock(impl_->playback_mutex);
    if (!impl_->decoder_init || impl_->decoder.outputSampleRate == 0) return;
    const int64_t clamped = position_ms < 0 ? 0 : position_ms;
    const ma_uint64 frame = static_cast<ma_uint64>(
        (static_cast<uint64_t>(clamped) * impl_->decoder.outputSampleRate) / 1000ull);
    ma_decoder_seek_to_pcm_frame(&impl_->decoder, frame);
}

PlaybackState AudioEngine::playback_state() const {
    PlaybackState st;
    std::lock_guard<std::mutex> lock(impl_->playback_mutex);
    st.duration_ms = impl_->playback_duration_ms;
    st.is_playing = impl_->playing.load();
    if (impl_->decoder_init && impl_->decoder.outputSampleRate > 0) {
        ma_uint64 cursor = 0;
        ma_decoder_get_cursor_in_pcm_frames(&impl_->decoder, &cursor);
        st.position_ms = static_cast<int64_t>((cursor * 1000ull) / impl_->decoder.outputSampleRate);
    }
    return st;
}

}  // namespace sada_core
