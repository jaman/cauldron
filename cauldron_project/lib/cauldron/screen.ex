defmodule Cauldron.Screen do
  @moduledoc """
  A screen: elements drawn over a scene, each showing a value computed from the world on
  every frame, so no rule sets them.

      defmodule Emberwick.Hud do
        use Cauldron.Screen

        number :warmth, value: game.warmth, digits: 2, anchor: :top_left, offset: {6, 6}, label: "WARMTH "
        repeat :lives, art: :heart, count: game.lives, anchor: :bottom_left, offset: {6, -6}
        bar :night, value: game.night_left, max: 900, anchor: :top_right, offset: {-6, 6}, size: {60, 4}
        dialogue :talk, anchor: :bottom, offset: {0, -8}
        text :hint, value: "PRESS E", anchor: :center, visible: false
      end

  | Element | Shows |
  | --- | --- |
  | `text` | `value:`, in a pixel font (`font: :small` or `:large`), `color:` |
  | `number` | `value:` with `digits:` (padded with zeros) and a `label:` before it |
  | `picture` | `art:` and `animation:` from the project's art |
  | `repeat` | `art:` drawn `count:` times, `spacing:` pixels apart |
  | `bar` | `value:` against `max:`, `size: {w, h}`, `color:` and `back:`, `direction: :right` or `:up` |
  | `panel` | `art:` stretched to `size:` by nine slices |
  | `menu` | `items: [key: "Label"]`; the dialogue keys move and pick; picking raises `signal(key)`; `close: [action]`, the actions that close it with nothing picked |
  | `dialogue` | the speaker's name and the line on screen, and a choice's options |
  | `minimap` | the scene's tiles in their colors, `size: {w, h}` pixels, the players' things marked |

  Every element takes `anchor:` (as `Cauldron2D.Screen` anchors: `:top_left`, `:top`,
  `:top_right`, `:left`, `:center`, `:right`, `:bottom_left`, `:bottom`,
  `:bottom_right`), `offset: {x, y}` in pixels, and `visible:`, an expression; an
  element with `visible: false` waits for `show_element`. Values are expressions of
  `game`, `world` and `player` (the player looking), with palette values called by name.
  """

  alias Cauldron.Project.Declare
  alias Cauldron.Rules.{Build, Compiler}

  @elements [:text, :number, :picture, :repeat, :bar, :panel, :menu, :dialogue, :minimap]
  @expressions [:value, :count, :max, :visible]

  defmacro __using__(opts) do
    quote do
      import Cauldron.Screen,
        only: unquote(Enum.map(@elements, &{&1, 2}) ++ [dialogue: 1, minimap: 1])

      Module.register_attribute(__MODULE__, :cauldron_elements, accumulate: true)
      Module.register_attribute(__MODULE__, :palette, [])
      Module.register_attribute(__MODULE__, :cauldron_palette, accumulate: true)
      @on_definition Cauldron.Rules.Palette
      @cauldron_options unquote(opts)
      @before_compile Cauldron.Screen
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    opts = Module.get_attribute(env.module, :cauldron_options)
    declared = env.module |> Module.get_attribute(:cauldron_elements) |> Enum.reverse()
    ctx = Compiler.context(env, Build.palette(env, Keyword.get(opts, :palettes, [])))

    {elements, ctx} =
      Enum.map_reduce(declared, ctx, fn {kind, name, element_opts, line}, ctx ->
        ctx = %{ctx | env: %{ctx.env | line: line}}

        {values, ctx} =
          element_opts
          |> Keyword.take(@expressions)
          |> Enum.reject(fn {key, value} -> key == :visible and value == false end)
          |> Enum.map_reduce(ctx, fn {key, expression}, ctx ->
            {index, ctx} =
              Compiler.value(expression, %{ctx | bound: MapSet.new([:player])}, [:player])

            {{key, index}, ctx}
          end)

        fixed =
          element_opts
          |> Keyword.drop(@expressions)
          |> Map.new(fn {key, ast} -> {key, literal(ast, {env.file, line})} end)

        hidden = Keyword.get(element_opts, :visible) == false
        {%{kind: kind, name: name, values: Map.new(values), opts: fixed, hidden: hidden}, ctx}
      end)

    quote do
      @doc false
      def __cauldron__(:role), do: :screen
      def __cauldron__(:elements), do: unquote(Macro.escape(elements))
      def __cauldron__(:rules), do: []

      unquote(Build.defs([], ctx))
    end
  end

  for kind <- @elements -- [:dialogue, :minimap] do
    @doc "A `#{kind}` element."
    defmacro unquote(kind)(name, opts) do
      kind = unquote(kind)
      line = __CALLER__.line

      quote(
        do:
          @cauldron_elements(
            {unquote(kind), unquote(name), unquote(Macro.escape(opts)), unquote(line)}
          )
      )
    end
  end

  @doc "A `dialogue` element."
  defmacro dialogue(name, opts \\ []) do
    line = __CALLER__.line

    quote(
      do:
        @cauldron_elements({:dialogue, unquote(name), unquote(Macro.escape(opts)), unquote(line)})
    )
  end

  @doc "A `minimap` element."
  defmacro minimap(name, opts \\ []) do
    line = __CALLER__.line

    quote(
      do:
        @cauldron_elements({:minimap, unquote(name), unquote(Macro.escape(opts)), unquote(line)})
    )
  end

  defp literal({:{}, _meta, elements}, at),
    do: elements |> Enum.map(&literal(&1, at)) |> List.to_tuple()

  defp literal({a, b}, at), do: {literal(a, at), literal(b, at)}
  defp literal(list, at) when is_list(list), do: Enum.map(list, &literal(&1, at))
  defp literal({:-, _meta, [number]}, _at) when is_number(number), do: -number

  defp literal(value, _at) when is_atom(value) or is_number(value) or is_binary(value), do: value

  defp literal(ast, at),
    do:
      Declare.fail!(
        at,
        "#{Macro.to_string(ast)} is not a literal; only value:, count:, max: and visible: take expressions"
      )
end
