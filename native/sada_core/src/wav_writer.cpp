#include "sada_core/wav_writer.h"

#include <algorithm>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <vector>

namespace fs = std::filesystem;

namespace sada_core {

namespace {

void write_le16(uint8_t* dst, uint16_t v) {
    dst[0] = static_cast<uint8_t>(v & 0xFFu);
    dst[1] = static_cast<uint8_t>((v >> 8) & 0xFFu);
}

void write_le32(uint8_t* dst, uint32_t v) {
    dst[0] = static_cast<uint8_t>(v & 0xFFu);
    dst[1] = static_cast<uint8_t>((v >> 8) & 0xFFu);
    dst[2] = static_cast<uint8_t>((v >> 16) & 0xFFu);
    dst[3] = static_cast<uint8_t>((v >> 24) & 0xFFu);
}

uint16_t read_le16(const uint8_t* p) {
    return static_cast<uint16_t>(p[0]) | (static_cast<uint16_t>(p[1]) << 8);
}

uint32_t read_le32(const uint8_t* p) {
    return static_cast<uint32_t>(p[0]) |
           (static_cast<uint32_t>(p[1]) << 8) |
           (static_cast<uint32_t>(p[2]) << 16) |
           (static_cast<uint32_t>(p[3]) << 24);
}

void build_riff_header(uint8_t header[44], uint32_t data_size_bytes) {
    const uint32_t byte_rate = WavWriter::kSampleRate * WavWriter::kChannels * (WavWriter::kBitsPerSample / 8);
    const uint16_t block_align = WavWriter::kChannels * (WavWriter::kBitsPerSample / 8);
    const uint32_t riff_chunk_size = 36u + data_size_bytes;

    std::memcpy(header + 0, "RIFF", 4);
    write_le32(header + 4, riff_chunk_size);
    std::memcpy(header + 8, "WAVE", 4);
    std::memcpy(header + 12, "fmt ", 4);
    write_le32(header + 16, 16u);
    write_le16(header + 20, 1u);  // PCM
    write_le16(header + 22, WavWriter::kChannels);
    write_le32(header + 24, WavWriter::kSampleRate);
    write_le32(header + 28, byte_rate);
    write_le16(header + 32, block_align);
    write_le16(header + 34, WavWriter::kBitsPerSample);
    std::memcpy(header + 36, "data", 4);
    write_le32(header + 40, data_size_bytes);
}

FILE* open_file_utf8(const std::string& path, const char* mode) {
#ifdef _WIN32
    fs::path p = fs::u8path(path);
    std::wstring wmode;
    for (const char* c = mode; *c; ++c) wmode.push_back(static_cast<wchar_t>(*c));
    return _wfopen(p.c_str(), wmode.c_str());
#else
    return std::fopen(path.c_str(), mode);
#endif
}

}  // namespace

WavWriter::~WavWriter() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (file_) {
        std::fclose(file_);
        file_ = nullptr;
    }
}

bool WavWriter::open(const std::string& final_wav_path, std::string& out_error) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (file_) {
        out_error = "WAV writer already open";
        return false;
    }

    std::error_code ec;
    fs::path final_p = fs::u8path(final_wav_path);
    if (final_p.has_parent_path()) {
        fs::create_directories(final_p.parent_path(), ec);
    }

    final_path_ = final_wav_path;
    tmp_path_ = final_wav_path + ".tmp";
    data_bytes_ = 0;

    file_ = open_file_utf8(tmp_path_, "wb+");
    if (!file_) {
        out_error = "Failed to open WAV temp file for writing";
        return false;
    }

    uint8_t header[kHeaderSize];
    build_riff_header(header, 0u);
    if (std::fwrite(header, 1, kHeaderSize, file_) != kHeaderSize) {
        std::fclose(file_);
        file_ = nullptr;
        out_error = "Failed to write initial WAV header";
        return false;
    }
    std::fflush(file_);
    return true;
}

bool WavWriter::write_pcm(const int16_t* samples, size_t sample_count) {
    if (!samples || sample_count == 0) return true;
    std::lock_guard<std::mutex> lock(mutex_);
    if (!file_) return false;
    const size_t bytes_to_write = sample_count * sizeof(int16_t);
    const size_t written = std::fwrite(samples, 1, bytes_to_write, file_);
    data_bytes_ += written;
    return written == bytes_to_write;
}

void WavWriter::patch_header_locked(uint32_t data_size_bytes) {
    if (!file_) return;
    uint8_t header[kHeaderSize];
    build_riff_header(header, data_size_bytes);
    if (std::fseek(file_, 0, SEEK_SET) == 0) {
        std::fwrite(header, 1, kHeaderSize, file_);
        std::fseek(file_, 0, SEEK_END);
    }
    std::fflush(file_);
}

