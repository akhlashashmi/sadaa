#include "sada_core/sada_config.h"

#include <algorithm>
#include <filesystem>

#include "sada_core/json_value.h"

namespace fs = std::filesystem;

namespace sada_core {

ConfigStore::ConfigStore(const std::string& data_root_dir) {
    fs::path root = fs::u8path(data_root_dir);
    std::error_code ec;
    fs::create_directories(root, ec);
    config_path_ = (root / "sada_config.json").u8string();
    std::lock_guard<std::mutex> lock(mutex_);
    load_locked();
}

SadaConfig ConfigStore::snapshot() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return config_;
}

void ConfigStore::update(const SadaConfig& cfg) {
    std::lock_guard<std::mutex> lock(mutex_);
    config_ = cfg;
    config_.threads = std::clamp(config_.threads, 1, 16);
    save_locked();
}

void ConfigStore::load_locked() {
    std::string raw;
    if (!read_text_file(config_path_, raw)) return;
    JsonValue root;
    std::string err;
    if (!JsonValue::parse(raw, root, err) || !root.is_object()) return;

    if (const auto* v = root.find("modelPath")) config_.model_path = v->as_string_or(config_.model_path);
    if (const auto* v = root.find("engineType")) config_.engine_type = v->as_string_or(config_.engine_type);
    if (const auto* v = root.find("threads")) config_.threads = std::clamp(static_cast<int>(v->as_int(4)), 1, 16);
    if (const auto* v = root.find("deleteAudioAfterTranscribe")) {
        config_.delete_audio_after_transcribe = v->as_bool(config_.delete_audio_after_transcribe);
    }
    if (const auto* v = root.find("language")) config_.language = v->as_string_or(config_.language);
    if (const auto* v = root.find("highAccuracy")) config_.high_accuracy = v->as_bool(config_.high_accuracy);
    if (const auto* v = root.find("dbPath")) config_.db_path = v->as_string_or(config_.db_path);
    if (const auto* v = root.find("hotkey")) config_.hotkey = v->as_string_or(config_.hotkey);
    if (const auto* v = root.find("hotkeyMode")) config_.hotkey_mode = v->as_string_or(config_.hotkey_mode);
    if (const auto* v = root.find("launchAtLogin")) config_.launch_at_login = v->as_bool(config_.launch_at_login);
    if (const auto* v = root.find("minimizeToTray")) config_.minimize_to_tray = v->as_bool(config_.minimize_to_tray);
    if (const auto* v = root.find("autoCopy")) config_.auto_copy_on_complete = v->as_bool(config_.auto_copy_on_complete);
    if (const auto* v = root.find("autoPaste")) config_.auto_paste_on_complete = v->as_bool(config_.auto_paste_on_complete);
    if (const auto* v = root.find("showOverlayPill")) config_.show_overlay_pill = v->as_bool(config_.show_overlay_pill);
}

void ConfigStore::save_locked() const {
    JsonValue obj = JsonValue::Object{};
    obj.set("modelPath", config_.model_path);
    obj.set("engineType", config_.engine_type);
    obj.set("threads", static_cast<int64_t>(config_.threads));
    obj.set("deleteAudioAfterTranscribe", config_.delete_audio_after_transcribe);
    obj.set("language", config_.language);
    obj.set("highAccuracy", config_.high_accuracy);
    obj.set("dbPath", config_.db_path);
    obj.set("hotkey", config_.hotkey);
    obj.set("hotkeyMode", config_.hotkey_mode);
    obj.set("launchAtLogin", config_.launch_at_login);
    obj.set("minimizeToTray", config_.minimize_to_tray);
    obj.set("autoCopy", config_.auto_copy_on_complete);
    obj.set("autoPaste", config_.auto_paste_on_complete);
    obj.set("showOverlayPill", config_.show_overlay_pill);
    write_text_file_atomic(config_path_, obj.dump());
}

}  // namespace sada_core
