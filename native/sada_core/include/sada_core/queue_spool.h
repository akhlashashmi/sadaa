#pragma once

#include <cstdint>
#include <mutex>
#include <string>
#include <vector>

namespace sada_core {

struct SpoolRecord {
    std::string id;
    std::string audio_path;
    int64_t duration_ms = 0;
    int64_t file_size_bytes = 0;
    int64_t created_at_ms = 0;
    int64_t updated_at_ms = 0;
    std::string state = "queued";
    int retry_count = 0;
    std::string last_error;
    std::string model_id;
    std::string transcript_text;
    std::string primary_tag;
    std::vector<std::string> tags;
    bool has_transcript = false;
    bool has_error = false;
    bool has_model_id = false;
    bool has_primary_tag = false;
};

struct SpoolSnapshot {
    std::vector<SpoolRecord> pending;
    std::vector<SpoolRecord> completed;
};

/// Lock-free atomic JSON spool mirroring Android's `NativeQueueSpool`.
/// Keeps Flutter's Drift SQLite DB as the sole owner of `local_echo.sqlite`.
class QueueSpool {
public:
    explicit QueueSpool(const std::string& data_root_dir);

    void enqueue_pending(const SpoolRecord& record);
    void mark_pending_state(
        const std::string& id,
        const std::string& state,
        int retry_count = -1,
        const std::string& last_error = "");
    void mark_completed(const SpoolRecord& record);
    void remove_everywhere(const std::string& id);
    void acknowledge_completed(const std::vector<std::string>& ids);

    std::vector<SpoolRecord> list_pending() const;
    SpoolSnapshot drain_snapshot() const;

private:
    std::string pending_dir_;
    std::string completed_dir_;
    mutable std::mutex mutex_;

    std::string pending_path(const std::string& id) const;
    std::string completed_path(const std::string& id) const;
    static bool load_file(const std::string& path, SpoolRecord& out);
    static void save_file(const std::string& path, const SpoolRecord& record);
};

}  // namespace sada_core
