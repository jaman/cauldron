defmodule Cauldron.Credits do
  @moduledoc """
  The people and work a game is made with, shown as a page from the game's title when
  the project names the module (`Cauldron.Project`'s `credits`).

      defmodule Emberwick.Credits do
        use Cauldron.Credits

        credit :models, "The keeper (the poppet), walking and standing",
          source: "imachine, project PF2eSF2e",
          license: "Tencent Hunyuan 3D 2.0 Community License"

        credit :code, "Cauldron", license: "AGPL-3.0-only"
        credit :thanks, "Everyone who played the first nights"
      end

  `credit group, what, options` adds a line under `group` (`:models`, `:art`, `:music`,
  `:instruments`, `:sounds`, `:code`, or any of the game's own), in the order written;
  options `:source`, `:license` and `:terms`. `__cauldron__(:credits)` gives the lines as
  data, and `rows/1` the page's rows (`Cauldron.Client.Hud` runs), a group's heading
  before its lines.
  """

  @groups [:models, :art, :music, :instruments, :sounds, :code]
  @heading {255, 216, 160}
  @quiet {170, 170, 170}

  @type line :: %{
          group: atom(),
          what: String.t(),
          source: String.t() | nil,
          license: String.t() | nil,
          terms: String.t() | nil
        }

  defmacro __using__(_opts) do
    quote do
      import Cauldron.Credits, only: [credit: 2, credit: 3]
      Module.register_attribute(__MODULE__, :cauldron_credits, accumulate: true)
      @before_compile Cauldron.Credits
    end
  end

  @doc false
  defmacro __before_compile__(_env) do
    quote do
      @doc false
      def __cauldron__(:role), do: :credits

      @doc false
      def __cauldron__(:credits), do: Enum.reverse(@cauldron_credits)
    end
  end

  @doc "A line naming `what` under `group`."
  defmacro credit(group, what, opts \\ []) do
    quote do
      @cauldron_credits %{
        group: unquote(group),
        what: unquote(what),
        source: Keyword.get(unquote(opts), :source),
        license: Keyword.get(unquote(opts), :license),
        terms: Keyword.get(unquote(opts), :terms)
      }
    end
  end

  @doc "The credits page of `module`: each group's heading, then its lines with their source and license."
  @spec rows(module()) :: [[Cauldron.Client.Hud.run()]]
  def rows(module) do
    module.__cauldron__(:credits)
    |> Enum.group_by(& &1.group)
    |> Enum.sort_by(fn {group, _lines} -> group_order(group) end)
    |> Enum.flat_map(fn {group, lines} ->
      [[{heading(group), @heading}]] ++ Enum.map(lines, &line_row/1) ++ [[""]]
    end)
  end

  defp group_order(group) do
    case Enum.find_index(@groups, &(&1 == group)) do
      nil -> {1, Atom.to_string(group)}
      index -> {0, index}
    end
  end

  defp heading(group),
    do: group |> Atom.to_string() |> String.replace("_", " ") |> String.upcase()

  defp line_row(line) do
    details = Enum.reject([line.source, line.license, line.terms], &is_nil/1)

    case details do
      [] -> [line.what]
      details -> [line.what, {" — " <> Enum.join(details, " · "), @quiet}]
    end
  end
end
