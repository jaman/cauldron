defmodule Cauldron.Hearth.HistoryTest do
  use ExUnit.Case, async: true

  alias Cauldron.Hearth.{History, Patch}

  @after_text "alpha beta gamma"
  @undo %Patch{from: 6, to: 10, text: "BETA"}
  @entry %{file: "a.ex", patch: @undo, after: @after_text, label: "edit"}

  test "an entry applies as it is to the text it was made against" do
    assert History.locate(@entry, @after_text) == {:ok, @undo}
  end

  test "a change before the entry's text moves it" do
    assert History.locate(@entry, "an alpha beta gamma") ==
             {:ok, %Patch{from: 9, to: 13, text: "BETA"}}
  end

  test "a change after the entry's text leaves it" do
    assert History.locate(@entry, "alpha beta gamma delta") == {:ok, @undo}
  end

  test "a change to the entry's text makes it stale" do
    assert History.locate(@entry, "alpha bet gamma") == :stale
  end
end
