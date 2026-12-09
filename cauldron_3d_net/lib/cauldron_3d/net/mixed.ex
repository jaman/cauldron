defmodule Cauldron3D.Net.Mixed do
  @moduledoc """
  The `Cauldron.Net.Drawer` of a game with both 2D and 3D scenes, as a project's are: a
  scene with a `:gpu` goes to the client as `Cauldron3D.Net.Drawer` sends it, drawn on a
  canvas behind the page's own, with only its screen drawn on the page's canvas over it
  (`Cauldron2D.Net.Drawer.screen/2`); any other scene goes as `Cauldron2D.Net.Drawer`
  sends it.

      Cauldron2D.Net.Serve.start(Emberwick.Client, port: 4401, drawer: Cauldron3D.Net.Mixed)

  When the client goes from one kind of scene to the other it is pushed `"see_through"`
  with `%{on: true}` for a 3D scene and `%{on: false}` for a 2D one: the page's canvas
  clears where the 3D picture shows. The pane the client reports is the 2D one, in tiles;
  a 3D scene is drawn at its `:gpu_size`, shaped as the pane is. Options are both
  drawers' own.
  """

  @behaviour Cauldron.Net.Drawer

  alias Cauldron2D.Net.Drawer, as: Flat
  alias Cauldron3D.Net.Drawer, as: Deep

  @tile 32

  defstruct [:flat, :deep, three_d?: nil]

  @type t :: %__MODULE__{flat: Flat.t(), deep: Deep.t(), three_d?: boolean() | nil}

  @impl Cauldron.Net.Drawer
  def open(game, opts) do
    {flat, flat_pushes} = Flat.open(game, opts)
    {deep, deep_pushes} = Deep.open(game, opts)
    {%__MODULE__{flat: flat, deep: deep}, flat_pushes ++ deep_pushes}
  end

  @impl Cauldron.Net.Drawer
  def changed(drawer, game, message) do
    case Deep.changed(drawer.deep, game, message) do
      {:ok, deep, pushes} -> {:ok, %{drawer | deep: deep}, pushes}
      :unknown -> flat_changed(drawer, game, message)
    end
  end

  @impl Cauldron.Net.Drawer
  def pane(drawer, {columns, rows} = pane) when columns > 0 and rows > 0,
    do: %{
      drawer
      | flat: Flat.pane(drawer.flat, pane),
        deep: Deep.pane(drawer.deep, {columns * @tile, rows * @tile})
    }

  def pane(drawer, pane), do: %{drawer | flat: Flat.pane(drawer.flat, pane)}

  @impl Cauldron.Net.Drawer
  def draw(drawer, props) do
    if Keyword.get(props, :gpu), do: drawn_deep(drawer, props), else: drawn_flat(drawer, props)
  end

  @impl Cauldron.Net.Drawer
  def world_at(drawer, props, fraction) do
    if Keyword.get(props, :gpu),
      do: Deep.world_at(drawer.deep, props, fraction),
      else: Flat.world_at(drawer.flat, props, fraction)
  end

  defp drawn_deep(drawer, props) do
    {deep, deep_pushes} = Deep.draw(drawer.deep, props)
    {flat, flat_pushes} = Flat.screen(drawer.flat, props)
    {see, drawer} = switched(%{drawer | deep: deep, flat: flat}, true)
    {drawer, see ++ deep_pushes ++ flat_pushes}
  end

  defp drawn_flat(drawer, props) do
    {flat, pushes} = Flat.draw(drawer.flat, props)
    {see, drawer} = switched(%{drawer | flat: flat}, false)
    {drawer, see ++ pushes}
  end

  @impl Cauldron.Net.Drawer
  def close(drawer, game) do
    Deep.close(drawer.deep, game)
    Flat.close(drawer.flat, game)
  end

  @impl Cauldron.Net.Drawer
  def color(name), do: Flat.color(name)

  @impl Cauldron.Net.Drawer
  def local(game, push), do: Flat.local(game, push) ++ Deep.local(game, push)

  @impl Cauldron.Net.Drawer
  def browser do
    deep = Deep.browser()
    static = Application.app_dir(:cauldron_3d_net, "priv/static")

    %{
      scripts: [
        {"cauldron3d.js", Path.join(static, "cauldron3d.js")},
        {"cauldron3d_mixed.js", Path.join(static, "cauldron3d_mixed.js")}
      ],
      head: deep.head,
      params: deep.params
    }
  end

  @impl Cauldron.Net.Drawer
  def reader(opts), do: %{flat: Flat.reader(opts), deep: Deep.reader(opts)}

  @impl Cauldron.Net.Drawer
  def read(reader, event, payload, link) do
    case Deep.read(reader.deep, event, payload, link) do
      {:ok, deep} ->
        {:ok, %{reader | deep: deep}}

      :unknown ->
        case Flat.read(reader.flat, event, payload, link) do
          {:ok, flat} -> {:ok, %{reader | flat: flat}}
          other -> other
        end
    end
  end

  @impl Cauldron.Net.Drawer
  def remote(remote, message) do
    case Deep.remote(remote, message) do
      :unknown -> Flat.remote(remote, message)
      answered -> answered
    end
  end

  defp flat_changed(drawer, game, message) do
    case Flat.changed(drawer.flat, game, message) do
      {:ok, flat, pushes} -> {:ok, %{drawer | flat: flat}, pushes}
      other -> other
    end
  end

  defp switched(%{three_d?: three_d?} = drawer, three_d?), do: {[], drawer}

  defp switched(drawer, three_d?),
    do: {[{"see_through", %{on: three_d?}}], %{drawer | three_d?: three_d?}}
end
