defmodule Cauldron.Kind do
  @moduledoc """
  A kind: a sort of thing, with a look, properties, abilities, collision layers, rules
  of its own and a state graph.

      defmodule Emberwick.Keeper do
        use Cauldron.Kind

        look :keeper
        ability Cauldron.Abilities.Walks, speed: 4.0
        property :carrying, :boolean, false
      end

  ## Declarations

    * `look art, options` — the art it is drawn with (`Cauldron.Art`), `nil` for a
      zone; option `:animation`, the one it starts in (default the art's first)
    * `model file, options` — the glTF or VRM model under the game's `priv/` it is drawn
      with in a 3D view; options `:clips`, each of its animations to a clip: the name of
      one of the model's own animations, or a glTF file whose first animation moves the
      same skeleton; `:height`, how many tiles tall it stands with its feet on the ground,
      or `:scale`, how many times its own size (default `1.0`)
    * `layers [layer]` — the collision layers its shapes are on, where a shape names
      none
    * `light reach:, color:, height:, while:` — the light its things give in a scene
      drawn lit, `reach` in tiles and `height` in stories; with `while: property`, only
      while that property is true
    * `property name, type, default` — a property, of a `Cauldron.Project.Type`; no
      property takes a name `Cauldron.Thing.reserved/0` lists
    * `ability module, settings` — an ability (`Cauldron.Ability`), stepped in the
      order the kind lists them
    * `per_player true` — one thing of the kind is made for each player who joins, and
      destroyed when they leave; the scene's line for the kind places each of them
    * `persist true` — its things go with the players to the next scene
    * `children do thing Kind, at: {dx, dy} end` — things made with each of its things,
      kept at those offsets from it
    * `rule name do ... end` — a rule run for each of its things, which the lines call
      `self` (`Cauldron.Rules`)
    * `state name, options do ... end` — a state of its state graph (below)

  ## States

      state :drift, animation: :drift do
        go :flee, when: touching?(self, Lantern)
        go :fade, when: game.night_left < 30 and chance(0.02)
      end

      state :flee, animation: :flee, seconds: 2.0, next: :drift

  A thing starts in the first state declared. Options: `:animation`, played on
  entering; `:seconds`, a time limit after which it goes to `:next` (`nil` to be
  destroyed). Inside the block: `go state, when: expression`, tried in order each tick;
  `entering do ... end` and `leaving do ... end`, lines run as it enters and leaves;
  and rules, run only while it is in the state.
  """

  alias Cauldron.Project.{Declare, Type}
  alias Cauldron.Rules.{Build, Compiler}

  defmacro __using__(_opts) do
    quote do
      import Cauldron.Kind,
        only: [
          look: 1,
          look: 2,
          model: 1,
          model: 2,
          layers: 1,
          property: 3,
          ability: 1,
          ability: 2,
          per_player: 1,
          persist: 1,
          children: 1,
          thing: 1,
          thing: 2,
          rule: 2,
          state: 1,
          state: 2,
          state: 3,
          go: 2,
          entering: 1,
          leaving: 1,
          light: 1
        ]

      Module.register_attribute(__MODULE__, :cauldron_properties, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_abilities, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_rule_asts, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_states, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_children, accumulate: true)
      Module.register_attribute(__MODULE__, :palette, [])
      Module.register_attribute(__MODULE__, :cauldron_palette, accumulate: true)
      @on_definition Cauldron.Rules.Palette
      @cauldron_look %{art: nil, animation: nil}
      @cauldron_model nil
      @cauldron_light nil
      @cauldron_layers []
      @cauldron_per_player false
      @cauldron_persist false
      @cauldron_state nil
      @cauldron_in_children false
      @before_compile Cauldron.Kind
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    module = env.module
    palette = Build.palette(env, [])
    rule_asts = module |> Module.get_attribute(:cauldron_rule_asts) |> Enum.reverse()
    states = module |> Module.get_attribute(:cauldron_states) |> Enum.reverse()
    ctx = Compiler.context(env, palette)
    {descriptions, bodies, ctx} = Build.rules(rule_asts, ctx, module)
    {graph, extra_bodies, ctx} = states_compiled(states, length(descriptions), ctx, module)
    properties = module |> Module.get_attribute(:cauldron_properties) |> Enum.reverse()
    abilities = module |> Module.get_attribute(:cauldron_abilities) |> Enum.reverse()
    children = module |> Module.get_attribute(:cauldron_children) |> Enum.reverse()
    look = Module.get_attribute(module, :cauldron_look)

    declared = %{
      look: look,
      model: Module.get_attribute(module, :cauldron_model),
      light: Module.get_attribute(module, :cauldron_light),
      layers: Module.get_attribute(module, :cauldron_layers),
      properties: properties,
      abilities: abilities,
      rules: descriptions,
      states: graph,
      per_player: Module.get_attribute(module, :cauldron_per_player),
      persist: Module.get_attribute(module, :cauldron_persist),
      children: children
    }

    quote do
      @doc false
      def __cauldron__(:role), do: :kind
      def __cauldron__(:kind), do: unquote(Macro.escape(declared))
      def __cauldron__(:rules), do: unquote(Macro.escape(descriptions))
      def __cauldron__(:fingerprint), do: unquote(:erlang.phash2(declared))

      unquote(Build.defs(bodies ++ extra_bodies, ctx))
    end
  end

  @doc "The art the kind is drawn with, and the animation it starts in."
  defmacro look(art, opts \\ []) do
    quote do
      @cauldron_look %{art: unquote(art), animation: Keyword.get(unquote(opts), :animation)}
    end
  end

  @doc "The model the kind is drawn with in a 3D scene."
  defmacro model(file, opts \\ []) do
    quote do
      @cauldron_model %{
        file: unquote(file),
        clips: Map.new(Keyword.get(unquote(opts), :clips, [])),
        scale: Keyword.get(unquote(opts), :scale, 1.0),
        height: Keyword.get(unquote(opts), :height)
      }
    end
  end

  @doc "The light its things give: `light reach: 4.0, color: \"#ffc070\", height: 1.0, while: :lit`."
  defmacro light(opts) do
    quote do
      @cauldron_light %{
        reach: Keyword.get(unquote(opts), :reach, 4.0) / 1,
        color: Cauldron.Project.Effects.color(Keyword.get(unquote(opts), :color, "#ffd8a0")),
        height: Keyword.get(unquote(opts), :height, 1.0) / 1,
        while: Keyword.get(unquote(opts), :while)
      }
    end
  end

  @doc "The collision layers the kind's shapes are on."
  defmacro layers(names) do
    quote do: @cauldron_layers(unquote(names))
  end

  @doc "Declares a property."
  defmacro property(name, type, default) do
    line = __CALLER__.line

    quote do
      Cauldron.Kind.__property__(
        __MODULE__,
        unquote(name),
        unquote(type),
        unquote(default),
        {__ENV__.file, unquote(line)}
      )
    end
  end

  @doc "Gives the kind an ability with settings."
  defmacro ability(module, settings \\ []) do
    line = __CALLER__.line

    quote do
      Cauldron.Kind.__ability__(
        __MODULE__,
        unquote(module),
        unquote(settings),
        {__ENV__.file, unquote(line)}
      )
    end
  end

  @doc "Whether one thing of the kind is made for each player: `per_player true`."
  defmacro per_player(on?) do
    quote do: @cauldron_per_player(unquote(on?))
  end

  @doc "Whether its things go to the next scene with the players: `persist true`."
  defmacro persist(on?) do
    quote do: @cauldron_persist(unquote(on?))
  end

  @doc "Things made and kept with each thing of the kind."
  defmacro children(do: block) do
    quote do
      @cauldron_in_children true
      unquote(block)
      @cauldron_in_children false
    end
  end

  @doc "A child thing, inside `children`: `thing Lantern, at: {0.3, -0.2}`."
  defmacro thing(kind, fields \\ []) do
    line = __CALLER__.line

    quote do
      unquote(Declare).check!(
        @cauldron_in_children,
        {__ENV__.file, unquote(line)},
        "a kind places things inside children do ... end"
      )

      @cauldron_children %{kind: unquote(kind), fields: unquote(fields)}
    end
  end

  @doc "A rule run for each thing of the kind, its lines calling the thing `self`."
  defmacro rule(name, do: block) do
    line = __CALLER__.line
    Declare.check!(is_binary(name), __CALLER__, "a rule is named by a string")

    quote do
      @cauldron_rule_asts %{
        name: unquote(name),
        body: unquote(Macro.escape(block)),
        line: unquote(line),
        group: @cauldron_state && {:state, @cauldron_state}
      }
    end
  end

  @doc "A state of the kind's state graph."
  defmacro state(name, opts \\ [], block \\ [do: nil]) do
    line = __CALLER__.line

    {opts, body} =
      if Keyword.has_key?(opts, :do),
        do: {[], Keyword.get(opts, :do)},
        else: {opts, Keyword.get(block, :do)}

    quote do
      unquote(Declare).check!(
        @cauldron_state == nil,
        {__ENV__.file, unquote(line)},
        "states do not nest"
      )

      @cauldron_state unquote(name)
      @cauldron_transitions []
      @cauldron_entering nil
      @cauldron_leaving nil
      unquote(body)

      @cauldron_states %{
        name: unquote(name),
        opts: unquote(opts),
        transitions: Enum.reverse(@cauldron_transitions),
        entering: @cauldron_entering,
        leaving: @cauldron_leaving,
        line: unquote(line)
      }

      @cauldron_state nil
    end
  end

  @doc "A transition of the state around it, taken when `when:` holds."
  defmacro go(target, when: condition) do
    quote do
      @cauldron_transitions [
        {unquote(target), unquote(Macro.escape(condition))} | @cauldron_transitions
      ]
    end
  end

  @doc "Lines run as the thing enters the state around it."
  defmacro entering(do: block) do
    quote do: @cauldron_entering(unquote(Macro.escape(block)))
  end

  @doc "Lines run as the thing leaves the state around it."
  defmacro leaving(do: block) do
    quote do: @cauldron_leaving(unquote(Macro.escape(block)))
  end

  @doc false
  def __property__(module, name, type, default, at) do
    Declare.check!(is_atom(name), at, "a property is named by an atom")

    Declare.check!(
      name not in Cauldron.Thing.reserved(),
      at,
      "#{inspect(name)} is a name the runtime keeps on every thing"
    )

    Declare.check!(Type.type?(type), at, "#{inspect(type)} is not a type")

    Declare.check!(
      Type.valid?(type, default),
      at,
      "property #{inspect(name)} is #{Type.describe(type)}, its default is #{inspect(default)}"
    )

    Module.put_attribute(module, :cauldron_properties, %{name: name, type: type, default: default})
  end

  @doc false
  def __ability__(module, ability, settings, at) do
    Declare.check!(
      Code.ensure_compiled(ability) == {:module, ability},
      at,
      "#{inspect(ability)} is not a module"
    )

    Declare.check!(
      function_exported?(ability, :step, 4),
      at,
      "#{inspect(ability)} is not a Cauldron.Ability"
    )

    known = Enum.map(ability.settings(), &elem(&1, 0))

    for {key, _value} <- settings,
        do:
          Declare.check!(
            key in known,
            at,
            "#{inspect(ability)} has no setting #{inspect(key)}; it has #{inspect(known)}"
          )

    Module.put_attribute(module, :cauldron_abilities, {ability, settings})
  end

  defp states_compiled([], _next, ctx, _module), do: {nil, [], ctx}

  defp states_compiled(states, next, ctx, module) do
    {compiled, {bodies, ctx, _next}} =
      Enum.map_reduce(states, {[], ctx, next}, fn state, {bodies, ctx, next} ->
        ctx = %{ctx | env: %{ctx.env | line: state.line}}

        {transitions, ctx} =
          Enum.map_reduce(state.transitions, ctx, fn {target, condition}, ctx ->
            {index, ctx} = Compiler.value(condition, %{ctx | bound: MapSet.new([:self])}, [:self])
            {{target, index}, ctx}
          end)

        {entering, bodies, ctx, next} = block_rule(state.entering, bodies, ctx, next, module)
        {leaving, bodies, ctx, next} = block_rule(state.leaving, bodies, ctx, next, module)

        description = %{
          animation: Keyword.get(state.opts, :animation),
          seconds: Keyword.get(state.opts, :seconds),
          next: Keyword.get(state.opts, :next),
          transitions: transitions,
          entering: entering,
          leaving: leaving
        }

        {{state.name, description}, {bodies, ctx, next}}
      end)

    names = Enum.map(states, & &1.name)
    {%{first: hd(names), order: names, states: Map.new(compiled)}, Enum.reverse(bodies), ctx}
  end

  defp block_rule(nil, bodies, ctx, next, _module), do: {nil, bodies, ctx, next}

  defp block_rule(block, bodies, ctx, next, _module) do
    ctx = %{ctx | things: MapSet.new([:self]), bound: MapSet.new()}
    {body, ctx} = Compiler.body(Compiler.block_lines(block), [:self], ctx)
    {next, [{next, body} | bodies], ctx, next + 1}
  end
end
