#include "sada_core/hardware_profiler.h"

#include <algorithm>
#include <fstream>
#include <string>
#include <thread>

#if defined(_WIN32)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <intrin.h>
#elif defined(__linux__)
#include <sys/sysinfo.h>
#if defined(__x86_64__) || defined(_M_X64)
#include <cpuid.h>
#endif
#endif

namespace sada_core {

namespace {

std::string trim(std::string s) {
    while (!s.empty() && (s.front() == ' ' || s.front() == '\t' || s.front() == '\r' || s.front() == '\n')) {
        s.erase(s.begin());
    }
    while (!s.empty() && (s.back() == ' ' || s.back() == '\t' || s.back() == '\r' || s.back() == '\n')) {
        s.pop_back();
    }
    return s;
}

}  // namespace

HardwareProfile HardwareProfiler::detect() {
    HardwareProfile p;
    p.is_desktop = true;
    p.cpu_cores = std::max(1u, std::thread::hardware_concurrency());

#if defined(__aarch64__) || defined(_M_ARM64)
    p.is_arm64 = true;
    p.arch = "arm64";
    p.has_neon = true;
    p.has_fp16 = true;
#elif defined(__x86_64__) || defined(_M_X64)
    p.is_arm64 = false;
    p.arch = "x86_64";
#else
    p.is_arm64 = false;
    p.arch = "x86";
#endif

#if defined(_WIN32)
    p.os_name = "windows";
    MEMORYSTATUSEX mem{};
    mem.dwLength = sizeof(mem);
    if (GlobalMemoryStatusEx(&mem)) {
        p.total_ram_mb = static_cast<int64_t>(mem.ullTotalPhys / (1024ull * 1024ull));
    }
    HKEY key = nullptr;
    if (RegOpenKeyExW(
            HKEY_LOCAL_MACHINE,
            L"HARDWARE\\DESCRIPTION\\System\\CentralProcessor\\0",
            0,
            KEY_READ,
            &key) == ERROR_SUCCESS) {
        wchar_t buf[256] = {};
        DWORD size = sizeof(buf);
        if (RegQueryValueExW(key, L"ProcessorNameString", nullptr, nullptr, reinterpret_cast<LPBYTE>(buf), &size) == ERROR_SUCCESS) {
            int utf8_len = WideCharToMultiByte(CP_UTF8, 0, buf, -1, nullptr, 0, nullptr, nullptr);
            if (utf8_len > 1) {
                std::string name(utf8_len - 1, '\0');
                WideCharToMultiByte(CP_UTF8, 0, buf, -1, name.data(), utf8_len, nullptr, nullptr);
                p.cpu_model = trim(std::move(name));
            }
        }
        RegCloseKey(key);
    }
#if defined(_M_X64)
    p.has_avx2 = IsProcessorFeaturePresent(PF_AVX2_INSTRUCTIONS_AVAILABLE) != 0;
#endif
#elif defined(__linux__)
    p.os_name = "linux";
    struct sysinfo si{};
    if (sysinfo(&si) == 0) {
        p.total_ram_mb = static_cast<int64_t>(
            (static_cast<uint64_t>(si.totalram) * static_cast<uint64_t>(si.mem_unit)) /
            (1024ull * 1024ull));
    }
    std::ifstream cpuinfo("/proc/cpuinfo");
    std::string line;
    while (std::getline(cpuinfo, line)) {
        if (p.cpu_model == "Unknown CPU" && line.rfind("model name", 0) == 0) {
            const auto colon = line.find(':');
            if (colon != std::string::npos) {
                p.cpu_model = trim(line.substr(colon + 1));
            }
        }
        if (line.rfind("flags", 0) == 0) {
            if (line.find(" avx2 ") != std::string::npos || line.find(" avx2") != std::string::npos) {
                p.has_avx2 = true;
            }
            if (line.find(" f16c ") != std::string::npos) {
                p.has_fp16 = true;
            }
        }
        if (line.rfind("Features", 0) == 0) {
            if (line.find("asimdhp") != std::string::npos) p.has_fp16 = true;
            if (line.find("asimddp") != std::string::npos) p.has_dotprod = true;
        }
    }
#if defined(__x86_64__)
    unsigned int eax = 0, ebx = 0, ecx = 0, edx = 0;
    if (__get_cpuid_count(7, 0, &eax, &ebx, &ecx, &edx)) {
        if (ebx & (1u << 5)) p.has_avx2 = true;
    }
#endif
#elif defined(__APPLE__)
    p.os_name = "macos";
#endif

    if (p.cpu_model.empty()) {
        p.cpu_model = p.os_name + " " + p.arch;
    }
    return p;
}

}  // namespace sada_core
