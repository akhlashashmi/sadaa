#pragma once

#include <string>

namespace sada_core {

/// Cross-platform C++17 wrapper over `sherpa-onnx` v2.0.4 C API.
/// Supports Moonshine v1 & v2, NVIDIA Parakeet TDT, Zipformer, SenseVoice, and Omnilingual CTC.
class SherpaEngine {
public:
    static bool is_sherpa_engine(const std::string& engine_type);

    static bool transcribe(
        const std::string& model_dir_path,
        const std::string& wav_path,
        int threads,
        const std::string& language,
        const std::string& engine_hint,
        std::string& out_transcript,
        std::string& out_error);
};

}  // namespace sada_core
