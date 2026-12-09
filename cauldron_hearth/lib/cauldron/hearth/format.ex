defmodule Cauldron.Hearth.Format do
  @moduledoc """
  Code the editor writes, formatted with a project's formatter settings
  (`locals_without_parens`, `line_length` and the rest, as `.formatter.exs` gives them)
  to sit at a column.

      Cauldron.Hearth.Format.code("thing   Lantern,at: {2.0,3.0}", [locals_without_parens: [thing: 2]], 4)
      #=> {:ok, "thing Lantern, at: {2.0, 3.0}"}
  """

  @doc """
  The formatter settings of the project at `root`: its `.formatter.exs`, with the
  `locals_without_parens` exported by each dependency it names in `import_deps`.
  `deps` maps each dependency to its directory.
  """
  @spec options(Path.t(), %{atom() => Path.t()}) :: keyword()
  def options(root, deps) do
    own = read(Path.join(root, ".formatter.exs"))

    imported =
      for dep <- Keyword.get(own, :import_deps, []),
          dir = Map.get(deps, dep),
          dir != nil,
          local <-
            dir
            |> Path.join(".formatter.exs")
            |> read()
            |> Keyword.get(:export, [])
            |> Keyword.get(:locals_without_parens, []),
          do: local

    Keyword.update(own, :locals_without_parens, imported, &(&1 ++ imported))
  end

  @doc """
  `code` formatted to start at column `indent` (spaces before it): its first line
  without the indent, every later line with it. `{:error, message}` when it does not parse.
  """
  @spec code(String.t(), keyword(), non_neg_integer()) :: {:ok, String.t()} | {:error, String.t()}
  def code(code, options, indent) do
    width = max(Keyword.get(options, :line_length, 98) - indent, 40)

    options =
      options
      |> Keyword.take([:locals_without_parens, :force_do_end_blocks, :migrate])
      |> Keyword.put(:line_length, width)

    {:ok, code |> Code.format_string!(options) |> IO.iodata_to_binary() |> indented(indent)}
  rescue
    error -> {:error, "that code does not parse: " <> reason(Exception.message(error))}
  end

  defp reason(message) do
    case Regex.run(~r/error: (.*?)(?:\n|$)/, message) do
      [_whole, reason] -> String.trim(reason)
      nil -> message |> String.split("\n") |> hd() |> String.trim()
    end
  end

  defp read(path) do
    if File.regular?(path) do
      {options, _binding} = Code.eval_file(path)
      if Keyword.keyword?(options), do: options, else: []
    else
      []
    end
  end

  defp indented(text, indent) do
    pad = String.duplicate(" ", indent)

    text
    |> String.split("\n")
    |> Enum.with_index()
    |> Enum.map_join("\n", fn
      {line, 0} -> line
      {"", _place} -> ""
      {line, _place} -> pad <> line
    end)
  end
end
