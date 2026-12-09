defmodule Cauldron.Audio.BusesTest do
  use ExUnit.Case, async: true

  alias Cauldron.Audio.Buses

  @nine_db :math.pow(10, -9.0 / 20)

  defp ducked(now),
    do: Buses.new(ducks: [{:music, :voice, -9.0}]) |> Buses.sound(:voice, {:until, 1_000}, now)

  test "a voice ducks the music fully once the attack is over, and not before it starts" do
    buses = ducked(0)
    assert Buses.level(buses, :music, 0) == 0.35
    assert_in_delta Buses.level(buses, :music, 500), 0.35 * @nine_db, 1.0e-9
  end

  test "the music eases back over the release after the voice ends" do
    buses = ducked(0)
    assert_in_delta Buses.level(buses, :music, 1_150), 0.35 * (1 - (1 - @nine_db) * 0.5), 1.0e-9
    assert Buses.level(buses, :music, 1_300) == 0.35
  end

  test "the deepest of several duckings wins" do
    buses =
      Buses.new(ducks: [{:music, :voice, -9.0}, {:music, :effects, -3.0}])
      |> Buses.sound(:effects, {:until, 1_000}, 0)
      |> Buses.sound(:voice, {:until, 1_000}, 0)

    assert_in_delta Buses.level(buses, :music, 500), 0.35 * @nine_db, 1.0e-9
  end

  test "a held sound ducks until it is stopped" do
    buses = Buses.new() |> Buses.sound(:voice, {:held, :line}, 0)
    assert_in_delta Buses.level(buses, :music, 10_000), 0.35 * @nine_db, 1.0e-9
    buses = Buses.stop(buses, :line, 10_000)
    assert Buses.level(buses, :music, 10_300) == 0.35
  end

  test "a snapshot scales a bus's level and sets its cutoff" do
    buses = Buses.new() |> Buses.snapshot(%{effects: [level: 0.5, cutoff: 900]})
    assert Buses.level(buses, :effects, 0) == 0.425
    assert Buses.cutoff(buses, :effects) == 900.0
    assert Buses.cutoff(buses, :music) == nil
  end
end
