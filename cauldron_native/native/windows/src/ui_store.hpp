#pragma once

#include <winrt/Microsoft.UI.Xaml.h>

#include <cstddef>
#include <cstdint>
#include <optional>
#include <set>
#include <string>
#include <unordered_map>
#include <vector>

#include "cn_json.hpp"

namespace cauldron {

struct UiNode {
    std::string id;
    std::string type;
    JsonValue props;
    std::set<std::string> events;
    std::vector<std::string> children;

    std::string prop_string(std::string_view key, const std::string &fallback = "") const;
    bool prop_bool(std::string_view key, bool fallback = false) const;
    double prop_number(std::string_view key, double fallback = 0.0) const;
    bool has_event(const std::string &name) const { return events.count(name) > 0; }
};

class UiStore {
  public:
    void apply_patch(const uint8_t *json, size_t size);
    winrt::Microsoft::UI::Xaml::UIElement render_root() const;

    static void send_event_null(const std::string &id, const std::string &kind);
    static void send_event_string(const std::string &id, const std::string &kind,
                                  const std::string &value);
    static void send_event_bool(const std::string &id, const std::string &kind, bool value);
    static void send_event_number(const std::string &id, const std::string &kind, double value);
    static void send_event_int(const std::string &id, const std::string &kind, int value);
    static void send_window(double width, double height);

    static void handle_request(const uint8_t *json, size_t size);

  private:
    std::optional<std::string> root_id_;
    std::unordered_map<std::string, UiNode> nodes_;

    winrt::Microsoft::UI::Xaml::UIElement render_node(const std::string &id) const;
    winrt::Microsoft::UI::Xaml::UIElement render_split(const UiNode &node) const;
    winrt::Microsoft::UI::Xaml::UIElement render_inspector(const UiNode &node) const;
    winrt::Microsoft::UI::Xaml::UIElement render_markdown(const UiNode &node) const;
    winrt::Microsoft::UI::Xaml::UIElement render_code_block(const UiNode &node) const;
    winrt::Microsoft::UI::Xaml::UIElement render_image(const UiNode &node) const;
    winrt::Microsoft::UI::Xaml::UIElement render_audio_player(const UiNode &node) const;
};

}  // namespace cauldron
