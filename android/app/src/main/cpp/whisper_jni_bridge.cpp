#include <android/log.h>
#include <jni.h>

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <memory>
#include <string>
#include <vector>

#include "whisper.h"

namespace {

constexpr const char* kLogTag = "LocalEchoWhisperJNI";
constexpr int kExpectedSampleRate = 16000;

struct WhisperContextDeleter {
    void operator()(whisper_context* ctx) const noexcept {
        if (ctx != nullptr) {
            whisper_free(ctx);
        }
    }
};

using WhisperContextPtr = std::unique_ptr<whisper_context, WhisperContextDeleter>;

class JniUtfString {
public:
    JniUtfString(JNIEnv* env, jstring str)
        : env_(env), str_(str), chars_(str ? env->GetStringUTFChars(str, nullptr) : nullptr) {}

    ~JniUtfString() {
        if (chars_ != nullptr) {
            env_->ReleaseStringUTFChars(str_, chars_);
        }
    }

    JniUtfString(const JniUtfString&) = delete;
    JniUtfString& operator=(const JniUtfString&) = delete;

    const char* c_str() const noexcept { return chars_; }
    bool empty() const noexcept { return chars_ == nullptr || chars_[0] == '\0'; }

private:
    JNIEnv* env_;
    jstring str_;
    const char* chars_;
};

void ThrowRuntimeException(JNIEnv* env, const char* message) {
    jclass exClass = env->FindClass("java/lang/RuntimeException");
    if (exClass != nullptr) {
        env->ThrowNew(exClass, message);
    }
}

uint16_t ReadLe16(const uint8_t* p) {
    return static_cast<uint16_t>(p[0]) | (static_cast<uint16_t>(p[1]) << 8);
}

uint32_t ReadLe32(const uint8_t* p) {
    return static_cast<uint32_t>(p[0]) |
           (static_cast<uint32_t>(p[1]) << 8) |
           (static_cast<uint32_t>(p[2]) << 16) |
           (static_cast<uint32_t>(p[3]) << 24);
}

/// Reads a 16 kHz mono 16-bit PCM WAV file into normalized float samples in [-1.0, 1.0].
bool ReadWavPcm16Mono(const char* wavPath, std::vector<float>& outSamples, std::string& outError) {
    std::ifstream file(wavPath, std::ios::binary | std::ios::ate);
    if (!file.is_open()) {
        outError = "Unable to open WAV file";
        return false;
    }

    const std::streamsize fileSize = file.tellg();
    if (fileSize < 44) {
        outError = "WAV file is smaller than 44-byte RIFF header";
        return false;
    }
    file.seekg(0, std::ios::beg);

    std::vector<uint8_t> header(12);
    if (!file.read(reinterpret_cast<char*>(header.data()), 12)) {
        outError = "Failed to read RIFF header";
        return false;
    }

    if (std::memcmp(header.data(), "RIFF", 4) != 0 ||
        std::memcmp(header.data() + 8, "WAVE", 4) != 0) {
        outError = "Invalid RIFF/WAVE signature";
        return false;
    }

    uint16_t channels = 1;
    uint16_t bitsPerSample = 16;
    uint32_t sampleRate = kExpectedSampleRate;
    bool foundFmt = false;
    bool foundData = false;
    uint32_t dataSize = 0;

    while (file.good() && !foundData) {
        uint8_t chunkHeader[8];
        if (!file.read(reinterpret_cast<char*>(chunkHeader), 8)) {
            break;
        }
        const uint32_t chunkSize = ReadLe32(chunkHeader + 4);

        if (std::memcmp(chunkHeader, "fmt ", 4) == 0) {
            if (chunkSize < 16) {
                outError = "Malformed WAV fmt chunk";
                return false;
            }
            std::vector<uint8_t> fmtData(chunkSize);
            if (!file.read(reinterpret_cast<char*>(fmtData.data()), chunkSize)) {
                outError = "Failed to read WAV fmt chunk";
                return false;
            }
            const uint16_t audioFormat = ReadLe16(fmtData.data());
            channels = ReadLe16(fmtData.data() + 2);
            sampleRate = ReadLe32(fmtData.data() + 4);
            bitsPerSample = ReadLe16(fmtData.data() + 14);
            if (audioFormat != 1 || bitsPerSample != 16) {
                outError = "Unsupported WAV encoding (expected PCM 16-bit)";
                return false;
            }
            if (channels == 0 || sampleRate != kExpectedSampleRate) {
                outError = "Unsupported WAV sample rate or channel count (expected 16 kHz mono)";
                return false;
            }
            foundFmt = true;
        } else if (std::memcmp(chunkHeader, "data", 4) == 0) {
            dataSize = chunkSize;
            foundData = true;
            break;
        } else {
            file.seekg(static_cast<std::streamoff>(chunkSize), std::ios::cur);
        }

        if ((chunkSize & 1u) != 0u) {
            file.seekg(1, std::ios::cur);
        }
    }

    if (!foundFmt || !foundData || dataSize == 0) {
        outError = "WAV file missing valid fmt or data chunk";
        return false;
    }

    const size_t totalBytes = static_cast<size_t>(dataSize);
    const size_t frameCount = totalBytes / (sizeof(int16_t) * channels);
    if (frameCount == 0) {
        outError = "WAV file contains zero PCM frames";
        return false;
    }

    std::vector<int16_t> rawPcm(frameCount * channels);
    if (!file.read(reinterpret_cast<char*>(rawPcm.data()),
                   static_cast<std::streamsize>(rawPcm.size() * sizeof(int16_t)))) {
        const std::streamsize bytesRead = file.gcount();
        const size_t actualFrames = static_cast<size_t>(bytesRead) / (sizeof(int16_t) * channels);
        if (actualFrames == 0) {
            outError = "Failed to read PCM samples from WAV data chunk";
            return false;
        }
        rawPcm.resize(actualFrames * channels);
    }

    const size_t usableFrames = rawPcm.size() / channels;
    outSamples.resize(usableFrames);
    constexpr float kScale = 1.0f / 32768.0f;

    if (channels == 1) {
        for (size_t i = 0; i < usableFrames; ++i) {
            outSamples[i] = static_cast<float>(rawPcm[i]) * kScale;
        }
    } else {
        for (size_t i = 0; i < usableFrames; ++i) {
            float sum = 0.0f;
            for (uint16_t ch = 0; ch < channels; ++ch) {
                sum += static_cast<float>(rawPcm[i * channels + ch]) * kScale;
            }
            outSamples[i] = sum / static_cast<float>(channels);
        }
    }

    return true;
}

std::string TrimUtf8(const std::string& input) {
    size_t start = 0;
    while (start < input.size() && std::isspace(static_cast<unsigned char>(input[start]))) {
        ++start;
    }
    size_t end = input.size();
    while (end > start && std::isspace(static_cast<unsigned char>(input[end - 1]))) {
        --end;
    }
    return input.substr(start, end - start);
}

/// Constrained bilingual detector: distinguishes ONLY Urdu ('ur') vs English ('en')
/// so short Urdu clips are never misclassified as Hindi (Devanagari), Arabic, or Persian.
std::string DetectEnglishOrUrdu(whisper_context* ctx, const std::vector<float>& pcmSamples, int threads) {
    if (whisper_pcm_to_mel(ctx, pcmSamples.data(), static_cast<int>(pcmSamples.size()), threads) != 0) {
        __android_log_print(ANDROID_LOG_WARN, kLogTag, "whisper_pcm_to_mel failed; defaulting to 'ur'");
        return "ur";
    }

    const int nLangs = whisper_lang_max_id() + 1;
    std::vector<float> langProbs(nLangs, 0.0f);
    const int topId = whisper_lang_auto_detect(ctx, 0, threads, langProbs.data());
    if (topId < 0) {
        __android_log_print(ANDROID_LOG_WARN, kLogTag, "whisper_lang_auto_detect failed; defaulting to 'ur'");
        return "ur";
    }

    auto probOf = [&](const char* code) -> float {
        const int id = whisper_lang_id(code);
        return (id >= 0 && id < nLangs) ? langProbs[id] : 0.0f;
    };

    const float pEn = probOf("en");
    const float pUr = probOf("ur");
    const float pHi = probOf("hi");
    const float pPa = probOf("pa");
    const float pFa = probOf("fa");
    const float pAr = probOf("ar");

    // In Whisper, spoken Urdu often splits probability mass across ur/hi/pa/fa/ar,
    // whereas spoken English (even Pakistani-accented) concentrates mass directly on 'en'.
    const float urGroup = pUr + 0.55f * pHi + 0.45f * pPa + 0.35f * pFa + 0.25f * pAr;
    const std::string chosen = (urGroup >= pEn) ? "ur" : "en";

    __android_log_print(
        ANDROID_LOG_INFO,
        kLogTag,
        "EN/UR detect -> chosen=%s (pEn=%.3f pUr=%.3f pHi=%.3f pPa=%.3f pFa=%.3f pAr=%.3f urGroup=%.3f)",
        chosen.c_str(), pEn, pUr, pHi, pPa, pFa, pAr, urGroup);

    return chosen;
}

bool ContainsModelName(const char* path, const char* needle) {
    if (path == nullptr || needle == nullptr) return false;
    return std::strstr(path, needle) != nullptr;
}

}  // namespace

