defmodule CauldronNative.Build.Platform do
  @moduledoc """
  The platforms an app is built for, each as the compilers and flags that target it:

    * `:ios` — arm64 iPhones and iPads, iOS 18 and later
    * `:ios_simulator` — the iOS Simulator on an Apple silicon Mac
    * `:tvos` — Apple TV, tvOS 18 and later
    * `:tvos_simulator` — the tvOS Simulator on an Apple silicon Mac
    * `:macos` — Apple silicon Macs, macOS 15 and later
    * `:android` — arm64-v8a phones and tablets, API 33 and later, through the Android NDK
    * `:linux` — x86_64 or arm64 Linux desktop with GTK4 and Libadwaita
    * `:windows` — x86_64 or arm64 Windows 10/11 desktop with WinUI 3 (Windows App SDK)

  The Apple platforms compile through Xcode's `xcrun` with the platform's SDK (`:sdk`)
  and clang target (`:target`). `:os` is the system the code runs on, the same for a
  device and its simulator; `:jit?` is whether the BEAM has its JIT, which iOS and tvOS
  forbid.

  The NDK is found under `ANDROID_NDK_HOME`, or the newest under `ANDROID_HOME/ndk`
  (`ANDROID_HOME` defaulting to `~/Library/Android/sdk`).

  Desktop targets (`:linux`, `:windows`) detect the host architecture automatically
  (`:x86_64` or `:arm64`) and accept an explicit `arch:` override in `fetch!/2`.
  """

  alias CauldronNative.Build.Shell

  @enforce_keys [:name, :os, :otp_host, :cc, :cxx, :ar, :ranlib, :cflags, :jit?]
  defstruct @enforce_keys ++ [sdk: nil, target: nil, ndk: nil, arch: nil, ldflags: nil]

  @type name ::
          :ios
          | :ios_simulator
          | :tvos
          | :tvos_simulator
          | :macos
          | :android
          | :linux
          | :windows
  @type os :: :ios | :tvos | :macos | :android | :linux | :windows
  @type arch :: :x86_64 | :arm64
  @type t :: %__MODULE__{
          name: name(),
          os: os(),
          sdk: String.t() | nil,
          target: String.t() | nil,
          otp_host: String.t(),
          cc: String.t(),
          cxx: String.t(),
          ar: String.t(),
          ranlib: String.t(),
          cflags: String.t(),
          ldflags: String.t() | nil,
          jit?: boolean(),
          ndk: String.t() | nil,
          arch: arch() | nil
        }

  @minimum %{
    ios: "18.0",
    tvos: "18.0",
    macos: "15.0",
    android: "33",
    linux: "gtk4-4.12",
    windows: "10.0.19041.0"
  }

  @apple %{
    ios: %{os: :ios, sdk: "iphoneos", suffix: "", otp_host: "arm64-apple-ios"},
    ios_simulator: %{
      os: :ios,
      sdk: "iphonesimulator",
      suffix: "-simulator",
      otp_host: "arm64-apple-iossimulator"
    },
    tvos: %{os: :tvos, sdk: "appletvos", suffix: "", otp_host: "arm64-apple-tvos"},
    tvos_simulator: %{
      os: :tvos,
      sdk: "appletvsimulator",
      suffix: "-simulator",
      otp_host: "arm64-apple-tvossimulator"
    },
    macos: %{os: :macos, sdk: "macosx", suffix: "", otp_host: "aarch64-apple-darwin"}
  }

  @desktop_os [:macos, :linux, :windows]

  @linux_triples %{
    x86_64: %{otp_host: "x86_64-unknown-linux-gnu", target: "x86_64-linux-gnu"},
    arm64: %{otp_host: "aarch64-unknown-linux-gnu", target: "aarch64-linux-gnu"}
  }

  @windows_triples %{
    x86_64: %{otp_host: "x86_64-pc-windows-msvc", target: "x86_64-pc-windows-msvc"},
    arm64: %{otp_host: "aarch64-pc-windows-msvc", target: "arm64-pc-windows-msvc"}
  }

  @doc "Every platform's name."
  @spec names() :: [name()]
  def names, do: Map.keys(@apple) ++ [:android, :linux, :windows]

  @doc "The platform that runs `os`, on a device or, with `simulator?`, in its simulator."
  @spec named(os(), boolean()) :: name()
  def named(os, false), do: os
  def named(:ios, true), do: :ios_simulator
  def named(:tvos, true), do: :tvos_simulator

  @doc """
  The platform called `name`.

  Desktop platforms (`:linux`, `:windows`) accept `arch: :x86_64 | :arm64` in `opts`,
  defaulting to `CAULDRON_NATIVE_ARCH` or `host_arch/0`.
  """
  @spec fetch!(name(), keyword()) :: t()
  def fetch!(name, opts \\ [])

  def fetch!(:android, _opts) do
    ndk = ndk!()
    bin = Path.join(ndk, "toolchains/llvm/prebuilt/darwin-x86_64/bin")
    api = @minimum.android

    %__MODULE__{
      name: :android,
      os: :android,
      arch: :arm64,
      otp_host: "aarch64-linux-android",
      cc: Path.join(bin, "aarch64-linux-android#{api}-clang"),
      cxx: Path.join(bin, "aarch64-linux-android#{api}-clang++"),
      ar: Path.join(bin, "llvm-ar"),
      ranlib: Path.join(bin, "llvm-ranlib"),
      cflags: "-O2 -fPIC",
      jit?: true,
      ndk: ndk
    }
  end

  def fetch!(:linux, opts) do
    arch = resolve_arch!(opts)
    %{otp_host: otp_host, target: target} = Map.fetch!(@linux_triples, arch)

    %__MODULE__{
      name: :linux,
      os: :linux,
      arch: arch,
      target: target,
      otp_host: otp_host,
      cc: System.get_env("CAULDRON_LINUX_CC") || "cc",
      cxx: System.get_env("CAULDRON_LINUX_CXX") || "c++",
      ar: System.get_env("CAULDRON_LINUX_AR") || "ar",
      ranlib: System.get_env("CAULDRON_LINUX_RANLIB") || "ranlib",
      cflags: "-O2 -fPIC -D_GNU_SOURCE",
      ldflags: "-rdynamic -Wl,-rpath,$ORIGIN/lib -Wl,-rpath,$ORIGIN/otp/lib",
      jit?: true
    }
  end

  def fetch!(:windows, opts) do
    arch = resolve_arch!(opts)
    %{otp_host: otp_host, target: target} = Map.fetch!(@windows_triples, arch)

    %__MODULE__{
      name: :windows,
      os: :windows,
      arch: arch,
      target: target,
      otp_host: otp_host,
      cc: System.get_env("CAULDRON_WINDOWS_CC") || "cl.exe",
      cxx: System.get_env("CAULDRON_WINDOWS_CXX") || "cl.exe",
      ar: System.get_env("CAULDRON_WINDOWS_AR") || "lib.exe",
      ranlib: System.get_env("CAULDRON_WINDOWS_RANLIB") || "lib.exe",
      cflags: "/O2 /MD /utf-8 /EHsc /DWIN32_LEAN_AND_MEAN /DNOMINMAX /DCAULDRON_WINUI3=1",
      ldflags: "/SUBSYSTEM:WINDOWS /OPT:REF /OPT:ICF /DELAYLOAD:nvcuda.dll",
      jit?: true
    }
  end

  def fetch!(name, _opts) when is_map_key(@apple, name) do
    %{os: os, sdk: sdk, suffix: suffix, otp_host: otp_host} = Map.fetch!(@apple, name)
    target = "arm64-apple-#{os}#{@minimum[os]}#{suffix}"
    xcrun = "xcrun -sdk #{sdk}"

    %__MODULE__{
      name: name,
      os: os,
      arch: :arm64,
      sdk: sdk,
      target: target,
      otp_host: otp_host,
      cc: "#{xcrun} clang -target #{target}",
      cxx: "#{xcrun} clang++ -target #{target}",
      ar: "#{xcrun} ar",
      ranlib: "#{xcrun} ranlib",
      cflags: "-fno-common -O2",
      jit?: os == :macos
    }
  end

  @doc "Whether `platform` is one of Apple's."
  @spec apple?(t()) :: boolean()
  def apple?(%__MODULE__{sdk: sdk}), do: sdk != nil

  @doc "Whether `platform` is a desktop operating system (`:macos`, `:linux`, or `:windows`)."
  @spec desktop?(t()) :: boolean()
  def desktop?(%__MODULE__{os: os}), do: os in @desktop_os

  @doc "Whether `platform` keeps dynamic NIF shared libraries inside its release."
  @spec dynamic_nifs?(t()) :: boolean()
  def dynamic_nifs?(%__MODULE__{os: os}), do: os in @desktop_os

  @doc "Whether `platform` is a simulator."
  @spec simulator?(t()) :: boolean()
  def simulator?(%__MODULE__{name: name}), do: name in [:ios_simulator, :tvos_simulator]

  @doc "The host CPU architecture (`:x86_64` or `:arm64`)."
  @spec host_arch() :: arch()
  def host_arch do
    :system_architecture
    |> :erlang.system_info()
    |> to_string()
    |> host_arch()
  end

  @doc "Parses a system architecture string into `:arm64` or `:x86_64`."
  @spec host_arch(String.t()) :: arch()
  def host_arch(system_architecture) when is_binary(system_architecture) do
    normalized = String.downcase(system_architecture)

    if String.contains?(normalized, "aarch64") or String.contains?(normalized, "arm64"),
      do: :arm64,
      else: :x86_64
  end

  @doc ~s[Parses an architecture name (`"x86_64"`, `"amd64"`, `"x64"`, `"arm64"`, `"aarch64"`).]
  @spec parse_arch(String.t() | arch()) :: {:ok, arch()} | {:error, :invalid_arch}
  def parse_arch(arch) when arch in [:x86_64, :arm64], do: {:ok, arch}

  def parse_arch(arch) when is_binary(arch) do
    case String.downcase(arch) do
      value when value in ["x86_64", "amd64", "x64"] -> {:ok, :x86_64}
      value when value in ["arm64", "aarch64"] -> {:ok, :arm64}
      _other -> {:error, :invalid_arch}
    end
  end

  def parse_arch(_other), do: {:error, :invalid_arch}

  @doc "The lowest version of `os` an app runs on."
  @spec minimum(os()) :: String.t()
  def minimum(os), do: Map.fetch!(@minimum, os)

  @doc "The path of `platform`'s SDK."
  @spec sdk_path(t()) :: String.t()
  def sdk_path(%__MODULE__{sdk: sdk}) when is_binary(sdk),
    do: Shell.output!("xcrun", ["-sdk", sdk, "--show-sdk-path"])

  @doc "The Android SDK's folder."
  @spec android_sdk() :: String.t()
  def android_sdk,
    do: System.get_env("ANDROID_HOME") || Path.expand("~/Library/Android/sdk")

  defp resolve_arch!(opts) do
    raw = Keyword.get(opts, :arch) || System.get_env("CAULDRON_NATIVE_ARCH") || host_arch()

    case parse_arch(raw) do
      {:ok, arch} ->
        arch

      {:error, :invalid_arch} ->
        Mix.raise("Unsupported architecture #{inspect(raw)}; expected :x86_64 or :arm64")
    end
  end

  defp ndk! do
    case System.get_env("ANDROID_NDK_HOME") do
      nil -> newest_ndk!()
      path -> path
    end
  end

  defp newest_ndk! do
    root = Path.join(android_sdk(), "ndk")

    case root |> Path.join("*") |> Path.wildcard() |> Enum.sort_by(&version/1, :desc) do
      [newest | _] ->
        newest

      [] ->
        Mix.raise(
          "No Android NDK under #{root}. Install one with sdkmanager \"ndk;<version>\", or set ANDROID_NDK_HOME."
        )
    end
  end

  defp version(path),
    do: path |> Path.basename() |> String.split(".") |> Enum.map(&String.to_integer/1)
end
