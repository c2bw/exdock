// Shows the value under the pointer or the arrow keys. The chart itself is drawn by the server.
// Each point is [x of 1000, y of 100, value, peak, time], with the last three as text.
export const MetricChart = {
  mounted() {
    this.index = null
    this.read()
    this.el.addEventListener("pointermove", event => this.showNearest(event))
    this.el.addEventListener("pointerdown", event => this.showNearest(event))
    this.el.addEventListener("pointerleave", () => this.hide())
    this.el.addEventListener("blur", () => this.hide())
    this.el.addEventListener("keydown", event => this.move(event))
  },

  updated() {
    this.read()
    this.hide()
  },

  read() {
    this.points = JSON.parse(this.el.dataset.points)
  },

  showNearest(event) {
    const box = this.el.getBoundingClientRect()
    const x = (event.clientX - box.left) / box.width * 1000
    let low = 0
    let high = this.points.length - 1
    while (high - low > 1) {
      const middle = (low + high) >> 1
      if (this.points[middle][0] < x) low = middle
      else high = middle
    }
    this.show(x - this.points[low][0] < this.points[high][0] - x ? low : high)
  },

  move(event) {
    const last = this.points.length - 1
    const current = this.index ?? last + 1
    const target = {ArrowLeft: current - 1, ArrowRight: current + 1, Home: 0, End: last}[event.key]
    if (target === undefined) return
    event.preventDefault()
    this.show(Math.min(Math.max(target, 0), last))
  },

  show(index) {
    const [x, y, value, peak, time] = this.points[index]
    const readout = this.el.querySelector(".metric-chart-readout")
    const tooltip = readout.querySelector("[data-role=tooltip]")
    const [valueText, peakText, timeText] = tooltip.children
    this.index = index
    readout.style.setProperty("--x", `${x / 10}%`)
    readout.style.setProperty("--y", `${y}%`)
    tooltip.dataset.side = x > 500 ? "left" : "right"
    valueText.textContent = value
    peakText.textContent = peak === value ? "" : `peak ${peak}`
    timeText.textContent = time
    readout.hidden = false
  },

  hide() {
    this.index = null
    this.el.querySelector(".metric-chart-readout").hidden = true
  },
}
