defmodule Cauldron.Hearth.Web.Commands do
  @moduledoc """
  The command palette's commands: every editor command by name with its key, and
  opening each module of the game. A query keeps the commands whose name holds each of
  its words.

      Cauldron.Hearth.Web.Commands.list(summary, "open keep")
  """

  @type command :: %{
          label: String.t(),
          key: String.t(),
          run: {:event, String.t(), map()},
          id: String.t()
        }

  @doc "The commands matching `query`, editor commands first."
  @spec list(map(), String.t()) :: [command()]
  def list(summary, query) do
    words = query |> String.downcase() |> String.split()

    (editor() ++ modules(summary))
    |> Enum.filter(fn {label, _key, _run} ->
      Enum.all?(words, &String.contains?(String.downcase(label), &1))
    end)
    |> Enum.map(fn {label, key, run} -> %{label: label, key: key, run: run, id: encode(run)} end)
  end

  @doc "The command an id from `list/2` names."
  @spec decode(String.t()) :: {:event, String.t(), map()}
  def decode(id), do: id |> Base.url_decode64!() |> :erlang.binary_to_term([:safe])

  defp encode(run), do: run |> :erlang.term_to_binary() |> Base.url_encode64()

  defp editor do
    [
      {"Save all", "⌘S", {:event, "save", %{}}},
      {"Undo", "⌘Z", {:event, "undo", %{}}},
      {"Redo", "⇧⌘Z", {:event, "redo", %{}}},
      {"Scene workspace", "1", {:event, "workspace", %{"to" => "scene"}}},
      {"Rules workspace", "2", {:event, "workspace", %{"to" => "rules"}}},
      {"Code workspace", "3", {:event, "workspace", %{"to" => "code"}}},
      {"Play workspace", "4 or F5", {:event, "workspace", %{"to" => "play"}}},
      {"Show or hide the code pane", "⌘J", {:event, "toggle_code", %{}}},
      {"Add a rule", "", {:event, "add_rule", %{}}},
      {"Import a level", "", {:event, "import_open", %{}}},
      {"Pause or resume the game", "", {:event, "play", %{"do" => "toggle"}}},
      {"Step one tick", "", {:event, "play", %{"do" => "step"}}},
      {"Restart the scene", "", {:event, "play", %{"do" => "restart_scene"}}},
      {"Restart the round", "", {:event, "play", %{"do" => "restart_round"}}},
      {"Go back 1 second", "", {:event, "rewind", %{"seconds" => "1"}}},
      {"Go back 5 seconds", "", {:event, "rewind", %{"seconds" => "5"}}},
      {"Turn the trace on", "", {:event, "trace", %{"on" => "true"}}},
      {"Turn the trace off", "", {:event, "trace", %{"on" => "false"}}},
      {"Record from now", "", {:event, "record", %{}}},
      {"Run the recordings", "", {:event, "run_recordings", %{}}},
      {"Show the problems", "", {:event, "bottom", %{"to" => "problems"}}},
      {"Show the trace", "", {:event, "bottom", %{"to" => "trace"}}},
      {"Show the recordings", "", {:event, "bottom", %{"to" => "recordings"}}},
      {"Show the keys", "?", {:event, "key", %{"key" => "keys"}}}
    ]
  end

  defp modules(summary) do
    for file <- summary.files, module <- file.modules do
      {"Open #{inspect(module.name)} (#{module.role})", "",
       {:event, "open", %{"file" => file.file, "module" => inspect(module.name)}}}
    end
  end
end
