export const PlayFrame = {
  mounted() {
    this.focusGame = () => {
      if (document.activeElement && document.activeElement !== this.el && document.activeElement.blur) document.activeElement.blur()
      this.el.focus()
    }
    this.el.addEventListener("load", this.focusGame)
    this.handleEvent("play_focus", this.focusGame)
    this.handleEvent("play_options", ({options}) => {
      if (this.el.contentWindow) this.el.contentWindow.postMessage({cauldron: "options", options}, "*")
    })
    this.focusGame()
  },
  destroyed() { this.el.removeEventListener("load", this.focusGame) }
}
