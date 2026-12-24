#include "sada_core/capture_controller.h"

#include <filesystem>

#include "sada_core/json_value.h"

namespace fs = std::filesystem;

namespace sada_core {

CaptureController::CaptureController(const std::string& data_root_dir, ControllerCallbacks callbacks)
    : data_root_dir_(data_root_dir),
      recordings_dir_((fs::u8path(data_root_dir) / "recordings").u8string()),
      callbacks_(std::move(callbacks)),
      config_(data_root_dir),
      spool_(data_root_dir),
      audio_(AudioEngineCallbacks{
          [this](int64_t dur_ms, double amp) {
              std::string id;
              {
                  std::lock_guard<std::mutex> lk(state_mutex_);
                  id = active_id_;
              }
              if (callbacks_.on_capture_tick) {
                  callbacks_.on_capture_tick(id, dur_ms, amp);
              }
          },
          [this](int64_t pos_ms, int64_t dur_ms) {
              if (callbacks_.on_playback_tick) callbacks_.on_playback_tick(pos_ms, dur_ms);
          },
          [this](int64_t dur_ms) {
              if (callbacks_.on_playback_completed) callbacks_.on_playback_completed(dur_ms);
          },
          [this](const std::string& err) {
              if (callbacks_.on_error) callbacks_.on_error(err);
          },
      }),
      worker_(
          spool_,
          config_,
          WorkerCallbacks{
              [this](bool busy) {
                  if (callbacks_.on_transcribing_changed) callbacks_.on_transcribing_changed(busy);
              },
              [this](const SpoolRecord& rec) {
                  if (callbacks_.on_transcription_completed) callbacks_.on_transcription_completed(rec);
              },
              [this](const SpoolRecord& rec) {
                  if (callbacks_.on_transcription_failed) callbacks_.on_transcription_failed(rec);
              },
              [this](const std::string& id) {
                  if (callbacks_.on_queue_updated) callbacks_.on_queue_updated(id);
              },
          }) {
    std::error_code ec;
    fs::create_directories(fs::u8path(recordings_dir_), ec);
}

CaptureController::~CaptureController() {
    shutdown();
}

void CaptureController::start_background() {
    recover_orphaned_recordings();
    worker_.start();
}

void CaptureController::shutdown() {
    if (audio_.is_capturing()) {
        audio_.checkpoint_active_capture();
        stop_capture();
    }
    audio_.stop_playback();
    worker_.stop();
}

void CaptureController::recover_orphaned_recordings() {
    const auto recovered = WavWriter::repair_orphaned_tmps(recordings_dir_);
    for (const auto& info : recovered) {
        if (!info.valid) continue;
        SpoolRecord rec;
        rec.id = fs::u8path(info.final_path).stem().u8string();
        rec.audio_path = info.final_path;
        rec.duration_ms = info.duration_ms;
        rec.file_size_bytes = info.file_size_bytes;
        rec.created_at_ms = now_epoch_ms();
        rec.updated_at_ms = rec.created_at_ms;
        rec.state = "queued";
        spool_.enqueue_pending(rec);
        if (callbacks_.on_queue_updated) callbacks_.on_queue_updated(rec.id);
    }
}

bool CaptureController::start_capture(std::string& out_recording_id, std::string& out_error) {
    if (audio_.is_capturing()) {
        std::lock_guard<std::mutex> lk(state_mutex_);
        out_recording_id = active_id_;
        return true;
    }

    const std::string id = generate_uuid_v4();
    const std::string wav_path = (fs::u8path(recordings_dir_) / (id + ".wav")).u8string();
    if (!audio_.start_capture(wav_path, out_error)) {
        if (callbacks_.on_error) callbacks_.on_error(out_error);
        return false;
    }

    const int64_t created_at = now_epoch_ms();
    {
        std::lock_guard<std::mutex> lk(state_mutex_);
        active_id_ = id;
        active_created_at_ms_ = created_at;
    }
    out_recording_id = id;
    if (callbacks_.on_capture_started) {
        callbacks_.on_capture_started(id, wav_path, created_at);
    }
    return true;
}

CaptureStopResult CaptureController::stop_capture() {
    CaptureStopResult result;
    std::string id;
    int64_t created_at = 0;
    {
        std::lock_guard<std::mutex> lk(state_mutex_);
        id = active_id_;
        created_at = active_created_at_ms_;
        active_id_.clear();
        active_created_at_ms_ = 0;
    }

    const WavFinalizedInfo info = audio_.stop_capture(kMinDurationMs);
    result.id = id;
    result.created_at_ms = created_at > 0 ? created_at : now_epoch_ms();

    if (!info.valid || id.empty()) {
        result.discarded = true;
        if (callbacks_.on_capture_aborted) {
            callbacks_.on_capture_aborted("Recording shorter than 0.5s discarded.");
        }
        return result;
    }

    result.audio_path = info.final_path;
    result.duration_ms = info.duration_ms;
    result.file_size_bytes = info.file_size_bytes;

    SpoolRecord rec;
    rec.id = id;
    rec.audio_path = info.final_path;
    rec.duration_ms = info.duration_ms;
    rec.file_size_bytes = info.file_size_bytes;
    rec.created_at_ms = result.created_at_ms;
    rec.updated_at_ms = now_epoch_ms();
    rec.state = "queued";
    spool_.enqueue_pending(rec);

    if (callbacks_.on_capture_stopped) {
        callbacks_.on_capture_stopped(result);
    }
    worker_.wake();
    return result;
}

void CaptureController::toggle_capture() {
    const int64_t now = now_epoch_ms();
    const int64_t prev = last_hotkey_toggle_ms_.load();
    if (now - prev < kHotkeyDebounceMs) return;
    last_hotkey_toggle_ms_.store(now);

    if (audio_.is_capturing()) {
        stop_capture();
    } else {
        std::string id;
        std::string err;
        start_capture(id, err);
    }
}

void CaptureController::handle_hotkey_down() {
    const SadaConfig cfg = config_.snapshot();
    if (cfg.hotkey_mode == "push_to_talk") {
        if (!ptt_active_ && !audio_.is_capturing()) {
            ptt_active_ = true;
            std::string id, err;
            start_capture(id, err);
        }
        return;
    }
    toggle_capture();
}

void CaptureController::handle_hotkey_up() {
    if (ptt_active_) {
        ptt_active_ = false;
        if (audio_.is_capturing()) {
            stop_capture();
        }
    }
}

void CaptureController::enqueue_recording_job(const SpoolRecord& record) {
    spool_.enqueue_pending(record);
    worker_.wake();
}

void CaptureController::wake_worker() {
    worker_.wake();
}

}  // namespace sada_core
