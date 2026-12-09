#include "ui_store.hpp"

#include <winrt/Microsoft.UI.Xaml.Controls.Primitives.h>
#include <winrt/Microsoft.UI.Xaml.Controls.h>
#include <winrt/Microsoft.UI.Xaml.Documents.h>
#include <winrt/Microsoft.UI.Xaml.Media.Imaging.h>
#include <winrt/Microsoft.UI.Xaml.Media.h>
#include <winrt/Windows.ApplicationModel.DataTransfer.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.Core.h>
#include <winrt/Windows.Media.Playback.h>
#include <winrt/Windows.System.h>

#include <sstream>

#include "app_config.h"
#include "cauldron_native.h"

namespace cauldron {

namespace xaml = winrt::Microsoft::UI::Xaml;
namespace controls = winrt::Microsoft::UI::Xaml::Controls;
namespace primitives = winrt::Microsoft::UI::Xaml::Controls::Primitives;
namespace documents = winrt::Microsoft::UI::Xaml::Documents;
namespace media = winrt::Microsoft::UI::Xaml::Media;
namespace imaging = winrt::Microsoft::UI::Xaml::Media::Imaging;

namespace {

winrt::hstring to_hstring_utf8(const std::string &utf8) {
    return winrt::to_hstring(utf8);
}

void emit_ui_json(const std::string &payload) {
    cn_ui_event(reinterpret_cast<const uint8_t *>(payload.data()), payload.size());
}

void emit_result_ok(const std::string &id, const std::string &value_json) {
    std::string msg = "{\"id\":" + escape_json(id) + ",\"status\":\"ok\",\"value\":" + value_json +
                      "}";
    cn_result(reinterpret_cast<const uint8_t *>(msg.data()), msg.size());
}

void emit_result_error(const std::string &id, const std::string &reason) {
    std::string msg = "{\"id\":" + escape_json(id) +
                      ",\"status\":\"error\",\"reason\":" + escape_json(reason) + "}";
    cn_result(reinterpret_cast<const uint8_t *>(msg.data()), msg.size());
}

void apply_modifiers(const xaml::FrameworkElement &element, const UiNode &node) {
    const JsonValue *mods = node.props.get("modifiers");
    if (!mods || !mods->is_array()) return;

    for (const auto &entry : *mods->as_array()) {
        const auto *pair = entry.as_array();
        if (!pair || pair->size() != 2) continue;
        auto name = (*pair)[0].as_string();
        if (!name) continue;
        const JsonValue &val = (*pair)[1];

        if (*name == "padding") {
            double pad = val.is_number() ? val.as_number(12.0) : 12.0;
            element.Margin(xaml::Thickness{pad, pad, pad, pad});
        } else if (*name == "opacity" && val.is_number()) {
            element.Opacity(val.as_number(1.0));
        } else if (*name == "frame" && val.is_object()) {
            if (const auto *w = val.get("width"); w && w->is_number()) {
                element.Width(w->as_number());
            }
            if (const auto *h = val.get("height"); h && h->is_number()) {
                element.Height(h->as_number());
            }
            if (const auto *mw = val.get("max_width"); mw && mw->as_string() == "infinity") {
                element.HorizontalAlignment(xaml::HorizontalAlignment::Stretch);
            }
            if (const auto *mh = val.get("max_height"); mh && mh->as_string() == "infinity") {
                element.VerticalAlignment(xaml::VerticalAlignment::Stretch);
            }
        }
    }
}

}  // namespace

std::string UiNode::prop_string(std::string_view key, const std::string &fallback) const {
    const JsonValue *val = props.get(key);
    if (!val) return fallback;
    return val->as_string().value_or(fallback);
}

bool UiNode::prop_bool(std::string_view key, bool fallback) const {
    const JsonValue *val = props.get(key);
    return val ? val->as_bool(fallback) : fallback;
}

double UiNode::prop_number(std::string_view key, double fallback) const {
    const JsonValue *val = props.get(key);
    return val ? val->as_number(fallback) : fallback;
}

void UiStore::send_event_null(const std::string &id, const std::string &kind) {
    emit_ui_json("{\"id\":" + escape_json(id) + ",\"kind\":" + escape_json(kind) + "}");
}

void UiStore::send_event_string(const std::string &id, const std::string &kind,
                                const std::string &value) {
    emit_ui_json("{\"id\":" + escape_json(id) + ",\"kind\":" + escape_json(kind) +
                 ",\"value\":" + escape_json(value) + "}");
}

void UiStore::send_event_bool(const std::string &id, const std::string &kind, bool value) {
    emit_ui_json("{\"id\":" + escape_json(id) + ",\"kind\":" + escape_json(kind) +
                 ",\"value\":" + (value ? "true" : "false") + "}");
}

void UiStore::send_event_number(const std::string &id, const std::string &kind, double value) {
    std::ostringstream oss;
    oss << "{\"id\":" << escape_json(id) << ",\"kind\":" << escape_json(kind)
        << ",\"value\":" << value << "}";
    emit_ui_json(oss.str());
}

void UiStore::send_event_int(const std::string &id, const std::string &kind, int value) {
    emit_ui_json("{\"id\":" + escape_json(id) + ",\"kind\":" + escape_json(kind) +
                 ",\"value\":" + std::to_string(value) + "}");
}

void UiStore::send_window(double width, double height) {
    std::ostringstream oss;
    oss << "{\"window\":{\"width\":" << width << ",\"height\":" << height
        << ",\"compact\":false}}";
    emit_ui_json(oss.str());
}

void UiStore::apply_patch(const uint8_t *json, size_t size) {
    auto parsed = parse_json(std::string_view(reinterpret_cast<const char *>(json), size));
    if (!parsed || !parsed->is_object()) return;

    if (const auto *nodes = parsed->get("nodes"); nodes && nodes->is_array()) {
        for (const auto &record : *nodes->as_array()) {
            auto id = record.get("id") ? record.get("id")->as_string() : std::nullopt;
            auto type = record.get("type") ? record.get("type")->as_string() : std::nullopt;
            if (!id || !type) continue;

            UiNode node;
            node.id = *id;
            node.type = *type;
            if (const auto *props = record.get("props")) node.props = *props;
            if (const auto *events = record.get("events"); events && events->is_array()) {
                for (const auto &ev : *events->as_array()) {
                    if (auto name = ev.as_string()) node.events.insert(*name);
                }
            }
            if (const auto *children = record.get("children"); children && children->is_array()) {
                for (const auto &child : *children->as_array()) {
                    if (auto cid = child.as_string()) node.children.push_back(*cid);
                }
            }
            nodes_[node.id] = std::move(node);
        }
    }

    if (const auto *removed = parsed->get("removed"); removed && removed->is_array()) {
        for (const auto &entry : *removed->as_array()) {
            if (auto id = entry.as_string()) nodes_.erase(*id);
        }
    }

    if (const auto *root = parsed->get("root")) {
        if (auto rid = root->as_string()) root_id_ = *rid;
    }
}

xaml::UIElement UiStore::render_root() const {
    if (!root_id_) return nullptr;
    return render_node(*root_id_);
}

xaml::UIElement UiStore::render_split(const UiNode &node) const {
    controls::NavigationView nav;
    nav.IsBackButtonVisible(controls::NavigationViewBackButtonVisible::Collapsed);
    nav.IsSettingsVisible(false);
    nav.PaneDisplayMode(controls::NavigationViewPaneDisplayMode::Left);
    nav.OpenPaneLength(260.0);

    std::string title = node.prop_string("title");
    if (!title.empty()) nav.PaneTitle(to_hstring_utf8(title));

    if (const auto *search = node.props.get("search"); search && search->is_string()) {
        controls::AutoSuggestBox box;
        box.Text(to_hstring_utf8(*search->as_string()));
        box.PlaceholderText(to_hstring_utf8(node.prop_string("search_prompt", "Search")));
        std::string split_id = node.id;
        box.TextChanged([split_id](const controls::AutoSuggestBox &sender,
                                   const controls::AutoSuggestBoxTextChangedEventArgs &) {
            send_event_string(split_id, "search", winrt::to_string(sender.Text()));
        });
        nav.AutoSuggestBox(box);
    }

    int row_index = 0;
    int selected = static_cast<int>(node.prop_number("selected", -1.0));

    for (const auto &cid : node.children) {
        auto it = nodes_.find(cid);
        if (it == nodes_.end()) continue;
        const UiNode &part = it->second;

        if (part.type == "sidebar") {
            for (const auto &item_id : part.children) {
                controls::NavigationViewItem item;
                if (auto child = render_node(item_id)) item.Content(child);
                item.Tag(winrt::box_value(row_index));
                nav.MenuItems().Append(item);
                if (row_index == selected) nav.SelectedItem(item);
                ++row_index;
            }
        } else if (part.type == "sidebar_footer") {
            controls::StackPanel footer;
            footer.Spacing(6.0);
            for (const auto &fid : part.children) {
                if (auto child = render_node(fid)) footer.Children().Append(child);
            }
            nav.PaneFooter(footer);
        } else if (part.type == "detail") {
            controls::Grid detail;
            for (const auto &did : part.children) {
                if (auto child = render_node(did)) detail.Children().Append(child);
            }
            nav.Content(detail);
        }
    }

    std::string split_id = node.id;
    nav.SelectionChanged([split_id](const controls::NavigationView &,
                                    const controls::NavigationViewSelectionChangedEventArgs &args) {
        if (auto item = args.SelectedItem().try_as<controls::NavigationViewItem>()) {
            if (auto idx = item.Tag().try_as<int>()) {
                send_event_int(split_id, "select", *idx);
            }
        }
    });

    return nav;
}

xaml::UIElement UiStore::render_inspector(const UiNode &node) const {
    controls::Grid grid;
    bool open = node.prop_bool("open", true);
    double inspector_width = node.prop_number("width", 360.0);

    controls::ColumnDefinition primary_col;
    primary_col.Width(xaml::GridLength{1.0, xaml::GridUnitType::Star});
    grid.ColumnDefinitions().Append(primary_col);

    if (open && node.children.size() > 1) {
        controls::ColumnDefinition splitter_col;
        splitter_col.Width(xaml::GridLength{6.0, xaml::GridUnitType::Pixel});
        grid.ColumnDefinitions().Append(splitter_col);

        controls::ColumnDefinition inspector_col;
        inspector_col.Width(xaml::GridLength{inspector_width, xaml::GridUnitType::Pixel});
        inspector_col.MinWidth(220.0);
        grid.ColumnDefinitions().Append(inspector_col);
    }

    if (!node.children.empty()) {
        if (auto primary = render_node(node.children[0])) {
            if (auto fe = primary.try_as<xaml::FrameworkElement>()) {
                controls::Grid::SetColumn(fe, 0);
            }
            grid.Children().Append(primary);
        }
    }

    if (open && node.children.size() > 1) {
        primitives::Thumb splitter;
        splitter.Width(6.0);
        splitter.HorizontalAlignment(xaml::HorizontalAlignment::Stretch);
        splitter.VerticalAlignment(xaml::VerticalAlignment::Stretch);
        controls::Grid::SetColumn(splitter, 1);

        std::string node_id = node.id;
        bool report_resize = node.has_event("resize");
        splitter.DragDelta([grid, node_id, report_resize](
                               const winrt::Windows::Foundation::IInspectable &,
                               const primitives::DragDeltaEventArgs &args) {
            if (grid.ColumnDefinitions().Size() < 3) return;
            auto col = grid.ColumnDefinitions().GetAt(2);
            double next = col.Width().Value - args.HorizontalChange();
            if (next < 220.0) next = 220.0;
            col.Width(xaml::GridLength{next, xaml::GridUnitType::Pixel});
            if (report_resize) send_event_int(node_id, "resize", static_cast<int>(next));
        });
        grid.Children().Append(splitter);

        if (auto inspector = render_node(node.children[1])) {
            if (auto fe = inspector.try_as<xaml::FrameworkElement>()) {
                controls::Grid::SetColumn(fe, 2);
            }
            grid.Children().Append(inspector);
        }
    }

    return grid;
}

xaml::UIElement UiStore::render_markdown(const UiNode &node) const {
    std::string content = node.prop_string("content");
    if (content.empty()) content = node.prop_string("markdown");

    controls::ScrollViewer scroller;
    controls::RichTextBlock rtb;
    rtb.IsTextSelectionEnabled(true);
    rtb.TextWrapping(xaml::TextWrapping::Wrap);

    std::istringstream stream(content);
    std::string line;
    while (std::getline(stream, line)) {
        documents::Paragraph para;
        documents::Run run;
        if (line.rfind("# ", 0) == 0) {
            run.Text(to_hstring_utf8(line.substr(2)));
            run.FontSize(22.0);
        } else if (line.rfind("## ", 0) == 0) {
            run.Text(to_hstring_utf8(line.substr(3)));
            run.FontSize(18.0);
        } else {
            run.Text(to_hstring_utf8(line));
        }
        para.Inlines().Append(run);
        rtb.Blocks().Append(para);
    }

    scroller.Content(rtb);
    return scroller;
}

xaml::UIElement UiStore::render_code_block(const UiNode &node) const {
    std::string code = node.prop_string("code");
    if (code.empty()) code = node.prop_string("content");

    controls::Border card;
    card.CornerRadius(xaml::CornerRadius{6.0, 6.0, 6.0, 6.0});
    card.Padding(xaml::Thickness{10.0, 8.0, 10.0, 8.0});

    controls::StackPanel layout;
    layout.Spacing(6.0);

    controls::Grid header;
    controls::TextBlock lang;
    lang.Text(to_hstring_utf8(node.prop_string("language", "code")));
    lang.HorizontalAlignment(xaml::HorizontalAlignment::Left);
    header.Children().Append(lang);

    controls::Button copy;
    copy.Content(winrt::box_value(L"Copy"));
    copy.HorizontalAlignment(xaml::HorizontalAlignment::Right);
    copy.Click([code](const winrt::Windows::Foundation::IInspectable &,
                      const xaml::RoutedEventArgs &) {
        winrt::Windows::ApplicationModel::DataTransfer::DataPackage pkg;
        pkg.SetText(to_hstring_utf8(code));
        winrt::Windows::ApplicationModel::DataTransfer::Clipboard::SetContent(pkg);
    });
    header.Children().Append(copy);
    layout.Children().Append(header);

    controls::TextBlock body;
    body.Text(to_hstring_utf8(code));
    body.FontFamily(media::FontFamily{L"Consolas"});
    body.IsTextSelectionEnabled(true);
    body.TextWrapping(xaml::TextWrapping::Wrap);
    layout.Children().Append(body);

    card.Child(layout);
    return card;
}

xaml::UIElement UiStore::render_image(const UiNode &node) const {
    std::string source = node.prop_string("source");
    if (source.empty()) source = node.prop_string("path");

    controls::Image img;
    img.Stretch(media::Stretch::Uniform);
    if (!source.empty()) {
        try {
            imaging::BitmapImage bmp{winrt::Windows::Foundation::Uri{to_hstring_utf8(source)}};
            img.Source(bmp);
        } catch (...) {
        }
    }
    return img;
}

xaml::UIElement UiStore::render_audio_player(const UiNode &node) const {
    std::string source = node.prop_string("source");
    if (source.empty()) source = node.prop_string("path");

    controls::MediaPlayerElement player;
    player.AreTransportControlsEnabled(true);
    if (!source.empty()) {
        try {
            auto uri = winrt::Windows::Foundation::Uri{to_hstring_utf8(source)};
            player.Source(winrt::Windows::Media::Core::MediaSource::CreateFromUri(uri));
        } catch (...) {
        }
    }
    return player;
}

xaml::UIElement UiStore::render_node(const std::string &id) const {
    auto it = nodes_.find(id);
    if (it == nodes_.end()) return nullptr;
    const UiNode &node = it->second;

    xaml::UIElement element = nullptr;

    if (node.type == "text") {
        controls::TextBlock tb;
        tb.Text(to_hstring_utf8(node.prop_string("content")));
        tb.TextWrapping(xaml::TextWrapping::Wrap);
        element = tb;
    } else if (node.type == "button") {
        controls::Button btn;
        btn.Content(winrt::box_value(to_hstring_utf8(node.prop_string("title"))));
        std::string node_id = node.id;
        btn.Click([node_id](const winrt::Windows::Foundation::IInspectable &,
                            const xaml::RoutedEventArgs &) { send_event_null(node_id, "tap"); });
        element = btn;
    } else if (node.type == "text_field" || node.type == "text_editor") {
        controls::TextBox box;
        box.Text(to_hstring_utf8(node.prop_string("value")));
        box.PlaceholderText(to_hstring_utf8(node.prop_string("placeholder")));
        box.AcceptsReturn(node.type == "text_editor");
        std::string node_id = node.id;
        if (node.has_event("change")) {
            box.TextChanged([node_id](const winrt::Windows::Foundation::IInspectable &sender,
                                      const controls::TextChangedEventArgs &) {
                if (auto tb = sender.try_as<controls::TextBox>()) {
                    send_event_string(node_id, "change", winrt::to_string(tb.Text()));
                }
            });
        }
        element = box;
    } else if (node.type == "secure_field") {
        controls::PasswordBox box;
        box.Password(to_hstring_utf8(node.prop_string("value")));
        box.PlaceholderText(to_hstring_utf8(node.prop_string("placeholder")));
        std::string node_id = node.id;
        if (node.has_event("change")) {
            box.PasswordChanged([node_id](const winrt::Windows::Foundation::IInspectable &sender,
                                          const xaml::RoutedEventArgs &) {
                if (auto pb = sender.try_as<controls::PasswordBox>()) {
                    send_event_string(node_id, "change", winrt::to_string(pb.Password()));
                }
            });
        }
        element = box;
    } else if (node.type == "toggle") {
        controls::ToggleSwitch sw;
        sw.Header(winrt::box_value(to_hstring_utf8(node.prop_string("title"))));
        sw.IsOn(node.prop_bool("value", false));
        std::string node_id = node.id;
        sw.Toggled([node_id](const winrt::Windows::Foundation::IInspectable &sender,
                             const xaml::RoutedEventArgs &) {
            if (auto t = sender.try_as<controls::ToggleSwitch>()) {
                send_event_bool(node_id, "change", t.IsOn());
            }
        });
        element = sw;
    } else if (node.type == "slider") {
        controls::Slider slider;
        slider.Minimum(node.prop_number("min", 0.0));
        slider.Maximum(node.prop_number("max", 1.0));
        slider.Value(node.prop_number("value", 0.0));
        std::string node_id = node.id;
        slider.ValueChanged([node_id](const winrt::Windows::Foundation::IInspectable &,
                                      const primitives::RangeBaseValueChangedEventArgs &args) {
            send_event_number(node_id, "change", args.NewValue());
        });
        element = slider;
    } else if (node.type == "vstack" || node.type == "hstack" || node.type == "screen" ||
               node.type == "form" || node.type == "section" || node.type == "theme") {
        controls::StackPanel panel;
        panel.Orientation(node.type == "hstack" ? controls::Orientation::Horizontal
                                                : controls::Orientation::Vertical);
        panel.Spacing(node.prop_number("spacing", 6.0));
        if (node.type == "theme") {
            std::string scheme = node.prop_string("scheme");
            if (scheme == "dark") panel.RequestedTheme(xaml::ElementTheme::Dark);
            else if (scheme == "light") panel.RequestedTheme(xaml::ElementTheme::Light);
        }
        for (const auto &cid : node.children) {
            if (auto child = render_node(cid)) panel.Children().Append(child);
        }
        element = panel;
    } else if (node.type == "zstack") {
        controls::Grid grid;
        for (const auto &cid : node.children) {
            if (auto child = render_node(cid)) grid.Children().Append(child);
        }
        element = grid;
    } else if (node.type == "spacer") {
        controls::Border spacer;
        spacer.HorizontalAlignment(xaml::HorizontalAlignment::Stretch);
        spacer.VerticalAlignment(xaml::VerticalAlignment::Stretch);
        element = spacer;
    } else if (node.type == "divider") {
        controls::Border line;
        line.Height(1.0);
        line.HorizontalAlignment(xaml::HorizontalAlignment::Stretch);
        element = line;
    } else if (node.type == "scroll") {
        controls::ScrollViewer scroller;
        controls::StackPanel inner;
        inner.Spacing(6.0);
        for (const auto &cid : node.children) {
            if (auto child = render_node(cid)) inner.Children().Append(child);
        }
        scroller.Content(inner);
        element = scroller;
    } else if (node.type == "list") {
        controls::ListView list;
        for (const auto &cid : node.children) {
            if (auto child = render_node(cid)) list.Items().Append(child);
        }
        element = list;
    } else if (node.type == "split") {
        element = render_split(node);
    } else if (node.type == "inspector" || node.type == "panes") {
        element = render_inspector(node);
    } else if (node.type == "markdown") {
        element = render_markdown(node);
    } else if (node.type == "code_block") {
        element = render_code_block(node);
    } else if (node.type == "image" || node.type == "image_viewer") {
        element = render_image(node);
    } else if (node.type == "audio_player" || node.type == "video") {
        element = render_audio_player(node);
    } else if (node.type == "progress") {
        controls::ProgressBar bar;
        bar.Maximum(1.0);
        bar.Value(node.prop_number("value", 0.0));
        element = bar;
    } else if (node.type == "disclosure") {
        controls::Expander exp;
        exp.Header(winrt::box_value(to_hstring_utf8(node.prop_string("title"))));
        if (!node.children.empty()) exp.Content(render_node(node.children[0]));
        element = exp;
    } else if (node.type == "gpu_canvas") {
        controls::SwapChainPanel panel;
        element = panel;
    } else {
        controls::StackPanel fallback;
        for (const auto &cid : node.children) {
            if (auto child = render_node(cid)) fallback.Children().Append(child);
        }
        element = fallback;
    }

    if (auto fe = element.try_as<xaml::FrameworkElement>()) {
        apply_modifiers(fe, node);
    }
    return element;
}

void UiStore::handle_request(const uint8_t *json, size_t size) {
    auto parsed = parse_json(std::string_view(reinterpret_cast<const char *>(json), size));
    if (!parsed || !parsed->is_object()) return;

    std::string id = parsed->get("id") ? parsed->get("id")->as_string().value_or("") : "";
    std::string kind = parsed->get("kind") ? parsed->get("kind")->as_string().value_or("") : "";

    if (kind == "clipboard_set") {
        std::string text = parsed->get("text") ? parsed->get("text")->as_string().value_or("") : "";
        winrt::Windows::ApplicationModel::DataTransfer::DataPackage pkg;
        pkg.SetText(to_hstring_utf8(text));
        winrt::Windows::ApplicationModel::DataTransfer::Clipboard::SetContent(pkg);
        emit_result_ok(id, "true");
    } else if (kind == "open_url") {
        std::string url = parsed->get("url") ? parsed->get("url")->as_string().value_or("") : "";
        if (!url.empty()) {
            try {
                winrt::Windows::System::Launcher::LaunchUriAsync(
                    winrt::Windows::Foundation::Uri{to_hstring_utf8(url)});
                emit_result_ok(id, "true");
            } catch (...) {
                emit_result_error(id, "launch_failed");
            }
        } else {
            emit_result_error(id, "missing_url");
        }
    } else if (kind == "device_info") {
        emit_result_ok(id,
                       std::string("{\"platform\":\"windows\",\"toolkit\":\"winui3\",\"app_id\":") +
                           escape_json(CAULDRON_APP_ID) + ",\"version\":" +
                           escape_json(CAULDRON_APP_VERSION) + "}");
    } else {
        emit_result_error(id, "unsupported");
    }
}

}  // namespace cauldron
