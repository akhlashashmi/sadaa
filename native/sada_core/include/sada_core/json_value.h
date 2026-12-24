#pragma once

#include <cstdint>
#include <map>
#include <string>
#include <variant>
#include <vector>

namespace sada_core {

/// Minimal RFC-8259 JSON value with strict UTF-8 & surrogate-pair support.
class JsonValue {
public:
    using Array = std::vector<JsonValue>;
    using Object = std::map<std::string, JsonValue>;
    using Storage = std::variant<std::nullptr_t, bool, double, int64_t, std::string, Array, Object>;

    JsonValue() : data_(nullptr) {}
    JsonValue(std::nullptr_t) : data_(nullptr) {}
    JsonValue(bool b) : data_(b) {}
    JsonValue(int v) : data_(static_cast<int64_t>(v)) {}
    JsonValue(int64_t v) : data_(v) {}
    JsonValue(double v) : data_(v) {}
    JsonValue(const char* s) : data_(std::string(s ? s : "")) {}
    JsonValue(std::string s) : data_(std::move(s)) {}
    JsonValue(Array a) : data_(std::move(a)) {}
    JsonValue(Object o) : data_(std::move(o)) {}

    bool is_null() const noexcept { return std::holds_alternative<std::nullptr_t>(data_); }
    bool is_bool() const noexcept { return std::holds_alternative<bool>(data_); }
    bool is_int() const noexcept { return std::holds_alternative<int64_t>(data_); }
    bool is_double() const noexcept { return std::holds_alternative<double>(data_); }
    bool is_string() const noexcept { return std::holds_alternative<std::string>(data_); }
    bool is_array() const noexcept { return std::holds_alternative<Array>(data_); }
    bool is_object() const noexcept { return std::holds_alternative<Object>(data_); }

    bool as_bool(bool fallback = false) const noexcept {
        return is_bool() ? std::get<bool>(data_) : fallback;
    }

    int64_t as_int(int64_t fallback = 0) const noexcept {
        if (is_int()) return std::get<int64_t>(data_);
        if (is_double()) return static_cast<int64_t>(std::get<double>(data_));
        return fallback;
    }

    double as_double(double fallback = 0.0) const noexcept {
        if (is_double()) return std::get<double>(data_);
        if (is_int()) return static_cast<double>(std::get<int64_t>(data_));
        return fallback;
    }

    const std::string& as_string() const noexcept {
        static const std::string kEmpty;
        return is_string() ? std::get<std::string>(data_) : kEmpty;
    }

    std::string as_string_or(const std::string& fallback) const {
        return is_string() ? std::get<std::string>(data_) : fallback;
    }

    const Array& as_array() const noexcept {
        static const Array kEmpty;
        return is_array() ? std::get<Array>(data_) : kEmpty;
    }

    const Object& as_object() const noexcept {
        static const Object kEmpty;
        return is_object() ? std::get<Object>(data_) : kEmpty;
    }

    const JsonValue* find(const std::string& key) const noexcept {
        if (!is_object()) return nullptr;
        const auto& obj = std::get<Object>(data_);
        auto it = obj.find(key);
        return it == obj.end() ? nullptr : &it->second;
    }

    void set(const std::string& key, JsonValue value) {
        if (!is_object()) data_ = Object{};
        std::get<Object>(data_)[key] = std::move(value);
    }

    static bool parse(const std::string& input, JsonValue& out, std::string& out_error);
    std::string dump() const;

private:
    Storage data_;
};

/// Atomically writes `content` to `path` via `<path>.tmp` + rename.
bool write_text_file_atomic(const std::string& path, const std::string& content);

/// Reads entire UTF-8 text file into `out`; returns false if missing/unreadable.
bool read_text_file(const std::string& path, std::string& out);

/// Current Unix epoch time in milliseconds.
int64_t now_epoch_ms();

/// Generates a random UUID v4 string.
std::string generate_uuid_v4();

/// Sanitizes an identifier to `[a-zA-Z0-9_-]`.
std::string sanitize_id(const std::string& id);

}  // namespace sada_core
