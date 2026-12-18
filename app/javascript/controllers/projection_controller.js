import { Controller } from "@hotwired/stimulus"
import { estimate, isPay, LABELS, MONTHS, TABLES } from "payroll"
import { extractSlip } from "payslip"

const clp = value => "$" + value.toLocaleString("es-CL")
const hints = {
  salary: "Usa la base tributable después de cotizaciones. No uses el sueldo líquido ni el imponible previsional.",
  rate: "Ingresa la nueva base mensual completa desde este mes. Si ya tienes la liquidación, regístrala en su lugar.",
  bonus: "Solo la parte tributable adicional de este mes, fuera de las liquidaciones ingresadas. Si dejas la retención en blanco se estima la diferencia del impuesto mensual.",
  interest: "Usa el interés real positivo anual actualizado del certificado bancario. Revisa la exención de 20 UTM si solo tienes sueldos e intereses.",
  dividend: "Solo base afecta a IGC ya determinada, con el incremento si corresponde. Si hay restitución o créditos sin derecho a devolución, este cálculo no cubre tu caso.",
  gain: "Usa solo el mayor valor realizado afecto al IGC. No ingreses el precio de venta ni plusvalías sin realizar. Confirma el régimen y la fecha con tu intermediario.",
  other: "Ingresa la renta neta anual afecta a IGC según tu certificado. No incluyas capital aportado ni montos ya declarados.",
  excluded: "Solo para seguimiento. No se incorpora al IGC. Si aplica un impuesto separado, revísalo aparte. Confirma la clasificación en tu certificado."
}

function pesos(text) {
  const clean = text.trim().replace(/^\$\s*/, "")
  if (!/^(?:\d+|\d{1,3}(?:\.\d{3})+)$/.test(clean)) throw new Error("Usa pesos enteros, con o sin puntos de miles.")
  return Number(clean.replaceAll(".", ""))
}

function el(tag, text, className) {
  const node = document.createElement(tag)
  node.textContent = text
  if (className) node.className = className
  return node
}

export default class extends Controller {
  static values = { url: String, chat: String, saved: Object }

  connect() {
    this.ui = Object.fromEntries([...this.element.querySelectorAll("[data-ui]")].map(n => [n.dataset.ui, n]))
    const u = this.ui
    u.kind.replaceChildren(...Object.entries(LABELS).map(([key, label]) => new Option(label, key)))
    u.payer.replaceChildren(...Array.from({ length: 8 }, (_, i) => new Option("Empleador " + (i + 1), i + 1)))
    for (const select of [u.month, u.start, u.end]) {
      select.replaceChildren(...MONTHS.map((name, i) => new Option(name, i + 1)))
    }
    const saved = this.savedValue
    this.scenario = saved.rows ? saved : { year: 2026, rows: [], periods: {}, project: true, onlyInterest: false, version: 0 }
    u.year.value = this.scenario.year
    u.project.checked = this.scenario.project
    u.onlyInterest.checked = this.scenario.onlyInterest
    this.reset()
    this.render()
  }

  open() { this.ui.dialog.showModal() }
  close() { this.ui.dialog.close() }
  closed() { this.ui.dialog.scrollTop = 0 }
  disconnect() { this.readId = null }

  yearChanged() {
    this.scenario.year = Number(this.ui.year.value)
    this.reset()
    this.render()
  }

  reset() {
    this.editing = null
    this.ui.kind.disabled = false
    this.ui.cancel.hidden = true
    this.ui.add.textContent = "Agregar"
    this.ui.month.value = ""
    this.typeChanged()
  }

  typeChanged() {
    this.readId = null
    const u = this.ui
    const kind = u.kind.value
    const pay = isPay(kind)
    u.file.value = u.base.value = u.tax.value = u.included.value = ""
    u.included.required = false
    u.feedback.textContent = u.error.textContent = ""
    u.upload.hidden = u.includedField.hidden = kind !== "salary"
    u.job.hidden = u.period.hidden = !pay
    u.month.required = pay
    u.hint.textContent = hints[kind]
    u.baseLabel.textContent = (pay ? "Base tributable" : "Monto anual actualizado") + " (CLP)"
    u.taxField.hidden = ["rate", "excluded"].includes(kind)
    u.taxLabel.textContent = pay ? "Impuesto único retenido (CLP)" : "Crédito reembolsable aplicable (CLP)"
    u.tax.required = kind === "salary"
    u.tax.placeholder = kind === "bonus" ? "Estimar automáticamente" : pay ? "0 si no hubo retención" : "0"
    this.payerChanged()
    this.buttons()
  }

  payerChanged() {
    const u = this.ui
    const period = this.scenario.periods[u.payer.value]
    u.start.value = period?.start ?? 1
    u.end.value = period?.end ?? 12
  }

