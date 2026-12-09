defmodule CauldronNative.Desktop do
  @moduledoc """
  Cross-platform desktop and workbench host requests: reading and writing the system
  clipboard, opening native file or folder panels, presenting a save panel, and revealing
  a path in the system file manager.

  Requests that produce a result take a `tag` and answer asynchronously through
  `CauldronNative.App.Runtime` as `{:device, tag, {:ok, value}}`,
  `{:device, tag, :cancelled}`, or `{:device, tag, {:error, reason}}`.

  When running outside a native app (`CauldronNative.available?/0` is `false`), calls
  return `{:error, :unavailable}` unless a custom `:send` function is supplied in `opts`.
  """

  alias CauldronNative.Device.Request

  @type tag :: term()
  @type opts :: keyword()

  @doc """
  Copy `text` to the system clipboard.

  Options: `:tag` (optional reply tag), `:send` (custom transport function for tests).
  """
  @spec copy_text(String.t(), opts()) :: :ok | {:error, :unavailable}
  def copy_text(text, opts \\ []) when is_binary(text) and is_list(opts) do
    tag = Keyword.get(opts, :tag)
    dispatch(tag, "clipboard_write", %{text: text}, opts)
  end

  @doc """
  Request the current text contents of the system clipboard.

  Answers `{:device, tag, {:ok, text}}` or `{:device, tag, {:error, reason}}`.
  """
  @spec read_clipboard(tag(), opts()) :: :ok | {:error, :unavailable}
  def read_clipboard(tag, opts \\ []) when is_list(opts) do
    dispatch(tag, "clipboard_read", %{}, opts)
  end

  @doc """
  Open a native file picker panel.

  Options: `:types` (list of types or file extensions, default `[:any]`), `:multiple`
  (boolean, default `false`), `:message` (panel prompt), `:directory` (initial directory
  path), `:send`. Answers `{:device, tag, {:ok, paths}}` or `{:device, tag, :cancelled}`.
  """
  @spec open_file(tag(), opts()) :: :ok | {:error, :unavailable}
  def open_file(tag, opts \\ []) when is_list(opts) do
    params = %{
      files: true,
      folders: false,
      multiple: Keyword.get(opts, :multiple, false),
      types: normalize_types(Keyword.get(opts, :types, [:any])),
      message: Keyword.get(opts, :message, ""),
      directory: Keyword.get(opts, :directory)
    }

    dispatch(tag, "desktop_open_file", params, opts)
  end

  @doc """
  Open a native folder picker panel.

  Options: `:multiple` (boolean, default `false`), `:message` (panel prompt),
  `:directory` (initial directory path), `:send`. Answers `{:device, tag, {:ok, paths}}`
  or `{:device, tag, :cancelled}`.
  """
  @spec open_folder(tag(), opts()) :: :ok | {:error, :unavailable}
  def open_folder(tag, opts \\ []) when is_list(opts) do
    params = %{
      files: false,
      folders: true,
      multiple: Keyword.get(opts, :multiple, false),
      types: [],
      message: Keyword.get(opts, :message, ""),
      directory: Keyword.get(opts, :directory)
    }

    dispatch(tag, "desktop_open_file", params, opts)
  end

  @doc """
  Open a native save-file panel.

  Options: `:filename` (suggested file name, default `""`), `:types` (allowed file types
  or extensions), `:message` (panel prompt), `:directory` (initial directory path),
  `:send`. Answers `{:device, tag, {:ok, path}}` or `{:device, tag, :cancelled}`.
  """
  @spec save_file(tag(), opts()) :: :ok | {:error, :unavailable}
  def save_file(tag, opts \\ []) when is_list(opts) do
    params = %{
      filename: Keyword.get(opts, :filename, ""),
      types: normalize_types(Keyword.get(opts, :types, [])),
      message: Keyword.get(opts, :message, ""),
      directory: Keyword.get(opts, :directory)
    }

    dispatch(tag, "desktop_save_file", params, opts)
  end

  @doc """
  Reveal `path` in the system file manager (Finder on macOS, File Explorer on Windows,
  default file manager on Linux).
  """
  @spec reveal_path(String.t(), opts()) :: :ok | {:error, :unavailable}
  def reveal_path(path, opts \\ []) when is_binary(path) and is_list(opts) do
    dispatch(Keyword.get(opts, :tag), "desktop_reveal", %{path: path}, opts)
  end

  @doc "Encode a desktop request payload as JSON."
  @spec encode_request(tag(), String.t(), map()) :: binary()
  def encode_request(tag, action, params) when is_binary(action) and is_map(params) do
    %{id: Request.id(tag), action: action}
    |> Map.merge(params)
    |> JSON.encode!()
  end

  defp dispatch(tag, action, params, opts) do
    case Keyword.get(opts, :send) do
      sender when is_function(sender, 1) ->
        sender.(encode_request(tag, action, params))
        :ok

      nil ->
        send_native(tag, action, params)
    end
  end

  defp send_native(tag, action, params) do
    if CauldronNative.available?() do
      Request.send(tag, action, params)
    else
      {:error, :unavailable}
    end
  end

  defp normalize_types(types) when is_list(types), do: Enum.map(types, &to_string/1)
  defp normalize_types(type), do: [to_string(type)]
end
