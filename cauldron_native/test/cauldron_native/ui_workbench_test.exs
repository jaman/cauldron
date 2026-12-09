defmodule CauldronNative.UIWorkbenchTest do
  use ExUnit.Case, async: true

  import CauldronNative.UI

  alias CauldronNative.App.Runtime
  alias CauldronNative.Desktop
  alias CauldronNative.Device.{Answer, Request}
  alias CauldronNative.UI.{Markdown, Tree}

  defmodule WorkbenchApp do
    use CauldronNative.App

    @impl true
    def mount(_params) do
      %{
        open: true,
        width: 360,
        active_tab: {:doc, "notes.md"},
        closed: [],
        last_link: nil,
        copied: nil,
        zoom: :fit,
        split: 0.5,
        action: nil,
        playing: false,
        position: 0.0,
        draft: "",
        sent: [],
        dropped: [],
        shortcut: nil,
        picked: nil
      }
    end

    @impl true
    def render(state) do
      inspector(
        [
          shortcuts(
            [
              {:escape, :stop},
              {"k", [:command], :palette},
              %{key: "b", modifiers: [:primary], id: :toggle_inspector, title: "Toggle Inspector"}
            ],
            on_trigger: :hotkey
          ),
          composer("Ask Riddle…",
            value: state.draft,
            on_change: :draft,
            on_send: :send_prompt,
            on_drop: :drop_files
          ),
          file_button("Open…", mode: :open, types: [:text, "md"], on_pick: :picked),
          copy_button("Copy", text: "mix test", on_copy: :copied)
        ],
        [
          markdown(
            "# Overview\n\nSee [guide](file:///guide.md).\n\n```elixir\ndef ok, do: :ok\n```",
            on_link: :open_link,
            on_copy: :copied
          ),
          image_viewer("/tmp/out.png",
            zoom: state.zoom,
            alpha_grid: true,
            compare_source: "/tmp/in.png",
            split: state.split,
            on_zoom: :zoom,
            on_split: :split,
            on_action: :image_action
          ),
          audio_player("/tmp/clip.wav",
            peaks: [0.2, 0.8, 0.5],
            playing: state.playing,
            position: state.position,
            duration: 10.0,
            markers: [%{word: "Hello", start: 0.0, stop: 0.4}, {"world", 0.5, 1.0}],
            on_toggle: :audio_toggle,
            on_seek: :audio_seek
          )
        ],
        tabs: [
          {{:doc, "notes.md"}, "notes.md"},
          %{id: :image, title: "out.png", icon: :image, closable: true},
          %{id: :audio, title: "clip.wav", icon: :audio, closable: false}
        ],
        active: state.active_tab,
        open: state.open,
        width: state.width,
        on_select: :select_tab,
        on_close: :close_tab,
        on_resize: :resize_inspector
      )
    end

    @impl true
    def handle_event(:select_tab, tab, state), do: %{state | active_tab: tab}
    def handle_event(:close_tab, nil, state), do: %{state | open: false}
    def handle_event(:close_tab, tab, state), do: %{state | closed: [tab | state.closed]}
    def handle_event(:resize_inspector, width, state), do: %{state | width: width}
    def handle_event(:hotkey, id, state), do: %{state | shortcut: id}
    def handle_event(:draft, text, state), do: %{state | draft: text}

    def handle_event(:send_prompt, text, state),
      do: %{state | sent: [text | state.sent], draft: ""}

    def handle_event(:drop_files, paths, state), do: %{state | dropped: paths}
    def handle_event(:picked, path, state), do: %{state | picked: path}
    def handle_event(:copied, text, state), do: %{state | copied: text}
    def handle_event(:open_link, url, state), do: %{state | last_link: url}
    def handle_event(:zoom, factor, state), do: %{state | zoom: factor}
    def handle_event(:split, fraction, state), do: %{state | split: fraction}
    def handle_event(:image_action, action, state), do: %{state | action: action}
    def handle_event(:audio_toggle, playing, state), do: %{state | playing: playing}
    def handle_event(:audio_seek, seconds, state), do: %{state | position: seconds}
  end

  describe "inspector/3" do
    test "serializes tabs, active index, dimensions, and splits main and pane children" do
      node =
        inspector(
          [text("Main")],
          [
            tab("Notes", [text("Body")], id: :notes, icon: :doc),
            tab("Image", [text("Img")], id: :img)
          ],
          active: :img,
          open: true,
          width: 420,
          on_select: :pick,
          on_close: :drop,
          on_resize: :resized
        )

      tree = Tree.build(node)
      root = tree.records["r"]

      assert root["type"] == "inspector"
      assert root["events"] == ["close", "resize", "select"]
      assert root["children"] == ["r/0", "r/1"]
      assert root["props"]["open"] == true
      assert root["props"]["width"] == 420
      assert root["props"]["active"] == 1

      assert root["props"]["tabs"] == [
               %{"title" => "Notes", "icon" => "doc", "closable" => true},
               %{"title" => "Image", "icon" => nil, "closable" => true}
             ]

      assert tree.records["r/0"]["type"] == "inspector_main"
      assert tree.records["r/1"]["type"] == "inspector_pane"
      assert Tree.handler(tree, "r", "select") == {:pick, {:index, [:notes, :img]}}
      assert Tree.handler(tree, "r", "close") == {:drop, {:index, [:notes, :img]}}
      assert Tree.handler(tree, "r", "resize") == {:resized, nil}
    end

    test "diffs only changed inspector props when active tab or open state changes" do
      build = fn active, open ->
        Tree.build(
          inspector([text("Stage")], [text("Pane")],
            tabs: [{:a, "A"}, {:b, "B"}],
            active: active,
            open: open
          )
        )
      end

      patch = Tree.diff(build.(:a, true), build.(:b, false))

      assert %{
               nodes: [
                 %{
                   "id" => "r",
                   "props" => %{"active" => 1, "open" => false}
                 }
               ],
               removed: []
             } = patch
    end
  end

  describe "markdown/2 and code_block/2" do
    test "parses headings, inline styles, lists, quotes, rules, code blocks, and GFM tables" do
      source = """
      # Title

      Hello **bold** *italic* `code` ~~gone~~ and [Riddle](https://example.com).

      - first
        - nested
      1. ordered

      > quoted line

      ---

      | Model | Speed | Fit |
      | :--- | :---: | ---: |
      | **Qwen3** | `120` | Yes |

      ```elixir
      def run(x), do: x + 1
      ```
      """

      blocks = Markdown.parse(source)
      kinds = Enum.map(blocks, & &1.kind)

      assert kinds == [
               "heading",
               "paragraph",
               "item",
               "item",
               "item",
               "quote",
               "rule",
               "table",
               "code"
             ]

      [heading, para, item1, item2, item3, quote_block, _rule, table, code] = blocks
      assert heading.level == 1
      assert heading.runs == [%{text: "Title"}]

      assert Enum.any?(para.runs, &(&1 == %{text: "bold", bold: true}))
      assert Enum.any?(para.runs, &(&1 == %{text: "italic", italic: true}))
      assert Enum.any?(para.runs, &(&1 == %{text: "code", code: true}))
      assert Enum.any?(para.runs, &(&1 == %{text: "gone", strike: true}))
      assert Enum.any?(para.runs, &(&1 == %{text: "Riddle", link: "https://example.com"}))

      assert %{depth: 0, marker: "•"} = item1
      assert %{depth: 1, marker: "•"} = item2
      assert %{depth: 0, marker: "1."} = item3
      assert quote_block.runs == [%{text: "quoted line"}]

      assert table.alignments == ["left", "center", "right"]
      assert length(table.headers) == 3

      assert [[[%{text: "Qwen3", bold: true}], [%{text: "120", code: true}], [%{text: "Yes"}]]] =
               table.rows

      assert code.language == "elixir"
      assert code.code == "def run(x), do: x + 1"
      assert Enum.any?(code.light, &(&1.text == "def" and &1[:bold] == true))
      assert Enum.any?(code.dark, &(&1.text == "def" and &1[:bold] == true))
    end

    test "markdown/2 supports raw mode and pre-parsed structured blocks" do
      raw_tree = Tree.build(markdown("# Raw", raw: true))
      assert raw_tree.records["r"]["props"]["raw"] == true
      assert raw_tree.records["r"]["props"]["blocks"] == []
      assert raw_tree.records["r"]["props"]["source"] == "# Raw"

      preparsed =
        markdown([
          %{kind: "code", code: "x = 1", light: [%{text: "x = 1", colour: "#112233"}]}
        ])

      tree = Tree.build(preparsed)
      [block] = tree.records["r"]["props"]["blocks"]
      assert block["light"] == [%{"text" => "x = 1", "color" => "#112233"}]
    end

    test "code_block/2 highlights code and encodes wire JSON cleanly" do
      tree =
        Tree.build(
          code_block("let x = 42",
            language: :swift,
            title: "Demo.swift",
            line_numbers: true,
            on_copy: :copied
          )
        )

      record = tree.records["r"]
      assert record["type"] == "code_block"
      assert record["events"] == ["copy"]
      assert record["props"]["language"] == "swift"
      assert record["props"]["title"] == "Demo.swift"
      assert record["props"]["line_numbers"] == true
      assert is_binary(Tree.encode(Tree.diff(Tree.empty(), tree)))
    end
  end

  describe "image_viewer/2, compare_view/2, audio_player/2, composer/2, shortcuts/1, file_button/2, copy_button/2" do
    test "image_viewer/2 and compare_view/2 encode asset and file sources" do
      viewer =
        Tree.build(
          image_viewer({:asset, "hero"},
            alpha_grid: true,
            compare_source: "/tmp/ref.png",
            split: 0.35,
            zoom: 2.0,
            on_action: :act
          )
        )

      props = viewer.records["r"]["props"]
      assert props["asset"] == "hero"
      assert props["compare_source"] == "/tmp/ref.png"
      assert props["alpha_grid"] == true
      assert props["split"] == 0.35
      assert props["zoom"] == 2.0

      cmp_pair = Tree.build(compare_view({"/a.png", "/b.png"}, split: 0.7, on_split: :wiped))
      assert cmp_pair.records["r"]["type"] == "compare_view"
      assert cmp_pair.records["r"]["props"]["before_source"] == "/a.png"
      assert cmp_pair.records["r"]["props"]["after_source"] == "/b.png"
      assert cmp_pair.records["r"]["props"]["split"] == 0.7

      cmp_args = Tree.build(compare_view({:asset, "before"}, {:asset, "after"}))
      assert cmp_args.records["r"]["props"]["before_asset"] == "before"
      assert cmp_args.records["r"]["props"]["after_asset"] == "after"
    end

    test "audio_player/2 normalizes waveform peaks and word timing markers" do
      tree =
        Tree.build(
          audio_player(
            source: "/tmp/voice.wav",
            peaks: [0.1, 0.9],
            duration: 4.5,
            markers: [{"hi", 0.0, 0.3}, %{word: "there", start: 0.4, stop: 0.9}],
            on_toggle: :toggle,
            on_seek: :seek
          )
        )

      record = tree.records["r"]
      assert record["type"] == "audio_player"
      assert record["events"] == ["seek", "toggle"]

      assert record["props"]["markers"] == [
               %{"label" => "hi", "start" => 0.0, "end" => 0.3},
               %{"label" => "there", "start" => 0.4, "end" => 0.9}
             ]
    end

    test "composer/2, shortcuts/1, file_button/2, and copy_button/2 serialize cleanly" do
      comp =
        Tree.build(composer("Prompt", value: "hi", on_change: :ch, on_send: :go, on_drop: :drop))

      assert comp.records["r"]["type"] == "composer"
      assert comp.records["r"]["events"] == ["change", "drop", "send"]

      keys = Tree.build(shortcuts([{:escape, :cancel}, {"k", [:command], :palette}]))
      assert keys.records["r"]["type"] == "shortcuts"
      assert keys.records["r"]["events"] == ["trigger"]
      assert Tree.handler(keys, "r", "trigger") == {:shortcut, {:index, [:cancel, :palette]}}

      file_btn =
        Tree.build(file_button("Save", mode: :save, filename: "out.png", on_pick: :saved))

      assert file_btn.records["r"]["props"]["mode"] == "save"
      assert file_btn.records["r"]["props"]["icon"] == "save"
      assert file_btn.records["r"]["props"]["filename"] == "out.png"

      copy_btn = Tree.build(copy_button("Copy", text: "abc", on_copy: :copied))
      assert copy_btn.records["r"]["props"]["text"] == "abc"
      assert copy_btn.records["r"]["props"]["copied_title"] == "Copied"
      assert copy_btn.records["r"]["events"] == ["copy"]
    end
  end

  describe "App.Runtime event routing and value decoding" do
    test "decodes inspector tab ids, preserves numeric resize, and routes all workbench events" do
      test_pid = self()

      {:ok, runtime} =
        Runtime.start_link(
          app: WorkbenchApp,
          send: &send(test_pid, {:patch, JSON.decode!(&1)})
        )

      assert_receive {:patch, %{"nodes" => _}}

      send(runtime, {:cauldron_native, :ui, ~s({"id":"r","kind":"select","value":1})})
      send(runtime, {:cauldron_native, :ui, ~s({"id":"r","kind":"resize","value":440.5})})
      send(runtime, {:cauldron_native, :ui, ~s({"id":"r","kind":"close","value":0})})
      send(runtime, {:cauldron_native, :ui, ~s({"id":"r/0/0","kind":"trigger","value":1})})
      send(runtime, {:cauldron_native, :ui, ~s({"id":"r/0/1","kind":"change","value":"hello"})})
      send(runtime, {:cauldron_native, :ui, ~s({"id":"r/0/1","kind":"send","value":"hello"})})

      send(
        runtime,
        {:cauldron_native, :ui, ~s({"id":"r/0/1","kind":"drop","value":["/a.md","/b.png"]})}
      )

      send(
        runtime,
        {:cauldron_native, :ui, ~s({"id":"r/0/2","kind":"pick","value":"/tmp/notes.md"})}
      )

      send(runtime, {:cauldron_native, :ui, ~s({"id":"r/0/3","kind":"copy","value":"mix test"})})

      send(
        runtime,
        {:cauldron_native, :ui, ~s({"id":"r/1/0","kind":"link","value":"file:///guide.md"})}
      )

      send(runtime, {:cauldron_native, :ui, ~s({"id":"r/1/1","kind":"zoom","value":2.0})})
      send(runtime, {:cauldron_native, :ui, ~s({"id":"r/1/1","kind":"split","value":0.25})})

      send(
        runtime,
        {:cauldron_native, :ui, ~s({"id":"r/1/1","kind":"action","value":"toggle_alpha"})}
      )

      send(runtime, {:cauldron_native, :ui, ~s({"id":"r/1/2","kind":"toggle","value":true})})
      send(runtime, {:cauldron_native, :ui, ~s({"id":"r/1/2","kind":"seek","value":3.5})})

      state = Runtime.state(runtime)
      assert state.active_tab == :image
      assert state.width == 440.5
      assert state.closed == [{:doc, "notes.md"}]
      assert state.open == true
      assert state.shortcut == :palette
      assert state.sent == ["hello"]
      assert state.draft == ""
      assert state.dropped == ["/a.md", "/b.png"]
      assert state.picked == "/tmp/notes.md"
      assert state.copied == "mix test"
      assert state.last_link == "file:///guide.md"
      assert state.zoom == 2.0
      assert state.split == 0.25
      assert state.action == "toggle_alpha"
      assert state.playing == true
      assert state.position == 3.5

      send(runtime, {:cauldron_native, :ui, ~s({"id":"r","kind":"close","value":null})})
      assert Runtime.state(runtime).open == false
    end
  end

  describe "CauldronNative.Desktop" do
    test "returns unavailable outside a native app when no custom transport is given" do
      assert Desktop.copy_text("hello") == {:error, :unavailable}
      assert Desktop.read_clipboard(:clip) == {:error, :unavailable}
      assert Desktop.open_file(:open) == {:error, :unavailable}
      assert Desktop.open_folder(:dir) == {:error, :unavailable}
      assert Desktop.save_file(:save) == {:error, :unavailable}
      assert Desktop.reveal_path("/tmp/out.png") == {:error, :unavailable}
    end

    test "encodes clipboard and file-panel requests matching Device.Answer tags" do
      test_pid = self()
      sender = &send(test_pid, {:sent, JSON.decode!(&1)})

      assert :ok == Desktop.copy_text("copied!", tag: :copy_done, send: sender)

      assert_receive {:sent,
                      %{"action" => "clipboard_write", "text" => "copied!", "id" => copy_id}}

      assert copy_id == Request.id(:copy_done)

      assert :ok == Desktop.read_clipboard(:paste, send: sender)
      assert_receive {:sent, %{"action" => "clipboard_read", "id" => paste_id}}

      assert Answer.decode(~s({"id":"#{paste_id}","status":"ok","value":"hello"})) ==
               {:device, :paste, {:ok, "hello"}}

      assert :ok ==
               Desktop.open_file({:open, :md},
                 types: [:text, "md"],
                 multiple: true,
                 message: "Select Markdown",
                 directory: "/tmp",
                 send: sender
               )

      assert_receive {:sent,
                      %{
                        "action" => "desktop_open_file",
                        "files" => true,
                        "folders" => false,
                        "multiple" => true,
                        "types" => ["text", "md"],
                        "message" => "Select Markdown",
                        "directory" => "/tmp"
                      }}

      assert :ok == Desktop.open_folder(:workspace, send: sender)

      assert_receive {:sent,
                      %{
                        "action" => "desktop_open_file",
                        "files" => false,
                        "folders" => true
                      }}

      assert :ok ==
               Desktop.save_file(:export_png,
                 filename: "render.png",
                 types: ["png"],
                 message: "Export Image",
                 send: sender
               )

      assert_receive {:sent,
                      %{
                        "action" => "desktop_save_file",
                        "filename" => "render.png",
                        "types" => ["png"],
                        "message" => "Export Image"
                      }}

      assert :ok == Desktop.reveal_path("/tmp/render.png", send: sender)
      assert_receive {:sent, %{"action" => "desktop_reveal", "path" => "/tmp/render.png"}}
    end
  end
end
