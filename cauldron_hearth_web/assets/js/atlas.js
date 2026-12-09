const loaded = new Map()

export function loadAtlas(sheetUrl, indexUrl) {
  const key = sheetUrl + "|" + indexUrl
  if (!loaded.has(key)) {
    const sheet = new Promise((resolve, reject) => {
      const image = new Image()
      image.onload = () => resolve(image)
      image.onerror = reject
      image.src = sheetUrl
    })
    const index = fetch(indexUrl).then(response => response.json())
    loaded.set(key, Promise.all([sheet, index]).then(([image, index]) => ({image, index})))
    window.hearthAtlas = loaded.get(key)
  }
  return loaded.get(key)
}

export function frameOf(atlas, name, frame = 0) {
  const art = atlas.index.arts[name]
  if (!art) return null
  const frames = art.frames || []
  return frames[frame] || frames[0] || null
}

export function drawPicture(context, atlas, name, x, y, width, height) {
  const rect = frameOf(atlas, name)
  if (!rect) return false
  context.drawImage(atlas.image, rect[0], rect[1], rect[2], rect[3], x, y, width, height)
  return true
}

function paintChip(canvas) {
  if (!window.hearthAtlas) return
  window.hearthAtlas.then(atlas => {
    const rect = frameOf(atlas, canvas.dataset.atlas)
    const context = canvas.getContext("2d")
    context.imageSmoothingEnabled = false
    context.clearRect(0, 0, canvas.width, canvas.height)
    if (!rect) return
    const scale = Math.min(canvas.width / rect[2], canvas.height / rect[3])
    const width = rect[2] * scale
    const height = rect[3] * scale
    context.drawImage(atlas.image, rect[0], rect[1], rect[2], rect[3], (canvas.width - width) / 2, canvas.height - height, width, height)
  })
}

export const Picture = {
  mounted() { paintChip(this.el) },
  updated() { paintChip(this.el) }
}

export function paintChips() {
  document.querySelectorAll("canvas[data-atlas]").forEach(paintChip)
}
