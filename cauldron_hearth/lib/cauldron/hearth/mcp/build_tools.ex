defmodule Cauldron.Hearth.Mcp.BuildTools do
  @moduledoc """
  The MCP tools that build the game: writing the code that starts it on each target
  (`Cauldron.Hearth.Build`) and making its credits (`Cauldron.Hearth.Credits`).

      Cauldron.Hearth.Mcp.BuildTools.call("build", %{"targets" => ["terminal", "browser"], "settings" => %{"browser" => %{"port" => 4400}}}, %{doc: doc, game: game})
      Cauldron.Hearth.Mcp.BuildTools.call("credits", %{}, %{doc: doc, game: game})
  """

  alias Cauldron.Hearth.{Build, Credits}

  @settings %{"port" => :port, "ip" => :ip, "id" => :id, "name" => :name}

  @doc "Runs build tool `name` with `args` against `%{doc, game}`."
  @spec call(String.t(), map(), map()) :: {:ok, term()} | {:error, String.t()}
  def call("build", %{"targets" => targets} = args, %{doc: doc, game: game}) do
    with {:ok, chosen} <- targets(targets),
         {:ok, plan} <-
           Build.plan(game.project, game.app, chosen, settings(Map.get(args, "settings", %{}))),
         :ok <- Build.write(plan, game.root, doc) do
      {:ok,
       %{
         "files" => Enum.map(plan.tasks, &elem(&1, 0)),
         "deps" => Enum.map(plan.deps, &Atom.to_string/1),
         "commands" => plan.commands,
         "note" =>
           "The tasks are unsaved in the editor; mix.exs and config/config.exs are written. Run mix deps.get before the new targets."
       }}
    end
  end

  def call("credits", _args, %{doc: doc, game: game}) do
    with {:ok, file} <- Credits.write(game, doc) do
      {:ok,
       %{
         "file" => file,
         "lines" =>
           Enum.map(Credits.gather(game), &Map.new(&1, fn {k, v} -> {Atom.to_string(k), v} end))
       }}
    end
  end

  def call(name, _args, _context), do: {:error, "#{name} is missing an argument"}

  defp targets(names) when is_list(names) do
    known = Map.new(Build.targets(), &{Atom.to_string(&1), &1})

    Enum.reduce_while(names, {:ok, []}, fn name, {:ok, chosen} ->
      case Map.fetch(known, name) do
        {:ok, target} ->
          {:cont, {:ok, chosen ++ [target]}}

        :error ->
          {:halt,
           {:error, "no target #{name}; the targets are #{Enum.join(Map.keys(known), ", ")}"}}
      end
    end)
  end

  defp targets(_other), do: {:error, "targets is a list of target names"}

  defp settings(given) when is_map(given) do
    for {target, values} <- given, is_map(values) do
      {String.to_existing_atom(target),
       for(
         {key, value} <- values,
         Map.has_key?(@settings, key),
         do: {@settings[key], setting(key, value)}
       )}
    end
  end

  defp setting("ip", "any"), do: :any
  defp setting("ip", _localhost), do: :localhost
  defp setting(_key, value), do: value
end
