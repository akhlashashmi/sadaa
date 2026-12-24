#pragma once

#include <cstdint>
#include <string>

namespace sada_core {

struct HardwareProfile {
    bool is_arm64 = false;
    bool is_desktop = true;
    bool has_avx2 = false;
    bool has_neon = false;
    bool has_fp16 = false;
    bool has_dotprod = false;
    int64_t total_ram_mb = 0;
    int cpu_cores = 1;
    std::string arch = "x86_64";
    std::string os_name = "linux";
    std::string cpu_model = "Unknown CPU";
};

class HardwareProfiler {
public:
    static HardwareProfile detect();
};

}  // namespace sada_core
