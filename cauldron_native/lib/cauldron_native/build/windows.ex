defmodule CauldronNative.Build.Windows do
  @moduledoc """
  The Windows desktop app: a WinUI 3 (Windows App SDK) C++/WinRT host shell generated as
  a CMake project under the build folder, compiled against `cauldron_native.h`, linked
  with the OTP emulator and static NIFs, and bundled alongside the OTP release and its
  dynamic `.dll` NIFs (including CUDA runtime/cuBLAS/cuDNN DLLs for GPU engines such as
  `RiddleEngine`).

  The generated project contains:

    * `src/` — the WinUI 3 C++/WinRT host shell (`native/windows/src`) and
      `cauldron_native.h`
    * `config/app_config.h` — compile-time app title, package/AppUserModelID, version,
      and initial/minimum window dimensions
    * `libs/` — static libraries and object files linked into the desktop executable
    * `otp/` — the assembled OTP release with dynamic `.dll` NIFs kept intact
    * `dlls/` — staged dynamic `.dll` NIFs and CUDA DLLs copied beside the `.exe`
    * `AppxManifest.xml` — Windows App SDK / MSIX package manifest
    * `CMakeLists.txt` — C++20 CMake project targeting MSVC and Windows App SDK
  """

  alias CauldronNative.Build.{App, Platform, Shell}

  @shell_sources ~w(cn_json.hpp cn_json.cpp beam.hpp beam.cpp ui_store.hpp ui_store.cpp main.cpp)
  @cuda_dll_patterns ~w(
    cudart64_*.dll
    cublas64_*.dll
    cublasLt64_*.dll
    cudnn*.dll
    cufft64_*.dll
    curand64_*.dll
    cusparse64_*.dll
    cusolver64_*.dll
    nvrtc64_*.dll
  )

  @type linked :: %{objects: [String.t()], archives: [String.t()], ldflags: [String.t()]}

  @doc "The list of C++/WinRT source and header files copied from `native/windows/src`."
  @spec shell_sources() :: [String.t()]
  def shell_sources, do: @shell_sources

  @doc "Glob patterns for CUDA runtime and math DLLs staged beside the Windows executable."
  @spec cuda_dll_patterns() :: [String.t()]
  def cuda_dll_patterns, do: @cuda_dll_patterns

  @doc """
  Generates the Windows WinUI 3 CMake project for `app` on `platform` into `folder`,
  bundling the shell from `source`, the OTP `release`, and `linked` static libraries;
  returns `folder`.
  """
  @spec project!(App.t(), Platform.t(), String.t(), String.t(), String.t(), linked()) ::
          String.t()
  def project!(app, %Platform{os: :windows} = platform, source, folder, release, linked) do
    File.rm_rf!(folder)
    sources = Path.join(folder, "src")
    config = Path.join(folder, "config")
    libraries = Path.join(folder, "libs")
    staged_dlls = Path.join(folder, "dlls")

    for dir <- [sources, config, libraries, staged_dlls], do: File.mkdir_p!(dir)

    copy_shell_sources!(source, sources)

    linked_names =
      for path <- linked.objects ++ linked.archives do
        name = unique_name(path)
        File.cp!(path, Path.join(libraries, name))
        name
      end

    otp_dir = Path.join(folder, "otp")
    File.cp_r!(release, otp_dir)
    stage_dynamic_libraries!(otp_dir, staged_dlls)

    File.write!(Path.join(config, "app_config.h"), app_config_header(app))
    File.write!(Path.join(folder, "AppxManifest.xml"), appx_manifest(app, platform))

    File.write!(
      Path.join(folder, "CMakeLists.txt"),
      cmake_lists(app, platform, linked_names, linked.ldflags, source)
    )

    folder
  end

  @doc "Configures and builds the WinUI 3 CMake project in `folder`; returns the `.exe` path."
  @spec build!(String.t(), App.t(), Platform.t(), String.t()) :: String.t()
  def build!(folder, app, %Platform{os: :windows} = platform, log) do
    cmake = System.find_executable("cmake") || "cmake"

    Shell.run!(
      cmake,
      ["-S", ".", "-B", "build", "-A", cmake_arch(platform)],
      cd: folder,
      log: log
    )

    Shell.run!(
      cmake,
      ["--build", "build", "--config", "Release", "--parallel", Shell.jobs()],
      cd: folder,
      log: log
    )

    executable_path(folder, app)
  end

  @doc "Packages the compiled Windows Release directory into a distributable `.zip` archive."
  @spec archive!(String.t(), App.t(), Platform.t(), String.t()) :: String.t()
  def archive!(folder, app, %Platform{os: :windows} = platform, log) do
    _ = build!(folder, app, platform, log)
    dist = dist_dir(folder)

    archive =
      Path.join(folder, "#{executable_name(app)}-#{app.version}-windows-#{platform.arch}.zip")

    File.rm_rf!(archive)

    files =
      dist
      |> Path.join("**")
      |> Path.wildcard(match_dot: true)
      |> Enum.reject(&File.dir?/1)
      |> Enum.map(&(&1 |> Path.relative_to(dist) |> String.to_charlist()))

    {:ok, _} = :zip.create(String.to_charlist(archive), files, cwd: String.to_charlist(dist))
    archive
  end

  @doc "Copies the built Windows Release directory into `%LOCALAPPDATA%\\Programs\\<app.name>`."
  @spec install!(String.t(), App.t()) :: String.t()
  def install!(folder, app) do
    base = System.get_env("LOCALAPPDATA") || Path.join(System.user_home!(), "AppData/Local")
    target = Path.join([base, "Programs", app.name])
    File.mkdir_p!(Path.dirname(target))
    File.rm_rf!(target)
    File.cp_r!(dist_dir(folder), target)
    target
  end

  @doc "Starts the built Windows executable, streaming its output until it exits."
  @spec run!(String.t()) :: :ok
  def run!(executable) do
    {_, _status} =
      System.cmd(executable, [], into: IO.stream(:stdio, :line), stderr_to_stdout: true)

    :ok
  end

  @doc "The CMake Release output directory inside `folder`."
  @spec dist_dir(String.t()) :: String.t()
  def dist_dir(folder), do: Path.join([folder, "build", "Release"])

  @doc "The compiled `.exe` path inside `folder`."
  @spec executable_path(String.t(), App.t()) :: String.t()
  def executable_path(folder, app), do: Path.join(dist_dir(folder), "#{executable_name(app)}.exe")

  @doc ~s[Returns the CMake `-A` architecture name (`"x64"` or `"ARM64"`) for `platform`.]
  @spec cmake_arch(Platform.t()) :: String.t()
  def cmake_arch(%Platform{os: :windows, arch: :arm64}), do: "ARM64"
  def cmake_arch(%Platform{os: :windows}), do: "x64"

  @doc ~s[Returns the AppxManifest processor architecture (`"x64"` or `"arm64"`).]
  @spec appx_arch(Platform.t()) :: String.t()
  def appx_arch(%Platform{os: :windows, arch: :arm64}), do: "arm64"
  def appx_arch(%Platform{os: :windows}), do: "x64"

  @doc "Converts a semver `version` string into a 4-part Windows manifest version."
  @spec windows_version(String.t()) :: String.t()
  def windows_version(version) do
    %Version{major: major, minor: minor, patch: patch} = Version.parse!(version)
    "#{major}.#{minor}.#{patch}.0"
  end

  @doc "Returns the Windows executable basename (without `.exe`) for `app`."
  @spec executable_name(App.t()) :: String.t()
  def executable_name(%App{release: release}) when is_atom(release) do
    release
    |> Atom.to_string()
    |> sanitize_executable()
  end

  def executable_name(%App{name: name}), do: sanitize_executable(name)

  @doc "Finds all dynamic `.dll` NIF and CUDA libraries inside `release_folder`."
  @spec dynamic_libraries(String.t()) :: [String.t()]
  def dynamic_libraries(release_folder) do
    nif_dlls = Path.wildcard(Path.join(release_folder, "lib/*/priv/**/*.dll"))
    root_dlls = Path.wildcard(Path.join(release_folder, "*.dll"))

    (nif_dlls ++ root_dlls)
    |> Enum.filter(&File.regular?/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  @doc "Returns MSVC compiler flags for building the WinUI 3 shell on `platform`."
  @spec compiler_flags(Platform.t()) :: [String.t()]
  def compiler_flags(%Platform{os: :windows, cflags: cflags}) do
    ["/std:c++20", "/Zc:__cplusplus", "/W4", "/bigobj"] ++ String.split(cflags)
  end

  @doc "Returns MSVC linker flags for linking the WinUI 3 shell on `platform`."
  @spec linker_flags(Platform.t(), [String.t()]) :: [String.t()]
  def linker_flags(%Platform{os: :windows, ldflags: base_ldflags}, extra_ldflags \\ []) do
    base = if is_binary(base_ldflags), do: String.split(base_ldflags), else: []
    base ++ extra_ldflags
  end

  @doc "Renders `config/app_config.h` for `app`."
  @spec app_config_header(App.t()) :: String.t()
  def app_config_header(%App{} = app) do
    """
    #ifndef CAULDRON_APP_CONFIG_H
    #define CAULDRON_APP_CONFIG_H

    #define CAULDRON_APP_NAME "#{c_escape(app.name)}"
    #define CAULDRON_APP_NAME_W L"#{c_escape(app.name)}"
    #define CAULDRON_APP_ID "#{c_escape(app.id)}"
    #define CAULDRON_APP_ID_W L"#{c_escape(app.id)}"
    #define CAULDRON_APP_VERSION "#{c_escape(app.version)}"
    #define CAULDRON_WINDOW_WIDTH #{trunc(app.window.width)}
    #define CAULDRON_WINDOW_HEIGHT #{trunc(app.window.height)}
    #define CAULDRON_WINDOW_MIN_WIDTH #{trunc(app.window.min_width)}
    #define CAULDRON_WINDOW_MIN_HEIGHT #{trunc(app.window.min_height)}
    #define CAULDRON_NATIVE_UI #{if(app.native_ui?, do: 1, else: 0)}

    #endif
    """
  end

  @doc "Renders `AppxManifest.xml` for `app` targeting `platform`."
  @spec appx_manifest(App.t(), Platform.t()) :: String.t()
  def appx_manifest(%App{} = app, %Platform{os: :windows} = platform) do
    exe = executable_name(app) <> ".exe"
    protocols = protocol_extensions(app.url_schemes)

    """
    <?xml version="1.0" encoding="utf-8"?>
    <Package
      xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
      xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10"
      xmlns:rescap="http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities"
      IgnorableNamespaces="uap rescap">
      <Identity
        Name="#{xml_escape(app.id)}"
        Publisher="CN=#{xml_escape(app.id)}"
        Version="#{windows_version(app.version)}"
        ProcessorArchitecture="#{appx_arch(platform)}" />
      <Properties>
        <DisplayName>#{xml_escape(app.name)}</DisplayName>
        <PublisherDisplayName>#{xml_escape(app.name)}</PublisherDisplayName>
        <Logo>Assets\\StoreLogo.png</Logo>
      </Properties>
      <Dependencies>
        <TargetDeviceFamily
          Name="Windows.Desktop"
          MinVersion="#{Platform.minimum(:windows)}"
          MaxVersionTested="10.0.26100.0" />
      </Dependencies>
      <Applications>
        <Application Id="App" Executable="#{xml_escape(exe)}" EntryPoint="Windows.FullTrustApplication">
          <uap:VisualElements
            DisplayName="#{xml_escape(app.name)}"
            Description="#{xml_escape(app.name)}"
            BackgroundColor="transparent"
            Square150x150Logo="Assets\\Square150x150Logo.png"
            Square44x44Logo="Assets\\Square44x44Logo.png" />#{protocols}
        </Application>
      </Applications>
      <Capabilities>
        <rescap:Capability Name="runFullTrust" />
      </Capabilities>
    </Package>
    """
  end

  @doc "Renders `CMakeLists.txt` for `app` targeting `platform`."
  @spec cmake_lists(App.t(), Platform.t(), [String.t()], [String.t()], String.t() | nil) ::
          String.t()
  def cmake_lists(app, %Platform{os: :windows} = platform, linked_names, ldflags, source \\ nil) do
    template = load_cmake_template(source)
    cpp_files = Enum.filter(@shell_sources, &String.ends_with?(&1, ".cpp"))
    src_list = Enum.map_join(cpp_files, "\n  ", &Path.join("src", &1))
    lib_list = Enum.map_join(linked_names, "\n  ", &("${CMAKE_CURRENT_SOURCE_DIR}/libs/" <> &1))

    values = %{
      "target_name" => executable_name(app),
      "app_version" => app.version,
      "windows_min_version" => Platform.minimum(:windows),
      "sources" => src_list,
      "linked" => lib_list,
      "compile_options" => Enum.join(compiler_flags(platform), " "),
      "link_options" => Enum.join(linker_flags(platform, ldflags), " "),
      "cuda_patterns" => Enum.join(@cuda_dll_patterns, ";")
    }

    Enum.reduce(values, template, fn {key, value}, acc ->
      String.replace(acc, "{{#{key}}}", value)
    end)
  end

  defp load_cmake_template(nil), do: default_cmake_template()

  defp load_cmake_template(source) do
    path = Path.join(source, "native/windows/CMakeLists.txt.in")
    if File.regular?(path), do: File.read!(path), else: default_cmake_template()
  end

  defp default_cmake_template do
    """
    cmake_minimum_required(VERSION 3.24)
    project({{target_name}} VERSION {{app_version}} LANGUAGES CXX)

    set(CMAKE_CXX_STANDARD 20)
    set(CMAKE_CXX_STANDARD_REQUIRED ON)
    set(CMAKE_SYSTEM_VERSION {{windows_min_version}})

    add_executable({{target_name}} WIN32
      {{sources}}
    )

    target_include_directories({{target_name}} PRIVATE
      ${CMAKE_CURRENT_SOURCE_DIR}/src
      ${CMAKE_CURRENT_SOURCE_DIR}/config
    )

    target_compile_options({{target_name}} PRIVATE {{compile_options}})
    target_link_options({{target_name}} PRIVATE {{link_options}})

    set(CAULDRON_LINKED_LIBS
      {{linked}}
    )

    target_link_libraries({{target_name}} PRIVATE
      ${CAULDRON_LINKED_LIBS}
      windowsapp
      ole32
      shell32
      user32
      delayimp
      ws2_32
      bcrypt
      crypt32
      iphlpapi
    )

    find_package(Microsoft.WindowsAppSDK CONFIG QUIET)
    if(Microsoft.WindowsAppSDK_FOUND)
      target_link_libraries({{target_name}} PRIVATE Microsoft::WindowsAppSDK)
    endif()

    set(CAULDRON_CUDA_DLL_PATTERNS "{{cuda_patterns}}")

    add_custom_command(TARGET {{target_name}} POST_BUILD
      COMMAND ${CMAKE_COMMAND} -E copy_directory
        ${CMAKE_CURRENT_SOURCE_DIR}/otp
        $<TARGET_FILE_DIR:{{target_name}}>/otp
      COMMAND ${CMAKE_COMMAND} -E copy_directory
        ${CMAKE_CURRENT_SOURCE_DIR}/dlls
        $<TARGET_FILE_DIR:{{target_name}}>/dlls
    )
    """
  end

  defp protocol_extensions([]), do: ""

  defp protocol_extensions(schemes) do
    entries =
      Enum.map_join(schemes, "\n", fn scheme ->
        """
                <uap:Extension Category="windows.protocol">
                  <uap:Protocol Name="#{xml_escape(scheme)}" />
                </uap:Extension>
        """
        |> String.trim_trailing()
      end)

    """

          <Extensions>
    #{entries}
          </Extensions>
    """
    |> String.trim_trailing()
  end

  defp copy_shell_sources!(source, destination) do
    native_src = Path.join(source, "native/windows/src")

    for file <- @shell_sources do
      File.cp!(Path.join(native_src, file), Path.join(destination, file))
    end

    File.cp!(
      Path.join(source, "c_src/cauldron_native.h"),
      Path.join(destination, "cauldron_native.h")
    )
  end

  defp stage_dynamic_libraries!(otp_dir, staged_dlls) do
    for path <- dynamic_libraries(otp_dir) do
      target = Path.join(staged_dlls, Path.basename(path))
      unless File.exists?(target), do: File.cp!(path, target)
    end
  end

  defp unique_name(path) do
    digest = :crypto.hash(:md5, path)
    hash = digest |> Base.encode16(case: :lower) |> binary_part(0, 6)
    ext = Path.extname(path)
    Path.basename(path, ext) <> "_" <> hash <> ext
  end

  defp sanitize_executable(text) do
    text
    |> String.replace(~r/[^A-Za-z0-9_-]+/, "_")
    |> String.trim("_")
  end

  defp c_escape(text) do
    text
    |> String.replace("\\", "\\\\")
    |> String.replace("\"", "\\\"")
    |> String.replace("\n", "\\n")
  end

  defp xml_escape(text) do
    text
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
  end
end
