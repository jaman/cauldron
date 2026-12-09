defmodule Cauldron.Project.Declare do
  @moduledoc """
  What every Cauldron DSL shares: declarations kept in module attributes, read back
  through `__cauldron__/1`, and a wrong declaration reported as a `CompileError` at
  its own file and line.

      Cauldron.Project.Declare.fail!(__CALLER__, "a kind has one look")
  """

  @doc "Raises a `CompileError` at `where` (a `Macro.Env` or a `{file, line}`) with `message`."
  @spec fail!(Macro.Env.t() | {String.t(), non_neg_integer()}, String.t()) :: no_return()
  def fail!(%Macro.Env{file: file, line: line}, message), do: fail!({file, line}, message)

  def fail!({file, line}, message),
    do: raise(CompileError, file: file, line: line, description: message)

  @doc "Raises a `CompileError` at `where` unless `condition` holds."
  @spec check!(boolean(), Macro.Env.t() | {String.t(), non_neg_integer()}, String.t()) :: :ok
  def check!(true, _where, _message), do: :ok
  def check!(false, where, message), do: fail!(where, message)

  @doc "`{file, line}` of `env`, for a check made when the module body runs."
  @spec at(Macro.Env.t()) :: {String.t(), non_neg_integer()}
  def at(%Macro.Env{file: file, line: line}), do: {file, line}

  @doc "The module an alias or atom names in `env`, or `nil` when `ast` is neither."
  @spec module(Macro.t(), Macro.Env.t()) :: module() | nil
  def module({:__aliases__, _meta, _parts} = ast, env), do: Macro.expand(ast, env)
  def module(atom, _env) when is_atom(atom) and atom not in [nil, true, false], do: atom
  def module(_ast, _env), do: nil

  @doc "Whether `module` is compiled and declares itself as `role` through `__cauldron__/1`."
  @spec is?(module(), atom()) :: boolean()
  def is?(module, role) do
    Code.ensure_compiled(module) == {:module, module} and
      function_exported?(module, :__cauldron__, 1) and module.__cauldron__(:role) == role
  end

  @doc "The last part of `module`'s name, underscored: `Cauldron.Abilities.MovesStraight` is `:moves_straight`."
  @spec short_name(module()) :: atom()
  def short_name(module),
    do: module |> Module.split() |> List.last() |> Macro.underscore() |> String.to_atom()
end
