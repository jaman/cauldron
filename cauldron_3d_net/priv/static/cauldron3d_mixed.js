import { draw } from "./cauldron3d.js";

/**
 * The browser side of `Cauldron3D.Net.Mixed` for the game pages (`cauldron.js`): a 3D
 * scene is drawn on a canvas behind the page's own, shown while the page's canvas is see
 * through and hidden otherwise; the page draws its own canvas as it does without a
 * drawer (`flat`). The page's own canvas reports the pane, in tiles, for
 * both kinds of scene.
 */
window.CauldronDrawer = {
  mount(canvas) {
    const view = document.createElement("canvas");
    const parent = canvas.parentElement;
    if (getComputedStyle(parent).position === "static") parent.style.position = "relative";
    view.style.cssText = "position:absolute;inset:0;width:100%;height:100%;display:none";
    canvas.style.position = "relative";
    parent.insertBefore(view, canvas);
    const scene = draw(view);
    return {
      events: {
        changes: (payload) => scene.apply(payload instanceof ArrayBuffer ? payload : payload.buffer),
        see_through: (payload) => {
          const on = !!(payload && payload.on);
          view.style.display = on ? "block" : "none";
          canvas.style.background = on ? "transparent" : "";
          if (on) scene.resize();
        }
      },
      flat: true,
      stop: () => scene.stop()
    };
  }
};
