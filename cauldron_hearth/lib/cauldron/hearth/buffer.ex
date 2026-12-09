defmodule Cauldron.Hearth.Buffer do
  @moduledoc """
  An open file: its text as last read from or written to disk, its text as edited, how
  many changes it has had (`version`), the edited text read (`Cauldron.Hearth.Source`),
  and, when the file changed on disk under unsaved edits, the disk's text (`conflict`).
  """

  alias Cauldron.Hearth.Source

  @enforce_keys [:file, :path, :disk, :text, :source]
  defstruct [:file, :path, :disk, :text, :source, version: 0, conflict: nil]

  @type t :: %__MODULE__{
          file: String.t(),
          path: Path.t(),
          disk: String.t(),
          text: String.t(),
          source: Source.t(),
          version: non_neg_integer(),
          conflict: String.t() | nil
        }

  @doc "The buffer of `file`, relative to `root`, read from disk."
  @spec open(Path.t(), String.t()) :: t()
  def open(root, file) do
    path = Path.join(root, file)
    text = File.read!(path)
    %__MODULE__{file: file, path: path, disk: text, text: text, source: Source.read(text)}
  end

  @doc "`buffer` with `text` as its edited text."
  @spec change(t(), String.t()) :: t()
  def change(%__MODULE__{text: text} = buffer, text), do: buffer

  def change(%__MODULE__{} = buffer, text),
    do: %{buffer | text: text, source: Source.read(text), version: buffer.version + 1}

  @doc "Whether the edited text differs from the disk's."
  @spec dirty?(t()) :: boolean()
  def dirty?(%__MODULE__{text: text, disk: disk}), do: text != disk

  @doc "`buffer` written to disk."
  @spec save(t()) :: {:ok, t()} | {:error, File.posix()}
  def save(%__MODULE__{} = buffer) do
    with :ok <- File.write(buffer.path, buffer.text),
         do: {:ok, %{buffer | disk: buffer.text, conflict: nil}}
  end
end
