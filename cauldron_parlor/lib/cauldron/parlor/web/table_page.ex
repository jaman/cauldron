defmodule Cauldron.Parlor.Web.TablePage do
  @moduledoc """
  Interactive 3D living-room Table (TV / Host) view served at `GET /table`.

  Renders the Parlor lobby (game picker, scannable QR code, declarative Table Options, live seat
  roster) and per-game physical 3D tabletop environments (Grand Parisian Parlor, Classic Mahogany
  Card Room, Kyoto Cedar Salon, and Warm Oak Tabletop) with live camera spin/tilt/zoom synced
  from either the TV or the active player's phone.
  """

  alias Cauldron.Parlor.HostAdapter
  alias Cauldron.Parlor.Web.HanafudaArt

  @doc "Renders the full HTML document for the Parlor Table view."
  @spec render(map()) :: String.t()
  def render(info) do
    require_pin? = Map.get(info, :require_pin?, false)
    capabilities = Map.get(info, :capabilities, HostAdapter.default_capabilities(:browser))
    platform = Atom.to_string(capabilities.platform)
    show_lan? = capabilities.show_lan_badge?
    show_kb? = capabilities.show_keyboard_hints?

    header_pill_html = render_header_pill(require_pin?, show_lan?, info.pin)
    menu_btn_label = if show_kb?, do: "Menu (Esc)", else: "Menu"

    """
    <!doctype html>
    <html lang="en">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width,initial-scale=1" />
      <title>#{escape_html(info.host_name)} — Parlor Table</title>
      <style>
        :root {
          --room-bg: radial-gradient(circle at 50% 42%, #231811 0%, #110b08 68%, #070403 100%);
          --felt-tex: url("/parlor/assets/textures/riichi_wool_felt.png");
          --felt-tint: rgba(10, 42, 28, 0.32);
          --rail-tex: url("/parlor/assets/textures/mahogany_wood.png");
          --rail: #3a1f12; --rail-hi: #5d321d;
          --gold: #e4bf6a; --gold-dim: #9c7934; --gold-soft: rgba(228,191,106,0.3);
          --ink: #f7f1e3; --muted: #c8bfa8;
          --card-bg: #faf5e8; --card-ink: #1b1815;
          --lamp: radial-gradient(circle at 50% 46%, rgba(255,232,175,0.22) 0%, rgba(255,220,145,0.06) 36%, rgba(0,0,0,0.48) 88%);
        }
        body[data-theme="midnight_velvet"] {
          --room-bg: radial-gradient(circle at 50% 42%, #191529 0%, #0d0a18 68%, #05030a 100%);
          --felt-tex: url("/parlor/assets/textures/midnight_velvet.png");
          --felt-tint: rgba(14, 18, 48, 0.22);
          --rail-tex: url("/parlor/assets/textures/mahogany_wood.png");
          --gold: #ebd082;
          --lamp: radial-gradient(circle at 50% 46%, rgba(255,228,162,0.24) 0%, rgba(120,130,220,0.06) 38%, rgba(4,4,14,0.56) 88%);
        }
        body[data-theme="kyoto_cedar"] {
          --room-bg: radial-gradient(circle at 50% 42%, #281e15 0%, #140f0a 70%, #090604 100%);
          --felt-tex: url("/parlor/assets/textures/kyoto_indigo_weave.png");
          --felt-tint: rgba(12, 22, 42, 0.20);
          --rail-tex: url("/parlor/assets/textures/maple_wood.png");
          --rail: #6f4a28; --rail-hi: #94663a; --gold: #e3b963;
          --lamp: radial-gradient(circle at 50% 46%, rgba(255,230,178,0.24) 0%, rgba(255,205,130,0.06) 40%, rgba(6,8,16,0.5) 88%);
        }
        body[data-theme="warm_oak"] {
          --room-bg: radial-gradient(circle at 50% 42%, #2a1f15 0%, #140e09 70%, #090604 100%);
          --felt-tex: url("/parlor/assets/textures/maple_wood.png");
          --felt-tint: rgba(74, 48, 24, 0.36);
          --rail-tex: url("/parlor/assets/textures/mahogany_wood.png");
          --rail: #472916; --rail-hi: #6b3f22; --gold: #e7c47a;
        }
        * { box-sizing: border-box; }
        html, body {
          margin: 0; min-height: 100dvh; color: var(--ink);
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "Segoe UI", sans-serif;
          background: var(--room-bg);
          display: flex; flex-direction: column; overflow-x: hidden;
        }
        body.in-game { height: 100dvh; overflow: hidden; }
        header {
          background: linear-gradient(180deg, rgba(64,34,18,0.95), rgba(34,18,10,0.97)), var(--rail-tex);
          border-bottom: 2px solid var(--gold);
          padding: 12px 24px; display: flex; justify-content: space-between; align-items: center;
          box-shadow: 0 6px 24px rgba(0,0,0,0.55); z-index: 30;
        }
        body.in-game header { display: none; }
        .brand { display: flex; align-items: center; gap: 12px; font-size: 20px; font-weight: 800; letter-spacing: 0.08em; }
        .pill {
          border: 1px solid var(--gold); color: var(--gold); border-radius: 999px;
          padding: 4px 12px; font-size: 12px; font-weight: 700; background: rgba(0,0,0,0.32);
        }
        .toolbar { display: flex; gap: 10px; align-items: center; }
        button {
          background: linear-gradient(180deg, #f0d080, #bf903b); color: #1d1407;
          border: 1px solid #f7df9d; border-radius: 10px; padding: 10px 18px; font-weight: 800;
          font-size: 14px; cursor: pointer; box-shadow: 0 3px 10px rgba(0,0,0,0.35);
          transition: transform 0.12s ease, filter 0.12s ease;
        }
        button:hover { filter: brightness(1.07); transform: translateY(-1px); }
        button:disabled { opacity: 0.45; cursor: not-allowed; }
        button.secondary {
          background: rgba(16,12,10,0.68); color: var(--ink); border: 1px solid var(--gold-soft);
        }
        main { flex: 1; padding: 24px; max-width: 1320px; width: 100%; margin: 0 auto; display: flex; flex-direction: column; gap: 20px; }
        body.in-game main { padding: 0; max-width: none; height: 100dvh; gap: 0; position: relative; overflow: hidden; }

        /* Lobby */
        .grid-games { display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: 16px; }
        .game-card {
          background: linear-gradient(160deg, rgba(255,255,255,0.06), rgba(0,0,0,0.45));
          border: 2px solid rgba(228,191,106,0.18); border-radius: 18px; padding: 18px; cursor: pointer;
          transition: transform 0.16s ease, border-color 0.16s ease, box-shadow 0.16s ease;
        }
        .game-card.selected, .game-card:hover {
          border-color: var(--gold); transform: translateY(-3px);
          box-shadow: 0 14px 28px rgba(0,0,0,0.45);
        }
        .game-card h3 { margin: 0 0 6px; font-size: 19px; color: var(--gold); }
        .game-card p { margin: 0 0 12px; font-size: 13px; color: var(--muted); line-height: 1.4; }
        .tags { display: flex; flex-wrap: wrap; gap: 6px; }
        .tag { font-size: 11px; padding: 2px 8px; border-radius: 999px; background: rgba(255,255,255,0.08); color: var(--ink); }
        .join-layout { display: grid; grid-template-columns: 320px 1fr; gap: 28px; align-items: start; }
        @media (max-width: 820px) { .join-layout { grid-template-columns: 1fr; } }
        .qr-box {
          background: #faf5e8; color: #1b1917; border-radius: 18px; padding: 18px;
          text-align: center; border: 3px solid var(--gold); box-shadow: 0 16px 34px rgba(0,0,0,0.5);
        }
        .qr-box img { width: 240px; height: 240px; display: block; margin: 0 auto 10px; image-rendering: pixelated; }
        .pin-big { font-size: 32px; font-weight: 800; letter-spacing: 0.22em; margin: 4px 0; color: #2b1a0c; }
        .url-small { font-size: 12px; color: #5b4c39; word-break: break-all; }
        .panel {
          background: rgba(14,10,8,0.62); border: 1px solid var(--gold-soft);
          border-radius: 20px; padding: 22px; box-shadow: inset 0 1px 0 rgba(255,255,255,0.08), 0 14px 36px rgba(0,0,0,0.4);
        }
        .options-panel {
          margin-top: 14px; padding: 14px 16px; border-radius: 14px;
          background: rgba(0,0,0,0.3); border: 1px solid var(--gold-soft);
          display: flex; flex-direction: column; gap: 10px;
        }
        .option-row {
          display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 10px;
          padding: 6px 8px; border-radius: 10px; border: 1.5px solid transparent;
        }
        .option-row.tv-focus {
          border-color: var(--gold); background: rgba(228,191,106,0.14);
          box-shadow: 0 0 14px rgba(228,191,106,0.28);
        }
        .tv-focus-btn {
          outline: 2.5px solid #fff0b8; outline-offset: 2px;
          box-shadow: 0 0 18px rgba(228,191,106,0.65);
        }
        .option-label { font-size: 13px; font-weight: 700; color: var(--ink); }
        .option-choices { display: flex; flex-wrap: wrap; gap: 6px; }
        .opt-btn {
          padding: 6px 12px; font-size: 12px; border-radius: 8px; font-weight: 700;
          background: rgba(0,0,0,0.42); color: var(--muted); border: 1px solid rgba(255,255,255,0.16);
          box-shadow: none;
        }
        .opt-btn.active {
          background: linear-gradient(180deg, #f0d080, #c29542); color: #1d1407; border-color: var(--gold);
        }
        .roster { display: grid; grid-template-columns: repeat(auto-fill, minmax(165px, 1fr)); gap: 12px; margin: 16px 0; }
        .seat-chip {
          background: rgba(0,0,0,0.34); border: 1px solid rgba(255,255,255,0.14);
          border-radius: 12px; padding: 12px;
        }
        .seat-chip.connected { border-color: #63d48c; }
        .seat-chip.bot { border-color: var(--gold); }
        .seat-chip.active-turn { border-color: var(--gold); box-shadow: 0 0 18px rgba(228,191,106,0.45); }
        .banner {
          text-align: center; font-size: 15px; font-weight: 700; color: var(--gold);
          padding: 8px 14px; background: rgba(0,0,0,0.38); border-radius: 12px;
          border: 1px solid var(--gold-soft);
        }
        .zone-label { font-size: 10px; font-weight: 800; letter-spacing: 0.1em; text-transform: uppercase; color: var(--muted); margin: 4px 0; }
        .hint { font-size: 12px; color: var(--muted); }

        /* Living-room Floating HUD Chrome (In-Game) */
        .game-room {
          position: relative; width: 100%; height: 100dvh; overflow: hidden;
          display: flex; align-items: center; justify-content: center;
          user-select: none; cursor: grab;
        }
        .game-room.dragging { cursor: grabbing; }
        .hud-tl {
          position: fixed; top: 14px; left: 16px; z-index: 25;
          display: flex; flex-direction: column; gap: 6px; pointer-events: none;
        }
        .hud-bl {
          position: fixed; bottom: 14px; left: 16px; z-index: 25;
          display: flex; gap: 6px; align-items: center;
          opacity: 0.62; transition: opacity 0.16s ease;
        }
        .hud-bl:hover { opacity: 1; }
        .hud-tr {
          position: fixed; top: 14px; right: 16px; z-index: 25;
          display: flex; gap: 8px; align-items: center;
          opacity: 0.78; transition: opacity 0.16s ease;
        }
        .hud-tr:hover { opacity: 1; }
        .brass-btn {
          background: linear-gradient(180deg, rgba(44,28,18,0.92), rgba(22,14,9,0.94));
          color: var(--gold); border: 1.5px solid var(--gold-dim); border-radius: 999px;
          padding: 7px 13px; font-size: 12px; font-weight: 800; letter-spacing: 0.04em;
          box-shadow: 0 6px 16px rgba(0,0,0,0.55), inset 0 1px 0 rgba(255,235,180,0.2);
          pointer-events: auto;
        }
        .brass-btn:hover { border-color: var(--gold); color: #fff2cc; }
        .brass-plaque {
          background: linear-gradient(180deg, #3c2214, #21120a);
          border: 2px solid var(--gold-dim); border-radius: 14px; padding: 8px 14px;
          box-shadow: 0 10px 24px rgba(0,0,0,0.6), inset 0 1px 0 rgba(255,235,180,0.24);
          pointer-events: auto;
        }
        .plaque-title {
          font-family: Georgia, "Times New Roman", serif;
          font-size: 15px; font-weight: 700; color: var(--gold); letter-spacing: 0.06em;
        }
        .plaque-sub { font-size: 11px; color: #dfd4bc; margin-top: 2px; }

        /* Vintage Paper & Brass Scoresheet Pad */
        .score-pad {
          position: fixed; top: 62px; right: 16px; z-index: 22;
          width: 244px; max-height: 44dvh; overflow-y: auto;
          background: linear-gradient(180deg, #f8f1dc, #ede2c4);
          color: #2b2116; border-radius: 8px; padding: 14px 12px 10px;
          border: 2px solid #9f8048;
          box-shadow: 0 14px 28px rgba(0,0,0,0.55), inset 0 0 18px rgba(130,98,48,0.16);
          transform: rotate(1.1deg);
          font-family: Georgia, "Times New Roman", serif;
        }
        .score-pad::before {
          content: ""; position: absolute; top: -8px; left: 50%; transform: translateX(-50%);
          width: 48px; height: 14px; border-radius: 5px;
          background: linear-gradient(180deg, #f2d586, #9b732b);
          border: 1px solid #593e12; box-shadow: 0 3px 6px rgba(0,0,0,0.4);
        }
        .score-pad h4 {
          margin: 0 0 6px; text-align: center; font-size: 11px; letter-spacing: 0.12em;
          text-transform: uppercase; color: #5b4322; border-bottom: 1.5px solid #bfa26a; padding-bottom: 4px;
        }
        .pad-row {
          display: flex; justify-content: space-between; align-items: center;
          padding: 4px 2px; border-bottom: 1px dashed rgba(110,82,42,0.28); font-size: 13px;
        }
        .pad-row.active { background: rgba(212,165,64,0.22); border-radius: 4px; padding: 4px 5px; font-weight: 700; }
        .pad-pts { font-weight: 800; color: #1b4228; font-variant-numeric: tabular-nums; }
        .pad-pts.neg { color: #9c2520; }
        .pad-history { margin-top: 6px; font-size: 11px; font-family: -apple-system, sans-serif; }
        .pad-history table { width: 100%; border-collapse: collapse; }
        .pad-history th { text-align: left; color: #6a4f28; font-size: 10px; border-bottom: 1px solid #bfa26a; padding: 2px 3px; }
        .pad-history td { padding: 3px; border-bottom: 1px dotted rgba(110,82,42,0.25); }

        /* 3D Tabletop Stage */
        .stage-3d {
          width: 100%; height: 100%; display: flex; align-items: center; justify-content: center;
          perspective: 1550px; perspective-origin: 50% 48%;
        }
        .table-3d {
          position: relative;
          transform-style: preserve-3d;
          transition: transform 0.26s cubic-bezier(0.22, 1, 0.36, 1);
          will-change: transform;
        }
        .table-3d.no-anim { transition: none; }

        /* Physical Mahogany / Walnut / Cedar Table Frame */
        .card-table {
          position: relative;
          width: min(86vw, 1080px); height: min(76dvh, 660px);
          border-radius: 210px;
          padding: 26px;
          transform-style: preserve-3d;
          background:
            linear-gradient(145deg, rgba(255,215,155,0.16), rgba(0,0,0,0.45)),
            var(--rail-tex) center/360px repeat;
          box-shadow:
            0 36px 75px rgba(0,0,0,0.82),
            0 12px 0 #231108,
            0 16px 26px rgba(0,0,0,0.75),
            inset 0 2px 3px rgba(255,228,176,0.34),
            inset 0 -4px 10px rgba(0,0,0,0.65);
          border: 2px solid #8a6429;
        }
        .card-table.rect { border-radius: 46px; }
        .card-table::before {
          content: ""; position: absolute; inset: 18px; border-radius: inherit;
          border: 2.5px solid var(--gold); opacity: 0.72; pointer-events: none;
          box-shadow: 0 0 12px rgba(228,191,106,0.22);
        }
        .felt-bed {
          position: relative; width: 100%; height: 100%; border-radius: 184px;
          transform-style: preserve-3d;
          background:
            var(--lamp),
            linear-gradient(var(--felt-tint), var(--felt-tint)),
            var(--felt-tex) center/340px repeat;
          box-shadow: inset 0 0 46px rgba(0,0,0,0.72), inset 0 0 4px rgba(0,0,0,0.9);
          overflow: visible;
        }
        .card-table.rect .felt-bed { border-radius: 28px; }
        .felt-ring {
          position: absolute; inset: 34px; border-radius: inherit;
          border: 1px solid rgba(228,191,106,0.26); pointer-events: none;
        }

        /* Perimeter Seat Plaques */
        .seat-node {
          position: absolute; transform: translate(-50%, -50%);
          display: flex; flex-direction: column; align-items: center; gap: 6px;
          z-index: 8; transition: filter 0.2s ease;
        }
        .seat-plaque {
          min-width: 148px; padding: 7px 12px; border-radius: 12px; text-align: center;
          background: linear-gradient(180deg, #3c2214, #1e1008);
          border: 1.5px solid var(--gold-dim);
          box-shadow: 0 8px 18px rgba(0,0,0,0.65), inset 0 1px 0 rgba(255,235,180,0.22);
        }
        .seat-node.active .seat-plaque {
          border-color: #ffe28a;
          background: linear-gradient(180deg, #523119, #29160a);
          box-shadow: 0 0 0 2px rgba(255,226,138,0.45), 0 0 30px rgba(242,202,102,0.82), 0 10px 22px rgba(0,0,0,0.68);
        }
        .seat-node.active .seat-name-row::before {
          content: ""; width: 8px; height: 8px; border-radius: 50%; flex-shrink: 0;
          background: radial-gradient(circle at 35% 35%, #fff7cc, #e8b339);
          box-shadow: 0 0 10px #ffe28a;
        }
        .seat-node.active .lacquer-tray {
          border-color: #ffe28a;
          box-shadow: 0 0 0 2px rgba(255,226,138,0.4), 0 0 26px rgba(242,202,102,0.68), 0 8px 18px rgba(0,0,0,0.58);
        }

        /* Physical Diegetic 3D Extruded Table Props (Full-Size Decks, Casino Shoe, Mahjong Wall) */
        .deck-stack {
          position: relative; width: 92px; height: 132px; flex-shrink: 0;
          border-radius: 9px; border: 1.5px dashed rgba(228,191,106,0.32);
          background: rgba(0,0,0,0.18);
          transform-style: preserve-3d;
        }
        .deck-stack.hana { width: 82px; height: 124px; border-radius: 7px; }
        .deck-shadow {
          position: absolute; inset: 0; border-radius: inherit;
          background: rgba(0,0,0,0.48);
          box-shadow: 10px 18px 26px rgba(0,0,0,0.78), 0 4px 10px rgba(0,0,0,0.7);
          transform: translateZ(0px); pointer-events: none;
        }
        .deck-wall {
          position: absolute; pointer-events: none;
          background: repeating-linear-gradient(0deg, #f3ebd6 0 1.5px, #b8a88c 1.5px 2.6px);
          box-shadow: inset 0 0 4px rgba(0,0,0,0.28);
        }
        .deck-wall.w-s { left: 0; bottom: 0; width: 100%; transform-origin: bottom center; transform: rotateX(-90deg); filter: brightness(0.95); }
        .deck-wall.w-n { left: 0; top: 0; width: 100%; transform-origin: top center; transform: rotateX(90deg); filter: brightness(0.72); }
        .deck-wall.w-e {
          top: 0; right: 0; height: 100%; transform-origin: center right; transform: rotateY(90deg);
          background: repeating-linear-gradient(90deg, #f3ebd6 0 1.5px, #b8a88c 1.5px 2.6px);
          filter: brightness(0.84);
        }
        .deck-wall.w-w {
          top: 0; left: 0; height: 100%; transform-origin: center left; transform: rotateY(-90deg);
          background: repeating-linear-gradient(90deg, #f3ebd6 0 1.5px, #b8a88c 1.5px 2.6px);
          filter: brightness(0.78);
        }
        .deck-stack.hana .deck-wall {
          background: repeating-linear-gradient(0deg, #171312 0 2.1px, #47362d 2.1px 3.3px);
        }
        .deck-stack.hana .deck-wall.w-e, .deck-stack.hana .deck-wall.w-w {
          background: repeating-linear-gradient(90deg, #171312 0 2.1px, #47362d 2.1px 3.3px);
        }
        .deck-top {
          position: absolute; inset: 0; border-radius: inherit;
          background: #141c32 url("/parlor/assets/textures/card_back_filigree.png") center/cover;
          border: 1.5px solid #d8b263;
          box-shadow: inset 0 1px 0 rgba(255,244,210,0.3);
        }
        .deck-stack.hana .deck-top {
          background:
            radial-gradient(circle at 38% 32%, rgba(255,230,175,0.14), rgba(14,10,9,0.92) 72%),
            #120e0d;
          border: 2px solid #594435;
          box-shadow: inset 0 0 0 3px rgba(218,175,92,0.22), inset 0 1px 0 rgba(255,240,200,0.22);
        }
        .deck-stack.hana .deck-top::after {
          content: "花"; position: absolute; inset: 0; display: grid; place-items: center;
          font-family: Georgia, serif; font-size: 28px; font-weight: 700;
          color: rgba(232,192,108,0.28); text-shadow: 0 1px 4px rgba(0,0,0,0.8);
        }
        .deck-count-pill {
          position: absolute; bottom: -8px; right: -8px; z-index: 6;
          min-width: 26px; height: 24px; padding: 0 7px; border-radius: 999px;
          background: linear-gradient(180deg, #3c2414, #1b0f07);
          border: 1.5px solid var(--gold); color: #fff2cc;
          font-size: 12px; font-weight: 900; line-height: 21px; text-align: center;
          font-variant-numeric: tabular-nums; box-shadow: 0 4px 10px rgba(0,0,0,0.7);
        }
        .bj-shoe-prop {
          position: relative; width: 88px; height: 110px; flex-shrink: 0;
          transform-style: preserve-3d;
        }
        .bj-shoe-base {
          position: absolute; inset: 0; border-radius: 10px;
          background: rgba(0,0,0,0.52); box-shadow: 10px 18px 26px rgba(0,0,0,0.78);
        }
        .bj-shoe-wall-s {
          position: absolute; left: 0; bottom: 0; width: 100%; height: 32px;
          transform-origin: bottom center; transform: rotateX(-90deg);
          background: linear-gradient(180deg, #3a2013, #170c07);
          border: 1.5px solid #9e7834; display: flex; align-items: center; justify-content: center;
        }
        .bj-shoe-wall-e {
          position: absolute; top: 0; right: 0; width: 32px; height: 100%;
          transform-origin: center right; transform: rotateY(90deg);
          background: linear-gradient(90deg, #2e190f, #120905); border: 1px solid #8a6429;
        }
        .bj-shoe-wall-w {
          position: absolute; top: 0; left: 0; width: 32px; height: 100%;
          transform-origin: center left; transform: rotateY(-90deg);
          background: linear-gradient(90deg, #160b06, #382014); border: 1px solid #8a6429;
        }
        .bj-shoe-top {
          position: absolute; inset: 0; border-radius: 10px;
          transform: translateZ(32px);
          background: linear-gradient(155deg, #422517 0%, #190e09 72%, #3a2216 100%);
          border: 1.5px solid #b58c42;
          box-shadow: inset 0 1px 0 rgba(255,235,180,0.28);
          display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 6px; padding: 8px;
        }
        .bj-shoe-cards {
          width: 62px; height: 54px; border-radius: 5px;
          background: repeating-linear-gradient(180deg, #f3ebd6 0 2px, #c4b396 2px 3.5px);
          border: 1.5px solid #8a1d28; box-shadow: 0 3px 8px rgba(0,0,0,0.55);
        }
        .bj-shoe-prop .deck-count-pill { bottom: -8px; right: -8px; }
        .bj-shoe-decks {
          padding: 1px 7px; border-radius: 999px;
          background: #1b110a; border: 1px solid var(--gold-dim); color: #f0d7a2;
          font-size: 10px; font-weight: 800; letter-spacing: 0.06em;
        }
        .mj-wall-prop {
          position: relative; display: inline-flex; align-items: center; gap: 8px;
          padding: 4px 10px; border-radius: 8px; background: rgba(0,0,0,0.26);
          border: 1px solid rgba(228,191,106,0.28); transform-style: preserve-3d;
        }
        .mj-wall-stack { position: relative; width: 32px; height: 24px; transform-style: preserve-3d; }
        .mj-wall-brick {
          position: absolute; inset: 0; border-radius: 3px;
          background: linear-gradient(180deg, #1b6b45, #0f472d);
          border: 1px solid #8ad4ad;
          box-shadow: 0 4px 0 #ebe1c7, 0 7px 0 #135234, 0 10px 0 #d9ceb0, 0 12px 12px rgba(0,0,0,0.65);
          transform: translateZ(12px);
        }

        /* Genre Grouping in Lobby */
        .genre-section { display: flex; flex-direction: column; gap: 10px; }
        .genre-heading {
          display: flex; align-items: center; gap: 10px;
          font-family: Georgia, "Times New Roman", serif;
          font-size: 15px; font-weight: 700; color: var(--gold); letter-spacing: 0.06em;
          text-transform: uppercase;
        }
        .genre-heading::after {
          content: ""; flex: 1; height: 1px;
          background: linear-gradient(90deg, rgba(228,191,106,0.45), transparent);
        }

        /* Expressive Flair One-Shot Effects (Zero Idle GPU) */
        .table-3d.flair-shake { animation: tableSlamShake 0.38s cubic-bezier(0.36, 0.07, 0.19, 0.97) 1; }
        @keyframes tableSlamShake {
          0%, 100% { filter: brightness(1); }
          15% { margin-top: 7px; margin-left: -6px; filter: brightness(1.12); }
          35% { margin-top: -5px; margin-left: 6px; }
          55% { margin-top: 4px; margin-left: -4px; }
          75% { margin-top: -2px; margin-left: 2px; }
        }
        .flair-stage {
          position: fixed; inset: 0; pointer-events: none; z-index: 42;
          display: flex; align-items: center; justify-content: center; overflow: hidden;
        }
        .flair-ring {
          position: absolute; width: 120px; height: 120px; border-radius: 50%;
          border: 5px solid #f6d780; box-shadow: 0 0 32px rgba(246,215,128,0.85), inset 0 0 24px rgba(246,215,128,0.45);
          animation: flairRingExpand 0.65s cubic-bezier(0.16, 1, 0.3, 1) forwards;
        }
        .flair-ring.knock { border-width: 3px; border-color: rgba(255,244,210,0.8); animation-duration: 0.55s; }
        .flair-ring.flourish { border-style: dashed; border-color: #ffe799; animation: flairSpinBurst 0.72s ease-out forwards; }
        @keyframes flairRingExpand {
          from { transform: scale(0.45); opacity: 0.95; }
          to { transform: scale(4.2); opacity: 0; }
        }
        @keyframes flairSpinBurst {
          from { transform: scale(0.4) rotate(0deg); opacity: 0.98; }
          to { transform: scale(3.6) rotate(220deg); opacity: 0; }
        }
        .flair-thunder-bg {
          position: absolute; inset: -10%;
          background: repeating-conic-gradient(from 0deg, rgba(255,222,120,0.28) 0deg 4deg, transparent 4deg 14deg);
          animation: flairThunderFlash 0.78s ease-out forwards;
        }
        @keyframes flairThunderFlash {
          0% { opacity: 0; transform: scale(0.85) rotate(-8deg); }
          18% { opacity: 1; transform: scale(1.06) rotate(0deg); }
          100% { opacity: 0; transform: scale(1.22) rotate(12deg); }
        }
        .flair-stamp {
          position: relative; padding: 10px 26px; border-radius: 16px;
          background: linear-gradient(180deg, rgba(36,16,8,0.92), rgba(14,7,4,0.96));
          border: 2.5px solid #ffe28a; color: #ffe79c;
          font-family: Georgia, "Times New Roman", serif;
          font-size: 32px; font-weight: 900; letter-spacing: 0.08em;
          text-shadow: 0 3px 14px rgba(255,190,60,0.75);
          box-shadow: 0 18px 46px rgba(0,0,0,0.8), 0 0 36px rgba(242,198,90,0.55);
          animation: flairStampPop 0.85s cubic-bezier(0.18, 0.9, 0.28, 1.1) forwards;
        }
        .flair-stamp small { display: block; font-family: -apple-system, sans-serif; font-size: 12px; letter-spacing: 0.14em; text-transform: uppercase; color: #f4e6c4; text-align: center; }
        @keyframes flairStampPop {
          0% { transform: scale(1.65); opacity: 0; }
          22% { transform: scale(1.0); opacity: 1; }
          76% { transform: scale(1.02); opacity: 1; }
          100% { transform: scale(0.92) translateY(-16px); opacity: 0; }
        }
        .lc-table-wrap {
          display: flex; align-items: flex-end; gap: 18px;
        }
        .tile-pouch {
          position: relative; width: 72px; height: 84px; flex-shrink: 0;
          display: flex; flex-direction: column; align-items: center; justify-content: flex-end;
        }
        .tile-pouch-neck {
          width: 34px; height: 14px; border-radius: 6px 6px 2px 2px;
          background: linear-gradient(180deg, #b89462, #8c6a3d);
          border: 1.5px solid #634723; margin-bottom: -4px; z-index: 2;
        }
        .tile-pouch-cord {
          width: 40px; height: 5px; border-radius: 999px;
          background: linear-gradient(90deg, #6e451e, #e8bf66, #6e451e);
          z-index: 3; margin-bottom: -3px;
        }
        .tile-pouch-body {
          width: 68px; height: 64px; border-radius: 20px 20px 28px 28px;
          background: radial-gradient(circle at 35% 30%, #d4b483, #967346 70%, #6b4e29);
          border: 2px solid #593f1f;
          box-shadow: 0 10px 20px rgba(0,0,0,0.58), inset 0 -6px 12px rgba(40,24,10,0.45);
          display: grid; place-items: center;
          font-family: Georgia, serif; font-size: 20px; font-weight: 900; color: #2b1a0c;
          text-shadow: 0 1px 0 rgba(255,244,216,0.55); font-variant-numeric: tabular-nums;
        }
        .seat-name-row { display: flex; align-items: center; justify-content: center; gap: 6px; font-size: 14px; font-weight: 800; color: #fbf4e3; }
        .seat-meta-row { font-size: 11px; color: #d6c8ab; margin-top: 2px; }
        .wax-seal {
          display: inline-block; padding: 1px 7px; border-radius: 999px;
          font-size: 10px; font-weight: 900; letter-spacing: 0.05em; text-transform: uppercase;
          background: radial-gradient(circle at 30% 30%, #d44235, #7d1912);
          color: #fdebc4; border: 1px solid #f0b36a; box-shadow: 0 2px 5px rgba(0,0,0,0.45);
        }
        .wax-seal.partner { background: radial-gradient(circle at 30% 30%, #2d995b, #155430); }
        .wax-seal.team-a { background: radial-gradient(circle at 30% 30%, #b88a34, #664912); }
        .wax-seal.team-b { background: radial-gradient(circle at 30% 30%, #2d588a, #152d4a); }

        /* Mini Fanned Face-Down Card Backs at Each Seat */
        .mini-fan {
          position: relative; height: 34px; width: 110px; display: flex; justify-content: center; align-items: flex-end;
        }
        .mini-back {
          position: absolute; width: 24px; height: 34px; border-radius: 4px;
          background: #141c32 url("/parlor/assets/textures/card_back_filigree.png") center/cover;
          border: 1px solid #d8b263; box-shadow: 0 3px 6px rgba(0,0,0,0.55);
          transform-origin: bottom center;
        }

        /* Center Felt Play Arena */
        .center-arena {
          position: absolute; top: 50%; left: 50%; transform: translate(-50%, -50%);
          display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 10px;
          z-index: 6; max-width: 68%; transform-style: preserve-3d;
        }
        .table-medallion {
          display: inline-flex; align-items: center; gap: 8px; padding: 5px 14px; border-radius: 999px;
          background: linear-gradient(180deg, rgba(46,28,16,0.92), rgba(22,12,7,0.95));
          border: 1.5px solid var(--gold); color: var(--gold);
          font-size: 12px; font-weight: 800; letter-spacing: 0.05em;
          box-shadow: 0 6px 16px rgba(0,0,0,0.55);
        }
        .trick-felt {
          display: flex; flex-wrap: wrap; gap: 10px; justify-content: center; align-items: center;
          min-height: 146px; padding: 8px; transform-style: preserve-3d;
        }

        /* Real Classic Playing Cards (Multi-Pip + Illustrated Face Art) */
        .card {
          position: relative; width: 92px; height: 132px; border-radius: 10px;
          background: linear-gradient(160deg, #fffdf7, #f3ead3); color: #1b1815;
          border: 1.5px solid #cbbca0;
          box-shadow: 0 12px 24px rgba(0,0,0,0.58), 0 2px 4px rgba(0,0,0,0.35), inset 0 0 0 3px rgba(210,188,144,0.22);
          display: flex; flex-direction: column; justify-content: space-between;
          font-weight: 900; overflow: hidden;
          animation: cardThrow 0.24s cubic-bezier(0.2, 0.9, 0.3, 1.05) both;
        }
        .card.red { color: #b92020; }
        .card.trump {
          background: radial-gradient(circle at 50% 42%, #2c2663, #141030 85%);
          color: #f4d682; border-color: #d8b263;
          box-shadow: 0 12px 24px rgba(0,0,0,0.62), inset 0 0 0 3px rgba(228,191,106,0.32);
        }
        .card.face-art { padding: 0; border-color: #d8b263; background: #f4ecda; }
        .card.face-art .face-art-img { width: 100%; height: 100%; object-fit: cover; display: block; }
        .card-pip-tl {
          position: absolute; top: 3px; left: 4px; z-index: 2;
          display: flex; flex-direction: column; align-items: center; line-height: 0.95;
          font-size: 13px; font-weight: 900;
        }
        .card.face-art .card-pip-tl {
          top: 0; left: 0; padding: 3px 6px;
          background: rgba(250,245,232,0.92); border-right: 1px solid #d2c29d; border-bottom: 1px solid #d2c29d;
          border-radius: 0 0 8px 0;
        }
        .card.trump.face-art .card-pip-tl { background: rgba(20,16,48,0.92); color: #f4d682; border-color: #d8b263; }
        .card-seat-bar {
          position: absolute; left: 0; right: 0; bottom: 0; z-index: 2; padding: 2px 5px;
          background: rgba(16,12,8,0.82); color: #f7f1e3; font-size: 10px; font-weight: 700;
          text-align: center; white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
        }
        .pip-field {
          position: absolute; inset: 16px 14px 20px 14px;
        }
        .pip {
          position: absolute; transform: translate(-50%, -50%);
          font-size: 18px; line-height: 1;
        }
        .pip.big { font-size: 38px; }
        .pip.flip { transform: translate(-50%, -50%) rotate(180deg); }
        .trump-emblem {
          position: absolute; inset: 10px 8px 20px 8px;
          border: 1.5px solid rgba(228,191,106,0.55); border-radius: 6px;
          display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 4px;
        }
        .trump-num {
          font-family: Georgia, "Times New Roman", serif;
          font-size: 26px; font-weight: 900; color: #f6dc8d; text-shadow: 0 2px 6px rgba(0,0,0,0.6);
        }
        .card.hana { width: 86px; height: 122px; font-size: 11px; padding: 7px; background: #f8f2e4; border: 2px solid #231c16; }
        .card.hana.bright { border-color: #e4a830; box-shadow: 0 0 16px rgba(228,168,48,0.45), 0 10px 20px rgba(0,0,0,0.55); }
        .hana-card-box {
          position: relative; width: 82px; height: 124px; display: inline-block;
          border-radius: 7px; overflow: hidden; background: #1b1918;
          border: 1.5px solid #2d2620;
          box-shadow: 0 3px 0 #0d0a09, 0 11px 18px rgba(0,0,0,0.62);
          transform: translateZ(3px);
          animation: cardThrow 0.22s ease-out;
        }
        .hana-card-box.bright { border-color: #e4a830; box-shadow: 0 0 16px rgba(228,168,48,0.42), 0 10px 18px rgba(0,0,0,0.58); }
        .hana-bright-img { width: 100%; height: 100%; object-fit: cover; transform: scale(1.16); display: block; }
        .hana-svg { width: 100%; height: 100%; display: block; }
        .hana-month-pill {
          position: absolute; top: 4px; left: 4px; z-index: 3;
          min-width: 22px; height: 20px; padding: 0 5px; border-radius: 5px;
          background: rgba(18,14,12,0.92); border: 1px solid rgba(244,216,138,0.72);
          color: #fff3cc; font-size: 12px; font-weight: 900; line-height: 18px;
          text-align: center; font-variant-numeric: tabular-nums;
          -webkit-font-smoothing: antialiased; pointer-events: none;
        }
        .hana-kind-badge {
          position: absolute; top: 4px; right: 4px; z-index: 3;
          pointer-events: none; display: inline-grid; place-items: center;
        }
        .hana-kind-badge.bright {
          width: 18px; height: 18px; border-radius: 50%; background: #e8b438;
          color: #1c1206; border: 1px solid #fff5c8; font-size: 11px; font-weight: 900;
        }
        .hana-kind-badge.animal {
          width: 18px; height: 18px; border-radius: 50%; background: #c97d22;
          color: #fff6dc; border: 1px solid #ffe6a8; font-size: 10px; font-weight: 900;
        }
        .hana-kind-badge.rib-red {
          width: 10px; height: 16px; border-radius: 2px; background: #cf2a24; border: 1px solid #fbe3a1;
        }
        .hana-kind-badge.rib-blue {
          width: 10px; height: 16px; border-radius: 2px; background: #2652a3; border: 1px solid #bfd7ff;
        }

        /* Stacked Book Piles (Spades) */
        .book-stack { display: flex; align-items: center; min-height: 36px; padding-left: 8px; margin-top: 2px; }
        .book-card {
          width: 26px; height: 36px; margin-left: -10px; border-radius: 4px;
          background: #141c32 url("/parlor/assets/textures/card_back_filigree.png") center/cover;
          border: 1px solid #d8b263; color: #f6e7c2; font-size: 9px; font-weight: 900;
          display: inline-flex; align-items: center; justify-content: center; text-shadow: 0 1px 3px #000;
          box-shadow: 0 2px 0 #8a7750, 0 5px 8px rgba(0,0,0,0.55);
        }
        .book-card.alt { transform: rotate(7deg) translateY(2px); }
        .book-card.even { transform: rotate(-6deg); }
        .book-card.bag { border-color: #f4a261; box-shadow: 0 0 8px rgba(244,162,97,0.65); }

        /* Hand-Over / Match-Over Floating Brass Medallion */
        .gameover-float {
          position: fixed; top: 14px; left: 50%; transform: translateX(-50%); z-index: 28;
          display: flex; flex-wrap: wrap; align-items: center; gap: 14px;
          padding: 10px 18px; border-radius: 16px;
          background: linear-gradient(180deg, rgba(54,32,18,0.96), rgba(26,15,9,0.98));
          border: 2px solid var(--gold); box-shadow: 0 14px 36px rgba(0,0,0,0.75);
          max-width: min(92vw, 760px);
        }
        .renege-float {
          position: fixed; bottom: 64px; left: 50%; transform: translateX(-50%); z-index: 26;
          border-radius: 14px; padding: 10px 16px; display: flex; flex-direction: column; align-items: center; gap: 8px;
          border: 2px solid #f4a261; background: rgba(45,16,12,0.94); box-shadow: 0 12px 30px rgba(0,0,0,0.7);
        }
        .renege-float.caught { border-color: #63d48c; background: rgba(14,48,28,0.94); }

        /* Mahjong & Lettercraft inside 3D Tabletop */
        .mj-tile { width: 48px; height: 64px; object-fit: contain; display: inline-block; filter: drop-shadow(0 5px 7px rgba(0,0,0,0.52)); }
        .mj-tile.river { width: 34px; height: 46px; }
        .mj-tile.riichi-side { transform: rotate(90deg); margin: 0 6px; }
        .mj-tile.mini-back { width: 16px; height: 22px; margin-left: -4px; }
        .mj-compass {
          width: 100%; height: 100%; padding: 14px;
          display: grid; grid-template-columns: 1fr 250px 1fr; grid-template-rows: auto 1fr auto;
          gap: 10px; align-items: center;
        }
        .mj-seat-north { grid-column: 1 / 4; grid-row: 1; max-width: 580px; width: 100%; justify-self: center; }
        .mj-seat-west { grid-column: 1; grid-row: 2; }
        .mj-center-hub {
          grid-column: 2; grid-row: 2;
          background: radial-gradient(circle at 50% 40%, #1d2824, #0d1412);
          border: 2.5px solid var(--gold); border-radius: 16px; padding: 10px;
          box-shadow: inset 0 0 18px rgba(0,0,0,0.75), 0 10px 22px rgba(0,0,0,0.5);
          display: flex; flex-direction: column; align-items: center; gap: 8px; text-align: center;
        }
        .mj-seat-south { grid-column: 3; grid-row: 2; }
        .mj-seat-east { grid-column: 1 / 4; grid-row: 3; max-width: 580px; width: 100%; justify-self: center; }
        .mj-river-6 { display: grid; grid-template-columns: repeat(6, 34px); gap: 2px; align-items: center; }
        .wind-badge {
          display: inline-flex; align-items: center; justify-content: center;
          width: 24px; height: 24px; border-radius: 6px; font-weight: 900; font-size: 14px;
          background: rgba(228,191,106,0.18); border: 1px solid var(--gold); color: var(--gold);
        }
        .wind-badge.dealer { background: #8f2d29; border-color: #f3c46b; color: #fff; }
        .tenbou { display: inline-flex; align-items: center; justify-content: center; width: 52px; height: 9px; border-radius: 999px; background: #f5eedb; border: 1px solid #9e8d6c; }
        .tenbou::after { content: ""; width: 4px; height: 4px; border-radius: 50%; background: #c41f1f; }
        .flower-chip { font-size: 10px; font-weight: 700; padding: 2px 6px; border-radius: 5px; background: #4a1c2c; border: 1px solid #e6a863; color: #fde8b8; }
        .yaku-pill { display: inline-flex; align-items: center; gap: 5px; padding: 3px 9px; border-radius: 999px; background: rgba(0,0,0,0.45); border: 1px solid var(--gold); font-size: 11px; font-weight: 700; }

        .board15 {
          display: grid; grid-template-columns: repeat(15, 34px); gap: 2px;
          padding: 10px; background: #3b2414; border-radius: 14px; border: 3px solid var(--gold);
          box-shadow: 0 22px 48px rgba(0,0,0,0.72);
        }
        .sq {
          width: 34px; height: 34px; border-radius: 4px; font-size: 9px; font-weight: 800;
          display: flex; align-items: center; justify-content: center; background: #2c4a39; color: rgba(255,255,255,0.65);
        }
        .sq.tw { background: #8f2d29; color: #fff; }
        .sq.dw { background: #a85c48; color: #fff; }
        .sq.tl { background: #255887; color: #fff; }
        .sq.dl { background: #4a7ea3; color: #fff; }
        .sq.placed {
          position: relative;
          background: linear-gradient(180deg, rgba(255,244,218,0.22), rgba(120,74,28,0.24)), url("/parlor/assets/textures/maple_wood.png") center/cover;
          color: #261408; font-size: 17px; font-weight: 900;
          box-shadow: inset 0 -2px 0 rgba(0,0,0,0.32), 0 2px 4px rgba(0,0,0,0.4);
        }
        .sq-pts {
          position: absolute; right: 2px; bottom: 1px; font-size: 8px; font-weight: 800; line-height: 1; opacity: 0.72;
        }
        .sq.placed.last-word {
          box-shadow: inset 0 0 0 2px rgba(246, 212, 118, 0.85), 0 0 10px rgba(246, 212, 118, 0.45);
        }
        .sq.placed.last-placed {
          background: linear-gradient(180deg, #fff6d6, #f0c96a 85%, #c79434);
          color: #1c0f04;
          box-shadow: inset 0 0 0 2px #fff7d6, 0 0 14px rgba(246, 200, 76, 0.9), 0 4px 10px rgba(0,0,0,0.55);
          z-index: 2;
        }
        .sq.placed.last-placed.fresh {
          animation: lcTileDrop 420ms cubic-bezier(0.22, 1.28, 0.36, 1) both;
        }
        @keyframes lcTileDrop {
          0% { transform: translateY(-22px) scale(1.26); filter: brightness(1.35); opacity: 0.15; }
          65% { transform: translateY(1px) scale(0.96); filter: brightness(1.12); opacity: 1; }
          100% { transform: translateY(0) scale(1); filter: brightness(1); opacity: 1; }
        }
        .lc-last-float {
          position: fixed; top: 18px; left: 50%; transform: translateX(-50%); z-index: 24;
          display: inline-flex; align-items: center; gap: 10px; padding: 8px 16px; border-radius: 999px;
          background: linear-gradient(180deg, rgba(46, 28, 15, 0.95), rgba(20, 12, 7, 0.96));
          border: 2px solid var(--gold); box-shadow: 0 10px 26px rgba(0,0,0,0.65), inset 0 1px 0 rgba(255,244,210,0.28);
          color: #fbf3de; font-size: 13px; white-space: nowrap; max-width: min(88vw, 680px);
        }
        .lc-last-float.fresh { animation: lcBannerPop 340ms ease-out both; }
        @keyframes lcBannerPop {
          0% { transform: translateX(-50%) translateY(-10px) scale(0.96); opacity: 0.2; }
          100% { transform: translateX(-50%) translateY(0) scale(1); opacity: 1; }
        }
        .lc-who { color: var(--gold); font-weight: 800; }
        .lc-word-chip {
          display: inline-flex; align-items: center; padding: 2px 9px; border-radius: 6px;
          background: linear-gradient(180deg, #fff3c8, #e6be63); color: #241206;
          font-weight: 900; letter-spacing: 0.08em; font-size: 13px;
          box-shadow: inset 0 -1px 0 rgba(0,0,0,0.28);
        }
        .lc-pts-pill { font-weight: 900; color: #7ae59d; font-variant-numeric: tabular-nums; }
        .lc-pass-tag { font-style: italic; color: #e2c99b; }
        .pad-history tr.latest td { font-weight: 800; color: #2c1606; background: rgba(228,191,106,0.24); }
        @media (prefers-reduced-motion: reduce) {
          .sq.placed.last-placed.fresh, .lc-last-float.fresh, .ws-die.bouncing, .ws-hg-body.flipping, .ws-sand-stream { animation: none !important; }
        }

        /* Wordshake 3D Bouncing Dice, Sand Egg Timer & Word Comparison */
        .ws-layout {
          display: flex; align-items: center; justify-content: center; gap: 28px;
          transform-style: preserve-3d;
        }
        .ws-tray {
          display: grid; gap: 10px; padding: 18px; border-radius: 22px;
          background:
            linear-gradient(150deg, rgba(255,220,165,0.16), rgba(0,0,0,0.52)),
            var(--rail-tex) center/320px repeat;
          border: 3px solid var(--gold);
          box-shadow: 0 28px 54px rgba(0,0,0,0.78), 0 10px 0 #261308, inset 0 2px 6px rgba(255,232,185,0.3);
          transform-style: preserve-3d;
        }
        .ws-tray.grid4 { grid-template-columns: repeat(4, 82px); }
        .ws-tray.grid5 { grid-template-columns: repeat(5, 68px); gap: 8px; padding: 14px; }
        .ws-well {
          width: 82px; height: 82px; border-radius: 14px; position: relative;
          background: radial-gradient(circle at 50% 45%, #2b190d, #170c05);
          box-shadow: inset 0 4px 10px rgba(0,0,0,0.85), inset 0 0 0 1px rgba(228,191,106,0.22);
          display: flex; align-items: center; justify-content: center;
          transform-style: preserve-3d;
        }
        .ws-tray.grid5 .ws-well { width: 68px; height: 68px; border-radius: 12px; }
        .ws-die {
          --d: 72px; --h: 18px;
          width: var(--d); height: var(--d); position: relative;
          transform-style: preserve-3d;
          transform: translateZ(2px) rotateX(var(--tx, 0deg)) rotateY(var(--ty, 0deg));
          transition: transform 0.25s ease, filter 0.2s ease;
        }
        .ws-tray.grid5 .ws-die { --d: 60px; --h: 15px; }
        .ws-die.bouncing {
          animation: wsDieBounce 820ms cubic-bezier(0.22, 0.85, 0.34, 1) both;
        }
        @keyframes wsDieBounce {
          0% { transform: translateZ(150px) rotateX(220deg) rotateY(165deg) rotateZ(95deg) scale(0.86); opacity: 0.1; }
          44% { transform: translateZ(0px) rotateX(-16deg) rotateY(14deg) rotateZ(-8deg) scale(1.03); opacity: 1; }
          64% { transform: translateZ(34px) rotateX(14deg) rotateY(-10deg) rotateZ(6deg) scale(0.98); }
          80% { transform: translateZ(1px) rotateX(-6deg) rotateY(5deg) rotateZ(-2deg) scale(1.01); }
          90% { transform: translateZ(10px) rotateX(4deg) rotateY(-3deg) rotateZ(1deg); }
          100% { transform: translateZ(2px) rotateX(var(--tx, 0deg)) rotateY(var(--ty, 0deg)) rotateZ(0deg); opacity: 1; }
        }
        .ws-die-top {
          position: absolute; inset: 0; border-radius: 12px;
          transform: translateZ(var(--h));
          background:
            radial-gradient(circle at 50% 42%, #fffdf6 35%, #f0e3c6 78%, #d6c198 100%);
          border: 1.5px solid #c7af82;
          box-shadow: inset 0 2px 4px rgba(255,255,255,0.9), inset 0 -4px 8px rgba(110,74,28,0.22), 0 2px 6px rgba(0,0,0,0.25);
          display: flex; align-items: center; justify-content: center;
        }
        .ws-die-face {
          font-family: Georgia, "Times New Roman", serif;
          font-size: 38px; font-weight: 900; color: #241307; line-height: 1;
          text-shadow: 0 1px 0 rgba(255,255,255,0.85);
          display: inline-flex; flex-direction: column; align-items: center;
        }
        .ws-tray.grid5 .ws-die-face { font-size: 30px; }
        .ws-die-face.qu { font-size: 31px; letter-spacing: -0.04em; }
        .ws-tray.grid5 .ws-die-face.qu { font-size: 24px; }
        .ws-die-bar { width: 16px; height: 2.5px; border-radius: 2px; background: #6b4823; margin-top: 1px; opacity: 0.72; }
        .ws-die-side {
          position: absolute; background: linear-gradient(180deg, #e5d4b0, #b89c6c);
          border: 1px solid rgba(120,86,44,0.45);
        }
        .ws-die-side.front { width: var(--d); height: var(--h); left: 0; bottom: 0; transform-origin: bottom center; transform: rotateX(-90deg); border-radius: 0 0 8px 8px; }
        .ws-die-side.back { width: var(--d); height: var(--h); left: 0; top: 0; transform-origin: top center; transform: rotateX(90deg); background: linear-gradient(180deg, #d7c399, #9d8052); }
        .ws-die-side.left { width: var(--h); height: var(--d); left: 0; top: 0; transform-origin: center left; transform: rotateY(-90deg); background: linear-gradient(90deg, #cdb68a, #9e8152); }
        .ws-die-side.right { width: var(--h); height: var(--d); right: 0; top: 0; transform-origin: center right; transform: rotateY(90deg); background: linear-gradient(90deg, #b59867, #dfd0ae); }
        .ws-die.lit .ws-die-top {
          background: radial-gradient(circle at 50% 42%, #fff8d6 25%, #f6ca62 85%, #d6982b 100%);
          border-color: #fff6cf;
          box-shadow: inset 0 0 0 2px #fff8d6, 0 0 22px rgba(246,200,76,0.95);
        }
        .ws-die.lit { transform: translateZ(14px) scale(1.06); z-index: 5; }
        .ws-die-step {
          position: absolute; top: 4px; right: 5px; width: 18px; height: 18px; border-radius: 50%;
          background: #241307; color: #ffe391; font-size: 10px; font-weight: 900;
          display: none; align-items: center; justify-content: center;
        }
        .ws-die.lit .ws-die-step { display: inline-flex; }

        /* 3D Sand Egg Timer (Hourglass) */
        .ws-hg-wrap {
          display: flex; flex-direction: column; align-items: center; gap: 10px;
          padding: 14px 16px; border-radius: 20px;
          background: linear-gradient(180deg, rgba(44,25,13,0.92), rgba(20,11,6,0.96));
          border: 2px solid var(--gold);
          box-shadow: 0 22px 44px rgba(0,0,0,0.72), inset 0 1px 0 rgba(255,244,210,0.22);
          transform: translateZ(16px) rotateX(-14deg);
          transform-style: preserve-3d;
        }
        .ws-hg-body {
          width: 112px; height: 184px; position: relative;
          display: flex; flex-direction: column; align-items: center; justify-content: space-between;
          transform-style: preserve-3d;
        }
        .ws-hg-body.flipping { animation: wsHourglassFlip 700ms cubic-bezier(0.3, 0.9, 0.35, 1) both; }
        @keyframes wsHourglassFlip {
          0% { transform: rotateZ(180deg) scale(0.92); }
          100% { transform: rotateZ(0deg) scale(1); }
        }
        .ws-hg-cap {
          width: 106px; height: 16px; border-radius: 999px; z-index: 3;
          background: linear-gradient(180deg, #9d6d37, #5e3919 55%, #371e0b);
          border: 1.5px solid #e7c06e;
          box-shadow: 0 4px 10px rgba(0,0,0,0.6), inset 0 2px 2px rgba(255,235,190,0.35);
        }
        .ws-hg-pillar {
          position: absolute; top: 14px; bottom: 14px; width: 6px; border-radius: 4px;
          background: linear-gradient(90deg, #8b6729, #f7df99 45%, #7e5920);
          box-shadow: 0 2px 6px rgba(0,0,0,0.55);
        }
        .ws-hg-pillar.left { left: 10px; }
        .ws-hg-pillar.right { right: 10px; }
        .ws-hg-svg { position: absolute; inset: 14px 14px; width: 84px; height: 156px; overflow: visible; filter: drop-shadow(0 6px 10px rgba(0,0,0,0.45)); }
        .ws-sand-stream {
          stroke: #f5cd6d; stroke-width: 2.6; stroke-linecap: round;
          stroke-dasharray: 4 4; animation: wsSandFall 280ms linear infinite;
        }
        .ws-sand-stream.stopped { animation: none; opacity: 0; }
        @keyframes wsSandFall {
          from { stroke-dashoffset: 8; }
          to { stroke-dashoffset: 0; }
        }
        .ws-timer-readout {
          font-family: Georgia, serif; font-size: 24px; font-weight: 900; letter-spacing: 0.04em;
          color: #fbecc6; font-variant-numeric: tabular-nums;
          padding: 4px 14px; border-radius: 999px;
          background: rgba(0,0,0,0.48); border: 1px solid rgba(228,191,106,0.55);
        }
        .ws-timer-readout.urgent {
          color: #ffb09c; border-color: #f06e53;
          box-shadow: 0 0 16px rgba(240,110,83,0.55);
        }

        /* Wordshake Post-Round Comparison Overlay */
        .ws-compare-panel {
          position: fixed; bottom: 64px; left: 50%; transform: translateX(-50%); z-index: 26;
          width: min(94vw, 980px); max-height: 44dvh; overflow-y: auto;
          background: linear-gradient(180deg, rgba(38,22,12,0.96), rgba(18,10,6,0.98));
          border: 2px solid var(--gold); border-radius: 18px; padding: 14px 16px;
          box-shadow: 0 18px 44px rgba(0,0,0,0.82); display: flex; flex-direction: column; gap: 10px;
        }
        .ws-compare-head { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 10px; }
        .ws-compare-cols { display: grid; grid-template-columns: repeat(auto-fit, minmax(190px, 1fr)); gap: 10px; }
        .ws-col {
          background: rgba(255,244,218,0.06); border: 1px solid rgba(228,191,106,0.28);
          border-radius: 12px; padding: 9px 10px; display: flex; flex-direction: column; gap: 7px;
        }
        .ws-col.winner { border-color: var(--gold); background: rgba(228,191,106,0.14); }

        /* 3D Ivory & Brass Dominoes Table */
        .dom-arena {
          position: absolute; inset: 0; transform-style: preserve-3d;
          display: flex; align-items: center; justify-content: center;
        }
        .dom-chain-stage {
          position: relative; width: 720px; height: 340px;
          transform-style: preserve-3d;
        }
        .dom-chain-origin {
          position: absolute; left: 50%; top: 50%;
          transform-style: preserve-3d;
        }
        .dom-bone {
          --dw: 80px; --dh: 40px; --dz: 13px;
          position: absolute; width: var(--dw); height: var(--dh);
          transform-style: preserve-3d;
          transition: transform 260ms cubic-bezier(0.22, 1, 0.36, 1);
        }
        .dom-bone.fresh .dom-top {
          box-shadow: inset 0 0 0 2px #f6d57a, 0 0 22px rgba(246,204,88,0.85), inset 0 -3px 6px rgba(105,78,42,0.22);
        }
        .dom-bone.scored .dom-top {
          box-shadow: inset 0 0 0 2.5px #ffe99d, 0 0 28px rgba(250,210,82,0.95);
        }
        .dom-shadow {
          position: absolute; inset: -2px; border-radius: 7px;
          background: rgba(12,6,2,0.52); filter: blur(4px);
          transform: translateZ(0px) translate(3px, 5px);
        }
        .dom-top {
          position: absolute; inset: 0; border-radius: 7px;
          transform: translateZ(var(--dz));
          background: linear-gradient(155deg, #fffef9 0%, #f5ebd4 56%, #e1d0ad 100%);
          border: 1.5px solid #bda57a;
          box-shadow: inset 0 1.5px 3px rgba(255,255,255,0.92), inset 0 -3px 6px rgba(110,80,38,0.22);
          display: grid; grid-template-columns: 1fr 2px 1fr; align-items: stretch;
          padding: 3px;
        }
        .dom-divider {
          background: linear-gradient(180deg, #8b6a38, #4d3518 50%, #8b6a38);
          border-radius: 1px; margin: 3px 0; position: relative;
        }
        .dom-spinner {
          position: absolute; left: 50%; top: 50%; width: 7px; height: 7px;
          transform: translate(-50%, -50%); border-radius: 50%;
          background: radial-gradient(circle at 35% 32%, #fff3c2, #cfa042 60%, #7d5717 100%);
          box-shadow: 0 1px 2px rgba(0,0,0,0.55);
        }
        .dom-half {
          display: grid; grid-template-columns: repeat(3, 1fr); grid-template-rows: repeat(3, 1fr);
          place-items: center; padding: 2px;
        }
        .dom-pip {
          width: 7px; height: 7px; border-radius: 50%;
          background: radial-gradient(circle at 35% 35%, #3a2d24 0%, #140f0c 72%, #070504 100%);
          box-shadow: inset 0 1px 1.5px rgba(255,255,255,0.22), 0 0.5px 0 rgba(255,255,255,0.65);
        }
        .dom-pip.p6 { background: radial-gradient(circle at 35% 35%, #7c1f1f 0%, #3d0b0b 75%, #1c0404 100%); }
        .dom-pip.p5 { background: radial-gradient(circle at 35% 35%, #1d5742 0%, #0d2f23 75%, #061812 100%); }
        .dom-side {
          position: absolute; border: 0.5px solid rgba(98,72,38,0.45);
          background: linear-gradient(180deg, #e7d8b8, #b59c6f);
        }
        .dom-side.front { width: var(--dw); height: var(--dz); left: 0; bottom: 0; transform-origin: bottom center; transform: rotateX(-90deg); border-radius: 0 0 4px 4px; }
        .dom-side.back { width: var(--dw); height: var(--dz); left: 0; top: 0; transform-origin: top center; transform: rotateX(90deg); background: linear-gradient(180deg, #d7c49e, #987e52); }
        .dom-side.left { width: var(--dz); height: var(--dh); left: 0; top: 0; transform-origin: center left; transform: rotateY(-90deg); background: linear-gradient(90deg, #ccb68c, #9a8053); }
        .dom-side.right { width: var(--dz); height: var(--dh); right: 0; top: 0; transform-origin: center right; transform: rotateY(90deg); background: linear-gradient(90deg, #b29668, #e0d0ae); }
        .dom-boneyard {
          position: absolute; right: 28px; top: 50%; transform: translateY(-50%) translateZ(2px);
          transform-style: preserve-3d; display: flex; flex-direction: column; align-items: center; gap: 6px;
        }
        .dom-boneyard-stack {
          --bw: 56px; --bh: 90px;
          position: relative; width: var(--bw); height: var(--bh);
          transform-style: preserve-3d;
        }
        .dom-boneyard-top {
          position: absolute; inset: 0; border-radius: 8px;
          background:
            radial-gradient(circle at 50% 50%, rgba(236,198,116,0.22) 0 18%, transparent 19%),
            linear-gradient(155deg, #4f2c16 0%, #2b1509 62%, #190b04 100%);
          border: 1.5px solid #d4aa57;
          box-shadow: inset 0 0 0 3px rgba(212,170,87,0.24), inset 0 2px 4px rgba(255,235,190,0.2);
          display: flex; align-items: center; justify-content: center;
          color: #e9c46f; font-family: Georgia, serif; font-size: 18px; font-weight: 800;
        }
        .dom-boneyard-wall {
          position: absolute; background: repeating-linear-gradient(180deg, #f0e2c4 0 5px, #8c6b3d 5px 6px, #351b0c 6px 8px);
          border: 0.5px solid rgba(70,42,18,0.6);
        }
        .dom-boneyard-wall.s { width: var(--bw); left: 0; bottom: 0; transform-origin: bottom center; transform: rotateX(-90deg); }
        .dom-boneyard-wall.n { width: var(--bw); left: 0; top: 0; transform-origin: top center; transform: rotateX(90deg); }
        .dom-boneyard-wall.e { height: var(--bh); right: 0; top: 0; transform-origin: center right; transform: rotateY(90deg); background: repeating-linear-gradient(90deg, #f0e2c4 0 5px, #8c6b3d 5px 6px, #351b0c 6px 8px); }
        .dom-boneyard-wall.w { height: var(--bh); left: 0; top: 0; transform-origin: center left; transform: rotateY(-90deg); background: repeating-linear-gradient(90deg, #e0cfa8 0 5px, #7a5c32 5px 6px, #2b1509 6px 8px); }
        .dom-ends-medallion {
          position: absolute; top: 14px; left: 50%; transform: translateX(-50%) translateZ(16px);
          display: inline-flex; align-items: center; gap: 10px;
          padding: 5px 14px; border-radius: 999px;
          background: linear-gradient(180deg, rgba(40,24,13,0.92), rgba(22,12,6,0.95));
          border: 1.5px solid rgba(228,191,106,0.65);
          box-shadow: 0 8px 20px rgba(0,0,0,0.5);
          font-size: 13px; font-weight: 800; color: #f8ecd0; letter-spacing: 0.03em;
        }
        .dom-ends-medallion.five-hit {
          border-color: #ffe38e; color: #ffe799;
          box-shadow: 0 0 22px rgba(246,204,88,0.75), 0 8px 20px rgba(0,0,0,0.5);
        }
        .dom-last-callout {
          position: absolute; bottom: 16px; left: 50%; transform: translateX(-50%) translateZ(16px);
          padding: 5px 14px; border-radius: 999px;
          background: rgba(24,14,7,0.88); border: 1px solid rgba(228,191,106,0.55);
          color: #f6e7c5; font-size: 12px; font-weight: 800; white-space: nowrap;
        }
        .dom-last-callout.scored { border-color: #ffe28a; color: #ffe694; background: rgba(68,42,10,0.92); }
        .dom-seat-reveal { display: flex; flex-wrap: wrap; gap: 4px; margin-top: 5px; justify-content: center; }
        .dom-mini-bone {
          display: inline-flex; align-items: center; gap: 2px;
          padding: 2px 6px; border-radius: 4px;
          background: linear-gradient(180deg, #fffdf6, #e4d4b0);
          border: 1px solid #a88f62; color: #1b120b;
          font-size: 11px; font-weight: 900; font-variant-numeric: tabular-nums;
          box-shadow: 0 2px 4px rgba(0,0,0,0.35);
        }
        .dom-mini-bone .sep { color: #8c6b3d; font-weight: 700; }
        .ws-col-head { display: flex; justify-content: space-between; align-items: baseline; gap: 6px; border-bottom: 1px solid rgba(228,191,106,0.2); padding-bottom: 5px; }
        .ws-col-words { display: flex; flex-wrap: wrap; gap: 5px; }
        .ws-wchip {
          display: inline-flex; align-items: center; gap: 4px; padding: 3px 8px; border-radius: 7px;
          font-size: 12px; font-weight: 800; letter-spacing: 0.04em; cursor: pointer;
          border: 1px solid rgba(114,224,154,0.55); background: rgba(26,76,46,0.72); color: #eafff0;
        }
        .ws-wchip:hover { border-color: #fff2b8; background: rgba(40,108,65,0.92); }
        .ws-wchip.dup {
          text-decoration: line-through; opacity: 0.65;
          border-color: rgba(244,162,97,0.45); background: rgba(88,42,24,0.55); color: #f4d3b6;
        }
        .ws-wchip.missed {
          border-color: rgba(228,191,106,0.45); background: rgba(64,46,24,0.68); color: #f6e4bc;
        }
        .ws-wchip-pts { font-size: 10px; opacity: 0.85; font-variant-numeric: tabular-nums; }
        .ws-missed-bar { display: flex; flex-wrap: wrap; align-items: center; gap: 6px; padding-top: 6px; border-top: 1px solid rgba(228,191,106,0.22); }

        /* Poker & Blackjack Casino Felt, Chips & Cards */
        .pot-banner {
          display: inline-flex; align-items: center; gap: 10px; padding: 7px 18px; border-radius: 999px;
          background: linear-gradient(180deg, rgba(24,14,8,0.92), rgba(10,6,3,0.96));
          border: 2px solid var(--gold); color: #fbecc6; font-family: Georgia, serif;
          font-size: 17px; font-weight: 800; box-shadow: 0 8px 20px rgba(0,0,0,0.65);
        }
        .chip-stack-vis { display: inline-flex; align-items: center; gap: 3px; }
        .chip-disc {
          width: 18px; height: 18px; border-radius: 50%; display: inline-block;
          border: 2px dashed rgba(255,255,255,0.8); box-shadow: 0 2px 5px rgba(0,0,0,0.55);
        }
        .chip-disc.gold { background: radial-gradient(circle at 35% 35%, #f6d57a, #b47c18); }
        .chip-disc.red { background: radial-gradient(circle at 35% 35%, #e5534b, #8f1d1d); }
        .chip-disc.blue { background: radial-gradient(circle at 35% 35%, #4a9be8, #1b4d8a); }
        .chip-disc.green { background: radial-gradient(circle at 35% 35%, #45b36b, #176236); }
        .chip-disc.black { background: radial-gradient(circle at 35% 35%, #4b4f58, #14161b); }
        .comm-row { display: flex; gap: 8px; align-items: center; justify-content: center; flex-wrap: nowrap; }
        .card-slot-empty {
          width: 66px; height: 94px; border-radius: 8px;
          border: 2px dashed rgba(228,191,106,0.38); background: rgba(0,0,0,0.16);
          display: grid; place-items: center; font-size: 11px; color: rgba(228,191,106,0.45);
          font-weight: 700; letter-spacing: 0.08em;
        }
        .dealer-disc {
          display: inline-grid; place-items: center; width: 20px; height: 20px; border-radius: 50%;
          background: linear-gradient(180deg, #fffdf5, #d9caa2); color: #1d1208;
          border: 1.5px solid #b47c18; font-size: 11px; font-weight: 900;
          box-shadow: 0 2px 6px rgba(0,0,0,0.5);
        }
        .blind-tag {
          padding: 1px 6px; border-radius: 999px; font-size: 10px; font-weight: 800;
          background: rgba(228,191,106,0.22); border: 1px solid rgba(228,191,106,0.6); color: #fbe6b0;
        }
        .chip-badge {
          display: inline-flex; align-items: center; gap: 4px; padding: 2px 8px; border-radius: 999px;
          background: rgba(0,0,0,0.5); border: 1px solid rgba(228,191,106,0.55);
          color: #f9df96; font-size: 11px; font-weight: 800; font-variant-numeric: tabular-nums;
        }
        .act-pill {
          display: inline-block; padding: 2px 8px; border-radius: 999px; font-size: 10px;
          font-weight: 800; letter-spacing: 0.06em; text-transform: uppercase;
          background: rgba(24,58,92,0.85); border: 1px solid #6eb2ee; color: #e2f1ff;
        }
        .act-pill.fold { background: rgba(65,30,28,0.85); border-color: #b45a53; color: #f1c4be; }
        .act-pill.all_in { background: rgba(138,34,26,0.92); border-color: #ff9a76; color: #fff2e8; }
        .act-pill.raise, .act-pill.bet { background: rgba(118,74,16,0.9); border-color: var(--gold); color: #fff3cc; }
        .act-pill.win, .act-pill.blackjack { background: rgba(22,94,48,0.92); border-color: #7ee39f; color: #ebfff1; }
        .act-pill.push { background: rgba(88,78,44,0.88); border-color: #e2cb80; color: #fff7dc; }
        .act-pill.lose, .act-pill.busted { background: rgba(98,28,24,0.9); border-color: #e47d72; color: #ffd9d4; }
        .seat-node.folded { opacity: 0.56; }
        .seat-node.winner-seat .seat-plaque {
          border-color: #7ee39f; box-shadow: 0 0 22px rgba(126,227,159,0.7), 0 8px 20px rgba(0,0,0,0.65);
        }
        .poker-hole-row { display: flex; gap: 4px; align-items: center; justify-content: center; }
        .poker-hole-row .card { width: 52px; height: 74px; }
        .poker-hole-row .card .card-pip-tl { font-size: 11px; }
        .bj-bed {
          display: flex; flex-direction: column; justify-content: space-between;
          align-items: center; padding: 26px 28px 24px; gap: 14px;
        }
        .bj-dealer-zone {
          display: flex; flex-direction: column; align-items: center; gap: 8px;
          background: rgba(0,0,0,0.24); border: 1.5px solid rgba(228,191,106,0.42);
          border-radius: 18px; padding: 12px 24px; min-width: 320px;
        }
        .bj-cards-fan { display: flex; align-items: center; justify-content: center; }
        .bj-cards-fan .card, .bj-cards-fan .card-back-lg { margin-left: -18px; }
        .bj-cards-fan > :first-child { margin-left: 0; }
        .card-back-lg {
          width: 66px; height: 94px; border-radius: 8px; flex-shrink: 0;
          background: repeating-linear-gradient(45deg, #6e1522 0 5px, #8c1e2e 5px 10px);
          border: 2px solid #f4dc9e; box-shadow: 0 6px 14px rgba(0,0,0,0.55);
          position: relative;
        }
        .card-back-lg::after {
          content: "✦"; position: absolute; inset: 6px; border: 1px solid rgba(244,220,158,0.65);
          border-radius: 5px; display: grid; place-items: center; color: #f4dc9e; font-size: 20px;
        }
        .bj-seats-row {
          width: 100%; display: flex; flex-wrap: wrap; justify-content: center; gap: 14px; align-items: flex-end;
        }
        .bj-seat-box {
          background: rgba(14,9,6,0.72); border: 1.5px solid rgba(228,191,106,0.34);
          border-radius: 16px; padding: 10px 14px; min-width: 168px; max-width: 260px;
          display: flex; flex-direction: column; align-items: center; gap: 8px;
          box-shadow: 0 8px 20px rgba(0,0,0,0.5);
        }
        .bj-seat-box.active {
          border-color: var(--gold); box-shadow: 0 0 22px rgba(228,191,106,0.6), 0 8px 20px rgba(0,0,0,0.65);
        }
        .bj-split-wrap { display: flex; gap: 10px; align-items: flex-end; justify-content: center; }
        .bj-hand-col {
          display: flex; flex-direction: column; align-items: center; gap: 5px;
          padding: 4px 6px; border-radius: 10px;
        }
        .bj-hand-col.active-hand { background: rgba(228,191,106,0.14); outline: 1.5px solid var(--gold); }
        .bj-hand-col .card { width: 56px; height: 80px; }
        .lacquer-tray {
          background: linear-gradient(180deg, #2b120e, #160806);
          border: 2px solid #8c5928; border-radius: 12px; padding: 7px 12px;
          box-shadow: inset 0 2px 8px rgba(0,0,0,0.75), 0 8px 18px rgba(0,0,0,0.55);
          width: min(72vw, 820px); max-width: 820px;
        }
        .hana-cap-strip {
          display: flex; align-items: center; flex-wrap: nowrap; overflow-x: auto; scrollbar-width: none;
          padding: 2px 2px 4px; min-height: 78px;
        }
        .hana-cap-strip::-webkit-scrollbar { display: none; }
        .hana-cap-strip .hana-card-box {
          width: 52px; height: 78px; flex-shrink: 0; margin-left: -14px;
          box-shadow: -2px 4px 10px rgba(0,0,0,0.58);
          transform: none; animation: none;
        }
        .hana-cap-strip .hana-card-box:first-child { margin-left: 0; }
        .hana-cap-strip .hana-month-pill { min-width: 17px; height: 16px; font-size: 10px; line-height: 14px; top: 2px; left: 2px; padding: 0 3px; }
        .hana-cap-strip .hana-kind-badge { top: 2px; right: 2px; transform: scale(0.8); transform-origin: top right; }
        .hana-yaku-pills { display: flex; flex-wrap: wrap; gap: 5px; font-size: 11px; color: #dfd2b6; }
        .hana-yaku-pill {
          padding: 1px 7px; border-radius: 999px; background: rgba(0,0,0,0.42);
          border: 1px solid rgba(228,191,106,0.24); font-variant-numeric: tabular-nums;
        }
        .hana-yaku-pill.hit { border-color: #63d48c; color: #8ef0b0; font-weight: 800; }
        .overlay {
          position: fixed; inset: 0; background: rgba(0,0,0,0.75);
          display: flex; align-items: center; justify-content: center; z-index: 50;
        }
        .overlay-card {
          background: linear-gradient(180deg, #3c2214, #20110a); border: 2px solid var(--gold); border-radius: 20px;
          padding: 26px; min-width: 320px; text-align: center; display: flex; flex-direction: column; gap: 12px;
          box-shadow: 0 24px 60px rgba(0,0,0,0.8);
        }
        @keyframes cardThrow {
          from { transform: translateY(-28px) scale(0.84); opacity: 0; }
          to { transform: translateY(0) scale(1); opacity: 1; }
        }
      </style>
    </head>
    <body data-theme="emerald_felt" data-platform="#{escape_html(platform)}">
      <header>
        <div class="brand">
          <span>PARLOR</span>
          #{header_pill_html}
        </div>
        <div class="toolbar">
          <span class="pill" id="status-pill">Connecting…</span>
          <button class="secondary" id="btn-qr" type="button">QR Code</button>
          <button class="secondary" id="btn-menu" type="button">#{menu_btn_label}</button>
          <button class="secondary" id="btn-quit" type="button" style="display:none">Quit Game</button>
        </div>
      </header>
      <main id="app"></main>
      <div id="flair-root"></div>
      <div id="overlay-root"></div>
      <script>
        const REQUIRE_PIN = #{if require_pin?, do: "true", else: "false"};
        const PLATFORM = #{Jason.encode!(platform)};
        const CAPS = #{Jason.encode!(capabilities)};
        const DEFAULT_CAM = { yaw: 0, tilt: 22, zoom: 1.0, controller: null };
        const state = { lobby: null, view: null, showQr: false, lastEvents: [], cam: { ...DEFAULT_CAM }, dragging: false, gamepadConnected: false };
        const app = document.getElementById("app");
        const overlayRoot = document.getElementById("overlay-root");
        const statusPill = document.getElementById("status-pill");
        const pinPill = document.getElementById("host-pin");
        const btnMenu = document.getElementById("btn-menu");
        let ws = null;
        let pingTimer = null;

        let audioCtx = null;
        function beep(freq, dur, type = "triangle", gainVal = 0.08) {
          try {
            if (!audioCtx) audioCtx = new (window.AudioContext || window.webkitAudioContext)();
            const osc = audioCtx.createOscillator();
            const g = audioCtx.createGain();
            osc.type = type; osc.frequency.value = freq;
            g.gain.setValueAtTime(gainVal, audioCtx.currentTime);
            g.gain.exponentialRampToValueAtTime(0.001, audioCtx.currentTime + dur);
            osc.connect(g); g.connect(audioCtx.destination);
            osc.start(); osc.stop(audioCtx.currentTime + dur);
          } catch (_) {}
        }

        function playEventSounds(events) {
          for (const ev of events || []) {
            if (ev === "card_snap") beep(280, 0.05, "triangle", 0.07);
            else if (ev === "tile_clack") beep(1180, 0.04, "square", 0.05);
            else if (ev === "dice_shake") {
              for (let i = 0; i < 5; i++) {
                setTimeout(() => beep(760 + i * 135, 0.036, "square", 0.045), i * 55);
              }
            }
            else if (ev === "wood_place") beep(340, 0.06, "sine", 0.09);
            else if (ev === "trick_sweep") beep(210, 0.14, "sawtooth", 0.04);
            else if (ev === "call_gong") beep(440, 0.35, "sine", 0.1);
            else if (Array.isArray(ev) && ev[0] === "score_chime") beep(392 * Math.pow(2, (ev[1] % 12) / 12), 0.18, "triangle", 0.08);
          }
        }

        function send(obj) { if (ws && ws.readyState === 1) ws.send(JSON.stringify(obj)); }
        function action(name) { send({ type: "lobby_action", action: name }); }
        function selectGame(idx) { send({ type: "lobby_select", index: idx }); }
        function setOption(key, value) { send({ type: "set_option", key, value }); }
        function toggleQr() { state.showQr = !state.showQr; render(); }

        function applyCameraTransform(instant = false) {
          const el = document.getElementById("table-3d");
          if (!el) return;
          el.classList.toggle("no-anim", instant);
          el.style.transform = `scale(${state.cam.zoom}) rotateX(${state.cam.tilt}deg) rotateZ(${state.cam.yaw}deg)`;
        }

        window.nudgeCamera = (dyaw, dtilt, dzoom) => {
          state.cam.yaw = Math.max(-360, Math.min(360, state.cam.yaw + dyaw));
          state.cam.tilt = Math.max(0, Math.min(48, state.cam.tilt + dtilt));
          state.cam.zoom = Math.max(0.72, Math.min(1.85, Number((state.cam.zoom + dzoom).toFixed(2))));
          state.cam.controller = null;
          applyCameraTransform(false);
          send({ type: "table_camera", op: "update", yaw: state.cam.yaw, tilt: state.cam.tilt, zoom: state.cam.zoom });
        };

        window.resetCamera = () => {
          state.cam = { ...DEFAULT_CAM };
          applyCameraTransform(false);
          send({ type: "table_camera", op: "reset" });
        };

        const btnQuit = document.getElementById("btn-quit");
        btnMenu.onclick = () => action("menu");
        btnQuit.onclick = () => action("quit_game");
        document.getElementById("btn-qr").onclick = () => toggleQr();

        function isTvPlatform() {
          return PLATFORM === "tvos" || PLATFORM === "android_tv";
        }
        function showKeyboardHints() {
          return Boolean(CAPS["show_keyboard_hints?"]) && !state.gamepadConnected;
        }
        function syncPlatformChrome() {
          if (btnMenu) btnMenu.textContent = showKeyboardHints() ? "Menu (Esc)" : "Menu";
          if (pinPill && state.lobby) {
            if (REQUIRE_PIN) {
              pinPill.style.display = "";
              pinPill.textContent = `PIN ${state.lobby.pin}`;
            } else if (CAPS["show_lan_badge?"]) {
              pinPill.style.display = "";
              pinPill.textContent = "Local LAN";
            } else {
              pinPill.style.display = "none";
              pinPill.textContent = "";
            }
          }
        }

        function handlePrimaryConfirm() {
          if (state.lobby?.screen === "playing" && state.view && isGameOver(state.view)) {
            const isMatchOver = state.view.phase === "game_over" || (state.view.game === "spades" && state.view.winner != null);
            if (state.view.can_continue && !isMatchOver) {
              send(state.view.game === "wordshake" ? { type: "wordshake", op: "next_round" } : { type: "next_hand" });
            } else {
              action("rematch");
            }
            return;
          }
          action("confirm");
        }

        window.addEventListener("keydown", (e) => {
          const map = {
            ArrowUp: "up", ArrowDown: "down", ArrowLeft: "left", ArrowRight: "right",
            Enter: "confirm", " ": "confirm", Select: "confirm",
            Backspace: "back", GoBack: "back", BrowserBack: "back",
            Escape: isTvPlatform() ? "back" : "menu",
            ContextMenu: "menu", MediaPlayPause: "menu"
          };
          if (map[e.key]) {
            e.preventDefault();
            if (map[e.key] === "confirm") handlePrimaryConfirm();
            else action(map[e.key]);
          }
        });

        /* Event-driven Gamepad / Controller support (zero polling when disconnected) */
        let gpTimer = null;
        const gpPrev = { buttons: {}, dir: null, dirAt: 0 };
        function pollGamepads() {
          const pads = navigator.getGamepads ? Array.from(navigator.getGamepads()).filter(Boolean) : [];
          if (!pads.length) {
            if (gpTimer) { clearInterval(gpTimer); gpTimer = null; }
            if (state.gamepadConnected) { state.gamepadConnected = false; syncPlatformChrome(); render(); }
            return;
          }
          const pad = pads[0];
          const pressed = (idx) => Boolean(pad.buttons?.[idx]?.pressed);
          const edge = (key, down) => {
            const was = Boolean(gpPrev.buttons[key]);
            gpPrev.buttons[key] = down;
            return down && !was;
          };
          const axX = pad.axes?.[0] || 0;
          const axY = pad.axes?.[1] || 0;
          let dir = null;
          if (pressed(12) || axY < -0.55) dir = "up";
          else if (pressed(13) || axY > 0.55) dir = "down";
          else if (pressed(14) || axX < -0.55) dir = "left";
          else if (pressed(15) || axX > 0.55) dir = "right";
          const now = Date.now();
          if (dir && (dir !== gpPrev.dir || now - gpPrev.dirAt >= 260)) {
            gpPrev.dir = dir;
            gpPrev.dirAt = now;
            if (state.lobby?.screen === "playing") {
              if (dir === "left") nudgeCamera(-30, 0, 0);
              else if (dir === "right") nudgeCamera(30, 0, 0);
              else if (dir === "up") nudgeCamera(0, -6, 0);
              else if (dir === "down") nudgeCamera(0, 6, 0);
            } else {
              action(dir);
            }
          } else if (!dir) {
            gpPrev.dir = null;
          }
          if (edge("a", pressed(0))) handlePrimaryConfirm();
          if (edge("b", pressed(1))) action("back");
          if (edge("y", pressed(3))) toggleQr();
          if (edge("menu", pressed(9) || pressed(8))) action("menu");
          if (state.lobby?.screen === "playing") {
            if (edge("lb", pressed(4))) nudgeCamera(-90, 0, 0);
            if (edge("rb", pressed(5))) nudgeCamera(90, 0, 0);
            const rx = pad.axes?.[2] || 0;
            const ry = pad.axes?.[3] || 0;
            if (Math.abs(rx) > 0.45 || Math.abs(ry) > 0.45) {
              nudgeCamera(rx * 8, -ry * 3, 0);
            }
          }
        }
        function startGamepadPolling() {
          if (!state.gamepadConnected) { state.gamepadConnected = true; syncPlatformChrome(); render(); }
          if (!gpTimer) gpTimer = setInterval(pollGamepads, 75);
        }
        window.addEventListener("gamepadconnected", startGamepadPolling);
        window.addEventListener("gamepaddisconnected", () => {
          const pads = navigator.getGamepads ? Array.from(navigator.getGamepads()).filter(Boolean) : [];
          if (!pads.length) {
            if (gpTimer) { clearInterval(gpTimer); gpTimer = null; }
            state.gamepadConnected = false;
            syncPlatformChrome();
            render();
          }
        });
        if (navigator.getGamepads && Array.from(navigator.getGamepads()).some(Boolean)) startGamepadPolling();

        function connect() {
          const proto = location.protocol === "https:" ? "wss" : "ws";
          ws = new WebSocket(`${proto}://${location.host}/parlor/ws?role=table&name=Table`);
          ws.onopen = () => {
            statusPill.style.display = "none";
            statusPill.textContent = "";
            if (pingTimer) clearInterval(pingTimer);
            pingTimer = setInterval(() => send({ type: "ping" }), 20000);
          };
          ws.onclose = () => {
            statusPill.style.display = "";
            statusPill.textContent = "Reconnecting…";
            if (pingTimer) { clearInterval(pingTimer); pingTimer = null; }
            setTimeout(connect, 1200);
          };
          ws.onmessage = (ev) => {
            const msg = JSON.parse(ev.data);
            if (msg.type === "welcome" || msg.type === "lobby") {
              state.lobby = msg.lobby;
              if (state.lobby && state.lobby.screen !== "playing" && state.lobby.screen !== "pause_overlay") {
                state.view = null;
                state.lcLastSeq = null;
                state.wsShakeSeq = null;
                state.wsRenderedKey = null;
                state.cam = { ...DEFAULT_CAM };
              }
              if (state.lobby && state.lobby.selected_game && state.lobby.selected_game.theme) {
                document.body.dataset.theme = state.lobby.selected_game.theme;
              }
              syncPlatformChrome();
              render();
            } else if (msg.type === "camera" && msg.camera) {
              state.cam = { ...DEFAULT_CAM, ...msg.camera };
              applyCameraTransform(false);
            } else if (msg.type === "flair" && msg.flair) {
              triggerFlairEffect(msg.flair);
            } else if (msg.type === "frame") {
              state.view = msg.view;
              state.lastEvents = msg.events || [];
              playEventSounds(state.lastEvents);
              render();
            }
          };
        }
        connect();

        let flairClearTimer = null;
        function playFlairAudio(kind) {
          if (kind === "slam") {
            beep(95, 0.16, "triangle", 0.22);
            beep(58, 0.22, "sine", 0.2);
          } else if (kind === "flourish") {
            beep(520, 0.06, "triangle", 0.09);
            setTimeout(() => beep(780, 0.08, "sine", 0.09), 55);
            setTimeout(() => beep(1040, 0.12, "triangle", 0.08), 110);
          } else if (kind === "thunder") {
            beep(110, 0.28, "sawtooth", 0.15);
            beep(440, 0.42, "sine", 0.16);
            setTimeout(() => beep(66, 0.34, "triangle", 0.22), 60);
          } else if (kind === "knock") {
            beep(210, 0.045, "triangle", 0.16);
            setTimeout(() => beep(195, 0.05, "triangle", 0.15), 115);
          }
        }

        function triggerFlairEffect(flair) {
          const root = document.getElementById("flair-root");
          if (!root) return;
          const kind = flair.kind || "slam";
          const who = seatName(flair.seat);
          playFlairAudio(kind);

          if (kind === "slam" || kind === "thunder") {
            const tbl = document.getElementById("table-3d");
            if (tbl) {
              tbl.classList.remove("flair-shake");
              void tbl.offsetWidth;
              tbl.classList.add("flair-shake");
            }
          }

          let html = "";
          if (kind === "thunder") {
            const stampText = flair.label ? escHtml(flair.label) : "轟!";
            html = `<div class="flair-stage">
              <div class="flair-thunder-bg"></div>
              <div class="flair-ring"></div>
              <div class="flair-stamp">${stampText}<small>${escHtml(who)}</small></div>
            </div>`;
          } else if (kind === "slam") {
            html = `<div class="flair-stage"><div class="flair-ring"></div></div>`;
          } else if (kind === "flourish") {
            html = `<div class="flair-stage"><div class="flair-ring flourish"></div></div>`;
          } else if (kind === "knock") {
            html = `<div class="flair-stage"><div class="flair-ring knock"></div></div>`;
          }

          root.innerHTML = html;
          if (flairClearTimer) clearTimeout(flairClearTimer);
          flairClearTimer = setTimeout(() => { root.innerHTML = ""; }, 900);
        }

        function escHtml(val) {
          return String(val ?? "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;");
        }
        function seatKey(n) { return `seat:${n}`; }
        function zoneKey(kind, n) { return `${kind}:seat:${n}`; }
        function parseSeatNum(val) {
          if (typeof val === "number") return val;
          if (Array.isArray(val) && val[0] === "seat") return Number(val[1]);
          if (typeof val === "string" && val.startsWith("seat:")) return Number(val.slice(5));
          return null;
        }
        function seatName(seatVal) {
          if (seatVal === null || seatVal === undefined) return "—";
          if (seatVal === "team_a") return "Team A";
          if (seatVal === "team_b") return "Team B";
          const n = parseSeatNum(seatVal);
          if (!n) return String(seatVal);
          const r = (state.lobby?.roster || []).find((s) => s.seat === n);
          return r && r.name ? r.name : `Seat ${n}`;
        }
        function formatScoreLabel(key) {
          if (key === "team_a") return `Team A (${seatName(1)} & ${seatName(3)})`;
          if (key === "team_b") return `Team B (${seatName(2)} & ${seatName(4)})`;
          const n = parseSeatNum(key);
          return n ? seatName(n) : String(key);
        }
        function isTurnKey(key, turn) {
          const a = parseSeatNum(key);
          const b = parseSeatNum(turn);
          return a !== null && a === b;
        }
        function hasSeatInList(list, n) {
          return (list || []).some((s) => parseSeatNum(s) === n);
        }

        const suitGlyph = { spades: "♠", hearts: "♥", diamonds: "♦", clubs: "♣", trump: "★", excuse: "☽", joker: "🃏" };
        const rankText = (r) => ({ jack: "J", knight: "C", queen: "Q", king: "K", ace: "A" }[r] || String(r));
        const hanaArtKeys = new Set(["1_bright", "3_bright", "8_bright", "11_bright_rain", "12_bright"]);
        const courtRanks = new Set(["jack", "knight", "queen", "king"]);
        const suitedSet = new Set(["spades", "hearts", "diamonds", "clubs"]);

        const PIP_POS = {
          1: [[50, 50, false, true]],
          ace: [[50, 50, false, true]],
          2: [[50, 22, false], [50, 78, true]],
          3: [[50, 20, false], [50, 50, false], [50, 80, true]],
          4: [[28, 22, false], [72, 22, false], [28, 78, true], [72, 78, true]],
          5: [[28, 22, false], [72, 22, false], [50, 50, false], [28, 78, true], [72, 78, true]],
          6: [[28, 20, false], [72, 20, false], [28, 50, false], [72, 50, false], [28, 80, true], [72, 80, true]],
          7: [[28, 18, false], [72, 18, false], [50, 34, false], [28, 50, false], [72, 50, false], [28, 82, true], [72, 82, true]],
          8: [[28, 18, false], [72, 18, false], [50, 34, false], [28, 50, false], [72, 50, false], [50, 66, true], [28, 82, true], [72, 82, true]],
          9: [[28, 16, false], [72, 16, false], [28, 38, false], [72, 38, false], [50, 50, false], [28, 62, true], [72, 62, true], [28, 84, true], [72, 84, true]],
          10: [[28, 16, false], [72, 16, false], [50, 28, false], [28, 40, false], [72, 40, false], [28, 60, true], [72, 60, true], [50, 72, true], [28, 84, true], [72, 84, true]]
        };

        function toRoman(n) {
          const pairs = [[20,"XX"],[10,"X"],[9,"IX"],[5,"V"],[4,"IV"],[1,"I"]];
          let x = Number(n) || 0, out = "";
          for (const [v, s] of pairs) { while (x >= v) { out += s; x -= v; } }
          return out || String(n);
        }

        function faceArtKey(c) {
          if (!c) return null;
          if (c.suit === "excuse") return "excuse";
          if (c.suit === "joker") return "joker";
          if (c.suit === "trump" && (c.rank === 1 || c.rank === 21)) return `trump_${c.rank}`;
          if (courtRanks.has(c.rank) && suitedSet.has(c.suit)) return `${c.rank}_${c.suit}`;
          return null;
        }

    #{HanafudaArt.js_helpers()}
        function cardHtml(c, seatLabel, angleDeg = 0) {
          if (!c) return "";
          const rot = angleDeg ? `style="transform:rotate(${angleDeg}deg)"` : "";
          if (c.flower) {
            const artKey = `${c.month}_${c.kind}`;
            const isBright = c.kind === "bright" || c.kind === "bright_rain";
            const body = hanaArtKeys.has(artKey)
              ? `<img class="hana-bright-img" src="/parlor/assets/hanafuda/month_${artKey}.png" alt="${c.label}" />`
              : hanafudaCardSvg(c);
            return `<div class="hana-card-box ${isBright ? "bright" : ""}" ${rot} title="M${c.month} · ${c.label}">${body}${hanaOverlayHtml(c)}</div>`;
          }
          const isRed = c.suit === "hearts" || c.suit === "diamonds";
          const cls = c.suit === "trump" || c.suit === "excuse" ? "card trump" : (isRed ? "card red" : "card");
          const glyph = suitGlyph[c.suit] || "";
          const top = c.suit === "excuse" ? "EX" : (c.suit === "joker" ? "JKR" : `${rankText(c.rank)}${glyph}`);
          const faceKey = faceArtKey(c);
          if (faceKey) {
            return `<div class="${cls} face-art" ${rot} title="${top}">
              <img class="face-art-img" src="/parlor/assets/cards/${faceKey}.jpg" alt="${top}" loading="eager" />
              <span class="card-pip-tl">${top}</span>
              ${seatLabel ? `<span class="card-seat-bar">${seatLabel}</span>` : ""}
            </div>`;
          }
          if (c.suit === "trump") {
            return `<div class="${cls}" ${rot} title="Trump ${c.rank}">
              <span class="card-pip-tl">${c.rank}<span>★</span></span>
              <div class="trump-emblem"><div style="font-size:11px;opacity:0.75">ATOUT</div><div class="trump-num">${toRoman(c.rank)}</div><div style="font-size:14px">✦</div></div>
              ${seatLabel ? `<span class="card-seat-bar">${seatLabel}</span>` : ""}
            </div>`;
          }
          const pips = (PIP_POS[c.rank] || [[50, 50, false, true]]).map(([x, y, flip, big]) =>
            `<span class="pip ${flip ? "flip" : ""} ${big ? "big" : ""}" style="left:${x}%;top:${y}%">${glyph}</span>`
          ).join("");
          return `<div class="${cls}" ${rot} title="${top}">
            <span class="card-pip-tl"><span>${rankText(c.rank)}</span><span>${glyph}</span></span>
            <div class="pip-field">${pips}</div>
            ${seatLabel ? `<span class="card-seat-bar">${seatLabel}</span>` : ""}
          </div>`;
        }

        function miniBackFan(count) {
          const shown = Math.min(count || 0, 9);
          if (shown <= 0) return "";
          const cards = [];
          for (let i = 0; i < shown; i++) {
            const t = shown === 1 ? 0 : (i / (shown - 1)) - 0.5;
            const deg = (t * 34).toFixed(1);
            const dx = (t * 58).toFixed(1);
            cards.push(`<span class="mini-back" style="transform:translateX(${dx}px) rotate(${deg}deg)"></span>`);
          }
          return `<div class="mini-fan">${cards.join("")}</div>`;
        }

        function tileHtml(t, cls = "") {
          const name = `${t.suit}_${t.value}`;
          return `<img class="mj-tile ${cls}" src="/parlor/assets/mahjong/${name}.png" alt="${name}" loading="eager" />`;
        }

        /* Lobby Views */
        function pickGameBannerText() {
          if (PLATFORM === "tvos") return "Choose a Parlor Game · Siri Remote or Game Controller";
          if (PLATFORM === "android_tv") return "Choose a Parlor Game · Remote D-Pad or Game Controller";
          if (state.gamepadConnected) return "Choose a Parlor Game · Controller D-Pad + A · or Click";
          return "Choose a Parlor Game · Arrow Keys + Enter or Click";
        }

        const GENRE_META = [
          { key: "trump", label: "Trump & Trick-Taking" },
          { key: "card", label: "Card & Casino" },
          { key: "tile", label: "Tile Games" },
          { key: "word", label: "Word Games" },
          { key: "social", label: "Social Deduction" },
          { key: "other", label: "Parlor Games" }
        ];

        function inferGameGenre(g) {
          if (g.genre) return String(g.genre);
          const tags = new Set(g.tags || []);
          if (tags.has("tricks") || tags.has("tarot")) return "trump";
          if (tags.has("words")) return "word";
          if (tags.has("tiles") || tags.has("mahjong") || tags.has("dominoes")) return "tile";
          if (tags.has("social") || tags.has("deduction")) return "social";
          if (tags.has("cards")) return "card";
          return "other";
        }

        function renderPickGame(lobby) {
          const buckets = new Map();
          lobby.games.forEach((g, idx) => {
            const key = inferGameGenre(g);
            if (!buckets.has(key)) buckets.set(key, []);
            buckets.get(key).push({ g, idx });
          });

          const sections = GENRE_META
            .filter(({ key }) => buckets.has(key))
            .map(({ key, label }) => {
              const cards = buckets.get(key).map(({ g, idx }) => `
                <div class="game-card ${idx === lobby.selected_index ? "selected" : ""}" onclick="selectGame(${idx})">
                  <h3>${g.name}</h3>
                  <p>${g.tagline || ""}</p>
                  <div class="tags">
                    <span class="tag">${typeof g.seats === "number" ? g.seats + " seats" : g.seats.first + "–" + g.seats.last + " seats"}</span>
                    ${(g.tags || []).map((t) => `<span class="tag">${t}</span>`).join("")}
                  </div>
                </div>
              `).join("");
              return `<section class="genre-section"><div class="genre-heading">${label}</div><div class="grid-games">${cards}</div></section>`;
            }).join("");

          return `<div class="banner">${pickGameBannerText()}</div>${sections}`;
        }

        function lobbySeatHint(gameId, seatNum) {
          if (gameId === "spades") return seatNum === 1 || seatNum === 3 ? " · Team A" : " · Team B";
          if (gameId === "mahjong" || gameId === "chinese_mahjong") {
            const w = ["東 Dealer", "南 South", "西 West", "北 North"][seatNum - 1];
            return w ? ` · ${w}` : "";
          }
          return "";
        }

        function renderGameOptions(lobby) {
          const opts = lobby.selected_game?.options || [];
          if (!opts.length) return "";
          const current = lobby.game_options || {};
          const focusIdx = Number(lobby.focus_index || 0);
          const rows = opts.map((opt, optIdx) => {
            const val = current[opt.key] !== undefined ? current[opt.key] : opt.default;
            const focused = focusIdx === optIdx + 1;
            const btns = (opt.choices || []).map((c) => {
              const isSel = c.value === val;
              return `<button type="button" class="opt-btn ${isSel ? "active" : ""}" onclick='setOption(${JSON.stringify(opt.key)}, ${JSON.stringify(c.value)})'>${c.label}</button>`;
            }).join("");
            return `<div class="option-row ${focused ? "tv-focus" : ""}"><span class="option-label">${focused ? "▸ " : ""}${opt.label}</span><div class="option-choices">${btns}</div></div>`;
          }).join("");
          return `<div class="options-panel"><div class="zone-label" style="margin:0;color:var(--gold)">Table Options</div>${rows}</div>`;
        }

        function renderJoinTable(lobby) {
          const localJoin = REQUIRE_PIN ? `/j/${lobby.pin}?name=Player` : `/join?name=Player`;
          const gameId = lobby.selected_game?.id || "";
          const focusIdx = Number(lobby.focus_index || 0);
          const controllerMode = isTvPlatform() || state.gamepadConnected;
          const pinBlock = REQUIRE_PIN
            ? `<div class="pin-big">${lobby.pin}</div>`
            : `<div style="font-size:15px;font-weight:800;color:#2b1a0c;margin:4px 0">Scan QR to Join</div>`;
          const localTabHtml = CAPS["show_local_test_tab?"]
            ? `<div style="margin-top:12px"><a href="${localJoin}" target="_blank" style="color:#1b4f8c;font-weight:700;font-size:13px">Open a local test seat tab ↗</a></div>`
            : "";
          const navHint = controllerMode
            ? `<div class="hint" style="margin-top:10px">D-Pad Up/Down: Options · Left/Right: Adjust or Fill Bots · Select/A: Start · Back/B: Games</div>`
            : "";
          return `
            <div class="join-layout">
              <div class="qr-box">
                <img src="/parlor/qr.svg?t=${Date.now()}" alt="Scan to join" />
                ${pinBlock}
                <div class="url-small">${lobby.join_url}</div>
                ${localTabHtml}
              </div>
              <div class="panel">
                <h2 style="margin:0 0 6px;color:var(--gold)">${lobby.selected_game.name}</h2>
                <p class="hint" style="margin:0 0 12px">${lobby.selected_game.tagline || "Scan the QR code on your phone to join this table."}</p>
                <div class="roster">
                  ${lobby.roster.map((s) => {
                    const ch = s.challengers || [];
                    const chHtml = ch.length ? `<div style="font-size:11px;color:#f4a261;font-weight:700;margin-top:4px">Contested: +${ch.join(", ")}</div>` : "";
                    return `
                    <div class="seat-chip ${s.status === "connected" ? (s.kind === "bot" ? "bot" : "connected") : ""}" style="${ch.length ? "border-color:#f4a261" : ""}">
                      <div style="font-size:12px;color:var(--muted)">Seat ${s.seat}${lobbySeatHint(gameId, s.seat)}</div>
                      <div style="font-size:16px;font-weight:700;margin-top:4px">${s.name || "Open"}</div>
                      <div style="font-size:11px;opacity:0.75;margin-top:2px">${s.kind || s.status}</div>
                      ${chHtml}
                    </div>`;
                  }).join("")}
                </div>
                ${renderGameOptions(lobby)}
                <div style="display:flex;flex-wrap:wrap;gap:12px;margin-top:16px">
                  <button class="${focusIdx === 0 && controllerMode ? "tv-focus-btn" : ""}" onclick="action('confirm')" ${lobby["ready?"] ? "" : "disabled"}>Start Match</button>
                  <button class="secondary" onclick="action('right')">Fill Bots: ${lobby["fill_bots?"] ? "ON" : "OFF"}</button>
                  ${lobby.games.length > 1 ? `<button class="secondary" onclick="action('back')">Change Game</button>` : ""}
                </div>
                ${navHint}
              </div>
            </div>
          `;
        }

        /* Shared In-Game Helpers */
        const windKanji = { east: "東", south: "南", west: "西", north: "北" };
        const terminalPhases = new Set(["exhaustive_draw", "hand_over", "game_over", "finished", "round_over", "redeal"]);
        function isGameOver(v) {
          return Boolean(v && (terminalPhases.has(v.phase) || (v.winner !== null && v.winner !== undefined)));
        }

        function formatTarotContract(c) {
          return ({ prise: "Prise ×1", garde: "Garde ×2", garde_sans: "Garde Sans ×4", garde_contre: "Garde Contre ×6" }[c] || String(c || ""));
        }
        function formatCardShort(c) {
          if (!c) return "";
          if (c.suit === "excuse") return "EX";
          return `${rankText(c.rank)}${suitGlyph[c.suit] || ""}`;
        }

        function scoreValueFor(scores, seatVal) {
          if (!scores) return null;
          if (typeof seatVal === "string" && scores[seatVal] !== undefined) return Number(scores[seatVal]);
          const n = parseSeatNum(seatVal);
          if (n && scores[`seat:${n}`] !== undefined) return Number(scores[`seat:${n}`]);
          return null;
        }

        function winnerSummary(v) {
          if (v.winner) {
            const pts = scoreValueFor(v.scores, v.winner);
            const ptsPart = v.game === "lettercraft" && pts !== null ? ` (${pts.toLocaleString()} pts)` : "";
            return `${formatScoreLabel(v.winner)} wins${ptsPart}!`;
          }
          if (Array.isArray(v.winners) && v.winners.length > 1) {
            const pts = scoreValueFor(v.scores, v.winners[0]);
            const ptsPart = pts !== null ? ` (${pts.toLocaleString()} pts)` : "";
            return `Tie: ${v.winners.map((s) => formatScoreLabel(s)).join(" & ")}${ptsPart}!`;
          }
          return null;
        }

        function formatChips(n) {
          return `$${Number(n || 0).toLocaleString()}`;
        }

        function formatPokerAction(a) {
          if (!a) return "";
          const amt = Number(a.amount || 0);
          if (a.action === "fold") return "FOLD";
          if (a.action === "check") return "CHECK";
          if (a.action === "call") return `CALL ${formatChips(amt)}`;
          if (a.action === "bet") return `BET ${formatChips(amt)}`;
          if (a.action === "raise") return `RAISE ${formatChips(amt)}`;
          if (a.action === "all_in") return `ALL-IN ${formatChips(amt)}`;
          if (a.action === "small_blind") return `SB ${formatChips(amt)}`;
          if (a.action === "big_blind") return `BB ${formatChips(amt)}`;
          return String(a.action || "").toUpperCase();
        }

        function chipDiscsHtml(amount) {
          const n = Number(amount || 0);
          if (n <= 0) return "";
          const colors = n >= 500 ? ["black", "gold", "green"] : (n >= 100 ? ["green", "red", "blue"] : ["red", "blue"]);
          return `<span class="chip-stack-vis">${colors.map((c) => `<span class="chip-disc ${c}"></span>`).join("")}</span>`;
        }

        function formatYakuName(name) {
          const map = {
            gokou: "Five Brights", shikou: "Four Brights", ame_shikou: "Rainy Four Brights",
            sankou: "Three Brights", ino_shika_cho: "Boar-Deer-Butterfly",
            hanami_zake: "Cherry Viewing", tsukimi_zake: "Moon Viewing",
            akatan: "Poetry Ribbons", aotan: "Blue Ribbons",
            tane: "Animals (5+)", tanzaku: "Ribbons (5+)", kasu: "Chaff (10+)"
          };
          return map[name] || String(name || "").replace(/_/g, " ");
        }

        function renderGameOverFloat(v) {
          if (!isGameOver(v)) return "";
          const det = v.win_details || null;
          let headline = "Match Complete";
          if (v.game === "dominoes" && v.round_result) {
            const rr = v.round_result;
            if (v.phase === "game_over" && v.winner) {
              const pts = scoreValueFor(v.scores, v.winner);
              headline = `${seatName(v.winner)} wins the match (${pts ?? 0} pts)!`;
            } else if (rr.kind === "domino" && rr.winner) {
              headline = `${seatName(rr.winner)} Dominoes! +${rr.points} pts`;
            } else if (rr.kind === "blocked" && rr.winner) {
              headline = `Board Blocked — ${seatName(rr.winner)} wins +${rr.points} pts`;
            } else {
              headline = `Board Blocked — Tie (0 pts)`;
            }
          } else if (v.game === "hanafuda" && v.round_result) {
            const rr = v.round_result;
            if (rr.kind === "yaku" && rr.winner) {
              const yStr = (rr.yaku || []).map(formatYakuName).join(" + ");
              headline = `${seatName(rr.winner)} wins +${rr.points} pts${yStr ? ` (${yStr})` : ""}!`;
            } else {
              headline = `Round ${v.hand_number || 1} Draw — No Yaku Formed (0 pts)`;
            }
          } else if (v.game === "poker" && v.showdown) {
            const ws = (v.showdown.winners || []).map((s) => seatName(s));
            if (v.phase === "game_over" && v.winner) {
              headline = `${seatName(v.winner)} wins the table (${formatChips(v.chips?.[seatKey(parseSeatNum(v.winner))])})!`;
            } else if (v.showdown["won_by_fold?"]) {
              headline = `${ws.join(" & ")} wins ${formatChips(v.pot)} (opponents folded)`;
            } else {
              const firstKey = v.showdown.winners?.[0] ? seatKey(parseSeatNum(v.showdown.winners[0])) : null;
              const handLbl = firstKey && v.showdown.hands?.[firstKey]?.label ? ` — ${v.showdown.hands[firstKey].label}` : "";
              headline = `${ws.join(" & ")} ${ws.length > 1 ? "split" : "wins"} ${formatChips(v.pot)}${handLbl}`;
            }
          } else if (v.game === "blackjack") {
            const dt = Number(v.dealer_total || 0);
            const dStr = dt > 21 ? `Dealer Busts (${dt})` : (dt === 21 && (v.dealer_cards || []).length === 2 ? "Dealer Blackjack!" : `Dealer Stands on ${dt}`);
            headline = `${dStr} · Hand ${v.hand_number || 1} Settled`;
          } else if (v.winner) {
            const kindLabel = det?.win_kind === "tsumo"
              ? (v.ruleset === "chinese" ? "Zimo" : "Tsumo")
              : (det?.win_kind === "ron" ? (v.ruleset === "chinese" ? "Hu" : "Ron") : "Winner");
            const pts = scoreValueFor(v.scores, v.winner);
            const ptsPart = v.game === "lettercraft" && pts !== null ? ` (${pts.toLocaleString()} pts)` : "";
            headline = `${formatScoreLabel(v.winner)} wins${det?.win_kind ? " by " + kindLabel : ""}${ptsPart}!`;
          } else if (Array.isArray(v.winners) && v.winners.length > 1) {
            headline = winnerSummary(v);
          } else if (v.phase === "exhaustive_draw") {
            const tenpai = (det?.tenpai_seats || []).map((s) => seatName(s));
            headline = tenpai.length ? `Exhaustive Draw — Tenpai: ${tenpai.join(", ")}` : "Exhaustive Draw";
          } else if (v.phase === "redeal") {
            headline = "All Passed — Redeal";
          } else if (v.phase === "hand_over") {
            headline = `Hand ${v.hand_number || 1} Complete`;
          }
          const isMatchOver = v.phase === "game_over" || (v.game === "spades" && v.winner != null);
          const nextLabel = v.game === "wordshake" ? "Next Shake" : "Deal Next Hand";
          const primaryBtn = v.can_continue && !isMatchOver
            ? `<button onclick="send({ type: 'next_hand' })">${nextLabel}</button><button class="secondary" onclick="action('rematch')">New Match</button>`
            : `<button onclick="action('rematch')">${isMatchOver ? "Play New Match" : "Deal New Hand"}</button>`;
          let revealHtml = "";
          if (det && Array.isArray(det.winning_hand) && det.winning_hand.length) {
            const handImgs = det.winning_hand.map((t) => tileHtml(t, "river")).join("");
            const unit = v.ruleset === "chinese" ? "Fan" : "Han";
            const yakuPills = (det.yaku || []).map((y) => `<span class="yaku-pill">${y.name} +${y.value}</span>`).join("");
            revealHtml = `<div style="width:100%;display:flex;flex-direction:column;gap:6px;padding-top:6px;border-top:1px solid rgba(228,191,106,0.28)">
              <div style="display:flex;flex-wrap:wrap;gap:2px">${handImgs}</div>
              <div style="display:flex;flex-wrap:wrap;gap:6px">${yakuPills}<span class="pill">${(v.ruleset === "chinese" ? det.fan : det.han) || 1} ${unit} · +${(det.points || 0).toLocaleString()}</span></div>
            </div>`;
          }
          return `
            <div class="gameover-float">
              <div>
                <div style="font-size:10px;letter-spacing:0.12em;color:var(--gold);font-weight:800">${isMatchOver ? "🏆 MATCH OVER" : "PARLOR TALLY"}</div>
                <div style="font-family:Georgia,serif;font-size:18px;font-weight:700">${headline}</div>
              </div>
              <div style="display:flex;gap:8px;flex-wrap:wrap">
                ${primaryBtn}
                <button class="secondary" onclick="action('quit_game')">Menu</button>
              </div>
              ${revealHtml}
            </div>
          `;
        }

        function renderScorePad(v) {
          const scores = v.scores || {};
          const entries = Object.entries(scores);
          if (!entries.length) return "";
          const isChipsGame = v.game === "poker" || v.game === "blackjack";
          const title = v.game === "spades"
            ? `Spades Tally (To ${v.target_score || 500})`
            : (v.game === "french_tarot"
                ? `Tarot Tally · Hand ${v.hand_number || 1}`
                : (isChipsGame ? `Chip Stacks · Hand ${v.hand_number || 1}` : "Table Scoresheet"));
          const rows = entries.map(([k, val]) => {
            const active = isTurnKey(k, v.turn);
            const neg = Number(val) < 0 ? "neg" : "";
            const bags = v.game === "spades" && v.bags?.[k] !== undefined ? ` <span style="font-size:10px;opacity:0.7">(${v.bags[k]}b)</span>` : "";
            const wordsTag = v.game === "wordshake" && v.word_counts?.[k] !== undefined
              ? ` <span class="ws-pad-count" data-seat-key="${escHtml(k)}" style="font-size:10px;opacity:0.78">(${v.word_counts[k]}w)</span>`
              : "";
            const rebuyCount = isChipsGame ? Number(v.rebuys?.[k] || 0) : 0;
            const rebuyTag = rebuyCount > 0 ? ` <span style="font-size:10px;opacity:0.72">(+${rebuyCount}R)</span>` : "";
            const valFmt = isChipsGame ? formatChips(val) : Number(val).toLocaleString();
            return `<div class="pad-row ${active ? "active" : ""}"><span>${formatScoreLabel(k)}${wordsTag}${rebuyTag}</span><span class="pad-pts ${neg}">${valFmt}${bags}</span></div>`;
          }).join("");
          let histHtml = "";
          if (v.game === "spades" && Array.isArray(v.hand_history) && v.hand_history.length) {
            histHtml = `<div class="pad-history"><table><thead><tr><th>H</th><th>Team A</th><th>Team B</th></tr></thead><tbody>
              ${v.hand_history.map((r) => `<tr><td>${r.hand}</td><td>${r.team_a.won}/${r.team_a.bid} (${r.team_a.delta >= 0 ? "+" : ""}${r.team_a.delta})</td><td>${r.team_b.won}/${r.team_b.bid} (${r.team_b.delta >= 0 ? "+" : ""}${r.team_b.delta})</td></tr>`).join("")}
            </tbody></table></div>`;
          } else if (v.game === "blackjack" && v.ledger) {
            const fmtSigned = (n) => {
              const x = Number(n || 0);
              return x > 0 ? `+${formatChips(x)}` : (x < 0 ? `-${formatChips(Math.abs(x))}` : "$0");
            };
            const ledgerRows = entries.map(([k]) => {
              const l = v.ledger[k];
              if (!l) return "";
              const net = Number(l.net_profit || 0);
              const netCol = net > 0 ? "#7ee39f" : (net < 0 ? "#f08d82" : "var(--muted)");
              const buyTxt = l.rebuys > 0 ? `${formatChips(l.buy_in)} (${l.rebuys}R)` : formatChips(l.buy_in);
              return `<tr>
                <td>${escHtml(formatScoreLabel(k))}</td>
                <td style="text-align:right;color:${netCol};font-weight:800">${fmtSigned(net)}</td>
                <td style="text-align:right">${l.wins}-${l.losses}-${l.pushes}</td>
                <td style="text-align:right;font-size:10px">+${formatChips(l.total_won)}/-${formatChips(l.total_lost)}</td>
                <td style="text-align:right;font-size:10px">${buyTxt}</td>
              </tr>`;
            }).join("");
            histHtml = `<div class="pad-history"><table><thead><tr><th>Seat</th><th style="text-align:right">Net</th><th style="text-align:right">W-L-P</th><th style="text-align:right">Won/Lost</th><th style="text-align:right">Buy-In</th></tr></thead><tbody>${ledgerRows}</tbody></table></div>`;
          } else if (v.game === "lettercraft" && Array.isArray(v.history) && v.history.length) {
            const recent = v.history.slice(0, 6);
            histHtml = `<div class="pad-history"><table><thead><tr><th>Player</th><th>Word</th><th style="text-align:right">Pts</th></tr></thead><tbody>
              ${recent.map((h, idx) => `<tr class="${idx === 0 ? "latest" : ""}"><td>${escHtml(seatName(h.seat))}</td><td>${escHtml((h.words || []).join(" · "))}</td><td style="text-align:right">+${Number(h.score || 0)}</td></tr>`).join("")}
            </tbody></table></div>`;
          }
          return `<aside class="score-pad"><h4>${title}</h4>${rows}${histHtml}</aside>`;
        }

        function renderBookStack(teamBooks, totalBooks, bid) {
          const cards = teamBooks.length
            ? teamBooks.map((b, i) => {
                const tilt = i % 2 === 0 ? "even" : "alt";
                const isBag = bid > 0 && i >= bid ? "bag" : "";
                return `<div class="book-card ${tilt} ${isBag}" title="Book #${b.number}">#${b.number}</div>`;
              }).join("")
            : Array.from({ length: totalBooks }, (_, i) => {
                const tilt = i % 2 === 0 ? "even" : "alt";
                const isBag = bid > 0 && i >= bid ? "bag" : "";
                return `<div class="book-card ${tilt} ${isBag}"></div>`;
              }).join("");
          return `<div class="book-stack">${cards}</div>`;
        }

        /* Seat perimeter coordinates (percentage of felt bed) */
        function seatPositions(count) {
          if (count === 2) return [[50, 88], [50, 12]];
          if (count === 3) return [[50, 88], [16, 22], [84, 22]];
          if (count === 4) return [[50, 89], [10, 50], [50, 11], [90, 50]];
          if (count === 5) return [[50, 89], [12, 66], [22, 16], [78, 16], [88, 66]];
          return [[50, 90], [11, 70], [11, 30], [50, 10], [89, 30], [89, 70]];
        }

        function renderDeckStack(count, kind = "cards") {
          const n = Math.max(0, Number(count) || 0);
          const isHana = kind === "hana";
          if (n === 0) {
            return `<div class="deck-stack ${isHana ? "hana" : ""}" title="0 cards remaining"><span class="deck-count-pill">0</span></div>`;
          }
          const h = isHana
            ? Math.max(5, Math.min(44, Math.round(n * 1.65)))
            : Math.max(4, Math.min(36, Math.round(n * 0.72)));
          return `<div class="deck-stack ${isHana ? "hana" : ""}" title="${n} cards remaining">
            <div class="deck-shadow"></div>
            <div class="deck-wall w-s" style="height:${h}px"></div>
            <div class="deck-wall w-n" style="height:${h}px"></div>
            <div class="deck-wall w-e" style="width:${h}px"></div>
            <div class="deck-wall w-w" style="width:${h}px"></div>
            <div class="deck-top" style="transform:translateZ(${h}px)"></div>
            <span class="deck-count-pill" style="transform:translateZ(${h + 2}px)">${n}</span>
          </div>`;
        }

        function renderCasinoShoe(remaining, decks, reshuffled) {
          const n = Math.max(0, Number(remaining) || 0);
          const d = Number(decks) || 6;
          const badge = reshuffled ? `<span class="act-pill raise" style="position:absolute;top:-10px;right:-10px;transform:translateZ(36px)">SHUFFLED</span>` : "";
          return `<div class="bj-shoe-prop" title="${d}-deck shoe · ${n} cards remaining">
            <div class="bj-shoe-base"></div>
            <div class="bj-shoe-wall-s"></div>
            <div class="bj-shoe-wall-e"></div>
            <div class="bj-shoe-wall-w"></div>
            <div class="bj-shoe-top">
              <span class="bj-shoe-decks">${d}D SHOE</span>
              <div class="bj-shoe-cards"></div>
            </div>
            <span class="deck-count-pill" style="transform:translateZ(35px)">${n}</span>
            ${badge}
          </div>`;
        }

        function renderCardTableScene(v) {
          const over = isGameOver(v);
          const isTarot = v.game === "french_tarot";
          const isSpades = v.game === "spades";
          const isHearts = v.game === "hearts";
          const seatCount = v.seat_count || 4;
          const pos = seatPositions(seatCount);
          const takerNum = parseSeatNum(v.taker);
          const partnerNum = parseSeatNum(v.partner);
          const blindSet = new Set((v.blind_bids || []).map((s) => parseSeatNum(s)));
          const holderA = parseSeatNum(v.book_holders?.team_a) || 3;
          const holderB = parseSeatNum(v.book_holders?.team_b) || 4;
          const allBooks = v.books || [];
          const booksA = allBooks.filter((b) => b.team === "team_a");
          const booksB = allBooks.filter((b) => b.team === "team_b");

          const hasLiveTrick = Array.isArray(v.trick) && v.trick.length > 0;
          const hasChien = Array.isArray(v.revealed_chien) && v.revealed_chien.length > 0;
          const finished = !hasLiveTrick && v.just_finished_trick ? v.just_finished_trick : null;
          const displayPlays = hasLiveTrick ? v.trick : (finished ? finished.plays : []);

          const centerCards = hasChien
            ? v.revealed_chien.map((c, i) => cardHtml(c, "Chien", (i - (v.revealed_chien.length - 1) / 2) * 3.5)).join("")
            : (displayPlays || []).map(([seat, card], idx) => {
                const ang = ((idx - ((displayPlays.length - 1) / 2)) * 5).toFixed(1);
                return cardHtml(card, seatName(seat), ang);
              }).join("");

          let centerMedallion = "";
          if (hasChien) {
            centerMedallion = `<div class="table-medallion">Chien Revealed · ${seatName(v.taker)} discarding écart (${v.ecart_size || 6})</div>`;
          } else if (finished) {
            centerMedallion = `<div class="table-medallion">${isSpades ? "Book" : "Trick"} #${finished.book} won by ${seatName(finished.winner)}</div>`;
          } else if (isTarot && v.contract) {
            const partnerTxt = v.called_card
              ? ` · Called ${formatCardShort(v.called_card)}${v.partner ? ` (${seatName(v.partner)})` : " (Secret)"}`
              : "";
            centerMedallion = `<div class="table-medallion">${formatTarotContract(v.contract)} by ${seatName(v.taker)}${partnerTxt}</div>`;
          } else if (isSpades && v.team_bids) {
            centerMedallion = `<div class="table-medallion">Team A ${v.team_tricks?.team_a ?? 0}/${v.team_bids.team_a} · Team B ${v.team_tricks?.team_b ?? 0}/${v.team_bids.team_b}${v["spades_broken?"] ? " · ♠ Broken" : ""}</div>`;
          } else if (isHearts && v["hearts_broken?"]) {
            centerMedallion = `<div class="table-medallion">♥ Hearts Broken</div>`;
          }

          const seatsHtml = Array.from({ length: seatCount }, (_, idx) => {
            const n = idx + 1;
            const [px, py] = pos[idx];
            const k = seatKey(n);
            const count = v.zones?.[zoneKey("hand", n)]?.count ?? 0;
            const bid = v.bids?.[k];
            const won = v.tricks_won?.[k];
            const pen = v.hand_penalties?.[k];
            const active = !over && parseSeatNum(v.turn) === n;

            let seal = "";
            if (isTarot && n === takerNum) seal = `<span class="wax-seal">Taker</span>`;
            else if (isTarot && n === partnerNum) seal = `<span class="wax-seal partner">Partner</span>`;
            else if (isSpades) seal = n === 1 || n === 3 ? `<span class="wax-seal team-a">A</span>` : `<span class="wax-seal team-b">B</span>`;

            let meta = `${count} cards`;
            if (isSpades && bid !== undefined) {
              const bTxt = bid === 0 ? (blindSet.has(n) ? "Blind Nil" : "Nil") : (blindSet.has(n) ? `Blind ${bid}` : `Bid ${bid}`);
              meta = `${bTxt} · Took ${won ?? 0}`;
            } else if (isTarot) {
              const bTxt = bid ? (bid === "pass" ? "Pass" : formatTarotContract(bid)) : "";
              meta = `${bTxt ? bTxt + " · " : ""}Won ${won ?? 0}`;
            } else if (isHearts) {
              meta = `Won ${won ?? 0} · ♥ ${pen ?? 0} pts`;
            }

            let booksHtml = "";
            if (isSpades && n === holderA) booksHtml = renderBookStack(booksA, v.team_tricks?.team_a ?? 0, v.team_bids?.team_a ?? 0);
            else if (isSpades && n === holderB) booksHtml = renderBookStack(booksB, v.team_tricks?.team_b ?? 0, v.team_bids?.team_b ?? 0);

            return `
              <div class="seat-node ${active ? "active" : ""}" style="left:${px}%;top:${py}%">
                ${py < 50 ? miniBackFan(count) : ""}
                <div class="seat-plaque">
                  <div class="seat-name-row"><span>${seatName(n)}</span>${seal}</div>
                  <div class="seat-meta-row">${meta}</div>
                </div>
                ${booksHtml}
                ${py >= 50 ? miniBackFan(count) : ""}
              </div>
            `;
          }).join("");

          const tableShape = isTarot ? "" : "rect";
          return `
            <div class="card-table ${tableShape}">
              <div class="felt-bed">
                <div class="felt-ring"></div>
                <div class="center-arena">
                  ${centerMedallion}
                  <div class="trick-felt">${centerCards}</div>
                </div>
                ${seatsHtml}
              </div>
            </div>
          `;
        }

        function renderDaifugoScene(v) {
          const over = isGameOver(v);
          const roster = (state.lobby?.roster || []).filter((s) => s.name);
          const pos = seatPositions(roster.length || 4);
          const hasPile = Array.isArray(v.pile_top) && v.pile_top.length > 0;
          const cleared = !hasPile && v.just_cleared ? v.just_cleared : null;
          const pileCards = hasPile ? v.pile_top : (cleared ? (cleared.cards || []) : []);
          const pileHtml = pileCards.map((c, i) => cardHtml(c, hasPile ? seatName(v.last_player) : seatName(cleared?.by), (i - (pileCards.length - 1) / 2) * 5)).join("");
          const passedSet = new Set((v.passed || []).map((s) => parseSeatNum(s)));
          const badge = hasPile && v["revolution?"]
            ? `<div class="table-medallion">🔥 REVOLUTION</div>`
            : (cleared ? `<div class="table-medallion">${cleared.reason === "eight_giri" ? "8-Giri!" : "Cleared"} · ${seatName(cleared.by)}</div>` : "");

          const seatsHtml = roster.map((s, idx) => {
            const [px, py] = pos[idx] || [50, 50];
            const count = v.zones?.[zoneKey("hand", s.seat)]?.count ?? 0;
            const rank = v.ranks?.[seatKey(s.seat)] || "";
            const active = !over && parseSeatNum(v.turn) === s.seat;
            const passedTag = passedSet.has(s.seat) ? `<span class="wax-seal">Pass</span>` : "";
            return `
              <div class="seat-node ${active ? "active" : ""}" style="left:${px}%;top:${py}%">
                ${py < 50 ? miniBackFan(count) : ""}
                <div class="seat-plaque">
                  <div class="seat-name-row"><span>${s.name}</span>${passedTag}</div>
                  <div class="seat-meta-row">${count} cards${rank ? " · " + rank : ""}</div>
                </div>
                ${py >= 50 ? miniBackFan(count) : ""}
              </div>
            `;
          }).join("");

          return `
            <div class="card-table rect">
              <div class="felt-bed">
                <div class="felt-ring"></div>
                <div class="center-arena">
                  ${badge}
                  <div class="trick-felt">${pileHtml}</div>
                </div>
                ${seatsHtml}
              </div>
            </div>
          `;
        }

        function formatFlowerName(flower) {
          const s = String(flower || "");
          return s ? s.charAt(0).toUpperCase() + s.slice(1) : "";
        }

        function hanaKindGroup(k) {
          if (k === "bright" || k === "bright_rain") return 0;
          if (k === "animal" || k === "animal_cup") return 1;
          if (k === "ribbon_poetry" || k === "ribbon_blue" || k === "ribbon_red") return 2;
          return 3;
        }

        function renderHanafudaScene(v) {
          const zones = v.zones || {};
          const field = (zones.field?.items || []).map((c, i) => cardHtml(c, "", ((i % 3) - 1) * 2.5)).join("");
          const deckCount = zones.deck?.count ?? 0;
          const deckHtml = renderDeckStack(deckCount, "hana");
          const la = v.last_action;
          const py = v.pending_yaku;

          let centerNote = "";
          if (v.phase === "koi_koi" && py) {
            const yStr = (py.names || []).map(formatYakuName).join(" + ");
            centerNote = `<div class="table-medallion">★ ${seatName(py.seat)} formed ${yStr} (${py.points} pts) — Koi-Koi or Shobu?</div>`;
          } else if (la && la.played) {
            const m1 = la.matched_hand ? `matched Month ${la.played.month} (${formatFlowerName(la.played.flower)})` : `placed Month ${la.played.month} (${formatFlowerName(la.played.flower)})`;
            const m2 = la.flipped ? (la.matched_flip ? ` · flipped & matched Month ${la.flipped.month}` : ` · flipped Month ${la.flipped.month}`) : "";
            centerNote = `<div class="table-medallion">${seatName(la.seat)} ${m1}${m2}</div>`;
          }

          const tray = (n, posStyle) => {
            const k = seatKey(n);
            const items = (zones[zoneKey("captured", n)]?.items || []).slice().sort((a, b) => hanaKindGroup(a.kind) - hanaKindGroup(b.kind) || a.month - b.month);
            const cards = items.map((c) => cardHtml(c)).join("");
            const prog = v.yaku_progress?.[k] || { brights: 0, animals: 0, ribbons: 0, chaff: 0, points: 0 };
            const koiSeal = v.koi_called?.[k] || v["koi_called?"]?.[k] ? `<span class="wax-seal">KOI-KOI</span>` : "";
            const active = !isGameOver(v) && parseSeatNum(v.turn) === n;
            return `<div class="seat-node ${active ? "active" : ""}" style="${posStyle}">
              <div class="lacquer-tray">
                <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;margin-bottom:4px;flex-wrap:wrap">
                  <div style="display:flex;align-items:center;gap:8px">
                    <strong style="color:var(--gold);font-size:13px">${active ? "● " : ""}${seatName(n)}</strong>
                    ${koiSeal}
                    <div class="hana-yaku-pills">
                      <span class="hana-yaku-pill ${prog.brights >= 3 ? "hit" : ""}">★ ${prog.brights}/3</span>
                      <span class="hana-yaku-pill ${prog.animals >= 5 ? "hit" : ""}">◆ ${prog.animals}/5</span>
                      <span class="hana-yaku-pill ${prog.ribbons >= 5 ? "hit" : ""}">Rib ${prog.ribbons}/5</span>
                      <span class="hana-yaku-pill ${prog.chaff >= 10 ? "hit" : ""}">Chaff ${prog.chaff}/10</span>
                    </div>
                  </div>
                  <span class="tag">${items.length} cards · ${v.scores?.[k] ?? 0} pts</span>
                </div>
                <div class="hana-cap-strip">${cards}</div>
              </div>
            </div>`;
          };
          return `
            <div class="card-table rect">
              <div class="felt-bed">
                <div class="felt-ring"></div>
                ${tray(2, "left:50%;top:15%")}
                <div class="center-arena" style="max-width:90%;gap:10px">
                  ${centerNote}
                  <div style="display:flex;flex-direction:row;gap:18px;align-items:center;transform-style:preserve-3d">
                    ${deckHtml}
                    <div class="trick-felt">${field}</div>
                  </div>
                </div>
                ${tray(1, "left:50%;top:85%")}
              </div>
            </div>
          `;
        }

        function renderMahjongSeat(v, n, posClass, over) {
          const zones = v.zones || {};
          const k = seatKey(n);
          const wind = v.seat_winds?.[k] || ["east", "south", "west", "north"][n - 1];
          const wChar = windKanji[wind] || "?";
          const score = v.scores?.[k];
          const riverItems = zones[zoneKey("river", n)]?.items || [];
          const riichiIdx = v.riichi_tile_index?.[k];
          const inRiichi = hasSeatInList(v.riichi, n);
          const river = riverItems.map((t, idx) => tileHtml(t, `river ${riichiIdx === idx ? "riichi-side" : ""}`)).join("");
          const melds = (zones[zoneKey("melds", n)]?.items || []).map((m) => {
            const meldTiles = (m[1] || []).map((t) => tileHtml(t, "river")).join("");
            return `<span style="display:inline-flex;align-items:center;gap:2px;margin-right:4px">${meldTiles}</span>`;
          }).join("");
          const flowers = (zones[zoneKey("flowers", n)]?.items || []).map((f) => `<span class="flower-chip">${f.label || f.value}</span>`).join("");
          const handCount = zones[zoneKey("hand", n)]?.count ?? 0;
          const active = !over && parseSeatNum(v.turn) === n;

          return `<div class="seat-chip ${posClass} ${active ? "active-turn" : ""}" style="background:rgba(12,18,14,0.58)">
            <div style="display:flex;justify-content:space-between;align-items:center;gap:6px;flex-wrap:wrap">
              <div style="display:flex;align-items:center;gap:6px">
                <span class="wind-badge ${wind === "east" ? "dealer" : ""}">${wChar}</span>
                <strong style="font-size:13px">${seatName(n)}</strong>
                ${score !== undefined ? `<span style="color:var(--gold);font-weight:800;font-size:13px">${score.toLocaleString()}</span>` : ""}
                ${inRiichi ? `<span class="tenbou"></span>` : ""}
              </div>
              <span class="hint">${handCount} tiles</span>
            </div>
            ${flowers ? `<div style="display:flex;flex-wrap:wrap;gap:4px;margin-top:4px">${flowers}</div>` : ""}
            ${melds ? `<div style="display:flex;flex-wrap:wrap;gap:3px;margin-top:4px">${melds}</div>` : ""}
            <div class="mj-river-6" style="margin-top:5px">${river || "<span class='hint' style='grid-column:1/7'>—</span>"}</div>
          </div>`;
        }

        function renderMahjongScene(v) {
          const zones = v.zones || {};
          const over = isGameOver(v);
          const isChinese = v.ruleset === "chinese";
          const dora = (zones.dora_indicators?.items || []).map((t) => tileHtml(t, "river")).join("");
          const wallCount = zones.wall?.count ?? 0;
          const rWind = windKanji[v.round_wind || "east"] || "東";
          const rNum = v.round_number || 1;
          return `
            <div class="card-table rect">
              <div class="felt-bed">
                <div class="mj-compass">
                  ${renderMahjongSeat(v, 3, "mj-seat-north", over)}
                  ${renderMahjongSeat(v, 4, "mj-seat-west", over)}
                  <div class="mj-center-hub">
                    <div style="font-size:18px;font-weight:900;color:var(--gold)">${rWind}${rNum}局</div>
                    <div class="mj-wall-prop" title="${wallCount} tiles in wall">
                      <div class="mj-wall-stack"><div class="mj-wall-brick"></div></div>
                      <strong style="color:#fbecc6;font-size:14px;font-variant-numeric:tabular-nums">${wallCount}</strong>
                    </div>
                    ${isChinese ? "" : `<div style="display:flex;gap:3px;align-items:center"><img class="mj-tile river" src="/parlor/assets/mahjong/back.png" />${dora}<img class="mj-tile river" src="/parlor/assets/mahjong/back.png" /></div>`}
                    ${!isChinese && (v.riichi_sticks || 0) > 0 ? `<div style="display:flex;align-items:center;gap:6px;font-size:11px"><span class="tenbou"></span><strong>${((v.riichi_sticks || 0) * 1000).toLocaleString()}</strong></div>` : ""}
                  </div>
                  ${renderMahjongSeat(v, 2, "mj-seat-south", over)}
                  ${renderMahjongSeat(v, 1, "mj-seat-east", over)}
                </div>
              </div>
            </div>
          `;
        }

        function formatClock(ms) {
          const secs = Math.max(0, Math.ceil((Number(ms) || 0) / 1000));
          const m = Math.floor(secs / 60);
          const s = secs % 60;
          return `${m}:${String(s).padStart(2, "0")}`;
        }

        function hourglassPaths(frac) {
          const f = Math.max(0, Math.min(1, Number(frac) || 0));
          const topY = 74 - 58 * Math.sqrt(f);
          const topHalfW = 4 + 31 * Math.sqrt(f);
          const funnelDip = f > 0.03 ? Math.min(5, 3 + 4 * (1 - f)) : 0;
          const topPath = f > 0.005
            ? `M ${42 - topHalfW} ${topY.toFixed(1)} Q 42 ${(topY + funnelDip).toFixed(1)} ${42 + topHalfW} ${topY.toFixed(1)} L 45 75 L 39 75 Z`
            : "";
          const botFill = 1 - f;
          const botH = 56 * Math.sqrt(botFill);
          const botTopY = 148 - botH;
          const botHalfW = Math.min(35, 7 + 30 * Math.pow(botFill, 0.45));
          const botPath = botFill > 0.005
            ? `M ${(42 - botHalfW).toFixed(1)} 148 Q 42 ${(botTopY - 4).toFixed(1)} ${(42 + botHalfW).toFixed(1)} 148 Z`
            : "";
          return { topPath, botPath, flowing: f > 0.005 };
        }

        function renderWordshakeHourglass(v, isFreshShake) {
          const total = Math.max(1, Number(v.total_ms) || 180000);
          const rem = Math.max(0, Number(v.remaining_ms) || 0);
          const frac = rem / total;
          const { topPath, botPath, flowing } = hourglassPaths(frac);
          const urgent = rem > 0 && rem <= 15000 ? "urgent" : "";
          const clockText = rem === 0 ? "TIME!" : formatClock(rem);
          return `
            <div class="ws-hg-wrap">
              <div class="ws-hg-body ${isFreshShake ? "flipping" : ""}">
                <div class="ws-hg-cap"></div>
                <div class="ws-hg-pillar left"></div>
                <div class="ws-hg-pillar right"></div>
                <svg class="ws-hg-svg" viewBox="0 0 84 156" aria-label="Sand egg timer">
                  <defs>
                    <linearGradient id="wsSandGrad" x1="0" y1="0" x2="1" y2="1">
                      <stop offset="0%" stop-color="#ffe7a3" />
                      <stop offset="55%" stop-color="#e5b351" />
                      <stop offset="100%" stop-color="#b98126" />
                    </linearGradient>
                    <linearGradient id="wsGlassGrad" x1="0" y1="0" x2="1" y2="0">
                      <stop offset="0%" stop-color="rgba(255,255,255,0.34)" />
                      <stop offset="28%" stop-color="rgba(255,255,255,0.06)" />
                      <stop offset="75%" stop-color="rgba(255,255,255,0.04)" />
                      <stop offset="100%" stop-color="rgba(255,255,255,0.22)" />
                    </linearGradient>
                    <clipPath id="wsUpperBulb"><path d="M 8 8 L 76 8 C 76 44 52 64 45 76 L 39 76 C 32 64 8 44 8 8 Z" /></clipPath>
                    <clipPath id="wsLowerBulb"><path d="M 39 80 L 45 80 C 52 92 76 112 76 148 L 8 148 C 8 112 32 92 39 80 Z" /></clipPath>
                  </defs>
                  <path d="M 8 8 L 76 8 C 76 44 52 64 45 78 C 52 92 76 112 76 148 L 8 148 C 8 112 32 92 39 78 C 32 64 8 44 8 8 Z" fill="url(#wsGlassGrad)" stroke="rgba(255,244,218,0.52)" stroke-width="2" />
                  <g clip-path="url(#wsUpperBulb)"><path id="ws-sand-top" d="${topPath}" fill="url(#wsSandGrad)" /></g>
                  <line id="ws-sand-stream" class="ws-sand-stream ${flowing ? "" : "stopped"}" x1="42" y1="76" x2="42" y2="146" style="opacity:${flowing ? 1 : 0}" />
                  <g clip-path="url(#wsLowerBulb)"><path id="ws-sand-bottom" d="${botPath}" fill="url(#wsSandGrad)" /></g>
                  <path d="M 16 16 C 17 40 28 56 36 70" fill="none" stroke="rgba(255,255,255,0.35)" stroke-width="2.2" stroke-linecap="round" />
                  <path d="M 16 140 C 17 118 28 102 36 88" fill="none" stroke="rgba(255,255,255,0.22)" stroke-width="1.8" stroke-linecap="round" />
                </svg>
                <div class="ws-hg-cap"></div>
              </div>
              <div class="ws-timer-readout ${urgent}" id="ws-timer-readout">${clockText}</div>
            </div>
          `;
        }

        const wsBarLetters = new Set(["M", "W", "Z", "N", "C", "U"]);
        function renderWordshakeScene(v, isFreshShake) {
          const size = v.grid_size || 4;
          const board = v.board || [];
          const diceHtml = board.map((die) => {
            const face = String(die.face || "");
            const isQu = face.toUpperCase() === "QU";
            const bar = wsBarLetters.has(face.toUpperCase()) ? `<span class="ws-die-bar"></span>` : "";
            const cls = isFreshShake ? "ws-die bouncing" : "ws-die";
            const style = `--tx:${die.tilt_x || 0}deg;--ty:${die.tilt_y || 0}deg;${isFreshShake ? `animation-delay:${die.bounce_ms || 0}ms;` : ""}`;
            return `
              <div class="ws-well">
                <div class="${cls}" data-ws-coord="${die.row},${die.col}" style="${style}">
                  <div class="ws-die-top">
                    <span class="ws-die-face ${isQu ? "qu" : ""}" style="transform:rotate(${die.rot || 0}deg)">${escHtml(face)}${bar}</span>
                    <span class="ws-die-step"></span>
                  </div>
                  <div class="ws-die-side front"></div>
                  <div class="ws-die-side back"></div>
                  <div class="ws-die-side left"></div>
                  <div class="ws-die-side right"></div>
                </div>
              </div>
            `;
          }).join("");
          return `
            <div class="ws-layout" id="ws-table-root">
              <div class="ws-tray grid${size}">${diceHtml}</div>
              ${renderWordshakeHourglass(v, isFreshShake)}
            </div>
          `;
        }

        function renderWordshakeComparison(v) {
          if (v.game !== "wordshake" || v.phase !== "round_over" || !v.comparison) return "";
          const cmp = v.comparison;
          const bySeat = cmp.by_seat || {};
          const seatKeys = Object.keys(bySeat);
          const roundWinnerNum = parseSeatNum(cmp.round_winner);
          const colsHtml = seatKeys.map((sk) => {
            const data = bySeat[sk] || { words: [], round_score: 0, unique_count: 0, duplicate_count: 0 };
            const isRoundWin = roundWinnerNum !== null && parseSeatNum(sk) === roundWinnerNum;
            const chips = (data.words || []).map((w) => {
              const pathAttr = escHtml(JSON.stringify(w.path || []));
              const sharedNames = (w.shared_with || []).map((s) => seatName(s)).join(", ");
              const title = w.unique
                ? `${w.word}: +${w.points} pts (hover to trace)`
                : `${w.word}: crossed out — also found by ${sharedNames}`;
              const ptsLbl = w.unique ? `+${w.points}` : `×${(w.shared_with?.length || 1) + 1}`;
              return `<button type="button" class="ws-wchip ${w.unique ? "" : "dup"}" title="${escHtml(title)}" onmouseenter="highlightWsPath(this.dataset.path)" onmouseleave="clearWsPath()" onclick="highlightWsPath(this.dataset.path)" data-path="${pathAttr}">${escHtml(w.word)}<span class="ws-wchip-pts">${ptsLbl}</span></button>`;
            }).join("");
            const emptyMsg = !chips ? `<span class="hint" style="font-size:11px">No words found</span>` : "";
            return `
              <div class="ws-col ${isRoundWin ? "winner" : ""}">
                <div class="ws-col-head">
                  <strong style="color:var(--gold)">${isRoundWin ? "★ " : ""}${escHtml(seatName(sk))}</strong>
                  <span style="font-size:12px;font-weight:900;color:#7ae59d">+${Number(data.round_score || 0)} pts</span>
                </div>
                <div style="font-size:11px;color:var(--muted)">${data.unique_count} unique · ${data.duplicate_count} crossed</div>
                <div class="ws-col-words">${chips}${emptyMsg}</div>
              </div>
            `;
          }).join("");
          const missed = (cmp.missed_highlights || []).map((m) => {
            const pathAttr = escHtml(JSON.stringify(m.path || []));
            return `<button type="button" class="ws-wchip missed" onmouseenter="highlightWsPath(this.dataset.path)" onmouseleave="clearWsPath()" onclick="highlightWsPath(this.dataset.path)" data-path="${pathAttr}">${escHtml(m.word)}<span class="ws-wchip-pts">+${m.points}</span></button>`;
          }).join("");
          const missedHtml = missed
            ? `<div class="ws-missed-bar"><span style="font-size:11px;font-weight:800;color:var(--gold);text-transform:uppercase;letter-spacing:0.06em">Missed Gems:</span>${missed}</div>`
            : "";
          return `
            <section class="ws-compare-panel" aria-label="Word list comparison">
              <div class="ws-compare-head">
                <div>
                  <span style="font-size:11px;font-weight:800;letter-spacing:0.1em;color:var(--gold);text-transform:uppercase">Round ${v.round_number || 1} Word Comparison</span>
                  <span style="font-size:12px;color:var(--muted);margin-left:10px">Hover or tap any word to highlight its dice path</span>
                </div>
                <div style="display:flex;gap:8px">
                  <button class="brass-btn" type="button" onclick="send({ type: 'wordshake', op: 'next_round' })">Next Shake</button>
                  <button class="brass-btn" type="button" onclick="action('rematch')">New Match</button>
                </div>
              </div>
              <div class="ws-compare-cols">${colsHtml}</div>
              ${missedHtml}
            </section>
          `;
        }

        window.highlightWsPath = (raw) => {
          window.clearWsPath();
          let coords = [];
          try { coords = typeof raw === "string" ? JSON.parse(raw) : raw; } catch (_) {}
          if (!Array.isArray(coords)) return;
          coords.forEach((pair, idx) => {
            if (!Array.isArray(pair) || pair.length !== 2) return;
            const el = document.querySelector(`.ws-die[data-ws-coord="${pair[0]},${pair[1]}"]`);
            if (el) {
              el.classList.add("lit");
              const step = el.querySelector(".ws-die-step");
              if (step) step.textContent = String(idx + 1);
            }
          });
        };
        window.clearWsPath = () => {
          document.querySelectorAll(".ws-die.lit").forEach((el) => {
            el.classList.remove("lit");
            const step = el.querySelector(".ws-die-step");
            if (step) step.textContent = "";
          });
        };

        function patchWordshakeTable(v) {
          const total = Math.max(1, Number(v.total_ms) || 180000);
          const rem = Math.max(0, Number(v.remaining_ms) || 0);
          const { topPath, botPath, flowing } = hourglassPaths(rem / total);
          const topEl = document.getElementById("ws-sand-top");
          const botEl = document.getElementById("ws-sand-bottom");
          const streamEl = document.getElementById("ws-sand-stream");
          const readout = document.getElementById("ws-timer-readout");
          const plaqueSub = document.getElementById("plaque-sub");
          if (topEl) topEl.setAttribute("d", topPath);
          if (botEl) botEl.setAttribute("d", botPath);
          if (streamEl) {
            streamEl.classList.toggle("stopped", !flowing);
            streamEl.style.opacity = flowing ? "1" : "0";
          }
          const clockText = rem === 0 ? "TIME!" : formatClock(rem);
          if (readout) {
            readout.textContent = clockText;
            readout.classList.toggle("urgent", rem > 0 && rem <= 15000);
          }
          if (plaqueSub) {
            plaqueSub.textContent = `Round ${v.round_number || 1} · ${clockText} · ${v.grid_size || 4}×${v.grid_size || 4}`;
          }
          const counts = v.word_counts || {};
          document.querySelectorAll(".ws-pad-count[data-seat-key]").forEach((el) => {
            const k = el.dataset.seatKey;
            if (counts[k] !== undefined) el.textContent = `(${counts[k]}w)`;
          });
        }

        function coordKey(pair) {
          return Array.isArray(pair) && pair.length === 2 ? `{${pair[0]}, ${pair[1]}}` : null;
        }

        function renderLettercraftLastPlay(v, isFresh) {
          if (v.game !== "lettercraft" || isGameOver(v)) return "";
          const lp = v.last_play || (Array.isArray(v.history) && v.history[0]) || null;
          if (!lp) return "";
          const who = escHtml(seatName(lp.seat));
          const freshCls = isFresh ? "fresh" : "";
          if (lp.kind === "pass") {
            return `<div class="lc-last-float ${freshCls}" role="status"><span class="lc-who">${who}</span><span class="lc-pass-tag">passed</span></div>`;
          }
          const words = (lp.words || []).map((w) => `<span class="lc-word-chip">${escHtml(w)}</span>`).join("");
          return `<div class="lc-last-float ${freshCls}" role="status"><span class="lc-who">${who}</span><span>played</span>${words}<span class="lc-pts-pill">+${Number(lp.score || 0)}</span></div>`;
        }

        function renderLettercraftScene(v, isFresh) {
          const mults = v.multipliers || {};
          const board = v.board || {};
          const lp = v.last_play || (Array.isArray(v.history) && v.history[0]) || null;
          const placedOrder = new Map();
          const wordSet = new Set();
          if (lp && lp.kind !== "pass") {
            (lp.placed || []).forEach((pair, idx) => {
              const k = coordKey(pair);
              if (k) placedOrder.set(k, idx);
            });
            (lp.word_coords || []).forEach((pair) => {
              const k = coordKey(pair);
              if (k) wordSet.add(k);
            });
          }
          const cells = [];
          for (let r = 0; r < 15; r++) {
            for (let c = 0; c < 15; c++) {
              const key = `{${r}, ${c}}`;
              const placed = board[key];
              if (placed) {
                const isNew = placedOrder.has(key);
                const isWord = !isNew && wordSet.has(key);
                const cls = isNew ? (isFresh ? "last-placed fresh" : "last-placed") : (isWord ? "last-word" : "");
                const delay = isNew && isFresh ? ` style="animation-delay:${placedOrder.get(key) * 65}ms"` : "";
                const pts = placed.points !== undefined ? `<span class="sq-pts">${placed.points}</span>` : "";
                cells.push(`<div class="sq placed ${cls}"${delay}>${escHtml(placed.letter)}${pts}</div>`);
              } else {
                const m = mults[key] || "";
                const label = (r === 7 && c === 7) ? "★" : m.toUpperCase();
                cells.push(`<div class="sq ${m}">${label}</div>`);
              }
            }
          }
          const bagCount = Number(v.bag_count ?? 0);
          return `<div class="lc-table-wrap">
            <div class="board15">${cells.join("")}</div>
            <div class="tile-pouch" title="${bagCount} tiles left in bag">
              <div class="tile-pouch-neck"></div>
              <div class="tile-pouch-cord"></div>
              <div class="tile-pouch-body">${bagCount}</div>
            </div>
          </div>`;
        }

        function renderRenegeFloat(res) {
          if (!res) return "";
          const caught = res.status === "caught";
          const title = caught
            ? `RENEGE CAUGHT on Book #${res.book}! ${seatName(res.accused)} penalized ${res.penalty_books} books!`
            : `WRONG CALL on Book #${res.book}! ${seatName(res.caller)} penalized ${res.penalty_books} books!`;
          const cards = (res.plays || []).map(([seat, card]) => cardHtml(card, seatName(seat))).join("");
          return `<div class="renege-float ${caught ? "caught" : ""}">
            <div style="font-size:14px;font-weight:900;color:${caught ? "#63d48c" : "#f4a261"}">${title}</div>
            <div style="display:flex;gap:8px">${cards}</div>
          </div>`;
        }

        function bind3dTableDrag() {
          const room = document.getElementById("game-room");
          if (!room) return;
          let start = null;
          room.onpointerdown = (e) => {
            if (e.target.closest("button, aside, section")) return;
            room.setPointerCapture(e.pointerId);
            room.classList.add("dragging");
            start = { x: e.clientX, y: e.clientY, yaw: state.cam.yaw, tilt: state.cam.tilt };
          };
          room.onpointermove = (e) => {
            if (!start) return;
            state.cam.yaw = Math.max(-360, Math.min(360, start.yaw - (e.clientX - start.x) * 0.35));
            state.cam.tilt = Math.max(0, Math.min(48, start.tilt - (e.clientY - start.y) * 0.2));
            state.cam.controller = null;
            applyCameraTransform(true);
          };
          room.onpointerup = () => {
            if (!start) return;
            start = null;
            room.classList.remove("dragging");
            send({ type: "table_camera", op: "update", yaw: state.cam.yaw, tilt: state.cam.tilt, zoom: state.cam.zoom });
          };
          room.onwheel = (e) => {
            e.preventDefault();
            const delta = e.deltaY < 0 ? 0.08 : -0.08;
            window.nudgeCamera(0, 0, delta);
          };
          applyCameraTransform(true);
        }

        function renderPokerScene(v) {
          const over = isGameOver(v);
          const seatList = Array.isArray(v.seats) && v.seats.length ? v.seats : [[null, 1], [null, 2], [null, 3], [null, 4]];
          const pos = seatPositions(seatList.length);
          const dealerNum = parseSeatNum(v.dealer_seat);
          const sbNum = parseSeatNum(v.sb_seat);
          const bbNum = parseSeatNum(v.bb_seat);
          const foldedSet = new Set((v.folded || []).map((s) => parseSeatNum(s)));
          const allInSet = new Set((v.all_in || []).map((s) => parseSeatNum(s)));
          const winnerSet = new Set((v.showdown?.winners || []).map((s) => parseSeatNum(s)));
          const comm = v.community || [];
          const commSlots = Array.from({ length: 5 }, (_, idx) => {
            const card = comm[idx];
            if (card) return cardHtml(card, "", 0);
            const lbl = idx < 3 ? "FLOP" : (idx === 3 ? "TURN" : "RIVER");
            return `<div class="card-slot-empty">${lbl}</div>`;
          }).join("");
          const streetLabels = { preflop: "PRE-FLOP", flop: "FLOP", turn: "TURN", river: "RIVER", showdown: "SHOWDOWN" };
          const streetTxt = streetLabels[v.street] || String(v.street || "").toUpperCase();
          const lastActTxt = v.last_action ? `${seatName(v.last_action.seat)}: ${formatPokerAction(v.last_action)}` : `Blinds ${formatChips(v.small_blind)} / ${formatChips(v.big_blind)}`;

          const seatsHtml = seatList.map((seatVal, idx) => {
            const n = parseSeatNum(seatVal) || (idx + 1);
            const [px, py] = pos[idx] || [50, 50];
            const k = seatKey(n);
            const stack = Number(v.chips?.[k] ?? 0);
            const streetBet = Number(v.street_bets?.[k] ?? 0);
            const active = !over && parseSeatNum(v.turn) === n;
            const isFolded = foldedSet.has(n);
            const isWinner = winnerSet.has(n);
            const revealed = v.showdown?.revealed?.[k];
            const handEval = v.showdown?.hands?.[k];
            const seatAct = v.seat_actions?.[k];
            const cardCount = v.zones?.[zoneKey("hand", n)]?.count ?? 0;

            const badges = [
              n === dealerNum ? `<span class="dealer-disc" title="Dealer">D</span>` : "",
              n === sbNum ? `<span class="blind-tag">SB</span>` : "",
              n === bbNum ? `<span class="blind-tag">BB</span>` : ""
            ].filter(Boolean).join("");

            const cardsHtml = Array.isArray(revealed) && revealed.length
              ? `<div class="poker-hole-row">${revealed.map((c) => cardHtml(c, "", 0)).join("")}</div>`
              : (!isFolded && cardCount > 0 ? miniBackFan(cardCount) : "");

            let statusPill = "";
            if (handEval?.label) statusPill = `<span class="act-pill ${isWinner ? "win" : ""}">${escHtml(handEval.label)}</span>`;
            else if (allInSet.has(n)) statusPill = `<span class="act-pill all_in">ALL-IN</span>`;
            else if (seatAct) statusPill = `<span class="act-pill ${escHtml(seatAct.action)}">${escHtml(formatPokerAction(seatAct))}</span>`;
            else if (stack === 0 && cardCount === 0) statusPill = `<span class="act-pill fold">BUSTED</span>`;

            const betChip = streetBet > 0 ? `<span class="chip-badge">${chipDiscsHtml(streetBet)} Bet ${formatChips(streetBet)}</span>` : "";

            return `
              <div class="seat-node ${active ? "active" : ""} ${isFolded ? "folded" : ""} ${isWinner ? "winner-seat" : ""}" style="left:${px}%;top:${py}%">
                ${py < 50 ? cardsHtml : ""}
                <div class="seat-plaque">
                  <div class="seat-name-row"><span>${escHtml(seatName(n))}</span>${badges}</div>
                  <div class="seat-meta-row" style="display:flex;align-items:center;justify-content:center;gap:6px;flex-wrap:wrap">
                    <span class="chip-badge">${formatChips(stack)}</span>
                    ${betChip}
                  </div>
                  ${statusPill ? `<div style="margin-top:4px">${statusPill}</div>` : ""}
                </div>
                ${py >= 50 ? cardsHtml : ""}
              </div>
            `;
          }).join("");

          const deckRemaining = Math.max(0, 52 - (seatList.length * 2) - comm.length);
          return `
            <div class="card-table">
              <div class="felt-bed">
                <div class="center-arena" style="gap:12px">
                  <div class="pot-banner">
                    ${chipDiscsHtml(v.pot)}
                    <span>${formatChips(v.pot)}</span>
                    <span class="blind-tag">${streetTxt}</span>
                  </div>
                  <div style="display:flex;align-items:center;gap:14px">
                    ${renderDeckStack(deckRemaining, "cards")}
                    <div class="comm-row">${commSlots}</div>
                  </div>
                </div>
                ${seatsHtml}
              </div>
            </div>
          `;
        }

        function renderBlackjackScene(v) {
          const seatList = Array.isArray(v.seats) && v.seats.length ? v.seats : [[null, 1], [null, 2]];
          const dCards = v.dealer_cards || [];
          const dealerCardsHtml = dCards.length
            ? dCards.map((c) => c ? cardHtml(c, "", 0) : `<div class="card-back-lg" title="Hole card"></div>`).join("")
            : `<div class="card-slot-empty">DEALER</div><div class="card-slot-empty">21</div>`;

          const dt = Number(v.dealer_total || 0);
          let dealerLabel = "Place Your Bets";
          if (dCards.length) {
            if (v["dealer_hole_hidden?"]) dealerLabel = `Shows ${dt}${v["dealer_soft?"] ? " (Soft)" : ""}`;
            else if (dt > 21) dealerLabel = `BUST (${dt})`;
            else if (dt === 21 && dCards.length === 2) dealerLabel = "BLACKJACK (21)!";
            else dealerLabel = `Total ${dt}${v["dealer_soft?"] ? " (Soft)" : ""}`;
          }

          const seatsHtml = seatList.map((seatVal, idx) => {
            const n = parseSeatNum(seatVal) || (idx + 1);
            const k = seatKey(n);
            const stack = Number(v.chips?.[k] ?? 0);
            const bet = Number(v.bets?.[k] ?? 0);
            const seatHands = v.hands?.[k] || [];
            const isSeatTurn = v.phase === "playing" && parseSeatNum(v.turn) === n;

            let bodyHtml = "";
            if (v.phase === "betting") {
              bodyHtml = bet > 0
                ? `<div class="chip-badge">${chipDiscsHtml(bet)} Bet ${formatChips(bet)}</div><span class="act-pill win">READY</span>`
                : (stack > 0 ? `<span class="act-pill">BETTING…</span>` : `<span class="act-pill fold">BUSTED</span>`);
            } else if (seatHands.length) {
              bodyHtml = `<div class="bj-split-wrap">${seatHands.map((h, hIdx) => {
                const activeH = isSeatTurn && Number(v.active_hand_index || 0) === hIdx;
                const cards = (h.cards || []).map((c) => cardHtml(c, "", 0)).join("");
                const totTxt = h.status === "busted" ? `BUST (${h.total})` : (h.status === "blackjack" ? "BLACKJACK 21" : `${h["soft?"] ? "Soft " : ""}${h.total}`);
                let outPill = "";
                if (h.outcome === "blackjack") outPill = `<span class="act-pill blackjack">BJ +${formatChips(h.net)}</span>`;
                else if (h.outcome === "win") outPill = `<span class="act-pill win">WIN +${formatChips(h.net)}</span>`;
                else if (h.outcome === "push") outPill = `<span class="act-pill push">PUSH</span>`;
                else if (h.outcome === "lose") outPill = `<span class="act-pill lose">LOSE -${formatChips(Math.abs(h.net || h.bet))}</span>`;
                else if (h.status === "busted") outPill = `<span class="act-pill busted">BUST</span>`;
                else if (h.status === "doubled") outPill = `<span class="act-pill raise">DOUBLED</span>`;
                else if (h.status === "stood") outPill = `<span class="act-pill">STAND</span>`;
                return `
                  <div class="bj-hand-col ${activeH ? "active-hand" : ""}">
                    <div class="bj-cards-fan">${cards}</div>
                    <div style="font-size:12px;font-weight:800;color:#fbecc6">${totTxt}</div>
                    <div style="display:flex;gap:4px;align-items:center;flex-wrap:wrap;justify-content:center">
                      <span class="chip-badge">${formatChips(h.bet)}</span>
                      ${outPill}
                    </div>
                  </div>
                `;
              }).join("")}</div>`;
            } else {
              bodyHtml = `<span class="act-pill fold">SITTING OUT</span>`;
            }

            return `
              <div class="bj-seat-box ${isSeatTurn ? "active" : ""}">
                <div style="display:flex;align-items:center;justify-content:space-between;width:100%;gap:8px">
                  <strong style="font-family:Georgia,serif;color:var(--gold);font-size:14px">${escHtml(seatName(n))}</strong>
                  <span class="chip-badge">${formatChips(stack)}</span>
                </div>
                ${bodyHtml}
              </div>
            `;
          }).join("");

          return `
            <div class="card-table">
              <div class="felt-bed bj-bed">
                <div class="bj-dealer-zone">
                  <div style="display:flex;align-items:center;gap:16px">
                    ${renderCasinoShoe(v.shoe_remaining, v.decks, v["just_reshuffled?"])}
                    <div style="display:flex;flex-direction:column;align-items:center;gap:6px">
                      <span style="font-family:Georgia,serif;font-weight:800;letter-spacing:0.14em;color:var(--gold);font-size:12px">DEALER</span>
                      <div class="bj-cards-fan">${dealerCardsHtml}</div>
                      ${dCards.length ? `<div class="table-medallion">${dealerLabel}</div>` : ""}
                    </div>
                  </div>
                </div>
                <div style="font-family:Georgia,serif;font-size:12px;letter-spacing:0.18em;color:rgba(244,218,150,0.45);font-weight:700">
                  BLACKJACK PAYS 3 TO 2 · DEALER STANDS ON ALL 17s · MIN ${formatChips(v.min_bet)}
                </div>
                <div class="bj-seats-row">${seatsHtml}</div>
              </div>
            </div>
          `;
        }

        const DOMINO_PIPS = {
          0: [],
          1: [4],
          2: [2, 6],
          3: [2, 4, 6],
          4: [0, 2, 6, 8],
          5: [0, 2, 4, 6, 8],
          6: [0, 2, 3, 5, 6, 8]
        };

        function dominoHalfHtml(pip) {
          const v = Number(pip) || 0;
          const on = new Set(DOMINO_PIPS[v] || []);
          const pipCls = v === 6 ? "p6" : (v === 5 ? "p5" : "");
          let cells = "";
          for (let i = 0; i < 9; i++) {
            cells += on.has(i) ? `<span class="dom-pip ${pipCls}"></span>` : `<span></span>`;
          }
          return `<div class="dom-half">${cells}</div>`;
        }

        function layoutDominoChain(chain) {
          if (!Array.isArray(chain) || !chain.length) return { placed: [], scale: 1 };
          const placed = [];
          let dir = 1;
          let cursorX = 0;
          let rowY = 0;
          let rowSpan = 0;
          let prevWasDouble = false;
          let justTurned = false;

          for (let i = 0; i < chain.length; i++) {
            const item = chain[i];
            const isDbl = Boolean(item["double?"]);
            if (i > 0 && rowSpan >= 440 && !justTurned) {
              const cx = cursorX - dir * 21;
              const prevBottom = rowY + (prevWasDouble ? 41 : 21);
              const cy = prevBottom + 41;
              placed.push({ item, cx, cy, angle: 90, hw: 21, hh: 41 });
              dir = -dir;
              rowY = cy + 20;
              cursorX = cx + dir * 21;
              rowSpan = 0;
              prevWasDouble = false;
              justTurned = true;
            } else if (isDbl) {
              const cx = cursorX + dir * 21;
              placed.push({ item, cx, cy: rowY, angle: 90, hw: 21, hh: 41 });
              cursorX += dir * 42;
              rowSpan += 42;
              prevWasDouble = true;
              justTurned = false;
            } else {
              const cx = cursorX + dir * 41;
              const angle = dir === 1 ? 0 : 180;
              placed.push({ item, cx, cy: rowY, angle, hw: 41, hh: 21 });
              cursorX += dir * 82;
              rowSpan += 82;
              prevWasDouble = false;
              justTurned = false;
            }
          }

          let minX = Infinity, maxX = -Infinity, minY = Infinity, maxY = -Infinity;
          for (const p of placed) {
            minX = Math.min(minX, p.cx - p.hw);
            maxX = Math.max(maxX, p.cx + p.hw);
            minY = Math.min(minY, p.cy - p.hh);
            maxY = Math.max(maxY, p.cy + p.hh);
          }
          const midX = (minX + maxX) / 2;
          const midY = (minY + maxY) / 2;
          const bw = Math.max(1, maxX - minX + 24);
          const bh = Math.max(1, maxY - minY + 24);
          const scale = Math.min(1, 660 / bw, 290 / bh);
          return {
            scale,
            placed: placed.map((p) => ({ ...p, cx: p.cx - midX, cy: p.cy - midY }))
          };
        }

        function renderDominoBoneyard3d(count) {
          const n = Math.max(0, Number(count) || 0);
          if (n === 0) return "";
          const h = Math.max(8, Math.min(40, Math.round(n * 2.4)));
          return `<div class="dom-boneyard" title="${n} bones in boneyard">
            <div class="dom-boneyard-stack">
              <div class="dom-shadow"></div>
              <div class="dom-boneyard-wall s" style="height:${h}px"></div>
              <div class="dom-boneyard-wall n" style="height:${h}px"></div>
              <div class="dom-boneyard-wall e" style="width:${h}px"></div>
              <div class="dom-boneyard-wall w" style="width:${h}px"></div>
              <div class="dom-boneyard-top" style="transform:translateZ(${h}px)">${n}</div>
            </div>
          </div>`;
        }

        function renderDominoesScene(v) {
          const over = isGameOver(v);
          const seats = Array.isArray(v.seats) && v.seats.length ? v.seats : ["seat:1", "seat:2"];
          const pos = seatPositions(seats.length);
          const chain = Array.isArray(v.chain) ? v.chain : [];
          const { placed, scale } = layoutDominoChain(chain);
          const lastSeq = v.last_action?.seq ?? null;
          const lastScored = Number(v.last_action?.scored || 0) > 0;

          const bonesHtml = placed.map((p) => {
            const isFresh = lastSeq !== null && p.item.seq === lastSeq;
            const cls = isFresh ? (lastScored ? "fresh scored" : "fresh") : "";
            return `<div class="dom-bone ${cls}" style="transform:translate(-50%,-50%) translate3d(${p.cx.toFixed(1)}px,${p.cy.toFixed(1)}px,2px) rotateZ(${p.angle}deg)">
              <div class="dom-shadow"></div>
              <div class="dom-side front"></div>
              <div class="dom-side back"></div>
              <div class="dom-side left"></div>
              <div class="dom-side right"></div>
              <div class="dom-top">
                ${dominoHalfHtml(p.item.a)}
                <div class="dom-divider"><span class="dom-spinner"></span></div>
                ${dominoHalfHtml(p.item.b)}
              </div>
            </div>`;
          }).join("");

          const isFives = v.variant === "all_fives";
          const openSum = Number(v.open_sum || 0);
          const fiveHit = isFives && openSum > 0 && openSum % 5 === 0;
          const endsMedallion = chain.length
            ? `<div class="dom-ends-medallion ${fiveHit ? "five-hit" : ""}">
                <span>Ends: ${v.left_end} · ${v.right_end}</span>
                ${isFives ? `<span>· Sum ${openSum}${fiveHit ? " ★" : ""}</span>` : ""}
              </div>`
            : "";

          let calloutHtml = "";
          if (v.last_action) {
            const la = v.last_action;
            const who = seatName(la.seat);
            if (la.kind === "play" && la.tile) {
              const ptsTag = la.scored > 0 ? ` · +${la.scored} pts!` : "";
              calloutHtml = `<div class="dom-last-callout ${la.scored > 0 ? "scored" : ""}">${who} played ${la.tile.left}–${la.tile.right}${ptsTag}</div>`;
            } else if (la.kind === "draw") {
              calloutHtml = `<div class="dom-last-callout">${who} drew from the boneyard</div>`;
            } else if (la.kind === "pass") {
              calloutHtml = `<div class="dom-last-callout">${who} passed</div>`;
            }
          }

          const seatsHtml = seats.map((s, idx) => {
            const n = parseSeatNum(s) || (idx + 1);
            const k = seatKey(n);
            const handZone = v.zones?.[zoneKey("hand", n)] || {};
            const count = handZone.count ?? 0;
            const score = v.scores?.[k] ?? 0;
            const active = !over && parseSeatNum(v.turn) === n;
            const [leftPct, topPct] = pos[idx] || [50, 50];
            const pipsRemaining = v.round_result?.hand_pips?.[k];
            const revealBones = over && Array.isArray(handZone.items) && handZone.items.length
              ? `<div class="dom-seat-reveal">${handZone.items.map((t) => `<span class="dom-mini-bone">${t.left}<span class="sep">|</span>${t.right}</span>`).join("")}</div>`
              : "";
            const subMeta = over && pipsRemaining !== undefined
              ? `${pipsRemaining} pips left`
              : `${count} ${count === 1 ? "bone" : "bones"}`;
            return `<div class="seat-plaque ${active ? "active" : ""}" style="left:${leftPct}%;top:${topPct}%">
              <div class="plaque-row"><span class="name">${seatName(n)}</span><span class="badge">${score} pts</span></div>
              <div class="meta">${subMeta}</div>
              ${revealBones}
            </div>`;
          }).join("");

          return `
            <div class="card-table rect">
              <div class="felt-bed">
                <div class="dom-arena">
                  ${endsMedallion}
                  <div class="dom-chain-stage">
                    <div class="dom-chain-origin" style="transform:scale3d(${scale.toFixed(3)},${scale.toFixed(3)},${scale.toFixed(3)})">
                      ${bonesHtml}
                    </div>
                  </div>
                  ${v.variant !== "block" ? renderDominoBoneyard3d(v.boneyard_count) : ""}
                  ${calloutHtml}
                </div>
                ${seatsHtml}
              </div>
            </div>
          `;
        }

        function renderPlaying() {
          const v = state.view;
          if (!v) return `<div class="game-room"><div class="brass-plaque"><div class="plaque-title">Dealing table…</div></div></div>`;
          const gameTitle = state.lobby?.selected_game?.name || String(v.game).toUpperCase();
          const lcSeq = v.game === "lettercraft" ? (v.last_play?.seq ?? null) : null;
          const lcFresh = lcSeq !== null && lcSeq !== state.lcLastSeq;
          if (v.game === "lettercraft") state.lcLastSeq = lcSeq;
          const wsSeq = v.game === "wordshake" ? (v.shake_seq ?? null) : null;
          const wsFresh = wsSeq !== null && wsSeq !== state.wsShakeSeq;
          if (v.game === "wordshake") state.wsShakeSeq = wsSeq;
          let scene = "";
          if (v.game === "poker") scene = renderPokerScene(v);
          else if (v.game === "blackjack") scene = renderBlackjackScene(v);
          else if (v.game === "wordshake") scene = renderWordshakeScene(v, wsFresh);
          else if (v.game === "lettercraft") scene = renderLettercraftScene(v, lcFresh);
          else if (v.game === "dominoes") scene = renderDominoesScene(v);
          else if (v.game === "mahjong") scene = renderMahjongScene(v);
          else if (v.game === "hanafuda") scene = renderHanafudaScene(v);
          else if (v.game === "daifugo") scene = renderDaifugoScene(v);
          else scene = renderCardTableScene(v);

          let subLine = "";
          if (v.game === "wordshake") {
            subLine = isGameOver(v)
              ? (winnerSummary(v) || `Round ${v.round_number || 1}`)
              : `Round ${v.round_number || 1} · ${formatClock(v.remaining_ms)}`;
          } else if (v.game === "dominoes") {
            const vLabel = v.variant === "all_fives" ? "All-Fives" : (v.variant === "block" ? "Block" : "Draw");
            subLine = `Hand ${v.hand_number || 1} · ${vLabel} · Target ${v.target_score || 100}`;
          } else if (v.game === "poker" || v.game === "blackjack" || v.game === "spades" || v.game === "french_tarot") {
            subLine = `Hand ${v.hand_number || 1}`;
          } else if (v.game === "lettercraft" && isGameOver(v)) {
            subLine = winnerSummary(v) || "Match Complete";
          }

          const wsControls = v.game === "wordshake" && v.phase === "playing"
            ? `<button class="brass-btn" type="button" onclick="send({ type: 'wordshake', op: 'shake' })">Reshake</button><button class="brass-btn" type="button" onclick="send({ type: 'wordshake', op: 'end_round' })">Finish</button>`
            : "";

          return `
            <div class="game-room" id="game-room">
              <div class="hud-tl">
                <div class="brass-plaque">
                  <div class="plaque-title">${gameTitle}</div>
                  ${subLine ? `<div class="plaque-sub" id="plaque-sub">${subLine}</div>` : ""}
                </div>
              </div>
              ${renderLettercraftLastPlay(v, lcFresh)}
              <div class="hud-tr">
                ${wsControls}
                <button class="brass-btn" type="button" onclick="toggleQr()">QR</button>
                <button class="brass-btn" type="button" onclick="action('menu')">Menu</button>
              </div>
              ${renderGameOverFloat(v)}
              ${renderScorePad(v)}
              ${renderRenegeFloat(v.renege_result)}
              ${renderWordshakeComparison(v)}
              <div class="stage-3d">
                <div class="table-3d" id="table-3d">${scene}</div>
              </div>
              <div class="hud-bl">
                <button class="brass-btn" type="button" onclick="nudgeCamera(-90, 0, 0)" title="Rotate Left">↺</button>
                <button class="brass-btn" type="button" onclick="nudgeCamera(90, 0, 0)" title="Rotate Right">↻</button>
                <button class="brass-btn" type="button" onclick="nudgeCamera(0, 0, -0.14)" title="Zoom Out">−</button>
                <button class="brass-btn" type="button" onclick="nudgeCamera(0, 0, 0.14)" title="Zoom In">+</button>
                <button class="brass-btn" type="button" onclick="resetCamera()">Reset</button>
              </div>
            </div>
          `;
        }

        function renderOverlay() {
          if (state.lobby?.screen === "pause_overlay") {
            const pIdx = Number(state.lobby.pause_index || 0);
            return `<div class="overlay"><div class="overlay-card">
              <h2 style="margin:0;color:var(--gold);font-family:Georgia,serif">Table Paused</h2>
              <button class="${pIdx === 0 ? "tv-focus-btn" : "secondary"}" onclick="action('back')">Resume Game</button>
              <button class="${pIdx === 1 ? "tv-focus-btn" : "secondary"}" onclick="toggleQr()">Toggle QR Code</button>
              <button class="${pIdx === 2 ? "tv-focus-btn" : "secondary"}" onclick="action('quit_game')">Quit Game &amp; Return to Menu</button>
            </div></div>`;
          }
          if (state.showQr && state.lobby) {
            const pinHtml = REQUIRE_PIN ? `<div class="pin-big">${state.lobby.pin}</div>` : "";
            return `<div class="overlay" onclick="toggleQr()"><div class="overlay-card" onclick="event.stopPropagation()">
              <h3 style="margin:0;color:var(--gold);font-family:Georgia,serif">Join This Table</h3>
              <div class="qr-box"><img src="/parlor/qr.svg" />${pinHtml}<div class="url-small">${state.lobby.join_url}</div></div>
              <button onclick="toggleQr()">Close</button>
            </div></div>`;
          }
          return "";
        }

        function render() {
          if (!state.lobby) return;
          const inGame = state.lobby.screen === "playing" || state.lobby.screen === "pause_overlay";
          document.body.classList.toggle("in-game", inGame);
          btnQuit.style.display = inGame ? "inline-block" : "none";
          if (state.lobby.screen === "pick_game") {
            state.wsRenderedKey = null;
            app.innerHTML = renderPickGame(state.lobby);
          } else if (state.lobby.screen === "join_table") {
            state.wsRenderedKey = null;
            app.innerHTML = renderJoinTable(state.lobby);
          } else {
            const v = state.view;
            const wsKey = v && v.game === "wordshake" ? `${v.phase}:${v.shake_seq}:${v.round_number}` : null;
            if (wsKey && wsKey === state.wsRenderedKey && document.getElementById("ws-table-root")) {
              if (v.phase === "playing") patchWordshakeTable(v);
            } else {
              state.wsRenderedKey = wsKey;
              app.innerHTML = renderPlaying();
              bind3dTableDrag();
            }
          }
          overlayRoot.innerHTML = renderOverlay();
        }
      </script>
    </body>
    </html>
    """
  end

  defp render_header_pill(true, _show_lan?, pin),
    do: ~s(<span class="pill" id="host-pin">PIN #{escape_html(pin)}</span>)

  defp render_header_pill(false, true, _pin),
    do: ~s(<span class="pill" id="host-pin">Local LAN</span>)

  defp render_header_pill(false, false, _pin),
    do: ~s(<span class="pill" id="host-pin" style="display:none"></span>)

  defp escape_html(text) do
    text
    |> to_string()
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
  end
end
