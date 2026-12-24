#pragma once

#include <string>

namespace sada_core {

/// Pure C++17 whisper.cpp inference engine shared across Windows, Linux, and future Apple targets.
/// Mirrors Android's constrained EN/UR detector and Beam Search rules with zero JNI dependencies.
class WhisperEngine {
public:
    static bool transcribe(
        const std::string& model_path,
        const std::string& wav_path,
        int threads,
        const std::string& language,
        bool high_accuracy,
        std::string& out_transcript,
        std::string& out_error);
};

}  // namespace sada_core
