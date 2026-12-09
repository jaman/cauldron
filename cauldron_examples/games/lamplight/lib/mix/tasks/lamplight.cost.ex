defmodule Mix.Tasks.Lamplight.Cost do
  @shortdoc "Time each view of the lamplit square under each lighting setting"

  @moduledoc """
  Draws the square in every projection, unlit and lit under a range of
  `Lamplight.Settings`, with a lantern and a torch on the move and the player's knight
  behind a house, kept in sight as the setting asks, and prints how many milliseconds a
  picture takes.

      mix lamplight.cost
      mix lamplight.cost --size 480x320 --runs 15

  `--size` is the picture in pixels, default `320x200`, drawn at the atlas's own 32 pixels
  a tile; `--runs` is how many pictures are timed for each, default `9`. Each cell shows
  the first picture, which bakes whatever light map that setting has not baked yet, and
  the median of the rest.
  """

  use Mix.Task

  alias Cauldron2D.Projection.{FirstPerson, Iso, Mode7, Oblique}
  alias Cauldron2D.Surface
  alias Lamplight.{Art, Legend, Lights, Settings}

  @flags [size: :string, runs: :integer]

  @impl Mix.Task
  def run(argv) do
    Mix.Task.run("app.start")
    {flags, _rest, _invalid} = OptionParser.parse(argv, strict: @flags)
    size = sized(Keyword.get(flags, :size, "320x200"))
    runs = Keyword.get(flags, :runs, 9)
    Art.install()
    Legend.install()

    Mix.shell().info(
      "#{elem(size, 0)}x#{elem(size, 1)} pixels, first picture / median of #{runs}, ms\n"
    )

    Mix.shell().info(row("", Enum.map(cases(), &elem(&1, 0))))

    for {name, draw} <- projections(size) do
      timings = for {_label, settings} <- cases(), do: timed(draw, settings, runs)
      Mix.shell().info(row(name, timings))
    end
  end

  defp sized(text) do
    [width, height] = text |> String.split("x") |> Enum.map(&String.to_integer/1)
    {width, height}
  end

  defp cases do
    [
      {"unlit", %Settings{lit: false, reveal: :off}},
      {"default", %Settings{}},
      {"live on map", %Settings{live_on: :map}},
      {"no shadows", %Settings{shadows: false}},
      {"16 nearest", %Settings{resolution: 16, filter: :nearest}},
      {"1 sample", %Settings{resolution: 1}},
      {"one ambient", %Settings{ambient: :world}},
      {"lamps off", %Settings{lamps: 0.0}},
      {"fade", %Settings{reveal: :fade}},
      {"cutaway", %Settings{reveal: :cutaway}}
    ]
  end

  defp focus, do: {7.5, 9.4}

  defp moving, do: [Lights.lantern(focus()), Lights.torch({12.5, 9.2})]

  defp movers,
    do: [{:walker_forest, {12.5, 9.2}, 0.0}, {:walker_crimson, focus(), 1.2, %{reveal: true}}]

  defp projections({width, height} = size) do
    [
      {"top", &top(&1, size)},
      {"oblique", &Oblique.compose(Art.name(), around(size, &1, focus: focus()))},
      {"iso", &Iso.compose(Art.name(), around(size, &1, focus: focus()))},
      {"mode 7",
       &Mode7.render(Art.name(), around(size, &1, position: {4.5, 8.5}, heading: 0.0, eye: 1.6))},
      {"first person",
       &FirstPerson.render(Art.name(), around(size, &1, position: {3.5, 8.5}, heading: 0.1))},
      {"iso #{div(width, 2)}x#{div(height, 2)}",
       &Iso.compose(Art.name(), around({div(width, 2), div(height, 2)}, &1, focus: focus()))}
    ]
  end

  defp around(size, {lighting, reveal}, placed),
    do:
      [cell: &Legend.cell/1, size: size, movers: movers(), lighting: lighting, reveal: reveal] ++
        placed

  defp top({lighting, _reveal}, {width, height}) do
    {columns, count} = {div(width, 32), div(height, 32)}
    {fx, fy} = focus()
    {ox, oy} = {floor(fx) - div(columns, 2), floor(fy) - div(count, 2)}

    rows =
      for y <- oy..(oy + count - 1), do: for(x <- ox..(ox + columns - 1), do: Legend.cell({x, y}))

    Surface.compose(Art.name(), rows, [],
      lighting: lighting,
      origin: {ox, oy},
      cell: &Legend.cell/1
    )
  end

  defp timed(draw, settings, runs) do
    drawn = {Lights.lighting(settings, moving()), Settings.reveal(settings)}
    {first, _picture} = :timer.tc(fn -> draw.(drawn) end)

    times =
      for _run <- 1..runs do
        {micros, _picture} = :timer.tc(fn -> draw.(drawn) end)
        micros
      end

    "#{milliseconds(first)} / #{milliseconds(median(times))}"
  end

  defp median(times), do: times |> Enum.sort() |> Enum.at(div(length(times), 2))

  defp milliseconds(micros), do: :erlang.float_to_binary(micros / 1000, decimals: 1)

  defp row(name, cells) do
    String.pad_trailing(name, 14) <> Enum.map_join(cells, "", &String.pad_leading(&1, 14))
  end
end
