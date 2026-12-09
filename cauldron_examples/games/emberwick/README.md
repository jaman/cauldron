# Emberwick

A village at the edge of a wood whose great hearth is going out. Carry the embers that
fall in the square to the hearth, run the errands that bring dry oak, a lantern and
kindling, and keep the fire burning through the night until dawn.

Emberwick is written entirely with [`cauldron_project`](../../../cauldron_project): every
module is a project, kind, scene, rules, art, tile set, screen, dialogue, sequence,
motion, sound bank, song or soundtrack declaration. It is the game Hearth, Cauldron's
editor, is tried on: open it with `mix hearth` from `cauldron_hearth_web`.

```
mix emberwick
mix emberwick.serve
mix emberwick.desktop
mix emberwick.ssh
mix cauldron.project.check
```

`mix emberwick` plays in the terminal. `mix emberwick.serve` serves the game to browsers
at `http://localhost:4310/play`, every player in one world (`--port`, and `--drawing
server|client|split`). `mix emberwick.desktop` opens a desktop window. `mix emberwick.ssh`
serves it over ssh on port 2310. `mix cauldron.project.check` looks for calls that would
differ between machines and runs the recordings under `test/recordings`.

The arrows or WASD walk, `R` runs, Space or `F` uses (picks up, cuts brambles, talks), `I`
shows the sheet and `M` the menu. `V` changes the view: top down, isometric, first
person. In first person `W` and `S` walk forward and back, `A` and `D` step aside, and
`Q` and `E` turn, as does dragging with the mouse. Pressed once more, `V` shows the village
in 3D (`Emberwick.Village3D` on the land of `Emberwick.Wood`), walked by the eye as first
person is. Ctrl+Q leaves. On a controller the d-pad walks, `A` uses, `X` runs, `Y` shows
the sheet and `Start` the menu.

* **The square** — embers fall in the square. Carry one to the hearth to feed it; the
  fire shows how warm the village is.
* **The village** — the mill's wheel is jammed by a branch, the smithy needs oak from the
  wood's edge, the inn's keeper has a lantern to make, and the cellar under the inn
  (walked in first person) holds kindling.
* **Dusk and night** — at dusk a cutscene closes the inn; at night wisps and brambles
  come out of the wood for the hearth, and the Hollow comes at midnight. Lanterns keep
  the creatures back. The round ends at dawn, or when the hearth goes out.
* **Up to four players**, two at one keyboard, each a keeper.

The keeper is the poppet, rendered in the Studio from its rigged model in eight facings.
The other pictures are hand-drawn placeholders, replaced from the Studio as they are made.
In 3D the keeper is the poppet's model itself, walking and standing with the Studio's
clips. The model files are not in the repository: `mix cauldron.models` copies them out of
the Studio library `priv/models.json` names into `priv/models/`. Without them the keeper is
drawn by its pictures in 3D as well. The title's Credits page lists what the game is made
with (`Emberwick.Credits`).
