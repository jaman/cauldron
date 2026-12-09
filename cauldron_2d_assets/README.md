# Cauldron2D.Assets

A game's art made by image models running on your own machines through
NxDiffusion Studio: asked for in words, chosen
between, and finished as pixel art for a `Cauldron2D.Atlas`.

## How it goes

1. Write `assets.exs` beside the game's `mix.exs` (`Cauldron2D.Assets.Manifest`
   describes it): the Studio project, the model, a style every prompt shares, the flat
   background the model is asked to draw on, the palette, and each asset's prompt, how
   many candidates to make and the most its finished picture may be.
2. `mix cauldron.assets` asks the Studio for every asset that is new or changed, waits
   for the pictures, finishes each candidate (`Linocut.Pixelate`: the background keyed
   out from the picture's edge, the model's pixel grid found and sampled, the colors
   held to the palette, outlined, trimmed and fitted), and writes a sheet of them to
   `priv/art/.candidates/<name>.png`.
3. Look at the sheet and `mix cauldron.assets.pick NAME INDEX`. The chosen picture is
   written to `priv/art/<name>.png`, where `Cauldron2D.Atlas.load/3` reads it.

An asset asked for one candidate has it chosen at once.

`assets.lock.exs` records, for each asset, the digest of its spec, the candidates' ids
in the Studio's library and the choice. Keep it in the repository: building again
finishes the same pictures without asking the model, and only a changed prompt, model,
size, count or seed asks again. `mix cauldron.assets --again NAME` asks for new
candidates for an asset whose spec has not changed.

## What an asset can be

Each entry in `assets.exs` is one of these (`Cauldron2D.Assets.Manifest` has every
option):

* **A picture** — `prompt:`, with `count:`, `size:`, `seed:`, `fit:` (the most the
  finished picture may be), and the manifest's style, background and palette, each of
  which an asset may set for itself.
* **An edit of another asset** — `from: :other` and an instruction as the prompt
  (`"the same goblin raising its club"`): the chosen picture of `:other` changed, its
  background kept.
* **An animation from video** — `from: :other` with `video: [frames:, keep:, from:, to:]`:
  the chosen picture set moving by a video model, and `keep` frames between those shares
  of the clip finished together as one strip.
* **An animation of a rigged character** — `rig:` (a rig made in the Studio) with
  `motion:` — the movement in words, its length, the angle it is seen from, how far the
  camera looks down on it, a seamless loop, the frames kept and arm swing for a walk or
  run — rendered on a transparent background and finished as one strip. `capture:`
  (`"walk"`, `"jog"`, `"run"`) in place of the words plays a captured movement on a rig
  whose bones are labeled, such as one rigged with `skin_tokens`.
* **A character in four or eight facings** — the same, with `facings: 8` (or `4`) in
  `motion:`: one movement rendered from every angle, lined up on the character's feet
  and finished with one palette, written as `<name>_front`, `<name>_front_side`,
  `<name>_side`, `<name>_back_side` and `<name>_back`, with a line for `<name>` in
  `atlas.txt` naming them as its poses. The projections then show the view that matches
  the way the character heads, and mirror the side views for the left.

Every picture is finished as `finish:` asks (`Linocut.Pixelate`'s options: the palette,
dithering, outline, size). `format: :pic` writes `.pic` files instead of PNGs: an
animation's frames in one file, with a palette of keys the easel editors edit and
`atlas.txt` derivations recolor. Give the palette as keys
(`palette: [K: "#0a0a10", M: "#6b1f2d"]`) to choose them, or let the build key it in
ramps of one hue (`Linocut.Ramps`) and print them; `recolor KEYS COLOR` in
`atlas.txt` then changes a whole ramp.

```elixir
%{
  project: "my-game",
  format: :pic,
  palette: 24,
  outline: {12, 8, 10},
  assets: [
    barbarian_walk: [
      rig: "<rig id>",
      fit: {32, 48},
      fps: 8,
      motion: [prompt: "a man walks forward at a steady pace", loop: 1, keep: 8,
               pitch: 30, facings: 8, arm_swing: [forward: 25, back: 15, elbow: 20]]
    ]
  ]
}
```

## Commands

* `mix cauldron.assets` — build every asset that is new or changed
* `mix cauldron.assets --only NAME` — only these assets (repeat the flag; a quoted
  `'hero_*'` takes every asset whose name starts `hero_`)
* `mix cauldron.assets --again NAME` — new candidates for an asset whose spec has not
  changed
* `mix cauldron.assets.pick NAME INDEX` — choose a candidate
* `--manifest PATH` and `--out DIR` on both — another manifest than `assets.exs`, and
  another folder than `priv/art`

## The Studio

`Cauldron2D.Assets.Studio` calls the Studio's MCP server over HTTP: `NX_STUDIO_URL`,
else `config :cauldron_2d_assets, studio: url`, else `http://localhost:4102/mcp`. Set
`NX_STUDIO_TOKEN` (or `config :cauldron_2d_assets, studio_token: token`) to a key made
under Account, API and MCP keys: a Studio people sign in to refuses a call without one,
from its own machine as well. A Studio nobody signs in to takes the agent token on its
Agents page.

Every job says whether the game will be released commercially, as the Studio requires:
`commercial:` in `assets.exs`, or `{"commercial": true}` (or `false`) in `imachine.json`
beside it. Work declared commercial uses only models whose terms allow it. A Studio set to
declare all of its work commercial or personal needs neither, and uses its own answer.

## A dependency for development

The art is made while a game is written, and the game ships its `priv/art`. Add the
package for development only:

```elixir
{:cauldron_2d_assets, "~> 0.4", only: :dev, runtime: false}
```

## License

[AGPL-3.0-only](https://github.com/jaman/cauldron/blob/main/LICENSE). You may use, study, change and share it under the AGPL at
no cost.

A game or service whose source you do not publish needs a
[commercial license](https://github.com/jaman/cauldron/blob/main/COMMERCIAL.md).
