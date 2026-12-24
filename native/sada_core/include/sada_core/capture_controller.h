#pragma once

#include <atomic>
#include <cstdint>
#include <functional>
#include <mutex>
#include <string>

#include "sada_core/audio_engine.h"
#include "sada_core/queue_spool.h"
#include "sada_core/sada_config.h"
#include "sada_core/worker_pool.h"

namespace sada_core {

struct CaptureStopResult {
    std::string id;
    std::string audio_path;
    int64_t duration_ms = 0;
    int64_t file_size_bytes = 0;
    int64_t created_at_ms = 0;
    bool discarded = false;
};

struct ControllerCallbacks {
    std::function<void(const std::string& id, const std::string& audio_path, int64_t created_at_ms)> on_capture_started;
    std::function<void(const std::string& id, int64_t duration_ms, double amplitude)> on_capture_tick;
    std::function<void(const CaptureStopResult& result)> on_capture_stopped;
    std::function<void(const std::string& reason)> on_capture_aborted;
    std::function<void(const std::string& error)> on_error;
    std::function<void(bool transcribing)> on_transcribing_changed;
    std::function<void(const SpoolRecord& record)> on_transcription_completed;
    std::function<void(const SpoolRecord& record)> on_transcription_failed;
    std::function<void(const std::string& id)> on_queue_updated;
    std::function<void(int64_t position_ms, int64_t duration_ms)> on_playback_tick;
    std::function<void(int64_t duration_ms)> on_playback_completed;
};

/// Unified, debounced, race-free capture + transcription orchestrator shared by
/// both Windows and Linux runners.
class CaptureController {
public:
    static constexpr int64_t kHotkeyDebounceMs = 250;
    static constexpr int64_t kMinDurationMs = 500;

    CaptureController(const std::string& data_root_dir, ControllerCallbacks callbacks = {});
    ~CaptureController();

    CaptureController(const CaptureController&) = delete;
    CaptureController& operator=(const CaptureController&) = delete;

    void start_background();
    void shutdown();

    bool start_capture(std::string& out_recording_id, std::string& out_error);
    CaptureStopResult stop_capture();
    void toggle_capture();

    /// Push-to-Talk vs Toggle dispatcher for OS global hotkey listeners.
    void handle_hotkey_down();
    void handle_hotkey_up();

    bool is_capturing() const noexcept { return audio_.is_capturing(); }
    bool is_transcribing() const noexcept { return worker_.is_transcribing(); }

    void enqueue_recording_job(const SpoolRecord& record);
    void wake_worker();

    QueueSpool& spool() noexcept { return spool_; }
    ConfigStore& config() noexcept { return config_; }
    AudioEngine& audio() noexcept { return audio_; }
    std::string recordings_dir() const noexcept { return recordings_dir_; }

private:
    void recover_orphaned_recordings();

    std::string data_root_dir_;
    std::string recordings_dir_;
    ControllerCallbacks callbacks_;
    ConfigStore config_;
    QueueSpool spool_;
    AudioEngine audio_;
    WorkerPool worker_;

    mutable std::mutex state_mutex_;
    std::string active_id_;
    int64_t active_created_at_ms_ = 0;
    std::atomic<int64_t> last_hotkey_toggle_ms_{0};
    bool ptt_active_ = false;
};

}  // namespace sada_core
