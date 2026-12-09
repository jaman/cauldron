defmodule Cauldron.Hearth.History do
  @moduledoc """
  One editor's undo and redo lists. An entry is a file, the patch that reverses a change
  to it, the file's text the patch applies to (`after`, the text right after the
  change), and a label saying what the change was.

  An entry is made against the file as it is now (`locate/2`): when the text is still
  `after`, its patch applies as it is; when other changes were made since, outside the
  text the patch replaces, the patch moves past them; when a change since touched that
  text, the entry is stale and undoing it is refused.

      history = Cauldron.Hearth.History.record(%Cauldron.Hearth.History{}, "lib/a.ex", undo_patch, text, "move the hearth")
  """

  alias Cauldron.Hearth.Patch

  defstruct undo: [], redo: []

  @type entry :: %{file: String.t(), patch: Patch.t(), after: String.t(), label: String.t()}
  @type t :: %__MODULE__{undo: [entry()], redo: [entry()]}

  @limit 300

  @doc "`history` with the change reversed by `patch`, applying to `after`, as the latest; redo is emptied."
  @spec record(t(), String.t(), Patch.t(), String.t(), String.t()) :: t()
  def record(%__MODULE__{} = history, file, patch, after_text, label),
    do: %{
      history
      | undo: Enum.take([entry(file, patch, after_text, label) | history.undo], @limit),
        redo: []
    }

  @doc "`history` with a redo entry as the latest."
  @spec push_redo(t(), String.t(), Patch.t(), String.t(), String.t()) :: t()
  def push_redo(%__MODULE__{} = history, file, patch, after_text, label),
    do: %{history | redo: [entry(file, patch, after_text, label) | history.redo]}

  @doc "`history` with an undo entry as the latest, keeping redo."
  @spec push_undo(t(), String.t(), Patch.t(), String.t(), String.t()) :: t()
  def push_undo(%__MODULE__{} = history, file, patch, after_text, label),
    do: %{
      history
      | undo: Enum.take([entry(file, patch, after_text, label) | history.undo], @limit)
    }

  @doc "The latest undo entry and the history without it, or `:empty`."
  @spec pop_undo(t()) :: {entry(), t()} | :empty
  def pop_undo(%__MODULE__{undo: []}), do: :empty
  def pop_undo(%__MODULE__{undo: [entry | rest]} = history), do: {entry, %{history | undo: rest}}

  @doc "The latest redo entry and the history without it, or `:empty`."
  @spec pop_redo(t()) :: {entry(), t()} | :empty
  def pop_redo(%__MODULE__{redo: []}), do: :empty
  def pop_redo(%__MODULE__{redo: [entry | rest]} = history), do: {entry, %{history | redo: rest}}

  @doc "The entry's patch made against `text`, the file as it is now, or `:stale`."
  @spec locate(entry(), String.t()) :: {:ok, Patch.t()} | :stale
  def locate(%{after: text, patch: patch}, text), do: {:ok, patch}

  def locate(%{after: after_text, patch: patch}, text) do
    changed = Patch.diff(after_text, text)

    cond do
      changed.to <= patch.from and not (changed.from == changed.to and patch.from == patch.to) ->
        delta = Patch.growth(changed)
        {:ok, %{patch | from: patch.from + delta, to: patch.to + delta}}

      changed.from >= patch.to and not (changed.from == changed.to and patch.from == patch.to) ->
        {:ok, patch}

      true ->
        :stale
    end
  end

  @doc "The labels of the undo entries, latest first."
  @spec labels(t()) :: [String.t()]
  def labels(%__MODULE__{undo: undo}), do: Enum.map(undo, & &1.label)

  defp entry(file, patch, after_text, label),
    do: %{file: file, patch: patch, after: after_text, label: label}
end
