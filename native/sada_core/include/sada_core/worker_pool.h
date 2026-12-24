#pragma once

#include <atomic>
#include <condition_variable>
#include <functional>
#include <mutex>
#include <string>
#include <thread>

#include "sada_core/queue_spool.h"
#include "sada_core/sada_config.h"

namespace sada_core {

struct WorkerCallbacks {
    std::function<void(bool transcribing)> on_transcribing_changed;
    std::function<void(const SpoolRecord& record)> on_record_completed;
    std::function<void(const SpoolRecord& record)> on_record_failed;
    std::function<void(const std::string& recording_id)> on_queue_updated;
};

/// Single-threaded sequential background transcription worker.
/// Never runs two heavy STT models concurrently; drains `QueueSpool` FIFO with retries.
class WorkerPool {
public:
    static constexpr int kMaxRetries = 3;

    WorkerPool(QueueSpool& spool, ConfigStore& config, WorkerCallbacks callbacks = {});
    ~WorkerPool();

    WorkerPool(const WorkerPool&) = delete;
    WorkerPool& operator=(const WorkerPool&) = delete;

    void start();
    void stop();
    void wake();
    bool is_transcribing() const noexcept { return transcribing_.load(); }

private:
    void run_loop();
    void process_item(const SpoolRecord& item, const SadaConfig& cfg);

    QueueSpool& spool_;
    ConfigStore& config_;
    WorkerCallbacks callbacks_;

    std::mutex mutex_;
    std::condition_variable cv_;
    bool stop_requested_ = false;
    bool wakeup_pending_ = false;
    std::atomic<bool> transcribing_{false};
    std::thread worker_thread_;
};

}  // namespace sada_core
