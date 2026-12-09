#include "cn_json.hpp"

#include <cctype>
#include <cstdio>
#include <cstdlib>

namespace cauldron {

namespace {

struct Parser {
    std::string_view src;
    size_t pos = 0;

    void skip_ws() {
        while (pos < src.size() && std::isspace(static_cast<unsigned char>(src[pos]))) {
            ++pos;
        }
    }

    bool match(std::string_view literal) {
        if (src.substr(pos, literal.size()) != literal) return false;
        pos += literal.size();
        return true;
    }

    std::optional<std::string> parse_string() {
        if (pos >= src.size() || src[pos] != '"') return std::nullopt;
        ++pos;
        std::string out;
        while (pos < src.size()) {
            char c = src[pos++];
            if (c == '"') return out;
            if (c == '\\') {
                if (pos >= src.size()) return std::nullopt;
                char esc = src[pos++];
                switch (esc) {
                    case '"': out.push_back('"'); break;
                    case '\\': out.push_back('\\'); break;
                    case '/': out.push_back('/'); break;
                    case 'b': out.push_back('\b'); break;
                    case 'f': out.push_back('\f'); break;
                    case 'n': out.push_back('\n'); break;
                    case 'r': out.push_back('\r'); break;
                    case 't': out.push_back('\t'); break;
                    case 'u': {
                        if (pos + 4 > src.size()) return std::nullopt;
                        unsigned int cp = 0;
                        for (int i = 0; i < 4; ++i) {
                            char h = src[pos++];
                            cp <<= 4;
                            if (h >= '0' && h <= '9') cp |= static_cast<unsigned int>(h - '0');
                            else if (h >= 'a' && h <= 'f') cp |= static_cast<unsigned int>(h - 'a' + 10);
                            else if (h >= 'A' && h <= 'F') cp |= static_cast<unsigned int>(h - 'A' + 10);
                            else return std::nullopt;
                        }
                        if (cp < 0x80) {
                            out.push_back(static_cast<char>(cp));
                        } else if (cp < 0x800) {
                            out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
                            out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
                        } else {
                            out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
                            out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
                            out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
                        }
                        break;
                    }
                    default:
                        return std::nullopt;
                }
            } else {
                out.push_back(c);
            }
        }
        return std::nullopt;
    }

    std::optional<JsonValue> parse_number() {
        size_t start = pos;
        if (src[pos] == '-') ++pos;
        while (pos < src.size() && std::isdigit(static_cast<unsigned char>(src[pos]))) ++pos;
        if (pos < src.size() && src[pos] == '.') {
            ++pos;
            while (pos < src.size() && std::isdigit(static_cast<unsigned char>(src[pos]))) ++pos;
        }
        if (pos < src.size() && (src[pos] == 'e' || src[pos] == 'E')) {
            ++pos;
            if (pos < src.size() && (src[pos] == '+' || src[pos] == '-')) ++pos;
            while (pos < src.size() && std::isdigit(static_cast<unsigned char>(src[pos]))) ++pos;
        }
        std::string slice(src.substr(start, pos - start));
        char *end = nullptr;
        double number = std::strtod(slice.c_str(), &end);
        if (end == slice.c_str()) return std::nullopt;
        return JsonValue{number};
    }

    std::optional<JsonValue> parse_array() {
        ++pos;
        JsonValue::Array arr;
        skip_ws();
        if (pos < src.size() && src[pos] == ']') {
            ++pos;
            return JsonValue{std::move(arr)};
        }
        while (pos < src.size()) {
            skip_ws();
            auto item = parse_value();
            if (!item) return std::nullopt;
            arr.push_back(std::move(*item));
            skip_ws();
            if (pos < src.size() && src[pos] == ',') {
                ++pos;
                continue;
            }
            if (pos < src.size() && src[pos] == ']') {
                ++pos;
                return JsonValue{std::move(arr)};
            }
            return std::nullopt;
        }
        return std::nullopt;
    }

    std::optional<JsonValue> parse_object() {
        ++pos;
        JsonValue::Object obj;
        skip_ws();
        if (pos < src.size() && src[pos] == '}') {
            ++pos;
            return JsonValue{std::move(obj)};
        }
        while (pos < src.size()) {
            skip_ws();
            auto key = parse_string();
            if (!key) return std::nullopt;
            skip_ws();
            if (pos >= src.size() || src[pos] != ':') return std::nullopt;
            ++pos;
            skip_ws();
            auto val = parse_value();
            if (!val) return std::nullopt;
            obj.insert_or_assign(std::move(*key), std::move(*val));
            skip_ws();
            if (pos < src.size() && src[pos] == ',') {
                ++pos;
                continue;
            }
            if (pos < src.size() && src[pos] == '}') {
                ++pos;
                return JsonValue{std::move(obj)};
            }
            return std::nullopt;
        }
        return std::nullopt;
    }

    std::optional<JsonValue> parse_value() {
        skip_ws();
        if (pos >= src.size()) return std::nullopt;
        char c = src[pos];
        if (c == '{') return parse_object();
        if (c == '[') return parse_array();
        if (c == '"') {
            auto s = parse_string();
            if (!s) return std::nullopt;
            return JsonValue{std::move(*s)};
        }
        if (c == '-' || std::isdigit(static_cast<unsigned char>(c))) return parse_number();
        if (match("true")) return JsonValue{true};
        if (match("false")) return JsonValue{false};
        if (match("null")) return JsonValue{nullptr};
        return std::nullopt;
    }
};

}  // namespace

const JsonValue *JsonValue::get(std::string_view key) const {
    const auto *obj = std::get_if<Object>(&data);
    if (!obj) return nullptr;
    auto it = obj->find(key);
    return it == obj->end() ? nullptr : &it->second;
}

std::optional<std::string> JsonValue::as_string() const {
    const auto *s = std::get_if<std::string>(&data);
    return s ? std::optional<std::string>(*s) : std::nullopt;
}

bool JsonValue::as_bool(bool fallback) const {
    const auto *b = std::get_if<bool>(&data);
    return b ? *b : fallback;
}

double JsonValue::as_number(double fallback) const {
    const auto *n = std::get_if<double>(&data);
    return n ? *n : fallback;
}

const JsonValue::Array *JsonValue::as_array() const {
    return std::get_if<Array>(&data);
}

const JsonValue::Object *JsonValue::as_object() const {
    return std::get_if<Object>(&data);
}

std::optional<JsonValue> parse_json(std::string_view input) {
    Parser p{input, 0};
    return p.parse_value();
}

std::string escape_json(std::string_view text) {
    std::string out;
    out.reserve(text.size() + 8);
    out.push_back('"');
    for (unsigned char c : text) {
        switch (c) {
            case '"': out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\b': out += "\\b"; break;
            case '\f': out += "\\f"; break;
            case '\n': out += "\\n"; break;
            case '\r': out += "\\r"; break;
            case '\t': out += "\\t"; break;
            default:
                if (c < 0x20) {
                    char buf[8];
                    std::snprintf(buf, sizeof(buf), "\\u%04x", c);
                    out += buf;
                } else {
                    out.push_back(static_cast<char>(c));
                }
                break;
        }
    }
    out.push_back('"');
    return out;
}

}  // namespace cauldron
