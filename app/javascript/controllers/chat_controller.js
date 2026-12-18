import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["message", "report", "scrollArea", "typing", "composer"]

  messageTargetConnected(message) {
    if (this.hasScrollAreaTarget && message === this.messageTargets.at(-1)) {
      this.scrollAreaTarget.scrollTop = this.scrollAreaTarget.scrollHeight
    }
  }

  reportTargetConnected() {
    requestAnimationFrame(() => {
      if (this.hasScrollAreaTarget) {
        this.scrollAreaTarget.scrollTop = this.scrollAreaTarget.scrollHeight
      }
    })
  }

  composerTargetConnected() {
    this.hideTyping()
  }

  showTyping() {
    if (this.hasTypingTarget) {
      this.typingTarget.hidden = false
    }

    if (this.hasScrollAreaTarget) {
      this.scrollAreaTarget.scrollTop = this.scrollAreaTarget.scrollHeight
    }
  }

  hideTyping() {
    if (this.hasTypingTarget) {
      this.typingTarget.hidden = true
    }
  }

  submitOnEnter(event) {
    if (event.key !== "Enter" || event.shiftKey || event.isComposing ||
        event.keyCode === 229 || event.altKey || event.ctrlKey || event.metaKey) return

    event.preventDefault()
    const field = event.currentTarget
    const form = field.form
    if (event.repeat || !field.value.trim() || !form) return

    const button = form.querySelector('button[type="submit"]')
    if (button?.disabled) return

    form.requestSubmit(button ?? undefined)
  }
}
