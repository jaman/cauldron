defmodule Cauldron2D.Assets.Manifest do
  @moduledoc """
  A game's `assets.exs`: what art to ask the image model for, in what style, and how to
  finish each picture as pixel art.

      %{
        project: "cistern",
        model: "flux2_klein_4b",
        style: "16-bit pixel art game sprite, chunky pixels, clean dark outline",
        background: {255, 0, 255},
        palette: 24,
        assets: [
          jar: [prompt: "a round terracotta clay water jar", fit: {16, 16}, count: 4],
          squall: [prompt: "a grumpy storm cloud with a face", fit: {48, 32}, palette: 10],
          dusk: [prompt: "a dusk sky over desert rooftops", size: {1024, 512}, background: nil,
                 finish: [size: {256, 128}, dither: :bayer4]]
        ]
      }

  ## Top level

    * `:project` — the Studio project the pictures are kept in. Required
    * `:model` — the image model, as the Studio's `list_models` names it. Default
      `"flux2_klein_4b"`
    * `:style` — words put before every prompt. Default `""`
    * `:negative` — what to keep out of every picture and clip, for models that take it. Default none
    * `:background` — `{r, g, b}`: every prompt asks for a flat background of this color,
      and finishing makes it clear. `nil` asks for none. Default magenta
    * `:palette` — the colors every picture is held to: `{r, g, b}` tuples or `#rrggbb`
      strings, a keyword list of keys and colors (see below), or a count chosen from
      each picture. Default none
    * `:outline` — `{r, g, b}` drawn round every finished sprite. Default none
    * `:format` — `:png` or `:pic`, how finished pictures are written. A `.pic` keeps an
      animation's frames and a palette of keys, which the easel editors and `atlas.txt`
      derivations (`color`, `recolor`) work on. Default `:png`
    * `:machine` — the Studio machine every job runs on, as `studio_status` names it
      (`"studio@192.168.1.169"`). Default any
    * `:commercial` — whether the game will be released commercially, which every job
      the Studio makes must say. Default the `commercial` of `imachine.json` (or the older
      `nx_studio.json`) beside `assets.exs`. With neither, jobs go without it, which a
      Studio that declares all of its work itself accepts and one that asks refuses

  ## Each asset

  `name: options`, the name the finished picture is written under (`<name>.png` or
  `<name>.pic`), with `:prompt` (required), `:count` (candidates to choose between,
  default 1), `:size` (`{width, height}` asked of the model, default `{512, 512}`),
  `:seed`, `:model`, `:background`, `:palette`, `:outline`, `:format` and `:style` over
  the top level's, `:fit` (the most the finished picture may be, `{width, height}`), and
  `:finish`, more `Linocut.Pixelate.finish/2` options.

  A palette given as a keyword list, `[K: "#0a0a10", M: "#6b1f2d", R: "#a02a3a"]`, holds
  the picture to those colors, and a `.pic` is written with those keys. Any other `.pic`
  palette is keyed in ramps of one hue each (`Linocut.Ramps`), and the build prints the
  ramps, so `recolor KEYS COLOR` in `atlas.txt` changes a ramp at once.

  An asset with `from: other` is an edit of the picture chosen for asset `other`, listed
  before it: its `:prompt` is the instruction (`"the same cloud, now grinning"`), given
  as it is, and the picture keeps `other`'s background.

  With `video: [frames: 33, keep: 8, from: 0.2, to: 0.7]` as well it is an animation:
  the chosen picture of `other` set moving as `:prompt` says (`"he runs on the spot"`),
  `frames` long (one more than a multiple of four, at 16 a second), and `keep` frames of
  it kept between those shares of the clip, finished together as one strip
  `<name>.png`. `:size` is the clip's, `{480, 720}` say; `:model` in `video` chooses the
  model (default `"wan21_vace_1_3b"`).

  An asset with `rig: id` is an animation of a character rigged in the Studio
  (`make_rig`; `id` is the rig's library id). `:motion` describes the movement and how
  it is shown, and the frames, rendered on a transparent background, are finished as
  one strip `<name>.png` as a clip's are. `:motion` takes `:prompt` (the movement,
  required: `"a man runs forward at a steady pace"`), `:seconds` (default `4`), `:model`
  (a motion model; the Studio's first by default), `:yaw` (the angle it is seen from:
  `0` faces the viewer, `90` faces right; default `90`), `:loop` (a seamless loop of
  that many cycles, rendered exactly `:keep` frames long), `:keep` (the frames kept:
  for a loop its length, otherwise that many spread between the `:from` and `:to`
  shares of the movement; every frame when left out) and `:arm_swing`
  (`[forward: degrees, back: degrees, elbow: degrees]`: arm action added to a walk or
  run). `:count` makes that many movements to choose between, from seeds counting up
  from `:seed`.

  `:motion` takes `:capture` in place of `:prompt`: a captured human movement (`"walk"`,
  `"jog"`, `"run"`, or a take of the CMU library by number, `"127_08"`) played as one loop
  on the spot, on a rig whose bones are labeled in the Studio (`label_skeleton`), such as
  a `skin_tokens` rig. No movement is made from words, so `:seconds`, `:model`, `:loop`,
  `:arm_swing` and `:count` do not apply; `:keep` frames are spread over the loop.

  `:motion` also takes `:shading` (`"toon"`, the default, flat bands and an outline for
  pixel art, or `"lit"`, soft light and shadow for painted sprites), `:pitch` (degrees
  the camera looks down on the character, about `30` for a top-down game; default `0`)
  and `:facings`: `1` (the default) renders the
  one `:yaw`; `4` renders the front, side and back; `8` adds the two three-quarter views.
  The side views face right and the left is their mirror; `mirror: false` renders the
  left-facing views too, for a character that is not the same both ways. The views are
  lined up on the point where the character meets the ground, finished together with
  one palette, and written as `<name>_<pose>` (`walk_front`, `walk_front_side`, ...).
  The art `<name>` is written into the directory's `atlas.txt` with those poses and the
  asset's `:fps` (default `8`), so the projections choose the view by heading
  (`Cauldron2D.Atlas.Facing`).
  """

  alias Cauldron2D.Assets.Spec

  @magenta {255, 0, 255}

  @type t :: %{project: String.t(), specs: [Spec.t()]}

  @doc "The manifest in `path`, its assets as `Cauldron2D.Assets.Spec`s."
  @spec load(Path.t()) :: {:ok, t()} | {:error, term()}
  def load(path) do
    with {:ok, text} <- File.read(path),
         {%{} = manifest, _binding} <- Code.eval_string(text, [], file: path) do
      read(with_declaration(manifest, path))
    else
      {:error, reason} -> {:error, {:manifest, path, reason}}
      {other, _binding} -> {:error, {:manifest, path, {:not_a_map, other}}}
    end
  end

  @doc "A manifest read from its map."
  @spec read(map()) :: {:ok, t()} | {:error, term()}
  def read(%{project: project, assets: assets} = manifest) when is_binary(project) do
    defaults = %{
      model: Map.get(manifest, :model, "flux2_klein_4b"),
      style: Map.get(manifest, :style, ""),
      negative: Map.get(manifest, :negative),
      background: Map.get(manifest, :background, @magenta),
      palette: manifest |> Map.get(:palette) |> colors(),
      keyed: Map.get(manifest, :palette),
      outline: Map.get(manifest, :outline),
      commercial: Map.get(manifest, :commercial),
      format: Map.get(manifest, :format, :png),
      machine: Map.get(manifest, :machine)
    }

    {:ok,
     %{
       project: project,
       specs: Enum.map(assets, fn {name, opts} -> spec(name, opts, defaults) end)
     }}
  end

  def read(_manifest), do: {:error, {:manifest, :needs_project_and_assets}}

  defp with_declaration(%{commercial: _} = manifest, _path), do: manifest

  defp with_declaration(manifest, path) do
    case declared(path) do
      {:ok, commercial} -> Map.put(manifest, :commercial, commercial)
      nil -> manifest
    end
  end

  defp spec(name, opts, defaults) do
    rig = Keyword.get(opts, :rig)
    motion = Keyword.get(opts, :motion)
    background = if rig, do: nil, else: Keyword.get(opts, :background, defaults.background)

    from = Keyword.get(opts, :from)

    %Spec{
      name: name,
      from: from,
      video: Keyword.get(opts, :video),
      rig: rig,
      motion: facings!(name, motion),
      keys: keys(name, Keyword.get(opts, :palette, defaults.keyed)),
      machine: defaults.machine,
      commercial: defaults.commercial,
      format: Keyword.get(opts, :format, defaults.format),
      fps: Keyword.get(opts, :fps, 8),
      prompt:
        if(rig,
          do: motion[:prompt] || "captured " <> Keyword.fetch!(motion, :capture),
          else: words(from, opts, defaults, background)
        ),
      negative: Keyword.get(opts, :negative, defaults.negative),
      model: Keyword.get(opts, :model, defaults.model),
      size: Keyword.get(opts, :size, {512, 512}),
      count: Keyword.get(opts, :count, 1),
      seed: Keyword.get(opts, :seed),
      finish: finish(opts, defaults, background)
    }
  end

  defp words(nil, opts, defaults, background),
    do:
      prompt(Keyword.get(opts, :style, defaults.style), Keyword.fetch!(opts, :prompt), background)

  defp words(_from, opts, _defaults, _background), do: Keyword.fetch!(opts, :prompt)

  defp prompt(style, prompt, background) do
    [style, prompt, backdrop(background)]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(", ")
  end

  defp backdrop(nil), do: nil

  defp backdrop({r, g, b}),
    do:
      "centered, alone on a flat solid background of color #" <>
        hex(r) <> hex(g) <> hex(b) <> ", no shadow, no text"

  defp hex(byte), do: byte |> Integer.to_string(16) |> String.pad_leading(2, "0")

  defp finish(opts, defaults, background) do
    [
      key: if(background, do: :border),
      palette: opts |> Keyword.get(:palette) |> colors() || defaults.palette,
      outline: Keyword.get(opts, :outline, defaults.outline),
      fit: Keyword.get(opts, :fit)
    ]
    |> Keyword.merge(Keyword.get(opts, :finish, []))
    |> Enum.reject(fn {_key, value} -> value == nil end)
  end

  defp colors(nil), do: nil
  defp colors(count) when is_integer(count), do: count
  defp colors(list) when is_list(list), do: Enum.map(list, &color/1)

  defp color({key, spec}) when is_atom(key), do: color(spec)
  defp color({_r, _g, _b} = rgb), do: rgb

  defp color("#" <> hex) do
    <<r::binary-2, g::binary-2, b::binary-2>> = hex
    {String.to_integer(r, 16), String.to_integer(g, 16), String.to_integer(b, 16)}
  end

  defp declared(path) do
    Enum.find_value(["imachine.json", "nx_studio.json"], fn file ->
      with {:ok, text} <- File.read(Path.join(Path.dirname(path), file)),
           {:ok, %{"commercial" => commercial}} when is_boolean(commercial) <- Jason.decode(text),
           do: {:ok, commercial},
           else: (_missing -> nil)
    end)
  end

  defp keys(name, [{key, _spec} | _] = palette) when is_atom(key) do
    for {key, spec} <- palette do
      text = Atom.to_string(key)

      if String.length(text) != 1 or text == ".",
        do:
          raise(
            ArgumentError,
            "asset #{inspect(name)}: palette key #{inspect(key)} is not one character"
          )

      {text, color(spec)}
    end
  end

  defp keys(_name, _palette), do: nil

  defp facings!(name, motion) do
    facings = Keyword.get(motion || [], :facings, 1)

    unless facings in [1, 4, 8],
      do:
        raise(
          ArgumentError,
          "asset #{inspect(name)}: facings is 1, 4 or 8, not #{inspect(facings)}"
        )

    motion
  end
end
