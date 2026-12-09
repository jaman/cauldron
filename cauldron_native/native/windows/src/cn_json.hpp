#pragma once

#include <cstddef>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <variant>
#include <vector>

namespace cauldron {

struct JsonValue {
    using Array = std::vector<JsonValue>;
    using Object = std::map<std::string, JsonValue, std::less<>>;
    using Storage = std::variant<std::nullptr_t, bool, double, std::string, Array, Object>;

    Storage data{nullptr};

    bool is_object() const { return std::holds_alternative<Object>(data); }
    bool is_array() const { return std::holds_alternative<Array>(data); }
    bool is_string() const { return std::holds_alternative<std::string>(data); }
    bool is_bool() const { return std::holds_alternative<bool>(data); }
    bool is_number() const { return std::holds_alternative<double>(data); }

    const JsonValue *get(std::string_view key) const;
    std::optional<std::string> as_string() const;
    bool as_bool(bool fallback = false) const;
    double as_number(double fallback = 0.0) const;
    const Array *as_array() const;
    const Object *as_object() const;
};

std::optional<JsonValue> parse_json(std::string_view input);
std::string escape_json(std::string_view text);

}  // namespace cauldron
