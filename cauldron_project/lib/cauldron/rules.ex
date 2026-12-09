defmodule Cauldron.Rules do
  @moduledoc """
  A rules module: rules, each a comprehension over things with the world passed along.

      defmodule Emberwick.Rules do
        use Cauldron.Rules

        alias Emberwick.{Ember, Hearth, Keeper}

        rule "embers fall" do
          on every(3.0)
          make Ember, at: random_point(:square)
        end

        rule "pick up an ember" do
          on touch_starts(keeper <- Keeper, ember <- Ember)
          where not keeper.carrying
          set keeper, carrying: true
          destroy ember
        end
      end

  A rule's lines are `Cauldron.Rules.Compiler`'s; its trigger is one of
  `Cauldron.Rules.Build`'s, or none, for a rule run every tick. `world` names the world
  and `game` its globals. Rules run top to bottom.

  ## Options

    * `:palettes` — palette modules (`Cauldron.Rules.Palette`) whose entries the rules
      call by name, after the built-in ones (`Cauldron.Rules.Actions`,
      `Cauldron.Rules.Values`, and the abilities' own)

  ## Groups

  `group :night do ... end` holds rules that `group_off(:night)` stops and
  `group_on(:night)` starts again. `group :night, on: false do ... end` starts stopped.

  A function of the module marked `@palette` (`Cauldron.Rules.Palette`) is an entry its
  rules call by name.
  """

  alias Cauldron.Project.Declare
  alias Cauldron.Rules.{Build, Compiler}

  defmacro __using__(opts) do
    palettes = Keyword.get(opts, :palettes, [])

    quote do
      import Cauldron.Rules, only: [rule: 2, group: 2, group: 3]
      Module.register_attribute(__MODULE__, :cauldron_rule_asts, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_groups, accumulate: true)
      Module.register_attribute(__MODULE__, :palette, [])
      Module.register_attribute(__MODULE__, :cauldron_palette, accumulate: true)
      @on_definition Cauldron.Rules.Palette
      @cauldron_palettes unquote(palettes)
      @cauldron_group nil
      @before_compile Cauldron.Rules
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    declared = env.module |> Module.get_attribute(:cauldron_rule_asts) |> Enum.reverse()
    palettes = Module.get_attribute(env.module, :cauldron_palettes)
    ctx = Compiler.context(env, Build.palette(env, palettes))
    {descriptions, bodies, ctx} = Build.rules(declared, ctx, nil)
    groups = env.module |> Module.get_attribute(:cauldron_groups) |> Map.new()

    quote do
      @doc false
      def __cauldron__(:role), do: :rules
      def __cauldron__(:rules), do: unquote(Macro.escape(descriptions))
      def __cauldron__(:groups), do: unquote(Macro.escape(groups))
      def __cauldron__(:palettes), do: unquote(palettes)

      @doc false
      def __palette__, do: Enum.reverse(@cauldron_palette)

      unquote(Build.defs(bodies, ctx))
    end
  end

  @doc "Declares a rule."
  defmacro rule(name, do: block) do
    Declare.check!(
      is_binary(name),
      __CALLER__,
      "a rule is named by a string, got: #{Macro.to_string(name)}"
    )

    line = __CALLER__.line

    quote do
      Module.put_attribute(__MODULE__, :cauldron_rule_asts, %{
        name: unquote(name),
        body: unquote(Macro.escape(block)),
        line: unquote(line),
        group: @cauldron_group
      })
    end
  end

  @doc "Declares a group of rules, on unless `on: false`."
  defmacro group(name, opts \\ [], do: block) do
    Declare.check!(is_atom(name), __CALLER__, "a group is named by an atom")

    quote do
      @cauldron_groups {unquote(name), Keyword.get(unquote(opts), :on, true)}
      @cauldron_group unquote(name)
      unquote(block)
      @cauldron_group nil
    end
  end
end