void WavWriter::checkpoint_header() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!file_) return;
    const uint32_t clamped = static_cast<uint32_t>(std::min<uint64_t>(data_bytes_, 0xFFFFFFFFull - 36ull));
    patch_header_locked(clamped);
}

WavFinalizedInfo WavWriter::finalize(int64_t min_duration_ms) {
    WavFinalizedInfo info;
    std::lock_guard<std::mutex> lock(mutex_);
    if (!file_) return info;

    const uint32_t clamped = static_cast<uint32_t>(std::min<uint64_t>(data_bytes_, 0xFFFFFFFFull - 36ull));
    patch_header_locked(clamped);
    std::fclose(file_);
    file_ = nullptr;

    const int64_t byte_rate = static_cast<int64_t>(kSampleRate) * kChannels * (kBitsPerSample / 8);
    const int64_t duration_ms = (static_cast<int64_t>(data_bytes_) * 1000LL) / byte_rate;
    const int64_t total_size = static_cast<int64_t>(kHeaderSize) + static_cast<int64_t>(data_bytes_);

    std::error_code ec;
    if (duration_ms < min_duration_ms || data_bytes_ == 0) {
        fs::remove(fs::u8path(tmp_path_), ec);
        return info;
    }

    fs::path tmp_p = fs::u8path(tmp_path_);
    fs::path final_p = fs::u8path(final_path_);
    fs::rename(tmp_p, final_p, ec);
    if (ec) {
        fs::remove(final_p, ec);
        ec.clear();
        fs::rename(tmp_p, final_p, ec);
    }
    if (ec) {
        return info;
    }

    info.final_path = final_path_;
    info.duration_ms = duration_ms;
    info.file_size_bytes = total_size;
    info.valid = true;
    return info;
}

void WavWriter::abort_and_delete() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (file_) {
        std::fclose(file_);
        file_ = nullptr;
    }
    if (!tmp_path_.empty()) {
        std::error_code ec;
        fs::remove(fs::u8path(tmp_path_), ec);
    }
}

bool WavWriter::is_open() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return file_ != nullptr;
}

int64_t WavWriter::data_bytes() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return static_cast<int64_t>(data_bytes_);
}

int64_t WavWriter::estimated_duration_ms() const {
    std::lock_guard<std::mutex> lock(mutex_);
    const int64_t byte_rate = static_cast<int64_t>(kSampleRate) * kChannels * (kBitsPerSample / 8);
    return (static_cast<int64_t>(data_bytes_) * 1000LL) / byte_rate;
}

std::vector<WavFinalizedInfo> WavWriter::repair_orphaned_tmps(const std::string& recordings_dir) {
    std::vector<WavFinalizedInfo> recovered;
    std::error_code ec;
    fs::path dir = fs::u8path(recordings_dir);
    if (!fs::exists(dir, ec) || !fs::is_directory(dir, ec)) {
        return recovered;
    }

    for (const auto& entry : fs::directory_iterator(dir, ec)) {
        if (!entry.is_regular_file(ec)) continue;
        const std::string name = entry.path().filename().u8string();
        if (name.size() < 9 || name.compare(name.size() - 8, 8, ".wav.tmp") != 0) continue;

        const int64_t file_size = static_cast<int64_t>(entry.file_size(ec));
        if (ec || file_size < kOrphanMinBytes) {
            std::error_code rm_ec;
            fs::remove(entry.path(), rm_ec);
            continue;
        }

        const uint32_t data_size = static_cast<uint32_t>(
            std::min<int64_t>(file_size - kHeaderSize, static_cast<int64_t>(0xFFFFFFFFu - 36u)));
        FILE* f = open_file_utf8(entry.path().u8string(), "rb+");
        if (!f) continue;
        uint8_t header[kHeaderSize];
        build_riff_header(header, data_size);
        std::fseek(f, 0, SEEK_SET);
        std::fwrite(header, 1, kHeaderSize, f);
        std::fflush(f);
        std::fclose(f);

        std::string final_name = entry.path().u8string();
        final_name.resize(final_name.size() - 4);  // strip ".tmp"
        fs::path final_p = fs::u8path(final_name);
        std::error_code ren_ec;
        fs::rename(entry.path(), final_p, ren_ec);
        if (ren_ec) continue;

        const int64_t byte_rate = static_cast<int64_t>(kSampleRate) * kChannels * (kBitsPerSample / 8);
        WavFinalizedInfo info;
        info.final_path = final_name;
        info.file_size_bytes = file_size;
        info.duration_ms = (static_cast<int64_t>(data_size) * 1000LL) / byte_rate;
        info.valid = true;
        recovered.push_back(std::move(info));
    }

    return recovered;
}

