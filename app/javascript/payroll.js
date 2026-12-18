// SII, trabajador residente, escala general. Unidades en CLP y factores por mil.
// Fuentes y alcance en docs/proyeccion-renta.md.
export const TABLES = {
  2025: {
    utm: [67429, 67294, 68034, 68306, 68648, 68785, 68923, 68647, 69265, 69265, 69542, 69542],
    adjustment: [1036, 1026, 1022, 1016, 1014, 1012, 1017, 1008, 1007, 1003, 1003, 1000]
  },
  2026: {
    utm: [69751, 69611, 69889, 69889, 70588, 71506, 71649, 71649, 71721, 72151, 72440, 72802],
    adjustment: [1050, 1046, 1046, 1036, 1023, 1021, 1022, 1021, 1014, 1010, 1006, 1000]
  }
}

export const MONTHS = "Enero Febrero Marzo Abril Mayo Junio Julio Agosto Septiembre Octubre Noviembre Diciembre".split(" ")
export const LABELS = {
  salary: "Liquidación", rate: "Cambio de sueldo", bonus: "Bono adicional",
  interest: "Interés bancario", dividend: "Dividendo afecto", gain: "Mayor valor afecto",
  other: "Otra inversión afecta", excluded: "Fuera del IGC"
}

// Límite en unidades, tasa y rebaja en milésimas. Misma escala en UTM y UTA.
const brackets = [
  [13.5, 0, 0], [30, 40, 540], [50, 80, 1740], [70, 135, 4490],
  [90, 230, 11140], [120, 304, 17800], [310, 350, 23320], [Infinity, 400, 38820]
]
export function tax(base, unit) {
  const [, rate, discount] = brackets.find(([cap]) => base <= cap * unit)
  return Math.max(0, Math.round((base * rate - unit * discount) / 1000))
}

const sum = (rows, key) => rows.reduce((total, row) => total + row[key], 0)
const check = (ok, message) => { if (!ok) throw new Error(message) }
const valid = (n, min, max) => Number.isInteger(n) && n >= min && n <= max
const money = n => valid(n, 0, 2_000_000_000)
export const isPay = kind => ["salary", "rate", "bonus"].includes(kind)

function validate({ year, rows, periods }) {
  check(Object.hasOwn(TABLES, year) && Number.isInteger(year), "Elige 2025 o 2026.")
  check(Array.isArray(rows) && rows.length <= 180, "Admite hasta 180 registros por consulta.")
  const slots = new Set()
  for (const row of rows) {
    const { kind, month, payer, base, included, tax } = row
    check(Object.hasOwn(LABELS, kind) && money(base), "Revisa el tipo y el monto en pesos enteros.")
    check(money(tax) || (["bonus", "rate"].includes(kind) && tax === null), "Indica la retención. Usa 0 si fue cero.")
    check(money(included) && included <= base && (kind === "salary" || included === 0),
      "El bono incluido no puede superar la base tributable.")
    check(kind === "salary" || base > 0, "Ingresa un monto mayor que cero.")
    if (!isPay(kind)) continue
    const period = periods[payer]
    check(valid(payer, 1, 8) && period && valid(period.start, 1, 12) && valid(period.end, period.start, 12),
      "Revisa los meses de inicio y término del empleo.")
    check(valid(month, period.start, period.end), "Hay registros fuera de los meses trabajados. Ajusta el período del empleador.")
    if (kind !== "bonus") {
      const slot = payer + "-" + month
      check(!slots.has(slot), "Ya hay una base para ese empleador y mes. Edita el registro existente.")
      slots.add(slot)
    }
  }
}

function monthForEmployer(entries, month, utm, project) {
  const receipt = entries.find(r => r.kind === "salary" && r.month === month)
  const references = entries.filter(r => r.kind !== "bonus").sort((a, b) => a.month - b.month)
  // Un aumento rige desde su mes. Solo una liquidación puede servir de referencia hacia atrás.
  const reference = references.filter(r => r.month <= month).at(-1) ||
    (references[0]?.kind === "salary" ? references[0] : null)
  const regular = reference && (project || reference.month === month) ? reference.base - reference.included : 0
  const base = receipt?.base ?? regular
  const extras = entries.filter(r => r.kind === "bonus" && r.month === month)
  const known = extras.filter(r => r.tax !== null)
  const automatic = sum(extras, "base") - sum(known, "base")
  const observed = (receipt?.tax ?? 0) + sum(known, "tax")
  const projected = (receipt ? 0 : tax(base, utm)) +
    tax(base + sum(known, "base") + automatic, utm) - tax(base + sum(known, "base"), utm)
  return {
    base: base + sum(extras, "base"), observed, projected,
    bonus: (receipt?.included ?? 0) + sum(extras, "base"),
    receipts: receipt ? 1 : 0, estimates: !receipt && regular > 0 ? 1 : 0
  }
}

export function estimate(data) {
  validate(data)
  const { year, rows, periods, project } = data
  const { utm, adjustment } = TABLES[year]
  const payers = [...new Set(rows.filter(r => isPay(r.kind)).map(r => r.payer))]
  const months = MONTHS.map((name, i) => {
    const month = i + 1
    const details = payers.filter(p => periods[p].start <= month && periods[p].end >= month)
      .map(p => monthForEmployer(rows.filter(r => isPay(r.kind) && r.payer === p), month, utm[i], project))
    const base = sum(details, "base")
    const observed = sum(details, "observed")
    const projected = sum(details, "projected")
    const adjust = n => Math.round(n * adjustment[i] / 1000)
    return {
      name, base, observed, projected, bonus: sum(details, "bonus"),
      receipts: sum(details, "receipts"), estimates: sum(details, "estimates"),
      overlap: details.filter(d => d.base > 0).length > 1,
      adjusted: adjust(base), credit: adjust(observed + projected)
    }
  })
  const investments = rows.filter(r => !isPay(r.kind))
  const interest = sum(investments.filter(r => r.kind === "interest"), "base")
  const threshold = 20 * utm[11]
  const special = interest > 0 && months.some(m => m.receipts > 0 && m.base > 0) &&
    investments.every(r => r.kind === "interest") && data.onlyInterest === true
  const exempt = special && interest <= threshold ? interest : 0
  const taxable = investments.filter(r => r.kind !== "excluded" && !(exempt && r.kind === "interest"))
  const capital = sum(taxable, "base")
  const credits = sum(taxable, "tax")
  const adjusted = sum(months, "adjusted") + capital
  const annualTax = tax(adjusted, utm[11] * 12)
  const credit = sum(months, "credit") + credits
  return {
    months, annualTax, credit, adjusted, capital, credits, exempt, threshold,
    excluded: sum(investments, "base") - capital - exempt,
    balance: annualTax - credit, salary: sum(months, "base"),
    observed: sum(months, "observed"), projected: sum(months, "projected"),
    bonus: sum(months, "bonus"), receipts: sum(months, "receipts"),
    estimates: sum(months, "estimates"), overlap: months.some(m => m.overlap)
  }
}
