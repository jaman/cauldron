defmodule Cauldron.Hearth.Element do
  @moduledoc """
  A statement of a module as the editor shows it: a call, with its arguments, its
  options and the statements of its `do` block, or (`call: nil`) code shown as its text.

  `id` names the statement within its file: the index of its module in the file, then
  its place among each block's statements, as in `"0:12.3"`. `range` is the statement's
  bytes in the file, `{from, to}`; `line`, `end_line` and `column` (characters, from 1)
  are where it starts and ends.

  `args` are the positional arguments and `opts` the trailing keyword options, each a
  `Cauldron.Hearth.Element.Arg`. `block` is the statements of the `do` block, or `nil`
  when the call has none.
  """

  alias Cauldron.Hearth.Element.Arg

  @enforce_keys [:id, :range, :line, :end_line, :column, :text]
  defstruct [
    :id,
    :call,
    :range,
    :line,
    :end_line,
    :column,
    :text,
    :ast,
    args: [],
    opts: [],
    block: nil
  ]

  @type range :: {non_neg_integer(), non_neg_integer()}

  @type t :: %__MODULE__{
          id: String.t(),
          call: atom() | nil,
          range: range(),
          line: pos_integer(),
          end_line: pos_integer(),
          column: pos_integer(),
          text: String.t(),
          ast: Macro.t(),
          args: [Arg.t()],
          opts: [Arg.t()],
          block: [t()] | nil
        }

  @doc "The option `key`, or `nil`."
  @spec opt(t(), atom()) :: Arg.t() | nil
  def opt(%__MODULE__{opts: opts}, key), do: Enum.find(opts, &(&1.key == key))

  @doc "The literal value of option `key`, or `default` when it is missing or not a literal."
  @spec opt_value(t(), atom(), term()) :: term()
  def opt_value(element, key, default \\ nil) do
    case opt(element, key) do
      %Arg{value: {:ok, value}} -> value
      _other -> default
    end
  end

  @doc "The literal value of positional argument `index`, or `default`."
  @spec arg_value(t(), non_neg_integer(), term()) :: term()
  def arg_value(%__MODULE__{args: args}, index, default \\ nil) do
    case Enum.at(args, index) do
      %Arg{value: {:ok, value}} -> value
      _other -> default
    end
  end

  @doc "Every element in `elements` and in their blocks, depth first."
  @spec flatten([t()]) :: [t()]
  def flatten(elements),
    do: Enum.flat_map(elements, fn element -> [element | flatten(element.block || [])] end)

  defmodule Arg do
    @moduledoc """
    An argument or option of an element: its text, its bytes in the file, its value
    when it is a literal (`{:ok, value}`, else `:error`), and for an option its `key` and
    the bytes from the key to the end of the value.
    """

    @enforce_keys [:text, :range, :value]
    defstruct [:key, :key_range, :text, :range, :value, :ast, :line, :column]

    @type t :: %__MODULE__{
            key: atom() | nil,
            key_range: {non_neg_integer(), non_neg_integer()} | nil,
            text: String.t(),
            range: {non_neg_integer(), non_neg_integer()},
            value: {:ok, term()} | :error,
            ast: Macro.t(),
            line: pos_integer(),
            column: pos_integer()
          }
  end
end
