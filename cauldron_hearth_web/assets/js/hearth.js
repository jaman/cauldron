import "phoenix_html"
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {Scene} from "./scene"
import {Code} from "./code"
import {Keys} from "./keys"
import {Picture} from "./atlas"
import {PlayFrame} from "./play"
import {PlayTerminal} from "./terminal"

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")

const liveSocket = new LiveSocket("/live", Socket, {
  params: {_csrf_token: csrfToken},
  hooks: {Scene, Code, Keys, Picture, PlayFrame, PlayTerminal}
})

document.addEventListener("dragstart", event => {
  const kind = event.target.closest && event.target.closest("[data-kind]")
  if (kind && kind.dataset.kind) {
    event.dataTransfer.setData("text/hearth-kind", kind.dataset.kind)
    event.dataTransfer.effectAllowed = "copy"
  }
})

window.addEventListener("hearth:fill", event => {
  const input = event.target
  const value = event.detail.value
  input.value = value
  input.focus()
  const gap = value.indexOf(" ")
  input.setSelectionRange(gap < 0 ? value.length : gap + 1, value.length)
  input.dispatchEvent(new Event("input", {bubbles: true}))
})

liveSocket.connect()
window.liveSocket = liveSocket
