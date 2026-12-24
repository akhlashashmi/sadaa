#include "sada_core/sherpa_engine.h"

#include <algorithm>
#include <cctype>
#include <cstring>
#include <filesystem>
#include <vector>

#include "sada_core/wav_writer.h"

#ifdef SADA_ENABLE_SHERPA_ONNX
#include "sherpa-onnx/c-api/c-api.h"
#endif

namespace fs = std::filesystem;

namespace sada_core {

namespace {

std::string lower_ascii(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

std::string trim_str(const std::string& input) {
    size_t start = 0;
    while (start < input.size() && std::isspace(static_cast<unsigned char>(input[start]))) ++start;
    size_t end = input.size();
    while (end > start && std::isspace(static_cast<unsigned char>(input[end - 1]))) --end;
    return input.substr(start, end - start);
}

std::string find_file_matching(const fs::path& dir, const std::string& needle, const std::string& suffix) {
    std::error_code ec;
    std::string fallback;
    for (const auto& entry : fs::directory_iterator(dir, ec)) {
        if (!entry.is_regular_file(ec)) continue;
        const std::string name = lower_ascii(entry.path().filename().u8string());
        if (name.find(needle) == std::string::npos) continue;
        if (name.size() < suffix.size() || name.compare(name.size() - suffix.size(), suffix.size(), suffix) != 0) {
            continue;
        }
        if (name.find("int8") != std::string::npos) {
            return entry.path().u8string();
        }
        if (fallback.empty()) fallback = entry.path().u8string();
    }
    return fallback;
}

std::string detect_engine(const fs::path& dir, const std::string& hint) {
    if (hint == "moonshine" || hint == "parakeet_tdt" || hint == "zipformer" ||
        hint == "sense_voice" || hint == "omnilingual") {
        return hint;
    }
    std::error_code ec;
    if (fs::is_regular_file(dir / "encoder_model.ort", ec) &&
        fs::is_regular_file(dir / "decoder_model_merged.ort", ec)) {
        return "moonshine";
    }
    if (fs::is_regular_file(dir / "preprocess.onnx", ec) &&
        fs::is_regular_file(dir / "uncached_decode.int8.onnx", ec)) {
        return "moonshine";
    }
    const std::string name = lower_ascii(dir.filename().u8string());
    if (name.find("moonshine") != std::string::npos) return "moonshine";
    if (name.find("parakeet") != std::string::npos) return "parakeet_tdt";
    if (name.find("zipformer") != std::string::npos) return "zipformer";
    if (name.find("sense-voice") != std::string::npos || name.find("sensevoice") != std::string::npos) {
        return "sense_voice";
    }
    if (name.find("omnilingual") != std::string::npos) return "omnilingual";
    if (!find_file_matching(dir, "joiner", ".onnx").empty()) return "zipformer";
    return "";
}

}  // namespace

bool SherpaEngine::is_sherpa_engine(const std::string& engine_type) {
    return engine_type == "moonshine" ||
           engine_type == "parakeet_tdt" ||
           engine_type == "zipformer" ||
           engine_type == "sense_voice" ||
           engine_type == "omnilingual";
}

bool SherpaEngine::transcribe(
    const std::string& model_dir_path,
    const std::string& wav_path,
    int threads,
    const std::string& language,
    const std::string& engine_hint,
    std::string& out_transcript,
    std::string& out_error) {
    out_transcript.clear();

#ifndef SADA_ENABLE_SHERPA_ONNX
    (void)model_dir_path;
    (void)wav_path;
    (void)threads;
    (void)language;
    (void)engine_hint;
    out_error = "sherpa-onnx C API was not linked in this build.";
    return false;
#else
    const fs::path model_dir = fs::u8path(model_dir_path);
    std::error_code ec;
    if (!fs::is_directory(model_dir, ec)) {
        out_error = "sherpa-onnx model directory missing";
        return false;
    }

    const std::string engine = detect_engine(model_dir, engine_hint);
    if (engine.empty()) {
        out_error = "Unsupported sherpa-onnx model layout";
        return false;
    }

    const fs::path tokens_path = model_dir / "tokens.txt";
    if (!fs::is_regular_file(tokens_path, ec)) {
        out_error = "tokens.txt missing in model directory";
        return false;
    }
    const std::string tokens_str = tokens_path.u8string();

    std::vector<float> samples;
    if (!WavWriter::read_wav_pcm16_as_float_16k(wav_path, samples, out_error)) {
        return false;
    }
    if (samples.empty()) return true;

    SherpaOnnxOfflineRecognizerConfig config;
    std::memset(&config, 0, sizeof(config));
    config.feat_config.sample_rate = 16000;
    config.feat_config.feature_dim = 80;
    config.decoding_method = "greedy_search";
    config.model_config.tokens = tokens_str.c_str();
    config.model_config.num_threads = std::clamp(threads, 1, 8);
    config.model_config.provider = "cpu";
    config.model_config.debug = 0;

    // Keep backing std::strings alive until recognizer creation completes.
    std::string p1, p2, p3, p4, sv_lang;

    if (engine == "moonshine") {
        const fs::path enc_v2 = model_dir / "encoder_model.ort";
        const fs::path merged_v2 = model_dir / "decoder_model_merged.ort";
        if (fs::is_regular_file(enc_v2, ec) && fs::is_regular_file(merged_v2, ec)) {
            p1 = enc_v2.u8string();
            p2 = merged_v2.u8string();
            config.model_config.moonshine.encoder = p1.c_str();
            config.model_config.moonshine.merged_decoder = p2.c_str();
        } else {
            p1 = (model_dir / "preprocess.onnx").u8string();
            p2 = (model_dir / "encode.int8.onnx").u8string();
            p3 = (model_dir / "uncached_decode.int8.onnx").u8string();
            p4 = (model_dir / "cached_decode.int8.onnx").u8string();
            config.model_config.moonshine.preprocessor = p1.c_str();
            config.model_config.moonshine.encoder = p2.c_str();
            config.model_config.moonshine.uncached_decoder = p3.c_str();
            config.model_config.moonshine.cached_decoder = p4.c_str();
        }
    } else if (engine == "parakeet_tdt" || engine == "zipformer") {
        p1 = find_file_matching(model_dir, "encoder", ".onnx");
        p2 = find_file_matching(model_dir, "decoder", ".onnx");
        p3 = find_file_matching(model_dir, "joiner", ".onnx");
        if (p1.empty() || p2.empty() || p3.empty()) {
            out_error = "Missing encoder/decoder/joiner ONNX artifacts";
            return false;
        }
        config.model_config.transducer.encoder = p1.c_str();
        config.model_config.transducer.decoder = p2.c_str();
        config.model_config.transducer.joiner = p3.c_str();
        if (engine == "parakeet_tdt") {
            config.model_config.model_type = "nemo_transducer";
        }
    } else if (engine == "sense_voice") {
        const fs::path int8_p = model_dir / "model.int8.onnx";
        p1 = fs::is_regular_file(int8_p, ec) ? int8_p.u8string() : (model_dir / "model.onnx").u8string();
        sv_lang = (language == "en") ? "en" : "auto";
        config.model_config.sense_voice.model = p1.c_str();
        config.model_config.sense_voice.language = sv_lang.c_str();
        config.model_config.sense_voice.use_itn = 1;
    } else if (engine == "omnilingual") {
        const fs::path int8_p = model_dir / "model.int8.onnx";
        p1 = fs::is_regular_file(int8_p, ec) ? int8_p.u8string() : (model_dir / "model.onnx").u8string();
        config.model_config.omnilingual.model = p1.c_str();
    } else {
        out_error = "Unhandled sherpa-onnx engine type";
        return false;
    }

    const SherpaOnnxOfflineRecognizer* recognizer = SherpaOnnxCreateOfflineRecognizer(&config);
    if (!recognizer) {
        out_error = "Failed to initialize sherpa-onnx recognizer";
        return false;
    }

    const SherpaOnnxOfflineStream* stream = SherpaOnnxCreateOfflineStream(recognizer);
    if (!stream) {
        SherpaOnnxDestroyOfflineRecognizer(recognizer);
        out_error = "Failed to create sherpa-onnx stream";
        return false;
    }

    SherpaOnnxAcceptWaveformOffline(stream, 16000, samples.data(), static_cast<int32_t>(samples.size()));
    SherpaOnnxDecodeOfflineStream(recognizer, stream);
    const SherpaOnnxOfflineRecognizerResult* res = SherpaOnnxGetOfflineStreamResult(stream);
    if (res && res->text) {
        out_transcript = trim_str(res->text);
    }
    if (res) {
        SherpaOnnxDestroyOfflineRecognizerResult(res);
    }
    SherpaOnnxDestroyOfflineStream(stream);
    SherpaOnnxDestroyOfflineRecognizer(recognizer);
    return true;
#endif
}

}  // namespace sada_core
