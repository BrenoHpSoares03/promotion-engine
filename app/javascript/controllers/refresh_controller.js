import { Controller } from "@hotwired/stimulus"

// Loads a frame again every few seconds, but only while someone can see it.
export default class extends Controller {
  static values = { every: { type: Number, default: 2000 } }

  connect() {
    this.timer = setInterval(() => {
      if (!document.hidden && !this.element.hasAttribute("busy")) this.element.reload()
    }, this.everyValue)
  }

  disconnect() {
    clearInterval(this.timer)
  }
}
