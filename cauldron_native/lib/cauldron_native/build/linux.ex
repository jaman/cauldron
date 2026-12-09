defmodule CauldronNative.Build.Linux do
  @moduledoc """
  The Linux desktop app: a GTK4 + Libadwaita C host shell compiled against
  `cauldron_native.h`, linked with the OTP emulator and static NIFs, and bundled
  alongside the OTP release and its dynamic `.so` NIFs under `dist/<slug>`.

  The generated build directory contains:

    * `src/` — the GTK4 + Libadwaita host shell (`native/linux/src`) and
      `cauldron_native.h`
    * `config/app_config.h` — compile-time app title, Freedesktop app ID, version,
      and initial/minimum window dimensions
    * `libs/` — static archives and object files linked into the desktop binary
    * `otp/` — the assembled OTP release with dynamic `.so` NIFs kept intact
    * `lib/` — staged dynamic `.so` shared libraries discovered in the release so
      `$ORIGIN/lib` and `$ORIGIN/otp/lib` resolve cleanly without build-machine paths
    * `share/applications/<app.id>.desktop` — Freedesktop desktop entry
    * `Makefile` — renders and compiles the shell with `pkg-config` for `gtk4` and
      `libadwaita-1`
  """

  alias CauldronNative.Build.{App, Platform, Shell}

  @pkg_config_packages ~w(gtk4 libadwaita-1)
  @shell_sources ~w(cn_json.h cn_json.c beam.h beam.c ui_store.h ui_store.c main.c)

  @type linked :: %{objects: [String.t()], archives: [String.t()], ldflags: [String.t()]}

  @doc "The `pkg-config` packages required to compile the GTK4 + Libadwaita shell."
  @spec pkg_config_packages() :: [String.t()]
  def pkg_config_packages, do: @pkg_config_packages

  @doc "The list of C source and header files copied from `native/linux/src`."
  @spec shell_sources() :: [String.t()]
  def shell_sources, do: @shell_sources

  @doc """
  Generates the Linux GTK4 + Libadwaita build directory for `app` on `platform` into
  `folder`, bundling the shell from `source`, the OTP `release`, and `linked` static
  libraries; returns `folder`.
  """
  @spec project!(App.t(), Platform.t(), String.t(), String.t(), String.t(), linked()) ::
          String.t()
  def project!(app, %Platform{os: :linux} = platform, source, folder, release, linked) do
    File.rm_rf!(folder)
    sources = Path.join(folder, "src")
    config = Path.join(folder, "config")
    libraries = Path.join(folder, "libs")
    staged_lib = Path.join(folder, "lib")
    desktop_dir = Path.join(folder, "share/applications")

    for dir <- [sources, config, libraries, staged_lib, desktop_dir], do: File.mkdir_p!(dir)

    copy_shell_sources!(source, sources)

    linked_names =
      for path <- linked.objects ++ linked.archives do
        name = unique_name(path)
        File.cp!(path, Path.join(libraries, name))
        name
      end

    otp_dir = Path.join(folder, "otp")
    File.cp_r!(release, otp_dir)
    stage_dynamic_libraries!(otp_dir, staged_lib)

    File.write!(Path.join(config, "app_config.h"), app_config_header(app))

    File.write!(
      Path.join(desktop_dir, "#{app.id}.desktop"),
      desktop_entry(app, slug(app))
    )

    copy_icon!(app, folder)

    File.write!(
      Path.join(folder, "Makefile"),
      makefile(app, platform, linked_names, linked.ldflags, source)
    )

    folder
  end

  @doc "Compiles the generated Linux project in `folder` and returns the executable path."
  @spec build!(String.t(), App.t(), Platform.t(), String.t()) :: String.t()
  def build!(folder, app, %Platform{os: :linux}, log) do
    Shell.run!("make", ["-j", Shell.jobs(), "all"], cd: folder, log: log)
    executable_path(folder, app)
  end

  @doc "Packages the compiled Linux app bundle in `folder` as a `.tar.gz` archive."
  @spec archive!(String.t(), App.t(), Platform.t(), String.t()) :: String.t()
  def archive!(folder, app, %Platform{os: :linux} = platform, log) do
    _ = build!(folder, app, platform, log)
    bundle = bundle_dir(folder, app)
    archive = Path.join(folder, "#{slug(app)}-#{app.version}-linux-#{platform.arch}.tar.gz")
    File.rm_rf!(archive)

    Shell.run!(
      "tar",
      ["-czf", archive, "-C", Path.dirname(bundle), Path.basename(bundle)],
      cd: folder,
      log: log
    )

    archive
  end

  @doc "Installs the built Linux bundle into the user's XDG data and bin folders."
  @spec install!(String.t(), App.t()) :: String.t()
  def install!(folder, app) do
    data_home = System.get_env("XDG_DATA_HOME") || Path.expand("~/.local/share")
    bin_home = Path.expand("~/.local/bin")
    app_slug = slug(app)
    target = Path.join(data_home, app_slug)
    applications = Path.join(data_home, "applications")

    File.mkdir_p!(data_home)
    File.mkdir_p!(bin_home)
    File.mkdir_p!(applications)

    File.rm_rf!(target)
    File.cp_r!(bundle_dir(folder, app), target)

    executable = Path.join(target, app_slug)
    symlink = Path.join(bin_home, app_slug)
    File.rm(symlink)
    File.ln_s!(executable, symlink)

    File.write!(
      Path.join(applications, "#{app.id}.desktop"),
      desktop_entry(app, executable)
    )

    target
  end

  @doc "Starts the built Linux executable, streaming its output until it exits."
  @spec run!(String.t()) :: :ok
  def run!(executable) do
    {_, _status} =
      System.cmd(executable, [], into: IO.stream(:stdio, :line), stderr_to_stdout: true)

    :ok
  end

  @doc "The distributable bundle directory inside a generated Linux project `folder`."
  @spec bundle_dir(String.t(), App.t()) :: String.t()
  def bundle_dir(folder, app), do: Path.join([folder, "dist", slug(app)])

  @doc "The compiled executable path inside a generated Linux project `folder`."
  @spec executable_path(String.t(), App.t()) :: String.t()
  def executable_path(folder, app), do: Path.join(bundle_dir(folder, app), slug(app))

  @doc "Returns the lowercase executable and folder slug for `app`."
  @spec slug(App.t()) :: String.t()
  def slug(%App{release: release}) when is_atom(release) do
    release
    |> Atom.to_string()
    |> sanitize_slug()
  end

  def slug(%App{name: name}), do: sanitize_slug(name)

  @doc "Finds all dynamic `.so` NIF and shared libraries inside `release_folder`."
  @spec dynamic_libraries(String.t()) :: [String.t()]
  def dynamic_libraries(release_folder) do
    release_folder
    |> Path.join("lib/*/priv/**/*.so*")
    |> Path.wildcard()
    |> Enum.filter(&File.regular?/1)
    |> Enum.sort()
  end

  @doc "Returns the compiler flags for compiling the GTK4 shell on `platform`."
  @spec compiler_flags(Platform.t()) :: [String.t()]
  def compiler_flags(%Platform{os: :linux, cflags: cflags}) do
    ["-std=c11", "-Wall", "-Wextra", "-Isrc", "-Iconfig"] ++ String.split(cflags)
  end

  @doc "Returns the linker flags for linking the GTK4 shell on `platform`."
  @spec linker_flags(Platform.t(), [String.t()]) :: [String.t()]
  def linker_flags(%Platform{os: :linux, ldflags: base_ldflags}, extra_ldflags \\ []) do
    base = if is_binary(base_ldflags), do: String.split(base_ldflags), else: []
    base ++ extra_ldflags ++ ~w(-lpthread -ldl -lm)
  end

  @doc "Renders `config/app_config.h` for `app`."
  @spec app_config_header(App.t()) :: String.t()
  def app_config_header(%App{} = app) do
    """
    #ifndef CAULDRON_APP_CONFIG_H
    #define CAULDRON_APP_CONFIG_H

    #define CAULDRON_APP_NAME "#{c_escape(app.name)}"
    #define CAULDRON_APP_ID "#{c_escape(app.id)}"
    #define CAULDRON_APP_VERSION "#{c_escape(app.version)}"
    #define CAULDRON_WINDOW_WIDTH #{trunc(app.window.width)}
    #define CAULDRON_WINDOW_HEIGHT #{trunc(app.window.height)}
    #define CAULDRON_WINDOW_MIN_WIDTH #{trunc(app.window.min_width)}
    #define CAULDRON_WINDOW_MIN_HEIGHT #{trunc(app.window.min_height)}
    #define CAULDRON_NATIVE_UI #{if(app.native_ui?, do: 1, else: 0)}

    #endif
    """
  end

  @doc "Renders the Freedesktop `.desktop` entry for `app` launching `exec_path`."
  @spec desktop_entry(App.t(), String.t()) :: String.t()
  def desktop_entry(%App{} = app, exec_path) do
    mime_line =
      case app.url_schemes do
        [] ->
          ""

        schemes ->
          handlers = Enum.map_join(schemes, ";", &"x-scheme-handler/#{&1}")
          "MimeType=#{handlers};\n"
      end

    """
    [Desktop Entry]
    Type=Application
    Version=1.0
    Name=#{app.name}
    Exec=#{exec_path} %u
    Icon=#{app.id}
    Terminal=false
    Categories=Development;Utility;
    StartupWMClass=#{app.id}
    #{mime_line}
    """
  end

  @doc "Renders the Linux `Makefile` for `app` on `platform`."
  @spec makefile(App.t(), Platform.t(), [String.t()], [String.t()], String.t() | nil) ::
          String.t()
  def makefile(app, %Platform{os: :linux} = platform, linked_names, ldflags, source \\ nil) do
    template = load_makefile_template(source)
    app_slug = slug(app)
    c_files = Enum.filter(@shell_sources, &String.ends_with?(&1, ".c"))
    src_list = Enum.map_join(c_files, " ", &Path.join("src", &1))
    lib_list = Enum.map_join(linked_names, " ", &Path.join("libs", &1))

    values = %{
      "cc" => platform.cc,
      "cflags" => Enum.join(compiler_flags(platform), " "),
      "ldflags" => makefile_ldflags(platform, ldflags),
      "pkg_config_packages" => Enum.join(@pkg_config_packages, " "),
      "sources" => src_list,
      "linked" => lib_list,
      "slug" => app_slug,
      "app_id" => app.id
    }

    Enum.reduce(values, template, fn {key, value}, acc ->
      String.replace(acc, "{{#{key}}}", value)
    end)
  end

  defp load_makefile_template(nil), do: default_makefile_template()

  defp load_makefile_template(source) do
    path = Path.join(source, "native/linux/Makefile.in")
    if File.regular?(path), do: File.read!(path), else: default_makefile_template()
  end

  defp default_makefile_template do
    """
    CC ?= {{cc}}
    PKG_CONFIG ?= pkg-config
    PKG_CFLAGS := $(shell $(PKG_CONFIG) --cflags {{pkg_config_packages}})
    PKG_LIBS := $(shell $(PKG_CONFIG) --libs {{pkg_config_packages}})

    CFLAGS := {{cflags}} $(PKG_CFLAGS)
    LDFLAGS := {{ldflags}} $(PKG_LIBS)

    SOURCES := {{sources}}
    LINKED := {{linked}}
    DIST_DIR := dist/{{slug}}
    TARGET := $(DIST_DIR)/{{slug}}

    .PHONY: all clean

    all: $(TARGET)

    $(TARGET): $(SOURCES)
    \tmkdir -p $(DIST_DIR) $(DIST_DIR)/lib
    \t$(CC) $(CFLAGS) -o $(TARGET) $(SOURCES) $(LINKED) $(LDFLAGS)
    \trm -rf $(DIST_DIR)/otp
    \tcp -R otp $(DIST_DIR)/otp
    \tif [ -d lib ] && [ -n "$$(ls -A lib 2>/dev/null)" ]; then cp -R lib/. $(DIST_DIR)/lib/; fi
    \tmkdir -p $(DIST_DIR)/share/applications
    \tcp share/applications/{{app_id}}.desktop $(DIST_DIR)/share/applications/

    clean:
    \trm -rf dist
    """
  end

  defp makefile_ldflags(platform, ldflags) do
    platform
    |> linker_flags(ldflags)
    |> Enum.map_join(" ", &escape_make_dollar/1)
  end

  defp escape_make_dollar(flag) do
    if String.contains?(flag, "$ORIGIN"),
      do: "'" <> String.replace(flag, "$ORIGIN", "$$ORIGIN") <> "'",
      else: flag
  end

  defp copy_shell_sources!(source, destination) do
    native_src = Path.join(source, "native/linux/src")

    for file <- @shell_sources do
      File.cp!(Path.join(native_src, file), Path.join(destination, file))
    end

    File.cp!(
      Path.join(source, "c_src/cauldron_native.h"),
      Path.join(destination, "cauldron_native.h")
    )
  end

  defp stage_dynamic_libraries!(otp_dir, staged_lib) do
    for path <- dynamic_libraries(otp_dir) do
      target = Path.join(staged_lib, Path.basename(path))
      unless File.exists?(target), do: File.cp!(path, target)
    end
  end

  defp copy_icon!(%App{icon: nil}, _folder), do: :ok

  defp copy_icon!(%App{icon: icon, id: id}, folder) do
    if File.regular?(icon) do
      icon_dir = Path.join(folder, "share/icons/hicolor/512x512/apps")
      File.mkdir_p!(icon_dir)
      File.cp!(icon, Path.join(icon_dir, "#{id}.png"))
    end

    :ok
  end

  defp unique_name(path) do
    digest = :crypto.hash(:md5, path)
    hash = digest |> Base.encode16(case: :lower) |> binary_part(0, 6)
    ext = Path.extname(path)
    Path.basename(path, ext) <> "_" <> hash <> ext
  end

  defp sanitize_slug(text) do
    text
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9_-]+/, "_")
    |> String.trim("_")
  end

  defp c_escape(text) do
    text
    |> String.replace("\\", "\\\\")
    |> String.replace("\"", "\\\"")
    |> String.replace("\n", "\\n")
  end
end
