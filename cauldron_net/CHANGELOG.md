# Changelog

## [Unreleased]

### Breaking changes

- Names use American spelling, and the old names are gone:
  - `Cauldron.Net.Session.recentre/1` is `recenter/1`, and the channel's `"recentre"` event is `"recenter"`.
  - The `Cauldron.Net.Drawer` callback `colour/1` is `color/1`.
  - The status's `:colour` key is `:color`.

### Changed

- Leaving a world, and back from a screen a game draws itself, go where the game began: its lobby, or its title (`Cauldron.Client.Start.home/1`); a flow starting in the first world is resolved to that world's id.
- `Cauldron.Net.Session` turns the look each frame while a turn key is held, and hands key releases to the stage; voice and ambience levels (`bus_levels/2`).
- `Cauldron.Net.Session.key/4` hands the modifiers held to `Cauldron.Client.Stage.takes_key?/3`, so `Ctrl+Q` reaches the client's own keys.

### Added

- The channel takes the game's options at join (`options`) and in `configure`; the session seats or unseats a party's local seats when the options change how many play on the machine.

## [0.4.0]

### Added

- First release. The parts of `cauldron_2d_net` that do not depend on how a game draws
  move here, as `Cauldron.Net.*`: the socket, channel, sessions, sound policy, API,
  remote calls, links and load test.
- `Cauldron.Net.Drawer`: what a client is sent to show each scene, and what a client
  makes of it. Sessions, front sessions, channels and links take a `:drawer` option. A
  session asks `draw/2` for every frame the world sends, at the player's frame rate.
  The optional `c:Cauldron.Net.Drawer.browser/0` gives the scripts, head HTML and join
  params a drawer's browser client needs, and a channel gives its drawer the client's
  join params as `:params`, so a client can say how it wants scenes sent.
- `Session.changed/2` and `FrontSession.changed/2` answer any message for the drawer;
  the channel and `Link.Local` route unknown messages to them.
- `Frame.status/4` takes the lookup for the colors a hud names.
- `Wire.field/2` reads a payload's field by atom or text key.
- `Sound` takes any `Cauldron.Audio.Sink` as its `:sink`.
- `Link.World` and `Link.World.Relay` keep what the drawer reads in the view's `remote`
  map; `Remote.Worlds` URL names carry the link world's options, `:drawer` among them.
- `Cauldron.Net.Voice`: voice calls between players, off until a game calls `open/1`. A
  call needs one player to ask and the other to agree. Sound goes directly between
  browsers, through a TURN server when one is set (Cloudflare, a shared secret or a fixed
  login, `Cauldron.Net.Voice.Ice`), and through the server's own channel when
  `relay: true` and no direct route connects. `Cauldron.Net.Socket` takes `voice: true`
  to route the `"voice"` topic to `Cauldron.Net.Voice.Channel`.
- Licensed under AGPL-3.0-only, with a commercial license for a game or service that does
  not publish its source: see `COMMERCIAL.md`.
