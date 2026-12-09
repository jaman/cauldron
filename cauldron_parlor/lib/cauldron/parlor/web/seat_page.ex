defmodule Cauldron.Parlor.Web.SeatPage do
  @moduledoc """
  Interactive mobile/tablet Seat ("hand") view served at `GET /join` and `GET /j/:pin`.

  Uses a locked `100dvh` living-room game controller shell with per-game felt & wood themes,
  a curved overlapping card fan with tap-to-lift confirmation, classic multi-pip & illustrated
  Belle Époque court cards, and a toggleable `Table` control mode that lets the active player
  spin, tilt, and zoom the TV's 3D table (automatically resetting the TV to its default view
  upon returning to `Hand` mode).
  """

  alias Cauldron.Parlor.Web.HanafudaArt

  @doc "Renders the full HTML document for a player's Seat page."
  @spec render(map(), String.t(), String.t(), String.t()) :: String.t()
  def render(info, pin, token, name) do
    theme = Map.get(info.lobby.selected_game, :theme, :emerald_felt)

    """
    <!doctype html>
    <html lang="en">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover" />
      <title>#{escape_html(info.lobby.selected_game.name)} — Parlor Seat</title>
      <style>
        :root {
          --felt-tex: url("/parlor/assets/textures/riichi_wool_felt.png");
          --felt-tint: rgba(10, 42, 28, 0.42);
          --rail-tex: url("/parlor/assets/textures/mahogany_wood.png");
          --rail: #361d10; --gold: #e6c26c; --gold-dim: #9e7b34; --gold-soft: rgba(230,194,108,0.28);
          --ink: #f7f1e3; --muted: #c7bda6;
        }
        body[data-theme="midnight_velvet"] {
          --felt-tex: url("/parlor/assets/textures/midnight_velvet.png");
          --felt-tint: rgba(14, 16, 46, 0.34);
          --rail-tex: url("/parlor/assets/textures/mahogany_wood.png");
          --gold: #edd184;
        }
        body[data-theme="kyoto_cedar"] {
          --felt-tex: url("/parlor/assets/textures/kyoto_indigo_weave.png");
          --felt-tint: rgba(10, 18, 36, 0.34);
          --rail-tex: url("/parlor/assets/textures/maple_wood.png");
          --rail: #5e3d21; --gold: #e5bc66;
        }
        body[data-theme="warm_oak"] {
          --felt-tex: url("/parlor/assets/textures/maple_wood.png");
          --felt-tint: rgba(58, 36, 18, 0.56);
          --rail-tex: url("/parlor/assets/textures/mahogany_wood.png");
          --rail: #3d2212;
        }
        * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
        html, body {
          margin: 0; height: 100dvh; width: 100%; overflow: hidden; color: var(--ink);
          font-family: -apple-system, BlinkMacSystemFont, sans-serif;
          background:
            radial-gradient(circle at 50% 25%, rgba(255,228,164,0.12), rgba(0,0,0,0.62) 85%),
            linear-gradient(var(--felt-tint), var(--felt-tint)),
            var(--felt-tex) center/300px repeat;
          display: flex; flex-direction: column;
        }
        header {
          flex-shrink: 0;
          background: linear-gradient(180deg, rgba(58,32,18,0.94), rgba(28,15,9,0.97)), var(--rail-tex);
          border-bottom: 2px solid var(--gold-dim);
          padding: calc(8px + env(safe-area-inset-top)) 12px 8px;
          display: flex; justify-content: space-between; align-items: center; gap: 8px;
          box-shadow: 0 6px 18px rgba(0,0,0,0.55);
        }
        .crest-title {
          font-family: Georgia, "Times New Roman", serif;
          font-size: 15px; font-weight: 700; color: var(--gold); letter-spacing: 0.04em;
          white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
        }
        .header-right { display: flex; align-items: center; gap: 6px; flex-shrink: 0; }
        .badge {
          border: 1px solid var(--gold-dim); border-radius: 999px; background: rgba(0,0,0,0.34);
          padding: 3px 9px; font-size: 11px; font-weight: 700; color: var(--gold); white-space: nowrap;
        }
        .mode-toggle {
          display: inline-flex; border-radius: 999px; padding: 2px;
          background: rgba(0,0,0,0.45); border: 1px solid var(--gold-dim);
        }
        .mode-btn {
          border: none; background: transparent; color: var(--muted); border-radius: 999px;
          padding: 4px 10px; font-size: 11px; font-weight: 800; cursor: pointer;
        }
        .mode-btn.active {
          background: linear-gradient(180deg, #f0d080, #bf903b); color: #1d1407;
        }
        #stage {
          flex: 1; min-height: 0; display: flex; flex-direction: column;
          width: 100%; max-width: 1120px; margin: 0 auto; overflow: hidden;
        }
        body.my-turn {
          box-shadow: inset 0 0 0 3px var(--gold), inset 0 0 32px rgba(230,194,108,0.24);
        }
        body.my-turn header { border-bottom-color: #ffe08a; }
        .top-strip { flex-shrink: 0; padding: 6px 10px 4px; display: flex; flex-direction: column; gap: 5px; }
        .banner {
          text-align: center; padding: 6px 10px; border-radius: 10px; font-weight: 700; font-size: 12px;
          background: rgba(18,12,8,0.62); border: 1px solid var(--gold-soft); color: rgba(247,241,227,0.88);
        }
        .banner.your-turn {
          background: linear-gradient(90deg, rgba(168,122,38,0.92), rgba(226,184,88,0.94), rgba(168,122,38,0.92));
          border: 1.5px solid #fff0b8; color: #1a1105; font-size: 13px; font-weight: 900;
          letter-spacing: 0.05em; padding: 8px 10px;
          box-shadow: 0 0 18px rgba(230,194,108,0.48);
        }
        .banner.callout {
          background: linear-gradient(180deg, rgba(58,38,18,0.88), rgba(28,18,10,0.92));
          border: 1px solid var(--gold); color: #fbecc6; font-size: 13px; font-weight: 800;
          letter-spacing: 0.03em; padding: 8px 10px;
        }
        .score-bar { display: flex; flex-wrap: wrap; gap: 4px; justify-content: center; font-size: 10px; }
        .score-pill {
          background: rgba(12,8,6,0.52); border: 1px solid rgba(255,255,255,0.14);
          border-radius: 999px; padding: 2px 8px;
        }
        .score-pill.me { border-color: var(--gold); color: var(--gold); font-weight: 800; }
        .toast {
          background: #8c2622; color: #fff; padding: 7px 10px; border-radius: 10px;
          text-align: center; font-size: 12px; font-weight: 700;
        }

        /* Curved Tactile Card Fan Arena */
        .fan-stage {
          flex: 1; min-height: 0; display: flex; flex-direction: column; justify-content: flex-end; align-items: center;
          padding: 8px 12px 12px; position: relative; overflow: visible;
        }
        .fan-rows {
          width: 100%; display: flex; flex-direction: column; align-items: center; justify-content: flex-end;
          padding-top: 24px; padding-bottom: 12px;
        }
        .card-fan {
          position: relative; display: inline-flex; align-items: flex-end; justify-content: center;
          max-width: 100%;
        }
        .card-fan.tier-front { margin-top: -38px; z-index: 12; }
        .card-fan.tier-back { z-index: 6; }
        .card-fan.has-lift { z-index: 45 !important; }

        /* Classic Playing & Tarot Cards in Mobile Fan */
        .card-btn {
          position: relative; flex-shrink: 0;
          width: 96px; height: 140px; border-radius: 12px; border: 2px solid #cbbba0;
          background: linear-gradient(160deg, #fffdf7, #f2e8cf); color: #1b1815;
          font-weight: 900; padding: 0; overflow: hidden;
          box-shadow: -4px 8px 18px rgba(0,0,0,0.52), inset 0 0 0 2px rgba(210,188,144,0.22);
          cursor: pointer; touch-action: manipulation;
          transform-origin: bottom center;
          transition: transform 0.18s cubic-bezier(0.2, 0.9, 0.3, 1.08), box-shadow 0.18s ease, opacity 0.16s ease, border-color 0.16s ease;
        }
        @media (max-width: 520px) {
          .card-btn { width: 84px; height: 124px; }
          .card-fan.tier-front { margin-top: -30px; }
        }
        .card-btn.red { color: #b92020; }
        .card-btn.back {
          background: #141c32 url("/parlor/assets/textures/card_back_filigree.png") center/cover;
          border-color: #d8b263; color: transparent; pointer-events: none;
        }
        .card-btn.trump {
          background: radial-gradient(circle at 50% 42%, #2c2663, #141030 85%);
          color: #f4d682; border-color: #d8b263;
        }
        .card-btn.face-art { border-color: #d8b263; background: #f4ecda; }
        .card-btn.face-art .face-art-img { width: 100%; height: 100%; object-fit: cover; display: block; pointer-events: none; }
        .card-pip-tl {
          position: absolute; top: 3px; left: 4px; z-index: 2;
          display: flex; flex-direction: column; align-items: center; line-height: 1;
          font-size: 16px; font-weight: 900; pointer-events: none;
          font-variant-numeric: tabular-nums; -webkit-font-smoothing: antialiased;
          text-rendering: geometricPrecision;
        }
        .card-btn.face-art .card-pip-tl {
          top: 0; left: 0; padding: 3px 6px;
          background: rgba(250,245,232,0.93); border-right: 1px solid #d2c29d; border-bottom: 1px solid #d2c29d;
          border-radius: 0 0 8px 0;
        }
        .card-btn.trump.face-art .card-pip-tl { background: rgba(20,16,48,0.93); color: #f4d682; border-color: #d8b263; }
        .pip-field { position: absolute; inset: 18px 14px 12px 14px; pointer-events: none; }
        .pip { position: absolute; transform: translate(-50%, -50%); font-size: 18px; line-height: 1; }
        .pip.big { font-size: 40px; }
        .pip.flip { transform: translate(-50%, -50%) rotate(180deg); }
        .trump-emblem {
          position: absolute; inset: 10px 8px;
          border: 1.5px solid rgba(228,191,106,0.52); border-radius: 7px;
          display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 3px;
          pointer-events: none;
        }
        .trump-num { font-family: Georgia, serif; font-size: 26px; font-weight: 900; color: #f6dc8d; }

        .card-btn.hana { width: 88px; height: 122px; font-size: 11px; text-align: left; padding: 7px; display: flex; flex-direction: column; justify-content: space-between; }
        .card-btn.hana-art {
          width: 86px; height: 132px; padding: 0; border-radius: 9px;
          border: 2px solid #2b241d; background: #1b1918; overflow: hidden;
          box-shadow: 0 8px 18px rgba(0,0,0,0.62);
          touch-action: none;
        }
        .card-btn.hana-art .hana-bright-img {
          width: 100%; height: 100%; object-fit: cover; transform: scale(1.16);
          display: block; pointer-events: none;
        }
        .card-btn.hana-art svg.hana-svg { width: 100%; height: 100%; display: block; pointer-events: none; }
        .hana-month-pill {
          position: absolute; top: 4px; left: 4px; z-index: 4;
          min-width: 24px; height: 22px; padding: 0 6px; border-radius: 6px;
          background: rgba(16,13,11,0.94); border: 1.5px solid #f4d683;
          color: #fff7dc; font-size: 13px; font-weight: 900; line-height: 19px;
          text-align: center; font-variant-numeric: tabular-nums;
          -webkit-font-smoothing: antialiased; pointer-events: none;
          box-shadow: 0 2px 5px rgba(0,0,0,0.55);
        }
        .hana-kind-badge {
          position: absolute; top: 4px; right: 4px; z-index: 4;
          pointer-events: none; display: inline-grid; place-items: center;
          box-shadow: 0 2px 5px rgba(0,0,0,0.5);
        }
        .hana-kind-badge.bright {
          width: 20px; height: 20px; border-radius: 50%; background: #e8b438;
          color: #1c1206; border: 1.5px solid #fff5c8; font-size: 12px; font-weight: 900;
        }
        .hana-kind-badge.animal {
          width: 20px; height: 20px; border-radius: 50%; background: #c97d22;
          color: #fff6dc; border: 1.5px solid #ffe6a8; font-size: 11px; font-weight: 900;
        }
        .hana-kind-badge.rib-red {
          width: 11px; height: 18px; border-radius: 2px; background: #cf2a24; border: 1.5px solid #fbe3a1;
        }
        .hana-kind-badge.rib-blue {
          width: 11px; height: 18px; border-radius: 2px; background: #2652a3; border: 1.5px solid #bfd7ff;
        }
        .card-btn.hana-match {
          border-color: #6ce098 !important;
          box-shadow: 0 0 0 2px rgba(108,224,152,0.5), 0 10px 22px rgba(0,0,0,0.62) !important;
        }
        .card-btn.dragging-card {
          transition: none !important; z-index: 50 !important;
        }
        .card-btn.swipe-ready {
          border-color: #7ee39f !important;
          box-shadow: 0 0 0 3px rgba(126,227,159,0.8), 0 22px 38px rgba(0,0,0,0.75) !important;
        }
        .card-btn.bright { border-color: #e4a830; }
        .card-btn.playable { border-color: var(--gold); touch-action: none; }
        .card-btn.offsuit { border: 2px dashed #f4a261; opacity: 0.88; touch-action: none; }
        .card-btn.lifted {
          z-index: 30 !important;
          border-color: #ffe699 !important;
          box-shadow: 0 0 0 3px rgba(255,224,130,0.75), 0 18px 34px rgba(0,0,0,0.72) !important;
        }
        .card-btn.selected {
          z-index: 25 !important;
          border-color: #63d48c !important;
          box-shadow: 0 0 0 3px rgba(99,212,140,0.6), 0 14px 28px rgba(0,0,0,0.65) !important;
        }
        .card-btn.dim { opacity: 0.42; filter: saturate(0.6); }

        /* 3D Table Controller Mode on Phone */
        .table-remote {
          flex: 1; min-height: 0; display: flex; flex-direction: column; gap: 12px; padding: 14px;
        }
        .remote-pad {
          flex: 1; min-height: 200px; border-radius: 20px; position: relative;
          border: 2px solid var(--gold-dim); touch-action: none; user-select: none;
          background:
            radial-gradient(circle at 50% 50%, rgba(230,194,108,0.16), rgba(0,0,0,0.45) 75%),
            var(--felt-tex) center/260px repeat;
          box-shadow: inset 0 0 36px rgba(0,0,0,0.72), 0 10px 26px rgba(0,0,0,0.5);
          display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 10px;
          text-align: center; padding: 18px;
        }
        .remote-ring {
          width: 120px; height: 120px; border-radius: 50%;
          border: 2px dashed rgba(230,194,108,0.55);
          display: flex; align-items: center; justify-content: center;
          font-family: Georgia, serif; font-size: 28px; color: var(--gold);
          box-shadow: inset 0 0 20px rgba(230,194,108,0.14);
        }

        /* Mahjong, Lettercraft, & Bottom Dock */
        .middle-scroll { flex: 1; min-height: 0; overflow-y: auto; padding: 8px 12px; display: flex; flex-direction: column; justify-content: center; gap: 12px; }
        .hand { display: flex; flex-wrap: wrap; gap: 8px; justify-content: center; }
        .board-viewport {
          flex: 1 1 38dvh; min-height: 190px; max-height: 44dvh; position: relative; overflow: hidden; margin: 0 10px;
          border-radius: 14px; border: 2px solid var(--gold); background: #26180d;
          touch-action: none; user-select: none;
        }
        .board-viewport.table-full { flex: 1 1 auto; max-height: none; min-height: 260px; }
        .lc-table-stage {
          flex: 1 1 auto; min-height: 240px; position: relative; overflow: hidden; margin: 0 10px;
          border-radius: 16px; border: 2px solid var(--gold); touch-action: none; user-select: none;
          cursor: grab; display: flex; align-items: center; justify-content: center;
          perspective: 1200px; perspective-origin: 50% 48%;
          background:
            radial-gradient(circle at 50% 45%, rgba(230,194,108,0.14), rgba(0,0,0,0.52) 78%),
            var(--felt-tex) center/260px repeat;
          box-shadow: inset 0 0 32px rgba(0,0,0,0.72);
        }
        .lc-table-stage.dragging { cursor: grabbing; }
        .seat-table-3d {
          position: relative; transform-style: preserve-3d; will-change: transform;
          transition: transform 0.24s cubic-bezier(0.22, 1, 0.36, 1);
        }
        .seat-table-3d.no-anim { transition: none; }
        .seat-table-3d .mini-board {
          box-shadow: 0 22px 46px rgba(0,0,0,0.72), 0 0 0 3px var(--gold);
        }
        .lc-cam-readout {
          position: absolute; left: 10px; bottom: 8px; z-index: 10; pointer-events: none;
          padding: 4px 9px; border-radius: 999px; font-size: 11px; font-weight: 700;
          background: rgba(20,12,7,0.82); border: 1px solid rgba(230,194,108,0.42); color: var(--muted);
        }
        .lc-history-strip {
          display: flex; flex-wrap: nowrap; gap: 6px; overflow-x: auto; padding-bottom: 2px;
        }
        .lc-history-pill {
          flex-shrink: 0; display: inline-flex; align-items: center; gap: 5px;
          padding: 4px 9px; border-radius: 999px; font-size: 11px;
          background: rgba(24,14,8,0.86); border: 1px solid rgba(230,194,108,0.34); color: #f6ead0;
        }
        .lc-history-pill.latest { border-color: var(--gold); background: rgba(230,194,108,0.18); }
        .lc-history-pill strong { color: var(--gold); }

        /* Wordshake Hand & 3D Table Mode */
        .ws-timer-bar-wrap { display: flex; align-items: center; gap: 8px; }
        .ws-timer-track { flex: 1; height: 8px; border-radius: 999px; background: rgba(0,0,0,0.45); border: 1px solid rgba(230,194,108,0.35); overflow: hidden; }
        .ws-timer-fill { height: 100%; background: linear-gradient(90deg, #e5b351, #ffe49c); transition: width 0.45s linear; }
        .ws-timer-fill.urgent { background: linear-gradient(90deg, #d9534f, #f4a261); }
        .ws-seat-clock { font-family: Georgia, serif; font-size: 16px; font-weight: 900; color: var(--gold); font-variant-numeric: tabular-nums; min-width: 46px; text-align: right; }
        .ws-seat-clock.urgent { color: #ff9c87; }
        .ws-feedback {
          min-height: 22px; font-size: 12px; font-weight: 800; text-align: center;
          padding: 3px 10px; border-radius: 999px; transition: opacity 0.2s ease;
        }
        .ws-feedback.ok { background: rgba(26,76,46,0.82); color: #8af0ab; border: 1px solid rgba(114,224,154,0.5); }
        .ws-feedback.err { background: rgba(120,28,22,0.85); color: #ffd4c4; border: 1px solid #f08a65; }
        .ws-feedback.idle { opacity: 0.65; color: var(--muted); font-weight: 600; }
        .ws-hand-body {
          flex: 1; min-height: 0; display: flex; flex-direction: column; gap: 10px;
          padding: 0 12px 6px; overflow: hidden;
        }
        .ws-entry-row { display: flex; gap: 8px; align-items: stretch; }
        .ws-word-input {
          flex: 1; min-width: 0; height: 48px; padding: 0 14px; border-radius: 12px;
          border: 2px solid var(--gold-dim); background: rgba(255,250,236,0.96);
          color: #201207; font-size: 19px; font-weight: 900; letter-spacing: 0.1em;
          text-transform: uppercase; outline: none;
          box-shadow: inset 0 2px 5px rgba(0,0,0,0.18);
        }
        .ws-word-input:focus { border-color: var(--gold); box-shadow: 0 0 0 3px rgba(230,194,108,0.35); }
        .ws-word-input::placeholder { text-transform: none; letter-spacing: 0; font-size: 14px; font-weight: 600; color: #7a6448; }
        .ws-trace-wrap {
          position: relative; align-self: center; padding: 8px; border-radius: 16px;
          background: linear-gradient(155deg, #4b2d18, #281509); border: 2px solid var(--gold-dim);
          touch-action: none; user-select: none; box-shadow: 0 8px 20px rgba(0,0,0,0.48);
        }
        .ws-trace-grid { display: grid; gap: 6px; position: relative; z-index: 2; }
        .ws-trace-grid.g4 { grid-template-columns: repeat(4, 54px); }
        .ws-trace-grid.g5 { grid-template-columns: repeat(5, 44px); gap: 5px; }
        .ws-trace-die {
          width: 54px; height: 54px; border-radius: 10px; position: relative;
          background: radial-gradient(circle at 50% 40%, #fffdf5 35%, #e8d8b5 95%);
          border: 1.5px solid #bfa574; border-bottom-width: 4px;
          color: #241307; font-family: Georgia, serif; font-size: 24px; font-weight: 900;
          display: flex; align-items: center; justify-content: center; cursor: pointer;
          box-shadow: 0 3px 6px rgba(0,0,0,0.35);
        }
        .ws-trace-grid.g5 .ws-trace-die { width: 44px; height: 44px; font-size: 19px; border-radius: 8px; }
        .ws-trace-die.qu { font-size: 19px; }
        .ws-trace-grid.g5 .ws-trace-die.qu { font-size: 15px; }
        .ws-trace-die.active {
          background: linear-gradient(180deg, #fff5c8, #efc052);
          border-color: #fff6cf; transform: scale(0.95);
          box-shadow: 0 0 0 2px #fff7d6, 0 0 14px rgba(246,200,76,0.9);
        }
        .ws-trace-step {
          position: absolute; top: 2px; right: 3px; width: 15px; height: 15px; border-radius: 50%;
          background: #241307; color: #ffe391; font-size: 9px; font-weight: 900;
          display: none; align-items: center; justify-content: center; pointer-events: none;
        }
        .ws-trace-die.active .ws-trace-step { display: inline-flex; }
        .ws-trace-svg {
          position: absolute; inset: 0; width: 100%; height: 100%;
          pointer-events: none; z-index: 3; overflow: visible;
        }
        .ws-trace-preview {
          position: absolute; top: -12px; left: 50%; transform: translateX(-50%); z-index: 4;
          padding: 2px 10px; border-radius: 999px; font-size: 12px; font-weight: 900; letter-spacing: 0.1em;
          background: #241307; color: #ffe391; border: 1px solid var(--gold); display: none;
        }
        .ws-trace-preview.show { display: inline-block; }
        .ws-words-box {
          flex: 1; min-height: 70px; display: flex; flex-direction: column; gap: 6px;
          background: rgba(18,10,6,0.72); border: 1px solid rgba(230,194,108,0.34);
          border-radius: 14px; padding: 8px 10px; overflow: hidden;
        }
        .ws-words-head { display: flex; align-items: center; justify-content: space-between; font-size: 12px; color: var(--gold); font-weight: 800; }
        .ws-words-list { flex: 1; min-height: 0; overflow-y: auto; display: flex; flex-wrap: wrap; align-content: flex-start; gap: 6px; }
        .ws-word-pill {
          display: inline-flex; align-items: center; gap: 5px; padding: 4px 9px; border-radius: 999px;
          background: rgba(255,244,218,0.12); border: 1px solid rgba(230,194,108,0.42);
          color: #fbf3de; font-size: 13px; font-weight: 800; letter-spacing: 0.05em;
        }
        .ws-word-pill.unique { background: rgba(26,76,46,0.78); border-color: rgba(114,224,154,0.58); color: #eafff0; }
        .ws-word-pill.dup { text-decoration: line-through; opacity: 0.62; background: rgba(88,42,24,0.6); border-color: rgba(244,162,97,0.45); }
        .ws-rm-btn {
          border: none; background: transparent; color: rgba(255,230,190,0.65); cursor: pointer;
          font-size: 13px; font-weight: 900; padding: 0 2px; line-height: 1;
        }
        .ws-rm-btn:hover { color: #ff9c87; }
        .ws-toggle-grid-btn {
          border: 1px solid var(--gold-dim); background: rgba(230,194,108,0.12); color: var(--gold);
          border-radius: 999px; padding: 2px 9px; font-size: 11px; font-weight: 800; cursor: pointer;
        }
        .ws-seat-3d-wrap { display: flex; align-items: center; gap: 18px; transform-style: preserve-3d; }
        .ws-seat-tray {
          display: grid; gap: 8px; padding: 12px; border-radius: 16px;
          background: linear-gradient(150deg, #4b2d18, #241308); border: 3px solid var(--gold);
          box-shadow: 0 20px 42px rgba(0,0,0,0.75); transform-style: preserve-3d;
        }
        .ws-seat-tray.g4 { grid-template-columns: repeat(4, 62px); }
        .ws-seat-tray.g5 { grid-template-columns: repeat(5, 50px); gap: 6px; }
        .ws-seat-cube {
          width: 62px; height: 62px; border-radius: 10px;
          background: radial-gradient(circle at 50% 42%, #fffdf6 35%, #e5d2ab 95%);
          border: 1.5px solid #bfa574; border-bottom-width: 5px;
          color: #241307; font-family: Georgia, serif; font-size: 28px; font-weight: 900;
          display: flex; align-items: center; justify-content: center;
          box-shadow: 0 5px 10px rgba(0,0,0,0.48);
        }
        .ws-seat-tray.g5 .ws-seat-cube { width: 50px; height: 50px; font-size: 22px; }
        .ws-seat-hg { display: flex; flex-direction: column; align-items: center; gap: 6px; padding: 10px; border-radius: 14px; background: rgba(24,13,7,0.9); border: 2px solid var(--gold); }
        .ws-seat-hg svg { width: 64px; height: 118px; }
        .ws-sand-stream { stroke: #f5cd6d; stroke-width: 2.6; stroke-linecap: round; stroke-dasharray: 4 4; animation: wsSandFall 280ms linear infinite; }
        .ws-sand-stream.stopped { animation: none; opacity: 0; }
        @keyframes wsSandFall { from { stroke-dashoffset: 8; } to { stroke-dashoffset: 0; } }
        @media (prefers-reduced-motion: reduce) { .ws-sand-stream { animation: none; } }
        .board-pan { position: absolute; top: 0; left: 0; transform-origin: 0 0; will-change: transform; padding: 8px; }
        .mini-board { display: grid; grid-template-columns: repeat(15, 34px); gap: 2px; background: #3b2414; padding: 6px; border-radius: 8px; }
        .msq { width: 34px; height: 34px; border-radius: 4px; font-size: 10px; font-weight: 800; display: flex; align-items: center; justify-content: center; background: #2c4a39; color: rgba(255,255,255,0.62); cursor: pointer; }
        .msq.tw { background: #8f2d29; color: #fff; }
        .msq.dw { background: #a85c48; color: #fff; }
        .msq.tl { background: #255887; color: #fff; }
        .msq.dl { background: #4a7ea3; color: #fff; }
        .msq.placed { position: relative; background: linear-gradient(180deg, rgba(255,244,218,0.22), rgba(120,74,28,0.24)), url("/parlor/assets/textures/maple_wood.png") center/cover; color: #261408; font-size: 16px; }
        .msq-pts { position: absolute; right: 2px; bottom: 1px; font-size: 8px; font-weight: 800; line-height: 1; opacity: 0.72; }
        .msq.placed.last-word { box-shadow: inset 0 0 0 2px rgba(246,212,118,0.85), 0 0 8px rgba(246,212,118,0.45); }
        .msq.placed.last-placed {
          background: linear-gradient(180deg, #fff6d6, #f0c96a 85%, #c79434);
          color: #1c0f04;
          box-shadow: inset 0 0 0 2px #fff7d6, 0 0 12px rgba(246,200,76,0.9), 0 3px 8px rgba(0,0,0,0.5);
          z-index: 2;
        }
        .msq.placed.last-placed.fresh { animation: lcSeatDrop 380ms cubic-bezier(0.22, 1.28, 0.36, 1) both; }
        @keyframes lcSeatDrop {
          0% { transform: scale(1.24); filter: brightness(1.3); opacity: 0.25; }
          100% { transform: scale(1); filter: brightness(1); opacity: 1; }
        }
        .lc-last-strip {
          display: flex; align-items: center; justify-content: space-between; gap: 8px;
          padding: 5px 10px; border-radius: 10px; font-size: 12px;
          background: rgba(34,20,11,0.88); border: 1px solid rgba(230,194,108,0.5);
          color: #fbf3de;
        }
        .lc-last-info { display: flex; flex-wrap: wrap; align-items: center; gap: 6px; min-width: 0; }
        .lc-last-who { color: var(--gold); font-weight: 800; }
        .lc-last-word {
          display: inline-flex; padding: 1px 6px; border-radius: 5px;
          background: linear-gradient(180deg, #fff3c8, #e6be63); color: #241206;
          font-weight: 900; letter-spacing: 0.06em; font-size: 11px;
        }
        .lc-last-pts { color: #7ae59d; font-weight: 900; font-variant-numeric: tabular-nums; }
        .lc-focus-btn {
          flex-shrink: 0; border: 1px solid var(--gold-dim); background: rgba(230,194,108,0.14);
          color: var(--gold); border-radius: 999px; padding: 3px 9px; font-size: 11px; font-weight: 800; cursor: pointer;
        }
        @media (prefers-reduced-motion: reduce) {
          .msq.placed.last-placed.fresh { animation: none; }
        }
        .msq.draft { background: #63d48c; color: #0b2414; font-size: 16px; box-shadow: inset 0 0 0 2px #fff; }
        .zoom-hud { position: absolute; right: 8px; bottom: 8px; z-index: 10; display: flex; gap: 6px; }
        .zoom-btn { width: 36px; height: 36px; border-radius: 10px; border: 1px solid var(--gold); background: rgba(24,14,8,0.86); color: var(--gold); font-size: 16px; font-weight: 800; display: flex; align-items: center; justify-content: center; cursor: pointer; }
        .zoom-btn.fit { width: auto; padding: 0 10px; font-size: 12px; }
        .bottom-dock {
          flex-shrink: 0;
          background: linear-gradient(180deg, rgba(46,26,15,0.95), rgba(22,12,7,0.98)), var(--rail-tex);
          border-top: 2px solid var(--gold-dim);
          padding: 10px 12px calc(12px + env(safe-area-inset-bottom));
          display: flex; flex-direction: column; gap: 9px;
          box-shadow: 0 -8px 24px rgba(0,0,0,0.55);
        }
        .renege-box { display: flex; flex-direction: column; gap: 6px; padding: 8px; border-radius: 10px; background: rgba(48,16,12,0.88); border: 1px solid #f4a261; }
        .mj-btn { background: transparent; border: none; padding: 0; cursor: pointer; transition: transform 0.14s ease, opacity 0.14s ease; }
        .mj-btn img { width: 58px; height: 78px; object-fit: contain; display: block; filter: drop-shadow(0 6px 8px rgba(0,0,0,0.5)); }
        .mj-btn:active, .mj-btn.playable:hover { transform: translateY(-8px) scale(1.05); }
        .mj-btn.dim { opacity: 0.45; pointer-events: none; }
        .dom-rack {
          display: flex; flex-wrap: wrap; justify-content: center; align-items: flex-end;
          gap: 10px; padding: 14px 10px 18px; width: 100%; max-width: 560px; margin: 0 auto;
        }
        .dom-rack-tile {
          width: 62px; height: 118px; border-radius: 10px; padding: 4px;
          background: linear-gradient(160deg, #fffef9 0%, #f5ebd4 58%, #dfceab 100%);
          border: 2px solid #b89e72; border-bottom-width: 7px; border-bottom-color: #8f7549;
          box-shadow: 0 8px 16px rgba(0,0,0,0.48), inset 0 1px 2px rgba(255,255,255,0.92);
          display: grid; grid-template-rows: 1fr 3px 1fr; align-items: stretch;
          cursor: pointer; position: relative;
          transition: transform 0.16s cubic-bezier(0.22, 1, 0.36, 1), box-shadow 0.16s ease, opacity 0.16s ease;
        }
        .dom-rack-tile.playable {
          border-color: #e6bf63;
          box-shadow: 0 8px 18px rgba(0,0,0,0.5), 0 0 14px rgba(230,191,99,0.42), inset 0 1px 2px rgba(255,255,255,0.92);
        }
        .dom-rack-tile.lifted {
          transform: translateY(-16px) scale(1.06);
          border-color: #fff2be;
          box-shadow: 0 18px 28px rgba(0,0,0,0.62), 0 0 22px rgba(246,204,88,0.85);
          z-index: 4;
        }
        .dom-rack-tile.dim { opacity: 0.44; cursor: default; }
        .dom-rack-div {
          background: linear-gradient(90deg, #8b6a38, #4b3316 50%, #8b6a38);
          border-radius: 2px; margin: 0 4px; position: relative;
        }
        .dom-rack-pin {
          position: absolute; left: 50%; top: 50%; width: 8px; height: 8px;
          transform: translate(-50%, -50%); border-radius: 50%;
          background: radial-gradient(circle at 35% 32%, #fff3c2, #cfa042 60%, #7d5717 100%);
        }
        .dom-rack-half {
          display: grid; grid-template-columns: repeat(3, 1fr); grid-template-rows: repeat(3, 1fr);
          place-items: center; padding: 3px;
        }
        .dom-rack-pip {
          width: 9px; height: 9px; border-radius: 50%;
          background: radial-gradient(circle at 35% 35%, #3a2d24 0%, #140f0c 72%, #070504 100%);
        }
        .dom-rack-pip.p6 { background: radial-gradient(circle at 35% 35%, #7c1f1f 0%, #3d0b0b 75%, #1c0404 100%); }
        .dom-rack-pip.p5 { background: radial-gradient(circle at 35% 35%, #1d5742 0%, #0d2f23 75%, #061812 100%); }
        .dom-rack-badge {
          position: absolute; top: -9px; right: -6px;
          padding: 1px 6px; border-radius: 999px;
          background: linear-gradient(180deg, #ffe99d, #d69c2f); color: #221304;
          font-size: 10px; font-weight: 900; border: 1px solid #fff7d6;
          box-shadow: 0 2px 6px rgba(0,0,0,0.45);
        }
        .lc-rack { display: grid; grid-template-columns: repeat(4, minmax(66px, 78px)); gap: 10px; justify-content: center; width: 100%; }
        .tile-btn.wood {
          position: relative; width: 100%; height: 68px; border-radius: 11px; padding: 4px; font-weight: 900;
          display: inline-flex; align-items: center; justify-content: center;
          background: linear-gradient(180deg, rgba(255,244,218,0.22), rgba(120,74,28,0.24)), url("/parlor/assets/textures/maple_wood.png") center/cover;
          border: 2px solid #6b4520; border-bottom-width: 6px; color: #241206; cursor: pointer;
          box-shadow: 0 5px 10px rgba(0,0,0,0.38);
        }
        .tile-btn.wood .tile-ch { font-size: 28px; line-height: 1; }
        .tile-btn.wood .tile-pts { position: absolute; right: 6px; bottom: 4px; font-size: 12px; font-weight: 800; opacity: 0.85; }
        .tile-btn.selected { transform: translateY(-7px) scale(1.04); border-color: #63d48c; box-shadow: 0 0 0 3px rgba(99,212,140,0.55); }
        .actions { display: flex; flex-wrap: wrap; gap: 8px; justify-content: center; }
        .act-btn {
          background: linear-gradient(180deg, #f2d484, #be8e38); color: #1d1407;
          border: 1px solid #fae3a2; border-radius: 999px; padding: 9px 16px; font-weight: 900;
          font-size: 13px; cursor: pointer; min-height: 40px;
          box-shadow: 0 4px 12px rgba(0,0,0,0.42), inset 0 1px 0 rgba(255,250,220,0.45);
        }
        .act-btn:disabled { opacity: 0.42; }
        .act-btn.secondary {
          background: linear-gradient(180deg, rgba(44,28,18,0.88), rgba(22,14,9,0.92));
          color: var(--ink); border: 1px solid var(--gold-dim);
        }
        .seat-grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; max-width: 420px; width: 100%; margin: 0 auto; }
        .seat-slot {
          background: rgba(16,10,7,0.68); border: 2px solid rgba(230,194,108,0.22);
          border-radius: 14px; padding: 12px; color: var(--ink); text-align: left;
          display: flex; flex-direction: column; gap: 4px; cursor: pointer;
        }
        .seat-slot.mine { border-color: var(--gold); background: rgba(230,194,108,0.18); }
        .seat-slot.open { border-style: dashed; border-color: rgba(230,194,108,0.55); }
        .seat-slot.contested { border-color: #f08a4b; background: rgba(240,138,75,0.14); }
        .seat-meta { font-size: 11px; color: var(--gold); font-weight: 700; }

        /* Poker & Blackjack Mobile Controls */
        .casino-hud {
          display: flex; flex-wrap: wrap; gap: 6px; justify-content: center; align-items: center;
        }
        .casino-pill {
          padding: 4px 10px; border-radius: 999px; font-size: 12px; font-weight: 800;
          background: rgba(14,9,6,0.78); border: 1px solid rgba(230,194,108,0.45);
          color: #fbecc6; font-variant-numeric: tabular-nums;
        }
        .casino-pill.gold {
          background: rgba(230,194,108,0.2); border-color: var(--gold); color: #fff2c2;
        }
        .casino-pill.green {
          background: rgba(24,96,50,0.82); border-color: #7ee39f; color: #ebfff1;
        }
        .casino-pill.red {
          background: rgba(112,30,26,0.85); border-color: #ef8b7d; color: #ffded9;
        }
        .comm-preview {
          display: flex; gap: 5px; justify-content: center; align-items: center; flex-wrap: nowrap;
        }
        .comm-mini {
          width: 44px; height: 62px; border-radius: 6px; background: #fbf8ee; color: #19191b;
          border: 1px solid #d5cab0; display: flex; flex-direction: column; align-items: center;
          justify-content: center; font-weight: 900; font-size: 15px; line-height: 1.05;
          box-shadow: 0 4px 10px rgba(0,0,0,0.45);
        }
        .comm-mini.red { color: #b81d24; }
        .comm-mini.empty {
          background: rgba(0,0,0,0.24); border: 1.5px dashed rgba(230,194,108,0.34);
          color: rgba(230,194,108,0.45); font-size: 9px; letter-spacing: 0.06em;
        }
        .comm-mini.back {
          background: repeating-linear-gradient(45deg, #6e1522 0 4px, #8c1e2e 4px 8px);
          border: 1.5px solid #f4dc9e; color: #f4dc9e; font-size: 14px;
        }
        .poker-stage {
          flex: 1; min-height: 0; overflow-y: auto; display: flex; flex-direction: column;
          align-items: center; justify-content: center; gap: 12px; padding: 8px 6px;
        }
        .poker-hole-wrap { display: flex; gap: 12px; justify-content: center; align-items: center; }
        .poker-raise-box {
          display: flex; flex-direction: column; gap: 7px; padding: 8px 10px; border-radius: 12px;
          background: rgba(12,8,5,0.72); border: 1px solid rgba(230,194,108,0.35);
          width: 100%; max-width: 460px; margin: 0 auto;
        }
        .poker-slider-row { display: flex; align-items: center; gap: 10px; }
        .poker-slider { flex: 1; accent-color: var(--gold); height: 24px; }
        .act-btn.danger {
          background: linear-gradient(180deg, #9f2d24, #6c1b15);
          color: #ffece8; border: 1px solid #e6867a;
        }
        .chip-tray {
          display: flex; flex-wrap: wrap; gap: 10px; justify-content: center; align-items: center;
          padding: 6px 0;
        }
        .chip-btn {
          width: 58px; height: 58px; border-radius: 50%; cursor: pointer; font-weight: 900;
          font-size: 13px; color: #fff; border: 3px dashed rgba(255,255,255,0.82);
          box-shadow: 0 5px 12px rgba(0,0,0,0.55), inset 0 0 0 3px rgba(0,0,0,0.22);
          display: grid; place-items: center; transition: transform 100ms ease;
        }
        .chip-btn:active { transform: scale(0.92); }
        .chip-btn:disabled { opacity: 0.35; cursor: not-allowed; }
        .chip-btn.c10 { background: radial-gradient(circle at 35% 35%, #4a9be8, #194c8a); }
        .chip-btn.c25 { background: radial-gradient(circle at 35% 35%, #43b56a, #166234); }
        .chip-btn.c50 { background: radial-gradient(circle at 35% 35%, #e5534b, #8b1c1c); }
        .chip-btn.c100 { background: radial-gradient(circle at 35% 35%, #555964, #14161b); border-color: #f4d683; color: #fbecc6; }
        .bj-bet-readout {
          font-family: Georgia, serif; font-size: 30px; font-weight: 900; color: var(--gold);
          font-variant-numeric: tabular-nums; text-shadow: 0 4px 12px rgba(0,0,0,0.6);
        }
        .bj-hands-wrap {
          display: flex; flex-wrap: wrap; gap: 12px; justify-content: center; align-items: stretch; width: 100%;
        }
        .bj-hand-panel {
          background: rgba(14,9,6,0.72); border: 1.5px solid rgba(230,194,108,0.34);
          border-radius: 16px; padding: 10px 14px; display: flex; flex-direction: column;
          align-items: center; gap: 8px; min-width: 190px;
        }
        .bj-hand-panel.active {
          border-color: var(--gold); box-shadow: 0 0 18px rgba(230,194,108,0.48);
        }
        .bj-card-strip { display: flex; align-items: center; justify-content: center; }
        .bj-card-strip .card-btn { margin-left: -24px; pointer-events: none; }
        .bj-card-strip > :first-child { margin-left: 0; }
      </style>
    </head>
    <body data-theme="#{escape_html(theme)}">
      <header>
        <span class="crest-title" id="game-title">#{escape_html(info.lobby.selected_game.name)}</span>
        <div class="header-right">
          <div class="mode-toggle" id="mode-toggle" style="display:none">
            <button type="button" class="mode-btn active" id="btn-mode-hand" onclick="setMobileMode('hand')">Hand</button>
            <button type="button" class="mode-btn" id="btn-mode-table" onclick="setMobileMode('table')">Table</button>
          </div>
          <span class="badge" id="seat-badge">Connecting…</span>
        </div>
      </header>
      <main id="stage"></main>
      <script>
        const PIN = #{Jason.encode!(pin)};
        const TOKEN = #{Jason.encode!(token)};
        const NAME = #{Jason.encode!(name)};
        const stage = document.getElementById("stage");
        const badge = document.getElementById("seat-badge");
        const titleEl = document.getElementById("game-title");
        const modeToggleEl = document.getElementById("mode-toggle");
        const btnModeHand = document.getElementById("btn-mode-hand");
        const btnModeTable = document.getElementById("btn-mode-table");
        const DEFAULT_TV_CAM = { yaw: 0, tilt: 22, zoom: 1.0 };

        const app = {
          seatNum: null, lobby: null, view: null, toast: null,
          mode: "hand", liftedHandIdx: null, liftedDominoId: null,
          tvCam: { ...DEFAULT_TV_CAM },
          selectedIndices: new Set(), selectedRackIdx: null, draft: [], lcLastSeq: null,
          wsRenderedKey: null, wsShowGrid: true, wsFeedback: null, wsTrace: [], wsWordCount: -1,
          pokerRaiseAmt: null, pokerRaiseKey: null,
          bjBet: null, bjBetHand: null,
          cam: { x: 0, y: 0, scale: 1, initialized: false }
        };

        let ws = null;
        let pingTimer = null;
        function connect() {
          const proto = location.protocol === "https:" ? "wss" : "ws";
          const pinPart = PIN ? `&pin=${encodeURIComponent(PIN)}` : "";
          const url = `${proto}://${location.host}/parlor/ws?role=seat${pinPart}&token=${encodeURIComponent(TOKEN)}&name=${encodeURIComponent(NAME)}`;
          ws = new WebSocket(url);
          window.ParlorSocket = ws;
          ws.onopen = () => {
            if (pingTimer) clearInterval(pingTimer);
            pingTimer = setInterval(() => send({ type: "ping" }), 25000);
          };
          ws.onclose = () => {
            badge.textContent = "Reconnecting…";
            if (pingTimer) { clearInterval(pingTimer); pingTimer = null; }
            setTimeout(connect, 1200);
          };
          ws.onmessage = (ev) => {
            const msg = JSON.parse(ev.data);
            if (msg.type === "welcome") {
              app.seatNum = Array.isArray(msg.player_id) ? msg.player_id[1] : null;
              badge.textContent = app.seatNum ? `${msg.name} · Seat ${app.seatNum}` : `${msg.name} · Watching`;
              app.lobby = msg.lobby;
              syncTheme();
              render();
            } else if (msg.type === "lobby") {
              app.lobby = msg.lobby;
              if (msg.player_id !== undefined) {
                app.seatNum = Array.isArray(msg.player_id) ? msg.player_id[1] : null;
                badge.textContent = app.seatNum ? `${NAME} · Seat ${app.seatNum}` : `${NAME} · Watching`;
              }
              if (app.lobby?.selected_game?.name) titleEl.textContent = app.lobby.selected_game.name;
              syncTheme();
              if (app.lobby?.screen !== "playing" && app.lobby?.screen !== "pause_overlay") {
                app.view = null;
                app.draft = [];
                app.lcLastSeq = null;
                app.wsRenderedKey = null;
                app.wsFeedback = null;
                app.wsTrace = [];
                app.wsWordCount = -1;
                app.pokerRaiseAmt = null;
                app.pokerRaiseKey = null;
                app.bjBet = null;
                app.bjBetHand = null;
                app.liftedHandIdx = null;
                app.mode = "hand";
                app.cam.initialized = false;
              }
              render();
            } else if (msg.type === "camera" && msg.camera) {
              app.tvCam = { ...DEFAULT_TV_CAM, ...msg.camera };
              if (app.mode === "table") {
                if (app.view?.game === "lettercraft" || app.view?.game === "wordshake") applySeatTable3d(false);
                else render();
              }
            } else if (msg.type === "frame") {
              const prevHadDec = Boolean(app.view && app.view.decision);
              const prevPhase = app.view?.phase;
              app.view = msg.view;
              app.selectedIndices.clear();
              app.liftedHandIdx = null;
              if (app.view?.game === "lettercraft" && prevPhase !== app.view.phase) {
                app.cam.initialized = false;
              }
              if (prevHadDec && !app.view?.decision && app.mode === "table" && app.view?.game !== "lettercraft" && app.view?.game !== "wordshake") {
                app.mode = "hand";
                send({ type: "table_camera", op: "reset" });
              }
              const evs = msg.events || [];
              const rej = evs.find((e) => Array.isArray(e) && e[0] === "rejected");
              const acc = evs.find((e) => Array.isArray(e) && e[0] === "word_accepted");
              const rem = evs.find((e) => Array.isArray(e) && e[0] === "word_removed");
              if (app.view?.game === "wordshake") {
                if (acc) app.wsFeedback = { ok: true, text: `✓ ${acc[1]}` };
                else if (rej) app.wsFeedback = { ok: false, text: formatReject(rej[1]) };
                else if (rem) app.wsFeedback = { ok: true, text: `Removed ${rem[1]}` };
                app.toast = null;
              } else {
                app.toast = rej ? ("Move rejected: " + formatReject(rej[1])) : null;
              }
              if (app.view?.game === "lettercraft" && Array.isArray(app.view.draft) && app.view.draft.length === 0) {
                app.draft = [];
              }
              render();
            }
          };
        }
        connect();

        function syncTheme() {
          if (app.lobby?.selected_game?.theme) document.body.dataset.theme = app.lobby.selected_game.theme;
        }

        window.setMobileMode = (nextMode) => {
          if (app.mode === nextMode) return;
          const leavingTable = app.mode === "table" && nextMode === "hand";
          app.mode = nextMode;
          if (app.view?.game === "lettercraft") app.cam.initialized = false;
          if (leavingTable) {
            app.tvCam = { ...DEFAULT_TV_CAM };
            send({ type: "table_camera", op: "reset" });
          }
          render();
        };

        function applySeatTable3d(instant = false) {
          const el = document.getElementById("seat-table-3d");
          const stageEl = document.getElementById("remote-pad");
          if (el && stageEl) {
            const bw = el.offsetWidth || 560;
            const bh = el.offsetHeight || 560;
            const baseScale = Math.max(0.32, Math.min((stageEl.clientWidth - 24) / bw, (stageEl.clientHeight - 24) / bh, 1.0));
            el.classList.toggle("no-anim", instant);
            el.style.transform = `scale(${(baseScale * app.tvCam.zoom).toFixed(4)}) rotateX(${app.tvCam.tilt}deg) rotateZ(${app.tvCam.yaw}deg)`;
          }
          updateRemoteReadout();
        }
        function sendTvCamera(yaw, tilt, zoom, instant = false) {
          app.tvCam.yaw = Math.max(-360, Math.min(360, yaw));
          app.tvCam.tilt = Math.max(0, Math.min(48, tilt));
          app.tvCam.zoom = Math.max(0.72, Math.min(1.85, Number(zoom.toFixed(2))));
          send({ type: "table_camera", op: "update", yaw: app.tvCam.yaw, tilt: app.tvCam.tilt, zoom: app.tvCam.zoom });
          applySeatTable3d(instant);
        }
        window.remoteNudge = (dyaw, dtilt, dzoom) => sendTvCamera(app.tvCam.yaw + dyaw, app.tvCam.tilt + dtilt, app.tvCam.zoom + dzoom, false);
        window.remoteTopDown = () => sendTvCamera(app.tvCam.yaw, 0, Math.max(app.tvCam.zoom, 1.05), false);
        window.remoteReset = () => {
          app.tvCam = { ...DEFAULT_TV_CAM };
          send({ type: "table_camera", op: "reset" });
          applySeatTable3d(false);
        };
        function updateRemoteReadout() {}

        function formatReject(reason) {
          if (Array.isArray(reason) && reason[0] === "unknown_word") return `"${reason[1]}" is not in the dictionary`;
          if (reason === "not_on_board") return "Word cannot be traced on the dice";
          if (reason === "duplicate") return "Already in your word list";
          if (reason === "too_short") return "Word is too short";
          if (reason === "invalid_characters") return "Letters A–Z only";
          return String(reason).replace(/_/g, " ");
        }

        function send(obj) { if (ws && ws.readyState === 1) ws.send(JSON.stringify(obj)); }
        function chooseOption(idx, explicitFlair = null, explicitLabel = null) {
          try { navigator.vibrate && navigator.vibrate(18); } catch (_) {}
          app.liftedHandIdx = null;
          const flair = explicitFlair || app.flairMode || null;
          let label = explicitLabel || null;
          if (!label && flair === "thunder") {
            const opt = app.view?.decision?.options?.[idx];
            if (opt === "tsumo") label = "ツモ!";
            else if (opt === "ron") label = "ロン!";
            else if (Array.isArray(opt) && opt[0] === "riichi") label = "立直!";
            else label = "轟!";
          }
          app.flairMode = null;
          const payload = { type: "decide_option", index: idx, since: app.view?.decision?.since };
          if (flair) payload.flair = flair;
          if (label) payload.flair_label = label;
          send(payload);
        }
        window.toggleFlairMode = (kind) => {
          app.flairMode = app.flairMode === kind ? null : kind;
          try { navigator.vibrate && navigator.vibrate(10); } catch (_) {}
          render();
        };
        window.sendTableFlair = (kind, label = null) => {
          try { navigator.vibrate && navigator.vibrate(kind === "slam" || kind === "thunder" ? 32 : 14); } catch (_) {}
          const payload = { type: "flair", kind };
          if (label) payload.label = label;
          send(payload);
        };
        function renderFlairStrip(game, isMyTurn) {
          const isMj = game === "mahjong";
          const items = isMj
            ? [
                isMyTurn ? `<button type="button" class="act-btn ${app.flairMode === "thunder" ? "" : "secondary"}" style="padding:6px 12px;min-height:32px;font-size:12px" onclick="toggleFlairMode('thunder')">⚡ Thunder</button>` : "",
                isMyTurn ? `<button type="button" class="act-btn ${app.flairMode === "slam" ? "" : "secondary"}" style="padding:6px 12px;min-height:32px;font-size:12px" onclick="toggleFlairMode('slam')">Slam</button>` : "",
                `<button type="button" class="act-btn secondary" style="padding:6px 12px;min-height:32px;font-size:12px" onclick="sendTableFlair('knock')">Tap Table</button>`
              ]
            : [
                isMyTurn ? `<button type="button" class="act-btn ${app.flairMode === "slam" ? "" : "secondary"}" style="padding:6px 12px;min-height:32px;font-size:12px" onclick="toggleFlairMode('slam')">Slam</button>` : "",
                isMyTurn ? `<button type="button" class="act-btn ${app.flairMode === "flourish" ? "" : "secondary"}" style="padding:6px 12px;min-height:32px;font-size:12px" onclick="toggleFlairMode('flourish')">Flourish</button>` : "",
                `<button type="button" class="act-btn secondary" style="padding:6px 12px;min-height:32px;font-size:12px" onclick="sendTableFlair('knock')">Tap Table</button>`
              ];
          return `<div class="actions" style="gap:6px">${items.filter(Boolean).join("")}</div>`;
        }
        window.tapCardInFan = (handIdx, optIdx) => {
          if (optIdx < 0) return;
          if (app.liftedHandIdx === handIdx) {
            chooseOption(optIdx);
          } else {
            app.liftedHandIdx = handIdx;
            try { navigator.vibrate && navigator.vibrate(10); } catch (_) {}
            render();
          }
        };
        window.cancelLift = () => { app.liftedHandIdx = null; render(); };

        function toggleIndex(idx, limit) {
          if (app.selectedIndices.has(idx)) app.selectedIndices.delete(idx);
          else if (app.selectedIndices.size < limit) app.selectedIndices.add(idx);
          render();
        }
        function confirmIndices() {
          send({ type: "decide_hand_indices", indices: Array.from(app.selectedIndices), since: app.view?.decision?.since });
        }

        function escHtml(val) {
          return String(val ?? "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;");
        }
        function coordKey(pair) {
          return Array.isArray(pair) && pair.length === 2 ? `{${pair[0]}, ${pair[1]}}` : null;
        }
        function seatKey(n) { return `seat:${n}`; }
        function zoneKey(kind, n) { return `${kind}:seat:${n}`; }
        function parseSeatNum(val) {
          if (typeof val === "number") return val;
          if (Array.isArray(val) && val[0] === "seat") return Number(val[1]);
          if (typeof val === "string" && val.startsWith("seat:")) return Number(val.slice(5));
          return null;
        }
        function seatName(key) {
          if (key === "team_a") return "Team A";
          if (key === "team_b") return "Team B";
          const n = parseSeatNum(key);
          if (!n) return String(key);
          const r = (app.lobby?.roster || []).find((s) => s.seat === n);
          return r && r.name ? r.name : `Seat ${n}`;
        }

        function renderScoreBar(scores) {
          if (!scores) return "";
          return `<div class="score-bar">${Object.entries(scores).map(([k, val]) => {
            const isMe = parseSeatNum(k) === app.seatNum;
            return `<span class="score-pill ${isMe ? "me" : ""}">${seatName(k)}: ${val}</span>`;
          }).join("")}</div>`;
        }

        const suitGlyph = { spades: "♠", hearts: "♥", diamonds: "♦", clubs: "♣", trump: "★", excuse: "☽", joker: "🃏" };
        const rankText = (r) => ({ jack: "J", knight: "C", queen: "Q", king: "K", ace: "A" }[r] || String(r));
        const sameCard = (a, b) => JSON.stringify(a) === JSON.stringify(b);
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

        function formatDecisionPrompt(kind) {
          const labels = {
            bid: "Place Your Bid",
            koi_koi: "Koi-Koi or Shobu?",
            call_king: "Call a King",
            play_or_pass: "Play a Set or Pass",
            pass_three: "Select 3 Cards to Pass",
            discard_ecart: "Select Cards for the Écart"
          };
          return labels[kind] || "Make Your Move";
        }

        function cardLabel(c) {
          if (c.flower) return `Month ${c.month} (${String(c.flower).charAt(0).toUpperCase() + String(c.flower).slice(1)})`;
          if (c.suit === "excuse") return "EX";
          if (c.suit === "joker") return "JKR";
          return `${rankText(c.rank)}${suitGlyph[c.suit] || ""}`;
        }

        function faceArtKey(c) {
          if (!c) return null;
          if (c.suit === "excuse") return "excuse";
          if (c.suit === "joker") return "joker";
          if (c.suit === "trump" && (c.rank === 1 || c.rank === 21)) return `trump_${c.rank}`;
          if (courtRanks.has(c.rank) && suitedSet.has(c.suit)) return `${c.rank}_${c.suit}`;
          return null;
        }

        function computeFanLayout(total) {
          const avail = Math.max(280, (stage.clientWidth || window.innerWidth) - 36);
          const narrow = window.innerWidth <= 520;
          const cardW = narrow ? 84 : 96;
          const minStride = narrow ? 34 : 44;
          let rows = 1;
          if (total > 1 && cardW + (total - 1) * minStride > avail) rows = 2;
          if (rows === 2) {
            const per2 = Math.ceil(total / 2);
            if (cardW + (per2 - 1) * (minStride - 4) > avail) rows = 3;
          }
          const perRow = Math.ceil(total / rows);
          const stride = perRow <= 1 ? 0 : Math.max(24, Math.min(cardW - 10, Math.floor((avail - cardW) / (perRow - 1))));
          const overlap = stride - cardW;
          return { rows, perRow, overlap };
        }

        function fanStyle(posInRow, rowLen, overlap, lifted, selected) {
          const margin = posInRow === 0 ? 0 : overlap;
          const t = rowLen <= 1 ? 0 : (posInRow / (rowLen - 1)) - 0.5;
          const deg = lifted ? 0 : (t * Math.min(18, rowLen * 1.8)).toFixed(1);
          const archY = lifted ? -26 : (selected ? -18 : Math.round(t * t * 18));
          return `style="margin-left:${margin}px;z-index:${posInRow + 1};transform:translateY(${archY}px) rotate(${deg}deg)"`;
        }

    #{HanafudaArt.js_helpers()}
        function cardButton(c, extraCls, onClick, styleAttr = "", dataAttrs = "") {
          if (c.flower) {
            const artKey = `${c.month}_${c.kind}`;
            const isBright = c.kind === "bright" || c.kind === "bright_rain";
            const body = hanaArtKeys.has(artKey)
              ? `<img class="hana-bright-img" src="/parlor/assets/hanafuda/month_${artKey}.png" alt="${c.label}" />`
              : hanafudaCardSvg(c);
            return `<button class="card-btn hana-art ${isBright ? "bright" : ""} ${extraCls}" ${styleAttr} ${dataAttrs} onclick="${onClick}" title="M${c.month} · ${c.label}">
              ${body}${hanaOverlayHtml(c)}
            </button>`;
          }
          const isRed = c.suit === "hearts" || c.suit === "diamonds";
          const cls = c.suit === "trump" || c.suit === "excuse" ? "trump" : (isRed ? "red" : "");
          const glyph = suitGlyph[c.suit] || "";
          const lbl = cardLabel(c);
          const faceKey = faceArtKey(c);
          if (faceKey) {
            return `<button class="card-btn ${cls} face-art ${extraCls}" ${styleAttr} ${dataAttrs} onclick="${onClick}" title="${lbl}">
              <img class="face-art-img" src="/parlor/assets/cards/${faceKey}.jpg" alt="${lbl}" loading="eager" />
              <span class="card-pip-tl">${lbl}</span>
            </button>`;
          }
          if (c.suit === "trump") {
            return `<button class="card-btn ${cls} ${extraCls}" ${styleAttr} ${dataAttrs} onclick="${onClick}" title="Trump ${c.rank}">
              <span class="card-pip-tl"><span>${c.rank}</span><span>★</span></span>
              <div class="trump-emblem"><div style="font-size:10px;opacity:0.7">ATOUT</div><div class="trump-num">${toRoman(c.rank)}</div><div style="font-size:13px">✦</div></div>
            </button>`;
          }
          const pips = (PIP_POS[c.rank] || [[50, 50, false, true]]).map(([x, y, flip, big]) =>
            `<span class="pip ${flip ? "flip" : ""} ${big ? "big" : ""}" style="left:${x}%;top:${y}%">${glyph}</span>`
          ).join("");
          return `<button class="card-btn ${cls} ${extraCls}" ${styleAttr} ${dataAttrs} onclick="${onClick}" title="${lbl}">
            <span class="card-pip-tl"><span>${rankText(c.rank)}</span><span>${glyph}</span></span>
            <div class="pip-field">${pips}</div>
          </button>`;
        }

        /* Table View Controller Screen (Mobile Table Mode) */
        function renderTableRemote(v, toastHtml) {
          const canControl = Boolean(v.decision) || parseSeatNum(v.turn) === app.seatNum || ["hand_over", "game_over", "redeal", "exhaustive_draw"].includes(v.phase);
          stage.innerHTML = `
            <div class="top-strip">
              ${toastHtml}
              <div class="banner ${canControl ? "callout" : ""}">
                ${canControl ? "Table View — Drag to rotate · Pinch to zoom" : `Waiting on ${v.turn ? seatName(v.turn) : "current player"}`}
              </div>
            </div>
            <div class="table-remote">
              <div class="remote-pad" id="remote-pad">
                <div class="remote-ring">✦</div>
                <div style="font-size:14px;font-weight:800;color:var(--gold)">Drag to Rotate &amp; Tilt the Table</div>
                <div style="font-size:11px;color:var(--muted);opacity:0.8">Return to <strong>Hand</strong> when ready to play</div>
              </div>
              <div class="actions">
                <button class="act-btn secondary" type="button" onclick="remoteNudge(-90, 0, 0)">↺ 90°</button>
                <button class="act-btn secondary" type="button" onclick="remoteNudge(90, 0, 0)">↻ 90°</button>
                <button class="act-btn secondary" type="button" onclick="remoteNudge(0, 0, -0.18)">Zoom −</button>
                <button class="act-btn secondary" type="button" onclick="remoteNudge(0, 0, 0.18)">Zoom +</button>
                <button class="act-btn secondary" type="button" onclick="remoteTopDown()">Top-Down</button>
                <button class="act-btn" type="button" onclick="setMobileMode('hand')">Back to Hand</button>
              </div>
            </div>
          `;
          bindRemoteGestures();
        }

        function bindRemoteGestures() {
          const pad = document.getElementById("remote-pad");
          if (!pad) return;
          const ptrs = new Map();
          let drag = null, pinchStart = 0, zoomStart = 1;
          pad.onpointerdown = (e) => {
            pad.setPointerCapture(e.pointerId);
            pad.classList.add("dragging");
            ptrs.set(e.pointerId, { x: e.clientX, y: e.clientY });
            if (ptrs.size === 1) {
              drag = { x: e.clientX, y: e.clientY, yaw: app.tvCam.yaw, tilt: app.tvCam.tilt };
            } else if (ptrs.size === 2) {
              const [a, b] = Array.from(ptrs.values());
              pinchStart = Math.hypot(b.x - a.x, b.y - a.y) || 1;
              zoomStart = app.tvCam.zoom;
              drag = null;
            }
          };
          pad.onpointermove = (e) => {
            if (!ptrs.has(e.pointerId)) return;
            ptrs.set(e.pointerId, { x: e.clientX, y: e.clientY });
            if (ptrs.size === 1 && drag) {
              const yaw = drag.yaw - (e.clientX - drag.x) * 0.5;
              const tilt = drag.tilt - (e.clientY - drag.y) * 0.25;
              sendTvCamera(yaw, tilt, app.tvCam.zoom, true);
            } else if (ptrs.size === 2 && pinchStart > 0) {
              const [a, b] = Array.from(ptrs.values());
              const dist = Math.hypot(b.x - a.x, b.y - a.y) || 1;
              sendTvCamera(app.tvCam.yaw, app.tvCam.tilt, zoomStart * (dist / pinchStart), true);
            }
          };
          pad.onpointerup = (e) => { ptrs.delete(e.pointerId); if (ptrs.size === 0) { drag = null; pad.classList.remove("dragging"); } };
          pad.onpointercancel = (e) => { ptrs.delete(e.pointerId); if (ptrs.size === 0) { drag = null; pad.classList.remove("dragging"); } };
          pad.onwheel = (e) => {
            e.preventDefault();
            const delta = e.deltaY < 0 ? 0.1 : -0.1;
            sendTvCamera(app.tvCam.yaw, app.tvCam.tilt, app.tvCam.zoom + delta, false);
          };
        }

        /* Lettercraft */
        function applyBoardTransform() {
          const pan = document.getElementById("board-pan");
          if (pan) pan.style.transform = `translate(${app.cam.x}px, ${app.cam.y}px) scale(${app.cam.scale})`;
        }
        function fitBoard(force = false) {
          const vp = document.getElementById("board-vp");
          if (!vp) return;
          if (app.cam.initialized && !force) { applyBoardTransform(); return; }
          const bw = 556, bh = 556;
          app.cam.scale = Math.max(0.36, Math.min((vp.clientWidth - 8) / bw, (vp.clientHeight - 8) / bh, 1.0));
          app.cam.x = (vp.clientWidth - bw * app.cam.scale) / 2;
          app.cam.y = (vp.clientHeight - bh * app.cam.scale) / 2;
          app.cam.initialized = true;
          applyBoardTransform();
        }
        window.zoomBoard = (factor) => {
          const vp = document.getElementById("board-vp");
          if (!vp) return;
          const cx = vp.clientWidth / 2, cy = vp.clientHeight / 2;
          const next = Math.min(2.6, Math.max(0.36, app.cam.scale * factor));
          const ratio = next / app.cam.scale;
          app.cam.x = cx - (cx - app.cam.x) * ratio;
          app.cam.y = cy - (cy - app.cam.y) * ratio;
          app.cam.scale = next;
          applyBoardTransform();
        };
        window.resetBoardZoom = () => fitBoard(true);
        window.focusLastPlay = () => {
          if (app.mode === "table") {
            sendTvCamera(app.tvCam.yaw, 0, Math.max(app.tvCam.zoom, 1.3), false);
            return;
          }
          const vp = document.getElementById("board-vp");
          const lp = app.view?.last_play || (Array.isArray(app.view?.history) && app.view.history[0]) || null;
          const coords = lp && ((lp.word_coords && lp.word_coords.length) ? lp.word_coords : lp.placed);
          if (!vp || !Array.isArray(coords) || !coords.length) return;
          const avgR = coords.reduce((sum, p) => sum + p[0], 0) / coords.length;
          const avgC = coords.reduce((sum, p) => sum + p[1], 0) / coords.length;
          const tileX = 14 + avgC * 36 + 17;
          const tileY = 14 + avgR * 36 + 17;
          const nextScale = Math.max(app.cam.scale, 1.0);
          app.cam.scale = nextScale;
          app.cam.x = vp.clientWidth / 2 - tileX * nextScale;
          app.cam.y = vp.clientHeight / 2 - tileY * nextScale;
          app.cam.initialized = true;
          applyBoardTransform();
        };

        function bindBoardGestures(readOnly = false) {
          const vp = document.getElementById("board-vp");
          if (!vp) return;
          const pointers = new Map();
          let startDist = 0, startScale = 1, startMid = null, startCam = null, dragStart = null, moved = false;
          vp.onpointerdown = (e) => {
            vp.setPointerCapture(e.pointerId);
            pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
            if (pointers.size === 1) { dragStart = { x: e.clientX, y: e.clientY, cx: app.cam.x, cy: app.cam.y }; moved = false; }
            else if (pointers.size === 2) {
              const [a, b] = Array.from(pointers.values());
              startDist = Math.hypot(b.x - a.x, b.y - a.y) || 1; startScale = app.cam.scale;
              const rect = vp.getBoundingClientRect();
              startMid = { x: (a.x + b.x) / 2 - rect.left, y: (a.y + b.y) / 2 - rect.top };
              startCam = { x: app.cam.x, y: app.cam.y }; moved = true;
            }
          };
          vp.onpointermove = (e) => {
            if (!pointers.has(e.pointerId)) return;
            pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
            if (pointers.size === 1 && dragStart) {
              const dx = e.clientX - dragStart.x, dy = e.clientY - dragStart.y;
              if (Math.hypot(dx, dy) > 8) moved = true;
              if (moved) { app.cam.x = dragStart.cx + dx; app.cam.y = dragStart.cy + dy; applyBoardTransform(); }
            } else if (pointers.size === 2 && startMid) {
              const [a, b] = Array.from(pointers.values());
              const dist = Math.hypot(b.x - a.x, b.y - a.y) || 1;
              const rect = vp.getBoundingClientRect();
              const midX = (a.x + b.x) / 2 - rect.left, midY = (a.y + b.y) / 2 - rect.top;
              const next = Math.min(2.6, Math.max(0.36, startScale * (dist / startDist)));
              const ratio = next / startScale;
              app.cam.scale = next;
              app.cam.x = midX - (startMid.x - startCam.x) * ratio;
              app.cam.y = midY - (startMid.y - startCam.y) * ratio;
              applyBoardTransform();
            }
          };
          vp.onpointerup = (e) => {
            const wasTap = !moved && pointers.size === 1;
            pointers.delete(e.pointerId);
            if (pointers.size < 2) startMid = null;
            if (wasTap && !readOnly) {
              const cell = document.elementFromPoint(e.clientX, e.clientY)?.closest?.(".msq");
              if (cell && cell.dataset.r !== undefined) {
                const r = Number(cell.dataset.r), c = Number(cell.dataset.c);
                if (cell.classList.contains("draft")) window.unstage(r, c);
                else if (!cell.classList.contains("placed")) window.stageAt(r, c);
              }
            }
          };
          vp.onpointercancel = (e) => { pointers.delete(e.pointerId); };
          fitBoard(false);
        }

        function scoreValueFor(scores, seatVal) {
          if (!scores) return null;
          if (typeof seatVal === "string" && scores[seatVal] !== undefined) return Number(scores[seatVal]);
          const n = parseSeatNum(seatVal);
          if (n && scores[`seat:${n}`] !== undefined) return Number(scores[`seat:${n}`]);
          return null;
        }

        function lettercraftBannerText(v, myTurn, isTable) {
          if (v.phase === "game_over") {
            if (v.winner) {
              const pts = scoreValueFor(v.scores, v.winner);
              const ptsPart = pts !== null ? ` (${pts} pts)` : "";
              const label = parseSeatNum(v.winner) === app.seatNum ? "You Win" : `${seatName(v.winner)} Wins`;
              return `🏆 MATCH OVER — ${label}${ptsPart}!`;
            }
            if (Array.isArray(v.winners) && v.winners.length > 1) {
              const pts = scoreValueFor(v.scores, v.winners[0]);
              const ptsPart = pts !== null ? ` (${pts} pts)` : "";
              return `🏆 MATCH OVER — Tie: ${v.winners.map((s) => seatName(s)).join(" & ")}${ptsPart}!`;
            }
            return "🏆 MATCH OVER — Game Complete";
          }
          if (isTable) {
            const bagPart = v.bag_count !== undefined ? ` · Bag: ${v.bag_count}` : "";
            return `SHARED BOARD — Turn: ${seatName(v.turn)}${bagPart}`;
          }
          if (myTurn) return "YOUR TURN — Tap tile & board square";
          return `Waiting on ${v.turn ? seatName(v.turn) : "table"}… (draft privately)`;
        }

        function renderLettercraftCells(v, rack, showDraft, isFresh) {
          const board = v.board || {};
          const mults = v.multipliers || {};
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
              const staged = showDraft ? app.draft.find((d) => d.row === r && d.col === c) : null;
              if (placed) {
                const isNew = placedOrder.has(key);
                const isWord = !isNew && wordSet.has(key);
                const cls = isNew ? (isFresh ? "last-placed fresh" : "last-placed") : (isWord ? "last-word" : "");
                const delay = isNew && isFresh ? ` style="animation-delay:${placedOrder.get(key) * 55}ms"` : "";
                const pts = placed.points !== undefined ? `<span class="msq-pts">${placed.points}</span>` : "";
                cells.push(`<div class="msq placed ${cls}"${delay} data-r="${r}" data-c="${c}">${escHtml(placed.letter)}${pts}</div>`);
              } else if (staged) {
                const tile = rack[staged.rack_index];
                cells.push(`<div class="msq draft" data-r="${r}" data-c="${c}">${escHtml(staged.as || tile?.letter || "?")}</div>`);
              } else {
                const m = mults[key] || "";
                cells.push(`<div class="msq ${m}" data-r="${r}" data-c="${c}">${r === 7 && c === 7 ? "★" : m.toUpperCase()}</div>`);
              }
            }
          }
          return cells.join("");
        }

        function renderLettercraftLastStrip(v) {
          const lp = v.last_play || (Array.isArray(v.history) && v.history[0]) || null;
          if (!lp) return "";
          const who = escHtml(seatName(lp.seat));
          if (lp.kind === "pass") {
            return `<div class="lc-last-strip" role="status"><div class="lc-last-info"><span class="lc-last-who">${who}</span><span>passed</span></div></div>`;
          }
          const words = (lp.words || []).map((w) => `<span class="lc-last-word">${escHtml(w)}</span>`).join("");
          const hasCoords = (lp.placed && lp.placed.length) || (lp.word_coords && lp.word_coords.length);
          const focusBtn = hasCoords ? `<button type="button" class="lc-focus-btn" onclick="focusLastPlay()">Locate</button>` : "";
          return `<div class="lc-last-strip" role="status"><div class="lc-last-info"><span class="lc-last-who">${who}</span><span>played</span>${words}<span class="lc-last-pts">+${Number(lp.score || 0)}</span></div>${focusBtn}</div>`;
        }

        function renderLettercraftTable(v, toastHtml) {
          const isOver = v.phase === "game_over";
          const lp = v.last_play || (Array.isArray(v.history) && v.history[0]) || null;
          const lcSeq = lp?.seq ?? null;
          const isFresh = lcSeq !== null && lcSeq !== app.lcLastSeq;
          app.lcLastSeq = lcSeq;
          const cellsHtml = renderLettercraftCells(v, [], false, isFresh);
          const recent = (Array.isArray(v.history) ? v.history.slice(0, 6) : []).map((h, idx) =>
            `<span class="lc-history-pill ${idx === 0 ? "latest" : ""}"><strong>${escHtml(seatName(h.seat))}</strong><span>${escHtml((h.words || []).join(" · "))}</span><span class="lc-last-pts">+${Number(h.score || 0)}</span></span>`
          ).join("");
          const historyBar = recent ? `<div class="lc-history-strip">${recent}</div>` : "";
          const rematchBtn = isOver
            ? `<button class="act-btn" type="button" onclick="send({ type: 'lobby_action', action: 'rematch' })">Play New Match</button>`
            : "";
          stage.innerHTML = `
            <div class="top-strip">
              ${toastHtml}
              <div class="banner ${isOver ? "your-turn" : ""}">${escHtml(lettercraftBannerText(v, false, true))}</div>
              ${renderScoreBar(v.scores)}
              ${renderLettercraftLastStrip(v)}
            </div>
            <div class="lc-table-stage" id="remote-pad">
              <div class="seat-table-3d" id="seat-table-3d"><div class="mini-board">${cellsHtml}</div></div>
            </div>
            <div class="bottom-dock">
              ${historyBar}
              <div class="actions">
                <button class="act-btn secondary" type="button" onclick="remoteNudge(-90, 0, 0)" title="Spin Left">↺ -90°</button>
                <button class="act-btn secondary" type="button" onclick="remoteNudge(90, 0, 0)" title="Spin Right">↻ +90°</button>
                <button class="act-btn secondary" type="button" onclick="remoteNudge(0, 0, -0.18)">Zoom −</button>
                <button class="act-btn secondary" type="button" onclick="remoteNudge(0, 0, 0.18)">Zoom +</button>
                <button class="act-btn secondary" type="button" onclick="remoteTopDown()">Top-Down</button>
                <button class="act-btn secondary" type="button" onclick="remoteReset()">Reset View</button>
                ${rematchBtn}
                <button class="act-btn ${isOver ? "secondary" : ""}" type="button" onclick="setMobileMode('hand')">Back to Hand</button>
              </div>
            </div>
          `;
          bindRemoteGestures();
          applySeatTable3d(true);
        }

        function renderLettercraft(v, toastHtml) {
          const rack = v.zones?.[zoneKey("rack", app.seatNum)]?.items || [];
          const isOver = v.phase === "game_over";
          const myTurn = !isOver && !!v.decision;
          const usedRack = new Set(app.draft.map((d) => d.rack_index));
          const lp = v.last_play || (Array.isArray(v.history) && v.history[0]) || null;
          const lcSeq = lp?.seq ?? null;
          const isFresh = lcSeq !== null && lcSeq !== app.lcLastSeq;
          app.lcLastSeq = lcSeq;
          const cellsHtml = renderLettercraftCells(v, rack, !isOver, isFresh);
          const rackHtml = rack.map((t, idx) => {
            if (usedRack.has(idx)) return "";
            const sel = app.selectedRackIdx === idx ? "selected" : "";
            return `<button class="tile-btn wood ${sel}" onclick="pickRack(${idx})"><span class="tile-ch">${t.letter === "blank" ? "★" : t.letter}</span><span class="tile-pts">${t.points}</span></button>`;
          }).join("");
          const bottomHtml = isOver
            ? `<div class="bottom-dock"><div class="actions"><button class="act-btn" type="button" onclick="send({ type: 'lobby_action', action: 'rematch' })">Play New Match</button></div></div>`
            : `<div class="bottom-dock">
                <div class="lc-rack">${rackHtml}</div>
                <div class="actions">
                  <button class="act-btn" onclick="commitDraft()" ${myTurn && app.draft.length ? "" : "disabled"}>Commit Word</button>
                  <button class="act-btn secondary" onclick="clearDraft()">Clear</button>
                  <button class="act-btn secondary" onclick="passWord()" ${myTurn ? "" : "disabled"}>Pass</button>
                </div>
              </div>`;
          stage.innerHTML = `
            <div class="top-strip">
              ${toastHtml}
              <div class="banner ${myTurn || isOver ? "your-turn" : ""}">${escHtml(lettercraftBannerText(v, myTurn, false))}</div>
              ${renderScoreBar(v.scores)}
              ${renderLettercraftLastStrip(v)}
            </div>
            <div class="board-viewport ${isOver ? "table-full" : ""}" id="board-vp">
              <div class="board-pan" id="board-pan"><div class="mini-board">${cellsHtml}</div></div>
              <div class="zoom-hud">
                <button class="zoom-btn" type="button" onclick="zoomBoard(1.25)">+</button>
                <button class="zoom-btn" type="button" onclick="zoomBoard(0.8)">−</button>
                <button class="zoom-btn fit" type="button" onclick="resetBoardZoom()">Fit</button>
              </div>
            </div>
            ${bottomHtml}
          `;
          bindBoardGestures(isOver);
        }
        window.pickRack = (idx) => { app.selectedRackIdx = app.selectedRackIdx === idx ? null : idx; render(); };
        window.stageAt = (r, c) => {
          if (app.selectedRackIdx === null) return;
          const rack = app.view?.zones?.[zoneKey("rack", app.seatNum)]?.items || [];
          const tile = rack[app.selectedRackIdx];
          let asLetter = undefined;
          if (tile && tile.letter === "blank") asLetter = (prompt("Choose letter for blank tile (A-Z):", "E") || "E").trim().toUpperCase().slice(0, 1);
          app.draft.push({ row: r, col: c, rack_index: app.selectedRackIdx, as: asLetter });
          app.selectedRackIdx = null;
          send({ type: "lettercraft", op: "draft", placements: app.draft });
          render();
        };
        window.unstage = (r, c) => { app.draft = app.draft.filter((d) => !(d.row === r && d.col === c)); send({ type: "lettercraft", op: "draft", placements: app.draft }); render(); };
        window.clearDraft = () => { app.draft = []; send({ type: "lettercraft", op: "clear" }); render(); };
        window.commitDraft = () => { send({ type: "lettercraft", op: "commit", since: app.view?.decision?.since }); };
        window.passWord = () => { send({ type: "lettercraft", op: "pass", since: app.view?.decision?.since }); };

        /* Wordshake (Boggle-style Word Hunt) */
        function wsFormatClock(ms) {
          const secs = Math.max(0, Math.ceil((Number(ms) || 0) / 1000));
          const m = Math.floor(secs / 60);
          const s = secs % 60;
          return `${m}:${String(s).padStart(2, "0")}`;
        }

        function wsHourglassPaths(frac) {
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

        function wsMyWordPillsHtml(v) {
          const words = v.my_words || [];
          if (!words.length) return `<span style="font-size:12px;color:var(--muted)">Type, write with pen, or trace dice to add words…</span>`;
          return words.map((w) => {
            const word = escHtml(w.word);
            return `<span class="ws-word-pill">${word}<button type="button" class="ws-rm-btn" title="Remove" onclick="wsRemoveWord('${word}')">×</button></span>`;
          }).join("");
        }

        function wsRenderTraceVisual(syncInput = true) {
          const wrap = document.getElementById("ws-trace-wrap");
          const svg = document.getElementById("ws-trace-svg");
          const preview = document.getElementById("ws-trace-preview");
          const letters = app.wsTrace.map((cell) => cell.face);
          const word = letters.join("").toUpperCase();
          if (wrap) {
            wrap.querySelectorAll(".ws-trace-die.active").forEach((el) => {
              el.classList.remove("active");
              const badge = el.querySelector(".ws-trace-step");
              if (badge) badge.textContent = "";
            });
            const pts = [];
            const wrapRect = wrap.getBoundingClientRect();
            app.wsTrace.forEach((cell, idx) => {
              const el = wrap.querySelector(`.ws-trace-die[data-r="${cell.r}"][data-c="${cell.c}"]`);
              if (el) {
                el.classList.add("active");
                const badge = el.querySelector(".ws-trace-step");
                if (badge) badge.textContent = String(idx + 1);
                const rect = el.getBoundingClientRect();
                pts.push(`${(rect.left + rect.width / 2 - wrapRect.left).toFixed(1)},${(rect.top + rect.height / 2 - wrapRect.top).toFixed(1)}`);
              }
            });
            if (svg) {
              svg.innerHTML = pts.length > 1
                ? `<polyline points="${pts.join(" ")}" fill="none" stroke="rgba(255,227,145,0.9)" stroke-width="5" stroke-linecap="round" stroke-linejoin="round" />`
                : "";
            }
          }
          if (preview) {
            preview.textContent = word;
            preview.classList.toggle("show", word.length > 0);
          }
          if (syncInput) {
            const input = document.getElementById("ws-word-input");
            if (input) input.value = word;
          }
        }

        window.wsClearTrace = () => {
          app.wsTrace = [];
          wsRenderTraceVisual(true);
        };

        window.wsOnInput = () => {
          if (app.wsTrace.length > 0) {
            app.wsTrace = [];
            wsRenderTraceVisual(false);
          }
        };

        window.wsSubmitInput = (ev) => {
          if (ev) ev.preventDefault();
          const input = document.getElementById("ws-word-input");
          const typed = input ? input.value.trim() : "";
          const traced = app.wsTrace.map((p) => p.face).join("");
          const word = (typed || traced).trim().toUpperCase();
          if (!word) return;
          send({ type: "wordshake", op: "submit", word });
          app.wsTrace = [];
          wsRenderTraceVisual(true);
          if (input) {
            input.value = "";
            if (typed && !traced) input.focus();
          }
        };

        window.wsRemoveWord = (word) => {
          send({ type: "wordshake", op: "remove", word });
        };

        window.wsToggleGrid = () => {
          app.wsShowGrid = !app.wsShowGrid;
          app.wsRenderedKey = null;
          render();
        };

        function bindWordshakeTrace() {
          const wrap = document.getElementById("ws-trace-wrap");
          if (!wrap) return;
          let tracing = false;
          let dragged = false;
          let downHit = null;
          let dragStarted = false;

          const sameCell = (a, b) => a && b && a.r === b.r && a.c === b.c;
          const isAdjacent = (a, b) => Math.abs(a.r - b.r) <= 1 && Math.abs(a.c - b.c) <= 1;

          const dieFromPoint = (x, y) => {
            const el = document.elementFromPoint(x, y)?.closest?.(".ws-trace-die");
            if (!el || el.dataset.r === undefined) return null;
            return { r: Number(el.dataset.r), c: Number(el.dataset.c), face: el.dataset.face || "" };
          };

          const extendDrag = (hit) => {
            if (!hit) return;
            const len = app.wsTrace.length;
            if (len === 0) {
              app.wsTrace.push(hit);
              wsRenderTraceVisual(true);
              return;
            }
            const last = app.wsTrace[len - 1];
            if (sameCell(last, hit)) return;
            if (len >= 2 && sameCell(app.wsTrace[len - 2], hit)) {
              app.wsTrace.pop();
              wsRenderTraceVisual(true);
              return;
            }
            const seen = app.wsTrace.some((p) => sameCell(p, hit));
            if (isAdjacent(last, hit) && !seen) {
              app.wsTrace.push(hit);
              wsRenderTraceVisual(true);
            }
          };

          const applyTap = (hit) => {
            const len = app.wsTrace.length;
            if (len === 0) {
              app.wsTrace = [hit];
            } else {
              const idx = app.wsTrace.findIndex((p) => sameCell(p, hit));
              if (idx === len - 1) {
                app.wsTrace.pop();
              } else if (idx >= 0) {
                app.wsTrace = app.wsTrace.slice(0, idx + 1);
              } else if (isAdjacent(app.wsTrace[len - 1], hit)) {
                app.wsTrace.push(hit);
              } else {
                app.wsTrace = [hit];
              }
            }
            wsRenderTraceVisual(true);
          };

          wrap.onpointerdown = (e) => {
            const hit = dieFromPoint(e.clientX, e.clientY);
            if (!hit) return;
            wrap.setPointerCapture(e.pointerId);
            tracing = true;
            dragged = false;
            dragStarted = false;
            downHit = hit;
          };
          wrap.onpointermove = (e) => {
            if (!tracing || !downHit) return;
            const hit = dieFromPoint(e.clientX, e.clientY);
            if (!hit) return;
            if (!dragStarted) {
              if (sameCell(hit, downHit)) return;
              dragStarted = true;
              dragged = true;
              const len = app.wsTrace.length;
              const last = len > 0 ? app.wsTrace[len - 1] : null;
              const seenDown = app.wsTrace.some((p) => sameCell(p, downHit));
              if (sameCell(last, downHit)) {
                extendDrag(hit);
              } else if (last && isAdjacent(last, downHit) && !seenDown) {
                app.wsTrace.push(downHit);
                extendDrag(hit);
              } else {
                app.wsTrace = [downHit];
                extendDrag(hit);
              }
              return;
            }
            extendDrag(hit);
          };
          const finishTrace = () => {
            if (!tracing) return;
            const wasDrag = dragged;
            const tapped = downHit;
            tracing = false;
            dragged = false;
            dragStarted = false;
            downHit = null;
            if (!wasDrag && tapped) {
              applyTap(tapped);
              return;
            }
            const word = app.wsTrace.map((p) => p.face).join("").toUpperCase();
            if (word.length >= (app.view?.min_length || 3)) {
              send({ type: "wordshake", op: "submit", word });
              app.wsTrace = [];
              wsRenderTraceVisual(true);
            } else {
              wsRenderTraceVisual(true);
            }
          };
          wrap.onpointerup = finishTrace;
          wrap.onpointercancel = finishTrace;
          wsRenderTraceVisual(false);
        }

        function patchWordshakeSeat(v) {
          if (!v) return;
          const total = Math.max(1, Number(v.total_ms) || 180000);
          const rem = Math.max(0, Number(v.remaining_ms) || 0);
          const frac = Math.max(0, Math.min(1, rem / total));
          const urgent = rem > 0 && rem <= 15000;
          const clock = rem === 0 ? "TIME!" : wsFormatClock(rem);
          const clockEl = document.getElementById("ws-seat-clock");
          const fillEl = document.getElementById("ws-timer-fill");
          if (clockEl) { clockEl.textContent = clock; clockEl.classList.toggle("urgent", urgent); }
          if (fillEl) { fillEl.style.width = `${(frac * 100).toFixed(1)}%`; fillEl.classList.toggle("urgent", urgent); }
          const fbEl = document.getElementById("ws-seat-feedback");
          if (fbEl) {
            if (app.wsFeedback) {
              fbEl.textContent = app.wsFeedback.text;
              fbEl.className = `ws-feedback ${app.wsFeedback.ok ? "ok" : "err"}`;
            } else {
              fbEl.textContent = `Find ${v.min_length || 3}+ letter words before time runs out`;
              fbEl.className = "ws-feedback idle";
            }
          }
          const myCount = (v.my_words || []).length;
          if (myCount !== app.wsWordCount) {
            app.wsWordCount = myCount;
            const countEl = document.getElementById("ws-my-words-count");
            const listEl = document.getElementById("ws-my-words-list");
            if (countEl) countEl.textContent = `Your Words (${myCount})`;
            if (listEl) listEl.innerHTML = wsMyWordPillsHtml(v);
          }
          const hgTop = document.getElementById("ws-seat-sand-top");
          const hgBot = document.getElementById("ws-seat-sand-bottom");
          const hgStream = document.getElementById("ws-seat-sand-stream");
          const hgReadout = document.getElementById("ws-seat-hg-clock");
          if (hgTop || hgBot) {
            const { topPath, botPath, flowing } = wsHourglassPaths(frac);
            if (hgTop) hgTop.setAttribute("d", topPath);
            if (hgBot) hgBot.setAttribute("d", botPath);
            if (hgStream) {
              hgStream.classList.toggle("stopped", !flowing);
              hgStream.style.opacity = flowing ? "1" : "0";
            }
            if (hgReadout) hgReadout.textContent = clock;
          }
        }

        function renderWordshakeHand(v) {
          const isOver = v.phase === "round_over";
          const total = Math.max(1, Number(v.total_ms) || 180000);
          const rem = Math.max(0, Number(v.remaining_ms) || 0);
          const frac = Math.max(0, Math.min(1, rem / total));
          const urgent = rem > 0 && rem <= 15000 ? "urgent" : "";
          const clock = rem === 0 ? "TIME!" : wsFormatClock(rem);
          const size = v.grid_size || 4;

          if (isOver) {
            const mySeatKey = app.seatNum ? `seat:${app.seatNum}` : null;
            const mySummary = (mySeatKey && v.comparison?.by_seat?.[mySeatKey]) || null;
            const summary = mySummary || { words: [], round_score: 0, unique_count: 0, duplicate_count: 0 };
            let winnerBanner = `Round ${v.round_number || 1} Complete`;
            if (v.winner) {
              const winKey = seatKey(parseSeatNum(v.winner));
              const winPts = Number(v.scores?.[winKey] ?? 0);
              winnerBanner = parseSeatNum(v.winner) === app.seatNum
                ? `🏆 You Lead (${winPts} pts)!`
                : `🏆 ${seatName(v.winner)} Leads (${winPts} pts)`;
            } else if (Array.isArray(v.winners) && v.winners.length > 1) {
              const tieKey = seatKey(parseSeatNum(v.winners[0]));
              const tiePts = Number(v.scores?.[tieKey] ?? 0);
              winnerBanner = tiePts > 0
                ? `🏆 Tied at ${tiePts} pts: ${v.winners.map((s) => seatName(s)).join(" & ")}`
                : `Round ${v.round_number || 1} Complete · No words scored`;
            }
            const myRoundPart = mySummary ? ` · You: +${summary.round_score} pts` : "";
            const wordPills = (summary.words || []).map((w) =>
              `<span class="ws-word-pill ${w.unique ? "unique" : "dup"}">${escHtml(w.word)} <small>${w.unique ? `+${w.points}` : "0"}</small></span>`
            ).join("") || `<span style="font-size:12px;color:var(--muted)">No words submitted this round.</span>`;
            stage.innerHTML = `
              <div class="top-strip" id="ws-seat-root">
                <div class="banner callout">${escHtml(winnerBanner)}${escHtml(myRoundPart)}</div>
                ${renderScoreBar(v.scores)}
              </div>
              <div class="ws-hand-body">
                <div class="ws-words-box">
                  <div class="ws-words-head">
                    <span>Your Round ${v.round_number || 1} List (${summary.unique_count} unique · ${summary.duplicate_count} crossed)</span>
                    <span style="font-size:11px;color:var(--muted)">Compare all lists on TV</span>
                  </div>
                  <div class="ws-words-list">${wordPills}</div>
                </div>
              </div>
              <div class="bottom-dock">
                <div class="actions">
                  <button class="act-btn" type="button" onclick="send({ type: 'wordshake', op: 'next_round' })">Next Shake</button>
                  <button class="act-btn secondary" type="button" onclick="send({ type: 'lobby_action', action: 'rematch' })">New Match</button>
                </div>
              </div>
            `;
            return;
          }

          const diceHtml = (v.board || []).map((die) => {
            const face = String(die.face || "");
            const isQu = face.toUpperCase() === "QU" ? "qu" : "";
            return `<div class="ws-trace-die ${isQu}" data-r="${die.row}" data-c="${die.col}" data-face="${escHtml(face)}"><span style="display:inline-block;transform:rotate(${die.rot || 0}deg)">${escHtml(face)}</span><span class="ws-trace-step"></span></div>`;
          }).join("");

          const gridBlock = app.wsShowGrid
            ? `<div class="ws-trace-wrap" id="ws-trace-wrap">
                <div class="ws-trace-preview" id="ws-trace-preview"></div>
                <div class="ws-trace-grid g${size}">${diceHtml}</div>
                <svg class="ws-trace-svg" id="ws-trace-svg"></svg>
              </div>`
            : "";

          app.wsWordCount = (v.my_words || []).length;
          stage.innerHTML = `
            <div class="top-strip" id="ws-seat-root">
              <div class="ws-timer-bar-wrap">
                <div class="ws-timer-track"><div class="ws-timer-fill ${urgent}" id="ws-timer-fill" style="width:${(frac * 100).toFixed(1)}%"></div></div>
                <span class="ws-seat-clock ${urgent}" id="ws-seat-clock">${clock}</span>
              </div>
              ${renderScoreBar(v.scores)}
              <div class="ws-feedback idle" id="ws-seat-feedback">Find ${v.min_length || 3}+ letter words before time runs out</div>
            </div>
            <div class="ws-hand-body">
              <form class="ws-entry-row" onsubmit="wsSubmitInput(event)">
                <input id="ws-word-input" class="ws-word-input" type="text" inputmode="text" autocapitalize="characters" autocomplete="off" autocorrect="off" spellcheck="false" oninput="wsOnInput()" placeholder="Trace dice, tap letters, or type…" />
                <button class="act-btn" type="submit">Submit</button>
                <button class="act-btn secondary" type="button" onclick="wsClearTrace()">Clear</button>
              </form>
              ${gridBlock}
              <div class="ws-words-box">
                <div class="ws-words-head">
                  <span id="ws-my-words-count">Your Words (${app.wsWordCount})</span>
                  <button type="button" class="ws-toggle-grid-btn" onclick="wsToggleGrid()">${app.wsShowGrid ? "Hide Dice" : "Show Dice"}</button>
                </div>
                <div class="ws-words-list" id="ws-my-words-list">${wsMyWordPillsHtml(v)}</div>
              </div>
            </div>
          `;
          patchWordshakeSeat(v);
          if (app.wsShowGrid) bindWordshakeTrace();
        }

        function renderWordshakeTable(v) {
          const isOver = v.phase === "round_over";
          const size = v.grid_size || 4;
          const total = Math.max(1, Number(v.total_ms) || 180000);
          const rem = Math.max(0, Number(v.remaining_ms) || 0);
          const frac = rem / total;
          const { topPath, botPath, flowing } = wsHourglassPaths(frac);
          const clock = rem === 0 ? "TIME!" : wsFormatClock(rem);
          const cubesHtml = (v.board || []).map((die) =>
            `<div class="ws-seat-cube"><span style="display:inline-block;transform:rotate(${die.rot || 0}deg)">${escHtml(die.face)}</span></div>`
          ).join("");
          const nextBtn = isOver
            ? `<button class="act-btn" type="button" onclick="send({ type: 'wordshake', op: 'next_round' })">Next Shake</button>`
            : "";
          stage.innerHTML = `
            <div class="top-strip" id="ws-seat-root">
              <div class="banner ${isOver ? "callout" : ""}">Wordshake · Round ${v.round_number || 1} · ${clock}</div>
              ${renderScoreBar(v.scores)}
            </div>
            <div class="lc-table-stage" id="remote-pad">
              <div class="seat-table-3d" id="seat-table-3d">
                <div class="ws-seat-3d-wrap">
                  <div class="ws-seat-tray g${size}">${cubesHtml}</div>
                  <div class="ws-seat-hg">
                    <svg viewBox="0 0 84 156" aria-label="Sand egg timer">
                      <defs>
                        <clipPath id="wsSeatUpper"><path d="M 8 8 L 76 8 C 76 44 52 64 45 76 L 39 76 C 32 64 8 44 8 8 Z" /></clipPath>
                        <clipPath id="wsSeatLower"><path d="M 39 80 L 45 80 C 52 92 76 112 76 148 L 8 148 C 8 112 32 92 39 80 Z" /></clipPath>
                      </defs>
                      <path d="M 8 8 L 76 8 C 76 44 52 64 45 78 C 52 92 76 112 76 148 L 8 148 C 8 112 32 92 39 78 C 32 64 8 44 8 8 Z" fill="rgba(255,255,255,0.12)" stroke="rgba(255,244,218,0.55)" stroke-width="2" />
                      <g clip-path="url(#wsSeatUpper)"><path id="ws-seat-sand-top" d="${topPath}" fill="#efc052" /></g>
                      <line id="ws-seat-sand-stream" class="ws-sand-stream ${flowing ? "" : "stopped"}" x1="42" y1="76" x2="42" y2="146" style="opacity:${flowing ? 1 : 0}" />
                      <g clip-path="url(#wsSeatLower)"><path id="ws-seat-sand-bottom" d="${botPath}" fill="#efc052" /></g>
                    </svg>
                    <strong id="ws-seat-hg-clock" style="color:var(--gold);font-size:14px;font-variant-numeric:tabular-nums">${clock}</strong>
                  </div>
                </div>
              </div>
            </div>
            <div class="bottom-dock">
              <div class="actions">
                <button class="act-btn secondary" type="button" onclick="remoteNudge(-90, 0, 0)">↺ -90°</button>
                <button class="act-btn secondary" type="button" onclick="remoteNudge(90, 0, 0)">↻ +90°</button>
                <button class="act-btn secondary" type="button" onclick="remoteNudge(0, 0, -0.18)">Zoom −</button>
                <button class="act-btn secondary" type="button" onclick="remoteNudge(0, 0, 0.18)">Zoom +</button>
                <button class="act-btn secondary" type="button" onclick="remoteTopDown()">Top-Down</button>
                <button class="act-btn secondary" type="button" onclick="remoteReset()">Reset View</button>
                ${nextBtn}
                <button class="act-btn ${isOver ? "secondary" : ""}" type="button" onclick="setMobileMode('hand')">Back to Hand</button>
              </div>
            </div>
          `;
          bindRemoteGestures();
          applySeatTable3d(true);
        }

        /* Mahjong */
        const windKanji = { east: "東", south: "南", west: "西", north: "北" };
        function renderMahjong(v, toastHtml) {
          const hand = v.zones?.[zoneKey("hand", app.seatNum)]?.items || [];
          const flowers = v.zones?.[zoneKey("flowers", app.seatNum)]?.items || [];
          const dec = v.decision;
          const opts = Array.isArray(dec?.options) ? dec.options : [];
          const isChinese = v.ruleset === "chinese";
          const wind = windKanji[v.seat_wind] || "";
          const claimLabel = (o) => isChinese ? ({ ron: "HU!", pon: "PUNG", chi: "CHOW", pass: "PASS" }[o] || String(o).toUpperCase()) : String(o).toUpperCase();
          const claimBar = dec?.kind === "claim" ? `<div class="actions">${opts.map((o, i) => `<button class="act-btn ${o === "pass" ? "secondary" : ""}" onclick="chooseOption(${i})">${claimLabel(o)}</button>`).join("")}</div>` : "";
          const tsumoIdx = dec?.kind === "discard" ? opts.findIndex((o) => o === "tsumo") : -1;
          const tsumoBtn = tsumoIdx >= 0 ? `<button class="act-btn" onclick="chooseOption(${tsumoIdx})">${isChinese ? "HU! (ZIMO)" : "TSUMO!"}</button>` : "";
          const riichiOpts = dec?.kind === "discard" ? opts.map((o, i) => ({ o, i })).filter(({ o }) => Array.isArray(o) && o[0] === "riichi") : [];
          if (!riichiOpts.length) app.riichiArmed = false;
          const riichiBtn = riichiOpts.length ? `<button class="act-btn ${app.riichiArmed ? "" : "secondary"}" onclick="toggleRiichi()">${app.riichiArmed ? "RIICHI ARMED — Pick Tile" : "Declare Riichi (1,000)"}</button>` : "";
          const tiles = hand.map((t) => {
            let idx = -1;
            if (dec?.kind === "discard") {
              idx = app.riichiArmed ? (riichiOpts.find(({ o }) => sameCard(o[1], t))?.i ?? -1) : opts.findIndex((o) => sameCard(o, t));
            }
            const name = `${t.suit}_${t.value}`;
            return `<button class="mj-btn ${idx >= 0 ? "playable" : "dim"}" onclick="${idx >= 0 ? `chooseOption(${idx})` : ""}"><img src="/parlor/assets/mahjong/${name}.png" alt="${name}" /></button>`;
          }).join("");
          const flowersHtml = flowers.length ? `<div class="score-bar">${flowers.map((f) => `<span class="score-pill me">${f.label || f.value}</span>`).join("")}</div>` : "";
          const actionRow = (tsumoBtn || riichiBtn) ? `<div class="actions">${tsumoBtn}${riichiBtn}</div>` : "";
          const flairRow = v.phase !== "hand_over" ? renderFlairStrip("mahjong", Boolean(dec)) : "";
          const decPrompt = dec
            ? (app.riichiArmed
                ? "Pick a tile to declare Riichi"
                : (dec.kind === "claim" ? "Claim Discarded Tile?" : "Your Turn — Discard a Tile"))
            : (v.phase === "hand_over" ? "Hand Complete" : "Waiting for other players…");
          stage.innerHTML = `
            <div class="top-strip">
              ${toastHtml}
              <div class="banner ${dec ? "your-turn" : ""}">${wind ? wind + " · " : ""}${decPrompt}</div>
              ${renderScoreBar(v.scores)}
              ${flowersHtml}
            </div>
            <div class="middle-scroll"><div class="hand">${tiles}</div></div>
            ${(claimBar || actionRow || flairRow) ? `<div class="bottom-dock">${claimBar}${actionRow}${flairRow}</div>` : ""}
          `;
        }
        window.toggleRiichi = () => { app.riichiArmed = !app.riichiArmed; render(); };

        /* Dominoes (Ivory Tile Rack + Tap-to-Lift) */
        const DOMINO_PIPS = {
          0: [], 1: [4], 2: [2, 6], 3: [2, 4, 6],
          4: [0, 2, 6, 8], 5: [0, 2, 4, 6, 8], 6: [0, 2, 3, 5, 6, 8]
        };

        function dominoRackHalf(pip) {
          const v = Number(pip) || 0;
          const on = new Set(DOMINO_PIPS[v] || []);
          const pipCls = v === 6 ? "p6" : (v === 5 ? "p5" : "");
          let cells = "";
          for (let i = 0; i < 9; i++) {
            cells += on.has(i) ? `<span class="dom-rack-pip ${pipCls}"></span>` : `<span></span>`;
          }
          return `<div class="dom-rack-half">${cells}</div>`;
        }

        function previewDominoFives(v, tile, side) {
          if (v.variant !== "all_fives") return 0;
          const chain = Array.isArray(v.chain) ? v.chain : [];
          let next = [];
          if (!chain.length) {
            next = [{ a: tile.left, b: tile.right, dbl: Boolean(tile["double?"]) }];
          } else if (side === "left") {
            const target = chain[0].a;
            const a = tile.right === target ? tile.left : tile.right;
            const b = tile.right === target ? tile.right : tile.left;
            next = [{ a, b, dbl: Boolean(tile["double?"]) }, ...chain.map((c) => ({ a: c.a, b: c.b, dbl: Boolean(c["double?"]) }))];
          } else {
            const target = chain[chain.length - 1].b;
            const a = tile.left === target ? tile.left : tile.right;
            const b = tile.left === target ? tile.right : tile.left;
            next = [...chain.map((c) => ({ a: c.a, b: c.b, dbl: Boolean(c["double?"]) })), { a, b, dbl: Boolean(tile["double?"]) }];
          }
          const sum = next.length === 1
            ? next[0].a + next[0].b
            : (next[0].dbl ? next[0].a * 2 : next[0].a) + (next[next.length - 1].dbl ? next[next.length - 1].b * 2 : next[next.length - 1].b);
          return sum > 0 && sum % 5 === 0 ? sum : 0;
        }

        function renderDominoes(v, toastHtml) {
          const hand = v.zones?.[zoneKey("hand", app.seatNum)]?.items || [];
          const dec = v.decision;
          const opts = Array.isArray(dec?.options) ? dec.options : [];
          const isOver = v.phase === "hand_over" || v.phase === "game_over";
          const drawIdx = opts.findIndex((o) => o && o.op === "draw");
          const passIdx = opts.findIndex((o) => o && o.op === "pass");
          const playOpts = opts.map((o, idx) => ({ o, idx })).filter(({ o }) => o && o.op === "play" && o.tile);

          if (!playOpts.some(({ o }) => o.tile.id === app.liftedDominoId)) {
            app.liftedDominoId = null;
          }

          let bannerText = `Waiting on ${v.turn ? seatName(v.turn) : "table"}…`;
          if (v.phase === "game_over") {
            bannerText = `🏆 ${v.winner ? seatName(v.winner) + " Wins the Match!" : "Match Complete"}`;
          } else if (v.phase === "hand_over" && v.round_result) {
            const rr = v.round_result;
            if (rr.kind === "domino" && rr.winner) bannerText = `${seatName(rr.winner)} Dominoes! +${rr.points} pts`;
            else if (rr.kind === "blocked" && rr.winner) bannerText = `Board Blocked — ${seatName(rr.winner)} +${rr.points} pts`;
            else bannerText = "Board Blocked — Tie (0 pts)";
          } else if (dec) {
            if (drawIdx >= 0) bannerText = "No Match — Draw from Boneyard";
            else if (passIdx >= 0) bannerText = "No Match — Pass Turn";
            else if (!v.chain || !v.chain.length) bannerText = "Your Lead — Tap a Bone to Play";
            else bannerText = `Your Turn — Match ${v.left_end} or ${v.right_end}`;
          }

          const hudPills = [];
          if (Array.isArray(v.chain) && v.chain.length) {
            hudPills.push(`<span class="score-pill me">Ends: ${v.left_end} · ${v.right_end}</span>`);
            if (v.variant === "all_fives") {
              hudPills.push(`<span class="score-pill">Open Sum: ${v.open_sum ?? 0}</span>`);
            }
          }
          if (v.variant !== "block") {
            hudPills.push(`<span class="score-pill">Boneyard: ${v.boneyard_count ?? 0}</span>`);
          }
          hudPills.push(`<span class="score-pill">Hand ${v.hand_number || 1} · Goal ${v.target_score || 100}</span>`);

          const rackHtml = hand.map((tile) => {
            const matches = playOpts.filter(({ o }) => o.tile.id === tile.id);
            const playable = matches.length > 0;
            const lifted = playable && app.liftedDominoId === tile.id;
            const bestPts = playable
              ? Math.max(...matches.map(({ o }) => previewDominoFives(v, tile, o.side)))
              : 0;
            const ptsBadge = bestPts > 0 ? `<span class="dom-rack-badge">+${bestPts}</span>` : "";
            const cls = lifted ? "playable lifted" : (playable ? "playable" : "dim");
            const onClick = playable ? `tapDomino(${JSON.stringify(tile.id)})` : "";
            return `<button type="button" class="dom-rack-tile ${cls}" onclick='${onClick}'>
              ${ptsBadge}
              ${dominoRackHalf(tile.left)}
              <div class="dom-rack-div"><span class="dom-rack-pin"></span></div>
              ${dominoRackHalf(tile.right)}
            </button>`;
          }).join("");

          let controls = "";
          if (v.can_continue) {
            controls = `<div class="actions"><button class="act-btn" onclick="send({ type: 'next_hand' })">Deal Next Hand</button></div>`;
          } else if (drawIdx >= 0) {
            controls = `<div class="actions"><button class="act-btn" onclick="chooseOption(${drawIdx})">Draw from Boneyard (${v.boneyard_count ?? 0} left)</button></div>`;
          } else if (passIdx >= 0) {
            controls = `<div class="actions"><button class="act-btn" onclick="chooseOption(${passIdx})">Pass Turn</button></div>`;
          } else if (app.liftedDominoId) {
            const liftedMatches = playOpts.filter(({ o }) => o.tile.id === app.liftedDominoId);
            if (liftedMatches.length === 1) {
              const m = liftedMatches[0];
              const pts = previewDominoFives(v, m.o.tile, m.o.side);
              const ptsLbl = pts > 0 ? ` (+${pts} pts!)` : "";
              const sideLbl = m.o.side === "center" ? "Play Bone" : `Play ${m.o.side === "left" ? "Left (" + v.left_end + ")" : "Right (" + v.right_end + ")"}`;
              controls = `<div class="actions">
                <button class="act-btn" onclick="playDominoOption(${m.idx})">${sideLbl}${ptsLbl}</button>
                <button class="act-btn secondary" onclick="playDominoOption(${m.idx}, 'slam')">💥 Slam</button>
                <button class="act-btn secondary" onclick="clearLiftedDomino()">Lower</button>
              </div>`;
            } else if (liftedMatches.length > 1) {
              const sideBtns = liftedMatches.map((m) => {
                const endPip = m.o.side === "left" ? v.left_end : v.right_end;
                const pts = previewDominoFives(v, m.o.tile, m.o.side);
                const ptsLbl = pts > 0 ? ` (+${pts}!)` : "";
                const label = m.o.side === "left" ? `◀ Left (${endPip})${ptsLbl}` : `Right (${endPip}) ▶${ptsLbl}`;
                return `<button class="act-btn" onclick="playDominoOption(${m.idx})">${label}</button>`;
              }).join("");
              controls = `<div class="actions">${sideBtns}<button class="act-btn secondary" onclick="clearLiftedDomino()">Lower</button></div>`;
            }
          }

          const flairRow = !isOver ? renderFlairStrip("dominoes", playOpts.length > 0) : "";

          stage.innerHTML = `
            <div class="top-strip">
              ${toastHtml}
              <div class="banner ${dec ? "your-turn" : ""}">${bannerText}</div>
              <div class="score-bar">${hudPills.join("")}</div>
              ${renderScoreBar(v.scores)}
            </div>
            <div class="middle-scroll"><div class="dom-rack">${rackHtml}</div></div>
            ${(controls || flairRow) ? `<div class="bottom-dock">${controls}${flairRow}</div>` : ""}
          `;
        }

        window.clearLiftedDomino = () => { app.liftedDominoId = null; render(); };
        window.playDominoOption = (idx, flairKind = null) => {
          app.liftedDominoId = null;
          chooseOption(idx, flairKind);
        };
        window.tapDomino = (tileId) => {
          const opts = Array.isArray(app.view?.decision?.options) ? app.view.decision.options : [];
          const matches = opts.map((o, idx) => ({ o, idx })).filter(({ o }) => o && o.op === "play" && o.tile?.id === tileId);
          if (!matches.length) return;
          if (app.liftedDominoId === tileId) {
            if (matches.length === 1) {
              app.liftedDominoId = null;
              chooseOption(matches[0].idx);
            } else {
              app.liftedDominoId = null;
              render();
            }
          } else {
            app.liftedDominoId = tileId;
            render();
          }
        };

        /* Card Games (Curved Fan + Tap-to-Lift) */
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

        function formatBidOption(o, game, view = null) {
          if (o === "peek") return "Peek at Hand";
          if (o === "blind_nil") return "Blind Nil (±200)";
          if (o === "blind_6") return "Blind 6 (±120)";
          if (o === "koi_koi") return "KOI-KOI! (Keep Playing)";
          if (o === "shobu") {
            const pts = view?.pending_yaku?.points;
            return pts ? `SHOBU! (Bank ${pts} pts)` : "SHOBU! (Bank Points)";
          }
          if (game === "spades" && o === 0) return "Nil (0)";
          if (game === "french_tarot") {
            const map = { pass: "Pass", prise: "Prise ×1", garde: "Garde ×2", garde_sans: "Garde Sans ×4", garde_contre: "Garde Contre ×6" };
            if (map[o]) return map[o];
          }
          return String(o).toUpperCase();
        }

        function renderTarotHud(v) {
          if (v.game !== "french_tarot") return "";
          const pills = [];
          const takerNum = parseSeatNum(v.taker);
          const partnerNum = parseSeatNum(v.partner);
          if (v.contract) pills.push(`<span class="score-pill ${takerNum === app.seatNum ? "me" : ""}">Taker: ${seatName(v.taker)} (${formatBidOption(v.contract, "french_tarot")})</span>`);
          if (v.called_card) pills.push(`<span class="score-pill">Called: ${cardLabel(v.called_card)}</span>`);
          let secretNote = "";
          if (v.called_card && partnerNum === app.seatNum && takerNum !== app.seatNum) {
            secretNote = `<div class="banner" style="border-color:#63d48c;color:#63d48c">You hold ${cardLabel(v.called_card)} — secretly partnered with ${seatName(v.taker)}!</div>`;
          } else if (partnerNum && partnerNum !== takerNum) {
            pills.push(`<span class="score-pill">Partner: ${seatName(v.partner)}</span>`);
          }
          return `${secretNote}${pills.length ? `<div class="score-bar">${pills.join("")}</div>` : ""}`;
        }

        function renderSpadesHud(v) {
          if (v.game !== "spades") return "";
          const partnerNum = parseSeatNum(v.partner);
          const blindSet = new Set((v.blind_bids || []).map((s) => parseSeatNum(s)));
          const seatPills = [1, 2, 3, 4].map((n) => {
            const k = seatKey(n);
            const bid = v.bids?.[k];
            const won = v.tricks_won?.[k] ?? 0;
            const tag = n === app.seatNum ? "You" : (n === partnerNum ? "Partner" : seatName(n));
            let bidTxt = "—";
            if (bid !== undefined) bidTxt = bid === 0 ? (blindSet.has(n) ? "Blind Nil" : "Nil") : (blindSet.has(n) ? `Blind ${bid}` : String(bid));
            return `<span class="score-pill ${n === app.seatNum || n === partnerNum ? "me" : ""}">${tag}: ${bidTxt}${v.phase === "playing" ? ` (${won})` : ""}</span>`;
          }).join("");
          const myTeam = v.team || "team_a";
          return `<div class="score-bar">${seatPills}</div><div class="score-bar"><span class="score-pill me">Your Team: ${v.team_tricks?.[myTeam] ?? 0}/${v.team_bids?.[myTeam] ?? 0} books · ${v.bags?.[myTeam] ?? 0}/10 bags</span></div>`;
        }

        function renderHanafudaHud(v) {
          if (v.game !== "hanafuda") return "";
          const field = v.zones?.field?.items || [];
          const deckCount = v.zones?.deck?.count ?? 0;
          const myKey = seatKey(app.seatNum);
          const prog = v.yaku_progress?.[myKey] || { brights: 0, animals: 0, ribbons: 0, chaff: 0 };
          const months = Array.from(new Set(field.map((c) => Number(c.month)).filter(Boolean))).sort((a, b) => a - b);
          const fieldPill = months.length
            ? `<span class="score-pill me">Field Months: ${months.join(" · ")}</span>`
            : `<span class="score-pill">Field Open</span>`;
          return `
            <div class="score-bar">${fieldPill}<span class="score-pill">Deck: ${deckCount}</span></div>
            <div class="score-bar">
              <span class="score-pill ${prog.brights >= 3 ? "me" : ""}">★ ${prog.brights}/3</span>
              <span class="score-pill ${prog.animals >= 5 ? "me" : ""}">◆ ${prog.animals}/5</span>
              <span class="score-pill ${prog.ribbons >= 5 ? "me" : ""}">Rib ${prog.ribbons}/5</span>
              <span class="score-pill ${prog.chaff >= 10 ? "me" : ""}">Chaff ${prog.chaff}/10</span>
            </div>
          `;
        }

        function bindCardFanGestures() {
          const fanStage = document.getElementById("fan-stage");
          if (!fanStage) return;
          fanStage.onpointerdown = (e) => {
            if (app.liftedHandIdx !== null && !e.target.closest(".card-btn")) {
              app.liftedHandIdx = null;
              render();
            }
          };
          fanStage.querySelectorAll(".card-btn[data-opt-idx]").forEach((btn) => {
            const handIdx = Number(btn.dataset.handIdx);
            const optIdx = Number(btn.dataset.optIdx);
            let drag = null;
            btn.onpointerdown = (e) => {
              if (e.button !== 0 && e.pointerType === "mouse") return;
              btn.setPointerCapture(e.pointerId);
              drag = {
                id: e.pointerId, x: e.clientX, y: e.clientY, t0: performance.now(),
                baseTransform: btn.style.transform || "",
                moved: false, ready: false
              };
            };
            btn.onpointermove = (e) => {
              if (!drag || drag.id !== e.pointerId) return;
              const dx = e.clientX - drag.x;
              const dy = e.clientY - drag.y;
              if (!drag.moved && Math.hypot(dx, dy) > 8) {
                drag.moved = true;
                btn.classList.add("dragging-card");
              }
              if (drag.moved) {
                const liftY = Math.min(10, dy);
                btn.style.transform = `translate(${Math.round(dx * 0.25)}px, ${Math.round(liftY - (app.liftedHandIdx === handIdx ? 26 : 0))}px) rotate(0deg)`;
                const ready = dy <= -38;
                if (ready !== drag.ready) {
                  drag.ready = ready;
                  btn.classList.toggle("swipe-ready", ready);
                  if (ready) { try { navigator.vibrate && navigator.vibrate(12); } catch (_) {} }
                }
              }
            };
            const finish = (e, cancelled) => {
              if (!drag || drag.id !== e.pointerId) return;
              const d = drag;
              drag = null;
              btn.classList.remove("dragging-card", "swipe-ready");
              if (!cancelled && d.ready) {
                const dt = Math.max(16, performance.now() - d.t0);
                const vy = Math.abs(e.clientY - d.y) / dt;
                const adx = Math.abs(e.clientX - d.x);
                let swipeFlair = app.flairMode || null;
                if (!swipeFlair && vy >= 0.85 && adx < 48) swipeFlair = "slam";
                else if (!swipeFlair && vy >= 0.65 && adx >= 48) swipeFlair = "flourish";
                chooseOption(optIdx, swipeFlair);
                return;
              }
              if (!cancelled && !d.moved) {
                tapCardInFan(handIdx, optIdx);
                return;
              }
              btn.style.transform = d.baseTransform;
            };
            btn.onpointerup = (e) => finish(e, false);
            btn.onpointercancel = (e) => finish(e, true);
          });
        }

        function renderCardSeat(v, toastHtml) {
          const hand = v.zones?.[zoneKey("hand", app.seatNum)]?.items || [];
          const dec = v.decision;
          const opts = Array.isArray(dec?.options) ? dec.options : [];
          const isSpades = v.game === "spades";
          const isHana = v.game === "hanafuda";
          const fieldMonths = isHana
            ? new Set((v.zones?.field?.items || []).map((fc) => Number(fc.month)))
            : new Set();
          const hideForBlind = isSpades && v.phase === "bidding" && v["peeked?"] === false;
          const isMatchOver = v.phase === "game_over" || (isSpades && v.winner != null);
          let controls = "";

          if (isMatchOver) {
            controls = `<div class="actions"><button class="act-btn" onclick="send({ type: 'lobby_action', action: 'rematch' })">Play New Match</button></div>`;
          } else if (v.can_continue) {
            controls = `<div class="actions"><button class="act-btn" onclick="send({ type: 'next_hand' })">Deal Next Hand</button></div>`;
          } else if (hideForBlind && !dec) {
            controls = `<div class="actions"><button class="act-btn" onclick="send({ type: 'peek' })">Peek at My Cards</button></div>`;
          } else if (dec && (dec.kind === "bid" || dec.kind === "koi_koi")) {
            controls = `<div class="actions">${opts.map((o, i) => {
              const sec = (isSpades && (o === "blind_nil" || o === "blind_6")) || o === "pass" || o === "koi_koi" ? "secondary" : "";
              return `<button class="act-btn ${sec}" onclick="chooseOption(${i})">${formatBidOption(o, v.game, v)}</button>`;
            }).join("")}</div>`;
          } else if (dec && dec.kind === "call_king") {
            controls = `<div class="actions">${opts.map((o, i) => `<button class="act-btn" onclick="chooseOption(${i})">Call ${cardLabel(o)}</button>`).join("")}</div>`;
          } else if (dec && dec.kind === "play_or_pass") {
            controls = `<div class="actions">${opts.map((o, i) => {
              const lbl = o === "pass" ? "PASS" : o.map(cardLabel).join(" ");
              return `<button class="act-btn ${o === "pass" ? "secondary" : ""}" onclick="chooseOption(${i})">${lbl}</button>`;
            }).join("")}</div>`;
          } else if (dec && (dec.kind === "pass_three" || dec.kind === "discard_ecart")) {
            const need = dec.kind === "pass_three" ? 3 : (v.ecart_size || 6);
            controls = `<div class="actions"><button class="act-btn" onclick="confirmIndices()" ${app.selectedIndices.size === need ? "" : "disabled"}>Confirm ${app.selectedIndices.size}/${need} Cards</button></div>`;
          }

          let liftedCard = null;
          const legalCards = Array.isArray(dec?.meta?.legal_cards) ? dec.meta.legal_cards : null;
          const total = hand.length;
          const layout = computeFanLayout(total);
          const rowChunks = [];
          for (let start = 0; start < total; start += layout.perRow) {
            rowChunks.push({ start, items: hand.slice(start, start + layout.perRow) });
          }

          const fanRowsHtml = rowChunks.map((chunk, rIdx) => {
            let rowHasLift = false;
            const rowCards = chunk.items.map((c, localIdx) => {
              const handIdx = chunk.start + localIdx;
              const matchCls = isHana && fieldMonths.has(Number(c.month)) ? "hana-match" : "";
              if (hideForBlind) {
                return `<div class="card-btn back" ${fanStyle(localIdx, chunk.items.length, layout.overlap, false, false)}></div>`;
              }
              if (dec?.kind === "play_card") {
                const optIdx = opts.findIndex((o) => sameCard(o, c));
                if (optIdx >= 0) {
                  const isLifted = app.liftedHandIdx === handIdx;
                  if (isLifted) { liftedCard = c; rowHasLift = true; }
                  const isFollow = !legalCards || legalCards.some((lc) => sameCard(lc, c));
                  const cls = `${isFollow ? "playable" : "offsuit"} ${matchCls} ${isLifted ? "lifted" : ""}`;
                  return cardButton(c, cls, "void(0)", fanStyle(localIdx, chunk.items.length, layout.overlap, isLifted, false), `data-hand-idx="${handIdx}" data-opt-idx="${optIdx}"`);
                }
                return cardButton(c, `dim ${matchCls}`, "", fanStyle(localIdx, chunk.items.length, layout.overlap, false, false));
              }
              if (dec?.kind === "pass_three" || dec?.kind === "discard_ecart") {
                const need = dec.kind === "pass_three" ? 3 : (v.ecart_size || 6);
                const sel = app.selectedIndices.has(handIdx);
                return cardButton(c, sel ? "selected" : "playable", `toggleIndex(${handIdx}, ${need})`, fanStyle(localIdx, chunk.items.length, layout.overlap, false, sel));
              }
              return cardButton(c, matchCls, "", fanStyle(localIdx, chunk.items.length, layout.overlap, false, false));
            }).join("");
            const tierCls = rIdx === 0 ? "tier-back" : "tier-front";
            return `<div class="card-fan ${tierCls} ${rowHasLift ? "has-lift" : ""}">${rowCards}</div>`;
          }).join("");

          let renegeHtml = "";
          if (isSpades && v["allow_renege?"] && Array.isArray(v.books) && v.books.length > 0) {
            if (app.renegeOpen) {
              const partnerNum = parseSeatNum(v.partner);
              const opps = [1, 2, 3, 4].filter((n) => n !== app.seatNum && n !== partnerNum);
              if (!opps.includes(app.renegeAccused)) app.renegeAccused = opps[0];
              if (!v.books.some((b) => b.number === app.renegeBook)) app.renegeBook = v.books[v.books.length - 1].number;
              const oppBtns = opps.map((n) => `<button class="act-btn ${app.renegeAccused === n ? "" : "secondary"}" onclick="pickRenegeAccused(${n})">${seatName(n)}</button>`).join("");
              const bookBtns = v.books.map((b) => `<button class="act-btn ${app.renegeBook === b.number ? "" : "secondary"}" onclick="pickRenegeBook(${b.number})">#${b.number} (${b.team === "team_a" ? "A" : "B"})</button>`).join("");
              renegeHtml = `<div class="renege-box">
                <div style="font-size:11px;font-weight:800;color:#f4a261;text-align:center">CALL RENEGE (±3 books — exact book #)</div>
                <div class="actions">${oppBtns}</div>
                <div class="actions">${bookBtns}</div>
                <div class="actions">
                  <button class="act-btn" onclick="submitRenege()">Pull Book #${app.renegeBook} &amp; Call!</button>
                  <button class="act-btn secondary" onclick="toggleRenegeBox()">Cancel</button>
                </div>
              </div>`;
            } else {
              renegeHtml = `<div class="actions"><button class="act-btn secondary" onclick="toggleRenegeBox()">Call Renege! (${v.books.length} books)</button></div>`;
            }
          }

          let turnPrompt = "";
          if (isMatchOver) {
            const mw = v.match_winner || v.winner;
            turnPrompt = `🏆 MATCH OVER — ${mw ? seatName(mw) + " Wins!" : "Match Draw"}`;
          } else if (dec) {
            if (hideForBlind) {
              turnPrompt = "● YOUR TURN — PEEK OR BID BLIND";
            } else if (dec.kind === "koi_koi" && v.pending_yaku) {
              const yStr = (v.pending_yaku.names || []).map(formatYakuName).join(" + ");
              turnPrompt = `★ YAKU FORMED: ${yStr} (${v.pending_yaku.points} pts) — KOI-KOI OR SHOBU!`;
            } else if (dec.kind === "play_card") {
              turnPrompt = liftedCard
                ? `● TAP AGAIN OR SWIPE UP TO PLAY ${cardLabel(liftedCard)}`
                : "● YOUR TURN — SWIPE UP TO PLAY · TAP TO LIFT";
            } else {
              turnPrompt = `● YOUR TURN — ${formatDecisionPrompt(dec.kind).toUpperCase()}`;
            }
          } else if (v.game === "hanafuda" && v.phase === "hand_over" && v.round_result) {
            const rr = v.round_result;
            turnPrompt = rr.kind === "yaku" && rr.winner
              ? `Round ${v.hand_number || 1}: ${seatName(rr.winner)} wins +${rr.points} pts — Tap Deal Next Hand`
              : `Round ${v.hand_number || 1} Draw (No Yaku) — Tap Deal Next Hand`;
          } else if (v.can_continue) {
            turnPrompt = "Hand Complete — Tap Deal Next Hand";
          } else if (v.phase === "hand_over") {
            turnPrompt = "Hand Complete";
          } else {
            turnPrompt = `Waiting on ${v.turn ? seatName(v.turn) : "table"}…`;
          }

          const flairRow = !isMatchOver && !v.can_continue
            ? renderFlairStrip(v.game, Boolean(dec && dec.kind === "play_card"))
            : "";

          stage.innerHTML = `
            <div class="top-strip">
              ${toastHtml}
              <div class="banner ${dec ? "your-turn" : ""}">${turnPrompt}</div>
              ${renderSpadesHud(v)}
              ${renderTarotHud(v)}
              ${renderHanafudaHud(v)}
              ${renderScoreBar(v.scores)}
            </div>
            <div class="fan-stage" id="fan-stage">
              <div class="fan-rows">${fanRowsHtml}</div>
            </div>
            ${(controls || renegeHtml || flairRow) ? `<div class="bottom-dock">${controls}${renegeHtml}${flairRow}</div>` : ""}
          `;
          bindCardFanGestures();
        }
        window.toggleRenegeBox = () => { app.renegeOpen = !app.renegeOpen; render(); };
        window.pickRenegeAccused = (n) => { app.renegeAccused = n; render(); };
        window.pickRenegeBook = (b) => { app.renegeBook = b; render(); };
        window.submitRenege = () => { send({ type: "call_renege", accused_seat: app.renegeAccused, book: app.renegeBook }); app.renegeOpen = false; render(); };
        window.moveSeat = (seatNum) => send({ type: "move_seat", seat: seatNum });

        function seatRoleHint(gameId, seatNum) {
          if (gameId === "spades") return seatNum === 1 || seatNum === 3 ? "Team A" : "Team B";
          if (gameId === "mahjong" || gameId === "chinese_mahjong") return ["東 Dealer", "南 South", "西 West", "北 North"][seatNum - 1] || "";
          return "";
        }

        function renderLobbySeatPicker(toastHtml) {
          const lobby = app.lobby;
          const gameName = lobby?.selected_game?.name || "Parlor";
          const gameId = lobby?.selected_game?.id || "";
          const slots = (lobby?.roster || []).map((s) => {
            const isMine = s.seat === app.seatNum;
            const isOpen = s.status === "open" || s.kind === "bot";
            const challengers = s.challengers || [];
            const iChallenged = challengers.includes(NAME);
            const contested = challengers.length > 0;
            const cls = contested ? "contested" : (isMine ? "mine" : (isOpen ? "open" : ""));
            const hint = seatRoleHint(gameId, s.seat);
            const who = isMine ? `${NAME} (You)` : (s.name || "Tap to sit here");
            let sub = isMine ? "Your current seat" : (isOpen ? "Open · tap to move here" : "Tap to contest seat");
            if (iChallenged) sub = "Requested · resolved at start";
            else if (contested) sub = `Also wants seat: ${challengers.join(", ")}`;
            return `<button type="button" class="seat-slot ${cls}" onclick="moveSeat(${s.seat})">
              <div style="display:flex;justify-content:space-between;align-items:center">
                <span style="font-size:12px;opacity:0.75">Seat ${s.seat}</span>
                ${hint ? `<span class="seat-meta">${hint}</span>` : ""}
              </div>
              <div style="font-size:16px;font-weight:800">${who}</div>
              <div style="font-size:11px;opacity:0.8">${sub}</div>
            </button>`;
          }).join("");

          stage.innerHTML = `
            <div class="top-strip">
              ${toastHtml}
              <div class="banner callout">${gameName} · Tap any seat to sit or contest</div>
            </div>
            <div class="middle-scroll"><div class="seat-grid">${slots}</div></div>
            <div class="bottom-dock"><div class="banner">Waiting for host to start · Look up at the TV table</div></div>
          `;
        }

        function formatChips(n) {
          return `$${Number(n || 0).toLocaleString()}`;
        }

        function miniCardChip(c) {
          if (!c) return `<div class="comm-mini back">✦</div>`;
          const isRed = c.suit === "hearts" || c.suit === "diamonds";
          return `<div class="comm-mini ${isRed ? "red" : ""}"><span>${rankText(c.rank)}</span><span>${suitGlyph[c.suit] || ""}</span></div>`;
        }

        function renderChipsScoreBar(chipsMap) {
          if (!chipsMap) return "";
          const entries = Object.entries(chipsMap);
          if (!entries.length) return "";
          return `<div class="scorebar">${entries.map(([k, val]) => {
            const isMe = parseSeatNum(k) === app.seatNum;
            return `<span class="score-pill ${isMe ? "me" : ""}">${seatName(k)}: ${formatChips(val)}</span>`;
          }).join("")}</div>`;
        }

        /* Poker Seat */
        window.pokerAct = (op, amount = null) => {
          const since = app.view?.decision?.since;
          const payload = { type: "poker", op, since };
          if (amount !== null) payload.amount = Number(amount);
          send(payload);
        };
        window.setPokerRaise = (amt) => {
          const meta = app.view?.action_meta;
          if (!meta) return;
          const clamped = Math.max(meta.min_raise_to, Math.min(meta.max_raise_to, Math.round(Number(amt) || meta.min_raise_to)));
          app.pokerRaiseAmt = clamped;
          const slider = document.getElementById("poker-raise-slider");
          if (slider) slider.value = String(clamped);
          const btn = document.getElementById("poker-raise-submit");
          if (btn) btn.textContent = `${meta.current_bet === 0 ? "Bet" : "Raise to"} ${formatChips(clamped)}`;
          const lbl = document.getElementById("poker-raise-val");
          if (lbl) lbl.textContent = formatChips(clamped);
        };
        window.submitPokerRaise = () => {
          const meta = app.view?.action_meta;
          if (!meta) return;
          const amt = Math.max(meta.min_raise_to, Math.min(meta.max_raise_to, Number(app.pokerRaiseAmt || meta.min_raise_to)));
          if (amt >= meta.max_raise_to) pokerAct("all_in");
          else pokerAct(meta.current_bet === 0 ? "bet" : "raise_to", amt);
        };

        function renderPokerSeat(v, toastHtml) {
          const myKey = seatKey(app.seatNum);
          const hand = (v.zones?.[`hand:${myKey}`]?.items) || [];
          const myChips = Number(v.chips?.[myKey] ?? 0);
          const myStreetBet = Number(v.street_bets?.[myKey] ?? 0);
          const dec = v.decision;
          const meta = v.action_meta;
          const isDealer = parseSeatNum(v.dealer_seat) === app.seatNum;
          const isSb = parseSeatNum(v.sb_seat) === app.seatNum;
          const isBb = parseSeatNum(v.bb_seat) === app.seatNum;
          const isFolded = (v.folded || []).some((s) => parseSeatNum(s) === app.seatNum);
          const isAllIn = (v.all_in || []).some((s) => parseSeatNum(s) === app.seatNum);
          const isOver = v.phase === "hand_over" || v.phase === "game_over";

          if (dec && meta) {
            const key = `${dec.since}:${dec.id}`;
            if (app.pokerRaiseKey !== key) {
              app.pokerRaiseKey = key;
              app.pokerRaiseAmt = meta.min_raise_to;
            }
          }

          const comm = v.community || [];
          const commHtml = Array.from({ length: 5 }, (_, idx) => {
            if (comm[idx]) return miniCardChip(comm[idx]);
            const lbl = idx < 3 ? "FLOP" : (idx === 3 ? "TURN" : "RVR");
            return `<div class="comm-mini empty">${lbl}</div>`;
          }).join("");

          const holeHtml = hand.length
            ? hand.map((c) => cardButton(c, isFolded ? "dim" : "", "void(0)")).join("")
            : `<div class="casino-pill">${myChips === 0 ? "Busted — Rebuy or wait" : "Sitting out this hand"}</div>`;

          let bannerText = `Waiting on ${v.turn ? seatName(v.turn) : "table"}…`;
          if (v.phase === "game_over") {
            bannerText = `🏆 MATCH OVER — ${v.winner ? seatName(v.winner) + " Wins!" : "Table Complete"}`;
          } else if (v.phase === "hand_over" && v.showdown) {
            const ws = (v.showdown.winners || []).map((s) => seatName(s)).join(" & ");
            bannerText = v.showdown["won_by_fold?"]
              ? `${ws} wins ${formatChips(v.pot)} (fold)`
              : `Showdown: ${ws} wins ${formatChips(v.pot)}`;
          } else if (dec && meta) {
            bannerText = meta["can_check?"]
              ? "● YOUR TURN — CHECK OR BET"
              : `● YOUR TURN — ${formatChips(meta.to_call)} TO CALL`;
          } else if (isFolded) {
            bannerText = "Folded — Waiting for showdown…";
          } else if (isAllIn) {
            bannerText = "ALL-IN — Watching runout…";
          }

          const roleTags = [
            isDealer ? `<span class="casino-pill gold">DEALER</span>` : "",
            isSb ? `<span class="casino-pill">SB ${formatChips(v.small_blind)}</span>` : "",
            isBb ? `<span class="casino-pill">BB ${formatChips(v.big_blind)}</span>` : ""
          ].filter(Boolean).join("");

          let dockHtml = "";
          if (dec && meta) {
            const callBtn = meta["can_check?"]
              ? `<button class="act-btn" onclick="pokerAct('check')">Check</button>`
              : `<button class="act-btn" onclick="pokerAct('call')">${meta.to_call >= meta.chips ? `Call All-In (${formatChips(meta.chips)})` : `Call ${formatChips(meta.to_call)}`}</button>`;
            const allInBtn = meta.chips > 0
              ? `<button class="act-btn secondary" onclick="pokerAct('all_in')">All-In ${formatChips(meta.max_raise_to)}</button>`
              : "";
            let raisePanel = "";
            if (meta["can_raise?"]) {
              const curAmt = Math.max(meta.min_raise_to, Math.min(meta.max_raise_to, Number(app.pokerRaiseAmt || meta.min_raise_to)));
              const halfPot = Math.max(meta.min_raise_to, Math.min(meta.max_raise_to, meta.current_bet + Math.max(meta.big_blind, Math.floor(meta.pot / 2))));
              const fullPot = Math.max(meta.min_raise_to, Math.min(meta.max_raise_to, meta.current_bet + Math.max(meta.big_blind, meta.pot)));
              const verb = meta.current_bet === 0 ? "Bet" : "Raise to";
              raisePanel = `
                <div class="poker-raise-box">
                  <div class="actions" style="gap:6px">
                    <button type="button" class="act-btn secondary" style="padding:6px 10px;font-size:12px" onclick="setPokerRaise(${meta.min_raise_to})">Min ${formatChips(meta.min_raise_to)}</button>
                    <button type="button" class="act-btn secondary" style="padding:6px 10px;font-size:12px" onclick="setPokerRaise(${halfPot})">½ Pot</button>
                    <button type="button" class="act-btn secondary" style="padding:6px 10px;font-size:12px" onclick="setPokerRaise(${fullPot})">Pot</button>
                    <span class="casino-pill gold" id="poker-raise-val">${formatChips(curAmt)}</span>
                  </div>
                  <div class="poker-slider-row">
                    <input class="poker-slider" id="poker-raise-slider" type="range"
                      min="${meta.min_raise_to}" max="${meta.max_raise_to}" step="${Math.max(1, v.small_blind || 5)}"
                      value="${curAmt}" oninput="setPokerRaise(this.value)" />
                    <button type="button" class="act-btn" id="poker-raise-submit" onclick="submitPokerRaise()">${verb} ${formatChips(curAmt)}</button>
                  </div>
                </div>
              `;
            }
            dockHtml = `
              <div class="bottom-dock">
                <div class="actions">
                  <button class="act-btn danger" onclick="pokerAct('fold')">Fold</button>
                  ${callBtn}
                  ${allInBtn}
                </div>
                ${raisePanel}
              </div>
            `;
          } else if (v.phase === "hand_over") {
            const rebuyBtn = v["can_rebuy?"]
              ? `<button class="act-btn" onclick="pokerAct('rebuy')">Rebuy (${formatChips(v.starting_chips)})</button>`
              : "";
            dockHtml = `
              <div class="bottom-dock">
                <div class="actions">
                  ${rebuyBtn}
                  <button class="act-btn" onclick="pokerAct('next_hand')">Deal Next Hand</button>
                </div>
              </div>
            `;
          } else if (v.phase === "game_over") {
            dockHtml = `
              <div class="bottom-dock">
                <div class="actions">
                  <button class="act-btn" onclick="send({ type: 'lobby_action', action: 'rematch' })">Play New Match</button>
                </div>
              </div>
            `;
          }

          stage.innerHTML = `
            <div class="top-strip">
              ${toastHtml}
              <div class="banner ${dec ? "your-turn" : ""}">${bannerText}</div>
              <div class="casino-hud">
                <span class="casino-pill gold">Stack ${formatChips(myChips)}</span>
                <span class="casino-pill">Pot ${formatChips(v.pot)}</span>
                ${myStreetBet > 0 ? `<span class="casino-pill green">In ${formatChips(myStreetBet)}</span>` : ""}
                ${roleTags}
              </div>
              ${renderChipsScoreBar(v.chips)}
            </div>
            <div class="poker-stage">
              <div class="comm-preview">${commHtml}</div>
              <div class="poker-hole-wrap">${holeHtml}</div>
              ${v.hand_hint ? `<div class="casino-pill gold">${v.hand_hint}</div>` : ""}
              ${isOver && v.showdown?.hands?.[myKey]?.label ? `<div class="casino-pill green">Your Best: ${v.showdown.hands[myKey].label}</div>` : ""}
            </div>
            ${dockHtml}
          `;
        }

        /* Blackjack Seat */
        window.bjAct = (op, amount = null) => {
          const since = app.view?.decision?.since;
          const payload = { type: "blackjack", op, since };
          if (amount !== null) payload.amount = Number(amount);
          send(payload);
        };
        window.bjAddBet = (delta) => {
          const v = app.view;
          if (!v) return;
          const myChips = Number(v.chips?.[seatKey(app.seatNum)] ?? 0);
          const cur = Number(app.bjBet || 0);
          app.bjBet = Math.min(myChips, Math.max(0, cur + delta));
          render();
        };
        window.bjSetBet = (amt) => {
          const v = app.view;
          if (!v) return;
          const myChips = Number(v.chips?.[seatKey(app.seatNum)] ?? 0);
          app.bjBet = Math.min(myChips, Math.max(0, Number(amt) || 0));
          render();
        };
        window.bjSubmitBet = () => {
          const v = app.view;
          if (!v) return;
          const myChips = Number(v.chips?.[seatKey(app.seatNum)] ?? 0);
          const minAllowed = Math.min(Number(v.min_bet || 25), myChips);
          const amt = Math.max(minAllowed, Math.min(myChips, Number(app.bjBet || minAllowed)));
          bjAct("bet", amt);
        };

        function renderBlackjackSeat(v, toastHtml) {
          const myKey = seatKey(app.seatNum);
          const myChips = Number(v.chips?.[myKey] ?? 0);
          const myBet = Number(v.bets?.[myKey] ?? 0);
          const lastBet = Number(v.last_bets?.[myKey] ?? v.min_bet ?? 25);
          const myHands = v.hands?.[myKey] || [];
          const dec = v.decision;
          const legal = v.legal_actions || [];
          const dCards = v.dealer_cards || [];

          if (v.phase === "betting" && app.bjBetHand !== v.hand_number) {
            app.bjBetHand = v.hand_number;
            app.bjBet = Math.min(myChips, Math.max(Math.min(v.min_bet || 25, myChips), lastBet));
          }

          let dealerSummary = "Dealer ready";
          if (dCards.length) {
            const dt = Number(v.dealer_total || 0);
            dealerSummary = v["dealer_hole_hidden?"]
              ? `Dealer shows ${cardLabel(dCards[0])} (${dt})`
              : (dt > 21 ? `Dealer BUSTS (${dt})` : `Dealer ${dt}`);
          }

          let bannerText = "Waiting on table…";
          if (v.phase === "betting") {
            if (dec?.kind === "place_bet") bannerText = `● PLACE YOUR BET (Min ${formatChips(Math.min(v.min_bet, myChips))})`;
            else if (myBet > 0) bannerText = `Bet locked (${formatChips(myBet)}) — Waiting for other seats…`;
            else if (v["can_rebuy?"]) bannerText = "Out of chips — Rebuy to join the hand";
          } else if (v.phase === "playing") {
            bannerText = dec?.kind === "play_hand"
              ? `● YOUR TURN${myHands.length > 1 ? ` (Hand ${Number(v.active_hand_index || 0) + 1})` : ""} — HIT OR STAND`
              : `Waiting on ${v.turn ? seatName(v.turn) : "dealer"}…`;
          } else if (v.phase === "hand_over") {
            bannerText = `Hand ${v.hand_number || 1} Complete — ${dealerSummary}`;
          }

          let centerHtml = "";
          let dockHtml = "";

          if (v.phase === "betting") {
            if (dec?.kind === "place_bet") {
              const staged = Math.min(myChips, Math.max(0, Number(app.bjBet || 0)));
              const minAllowed = Math.min(Number(v.min_bet || 25), myChips);
              const canSubmit = staged >= minAllowed && staged <= myChips && myChips > 0;
              centerHtml = `
                <div style="font-size:12px;color:var(--muted);letter-spacing:0.08em;text-transform:uppercase">Staged Wager</div>
                <div class="bj-bet-readout">${formatChips(staged)}</div>
                <div class="chip-tray">
                  <button type="button" class="chip-btn c10" onclick="bjAddBet(10)" ${staged + 10 > myChips ? "disabled" : ""}>+$10</button>
                  <button type="button" class="chip-btn c25" onclick="bjAddBet(25)" ${staged + 25 > myChips ? "disabled" : ""}>+$25</button>
                  <button type="button" class="chip-btn c50" onclick="bjAddBet(50)" ${staged + 50 > myChips ? "disabled" : ""}>+$50</button>
                  <button type="button" class="chip-btn c100" onclick="bjAddBet(100)" ${staged + 100 > myChips ? "disabled" : ""}>+$100</button>
                </div>
                <div class="actions">
                  <button type="button" class="act-btn secondary" onclick="bjSetBet(${minAllowed})">Min</button>
                  <button type="button" class="act-btn secondary" onclick="bjSetBet(${Math.min(myChips, lastBet)})">Repeat (${formatChips(Math.min(myChips, lastBet))})</button>
                  <button type="button" class="act-btn secondary" onclick="bjSetBet(${myChips})">All-In</button>
                  <button type="button" class="act-btn secondary" onclick="bjSetBet(0)">Clear</button>
                </div>
              `;
              dockHtml = `
                <div class="bottom-dock">
                  <div class="actions">
                    <button type="button" class="act-btn" onclick="bjSubmitBet()" ${canSubmit ? "" : "disabled"}>Place Bet (${formatChips(staged)})</button>
                  </div>
                </div>
              `;
            } else if (v["can_rebuy?"]) {
              centerHtml = `<div class="casino-pill red">Bankroll $0</div>`;
              dockHtml = `
                <div class="bottom-dock">
                  <div class="actions">
                    <button type="button" class="act-btn" onclick="bjAct('rebuy')">Rebuy (${formatChips(v.starting_chips)})</button>
                  </div>
                </div>
              `;
            } else {
              centerHtml = `
                <div class="bj-bet-readout">${formatChips(myBet)}</div>
                <div class="casino-pill green">Wager Locked — Dealing soon…</div>
              `;
            }
          } else {
            const dealerRow = dCards.length
              ? `<div style="display:flex;flex-direction:column;align-items:center;gap:4px">
                  <div class="comm-preview">${dCards.map((c) => miniCardChip(c)).join("")}</div>
                  <div class="casino-pill">${dealerSummary}</div>
                </div>`
              : "";

            const handsHtml = myHands.length
              ? `<div class="bj-hands-wrap">${myHands.map((h, idx) => {
                  const isActive = v.phase === "playing" && parseSeatNum(v.turn) === app.seatNum && Number(v.active_hand_index || 0) === idx;
                  const totTxt = h.status === "busted" ? `BUST (${h.total})` : (h.status === "blackjack" ? "BLACKJACK 21!" : `${h["soft?"] ? "Soft " : ""}${h.total}`);
                  let outBadge = "";
                  if (h.outcome === "blackjack") outBadge = `<span class="casino-pill green">BLACKJACK +${formatChips(h.net)}</span>`;
                  else if (h.outcome === "win") outBadge = `<span class="casino-pill green">WIN +${formatChips(h.net)}</span>`;
                  else if (h.outcome === "push") outBadge = `<span class="casino-pill gold">PUSH (Bet Returned)</span>`;
                  else if (h.outcome === "lose") outBadge = `<span class="casino-pill red">LOSE -${formatChips(Math.abs(h.net || h.bet))}</span>`;
                  return `
                    <div class="bj-hand-panel ${isActive ? "active" : ""}">
                      <div style="display:flex;gap:8px;align-items:center">
                        ${myHands.length > 1 ? `<span class="casino-pill">Hand ${idx + 1}</span>` : ""}
                        <span class="casino-pill gold">Bet ${formatChips(h.bet)}</span>
                        <span class="casino-pill">${totTxt}</span>
                      </div>
                      <div class="bj-card-strip">${(h.cards || []).map((c) => cardButton(c, "", "void(0)")).join("")}</div>
                      ${outBadge}
                    </div>
                  `;
                }).join("")}</div>`
              : `<div class="casino-pill">Sitting out this hand</div>`;

            centerHtml = `${dealerRow}${handsHtml}`;

            if (dec?.kind === "play_hand") {
              const canDouble = legal.includes("double");
              const canSplit = legal.includes("split");
              const curHand = myHands[Number(v.active_hand_index || 0)];
              dockHtml = `
                <div class="bottom-dock">
                  <div class="actions">
                    <button type="button" class="act-btn" onclick="bjAct('hit')">Hit</button>
                    <button type="button" class="act-btn secondary" onclick="bjAct('stand')">Stand</button>
                    ${canDouble ? `<button type="button" class="act-btn" onclick="bjAct('double')">Double (${formatChips(curHand?.bet || 0)})</button>` : ""}
                    ${canSplit ? `<button type="button" class="act-btn secondary" onclick="bjAct('split')">Split (${formatChips(curHand?.bet || 0)})</button>` : ""}
                  </div>
                </div>
              `;
            } else if (v.phase === "hand_over") {
              const rebuyBtn = v["can_rebuy?"]
                ? `<button type="button" class="act-btn" onclick="bjAct('rebuy')">Rebuy (${formatChips(v.starting_chips)})</button>`
                : "";
              dockHtml = `
                <div class="bottom-dock">
                  <div class="actions">
                    ${rebuyBtn}
                    <button type="button" class="act-btn" onclick="bjAct('next_hand')">Next Hand</button>
                  </div>
                </div>
              `;
            }
          }

          const led = v.my_ledger || v.ledger?.[myKey] || null;
          let ledgerStrip = "";
          if (led) {
            const net = Number(led.net_profit || 0);
            const netCls = net > 0 ? "green" : (net < 0 ? "red" : "");
            const netStr = net > 0 ? `+${formatChips(net)}` : (net < 0 ? `-${formatChips(Math.abs(net))}` : "$0");
            const bjPart = led.blackjacks > 0 ? ` (${led.blackjacks} BJ)` : "";
            const rebuyPill = led.rebuys > 0
              ? `<span class="casino-pill red">Buy-Backs ${led.rebuys} (${formatChips(led.rebuy_amount)})</span>`
              : "";
            ledgerStrip = `
              <div class="casino-hud">
                <span class="casino-pill ${netCls}">Net ${netStr}</span>
                <span class="casino-pill">W-L-P ${led.wins}-${led.losses}-${led.pushes}${bjPart}</span>
                <span class="casino-pill">Won +${formatChips(led.total_won)} · Lost -${formatChips(led.total_lost)}</span>
                ${rebuyPill}
              </div>
            `;
          }

          stage.innerHTML = `
            <div class="top-strip">
              ${toastHtml}
              <div class="banner ${dec ? "your-turn" : ""}">${bannerText}</div>
              <div class="casino-hud">
                <span class="casino-pill gold">Bankroll ${formatChips(myChips)}</span>
                <span class="casino-pill">${v.decks || 6}D Shoe ${v.shoe_remaining ?? 0}/${v.shoe_total || (v.decks || 6) * 52}${v["just_reshuffled?"] ? " · Shuffled" : ""}</span>
                <span class="casino-pill">Min ${formatChips(v.min_bet)}</span>
                <span class="casino-pill">Hand #${v.hand_number || 1}</span>
              </div>
              ${ledgerStrip}
              ${renderChipsScoreBar(v.chips)}
            </div>
            <div class="poker-stage">${centerHtml}</div>
            ${dockHtml}
          `;
        }

        function render() {
          const toastHtml = app.toast ? `<div class="toast">${app.toast}</div>` : "";
          const inGame = Boolean(app.view);
          modeToggleEl.style.display = inGame ? "inline-flex" : "none";
          btnModeHand.classList.toggle("active", app.mode === "hand");
          btnModeTable.classList.toggle("active", app.mode === "table");

          const isMyTurn = Boolean(app.view && app.view.decision);
          if (isMyTurn && !app.wasMyTurn) { try { navigator.vibrate && navigator.vibrate(30); } catch (_) {} }
          app.wasMyTurn = isMyTurn;
          document.body.classList.toggle("my-turn", isMyTurn);

          if (!app.view) { app.wsRenderedKey = null; renderLobbySeatPicker(toastHtml); return; }
          if (app.view.game === "wordshake") {
            const wsKey = `${app.mode}:${app.view.phase}:${app.view.shake_seq}:${app.view.round_number}:${app.wsShowGrid}`;
            if (wsKey === app.wsRenderedKey && document.getElementById("ws-seat-root")) {
              if (app.view.phase === "playing") patchWordshakeSeat(app.view);
              return;
            }
            app.wsRenderedKey = wsKey;
            if (app.mode === "table") renderWordshakeTable(app.view);
            else renderWordshakeHand(app.view);
            return;
          }
          app.wsRenderedKey = null;
          if (app.mode === "table") {
            if (app.view.game === "lettercraft") renderLettercraftTable(app.view, toastHtml);
            else renderTableRemote(app.view, toastHtml);
            return;
          }
          if (app.view.game === "poker") renderPokerSeat(app.view, toastHtml);
          else if (app.view.game === "blackjack") renderBlackjackSeat(app.view, toastHtml);
          else if (app.view.game === "lettercraft") renderLettercraft(app.view, toastHtml);
          else if (app.view.game === "dominoes") renderDominoes(app.view, toastHtml);
          else if (app.view.game === "mahjong") renderMahjong(app.view, toastHtml);
          else renderCardSeat(app.view, toastHtml);
        }

        let resizeTimer = null;
        window.addEventListener("resize", () => {
          clearTimeout(resizeTimer);
          resizeTimer = setTimeout(() => { if (app.view) render(); }, 100);
        });
      </script>
    </body>
    </html>
    """
  end

  defp escape_html(text) do
    text
    |> to_string()
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
  end
end
