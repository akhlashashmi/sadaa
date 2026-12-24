#include "sada_core/whisper_engine.h"

#include <algorithm>
#include <cctype>
#include <cstring>
#include <memory>
#include <string>
#include <vector>

#include "sada_core/wav_writer.h"
#include "whisper.h"

namespace sada_core {

namespace {

struct WhisperDeleter {
    void operator()(whisper_context* ctx) const noexcept {
        if (ctx != nullptr) whisper_free(ctx);
    }
};

using WhisperPtr = std::unique_ptr<whisper_context, WhisperDeleter>;

std::string trim_utf8(const std::string& input) {
    size_t start = 0;
    while (start < input.size() && std::isspace(static_cast<unsigned char>(input[start]))) ++start;
    size_t end = input.size();
    while (end > start && std::isspace(static_cast<unsigned char>(input[end - 1]))) --end;
    return input.substr(start, end - start);
}

bool contains_name(const std::string& path, const char* needle) {
    return path.find(needle) != std::string::npos;
}

/// Constrained EN/UR detector matching Android's `whisper_jni_bridge.cpp`:
/// prevents spoken Urdu from drifting into Hindi (Devanagari), Arabic, or Persian.
std::string detect_english_or_urdu(
    whisper_context* ctx,
    const std::vector<float>& pcm,
    int threads) {
    if (whisper_pcm_to_mel(ctx, pcm.data(), static_cast<int>(pcm.size()), threads) != 0) {
        return "ur";
    }
    const int n_langs = whisper_lang_max_id() + 1;
    std::vector<float> probs(n_langs, 0.0f);
    if (whisper_lang_auto_detect(ctx, 0, threads, probs.data()) < 0) {
        return "ur";
    }

    auto p = [&](const char* code) -> float {
        const int id = whisper_lang_id(code);
        return (id >= 0 && id < n_langs) ? probs[id] : 0.0f;
    };

    const float p_en = p("en");
    const float ur_group =
        p("ur") + 0.55f * p("hi") + 0.45f * p("pa") + 0.35f * p("fa") + 0.25f * p("ar");
    return (ur_group >= p_en) ? "ur" : "en";
}

}  // namespace

bool WhisperEngine::transcribe(
    const std::string& model_path,
    const std::string& wav_path,
    int threads,
    const std::string& language,
    bool high_accuracy,
    std::string& out_transcript,
    std::string& out_error) {
    out_transcript.clear();
    if (model_path.empty() || wav_path.empty()) {
        out_error = "Model path or WAV path is empty";
        return false;
    }

    std::vector<float> pcm;
    if (!WavWriter::read_wav_pcm16_as_float_16k(wav_path, pcm, out_error)) {
        return false;
    }
    if (pcm.empty()) {
        return true;
    }

    const int safe_threads = std::clamp(threads, 1, 16);
    whisper_context_params cparams = whisper_context_default_params();
    cparams.use_gpu = false;
    cparams.flash_attn = false;

    WhisperPtr ctx(whisper_init_from_file_with_params(model_path.c_str(), cparams));
    if (!ctx) {
        out_error = "Failed to initialize whisper.cpp model context";
        return false;
    }

    const bool is_multilingual = whisper_is_multilingual(ctx.get()) != 0;
    std::string resolved_lang = "en";
    if (!is_multilingual) {
        resolved_lang = "en";
    } else if (language == "ur") {
        resolved_lang = "ur";
    } else if (language == "en") {
        resolved_lang = "en";
    } else if (language == "auto") {
        resolved_lang = "auto";
    } else {
        resolved_lang = detect_english_or_urdu(ctx.get(), pcm, safe_threads);
    }

    const bool is_larger =
        contains_name(model_path, "small") ||
        contains_name(model_path, "medium") ||
        contains_name(model_path, "large");
    const bool use_beam = high_accuracy && is_larger && is_multilingual;

    whisper_full_params wparams = whisper_full_default_params(
        use_beam ? WHISPER_SAMPLING_BEAM_SEARCH : WHISPER_SAMPLING_GREEDY);
    wparams.n_threads = safe_threads;
    wparams.language = resolved_lang.c_str();
    wparams.translate = false;  // Keep Urdu strictly in Urdu script.
    wparams.detect_language = false;
    wparams.no_context = true;
    wparams.single_segment = false;
    wparams.suppress_blank = true;
    wparams.suppress_nst = true;
    wparams.temperature = 0.0f;
    wparams.temperature_inc = 0.2f;
    wparams.entropy_thold = 2.4f;
    wparams.no_speech_thold = 0.6f;
    wparams.print_progress = false;
    wparams.print_realtime = false;
    wparams.print_special = false;
    wparams.print_timestamps = false;

    if (use_beam) {
        wparams.beam_search.beam_size = 3;
    } else {
        wparams.greedy.best_of = (high_accuracy && resolved_lang == "ur") ? 2 : 1;
    }

    if (whisper_full(ctx.get(), wparams, pcm.data(), static_cast<int>(pcm.size())) != 0) {
        out_error = "whisper_full inference failed";
        return false;
    }

    std::string transcript;
    const int n_segments = whisper_full_n_segments(ctx.get());
    for (int i = 0; i < n_segments; ++i) {
        const char* seg = whisper_full_get_segment_text(ctx.get(), i);
        if (seg != nullptr) transcript += seg;
    }

    out_transcript = trim_utf8(transcript);
    return true;
}

}  // namespace sada_core