extern "C" JNIEXPORT jstring JNICALL
Java_com_localecho_app_worker_TranscriptionWorker_nativeTranscribe(
    JNIEnv* env,
    jobject /* this */,
    jstring modelPathJ,
    jstring wavPathJ,
    jint threadsJ,
    jstring languageJ,
    jboolean highAccuracyJ) {
    const JniUtfString modelPath(env, modelPathJ);
    const JniUtfString wavPath(env, wavPathJ);
    const JniUtfString requestedLangJ(env, languageJ);

    if (modelPath.empty() || wavPath.empty()) {
        ThrowRuntimeException(env, "Model path or WAV path is empty");
        return nullptr;
    }

    const int threads = std::clamp(static_cast<int>(threadsJ), 1, 8);
    const std::string requestedLang = requestedLangJ.empty() ? "en_ur" : std::string(requestedLangJ.c_str());
    const bool highAccuracy = (highAccuracyJ == JNI_TRUE);

    std::vector<float> pcmSamples;
    std::string readError;
    if (!ReadWavPcm16Mono(wavPath.c_str(), pcmSamples, readError)) {
        __android_log_print(ANDROID_LOG_ERROR, kLogTag, "WAV load failed: %s", readError.c_str());
        ThrowRuntimeException(env, readError.c_str());
        return nullptr;
    }

    whisper_context_params cparams = whisper_context_default_params();
    cparams.use_gpu = false;
    cparams.flash_attn = false;

    WhisperContextPtr ctx(whisper_init_from_file_with_params(modelPath.c_str(), cparams));
    if (!ctx) {
        __android_log_print(ANDROID_LOG_ERROR, kLogTag, "Failed to initialize whisper context from %s", modelPath.c_str());
        ThrowRuntimeException(env, "Failed to initialize whisper.cpp model context");
        return nullptr;
    }

    const bool isMultilingual = whisper_is_multilingual(ctx.get()) != 0;
    std::string resolvedLang = "en";

    if (!isMultilingual) {
        resolvedLang = "en";
        __android_log_print(ANDROID_LOG_WARN, kLogTag, "Model is English-only; forcing language='en'.");
    } else if (requestedLang == "ur") {
        resolvedLang = "ur";
    } else if (requestedLang == "en") {
        resolvedLang = "en";
    } else if (requestedLang == "auto") {
        resolvedLang = "auto";
    } else {
        // Default enterprise bilingual mode: constrain detection to Urdu vs English.
        resolvedLang = DetectEnglishOrUrdu(ctx.get(), pcmSamples, threads);
    }

    // Use Beam Search for small/medium/large-v3-turbo when highAccuracy is enabled
    // (substantially lowers Urdu WER and prevents dropped/garbled Nastaliq words).
    const bool isLargerModel =
        ContainsModelName(modelPath.c_str(), "small") ||
        ContainsModelName(modelPath.c_str(), "medium") ||
        ContainsModelName(modelPath.c_str(), "large");
    const bool useBeamSearch = highAccuracy && isLargerModel && isMultilingual;

    whisper_full_params wparams = whisper_full_default_params(
        useBeamSearch ? WHISPER_SAMPLING_BEAM_SEARCH : WHISPER_SAMPLING_GREEDY);

    wparams.n_threads = threads;
    wparams.language = resolvedLang.c_str();
    wparams.translate = false;  // Critical: keep Urdu in faithful Urdu script (never translate to English).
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

    if (useBeamSearch) {
        wparams.beam_search.beam_size = 3;
    } else {
        wparams.greedy.best_of = (highAccuracy && resolvedLang == "ur") ? 2 : 1;
    }

    __android_log_print(
        ANDROID_LOG_INFO,
        kLogTag,
        "Transcribing lang=%s mode=%s beam=%d threads=%d samples=%zu",
        resolvedLang.c_str(),
        useBeamSearch ? "beam_search" : "greedy",
        useBeamSearch ? wparams.beam_search.beam_size : wparams.greedy.best_of,
        threads,
        pcmSamples.size());

    const int status = whisper_full(
        ctx.get(),
        wparams,
        pcmSamples.data(),
        static_cast<int>(pcmSamples.size()));

    if (status != 0) {
        __android_log_print(ANDROID_LOG_ERROR, kLogTag, "whisper_full failed with status %d", status);
        ThrowRuntimeException(env, "whisper_full inference failed");
        return nullptr;
    }

    std::string transcript;
    const int nSegments = whisper_full_n_segments(ctx.get());
    for (int i = 0; i < nSegments; ++i) {
        const char* segmentText = whisper_full_get_segment_text(ctx.get(), i);
        if (segmentText != nullptr) {
            transcript += segmentText;
        }
    }

    const std::string trimmed = TrimUtf8(transcript);
    return env->NewStringUTF(trimmed.c_str());
}
