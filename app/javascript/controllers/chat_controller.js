import { Controller } from "@hotwired/stimulus"
import { extractSlip } from "payslip"

export default class extends Controller {
  static targets = ["message", "report", "scrollArea", "field", "slip", "file", "status"]

  busy() {
    this.pending = true
    this.restoreFocus = document.activeElement === this.fieldTarget
    this.fieldTarget.closest(".chat-composer").setAttribute("aria-busy", "true")
  }

  ready(event) {
    this.pending = false
    if (this.hasFieldTarget) {
      this.fieldTarget.closest(".chat-composer").removeAttribute("aria-busy")
      this.fieldTarget.readOnly = false
      if (event?.detail?.error) {
        this.statusTarget.textContent = this.slipTarget.value ?
          "No se pudo enviar. Revisa la conexión y vuelve a adjuntar la liquidación." :
          "No se pudo enviar. Revisa la conexión e inténtalo otra vez."
        if (this.slipTarget.value) this.fieldTarget.value = ""
      }
      this.slipTarget.value = ""
    }
  }

  fieldTargetConnected(field) {
    this.pending = false
    if (this.restoreFocus) field.focus({ preventScroll: true })
    this.restoreFocus = false
  }

  reply(event) {
    if (this.pending) return
    const trigger = event.currentTarget
    trigger.closest("details")?.removeAttribute("open")
    this.fieldTarget.value = trigger.dataset.reply
    this.fieldTarget.form.requestSubmit()
  }

  attach() {
    if (!this.pending) this.fileTarget.click()
  }

  async read() {
    const file = this.fileTarget.files[0]
    this.fileTarget.value = ""
    if (!file || this.pending) return
    const field = this.fieldTarget
    this.busy()
    field.readOnly = true
    this.statusTarget.textContent = "Leyendo la liquidación en este dispositivo…"
    try {
      const slip = await extractSlip(file)
      if (!field.isConnected || field !== this.fieldTarget) return
      this.slipTarget.value = JSON.stringify(slip)
      field.value = "Adjunté una liquidación en PDF."
      this.statusTarget.textContent = "Completando los datos de la liquidación…"
      field.form.requestSubmit()
    } catch (error) {
      if (!field.isConnected || field !== this.fieldTarget) return
      this.ready()
      this.statusTarget.textContent = error.name === "PasswordException" ? "PDF protegido. Escribe «Ingresar a mano»." :
        /^(Usa |El PDF |Selecciona )/.test(error.message) ? error.message :
        "No pude leer el archivo. Prueba otro PDF o escribe «Ingresar a mano»."
    }
  }

  messageTargetConnected(message) {
    if (message === this.messageTargets.at(-1)) this.showLatest()
  }

  reportTargetConnected() {
    this.showLatest()
  }

  showLatest() {
    // Turbo also replaces the composer. Wait for its new height before scrolling.
    cancelAnimationFrame(this.scrollFrame)
    this.scrollFrame = requestAnimationFrame(() => {
      if (!this.hasScrollAreaTarget) return
      const area = this.scrollAreaTarget
      const result = this.hasReportTarget && this.reportTarget.querySelector(".chat-result")
      if (result) {
        area.scrollTop += result.getBoundingClientRect().top - area.getBoundingClientRect().top - 18
      } else {
        area.scrollTop = area.scrollHeight
      }
    })
  }

  disconnect() {
    cancelAnimationFrame(this.scrollFrame)
  }

  submitOnEnter(event) {
    if (event.key !== "Enter" || event.shiftKey || event.isComposing ||
        event.keyCode === 229 || event.altKey || event.ctrlKey || event.metaKey) return

    event.preventDefault()
    const field = event.currentTarget
    const form = field.form
    if (this.pending || event.repeat || !field.value.trim() || !form) return

    const button = form.querySelector('button[type="submit"]')
    if (button?.disabled) return

    form.requestSubmit(button ?? undefined)
  }
}
