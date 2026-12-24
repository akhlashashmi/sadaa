#include "sada_core/worker_pool.h"

#include <filesystem>

#include "sada_core/sherpa_engine.h"
#include "sada_core/tag_engine.h"
#include "sada_core/whisper_engine.h"

namespace fs = std::filesystem;

namespace sada_core {

WorkerPool::WorkerPool(QueueSpool& spool, ConfigStore& config, WorkerCallbacks callbacks)
    : spool_(spool), config_(config), callbacks_(std::move(callbacks)) {}

WorkerPool::~WorkerPool() {
    stop();
}

void WorkerPool::start() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (worker_thread_.joinable()) return;
    stop_requested_ = false;
    wakeup_pending_ = true;
    worker_thread_ = std::thread([this] { run_loop(); });
}

void WorkerPool::stop() {
    {
        std::lock_guard<std::mutex> lock(mutex_);
        stop_requested_ = true;
    }
    cv_.notify_all();
    if (worker_thread_.joinable()) {
        worker_thread_.join();
    }
}

void WorkerPool::wake() {
    {
        std::lock_guard<std::mutex> lock(mutex_);
        wakeup_pending_ = true;
    }
    cv_.notify_all();
}

void WorkerPool::run_loop() {
    while (true) {
        {
            std::unique_lock<std::mutex> lock(mutex_);
            cv_.wait(lock, [this] { return stop_requested_ || wakeup_pending_; });
            if (stop_requested_) break;
            wakeup_pending_ = false;
        }

        const SadaConfig cfg = config_.snapshot();
        if (cfg.model_path.empty()) {
            continue;
        }

        std::error_code ec;
        if (!fs::exists(fs::u8path(cfg.model_path), ec)) {
            continue;
        }

        const auto pending = spool_.list_pending();
        if (pending.empty()) continue;

        transcribing_.store(true);
        if (callbacks_.on_transcribing_changed) {
            callbacks_.on_transcribing_changed(true);
        }

        for (const auto& item : pending) {
            {
                std::lock_guard<std::mutex> lock(mutex_);
                if (stop_requested_) break;
            }
            if (item.state == "failed" && item.retry_count >= kMaxRetries) {
                continue;
            }
            process_item(item, config_.snapshot());
        }

        transcribing_.store(false);
        if (callbacks_.on_transcribing_changed) {
            callbacks_.on_transcribing_changed(false);
        }
    }
}

void WorkerPool::process_item(const SpoolRecord& item, const SadaConfig& cfg) {
    spool_.mark_pending_state(item.id, "transcribing", item.retry_count);
    if (callbacks_.on_queue_updated) {
        callbacks_.on_queue_updated(item.id);
    }

    std::string transcript;
    std::string error;
    const bool use_sherpa = SherpaEngine::is_sherpa_engine(cfg.engine_type) ||
                            fs::is_directory(fs::u8path(cfg.model_path));

    const bool ok = use_sherpa
        ? SherpaEngine::transcribe(
              cfg.model_path,
              item.audio_path,
              cfg.threads,
              cfg.language,
              cfg.engine_type,
              transcript,
              error)
        : WhisperEngine::transcribe(
              cfg.model_path,
              item.audio_path,
              cfg.threads,
              cfg.language,
              cfg.high_accuracy,
              transcript,
              error);

    if (ok) {
        const TagResult tags = TagEngine::classify(transcript);
        SpoolRecord done = item;
        done.state = "completed";
        done.transcript_text = transcript;
        done.has_transcript = true;
        done.model_id = fs::u8path(cfg.model_path).filename().u8string();
        done.has_model_id = true;
        done.primary_tag = tags.primary_tag;
        done.has_primary_tag = !tags.primary_tag.empty();
        done.tags = tags.tags;
        done.last_error.clear();
        done.has_error = false;
        spool_.mark_completed(done);

        if (cfg.delete_audio_after_transcribe && !item.audio_path.empty()) {
            std::error_code ec;
            fs::remove(fs::u8path(item.audio_path), ec);
        }

        if (callbacks_.on_record_completed) {
            callbacks_.on_record_completed(done);
        }
        if (callbacks_.on_queue_updated) {
            callbacks_.on_queue_updated(done.id);
        }
    } else {
        const int next_retry = item.retry_count + 1;
        SpoolRecord failed = item;
        failed.state = "failed";
        failed.retry_count = next_retry;
        failed.last_error = error.empty() ? "Transcription failed" : error;
        failed.has_error = true;
        spool_.mark_pending_state(item.id, "failed", next_retry, failed.last_error);

        if (callbacks_.on_record_failed) {
            callbacks_.on_record_failed(failed);
        }
        if (callbacks_.on_queue_updated) {
            callbacks_.on_queue_updated(failed.id);
        }
    }
}

}  // namespace sada_core
