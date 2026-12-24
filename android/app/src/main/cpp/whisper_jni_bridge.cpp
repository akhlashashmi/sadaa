#include <android/log.h>
#include <jni.h>

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <memory>
#include <string>
#include <vector>

#include "whisper.h"

namespace {

constexpr const char* kLogTag = "SadaaWhisperJNI";
constexpr int kExpectedSampleRate = 16000;
constexpr size_t kDetectMaxSamples = kExpectedSampleRate * 30;  // 30s only for EN/UR detection.

std::atomic<bool> g_cancelRequested{false};

bool AbortCallback(void* /* user_data */) {
    return g_cancelRequested.load(std::memory_order_relaxed);
}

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

/// Constrained bilingual detector: runs ONLY on at most the first 30 seconds
/// so long clips never compute mel spectrograms twice over the full recording.
std::string DetectEnglishOrUrdu(whisper_context* ctx, const float* pcmSamples, size_t sampleCount, int threads) {
    const int detectSamples = static_cast<int>(std::min(sampleCount, kDetectMaxSamples));
    if (detectSamples <= 0) return "ur";

    if (whisper_pcm_to_mel(ctx, pcmSamples, detectSamples, threads) != 0) {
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

    const float urGroup = pUr + 0.55f * pHi + 0.45f * pPa + 0.35f * pFa + 0.25f * pAr;
    const std::string chosen = (urGroup >= pEn) ? "ur" : "en";

    __android_log_print(
        ANDROID_LOG_INFO,
        kLogTag,
        "EN/UR detect (%d samples) -> %s (pEn=%.3f pUr=%.3f urGroup=%.3f)",
        detectSamples, chosen.c_str(), pEn, pUr, urGroup);

    return chosen;
}

bool ContainsModelName(const char* path, const char* needle) {
    if (path == nullptr || needle == nullptr) return false;
    return std::strstr(path, needle) != nullptr;
}

std::string RunInference(
    whisper_context* ctx,
    const std::string& modelPath,
    const float* samples,
    size_t sampleCount,
    int threads,
    const std::string& requestedLang,
    bool highAccuracy,
    int& outStatus,
    std::string& outResolvedLang) {
    const bool isMultilingual = whisper_is_multilingual(ctx) != 0;
    if (!isMultilingual) {
        outResolvedLang = "en";
    } else if (requestedLang == "ur") {
        outResolvedLang = "ur";
    } else if (requestedLang == "en") {
        outResolvedLang = "en";
    } else if (requestedLang == "auto") {
        outResolvedLang = "auto";
    } else {
        outResolvedLang = DetectEnglishOrUrdu(ctx, samples, sampleCount, threads);
    }

    // Balanced fast/accurate decoding: avoid 6x temperature fallback loops + 3x beam blowup
    // that previously caused 10-minute Urdu/English clips to stall for 30-60+ minutes on mobile CPUs.
    const bool isLargeOrMedium =
        ContainsModelName(modelPath.c_str(), "medium") ||
        ContainsModelName(modelPath.c_str(), "large");
    const bool isSmall = ContainsModelName(modelPath.c_str(), "small");
    // Use beam_size=2 only for small/medium/large when highAccuracy is on (never >2 on CPU).
    const bool useBeamSearch = highAccuracy && (isSmall || isLargeOrMedium) && isMultilingual;

    whisper_full_params wparams = whisper_full_default_params(
        useBeamSearch ? WHISPER_SAMPLING_BEAM_SEARCH : WHISPER_SAMPLING_GREEDY);

    wparams.n_threads = threads;
    wparams.language = outResolvedLang.c_str();
    wparams.translate = false;  // Keep Urdu in faithful Urdu script.
    wparams.detect_language = false;
    wparams.no_context = true;
    wparams.single_segment = false;
    wparams.suppress_blank = true;
    wparams.suppress_nst = true;
    wparams.temperature = 0.0f;
    // Cap fallback temperature escalation: at most 1 retry (0.0 -> 0.4) to prevent 6x hangs.
    wparams.temperature_inc = highAccuracy ? 0.4f : 0.0f;
    wparams.entropy_thold = 2.8f;
    wparams.logprob_thold = -1.2f;
    wparams.no_speech_thold = 0.6f;
    wparams.print_progress = false;
    wparams.print_realtime = false;
    wparams.print_special = false;
    wparams.print_timestamps = false;
    wparams.abort_callback = AbortCallback;
    wparams.abort_callback_user_data = nullptr;

    if (useBeamSearch) {
        wparams.beam_search.beam_size = 2;
    } else {
        wparams.greedy.best_of = 1;
    }

    __android_log_print(
        ANDROID_LOG_INFO,
        kLogTag,
        "Decoding lang=%s mode=%s beam=%d temp_inc=%.1f threads=%d samples=%zu",
        outResolvedLang.c_str(),
        useBeamSearch ? "beam_search" : "greedy",
        useBeamSearch ? wparams.beam_search.beam_size : wparams.greedy.best_of,
        wparams.temperature_inc,
        threads,
        sampleCount);

    outStatus = whisper_full(ctx, wparams, samples, static_cast<int>(sampleCount));
    if (outStatus != 0) {
        return "";
    }

    std::string transcript;
    const int nSegments = whisper_full_n_segments(ctx);
    for (int i = 0; i < nSegments; ++i) {
        const char* segmentText = whisper_full_get_segment_text(ctx, i);
        if (segmentText != nullptr) {
            transcript += segmentText;
        }
    }
    return TrimUtf8(transcript);
}

// Persistent session wrapper for chunked transcription so the model weights load ONCE per recording.
struct WhisperSession {
    WhisperContextPtr ctx;
    std::string modelPath;
    std::string resolvedLang;
};

}  // namespace

extern "C" JNIEXPORT void JNICALL
Java_com_localecho_app_worker_WhisperNativeBridge_nativeRequestCancel(
    JNIEnv* /* env */,
    jobject /* this */) {
    g_cancelRequested.store(true, std::memory_order_relaxed);
}

extern "C" JNIEXPORT void JNICALL
Java_com_localecho_app_worker_WhisperNativeBridge_nativeClearCancel(
    JNIEnv* /* env */,
    jobject /* this */) {
    g_cancelRequested.store(false, std::memory_order_relaxed);
}

extern "C" JNIEXPORT jlong JNICALL
Java_com_localecho_app_worker_WhisperNativeBridge_nativeInitSession(
    JNIEnv* env,
    jobject /* this */,
    jstring modelPathJ) {
    const JniUtfString modelPath(env, modelPathJ);
    if (modelPath.empty()) {
        ThrowRuntimeException(env, "Model path is empty");
        return 0L;
    }

    g_cancelRequested.store(false, std::memory_order_relaxed);
    whisper_context_params cparams = whisper_context_default_params();
    cparams.use_gpu = false;
    cparams.flash_attn = false;

    WhisperContextPtr ctx(whisper_init_from_file_with_params(modelPath.c_str(), cparams));
    if (!ctx) {
        __android_log_print(ANDROID_LOG_ERROR, kLogTag, "Failed to init whisper context from %s", modelPath.c_str());
        ThrowRuntimeException(env, "Failed to initialize whisper.cpp model (file may be corrupt or too large for RAM)");
        return 0L;
    }

    auto* session = new WhisperSession{std::move(ctx), std::string(modelPath.c_str()), ""};
    return reinterpret_cast<jlong>(session);
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_localecho_app_worker_WhisperNativeBridge_nativeDetectLanguage(
    JNIEnv* env,
    jobject /* this */,
    jlong handle,
    jfloatArray pcmSamplesJ,
    jint threadsJ,
    jstring requestedLangJ) {
    auto* session = reinterpret_cast<WhisperSession*>(handle);
    if (session == nullptr || !session->ctx) {
        ThrowRuntimeException(env, "Invalid Whisper session handle");
        return nullptr;
    }
    const JniUtfString reqLang(env, requestedLangJ);
    const std::string requested = reqLang.empty() ? "en_ur" : std::string(reqLang.c_str());
    const int threads = std::clamp(static_cast<int>(threadsJ), 1, 8);

    if (whisper_is_multilingual(session->ctx.get()) == 0) {
        session->resolvedLang = "en";
        return env->NewStringUTF("en");
    }
    if (requested == "ur" || requested == "en" || requested == "auto") {
        session->resolvedLang = requested;
        return env->NewStringUTF(requested.c_str());
    }

    const jsize count = pcmSamplesJ ? env->GetArrayLength(pcmSamplesJ) : 0;
    if (count <= 0) {
        session->resolvedLang = "ur";
        return env->NewStringUTF("ur");
    }

    std::vector<float> buf(static_cast<size_t>(count));
    env->GetFloatArrayRegion(pcmSamplesJ, 0, count, buf.data());
    session->resolvedLang = DetectEnglishOrUrdu(session->ctx.get(), buf.data(), buf.size(), threads);
    return env->NewStringUTF(session->resolvedLang.c_str());
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_localecho_app_worker_WhisperNativeBridge_nativeTranscribeChunk(
    JNIEnv* env,
    jobject /* this */,
    jlong handle,
    jfloatArray pcmSamplesJ,
    jint threadsJ,
    jstring languageJ,
    jboolean highAccuracyJ) {
    auto* session = reinterpret_cast<WhisperSession*>(handle);
    if (session == nullptr || !session->ctx) {
        ThrowRuntimeException(env, "Invalid Whisper session handle");
        return nullptr;
    }
    if (pcmSamplesJ == nullptr) {
        return env->NewStringUTF("");
    }
    const jsize count = env->GetArrayLength(pcmSamplesJ);
    if (count <= 0) {
        return env->NewStringUTF("");
    }

    const JniUtfString langJ(env, languageJ);
    const std::string reqLang = langJ.empty()
        ? (session->resolvedLang.empty() ? "en_ur" : session->resolvedLang)
        : std::string(langJ.c_str());
    const int threads = std::clamp(static_cast<int>(threadsJ), 1, 8);
    const bool highAccuracy = (highAccuracyJ == JNI_TRUE);

    std::vector<float> samples(static_cast<size_t>(count));
    env->GetFloatArrayRegion(pcmSamplesJ, 0, count, samples.data());

    int status = 0;
    std::string resolved;
    const std::string text = RunInference(
        session->ctx.get(),
        session->modelPath,
        samples.data(),
        samples.size(),
        threads,
        reqLang,
        highAccuracy,
        status,
        resolved);

    if (status != 0) {
        if (g_cancelRequested.load(std::memory_order_relaxed)) {
            ThrowRuntimeException(env, "TRANSCRIPTION_CANCELLED");
        } else {
            __android_log_print(ANDROID_LOG_ERROR, kLogTag, "whisper_full chunk failed with status %d", status);
            ThrowRuntimeException(env, "whisper_full inference failed");
        }
        return nullptr;
    }

    if (session->resolvedLang.empty() && !resolved.empty()) {
        session->resolvedLang = resolved;
    }
    return env->NewStringUTF(text.c_str());
}

extern "C" JNIEXPORT void JNICALL
Java_com_localecho_app_worker_WhisperNativeBridge_nativeReleaseSession(
    JNIEnv* /* env */,
    jobject /* this */,
    jlong handle) {
    auto* session = reinterpret_cast<WhisperSession*>(handle);
    delete session;
}

// Legacy single-shot JNI entry point retained for backwards compatibility.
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

    g_cancelRequested.store(false, std::memory_order_relaxed);
    const int threads = std::clamp(static_cast<int>(threadsJ), 1, 8);
    const std::string requestedLang = requestedLangJ.empty() ? "en_ur" : std::string(requestedLangJ.c_str());
    const bool highAccuracy = (highAccuracyJ == JNI_TRUE);

    std::vector<float> pcmSamples;
    std::string readError;
    if (!ReadWavPcm16Mono(wavPath.c_str(), pcmSamples, readError)) {
        ThrowRuntimeException(env, readError.c_str());
        return nullptr;
    }

    whisper_context_params cparams = whisper_context_default_params();
    cparams.use_gpu = false;
    cparams.flash_attn = false;

    WhisperContextPtr ctx(whisper_init_from_file_with_params(modelPath.c_str(), cparams));
    if (!ctx) {
        ThrowRuntimeException(env, "Failed to initialize whisper.cpp model context");
        return nullptr;
    }

    int status = 0;
    std::string resolved;
    const std::string text = RunInference(
        ctx.get(),
        std::string(modelPath.c_str()),
        pcmSamples.data(),
        pcmSamples.size(),
        threads,
        requestedLang,
        highAccuracy,
        status,
        resolved);
    if (status != 0) {
        ThrowRuntimeException(env, "whisper_full inference failed");
        return nullptr;
    }
    return env->NewStringUTF(text.c_str());
}
