defmodule Cauldron.Parlor.Web.HanafudaArt do
  @moduledoc """
  Shared traditional Japanese woodblock-inspired SVG renderer for all 48 Hanafuda cards.

  The five Hikari (Bright) cards use their bundled painted PNG illustrations under
  `/parlor/assets/hanafuda/`; the remaining 43 cards (9 Animals, 10 Ribbons, 24 Chaff)
  render bespoke botanical, animal, ribbon, and sky woodblock illustrations framed in
  matching black-lacquer Hanafuda card borders so every card is immediately recognizable
  by sight without walls of descriptive text.
  """

  @doc "JavaScript helper `hanafudaCardSvg(c)` returning an inline SVG for any Hanafuda card."
  @spec js_helpers() :: String.t()
  def js_helpers do
    ~S"""
        function hanafudaCardSvg(c) {
          const m = Number(c.month) || 1;
          const k = String(c.kind || "chaff");
          const variant = (Number(c.id) || 0) % 2;
          const skyMap = {
            1: "#f5efe0", 2: "#f7efe3", 3: "#faeff0", 4: "#f2eff6",
            5: "#eef4f5", 6: "#f8f0ec", 7: "#f5f1e4", 8: "#e64f3b",
            9: "#f6f0df", 10: "#f7eee1", 11: "#dce3e6", 12: "#f3efe4"
          };
          const sky = k === "chaff" && m === 11 ? "#2b303a" : (skyMap[m] || "#f5efe0");
          const flora = hanaFloraSvg(m, k, variant);
          const motif = hanaMotifSvg(m, k);
          const ribbon = hanaRibbonSvg(m, k);
          return `<svg class="hana-svg" viewBox="0 0 120 184" xmlns="http://www.w3.org/2000/svg" aria-label="${c.label || ""}">
            <rect x="0" y="0" width="120" height="184" rx="7" fill="#1b1918" />
            <rect x="6" y="6" width="108" height="172" rx="2" fill="${sky}" />
            ${flora}
            ${motif}
            ${ribbon}
            <rect x="6" y="6" width="108" height="172" rx="2" fill="none" stroke="rgba(26,22,18,0.32)" stroke-width="1" />
          </svg>`;
        }

        function hanaOverlayHtml(c) {
          const m = Number(c.month) || 1;
          const k = String(c.kind || "chaff");
          let badge = "";
          if (k === "bright" || k === "bright_rain") {
            badge = `<span class="hana-kind-badge bright" title="Bright">★</span>`;
          } else if (k === "animal" || k === "animal_cup") {
            badge = `<span class="hana-kind-badge animal" title="Animal">◆</span>`;
          } else if (k === "ribbon_blue") {
            badge = `<span class="hana-kind-badge rib-blue" title="Blue Ribbon"></span>`;
          } else if (k.startsWith("ribbon")) {
            badge = `<span class="hana-kind-badge rib-red" title="Red Ribbon"></span>`;
          }
          return `<span class="hana-month-pill">${m}</span>${badge}`;
        }

        function hanaPineCluster(cx, cy, s) {
          const needles = [];
          for (let a = -150; a <= -30; a += 15) {
            const rad = (a * Math.PI) / 180;
            const x2 = (cx + Math.cos(rad) * 18 * s).toFixed(1);
            const y2 = (cy + Math.sin(rad) * 16 * s).toFixed(1);
            needles.push(`<line x1="${cx}" y1="${cy}" x2="${x2}" y2="${y2}" stroke="#164b34" stroke-width="${(2.3 * s).toFixed(1)}" stroke-linecap="round" />`);
          }
          return `<g>${needles.join("")}<circle cx="${cx}" cy="${cy}" r="${(3.5 * s).toFixed(1)}" fill="#266d4a" /></g>`;
        }

        function hanaBlossom(cx, cy, r, fill, center) {
          let petals = "";
          for (let i = 0; i < 5; i++) {
            const rad = ((i * 72 - 90) * Math.PI) / 180;
            const px = (cx + Math.cos(rad) * r * 0.72).toFixed(1);
            const py = (cy + Math.sin(rad) * r * 0.72).toFixed(1);
            petals += `<circle cx="${px}" cy="${py}" r="${(r * 0.56).toFixed(1)}" fill="${fill}" />`;
          }
          return `<g>${petals}<circle cx="${cx}" cy="${cy}" r="${(r * 0.34).toFixed(1)}" fill="${center}" /></g>`;
        }

        function hanaMapleLeaf(cx, cy, s, col) {
          return `<g transform="translate(${cx},${cy}) scale(${s})">
            <path d="M 0 -18 L 4 -7 L 15 -11 L 9 -1 L 17 5 L 6 6 L 8 14 L 0 9 L -8 14 L -6 6 L -17 5 L -9 -1 L -15 -11 L -4 -7 Z" fill="${col}" stroke="#5c140e" stroke-width="0.9" />
          </g>`;
        }

        function hanaFloraSvg(m, k, v) {
          if (m === 1) {
            return `<path d="M 10 177 C 24 148 52 132 76 116 M 62 126 C 84 118 98 128 112 142 M 12 42 C 34 48 48 64 62 76" fill="none" stroke="#4a311e" stroke-width="8" stroke-linecap="round" />
              <path d="M 10 177 C 24 148 52 132 76 116" fill="none" stroke="#755234" stroke-width="3" stroke-dasharray="5 7" />
              ${hanaPineCluster(36, 132, 1.15)}${hanaPineCluster(74, 114, 1.2)}${hanaPineCluster(95, 134, 1.05)}
              ${hanaPineCluster(34, 58, 1.05)}${hanaPineCluster(64, 72, 1.0)}${v ? hanaPineCluster(86, 162, 1.0) : hanaPineCluster(28, 164, 1.0)}`;
          }
          if (m === 2) {
            return `<path d="M 8 176 C 28 136 52 106 88 78 M 44 126 C 72 120 94 126 112 136 M 64 96 C 54 68 62 46 84 26" fill="none" stroke="#3c2618" stroke-width="6.5" stroke-linecap="round" />
              ${hanaBlossom(34, 138, 11, "#d9384a", "#f7cf62")}${hanaBlossom(64, 118, 10, "#e95b6e", "#fff2b5")}
              ${hanaBlossom(92, 86, 11, "#d9384a", "#f7cf62")}${hanaBlossom(78, 42, 10, "#f27a8a", "#fff2b5")}
              ${hanaBlossom(96, 132, 9.5, "#d9384a", "#f7cf62")}${v ? hanaBlossom(42, 74, 9, "#f27a8a", "#fff2b5") : hanaBlossom(26, 98, 8.5, "#e95b6e", "#f7cf62")}`;
          }
          if (m === 3) {
            return `<path d="M 8 176 C 34 142 54 112 82 78 M 50 116 C 74 108 96 114 112 122 M 12 36 C 36 42 56 58 76 50" fill="none" stroke="#4b2f24" stroke-width="6" stroke-linecap="round" />
              ${hanaBlossom(30, 52, 12, "#f7a8b8", "#c93b5b")}${hanaBlossom(68, 52, 11, "#fbd0da", "#d44b6a")}
              ${hanaBlossom(94, 72, 12, "#f7a8b8", "#c93b5b")}${hanaBlossom(46, 118, 12, "#fbd0da", "#d44b6a")}
              ${hanaBlossom(88, 122, 11, "#f7a8b8", "#c93b5b")}${hanaBlossom(32, 156, 10, "#f9becb", "#c93b5b")}
              ${v ? hanaBlossom(90, 158, 9, "#fbd0da", "#d44b6a") : ""}`;
          }
          if (m === 4) {
            const drop = (x, len) => {
              let out = `<line x1="${x}" y1="10" x2="${x}" y2="${len}" stroke="#3e2c52" stroke-width="2" />`;
              for (let y = 22; y <= len; y += 11) {
                const w = Math.max(4, 11 - (y - 20) * 0.08);
                out += `<ellipse cx="${x - 3}" cy="${y}" rx="${w.toFixed(1)}" ry="4.5" fill="#6b4aa0" />
                        <ellipse cx="${x + 4}" cy="${y + 3}" rx="${(w * 0.85).toFixed(1)}" ry="4" fill="#8b69c4" />`;
              }
              return out;
            };
            return `<path d="M 8 16 Q 60 28 112 12" fill="none" stroke="#3c2b1d" stroke-width="6" />
              ${drop(28, 112)}${drop(58, 134)}${drop(88, 106)}${v ? drop(104, 82) : ""}`;
          }
          if (m === 5) {
            return `<rect x="7" y="138" width="106" height="39" fill="#6da9c7" opacity="0.55" />
              <path d="M 22 177 Q 30 112 20 56 M 34 177 Q 42 126 52 72 M 66 177 Q 72 114 82 54 M 88 177 Q 96 122 104 68 M 50 177 Q 58 134 62 94" fill="none" stroke="#1e6b3f" stroke-width="6" stroke-linecap="round" />
              <g fill="#5b3499" stroke="#31175c" stroke-width="1">
                <ellipse cx="32" cy="70" rx="13" ry="8" transform="rotate(-24 32 70)" />
                <ellipse cx="44" cy="74" rx="13" ry="8" transform="rotate(24 44 74)" />
                <ellipse cx="38" cy="60" rx="9" ry="12" fill="#7c52bd" />
                <ellipse cx="82" cy="66" rx="13" ry="8" transform="rotate(-20 82 66)" />
                <ellipse cx="94" cy="70" rx="13" ry="8" transform="rotate(22 94 70)" />
                <ellipse cx="88" cy="56" rx="9" ry="12" fill="#7c52bd" />
              </g>
              <circle cx="38" cy="68" r="3" fill="#f5cf52" /><circle cx="88" cy="64" r="3" fill="#f5cf52" />`;
          }
          if (m === 6) {
            const peony = (cx, cy, r, c1, c2) => `<g>
              <circle cx="${cx}" cy="${cy}" r="${r}" fill="${c1}" />
              <circle cx="${cx - 4}" cy="${cy - 3}" r="${(r * 0.72).toFixed(1)}" fill="${c2}" />
              <circle cx="${cx + 4}" cy="${cy + 2}" r="${(r * 0.65).toFixed(1)}" fill="${c1}" />
              <circle cx="${cx}" cy="${cy}" r="${(r * 0.42).toFixed(1)}" fill="#f27a92" />
              <circle cx="${cx}" cy="${cy}" r="${(r * 0.18).toFixed(1)}" fill="#f9d86c" />
            </g>`;
            return `<path d="M 16 177 C 34 148 48 124 66 96 M 54 144 C 78 138 96 146 108 164" fill="none" stroke="#1f5c34" stroke-width="6" />
              <ellipse cx="28" cy="146" rx="16" ry="9" transform="rotate(-25 28 146)" fill="#246e3f" />
              <ellipse cx="92" cy="152" rx="17" ry="9" transform="rotate(25 92 152)" fill="#246e3f" />
              <ellipse cx="64" cy="112" rx="16" ry="9" transform="rotate(-10 64 112)" fill="#2d804a" />
              ${peony(44, 134, 20, "#c82342", "#e84a68")}${peony(82, 120, 18, "#d93252", "#f56f8a")}
              ${v ? peony(58, 162, 15, "#b81d38", "#e84a68") : ""}`;
          }
          if (m === 7) {
            let leaves = "";
            const pts = [[24,132],[36,118],[50,104],[64,96],[80,94],[94,102],[30,152],[48,140],[68,132],[86,126],[98,138],[42,166],[74,158]];
            pts.forEach(([x, y], idx) => {
              const col = idx % 3 === 0 ? "#c9382a" : (idx % 3 === 1 ? "#246638" : "#d98829");
              leaves += `<ellipse cx="${x}" cy="${y}" rx="7.5" ry="4" transform="rotate(${(idx * 25 - 35)} ${x} ${y})" fill="${col}" />`;
            });
            return `<path d="M 10 176 Q 46 106 106 94 M 18 176 Q 62 132 108 136" fill="none" stroke="#4d351e" stroke-width="3.5" />${leaves}`;
          }
          if (m === 8) {
            return `<path d="M 7 177 L 7 118 Q 58 84 113 116 L 113 177 Z" fill="#181716" />
              <path d="M 22 146 Q 28 112 18 86 M 44 134 Q 50 100 42 74 M 74 134 Q 82 104 94 78 M 96 144 Q 102 116 108 92" fill="none" stroke="#e4c678" stroke-width="2.6" stroke-linecap="round" />`;
          }
          if (m === 9) {
            const mum = (cx, cy, r, c1, c2) => {
              let p = "";
              for (let a = 0; a < 360; a += 30) {
                const rad = (a * Math.PI) / 180;
                const px = (cx + Math.cos(rad) * r * 0.64).toFixed(1);
                const py = (cy + Math.sin(rad) * r * 0.64).toFixed(1);
                p += `<ellipse cx="${px}" cy="${py}" rx="${(r * 0.42).toFixed(1)}" ry="${(r * 0.2).toFixed(1)}" transform="rotate(${a} ${px} ${py})" fill="${a % 60 === 0 ? c1 : c2}" />`;
              }
              return `<g>${p}<circle cx="${cx}" cy="${cy}" r="${(r * 0.24).toFixed(1)}" fill="#f6c744" /></g>`;
            };
            return `<path d="M 22 177 L 44 116 M 94 177 L 78 122" stroke="#1e5e34" stroke-width="5" />
              <ellipse cx="26" cy="154" rx="14" ry="8" transform="rotate(-25 26 154)" fill="#246e3c" />
              <ellipse cx="94" cy="154" rx="14" ry="8" transform="rotate(25 94 154)" fill="#246e3c" />
              ${mum(42, 128, 21, "#d9342b", "#f2a93b")}${mum(82, 134, 19, "#f2b830", "#f7dc79")}
              ${v ? mum(62, 160, 15, "#c92b24", "#e86a42") : ""}`;
          }
          if (m === 10) {
            return `<path d="M 10 26 Q 58 40 112 20 M 44 32 Q 66 56 96 66" fill="none" stroke="#472a1a" stroke-width="4.5" />
              ${hanaMapleLeaf(32, 46, 1.05, "#c92820")}${hanaMapleLeaf(68, 42, 1.1, "#e05626")}
              ${hanaMapleLeaf(94, 62, 0.95, "#d49b28")}${hanaMapleLeaf(44, 82, 0.9, "#d93b26")}
              ${hanaMapleLeaf(84, 142, 1.0, "#c92820")}${hanaMapleLeaf(32, 150, 0.9, "#e67e22")}`;
          }
          if (m === 11) {
            const rain = `<g stroke="rgba(90,115,135,0.45)" stroke-width="1.2">
              <line x1="20" y1="12" x2="12" y2="170" /><line x1="48" y1="12" x2="40" y2="170" />
              <line x1="76" y1="12" x2="68" y2="170" /><line x1="104" y1="12" x2="96" y2="170" />
            </g>`;
            const willow = `<path d="M 10 12 Q 26 78 18 168 M 34 10 Q 52 74 44 166 M 66 10 Q 82 72 74 158 M 96 12 Q 106 72 98 156" fill="none" stroke="#2c6e3b" stroke-width="3" />`;
            return `${rain}${willow}`;
          }
          return `<path d="M 24 177 C 32 132 46 106 60 88 M 96 177 C 88 134 74 112 60 88" fill="none" stroke="#215430" stroke-width="6" />
            <ellipse cx="32" cy="144" rx="22" ry="15" transform="rotate(-18 32 144)" fill="#1d4d2c" />
            <ellipse cx="88" cy="144" rx="22" ry="15" transform="rotate(18 88 144)" fill="#1d4d2c" />
            <ellipse cx="60" cy="134" rx="20" ry="14" fill="#2a6b3d" />
            <g fill="#7c4ea8" stroke="#472269" stroke-width="0.9">
              <ellipse cx="42" cy="96" rx="7" ry="12" /><ellipse cx="60" cy="84" rx="8" ry="14" /><ellipse cx="78" cy="96" rx="7" ry="12" />
            </g>`;
        }

        function hanaMotifSvg(m, k) {
          if (m === 11 && k === "chaff") {
            return `<path d="M 72 14 L 46 74 L 68 74 L 38 150 L 92 66 L 68 66 Z" fill="#f7cf46" stroke="#fff6c2" stroke-width="1.5" />
              <circle cx="88" cy="138" r="14" fill="#c92b24" stroke="#f7cf46" stroke-width="2" />
              <circle cx="88" cy="138" r="5" fill="#1b1918" />`;
          }
          if (k !== "animal" && k !== "animal_cup") return "";
          if (m === 2) {
            return `<g transform="translate(58,64)">
              <ellipse cx="0" cy="0" rx="19" ry="11" fill="#5e7f34" />
              <circle cx="15" cy="-7" r="8" fill="#6f943f" />
              <polygon points="22,-8 31,-5 22,-2" fill="#d99a2b" />
              <circle cx="17" cy="-9" r="1.8" fill="#181512" />
              <path d="M -16 2 L -32 12 L -26 -2 Z" fill="#3f5920" />
            </g>`;
          }
          if (m === 4) {
            return `<g transform="translate(60,96)">
              <path d="M -30 -6 Q -6 -22 10 -4 Q 24 -16 34 -4 Q 14 4 4 6 Q -12 8 -30 -6 Z" fill="#46576b" />
              <path d="M -8 2 Q 2 14 14 4" fill="#e8e2d5" />
              <polygon points="10,-6 18,-10 14,-2" fill="#d99a2b" />
            </g>`;
          }
          if (m === 5) {
            return `<g>
              <polygon points="12,136 58,120 66,128 20,146" fill="#c79557" stroke="#5e3e1b" stroke-width="1.5" />
              <polygon points="48,144 106,126 112,136 54,156" fill="#d9ab6c" stroke="#5e3e1b" stroke-width="1.5" />
              <line x1="26" y1="142" x2="26" y2="174" stroke="#5e3e1b" stroke-width="4" />
              <line x1="88" y1="142" x2="88" y2="174" stroke="#5e3e1b" stroke-width="4" />
            </g>`;
          }
          if (m === 6) {
            const bfly = (x, y, rot, col) => `<g transform="translate(${x},${y}) rotate(${rot})">
              <ellipse cx="-10" cy="-6" rx="10" ry="7" fill="${col}" stroke="#3b1d0b" stroke-width="1" />
              <ellipse cx="10" cy="-6" rx="10" ry="7" fill="${col}" stroke="#3b1d0b" stroke-width="1" />
              <ellipse cx="-8" cy="6" rx="7" ry="5" fill="#f7cf52" stroke="#3b1d0b" stroke-width="1" />
              <ellipse cx="8" cy="6" rx="7" ry="5" fill="#f7cf52" stroke="#3b1d0b" stroke-width="1" />
              <ellipse cx="0" cy="0" rx="2.5" ry="9" fill="#2b1b12" />
            </g>`;
            return `${bfly(42, 54, -18, "#e87e24")}${bfly(82, 72, 16, "#f2a43b")}`;
          }
          if (m === 7) {
            return `<g transform="translate(62,132)">
              <ellipse cx="0" cy="0" rx="28" ry="17" fill="#5e3c24" stroke="#29170b" stroke-width="1.6" />
              <ellipse cx="-20" cy="4" rx="12" ry="9" fill="#4f311c" />
              <path d="M -30 4 L -36 -2 L -28 8 Z" fill="#faf3df" />
              <circle cx="-22" cy="0" r="2" fill="#18120c" />
              <path d="M -14 14 L -16 26 M -2 15 L -2 27 M 12 15 L 14 26 M 20 12 L 24 24" stroke="#382212" stroke-width="4" stroke-linecap="round" />
            </g>`;
          }
          if (m === 8) {
            const goose = (x, y, s) => `<path transform="translate(${x},${y}) scale(${s})" d="M -18 2 Q -8 -10 0 0 Q 8 -10 18 2 Q 8 -3 0 4 Q -8 -3 -18 2 Z" fill="#1d1b1a" />`;
            return `${goose(36, 46, 1.05)}${goose(64, 62, 1.0)}${goose(86, 42, 0.95)}`;
          }
          if (m === 9) {
            return `<g transform="translate(60,72)">
              <ellipse cx="0" cy="0" rx="28" ry="18" fill="#c9231d" stroke="#f7cf52" stroke-width="2.5" />
              <ellipse cx="0" cy="0" rx="21" ry="13" fill="#e03a2f" />
              <text x="0" y="6" text-anchor="middle" fill="#fce494" font-family="Georgia,serif" font-size="16" font-weight="900">寿</text>
            </g>`;
          }
          if (m === 10) {
            return `<g transform="translate(60,126)">
              <ellipse cx="2" cy="6" rx="22" ry="13" fill="#b36c2e" stroke="#4f2a10" stroke-width="1.3" />
              <rect x="-18" y="-16" width="8" height="24" rx="4" fill="#b36c2e" />
              <ellipse cx="-14" cy="-18" rx="9" ry="6" fill="#c77d38" />
              <path d="M -16 -24 L -22 -36 M -12 -24 L -6 -36" stroke="#4f2a10" stroke-width="2.2" stroke-linecap="round" />
              <circle cx="-16" cy="-18" r="1.6" fill="#1a120a" />
              <circle cx="0" cy="4" r="2" fill="#f7e3ab" /><circle cx="9" cy="2" r="2" fill="#f7e3ab" /><circle cx="6" cy="9" r="2" fill="#f7e3ab" />
              <path d="M -12 16 L -14 34 M -2 17 L -2 34 M 12 17 L 14 34 M 20 15 L 22 34" stroke="#6e3e18" stroke-width="3.4" stroke-linecap="round" />
            </g>`;
          }
          if (m === 11) {
            return `<g transform="translate(64,86)">
              <path d="M -26 -8 Q -4 -22 8 -2 Q 22 -14 30 -6 Q 12 6 2 8 L -10 22 L -4 6 Q -18 4 -26 -8 Z" fill="#1d222b" />
              <ellipse cx="2" cy="2" rx="7" ry="4" fill="#f5efe2" />
              <circle cx="10" cy="-2" r="2.2" fill="#c92b24" />
            </g>`;
          }
          return "";
        }

        function hanaRibbonSvg(m, k) {
          if (!k.startsWith("ribbon")) return "";
          const isBlue = k === "ribbon_blue";
          const isPoetry = k === "ribbon_poetry";
          const fill = isBlue ? "#22468a" : "#c62824";
          const stroke = isBlue ? "#9dc0f5" : "#f7d582";
          const x = m % 2 === 0 ? 44 : 48;
          const poetryMarks = isPoetry
            ? `<g fill="none" stroke="#1d1410" stroke-width="2.2" stroke-linecap="round">
                <path d="M ${x + 12} 42 Q ${x + 18} 48 ${x + 11} 54" />
                <path d="M ${x + 10} 62 L ${x + 20} 66 M ${x + 16} 58 Q ${x + 12} 70 ${x + 18} 76" />
                <path d="M ${x + 14} 84 Q ${x + 9} 92 ${x + 18} 96" />
                <path d="M ${x + 12} 104 Q ${x + 19} 110 ${x + 13} 118" />
              </g>`
            : `<rect x="${x + 5}" y="34" width="18" height="92" rx="1" fill="none" stroke="${stroke}" stroke-width="1" opacity="0.65" />`;
          return `<g transform="rotate(${m % 2 === 0 ? -7 : 6} ${x + 14} 82)">
            <rect x="${x}" y="28" width="28" height="104" rx="2" fill="${fill}" stroke="${stroke}" stroke-width="1.8" />
            ${poetryMarks}
          </g>`;
        }
    """
  end
end
