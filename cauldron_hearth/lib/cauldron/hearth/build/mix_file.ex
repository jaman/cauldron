defmodule Cauldron.Hearth.Build.MixFile do
  @moduledoc """
  A project's `mix.exs` with what a build needs added: dependencies put at the end of the
  list `deps/0` gives, each written as the project's dependency on `cauldron_project` is
  (a path beside it, or the same version requirement); `targets: [:host]` on the desktop
  front end when the project builds phone apps; and, in `project/0`, the app's
  `cauldron_native:` description and a release when it has none. Nothing already there is
  changed, and the result is formatted.

      {:ok, text} = Cauldron.Hearth.Build.MixFile.patched(File.read!("mix.exs"), [:cauldron_2d_net], name: "Emberwick", id: "com.example.emberwick")

  It is `{:error, reason}` for a file whose `project/0` or `deps/0` is not a literal list,
  or that has no dependency on `cauldron_project` to follow.
  """

  @host_only [:cauldron_2d_wx]

  @doc "`text` with `deps` added and, when `native` is a keyword list, the app described."
  @spec patched(String.t(), [atom()], keyword() | nil) :: {:ok, String.t()} | {:error, String.t()}
  def patched(text, deps, native) do
    with {:ok, ast} <- Sourceror.parse_string(text),
         {:ok, project} <- body(ast, :def, :project),
         {:ok, listed} <- body(ast, :defp, :deps),
         {:ok, reference} <- reference(listed) do
      present = names(listed)
      added = for dep <- deps, dep not in present, do: written(dep, reference)

      patches =
        insertions(listed, added) ++
          host_only(listed, native) ++ native_insertion(project, native)

      {:ok,
       text |> Sourceror.patch_string(patches) |> Code.format_string!() |> IO.iodata_to_binary()}
    end
  end

  @doc "The dependencies `deps/0` of the `mix.exs` in `text` lists, as written: `{name, requirement or options}`."
  @spec deps(String.t()) :: {:ok, [tuple()]} | {:error, String.t()}
  def deps(text) do
    with {:ok, ast} <- Sourceror.parse_string(text),
         {:ok, listed} <- body(ast, :defp, :deps) do
      {:ok, for(item <- items(listed), {:ok, dep} <- [evaluated(item)], do: dep)}
    end
  end

  defp evaluated(item) do
    {:ok, item |> Sourceror.to_string(locals_without_parens: []) |> Code.eval_string() |> elem(0)}
  rescue
    _not_literal -> :error
  end

  defp body(ast, kind, name) do
    found =
      ast
      |> Sourceror.Zipper.zip()
      |> Sourceror.Zipper.find(fn
        {^kind, _meta, [{^name, _call, _args}, [{{:__block__, _, [:do]}, _body}]]} -> true
        _other -> false
      end)

    case found do
      nil ->
        {:error, "mix.exs has no #{kind} #{name}"}

      zipper ->
        {^kind, _meta, [_head, [{_do, body}]]} = Sourceror.Zipper.node(zipper)
        list(body, name)
    end
  end

  defp list({:__block__, _meta, [items]} = node, _name) when is_list(items), do: {:ok, node}
  defp list(items, _name) when is_list(items), do: {:ok, items}
  defp list(_other, name), do: {:error, "mix.exs's #{name} is not a literal list"}

  defp items({:__block__, _meta, [items]}), do: items
  defp items(items) when is_list(items), do: items

  defp names(listed) do
    for item <- items(listed), {:ok, name} <- [dep_name(item)], do: name
  end

  defp dep_name({:{}, _meta, [{:__block__, _, [name]} | _rest]}) when is_atom(name),
    do: {:ok, name}

  defp dep_name({:__block__, _meta, [{{:__block__, _, [name]}, _opts}]}) when is_atom(name),
    do: {:ok, name}

  defp dep_name(_other), do: :error

  defp reference(listed) do
    found =
      Enum.find(items(listed), fn item -> dep_name(item) == {:ok, :cauldron_project} end)

    case found do
      nil ->
        {:error, "mix.exs has no dependency on cauldron_project to write the others as"}

      item ->
        {:ok,
         item |> Sourceror.to_string(locals_without_parens: []) |> Code.eval_string() |> elem(0)}
    end
  end

  defp written(dep, {:cauldron_project, opts}) when is_list(opts) do
    path = Keyword.fetch!(opts, :path)
    "{#{inspect(dep)}, path: #{inspect(Path.join(Path.dirname(path), Atom.to_string(dep)))}}"
  end

  defp written(dep, {:cauldron_project, version}) when is_binary(version),
    do: "{#{inspect(dep)}, #{inspect(version)}}"

  defp written(dep, {:cauldron_project, version, _opts}) when is_binary(version),
    do: "{#{inspect(dep)}, #{inspect(version)}}"

  defp insertions(_listed, []), do: []

  defp insertions(listed, added) do
    %{end: at} = listed |> items() |> List.last() |> Sourceror.get_range()
    [%{range: %{start: at, end: at}, change: ",\n" <> Enum.join(added, ",\n") <> "\n"}]
  end

  defp host_only(_listed, nil), do: []

  defp host_only(listed, _native) do
    for item <- items(listed),
        {:ok, name} <- [dep_name(item)],
        name in @host_only,
        {^name, opts} =
          item |> Sourceror.to_string(locals_without_parens: []) |> Code.eval_string() |> elem(0),
        is_list(opts),
        not Keyword.has_key?(opts, :targets) do
      %{range: Sourceror.get_range(item), change: dep_text(name, opts ++ [targets: [:host]])}
    end
  end

  defp dep_text(name, opts) do
    body = opts |> inspect() |> String.slice(1..-2//1)
    "{#{inspect(name)}, #{body}}"
  end

  defp native_insertion(_project, nil), do: []

  defp native_insertion(project, native) do
    keys = for {{:__block__, _, [key]}, _value} <- items(project), do: key
    app = Keyword.get(native, :app)
    native = Keyword.delete(native, :app)

    pairs =
      [
        :cauldron_native not in keys && "cauldron_native: #{inspect(native)}",
        :releases not in keys && app && "releases: [#{app}: [include_erts: false]]"
      ]
      |> Enum.filter(&is_binary/1)

    case pairs do
      [] ->
        []

      pairs ->
        %{end: at} = project |> items() |> List.last() |> Sourceror.get_range()
        [%{range: %{start: at, end: at}, change: ",\n" <> Enum.join(pairs, ",\n") <> "\n"}]
    end
  end
end