  async read() {
    const u = this.ui
    const file = u.file.files[0]
    if (!file) return
    const id = this.readId = Symbol()
    u.base.value = u.tax.value = u.included.value = u.month.value = ""
    u.error.textContent = ""
    u.feedback.textContent = "Leyendo el PDF en este dispositivo…"
    this.buttons()
    try {
      const slip = await extractSlip(file)
      if (id !== this.readId) return
      if (slip.year && !Object.hasOwn(TABLES, slip.year)) throw new Error("Año de liquidación no disponible.")
      if (slip.year && slip.year !== this.scenario.year) {
        if (this.scenario.rows.length) throw new Error("El año no coincide. Usa otra consulta para ese período.")
        this.scenario.year = slip.year
        u.year.value = slip.year
      }
      u.month.value = slip.month ?? ""
      u.tax.value = slip.tax ?? ""
      u.base.value = slip.base ?? ""
      u.included.value = slip.included ?? ""
      u.included.required = slip.possibleBonus
      const missing = [slip.year, slip.month, slip.base, slip.tax].some(value => value === null)
      u.feedback.textContent = (missing ? "Lectura parcial. Confirma el año y completa los campos faltantes." :
        "Verifica mes, empleador, base y retención antes de agregar.") +
        (slip.possibleBonus ? " Confirma el bono tributable incluido. Ingresa 0 si no corresponde." : "")
    } catch (error) {
      if (id !== this.readId) return
      u.feedback.textContent = ""
      u.error.textContent = error.name === "PasswordException" ? "PDF protegido. Ingresa los montos a mano." :
        /^(Usa |El PDF |El año |Selecciona |Año de )/.test(error.message) ? error.message :
        "No pudimos leer este PDF. Prueba con otro archivo o ingresa los datos a mano."
    } finally {
      if (this.readId === id) {
        this.readId = null
        u.file.value = ""
        this.buttons()
      }
    }
  }

  add(event) {
    event.preventDefault()
    if (this.readId) return
    const u = this.ui
    try {
      const next = structuredClone(this.scenario)
      const kind = u.kind.value
      const pay = isPay(kind)
      const row = {
        kind, payer: pay ? Number(u.payer.value) : 0, month: pay ? Number(u.month.value) : 0,
        base: pesos(u.base.value), included: kind === "salary" && u.included.value ? pesos(u.included.value) : 0,
        tax: kind === "rate" || (kind === "bonus" && !u.tax.value) ? null : pesos(u.tax.value || "0")
      }
      if (pay) next.periods[row.payer] = { start: Number(u.start.value), end: Number(u.end.value) }
      if (this.editing === null && ["bonus", "interest", "dividend", "gain", "other", "excluded"].includes(kind) &&
          next.rows.some(r => r.kind === kind && r.payer === row.payer && r.month === row.month && r.base === row.base && r.tax === row.tax)) {
        throw new Error("Este monto ya existe. Si son pagos idénticos, edita el registro y suma ambos.")
      }
      next.rows[this.editing ?? next.rows.length] = row
      estimate(next)
      this.scenario = next
      this.reset()
      this.render()
    } catch (error) {
      u.error.textContent = error.message
      u.error.scrollIntoView({ block: "nearest" })
    }
  }

  edit(event) {
    const index = Number(event.currentTarget.dataset.index)
    const row = this.scenario.rows[index]
    const u = this.ui
    this.editing = index
    u.kind.value = row.kind
    u.kind.disabled = true
    if (row.payer) u.payer.value = row.payer
    this.typeChanged()
    u.month.value = row.month || ""
    u.base.value = row.base
    u.tax.value = row.tax ?? ""
    u.included.value = row.included
    u.cancel.hidden = false
    u.add.textContent = "Aplicar cambios"
    u.base.focus()
  }

  remove(event) {
    this.scenario.rows.splice(Number(event.currentTarget.dataset.index), 1)
    this.reset()
    this.render()
  }

  settings() {
    this.scenario.project = this.ui.project.checked
    this.scenario.onlyInterest = this.ui.onlyInterest.checked
    this.render()
  }

  buttons() {
    const u = this.ui
    u.add.disabled = !!this.readId || !!this.saving
    u.save.disabled = u.add.disabled || this.editing !== null || (!this.scenario.rows.length && !this.scenario.version)
    u.year.disabled = !!this.scenario.rows.length || !!this.readId
  }

