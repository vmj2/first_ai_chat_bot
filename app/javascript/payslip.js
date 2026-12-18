import { MONTHS } from "payroll"

const normalize = value => value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase()
const unique = list => list.length && new Set(list).size === 1 ? list[0] : null

const names = MONTHS.map(normalize)
const monthName = new RegExp("\\b(" + names.join("|") + "|setiembre)\\s*(?:del?\\s*|[-/])?\\s*(?:ano\\s*:?\\s*)?(20\\d{2})\\b", "g")
const periodLabel = /\b(?:periodo|mes|liquidacion|remuneraciones)(?: (?:de )?(?:sueldos?|remuneraciones|pago|liquidacion))?(?: del?)?[\s:·.-]*$/

function readPeriod(source) {
  const labeled = [], other = []
  for (const match of source.matchAll(monthName)) {
    const before = source.slice(Math.max(0, match.index - 100), match.index)
    const month = match[1] === "setiembre" ? 9 : names.indexOf(match[1]) + 1
    const value = match[2] + "-" + month
    if (periodLabel.test(before)) labeled.push(value)
    else if (!/\b(contrato|contratacion|ingreso|nacimiento|emision|firma|pago|antiguedad)\b[^\n]*$/.test(before)) other.push(value)
  }
  // Una fecha numérica aislada podría ser la fecha de ingreso al trabajo.
  let lastEnd = null
  for (const match of source.matchAll(/\b(?:(?:[0-3]?\d[-/])?(0?[1-9]|1[0-2])[-/](20\d{2})|(20\d{2})[-/](0?[1-9]|1[0-2]))\b/g)) {
    const before = source.slice(Math.max(0, match.index - 100), match.index)
    const rangeEnd = lastEnd !== null && /^\s*(?:al?|hasta|[-–])\s*$/.test(source.slice(lastEnd, match.index))
    if (!periodLabel.test(before) && !rangeEnd) continue
    labeled.push((match[2] || match[3]) + "-" + Number(match[1] || match[4]))
    lastEnd = match.index + match[0].length
  }
  const [year, month] = (unique(labeled.length ? labeled : other) || "").split("-").map(Number)
  return { year: year || null, month: month || null }
}

// Consumir cada etiqueta una sola vez. «Base impuesto único» nunca es una retención.
const taxName = /(?:imp(?:uesto|to)?\.? unico|i\.?u\.?s\.?c)/.source
const category = /(?:de )?(?:segunda|2(?:da|a|ª|°)?\.?) cat(?:egoria)?/.source
const bonusLabel = /bono tributable incluido|bono imponible incluido en base tributable/.source
const taxableLabel = /(?:base|renta|total) tributable|base tributaria|renta liquida imponible|imponible tributario/.source
const basePrefix = /(?:base(?: imponible| (?:de )?calculo)? (?:del? )?|(?:base|renta|total|monto) afect[oa] (?:al? )?)/.source
const baseLabel = taxableLabel + "|" + basePrefix + "(?:" + taxName + "|impuesto)"
const taxLabel = "(?:" + taxName + ")(?: (?:" + category + "|retenido))?|impuesto " + category
const labels = new RegExp("\\b(?:(?<included>" + bonusLabel + ")|(?<base>" + baseLabel + ")|(?<tax>" + taxLabel + "))\\b", "g")
const pesos = /^\.?\s*:?\s*(?:\(?\s*\d{1,3}(?:[.,]\d+)?\s*%\s*\)?\s*:?\s*)?(?:(?:\(clp\)|\(\$\)|clp)\s*:?\s*)?\$?\s*(\d{1,3}(?:\.\d{3})+|\d+)(?:,00)?(?![\d.,%/-]|\s*%| +\$? *\d)/

// No inferir la base desde el líquido, el total de haberes o la base previsional.
export function readSlip(text) {
  const source = normalize(text).replace(/[ \t\u00a0]+/g, " ").replace(/\r\n?/g, "\n")
  const amounts = { base: [], tax: [], included: [] }
  for (const match of source.matchAll(labels)) {
    const field = match.groups.base ? "base" : match.groups.tax ? "tax" : "included"
    // Una etiqueta de base no reconocida no debe convertir esa base en una retención.
    if (field === "tax" && /\b(?:base|renta|imponible|afect[ao])\b[^\d\n]*$/.test(source.slice(Math.max(0, match.index - 50), match.index))) continue
    const value = pesos.exec(source.slice(match.index + match[0].length, match.index + match[0].length + 96))
    if (!value) continue
    const number = Number(value[1].replaceAll(".", ""))
    if (number <= 2_000_000_000) amounts[field].push(number)
  }
  const earnings = source.replace(/\bcomision(?:es)? (?:de )?(?:la )?a\.?f\.?p\b/g, "")
  return {
    ...readPeriod(source),
    base: unique(amounts.base), tax: unique(amounts.tax), included: unique(amounts.included),
    possibleBonus: /\b(bonos?|aguinaldo|incentivo|comision(?:es)?)\b/.test(earnings)
  }
}

// Agrupar los fragmentos de una línea aunque el emisor dibuje cada columna por separado.
export function lines(items) {
  const rows = []
  for (const item of items.filter(i => i.str?.trim()).sort((a,b) => b.transform[5] - a.transform[5])) {
    const y = item.transform[5]
    if (!rows.length || Math.abs(rows.at(-1).y - y) > 2) rows.push({ y, items: [] })
    rows.at(-1).items.push(item)
  }
  return rows.map(row => row.items.sort((a,b) => a.transform[4] - b.transform[4])
    .map(item => item.str).join(" ")).join("\n")
}

export async function extractSlip(file) {
  if (file.size > 5 * 1024 * 1024) throw new Error("El PDF debe pesar como máximo 5 MB.")
  if (!(await file.slice(0, 5).text()).startsWith("%PDF-")) throw new Error("Selecciona un archivo PDF válido.")
  const pdf = await import("/pdfjs-5.6.205/pdf.min.js")
  pdf.GlobalWorkerOptions.workerSrc = "/pdfjs-5.6.205/pdf.worker.min.js"
  const task = pdf.getDocument({
    data: new Uint8Array(await file.arrayBuffer()), isEvalSupported: false,
    useWorkerFetch: false, useWasm: false, disableFontFace: true, stopAtErrors: true
  })
  const timeout = setTimeout(() => task.destroy(), 15000)
  try {
    const doc = await task.promise
    if (doc.numPages > 4) throw new Error("Usa un PDF individual de hasta cuatro páginas.")
    const pages = []
    for (let i = 1; i <= doc.numPages; i++) {
      const page = await doc.getPage(i)
      const content = await page.getTextContent()
      pages.push(lines(content.items))
    }
    const text = pages.join("\n")
    if (!text.trim()) throw new Error("El PDF no tiene texto seleccionable. Ingresa los datos a mano.")
    if ((normalize(text).match(/liquidacion de (?:sueldo|remuneracion)/g) || []).length > 1) {
      throw new Error("Usa una sola liquidación por archivo.")
    }
    return readSlip(text)
  } finally {
    clearTimeout(timeout)
    await task.destroy()
  }
}
