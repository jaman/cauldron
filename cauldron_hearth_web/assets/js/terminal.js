import {Socket} from "phoenix"
import {Terminal} from "@xterm/xterm"
import {FitAddon} from "@xterm/addon-fit"
import {ImageAddon} from "@xterm/addon-image"

function measured(term, el) {
  return {columns: term.cols, rows: term.rows, width: Math.round(el.clientWidth), height: Math.round(el.clientHeight)}
}

export const PlayTerminal = {
  mounted() {
    const term = new Terminal({
      allowProposedApi: true,
      cursorBlink: false,
      fontFamily: "Menlo, Monaco, 'DejaVu Sans Mono', monospace",
      fontSize: 13,
      scrollback: 0,
      windowOptions: {getWinSizePixels: true, getCellSizePixels: true, getWinSizeChars: true}
    })
    const fit = new FitAddon()
    term.loadAddon(fit)
    term.loadAddon(new ImageAddon({sixelSupport: true, sixelScrolling: false, iipSupport: true}))
    term.open(this.el)
    fit.fit()

    const socket = new Socket("/terminal", {})
    socket.connect()
    const open = () => {
      const channel = socket.channel("terminal:play", measured(term, this.el))
      channel.on("out", payload => term.write(new Uint8Array(payload)))
      channel.on("closed", () => {
        this.closed = true
        term.reset()
        term.write("\x1b[2mThe game's terminal closed. Press Enter to open it again.\x1b[0m\r\n")
      })
      channel.join()
      this.closed = false
      this.channel = channel
    }
    open()

    term.onData(data => {
      if (!this.closed) this.channel.push("in", {data})
      else if (data === "\r") { this.channel.leave(); term.reset(); open() }
    })
    term.onBinary(data => { if (!this.closed) this.channel.push("in", {bytes: Array.from(data, c => c.charCodeAt(0) & 255)}) })
    term.onResize(() => { if (!this.closed) this.channel.push("size", measured(term, this.el)) })

    this.resizing = new ResizeObserver(() => fit.fit())
    this.resizing.observe(this.el)
    this.handleEvent("play_focus", () => term.focus())
    term.focus()

    this.term = term
    this.socket = socket
  },
  destroyed() {
    this.resizing.disconnect()
    this.channel.leave()
    this.socket.disconnect()
    this.term.dispose()
  }
}
