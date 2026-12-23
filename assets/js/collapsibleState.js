const storageKey = (id) => `exdock:details:${id}`

// Keeps a <details> the way the user left it. The server does not know whether
// it is open, so each live update would otherwise reset it. Until the user opens
// or closes it, the `open` attribute from the server decides.
export const CollapsibleState = {
  mounted() {
    this.restore()
    this.onToggle = () => this.remember()
    this.el.addEventListener("toggle", this.onToggle)
  },

  // The toggle event is delayed, so an update can arrive before it.
  beforeUpdate() {
    this.remember()
  },

  updated() {
    this.restore()
  },

  destroyed() {
    this.el.removeEventListener("toggle", this.onToggle)
  },

  // The event also fires when the server opens it. Only a difference from what
  // was last applied here is a choice of the user.
  remember() {
    if (this.el.open === this.applied) return
    this.applied = this.el.open
    sessionStorage.setItem(storageKey(this.el.id), String(this.el.open))
  },

  restore() {
    const stored = sessionStorage.getItem(storageKey(this.el.id))
    if (stored !== null) this.el.open = stored === "true"
    this.applied = this.el.open
  },
}
