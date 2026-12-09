defmodule Cauldron.Family do
  @moduledoc """
  A family: a set of kinds that rules name as one.

      defmodule Emberwick.Creature do
        use Cauldron.Family, kinds: [Emberwick.Wisp, Emberwick.Brambling]
      end

  A generator, trigger or condition naming a family binds things of any of its kinds.
  """

  alias Cauldron.Project.Declare

  defmacro __using__(opts) do
    kinds =
      Keyword.get(opts, :kinds) ||
        Declare.fail!(__CALLER__, "use Cauldron.Family needs kinds: [...]")

    quote do
      @doc false
      def __cauldron__(:role), do: :family
      def __cauldron__(:kinds), do: unquote(kinds)
    end
  end
end
