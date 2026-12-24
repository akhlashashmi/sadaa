#include <cassert>
#include <cmath>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <vector>

#include "sada_core/audio_resampler.h"
#include "sada_core/hardware_profiler.h"
#include "sada_core/json_value.h"
#include "sada_core/queue_spool.h"
#include "sada_core/sada_config.h"
#include "sada_core/tag_engine.h"
#include "sada_core/wav_writer.h"

namespace fs = std::filesystem;
using namespace sada_core;

static void test_json_unicode_roundtrip() {
    JsonValue obj = JsonValue::Object{};
    obj.set("id", "rec-1");
    obj.set("text", "آج کی میٹنگ \"اہم\" ہے\nLine 2");
    obj.set("durationMs", static_cast<int64_t>(4200));
    obj.set("pinned", true);
    JsonValue::Array arr;
    arr.emplace_back("reminder");
    arr.emplace_back("task");
    obj.set("tags", std::move(arr));

    const std::string dumped = obj.dump();
    JsonValue parsed;
    std::string err;
    assert(JsonValue::parse(dumped, parsed, err));
    assert(parsed.find("id")->as_string() == "rec-1");
    assert(parsed.find("text")->as_string() == "آج کی میٹنگ \"اہم\" ہے\nLine 2");
    assert(parsed.find("durationMs")->as_int() == 4200);
    assert(parsed.find("pinned")->as_bool() == true);
    assert(parsed.find("tags")->as_array().size() == 2);
    std::cout << "[PASS] test_json_unicode_roundtrip\n";
}

static void test_tag_engine_en_ur() {
    auto t1 = TagEngine::classify("Need to buy groceries and remind dentist");
    assert(t1.primary_tag == "task");
    assert(t1.tags.size() == 3);

    auto t2 = TagEngine::classify("کل ڈاکٹر کی اپائنٹمنٹ یاد رکھنا ہے");
    assert(t2.primary_tag == "reminder");

    auto t3 = TagEngine::classify("میرے ذہن میں ایک نیا خیال آیا ہے");
    assert(t3.primary_tag == "idea");

    auto t4 = TagEngine::classify("I bought a button yesterday");
    assert(t4.primary_tag.empty());
    std::cout << "[PASS] test_tag_engine_en_ur\n";
}

static void test_audio_resampler_48k_stereo() {
    AudioResampler resampler(48000, 2);
    const size_t frames = 4800;  // 100 ms at 48 kHz
    std::vector<float> stereo(frames * 2);
    for (size_t i = 0; i < frames; ++i) {
        const float v = 0.5f * std::sin(2.0f * 3.14159265f * 440.0f * (static_cast<float>(i) / 48000.0f));
        stereo[i * 2] = v;
        stereo[i * 2 + 1] = v;
    }

    std::vector<int16_t> out;
    resampler.process_float(stereo.data(), frames, out);
    assert(out.size() >= 1595 && out.size() <= 1605);
    const double amp = AudioResampler::compute_rms_amplitude(out.data(), out.size());
    assert(amp > 0.3 && amp <= 1.0);
    std::cout << "[PASS] test_audio_resampler_48k_stereo (out=" << out.size() << " samples)\n";
}

static void test_wav_writer_checkpoint_and_orphan_repair() {
    const fs::path tmp_dir = fs::temp_directory_path() / ("sada_core_wav_" + generate_uuid_v4());
    fs::create_directories(tmp_dir);

    // 1. Normal write -> finalize -> read back
    {
        WavWriter writer;
        std::string err;
        const std::string wav_path = (tmp_dir / "clip.wav").u8string();
        assert(writer.open(wav_path, err));
        std::vector<int16_t> samples(16000, 1000);  // 1.0s
        assert(writer.write_pcm(samples.data(), samples.size()));
        writer.checkpoint_header();
        auto info = writer.finalize(500);
        assert(info.valid);
        assert(info.duration_ms >= 990 && info.duration_ms <= 1010);

        std::vector<float> read_back;
        assert(WavWriter::read_wav_pcm16_as_float_16k(wav_path, read_back, err));
        assert(read_back.size() == 16000);
    }

    // 2. Simulated crash: .wav.tmp left behind with > 1s of audio
    {
        const std::string orphan_tmp = (tmp_dir / "orphan-note.wav.tmp").u8string();
        std::ofstream ofs(orphan_tmp, std::ios::binary);
        std::vector<uint8_t> dummy(44 + 40000, 0);
        ofs.write(reinterpret_cast<const char*>(dummy.data()), static_cast<std::streamsize>(dummy.size()));
        ofs.close();

        const auto recovered = WavWriter::repair_orphaned_tmps(tmp_dir.u8string());
        assert(recovered.size() == 1);
        assert(fs::exists(tmp_dir / "orphan-note.wav"));
        assert(!fs::exists(orphan_tmp));
    }

    std::error_code ec;
    fs::remove_all(tmp_dir, ec);
    std::cout << "[PASS] test_wav_writer_checkpoint_and_orphan_repair\n";
}

static void test_queue_spool_and_config() {
    const fs::path tmp_dir = fs::temp_directory_path() / ("sada_core_spool_" + generate_uuid_v4());
    {
        ConfigStore cfg(tmp_dir.u8string());
        cfg.mutate([](SadaConfig& c) {
            c.hotkey = "Ctrl+Alt+Space";
            c.auto_paste_on_complete = true;
            c.threads = 6;
        });

        ConfigStore reloaded(tmp_dir.u8string());
        const auto s = reloaded.snapshot();
        assert(s.hotkey == "Ctrl+Alt+Space");
        assert(s.auto_paste_on_complete == true);
        assert(s.threads == 6);

        QueueSpool spool(tmp_dir.u8string());
        SpoolRecord r;
        r.id = "job-1";
        r.audio_path = "/tmp/job-1.wav";
        r.duration_ms = 2100;
        r.file_size_bytes = 67244;
        spool.enqueue_pending(r);
        assert(spool.list_pending().size() == 1);

        r.state = "completed";
        r.transcript_text = "Hello world";
        r.has_transcript = true;
        spool.mark_completed(r);
        assert(spool.list_pending().empty());

        auto snap = spool.drain_snapshot();
        assert(snap.completed.size() == 1);
        assert(snap.completed.front().transcript_text == "Hello world");
        spool.acknowledge_completed({"job-1"});
        assert(spool.drain_snapshot().completed.empty());
    }

    std::error_code ec;
    fs::remove_all(tmp_dir, ec);
    std::cout << "[PASS] test_queue_spool_and_config\n";
}

static void test_hardware_profiler() {
    const auto p = HardwareProfiler::detect();
    assert(p.is_desktop == true);
    assert(p.cpu_cores >= 1);
    assert(p.total_ram_mb > 0);
    std::cout << "[PASS] test_hardware_profiler (" << p.os_name << " " << p.arch
              << ", " << p.total_ram_mb << " MB RAM, " << p.cpu_cores << " cores, avx2="
              << p.has_avx2 << ")\n";
}

int main() {
    test_json_unicode_roundtrip();
    test_tag_engine_en_ur();
    test_audio_resampler_48k_stereo();
    test_wav_writer_checkpoint_and_orphan_repair();
    test_queue_spool_and_config();
    test_hardware_profiler();
    std::cout << "All sada_core tests passed!\n";
    return 0;
}
