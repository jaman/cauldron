defmodule Cauldron2D.Projection.Canvas.Native do
  @moduledoc """
  Lays stamps onto a canvas in C (`c_src/canvas_nif.c`), for
  `Cauldron2D.Projection.Canvas.settled/2`. `available?/0` says whether the library built
  and loaded; where it did not, `Canvas` lays them down in Elixir.
  """

  @on_load :load_nif

  @doc false
  def load_nif do
    "canvas_nif"
    |> Cauldron2D.Nifs.path()
    |> :erlang.load_nif(0)
    |> then(&:persistent_term.put({__MODULE__, :native}, &1 == :ok))
  end

  @doc "Whether the library is loaded and stamps are laid down in C."
  @spec available?() :: boolean()
  def available?, do: :persistent_term.get({__MODULE__, :native}, false)

  @doc """
  `base`, `width` by `height` pixels of RGBA, with `stamps` laid on it in order. A stamp is
  `{packed, x, y, opacity}`: its runs as `Cauldron2D.Projection.Canvas.packed/1` packs
  them, the canvas pixel its top-left corner goes on, and how much of it covers what is
  beneath, `1.0` copying it and less mixing it in.
  """
  @spec composite(binary(), pos_integer(), pos_integer(), [
          {binary(), integer(), integer(), float()}
        ]) :: binary()
  def composite(_base, _width, _height, _stamps), do: :erlang.nif_error(:not_loaded)
end
