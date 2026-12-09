#include <windows.h>
#include <winrt/Microsoft.UI.Dispatching.h>
#include <winrt/Microsoft.UI.Windowing.h>
#include <winrt/Microsoft.UI.Xaml.Controls.h>
#include <winrt/Microsoft.UI.Xaml.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Graphics.h>

#include <memory>
#include <mutex>
#include <vector>

#include "app_config.h"
#include "beam.hpp"
#include "cauldron_native.h"
#include "ui_store.hpp"

namespace {

namespace xaml = winrt::Microsoft::UI::Xaml;
namespace dispatching = winrt::Microsoft::UI::Dispatching;

struct WindowsHost {
    xaml::Window window{nullptr};
    dispatching::DispatcherQueue dispatcher{nullptr};
    cauldron::UiStore store;
    std::mutex lock;
};

WindowsHost &host() {
    static WindowsHost instance;
    return instance;
}

class CauldronApplication : public xaml::ApplicationT<CauldronApplication> {
  public:
    void OnLaunched(const xaml::LaunchActivatedEventArgs &) {
        auto &h = host();
        h.dispatcher = dispatching::DispatcherQueue::GetForCurrentThread();

        xaml::Window win;
        win.Title(CAULDRON_APP_NAME_W);

        if (auto app_window = win.AppWindow()) {
            app_window.Resize(
                winrt::Windows::Graphics::SizeInt32{CAULDRON_WINDOW_WIDTH, CAULDRON_WINDOW_HEIGHT});
        }

        win.SizeChanged([](const winrt::Windows::Foundation::IInspectable &,
                           const xaml::WindowSizeChangedEventArgs &args) {
            auto size = args.Size();
            cn_screen(static_cast<int>(size.Width), static_cast<int>(size.Height), 1.0f, 0.0f, 0.0f,
                      0.0f, 0.0f);
            cauldron::UiStore::send_window(size.Width, size.Height);
        });

        win.Activated([](const winrt::Windows::Foundation::IInspectable &,
                         const xaml::WindowActivatedEventArgs &args) {
            int state = args.WindowActivationState() == xaml::WindowActivationState::Deactivated
                            ? CN_LIFECYCLE_INACTIVE
                            : CN_LIFECYCLE_ACTIVE;
            cn_lifecycle(state);
        });

        h.window = win;
        win.Activate();

        cn_screen(CAULDRON_WINDOW_WIDTH, CAULDRON_WINDOW_HEIGHT, 1.0f, 0.0f, 0.0f, 0.0f, 0.0f);
        cn_lifecycle(CN_LIFECYCLE_ACTIVE);
        cauldron::start_beam_thread();
    }
};

}  // namespace

extern "C" {

void cn_platform_ui(const uint8_t *json, size_t size) {
    auto copy = std::make_shared<std::vector<uint8_t>>(json, json + size);
    auto &h = host();
    if (!h.dispatcher) return;
    h.dispatcher.TryEnqueue([copy]() {
        auto &state = host();
        state.store.apply_patch(copy->data(), copy->size());
        if (auto root = state.store.render_root(); root && state.window) {
            state.window.Content(root);
        }
    });
}

void cn_platform_request(const uint8_t *json, size_t size) {
    auto copy = std::make_shared<std::vector<uint8_t>>(json, json + size);
    auto &h = host();
    if (!h.dispatcher) return;
    h.dispatcher.TryEnqueue([copy]() {
        cauldron::UiStore::handle_request(copy->data(), copy->size());
    });
}

void cn_platform_present(const uint8_t *rgba, int width, int height) {
    (void)rgba;
    (void)width;
    (void)height;
}

void cn_platform_overlay(const uint8_t *packed, size_t size) {
    (void)packed;
    (void)size;
}

void cn_platform_quit(void) {
    auto &h = host();
    if (!h.dispatcher) return;
    h.dispatcher.TryEnqueue([]() {
        if (host().window) host().window.Close();
        xaml::Application::Current().Exit();
    });
}

void *cn_platform_gpu_surface(void) {
    return nullptr;
}

void cn_platform_hide_gpu_surface(void) {}

}  // extern "C"

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
    winrt::init_apartment(winrt::apartment_type::single_threaded);
    xaml::Application::Start([](auto &&) { winrt::make<CauldronApplication>(); });
    return 0;
}
