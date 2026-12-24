#include "sada_core/whisper_engine.h"

namespace sada_core {

bool WhisperEngine::transcribe(
    const std::string&,
    const std::string&,
    int,
    const std::string&,
    bool,
    std::string&,
    std::string& out_error) {
    out_error = "whisper.cpp engine disabled in this test build.";
    return false;
}

}  // namespace sada_core
