defmodule Cauldron.Rules.Palette do
  @moduledoc """
  Palette entries: public functions a rule can call by name, marked with `@palette`.

      defmodule Emberwick.Palette do
        use Cauldron.Rules.Palette

        @doc "Adds `amount` to the warmth and shows sparks rising from the thing."
        @palette :action
        @spec warm(Cauldron.Project.World.t(), Cauldron.Thing.t(), integer()) :: Cauldron.Project.World.t()
        def warm(world, thing, amount), do: ...
      end

  Every entry takes the world first. A rule calls it without the world:
  `warm keeper, 2`. The mark says what the entry is:

    * `:action` — a statement: returns the world
    * `:condition` — a test inside an expression: returns `true` or `false`
    * `:value` — a value inside an expression
    * `:draw` — a value that draws random numbers: returns `{value, world}`; a rule
      draws it before the statement it is in runs, left to right
    * `:generator` — what a generator binds, `thing <- nearest(Ember, keeper)`: a list
      of things

  A rules module (`Cauldron.Rules`) lists palette modules in `palettes:`; its own
  functions marked `@palette` are entries for its own rules.
  """

  alias Cauldron.Project.Declare

  @kinds [:action, :condition, :value, :draw, :generator]

  @type entry :: {atom(), non_neg_integer(), atom()}

  defmacro __using__(_opts) do
    quote do
      Module.register_attribute(__MODULE__, :palette, [])
      Module.register_attribute(__MODULE__, :cauldron_palette, accumulate: true)
      @on_definition Cauldron.Rules.Palette
      @before_compile Cauldron.Rules.Palette
    end
  end

  @doc false
  defmacro __before_compile__(_env) do
    quote do
      @doc false
      def __palette__, do: Enum.reverse(@cauldron_palette)
    end
  end

  @doc false
  def __on_definition__(env, kind, name, args, _guards, _body) do
    case Module.get_attribute(env.module, :palette) do
      nil ->
        :ok

      mark ->
        record(env, kind, name, args, mark)
        Module.delete_attribute(env.module, :palette)
    end
  end

  @doc """
  The entries of `modules`, keyed by `{name, arity}` as a rule calls them (without the
  world), each `{module, kind}`. A later module's entry replaces an earlier one's.
  """
  @spec entries([module()]) :: %{{atom(), non_neg_integer()} => {module(), atom()}}
  def entries(modules) do
    for module <- modules,
        Code.ensure_compiled!(module) == module,
        {name, arity, kind} <- module.__palette__(),
        into: %{},
        do: {{name, arity}, {module, kind}}
  end

  @doc "Whether `mark` is a palette kind."
  @spec kind?(term()) :: boolean()
  def kind?(mark), do: mark in @kinds

  defp record(env, :def, name, args, mark) when mark in @kinds and args != [] do
    defaults = Enum.count(args, &match?({:\\, _meta, _}, &1))
    most = length(args) - 1

    for arity <- (most - defaults)..most//1,
        do: Module.put_attribute(env.module, :cauldron_palette, {name, arity, mark})
  end

  defp record(env, kind, name, args, mark) do
    Declare.fail!(
      env,
      "@palette #{inspect(mark)} on #{kind} #{name}/#{length(args)}: an entry is a public function " <>
        "taking the world first, marked one of #{inspect(@kinds)}"
    )
  end
end
