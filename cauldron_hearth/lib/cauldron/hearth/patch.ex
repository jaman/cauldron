defmodule Cauldron.Hearth.Patch do
  @moduledoc """
  A change to a text: the bytes from `from` to `to` replaced by `text`.

      patch = %Cauldron.Hearth.Patch{from: 6, to: 11, text: "there"}
      Cauldron.Hearth.Patch.apply("hello world", patch)
      #=> "hello there"
  """

  @enforce_keys [:from, :to, :text]
  defstruct [:from, :to, :text]

  @type t :: %__MODULE__{from: non_neg_integer(), to: non_neg_integer(), text: String.t()}

  @doc "`text` with `patch` made."
  @spec apply(String.t(), t()) :: String.t()
  def apply(text, %__MODULE__{from: from, to: to, text: new}),
    do: binary_part(text, 0, from) <> new <> binary_part(text, to, byte_size(text) - to)

  @doc "The patch that turns the patched text back into `text`."
  @spec inverse(String.t(), t()) :: t()
  def inverse(text, %__MODULE__{from: from, to: to, text: new}),
    do: %__MODULE__{
      from: from,
      to: from + byte_size(new),
      text: binary_part(text, from, to - from)
    }

  @doc "How many bytes the patch adds to the text; negative when it removes more than it adds."
  @spec growth(t()) :: integer()
  def growth(%__MODULE__{from: from, to: to, text: new}), do: byte_size(new) - (to - from)

  @doc "The one patch, as small as it can be, that turns `old` into `new`; `nil` when they are the same."
  @spec diff(String.t(), String.t()) :: t() | nil
  def diff(same, same), do: nil

  def diff(old, new) do
    prefix = [old, new] |> :binary.longest_common_prefix() |> boundary_back(old)
    room = min(byte_size(old), byte_size(new)) - prefix
    suffix = old |> common_suffix(new) |> min(room) |> boundary_forward(old, byte_size(old))

    %__MODULE__{
      from: prefix,
      to: byte_size(old) - suffix,
      text: binary_part(new, prefix, byte_size(new) - suffix - prefix)
    }
  end

  defp common_suffix(old, new), do: :binary.longest_common_suffix([old, new])

  defp boundary_back(prefix, text) when prefix > 0 and prefix < byte_size(text) do
    case :binary.at(text, prefix) do
      byte when Bitwise.band(byte, 0xC0) == 0x80 -> boundary_back(prefix - 1, text)
      _byte -> prefix
    end
  end

  defp boundary_back(prefix, _text), do: prefix

  defp boundary_forward(suffix, text, size) when suffix > 0 do
    case :binary.at(text, size - suffix) do
      byte when Bitwise.band(byte, 0xC0) == 0x80 -> boundary_forward(suffix - 1, text, size)
      _byte -> suffix
    end
  end

  defp boundary_forward(suffix, _text, _size), do: suffix
end
