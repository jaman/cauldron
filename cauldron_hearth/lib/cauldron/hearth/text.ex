defmodule Cauldron.Hearth.Text do
  @moduledoc """
  Places in a text: byte offsets from the lines and columns the Elixir parser gives,
  which count characters from 1, and back.

      index = Cauldron.Hearth.Text.index("a\\nbé c\\n")
      Cauldron.Hearth.Text.offset(index, 2, 3)
      #=> 5
  """

  @enforce_keys [:text, :starts]
  defstruct [:text, :starts]

  @type t :: %__MODULE__{text: String.t(), starts: tuple()}
  @type offset :: non_neg_integer()

  @doc "The line index of `text`."
  @spec index(String.t()) :: t()
  def index(text) do
    starts =
      for {at, _length} <- :binary.matches(text, "\n"), reduce: [0] do
        starts -> [at + 1 | starts]
      end

    %__MODULE__{text: text, starts: starts |> Enum.reverse() |> List.to_tuple()}
  end

  @doc "How many lines the text has."
  @spec lines(t()) :: pos_integer()
  def lines(%__MODULE__{starts: starts}), do: tuple_size(starts)

  @doc "The byte offset of `line` (from 1) at `column` (characters, from 1)."
  @spec offset(t(), pos_integer(), pos_integer()) :: offset()
  def offset(%__MODULE__{} = index, line, column) do
    start = line_start(index, line)
    start + prefix_bytes(index.text, start, line_end(index, line), column - 1)
  end

  @doc "The byte offset where `line` starts; past the last line, the text's end."
  @spec line_start(t(), pos_integer()) :: offset()
  def line_start(%__MODULE__{starts: starts, text: text}, line) when line > tuple_size(starts),
    do: byte_size(text)

  def line_start(%__MODULE__{starts: starts}, line), do: elem(starts, max(line, 1) - 1)

  @doc "The byte offset of the end of `line`, before its newline."
  @spec line_end(t(), pos_integer()) :: offset()
  def line_end(%__MODULE__{starts: starts, text: text}, line) when line >= tuple_size(starts),
    do: byte_size(text)

  def line_end(%__MODULE__{starts: starts}, line), do: elem(starts, line) - 1

  @doc "The text of `line`, without its newline."
  @spec line(t(), pos_integer()) :: String.t()
  def line(%__MODULE__{} = index, line) do
    from = line_start(index, line)
    binary_part(index.text, from, line_end(index, line) - from)
  end

  @doc "The line (from 1) holding byte `offset`."
  @spec line_of(t(), offset()) :: pos_integer()
  def line_of(%__MODULE__{starts: starts}, offset),
    do: search(starts, offset, 0, tuple_size(starts) - 1)

  @doc "The column (characters, from 1) of byte `offset` on its line."
  @spec column_of(t(), offset()) :: pos_integer()
  def column_of(%__MODULE__{} = index, offset) do
    start = line_start(index, line_of(index, offset))
    String.length(binary_part(index.text, start, offset - start)) + 1
  end

  @doc "Whether the text between `from` and `to` is only spaces and tabs."
  @spec blank?(t(), offset(), offset()) :: boolean()
  def blank?(%__MODULE__{text: text}, from, to),
    do: String.trim(binary_part(text, from, max(to - from, 0))) == ""

  defp search(_starts, _offset, low, high) when low >= high, do: low + 1

  defp search(starts, offset, low, high) do
    middle = div(low + high + 1, 2)

    if elem(starts, middle) <= offset,
      do: search(starts, offset, middle, high),
      else: search(starts, offset, low, middle - 1)
  end

  defp prefix_bytes(text, from, to, characters) do
    text
    |> binary_part(from, to - from)
    |> take_bytes(characters, 0)
  end

  defp take_bytes(_rest, 0, bytes), do: bytes
  defp take_bytes(<<>>, _characters, bytes), do: bytes

  defp take_bytes(<<character::utf8, rest::binary>>, characters, bytes),
    do: take_bytes(rest, characters - 1, bytes + byte_size(<<character::utf8>>))

  defp take_bytes(<<_byte, rest::binary>>, characters, bytes),
    do: take_bytes(rest, characters - 1, bytes + 1)
end
