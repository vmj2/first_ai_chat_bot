import { MONTHS } from "payroll"

const normalize = value => value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase()
const unique = list => list.length && new Set(list).size === 1 ? list[0] : null

// No inferir la base desde el líquido, el total de haberes o la base previsional.
export function readSlip(text) {
  const source = normalize(text).replace(/[ \t\u00a0]+/g, " ")
  const periods = []
  const names = MONTHS.map(normalize)
  const pattern = new RegExp("\\b(" + names.join("|") + "|setiembre)\\s*(?:de[l]?\\s*|[-/])?\\s*(20\\d{2})\\b", "g")
  for (const match of source.matchAll(pattern)) {
    periods.push(match[2] + "-" + (match[1] === "setiembre" ? 9 : names.indexOf(match[1]) + 1))
  }
  for (const match of source.matchAll(/(?:periodo|mes|remuneraciones|liquidacion)[ :.-]*(0?[1-9]|1[0-2])[-/](20\d{2})\b/g)) {
    periods.push(match[2] + "-" + Number(match[1]))
  }
  const [year, month] = (unique(periods) || "").split("-").map(Number)
  function amount(label) {
    const re = new RegExp("\\b(?:" + label + ")\\b(?:\\s*\\([\\d,. ]+%\\))?\\s*:?\\s*(?:clp\\s*)?\\$?\\s*(\\d{1,3}(?:\\.\\d{3})+|\\d+)(?:,00)?(?![\\d.,%]|\\s*%)", "g")
    const values = Array.from(source.matchAll(re), m => Number(m[1].replaceAll(".", "")))
    return unique(values.filter(n => n <= 2_000_000_000))
  }
  return {
    year: year || null, month: month || null,
    base: amount("base tributable|base tributaria|base afecta a impuesto(?: unico)?|renta tributable|renta liquida imponible|base impuesto unico|total tributable"),
    tax: amount("impuesto unico(?: de segunda categoria| de 2da categoria| 2da categoria| retenido)?|imp\\.? unico|iusc|impuesto 2da categoria"),
    included: amount("bono tributable incluido|bono imponible incluido en base tributable"),
    possibleBonus: /\b(bonos?|aguinaldo|incentivo|comision(?:es)?)\b/.test(source)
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
