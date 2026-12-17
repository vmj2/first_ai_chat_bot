import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "preview"]

  connect() {
    this.update()
  }

  update() {
    const amount = parseInt(this.inputTarget.value, 10)
    this.previewTarget.textContent = amount > 0 ? `= $${amount.toLocaleString("es-CL")}` : ""
  }
}
