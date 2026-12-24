#include "sada_core/queue_spool.h"

#include <algorithm>
#include <filesystem>

#include "sada_core/json_value.h"

namespace fs = std::filesystem;

namespace sada_core {

QueueSpool::QueueSpool(const std::string& data_root_dir) {
    fs::path root = fs::u8path(data_root_dir);
    pending_dir_ = (root / "pending_queue").u8string();
    completed_dir_ = (root / "completed_queue").u8string();
    std::error_code ec;
    fs::create_directories(fs::u8path(pending_dir_), ec);
    fs::create_directories(fs::u8path(completed_dir_), ec);
}

std::string QueueSpool::pending_path(const std::string& id) const {
    return (fs::u8path(pending_dir_) / (sanitize_id(id) + ".json")).u8string();
}

std::string QueueSpool::completed_path(const std::string& id) const {
    return (fs::u8path(completed_dir_) / (sanitize_id(id) + ".json")).u8string();
}

void QueueSpool::save_file(const std::string& path, const SpoolRecord& r) {
    JsonValue obj = JsonValue::Object{};
    obj.set("id", r.id);
    obj.set("audioPath", r.audio_path);
    obj.set("durationMs", r.duration_ms);
    obj.set("fileSizeBytes", r.file_size_bytes);
    obj.set("createdAt", r.created_at_ms);
    obj.set("updatedAt", r.updated_at_ms);
    obj.set("state", r.state);
    obj.set("retryCount", static_cast<int64_t>(r.retry_count));
    obj.set("lastError", r.has_error ? JsonValue(r.last_error) : JsonValue(nullptr));
    obj.set("modelId", r.has_model_id ? JsonValue(r.model_id) : JsonValue(nullptr));
    obj.set("transcriptText", r.has_transcript ? JsonValue(r.transcript_text) : JsonValue(nullptr));
    obj.set("primaryTag", r.has_primary_tag ? JsonValue(r.primary_tag) : JsonValue(nullptr));

    JsonValue::Array arr;
    arr.reserve(r.tags.size());
    for (const auto& t : r.tags) arr.emplace_back(t);
    obj.set("tags", std::move(arr));

    write_text_file_atomic(path, obj.dump());
}

bool QueueSpool::load_file(const std::string& path, SpoolRecord& out) {
    std::string raw;
    if (!read_text_file(path, raw)) return false;
    JsonValue root;
    std::string err;
    if (!JsonValue::parse(raw, root, err) || !root.is_object()) return false;

    const auto* id_v = root.find("id");
    if (!id_v || !id_v->is_string() || id_v->as_string().empty()) return false;

    out = SpoolRecord{};
    out.id = id_v->as_string();
    if (const auto* v = root.find("audioPath")) out.audio_path = v->as_string_or("");
    if (const auto* v = root.find("durationMs")) out.duration_ms = v->as_int();
    if (const auto* v = root.find("fileSizeBytes")) out.file_size_bytes = v->as_int();
    if (const auto* v = root.find("createdAt")) out.created_at_ms = v->as_int();
    if (const auto* v = root.find("updatedAt")) out.updated_at_ms = v->as_int();
    if (const auto* v = root.find("state")) out.state = v->as_string_or("queued");
    if (const auto* v = root.find("retryCount")) out.retry_count = static_cast<int>(v->as_int());

    if (const auto* v = root.find("lastError"); v && v->is_string()) {
        out.last_error = v->as_string();
        out.has_error = true;
    }
    if (const auto* v = root.find("modelId"); v && v->is_string()) {
        out.model_id = v->as_string();
        out.has_model_id = true;
    }
    if (const auto* v = root.find("transcriptText"); v && v->is_string()) {
        out.transcript_text = v->as_string();
        out.has_transcript = true;
    }
    if (const auto* v = root.find("primaryTag"); v && v->is_string()) {
        out.primary_tag = v->as_string();
        out.has_primary_tag = true;
    }
    if (const auto* v = root.find("tags"); v && v->is_array()) {
        for (const auto& elem : v->as_array()) {
            if (elem.is_string()) out.tags.push_back(elem.as_string());
        }
    }
    return true;
}

void QueueSpool::enqueue_pending(const SpoolRecord& record) {
    std::lock_guard<std::mutex> lock(mutex_);
    SpoolRecord copy = record;
    if (copy.created_at_ms <= 0) copy.created_at_ms = now_epoch_ms();
    copy.updated_at_ms = now_epoch_ms();
    save_file(pending_path(copy.id), copy);
}

void QueueSpool::mark_pending_state(
    const std::string& id,
    const std::string& state,
    int retry_count,
    const std::string& last_error) {
    std::lock_guard<std::mutex> lock(mutex_);
    const std::string p = pending_path(id);
    SpoolRecord rec;
    if (!load_file(p, rec)) return;
    rec.state = state;
    rec.updated_at_ms = now_epoch_ms();
    if (retry_count >= 0) rec.retry_count = retry_count;
    if (!last_error.empty()) {
        rec.last_error = last_error;
        rec.has_error = true;
    } else if (state == "transcribing" || state == "queued") {
        rec.last_error.clear();
        rec.has_error = false;
    }
    save_file(p, rec);
}

void QueueSpool::mark_completed(const SpoolRecord& record) {
    std::lock_guard<std::mutex> lock(mutex_);
    SpoolRecord copy = record;
    copy.updated_at_ms = now_epoch_ms();
    save_file(completed_path(copy.id), copy);
    std::error_code ec;
    fs::remove(fs::u8path(pending_path(copy.id)), ec);
}

void QueueSpool::remove_everywhere(const std::string& id) {
    std::lock_guard<std::mutex> lock(mutex_);
    std::error_code ec;
    fs::remove(fs::u8path(pending_path(id)), ec);
    fs::remove(fs::u8path(completed_path(id)), ec);
}

void QueueSpool::acknowledge_completed(const std::vector<std::string>& ids) {
    std::lock_guard<std::mutex> lock(mutex_);
    for (const auto& id : ids) {
        std::error_code ec;
        fs::remove(fs::u8path(completed_path(id)), ec);
    }
}

std::vector<SpoolRecord> QueueSpool::list_pending() const {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<SpoolRecord> items;
    std::error_code ec;
    fs::path dir = fs::u8path(pending_dir_);
    if (!fs::exists(dir, ec)) return items;

    for (const auto& entry : fs::directory_iterator(dir, ec)) {
        if (!entry.is_regular_file(ec) || entry.path().extension() != ".json") continue;
        SpoolRecord rec;
        if (load_file(entry.path().u8string(), rec)) {
            items.push_back(std::move(rec));
        }
    }
    std::sort(items.begin(), items.end(), [](const SpoolRecord& a, const SpoolRecord& b) {
        return a.created_at_ms < b.created_at_ms;
    });
    return items;
}

SpoolSnapshot QueueSpool::drain_snapshot() const {
    std::lock_guard<std::mutex> lock(mutex_);
    SpoolSnapshot snap;
    auto scan = [](const std::string& dir_path, std::vector<SpoolRecord>& out) {
        std::error_code ec;
        fs::path dir = fs::u8path(dir_path);
        if (!fs::exists(dir, ec)) return;
        for (const auto& entry : fs::directory_iterator(dir, ec)) {
            if (!entry.is_regular_file(ec) || entry.path().extension() != ".json") continue;
            SpoolRecord rec;
            if (load_file(entry.path().u8string(), rec)) {
                out.push_back(std::move(rec));
            }
        }
    };
    scan(pending_dir_, snap.pending);
    scan(completed_dir_, snap.completed);
    return snap;
}

}  // namespace sada_core
