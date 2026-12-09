function typing(target) {
  return target.closest && target.closest("input, textarea, select, [contenteditable], .cm-editor")
}

export const Keys = {
  mounted() {
    this.keydown = event => {
      const mod = event.metaKey || event.ctrlKey
      const key = event.key.toLowerCase()
      const send = name => { event.preventDefault(); this.pushEvent("key", {key: name}) }

      if (mod && key === "s") return send("save")
      if (mod && key === "z" && event.shiftKey) return send("redo")
      if (mod && key === "y") return send("redo")
      if (mod && key === "z") return send("undo")
      if (mod && key === "k") return send("commands")
      if (mod && key === "j") return send("toggle_code")
      if (event.key === "F5") return send("play")

      if (typing(event.target)) {
        if (event.key === "Escape" && event.target.tagName === "INPUT") {
          event.target.value = event.target.defaultValue
          event.target.blur()
        }
        return
      }
      if (mod || event.altKey) return
      if (["1", "2", "3", "4"].includes(event.key)) return send("workspace:" + ["scene", "rules", "code", "play"][Number(event.key) - 1])
      if (event.key === "?") return send("keys")
      if (event.key === "Escape") return send("escape")
      if (event.key === "Delete" || event.key === "Backspace") return send("delete")
    }
    window.addEventListener("keydown", this.keydown)
  },
  destroyed() { window.removeEventListener("keydown", this.keydown) }
}
