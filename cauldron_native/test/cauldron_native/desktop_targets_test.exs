defmodule CauldronNative.DesktopTargetsTest do
  use ExUnit.Case, async: true

  alias CauldronNative.Build.{App, Linux, Platform, Windows}
  alias Mix.Tasks.CauldronNative.Build, as: BuildTask

  @repo_root Path.expand("../..", __DIR__)

  defp sample_app(overrides \\ []) do
    struct!(
      %App{
        name: "Riddle Desktop",
        id: "ai.riddle.desktop",
        release: :riddle_gui,
        version: "1.2.3",
        native_ui?: true,
        url_schemes: ["riddle", "riddle-chat"],
        window: %{width: 1280, height: 820, min_width: 640, min_height: 480}
      },
      overrides
    )
  end

  defp temp_dir!(prefix) do
    unique = System.unique_integer([:positive, :monotonic])
    dir = Path.join(System.tmp_dir!(), "cauldron_native_#{prefix}_#{unique}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    dir
  end

  defp create_fake_release!(base, native_files) do
    release = Path.join(base, "release")
    File.mkdir_p!(Path.join(release, "releases"))
    File.write!(Path.join(release, "releases/start_args"), "-noshell\n-mode\nembedded\n")
    File.write!(Path.join(release, "releases/env"), "RIDDLE_ENV=$ROOT/data\n")

    for {rel_path, content} <- native_files do
      full = Path.join(release, rel_path)
      File.mkdir_p!(Path.dirname(full))
      File.write!(full, content)
    end

    release
  end

  defp create_fake_linked!(base) do
    objs = Path.join(base, "fake_objs")
    File.mkdir_p!(objs)
    driver_tab = Path.join(objs, "driver_tab.o")
    libbeam = Path.join(objs, "libbeam.a")
    File.write!(driver_tab, "obj")
    File.write!(libbeam, "archive")
    %{objects: [driver_tab], archives: [libbeam], ldflags: ["-lz"]}
  end

  describe "Platform desktop descriptors" do
    test "names/0 includes linux and windows alongside Apple and Android targets" do
      names = Platform.names()
      assert :linux in names
      assert :windows in names
      assert :macos in names
      assert :ios in names
      assert :android in names
    end

    test "fetch!(:linux) configures host-arch-aware x86_64 and arm64 descriptors with JIT" do
      linux_x64 = Platform.fetch!(:linux, arch: :x86_64)
      linux_arm64 = Platform.fetch!(:linux, arch: :arm64)
      linux_host = Platform.fetch!(:linux)

      assert linux_x64.name == :linux
      assert linux_x64.os == :linux
      assert linux_x64.arch == :x86_64
      assert linux_x64.otp_host == "x86_64-unknown-linux-gnu"
      assert linux_x64.target == "x86_64-linux-gnu"
      assert linux_x64.jit? == true
      assert linux_x64.sdk == nil
      assert String.contains?(linux_x64.cflags, "-fPIC")
      assert String.contains?(linux_x64.ldflags, "$ORIGIN/lib")
      refute Platform.apple?(linux_x64)
      assert Platform.desktop?(linux_x64)
      assert Platform.dynamic_nifs?(linux_x64)
      refute Platform.simulator?(linux_x64)

      assert linux_arm64.arch == :arm64
      assert linux_arm64.otp_host == "aarch64-unknown-linux-gnu"
      assert linux_arm64.target == "aarch64-linux-gnu"
      assert linux_arm64.jit? == true

      assert linux_host.arch in [:x86_64, :arm64]
      assert Platform.minimum(:linux) == "gtk4-4.12"
    end

    test "fetch!(:windows) configures x86_64 and arm64 MSVC/WinUI 3 descriptors with JIT" do
      win_x64 = Platform.fetch!(:windows, arch: :x86_64)
      win_arm64 = Platform.fetch!(:windows, arch: :arm64)

      assert win_x64.name == :windows
      assert win_x64.os == :windows
      assert win_x64.arch == :x86_64
      assert win_x64.otp_host == "x86_64-pc-windows-msvc"
      assert win_x64.target == "x86_64-pc-windows-msvc"
      assert win_x64.cc == "cl.exe"
      assert win_x64.cxx == "cl.exe"
      assert win_x64.ar == "lib.exe"
      assert win_x64.jit? == true
      assert win_x64.sdk == nil
      assert String.contains?(win_x64.cflags, "/DCAULDRON_WINUI3=1")
      assert String.contains?(win_x64.ldflags, "/DELAYLOAD:nvcuda.dll")
      refute Platform.apple?(win_x64)
      assert Platform.desktop?(win_x64)
      assert Platform.dynamic_nifs?(win_x64)

      assert win_arm64.arch == :arm64
      assert win_arm64.otp_host == "aarch64-pc-windows-msvc"
      assert win_arm64.target == "arm64-pc-windows-msvc"
      assert Platform.minimum(:windows) == "10.0.19041.0"
    end

    test "host_arch/1 and parse_arch/1 normalize architecture strings cleanly" do
      assert Platform.host_arch("aarch64-apple-darwin24.0.0") == :arm64
      assert Platform.host_arch("arm64-pc-windows-msvc") == :arm64
      assert Platform.host_arch("x86_64-pc-linux-gnu") == :x86_64
      assert Platform.host_arch("win64") == :x86_64

      assert Platform.parse_arch("x86_64") == {:ok, :x86_64}
      assert Platform.parse_arch("amd64") == {:ok, :x86_64}
      assert Platform.parse_arch("x64") == {:ok, :x86_64}
      assert Platform.parse_arch("arm64") == {:ok, :arm64}
      assert Platform.parse_arch("aarch64") == {:ok, :arm64}
      assert Platform.parse_arch("riscv64") == {:error, :invalid_arch}

      assert_raise Mix.Error, ~r/Unsupported architecture/, fn ->
        Platform.fetch!(:linux, arch: :mips)
      end
    end

    test "existing Apple platform descriptors remain unchanged" do
      macos = Platform.fetch!(:macos)
      ios = Platform.fetch!(:ios)
      ios_sim = Platform.fetch!(:ios_simulator)

      assert macos.os == :macos
      assert macos.sdk == "macosx"
      assert macos.jit? == true
      assert Platform.apple?(macos)
      assert Platform.desktop?(macos)

      assert ios.os == :ios
      assert ios.jit? == false
      refute Platform.desktop?(ios)
      refute Platform.dynamic_nifs?(ios)

      assert Platform.simulator?(ios_sim)
    end
  end

  describe "Linux GTK4 + Libadwaita build layout" do
    test "project!/6 generates GTK4 sources, cauldron_native.h, Makefile, desktop entry, and stages .so NIFs" do
      base = temp_dir!("linux")
      app = sample_app()
      platform = Platform.fetch!(:linux, arch: :x86_64)

      release =
        create_fake_release!(base, [
          {"lib/riddle_engine-0.1.0/priv/libriddle_engine.so", "elf-so"},
          {"lib/riddle_engine-0.1.0/priv/libcuda_helper.so.1", "elf-so-1"}
        ])

      linked = create_fake_linked!(base)
      folder = Path.join(base, "linux_project")

      assert Linux.project!(app, platform, @repo_root, folder, release, linked) == folder

      for file <- Linux.shell_sources() ++ ["cauldron_native.h"] do
        assert File.regular?(Path.join([folder, "src", file]))
      end

      assert File.regular?(Path.join(folder, "otp/releases/start_args"))
      assert File.regular?(Path.join(folder, "lib/libriddle_engine.so"))
      assert File.regular?(Path.join(folder, "lib/libcuda_helper.so.1"))

      config_h = File.read!(Path.join(folder, "config/app_config.h"))
      assert String.contains?(config_h, ~s(#define CAULDRON_APP_NAME "Riddle Desktop"))
      assert String.contains?(config_h, ~s(#define CAULDRON_APP_ID "ai.riddle.desktop"))
      assert String.contains?(config_h, "#define CAULDRON_WINDOW_WIDTH 1280")
      assert String.contains?(config_h, "#define CAULDRON_WINDOW_MIN_HEIGHT 480")
      assert String.contains?(config_h, "#define CAULDRON_NATIVE_UI 1")

      desktop = File.read!(Path.join(folder, "share/applications/ai.riddle.desktop.desktop"))
      assert String.contains?(desktop, "Name=Riddle Desktop")
      assert String.contains?(desktop, "StartupWMClass=ai.riddle.desktop")

      assert String.contains?(
               desktop,
               "MimeType=x-scheme-handler/riddle;x-scheme-handler/riddle-chat;"
             )

      makefile = File.read!(Path.join(folder, "Makefile"))
      assert String.contains?(makefile, "gtk4 libadwaita-1")
      assert String.contains?(makefile, "pkg-config")
      assert String.contains?(makefile, "$$ORIGIN/lib")
      assert String.contains?(makefile, "-lpthread -ldl -lm")
      assert String.contains?(makefile, "-lz")
      assert String.contains?(makefile, "dist/riddle_gui")
    end

    test "compiler_flags/1, linker_flags/2, and dynamic_libraries/1 reflect Linux build settings" do
      base = temp_dir!("linux_flags")
      platform = Platform.fetch!(:linux, arch: :arm64)

      release =
        create_fake_release!(base, [
          {"lib/demo-0.1.0/priv/demo_nif.so", "so"},
          {"lib/demo-0.1.0/priv/README.txt", "txt"}
        ])

      assert ["-std=c11", "-Wall", "-Wextra", "-Isrc", "-Iconfig" | _] =
               Linux.compiler_flags(platform)

      ldflags = Linux.linker_flags(platform, ["-lcuda"])
      assert "-rdynamic" in ldflags
      assert "-lcuda" in ldflags
      assert "-lpthread" in ldflags

      found = Linux.dynamic_libraries(release)
      assert Enum.map(found, &Path.basename/1) == ["demo_nif.so"]
    end
  end

  describe "Windows WinUI 3 C++/WinRT build layout" do
    test "project!/6 generates C++/WinRT sources, CMakeLists.txt, AppxManifest.xml, and stages .dll NIFs" do
      base = temp_dir!("windows")
      app = sample_app()
      platform = Platform.fetch!(:windows, arch: :x86_64)

      release =
        create_fake_release!(base, [
          {"lib/riddle_engine-0.1.0/priv/riddle_engine.dll", "pe-dll"},
          {"lib/riddle_engine-0.1.0/priv/cudart64_12.dll", "cuda-dll"}
        ])

      linked = create_fake_linked!(base)
      folder = Path.join(base, "windows_project")

      assert Windows.project!(app, platform, @repo_root, folder, release, linked) == folder

      for file <- Windows.shell_sources() ++ ["cauldron_native.h"] do
        assert File.regular?(Path.join([folder, "src", file]))
      end

      assert File.regular?(Path.join(folder, "otp/releases/start_args"))
      assert File.regular?(Path.join(folder, "dlls/riddle_engine.dll"))
      assert File.regular?(Path.join(folder, "dlls/cudart64_12.dll"))

      config_h = File.read!(Path.join(folder, "config/app_config.h"))
      assert String.contains?(config_h, ~s(#define CAULDRON_APP_NAME_W L"Riddle Desktop"))
      assert String.contains?(config_h, ~s(#define CAULDRON_APP_ID_W L"ai.riddle.desktop"))
      assert String.contains?(config_h, "#define CAULDRON_WINDOW_HEIGHT 820")

      manifest = File.read!(Path.join(folder, "AppxManifest.xml"))
      assert String.contains?(manifest, ~s(Name="ai.riddle.desktop"))
      assert String.contains?(manifest, ~s(Version="1.2.3.0"))
      assert String.contains?(manifest, ~s(ProcessorArchitecture="x64"))
      assert String.contains?(manifest, ~s(Executable="riddle_gui.exe"))
      assert String.contains?(manifest, ~s(<uap:Protocol Name="riddle" />))
      assert String.contains?(manifest, ~s(<uap:Protocol Name="riddle-chat" />))

      cmake = File.read!(Path.join(folder, "CMakeLists.txt"))
      assert String.contains?(cmake, "set(CMAKE_CXX_STANDARD 20)")
      assert String.contains?(cmake, "Microsoft.WindowsAppSDK")
      assert String.contains?(cmake, "/DELAYLOAD:nvcuda.dll")
      assert String.contains?(cmake, "/DCAULDRON_WINUI3=1")
      assert String.contains?(cmake, "cudart64_*.dll")
      assert String.contains?(cmake, "copy_directory")
    end

    test "architecture, version, and CUDA DLL helpers handle arm64 and x86_64" do
      win_x64 = Platform.fetch!(:windows, arch: :x86_64)
      win_arm64 = Platform.fetch!(:windows, arch: :arm64)
      app = sample_app()

      assert Windows.cmake_arch(win_x64) == "x64"
      assert Windows.cmake_arch(win_arm64) == "ARM64"
      assert Windows.appx_arch(win_arm64) == "arm64"
      assert Windows.windows_version("2.4.9") == "2.4.9.0"
      assert "cublas64_*.dll" in Windows.cuda_dll_patterns()

      manifest_arm64 = Windows.appx_manifest(app, win_arm64)
      assert String.contains?(manifest_arm64, ~s(ProcessorArchitecture="arm64"))

      cflags = Windows.compiler_flags(win_x64)
      assert "/std:c++20" in cflags
      assert "/DCAULDRON_WINUI3=1" in cflags
    end
  end

  describe "Mix.Tasks.CauldronNative.Build CLI target parsing" do
    test "accepts linux and windows targets with optional --arch and flags" do
      assert {:linux, [run: true]} == BuildTask.parse_args!(["linux", "--run"])

      assert {:linux, [arch: :arm64, log: true]} ==
               BuildTask.parse_args!(["linux", "--arch", "arm64", "--log"])

      assert {:windows, [arch: :x86_64, release: true]} ==
               BuildTask.parse_args!(["windows", "--arch", "x86_64", "--release"])

      assert {:macos, [install: true]} == BuildTask.parse_args!(["macos", "--install"])
    end

    test "rejects unsupported targets, invalid --arch, and conflicting flags" do
      assert_raise Mix.Error, ~r/Usage: mix cauldron_native.build/, fn ->
        BuildTask.parse_args!(["freebsd"])
      end

      assert_raise Mix.Error, ~r/Unsupported --arch/, fn ->
        BuildTask.parse_args!(["linux", "--arch", "sparc"])
      end

      assert_raise Mix.Error, ~r/--simulator is for iOS and tvOS/, fn ->
        BuildTask.parse_args!(["linux", "--simulator"])
      end

      assert_raise Mix.Error, ~r/--simulator is for iOS and tvOS/, fn ->
        BuildTask.parse_args!(["windows", "--simulator"])
      end

      assert_raise Mix.Error, ~r/--release makes a build for the store/, fn ->
        BuildTask.parse_args!(["windows", "--release", "--install"])
      end
    end
  end
end
