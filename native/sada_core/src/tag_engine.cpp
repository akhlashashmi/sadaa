#include "sada_core/tag_engine.h"

#include <cctype>
#include <vector>

namespace sada_core {

namespace {

std::string ascii_lower(const std::string& input) {
    std::string out;
    out.reserve(input.size());
    for (unsigned char c : input) {
        out.push_back(static_cast<char>(std::tolower(c)));
    }
    return out;
}

bool is_word_char(unsigned char c) {
    return std::isalnum(c) || c == '_';
}

bool contains_ascii_word(const std::string& lower_text, const char* phrase) {
    const std::string p(phrase);
    size_t pos = 0;
    while ((pos = lower_text.find(p, pos)) != std::string::npos) {
        const bool left_ok = (pos == 0) || !is_word_char(static_cast<unsigned char>(lower_text[pos - 1]));
        const size_t end = pos + p.size();
        const bool right_ok = (end >= lower_text.size()) || !is_word_char(static_cast<unsigned char>(lower_text[end]));
        if (left_ok && right_ok) return true;
        pos += 1;
    }
    return false;
}

bool contains_utf8_substr(const std::string& text, const char* needle) {
    return text.find(needle) != std::string::npos;
}

struct Rule {
    const char* tag;
    std::vector<const char*> ascii_words;
    std::vector<const char*> urdu_terms;
};

}  // namespace

TagResult TagEngine::classify(const std::string& transcript) {
    TagResult result;
    if (transcript.find_first_not_of(" \t\r\n") == std::string::npos) {
        return result;
    }

    const std::string lower = ascii_lower(transcript);
    static const std::vector<Rule> kRules = {
        {
            "task",
            {"todo", "to-do", "task", "need to", "must", "follow up", "assign"},
            {"کام", "کرنا ہے", "ضروری", "ٹاسک", "فالو اپ", "مکمل"},
        },
        {
            "reminder",
            {"remind", "schedule", "calendar", "appointment", "dentist", "alarm"},
            {"یاد", "اپائنٹمنٹ", "ڈاکٹر", "میٹنگ", "الارم", "کیلنڈر", "شیڈول"},
        },
        {
            "shopping",
            {"buy", "purchase", "order", "groceries", "market", "store", "cart"},
            {"خریدنا", "خریداری", "سامان", "بازار", "دکان", "آرڈر", "منگوانا", "سودا"},
        },
        {
            "idea",
            {"idea", "concept", "what if", "feature", "brainstorm", "invent"},
            {"خیال", "آئیڈیا", "سوچ", "منصوبہ", "فیچر", "تجربہ"},
        },
    };

    for (const auto& rule : kRules) {
        bool matched = false;
        for (const char* kw : rule.ascii_words) {
            if (contains_ascii_word(lower, kw)) {
                matched = true;
                break;
            }
        }
        if (!matched) {
            for (const char* ur : rule.urdu_terms) {
                if (contains_utf8_substr(transcript, ur)) {
                    matched = true;
                    break;
                }
            }
        }
        if (matched) {
            result.tags.emplace_back(rule.tag);
        }
    }

    if (!result.tags.empty()) {
        result.primary_tag = result.tags.front();
    }
    return result;
}

}  // namespace sada_core
