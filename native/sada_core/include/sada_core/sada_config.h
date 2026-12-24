#pragma once

#include <mutex>
#include <string>

namespace sada_core {

struct SadaConfig {
    // Inference & storage settings synced from Flutter
    std::string model_path;
    std::string engine_type = "whisper_cpp";
    int threads = 4;
    bool delete_audio_after_transcribe = false;
    std::string language = "en_ur";
    bool high_accuracy = true;
    std::string db_path;

    // Desktop quick-capture preferences
    std::string hotkey = "Ctrl+Shift+Space";
    std::string hotkey_mode = "toggle";  // "toggle" | "push_to_talk"
    bool launch_at_login = false;
    bool minimize_to_tray = true;
    bool auto_copy_on_complete = true;
    bool auto_paste_on_complete = false;
    bool show_overlay_pill = true;
};

/// Thread-safe, atomic JSON config store (mirrors Android SharedPreferences).
class ConfigStore {
public:
    explicit ConfigStore(const std::string& data_root_dir);

    SadaConfig snapshot() const;
    void update(const SadaConfig& cfg);

    template <typename Fn>
    SadaConfig mutate(Fn&& fn) {
        std::lock_guard<std::mutex> lock(mutex_);
        fn(config_);
        save_locked();
        return config_;
    }

private:
    void load_locked();
    void save_locked() const;

    std::string config_path_;
    mutable std::mutex mutex_;
    SadaConfig config_;
};

}  // namespace sada_core