  render() {
    const u = this.ui
    const { rows, year, periods } = this.scenario
    for (const key of Object.keys(periods)) {
      if (!rows.some(r => r.payer === Number(key))) delete periods[key]
    }
    u.bank.hidden = !rows.some(r => r.kind === "interest") || rows.some(r => !isPay(r.kind) && r.kind !== "interest") ||
      !rows.some(r => r.kind === "salary" && r.base > 0)
    if (u.bank.hidden) u.onlyInterest.checked = this.scenario.onlyInterest = false
    const s = estimate(this.scenario)
    const empty = !rows.length
    u.detail.hidden = empty
    u.launch.textContent = empty ? "Liquidaciones y rentas" : "Proyección " + year + " · " + clp(s.adjusted)
    u.save.textContent = empty && this.scenario.version ? "Quitar proyección guardada" : "Guardar en el chat"
    u.exemption.textContent = "Umbral de 20 UTM: " + clp(s.threshold) + ". Si se supera, se considera todo el interés."
    u.result.replaceChildren()
    u.records.replaceChildren()
    u.months.replaceChildren()
    this.buttons()
    if (empty) {
      u.result.append(el("h3", "Estima tu renta anual"), el("p",
        "Agrega una liquidación para proyectar el año. Incorpora otros meses, cambios de sueldo, bonos e inversiones para afinar el cálculo."))
      return
    }
    const heading = s.balance > 0 ? "Posible pago" : s.balance < 0 ? "Posible devolución" : "Sin diferencia"
    u.result.append(el("small", heading + " · AT " + (year + 1)), el("strong", clp(Math.abs(s.balance)), "pf-balance"))
    const line = (label, amount) => {
      const div = el("div", "", "pf-line")
      div.append(el("span", label), el("b", clp(amount)))
      u.result.append(div)
    }
    line("Sueldos del año", s.salary)
    if (s.bonus) line("Bonos incluidos en sueldos", s.bonus)
    line("Retención informada", s.observed)
    line("Retención estimada adicional", s.projected)
    line("Retención anual nominal", s.observed + s.projected)
    if (s.capital) line("Inversiones afectas", s.capital)
    if (s.exempt) line("Intereses exentos", s.exempt)
    if (s.excluded) line("Fuera del cálculo", s.excluded)
    line("Base anual actualizada", s.adjusted)
    line("Impuesto anual estimado", s.annualTax)
    line("Retenciones actualizadas y créditos", s.credit)
    u.result.append(el("p", s.receipts + (s.receipts === 1 ? " liquidación · " : " liquidaciones · ") +
      s.estimates + (s.estimates === 1 ? " sueldo estimado. " : " sueldos estimados. ") +
      (s.overlap ? "Hay empleadores coincidentes. Verifica la reliquidación obligatoria si fueron simultáneos." :
        s.capital ? "Confirma el tratamiento de tus inversiones en el SII." :
        "Con un solo empleador y solo sueldo, la reliquidación puede ser voluntaria.")))
    if (year === 2026) u.result.append(el("p", "AT 2027 provisional. Verifica las cifras finales con el SII."))
    u.records.append(el("h3", "Registros · " + rows.length))
    rows.forEach((r, index) => {
      const row = el("div", "", "pf-record")
      const title = LABELS[r.kind] + (r.month ? " · " + MONTHS[r.month - 1] + " · E" + r.payer : "")
      row.append(el("span", title + " · " + clp(r.base)))
      for (const [action, label] of [["edit", "Editar"], ["remove", "Quitar"]]) {
        const button = el("button", label)
        button.type = "button"
        button.dataset.action = "projection#" + action
        button.dataset.index = index
        button.setAttribute("aria-label", label + " " + title)
        row.append(button)
      }
      u.records.append(row)
    })
    for (const month of s.months) {
      const tr = el("tr", "")
      tr.append(el("td", month.name.slice(0, 3) + (month.estimates ? "*" : "")),
        ...[month.base, month.observed, month.projected].map(value => el("td", clp(value))))
      u.months.append(tr)
    }
  }

  async save() {
    if (this.ui.save.disabled || this.saving) return
    if (this.ui.base.value || this.ui.tax.value || this.ui.included.value) {
      this.ui.error.textContent = "Agrega o limpia el registro pendiente antes de guardar."
      this.ui.error.scrollIntoView({ block: "nearest" })
      return
    }
    this.saving = true
    this.buttons()
    this.ui.dialog.inert = true
    try {
      const response = await fetch(this.urlValue, {
        method: "POST", headers: { "Content-Type": "application/json", "Accept": "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]').content },
        body: JSON.stringify({ chat_id: this.chatValue, projection: this.scenario })
      })
      if (!response.ok) throw new Error(String(response.status))
      const result = await response.json()
      window.location.assign(result.url)
    } catch (error) {
      this.ui.notice.textContent = error.message === "409" ?
        "Otra pestaña cambió los datos. Vuelve a abrir el chat antes de guardar." : "No se pudo guardar. Revisa tu sesión y vuelve a intentarlo."
    } finally {
      this.saving = false
      this.ui.dialog.inert = false
      this.buttons()
    }
  }
}
