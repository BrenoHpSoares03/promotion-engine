import { Controller } from "@hotwired/stimulus"

// Shows only the fields of the chosen kind of offer. Without JavaScript every field shows, and the form still works.
export default class extends Controller {
  static targets = ["kind", "field"]

  connect() {
    this.show()
  }

  show() {
    const kind = this.kindTarget.value
    for (const field of this.fieldTargets) {
      const used = field.dataset.kinds.split(" ").includes(kind)
      field.hidden = !used
      for (const input of field.querySelectorAll("input")) input.disabled = !used
    }
  }
}
