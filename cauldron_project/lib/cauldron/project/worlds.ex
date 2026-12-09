defmodule Cauldron.Project.Worlds do
  @moduledoc """
  A project's shared world: one `Cauldron.World` every player on the node joins,
  registered with `Cauldron.Worlds` so it starts with the first player and the client
  (`Cauldron.Project.Client`) joins it rather than starting a world of its own. Players
  on other machines join it over ssh, a browser, or a followed world.

      Cauldron.Project.Worlds.register(Emberwick)
  """

  alias Cauldron.Project.Declare

  @doc "Registers `project`'s shared world. Options as `Cauldron.Worlds.register/2` takes them, over the project's own."
  @spec register(module(), keyword()) :: :ok
  def register(project, opts \\ []) do
    declared = project.__cauldron__(:project)
    tick = if declared.tick == :on_input, do: [tick: :on_input], else: []
    :persistent_term.put({__MODULE__, project}, true)

    Cauldron.Worlds.register(
      id(project),
      Keyword.merge([game: project, hz: declared.tick_rate, name: declared.name] ++ tick, opts)
    )
  end

  @doc "The registered shared world of `project` as `Cauldron.Client.Game`'s `worlds/1` lists it, or `nil`."
  @spec registered(module()) :: map() | nil
  def registered(project) do
    if :persistent_term.get({__MODULE__, project}, false),
      do: Enum.find(Cauldron.Worlds.list(), &(&1.id == id(project))),
      else: nil
  end

  @doc "The id the shared world is registered under."
  @spec id(module()) :: atom()
  def id(project), do: Declare.short_name(project)
end