bool WavWriter::read_wav_pcm16_as_float_16k(
    const std::string& wav_path,
    std::vector<float>& out_samples,
    std::string& out_error) {
    out_samples.clear();
    std::ifstream file(fs::u8path(wav_path), std::ios::binary | std::ios::ate);
    if (!file.is_open()) {
        out_error = "Unable to open WAV file";
        return false;
    }

    const std::streamsize file_size = file.tellg();
    if (file_size < 44) {
        out_error = "WAV file is smaller than 44-byte RIFF header";
        return false;
    }
    file.seekg(0, std::ios::beg);

    uint8_t riff[12];
    if (!file.read(reinterpret_cast<char*>(riff), 12)) {
        out_error = "Failed to read RIFF header";
        return false;
    }
    if (std::memcmp(riff, "RIFF", 4) != 0 || std::memcmp(riff + 8, "WAVE", 4) != 0) {
        out_error = "Invalid RIFF/WAVE signature";
        return false;
    }

    uint16_t channels = 1;
    uint16_t bits_per_sample = 16;
    uint32_t sample_rate = kSampleRate;
    bool found_fmt = false;
    bool found_data = false;
    uint32_t data_size = 0;

    while (file.good() && !found_data) {
        uint8_t ch[8];
        if (!file.read(reinterpret_cast<char*>(ch), 8)) break;
        const uint32_t chunk_size = read_le32(ch + 4);

        if (std::memcmp(ch, "fmt ", 4) == 0) {
            if (chunk_size < 16) {
                out_error = "Malformed WAV fmt chunk";
                return false;
            }
            std::vector<uint8_t> fmt(chunk_size);
            if (!file.read(reinterpret_cast<char*>(fmt.data()), chunk_size)) {
                out_error = "Failed to read WAV fmt chunk";
                return false;
            }
            const uint16_t audio_format = read_le16(fmt.data());
            channels = read_le16(fmt.data() + 2);
            sample_rate = read_le32(fmt.data() + 4);
            bits_per_sample = read_le16(fmt.data() + 14);
            if (audio_format != 1 || bits_per_sample != 16 || channels == 0 || sample_rate == 0) {
                out_error = "Unsupported WAV format (expected PCM 16-bit)";
                return false;
            }
            found_fmt = true;
        } else if (std::memcmp(ch, "data", 4) == 0) {
            data_size = chunk_size;
            found_data = true;
            break;
        } else {
            file.seekg(static_cast<std::streamoff>(chunk_size), std::ios::cur);
        }

        if ((chunk_size & 1u) != 0u) {
            file.seekg(1, std::ios::cur);
        }
    }

    if (!found_fmt || !found_data || data_size == 0) {
        out_error = "WAV missing valid fmt or data chunk";
        return false;
    }

    const size_t frame_count = static_cast<size_t>(data_size) / (sizeof(int16_t) * channels);
    if (frame_count == 0) {
        out_error = "WAV contains zero PCM frames";
        return false;
    }

    std::vector<int16_t> raw(frame_count * channels);
    if (!file.read(reinterpret_cast<char*>(raw.data()),
                   static_cast<std::streamsize>(raw.size() * sizeof(int16_t)))) {
        const size_t actual_frames = static_cast<size_t>(file.gcount()) / (sizeof(int16_t) * channels);
        if (actual_frames == 0) {
            out_error = "Failed to read PCM samples from WAV";
            return false;
        }
        raw.resize(actual_frames * channels);
    }

    const size_t usable_frames = raw.size() / channels;
    std::vector<float> mono(usable_frames);
    constexpr float kScale = 1.0f / 32768.0f;
    if (channels == 1) {
        for (size_t i = 0; i < usable_frames; ++i) {
            mono[i] = static_cast<float>(raw[i]) * kScale;
        }
    } else {
        for (size_t i = 0; i < usable_frames; ++i) {
            float sum = 0.0f;
            for (uint16_t ch = 0; ch < channels; ++ch) {
                sum += static_cast<float>(raw[i * channels + ch]) * kScale;
            }
            mono[i] = sum / static_cast<float>(channels);
        }
    }

    if (sample_rate == kSampleRate) {
        out_samples = std::move(mono);
        return true;
    }

    const double ratio = static_cast<double>(sample_rate) / static_cast<double>(kSampleRate);
    const size_t out_len = static_cast<size_t>(static_cast<double>(mono.size()) / ratio);
    out_samples.resize(out_len);
    for (size_t i = 0; i < out_len; ++i) {
        const double src_pos = static_cast<double>(i) * ratio;
        const size_t idx = static_cast<size_t>(src_pos);
        const double frac = src_pos - static_cast<double>(idx);
        const float s0 = mono[idx];
        const float s1 = (idx + 1 < mono.size()) ? mono[idx + 1] : s0;
        out_samples[i] = static_cast<float>(s0 + (s1 - s0) * frac);
    }
    return true;
}

}  // namespace sada_core
