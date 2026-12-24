#pragma once

#include <string>
#include <vector>

namespace sada_core {

struct TagResult {
    std::string primary_tag;
    std::vector<std::string> tags;
};

/// Exact C++17 port of Dart's `DeterministicTagger` / Kotlin's `DeterministicTagEngine`.
/// Supports English word-boundary rules and Urdu Nastaliq Unicode keywords.
class TagEngine {
public:
    static TagResult classify(const std::string& transcript);
};

}  // namespace sada_core
