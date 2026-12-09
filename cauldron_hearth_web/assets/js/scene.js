import {loadAtlas, drawPicture, paintChips} from "./atlas"

const SNAP = 0.1

function color(name, fallback) {
  const value = getComputedStyle(document.documentElement).getPropertyValue("--" + name).trim()
  return value || fallback
}

function snapped(value, free) {
  return free ? Math.round(value * 100) / 100 : Math.round(value / SNAP) * SNAP
}

export const Scene = {
  mounted() {
    this.canvas = document.createElement("canvas")
    this.el.appendChild(this.canvas)
    this.context = this.canvas.getContext("2d")
    this.view = null
    this.atlas = null
    this.selected = null
    this.brush = null
    this.scale = 2
    this.pan = {x: 16, y: 16}
    this.fitted = false
    this.looked = false
    this.gesture = null
    this.moved = {}
    this.painted = null
    this.space = false

    this.handleEvent("scene", ({view, atlas, index, selected}) => {
      this.view = view
      this.selected = selected
      this.moved = {}
      loadAtlas(atlas, index).then(loaded => {
        this.atlas = loaded
        paintChips()
        if (!this.fitted) this.fit()
        this.draw()
      })
    })
    this.handleEvent("scene:select", ({id}) => { this.selected = id; this.draw() })
    this.handleEvent("scene:brush", ({key}) => { this.brush = key || null; this.canvas.style.cursor = this.brush ? "crosshair" : "default"; this.draw() })

    this.resize = new ResizeObserver(() => this.sized())
    this.resize.observe(this.el)
    this.canvas.addEventListener("pointerdown", event => this.down(event))
    this.canvas.addEventListener("pointermove", event => this.over(event))
    this.canvas.addEventListener("pointerup", event => this.up(event))
    this.canvas.addEventListener("wheel", event => this.wheel(event), {passive: false})
    this.el.addEventListener("dragover", event => { event.preventDefault(); event.dataTransfer.dropEffect = "copy" })
    this.el.addEventListener("drop", event => this.dropped(event))
    this.keydown = event => {
      if (event.target.closest("input, textarea, .cm-editor")) return
      if (event.code === "Space") this.space = true
      if (event.key === "f" || event.key === "F") { this.looked = false; this.fit(); this.draw() }
      if (event.key === "v" || event.key === "V") this.pushEvent("brush", {key: ""})
      if ((event.key === "b" || event.key === "B") && !this.brush) {
        const first = document.querySelector(".swatch")
        if (first) first.click()
      }
    }
    this.keyup = event => { if (event.code === "Space") this.space = false }
    window.addEventListener("keydown", this.keydown)
    window.addEventListener("keyup", this.keyup)
    this.sized()
  },

  destroyed() {
    this.resize.disconnect()
    window.removeEventListener("keydown", this.keydown)
    window.removeEventListener("keyup", this.keyup)
  },

  sized() {
    const ratio = window.devicePixelRatio || 1
    const {width, height} = this.el.getBoundingClientRect()
    this.canvas.width = Math.max(1, Math.floor(width * ratio))
    this.canvas.height = Math.max(1, Math.floor(height * ratio))
    this.canvas.style.width = width + "px"
    this.canvas.style.height = height + "px"
    this.ratio = ratio
    if (this.view && !this.looked) this.fit()
    this.draw()
  },

  tile() { return (this.view && this.view.tile) || 32 },
  unit() { return this.tile() * this.scale },

  fit() {
    if (!this.view) return
    const {width, height} = this.el.getBoundingClientRect()
    const [columns, rows] = this.view.size
    this.scale = Math.max(0.25, Math.min((width - 24) / (columns * this.tile()), (height - 24) / (rows * this.tile())))
    this.pan = {x: (width - columns * this.unit()) / 2, y: (height - rows * this.unit()) / 2}
    this.fitted = true
  },

  toWorld(event) {
    const rect = this.canvas.getBoundingClientRect()
    return {x: (event.clientX - rect.left - this.pan.x) / this.unit(), y: (event.clientY - rect.top - this.pan.y) / this.unit()}
  },

  placeOf(thing) {
    const at = this.moved[thing.id] || thing.at
    const unit = this.unit()
    if (thing.picture) {
      const [width, height] = thing.picture.size
      const corner = [thing.picture.corner[0] + at[0] - thing.at[0], thing.picture.corner[1] + at[1] - thing.at[1]]
      return {x: corner[0], y: corner[1], w: width * this.scale / unit, h: height * this.scale / unit}
    }
    return {x: at[0] - 0.4, y: at[1] - 0.4, w: 0.8, h: 0.8}
  },

  hit(world) {
    if (!this.view) return null
    const things = [...this.view.things].sort((a, b) => (b.moved || b.at)[1] - (a.moved || a.at)[1])
    for (const thing of things) {
      const box = this.placeOf(thing)
      if (world.x >= box.x && world.x <= box.x + box.w && world.y >= box.y && world.y <= box.y + box.h) return {type: "thing", item: thing}
    }
    for (const point of this.view.points) {
      const at = this.moved[point.id] || point.at
      if (Math.hypot(world.x - at[0], world.y - at[1]) < 0.35) return {type: "point", item: point}
    }
    for (const zone of this.view.zones) {
      const [x1, y1, x2, y2] = zone.box
      if (world.x >= x1 && world.x <= x2 && world.y >= y1 && world.y <= y2) return {type: "zone", item: zone}
    }
    return null
  },

  layerOf(key) {
    return this.view && this.view.layers.find(layer => layer.legend.some(tile => tile.key === key))
  },

  down(event) {
    if (!this.view) return
    this.canvas.setPointerCapture(event.pointerId)
    this.el.focus()
    const world = this.toWorld(event)
    if (this.space || event.button === 1) {
      this.looked = true
      this.gesture = {type: "pan", start: {x: event.clientX, y: event.clientY}, pan: {...this.pan}}
      return
    }
    if (this.brush) {
      const layer = this.layerOf(this.brush)
      if (!layer) return
      this.painted = {layer, cells: new Map(), last: null}
      this.gesture = {type: "paint"}
      this.paintAt(world)
      return
    }
    const found = this.hit(world)
    if (!found) {
      this.selected = null
      this.pushEvent("deselect", {})
      this.draw()
      return
    }
    this.selected = found.item.id
    this.pushEvent("select", {id: found.item.id})
    if (found.type === "thing" || found.type === "point") {
      this.gesture = {type: found.type, item: found.item, start: world, moved: false}
    }
    this.draw()
  },

  over(event) {
    if (!this.gesture) return
    if (this.gesture.type === "pan") {
      this.pan = {x: this.gesture.pan.x + event.clientX - this.gesture.start.x, y: this.gesture.pan.y + event.clientY - this.gesture.start.y}
      this.draw()
      return
    }
    const world = this.toWorld(event)
    if (this.gesture.type === "paint") {
      this.paintAt(world)
      return
    }
    let dx = world.x - this.gesture.start.x
    let dy = world.y - this.gesture.start.y
    if (event.shiftKey) { if (Math.abs(dx) > Math.abs(dy)) dy = 0; else dx = 0 }
    const at = this.gesture.item.at
    this.moved[this.gesture.item.id] = [snapped(at[0] + dx, event.altKey), snapped(at[1] + dy, event.altKey)]
    this.gesture.moved = Math.abs(dx) + Math.abs(dy) > 0.02
    this.draw()
  },

  up(event) {
    const gesture = this.gesture
    this.gesture = null
    if (!gesture) return
    if (gesture.type === "paint" && this.painted) {
      const cells = [...this.painted.cells.entries()].map(([place, key]) => { const [column, row] = place.split(",").map(Number); return [column, row, key] })
      if (cells.length > 0) this.pushEvent("paint", {id: this.painted.layer.id, cells})
      return
    }
    if ((gesture.type === "thing" || gesture.type === "point") && gesture.moved) {
      const [x, y] = this.moved[gesture.item.id]
      this.pushEvent(gesture.type === "thing" ? "move_thing" : "move_point", {id: gesture.item.id, x, y})
    }
  },

  paintAt(world) {
    const column = Math.floor(world.x)
    const row = Math.floor(world.y)
    const last = this.painted.last || {column, row}
    const steps = Math.max(Math.abs(column - last.column), Math.abs(row - last.row))
    for (let step = 1; step <= steps; step++) {
      this.paintCell(Math.round(last.column + (column - last.column) * step / steps), Math.round(last.row + (row - last.row) * step / steps))
    }
    if (steps === 0) this.paintCell(column, row)
    this.painted.last = {column, row}
    this.draw()
  },

  paintCell(column, row) {
    const layer = this.painted.layer
    const [columns, rows] = this.view.size
    if (row < 0 || row >= rows || column < 0 || column >= columns) return
    while (layer.rows.length <= row) layer.rows.push("")
    const line = layer.rows[row].padEnd(column + 1, " ")
    if (line[column] === this.brush) return
    this.painted.cells.set(column + "," + row, this.brush)
    layer.rows[row] = line.slice(0, column) + this.brush + line.slice(column + 1)
  },

  wheel(event) {
    event.preventDefault()
    this.looked = true
    const rect = this.canvas.getBoundingClientRect()
    const mouse = {x: event.clientX - rect.left, y: event.clientY - rect.top}
    const before = this.toWorld(event)
    const factor = Math.exp(-event.deltaY * 0.0015)
    this.scale = Math.min(12, Math.max(0.2, this.scale * factor))
    this.pan = {x: mouse.x - before.x * this.unit(), y: mouse.y - before.y * this.unit()}
    this.draw()
  },

  dropped(event) {
    event.preventDefault()
    const kind = event.dataTransfer.getData("text/hearth-kind")
    if (!kind) return
    const world = this.toWorld(event)
    this.pushEvent("place", {kind, x: snapped(world.x, event.altKey), y: snapped(world.y, event.altKey)})
  },

  draw() {
    const context = this.context
    if (!context) return
    const ratio = this.ratio || 1
    context.setTransform(ratio, 0, 0, ratio, 0, 0)
    context.imageSmoothingEnabled = false
    context.fillStyle = color("canvas", "#1e1e2e")
    context.fillRect(0, 0, this.canvas.width, this.canvas.height)
    if (!this.view) return
    const unit = this.unit()
    const [columns, rows] = this.view.size
    context.fillStyle = color("panel", "#313244")
    context.fillRect(this.pan.x, this.pan.y, columns * unit, rows * unit)
    if (this.atlas) this.drawTiles(context, unit)
    this.drawZones(context, unit)
    if (this.atlas) this.drawThings(context, unit)
    this.drawPoints(context, unit)
  },

  drawTiles(context, unit) {
    for (const layer of this.view.layers) {
      const names = Object.fromEntries(layer.legend.map(tile => [tile.key, tile.atlas]))
      layer.rows.forEach((row, y) => {
        for (let x = 0; x < row.length; x++) {
          const name = names[row[x]]
          if (name) drawPicture(context, this.atlas, name, this.pan.x + x * unit, this.pan.y + y * unit, unit + 0.5, unit + 0.5)
        }
      })
    }
  },

  drawThings(context, unit) {
    const things = [...this.view.things].sort((a, b) => (this.moved[a.id] || a.at)[1] - (this.moved[b.id] || b.at)[1])
    for (const thing of things) {
      const box = this.placeOf(thing)
      const x = this.pan.x + box.x * unit
      const y = this.pan.y + box.y * unit
      const drawn = thing.picture && drawPicture(context, this.atlas, thing.picture.atlas, x, y, box.w * unit, box.h * unit)
      if (!drawn) {
        context.fillStyle = color("object", "#89b4fa")
        context.beginPath()
        context.arc(x + box.w * unit / 2, y + box.h * unit / 2, box.w * unit / 2, 0, Math.PI * 2)
        context.fill()
      }
      if (thing.id === this.selected) {
        context.strokeStyle = color("selected", "#89b4fa")
        context.lineWidth = 2
        context.strokeRect(x - 2, y - 2, box.w * unit + 4, box.h * unit + 4)
        this.label(context, thing.name, x, y - 6)
      }
    }
  },

  drawPoints(context, unit) {
    for (const point of this.view.points) {
      const at = this.moved[point.id] || point.at
      const x = this.pan.x + at[0] * unit
      const y = this.pan.y + at[1] * unit
      const on = point.id === this.selected
      context.fillStyle = on ? color("selected", "#89b4fa") : color("look", "#f9e2af")
      context.beginPath()
      context.moveTo(x, y - 6); context.lineTo(x + 6, y); context.lineTo(x, y + 6); context.lineTo(x - 6, y)
      context.closePath()
      context.fill()
      if (on || this.scale > 1.5) this.label(context, point.name, x + 8, y - 8)
    }
  },

  drawZones(context, unit) {
    for (const zone of this.view.zones) {
      const [x1, y1, x2, y2] = zone.box
      const on = zone.id === this.selected
      context.strokeStyle = on ? color("selected", "#89b4fa") : color("sensor", "#94e2d5")
      context.lineWidth = on ? 2 : 1
      context.setLineDash([6, 4])
      context.strokeRect(this.pan.x + x1 * unit, this.pan.y + y1 * unit, (x2 - x1) * unit, (y2 - y1) * unit)
      context.setLineDash([])
      this.label(context, zone.name, this.pan.x + x1 * unit + 4, this.pan.y + y1 * unit + 14)
    }
  },

  label(context, text, x, y) {
    context.font = "12px system-ui, sans-serif"
    const width = context.measureText(text).width
    context.fillStyle = color("panel", "#313244")
    context.fillRect(x - 3, y - 12, width + 6, 16)
    context.fillStyle = color("text", "#cdd6f4")
    context.fillText(text, x, y)
  }
}
