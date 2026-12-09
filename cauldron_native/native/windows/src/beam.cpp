#include "beam.hpp"

#include <windows.h>

#include <atomic>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>

#include "app_config.h"

extern "C" void erl_start(int argc, char **argv);

namespace cauldron {

namespace {

namespace fs = std::filesystem;

std::string to_utf8(const std::wstring &wide) {
    if (wide.empty()) return {};
    int needed = WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
                                     nullptr, 0, nullptr, nullptr);
    std::string out(static_cast<size_t>(needed), '\0');
    WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), out.data(), needed,
                        nullptr, nullptr);
    return out;
}

std::wstring to_wide(const std::string &utf8) {
    if (utf8.empty()) return {};
    int needed = MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                                     nullptr, 0);
    std::wstring out(static_cast<size_t>(needed), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), out.data(), needed);
    return out;
}

void set_env_utf8(const std::string &name, const std::string &value) {
    SetEnvironmentVariableW(to_wide(name).c_str(), to_wide(value).c_str());
}

std::string replace_all(std::string text, const std::string &from, const std::string &to) {
    size_t pos = 0;
    while ((pos = text.find(from, pos)) != std::string::npos) {
        text.replace(pos, from.size(), to);
        pos += to.size();
    }
    return text;
}

fs::path executable_directory() {
    wchar_t buf[MAX_PATH];
    DWORD len = GetModuleFileNameW(nullptr, buf, MAX_PATH);
    return fs::path(std::wstring(buf, len)).parent_path();
}

fs::path app_data_directory() {
    wchar_t local_app[MAX_PATH];
    DWORD len = GetEnvironmentVariableW(L"LOCALAPPDATA", local_app, MAX_PATH);
    fs::path base = len > 0 ? fs::path(std::wstring(local_app, len)) : fs::temp_directory_path();
    fs::path dir = base / CAULDRON_APP_ID_W;
    std::error_code ec;
    fs::create_directories(dir, ec);
    return dir;
}

void configure_dll_search_paths(const fs::path &exe_dir, const fs::path &otp_root) {
    SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_DEFAULT_DIRS | LOAD_LIBRARY_SEARCH_USER_DIRS);
    AddDllDirectory(exe_dir.c_str());

    fs::path staged_dlls = exe_dir / L"dlls";
    if (fs::is_directory(staged_dlls)) {
        AddDllDirectory(staged_dlls.c_str());
    }

    fs::path otp_lib = otp_root / L"lib";
    std::error_code ec;
    if (fs::is_directory(otp_lib, ec)) {
        for (const auto &entry : fs::directory_iterator(otp_lib, ec)) {
            fs::path priv = entry.path() / L"priv";
            if (fs::is_directory(priv, ec)) {
                AddDllDirectory(priv.c_str());
            }
        }
    }

    wchar_t cuda_path[MAX_PATH];
    if (GetEnvironmentVariableW(L"CUDA_PATH", cuda_path, MAX_PATH) > 0) {
        fs::path cuda_bin = fs::path(cuda_path) / L"bin";
        if (fs::is_directory(cuda_bin, ec)) {
            AddDllDirectory(cuda_bin.c_str());
        }
    }
}

void load_release_env(const fs::path &otp_root, const std::string &root_utf8,
                      const std::string &data_utf8) {
    std::ifstream in(otp_root / L"releases" / L"env");
    std::string line;
    while (std::getline(in, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        size_t eq = line.find('=');
        if (eq == std::string::npos) continue;
        std::string key = line.substr(0, eq);
        std::string val = line.substr(eq + 1);
        val = replace_all(val, "$ROOT", root_utf8);
        val = replace_all(val, "$HOME", data_utf8);
        set_env_utf8(key, val);
    }
}

struct BeamLaunch {
    std::vector<std::string> storage;
    std::vector<char *> argv;
};

DWORD WINAPI beam_thread_proc(LPVOID param) {
    auto *launch = static_cast<BeamLaunch *>(param);
    if (launch) {
        erl_start(static_cast<int>(launch->argv.size() - 1), launch->argv.data());
        delete launch;
    }
    return 0;
}

}  // namespace

void start_beam_thread() {
    static std::atomic<bool> started{false};
    if (started.exchange(true)) return;

    fs::path exe_dir = executable_directory();
    fs::path otp_root = exe_dir / L"otp";
    fs::path data_dir = app_data_directory();

    configure_dll_search_paths(exe_dir, otp_root);

    std::string root_utf8 = to_utf8(otp_root.wstring());
    std::string data_utf8 = to_utf8(data_dir.wstring());
    std::string bin_utf8 = to_utf8((otp_root / L"bin").wstring());

    set_env_utf8("HOME", data_utf8);
    set_env_utf8("CAULDRON_NATIVE_DATA", data_utf8);
    set_env_utf8("ROOTDIR", root_utf8);
    set_env_utf8("BINDIR", bin_utf8);
    set_env_utf8("EMU", "beam");
    set_env_utf8("PROGNAME", "erl");
    set_env_utf8("ERL_CRASH_DUMP_SECONDS", "0");

    load_release_env(otp_root, root_utf8, data_utf8);

    auto *launch = new BeamLaunch();
    launch->storage.emplace_back("beam");

    std::ifstream args_file(otp_root / L"releases" / L"start_args");
    std::string line;
    while (std::getline(args_file, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line.empty()) continue;
        line = replace_all(line, "$ROOT", root_utf8);
        line = replace_all(line, "$HOME", data_utf8);
        launch->storage.push_back(std::move(line));
    }

    for (auto &item : launch->storage) {
        launch->argv.push_back(item.data());
    }
    launch->argv.push_back(nullptr);

    HANDLE thread = CreateThread(nullptr, 16 * 1024 * 1024, beam_thread_proc, launch, 0, nullptr);
    if (thread) {
        CloseHandle(thread);
    } else {
        delete launch;
    }
}

}  // namespace cauldron
