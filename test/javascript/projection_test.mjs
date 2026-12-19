// Run with Node 22.15+ (matching the Rails import map for the browser modules).
import test from "node:test"
import assert from "node:assert/strict"
import { registerHooks } from "node:module"
import { estimate, tax, TABLES } from "../../app/javascript/payroll.js"

registerHooks({ resolve(name, context, next) {
  if (name === "payroll") return next(new URL("../../app/javascript/payroll.js", import.meta.url).href, context)
  return next(name, context)
} })
const { readSlip, lines } = await import("../../app/javascript/payslip.js")

const salary = (base, month = 1, withheld = 0, payer = 1) => ({ kind: "salary", payer, base, tax: withheld, included: 0, month })
const capital = (kind, base, credit = 0) => ({ kind, base, tax: credit, included: 0, payer: 0, month: 0 })
const data = (rows, extra = {}) => ({
  year: 2025, periods: { 1: { start: 1, end: 12 }, 2: { start: 1, end: 12 } },
  rows, project: true, onlyInterest: false, ...extra
})

test("SII brackets for tax year 2026 agree with the annual calculator", () => {
  const unit = TABLES[2025].utm[11] * 12
  const examples = [
    [11265804, 0], [12000000, 29368], [30000000, 947963], [50000000, 3003077],
    [60000000, 4503625], [90000000, 12505829], [150000000, 33039367], [300000000, 87604555]
  ]
  for (const [base, result] of examples) assert.equal(tax(base, unit), result)
  assert.equal(tax(982827, 72802), 0)
})

test("one slip projects 11 months and respects a real zero", () => {
  const s = estimate(data([salary(600000, 6)]))
  assert.equal(s.salary, 7200000)
  assert.equal(s.estimates, 11)
  assert.equal(s.balance, 0)
  assert.equal(s.observed, 0)
})

test("new actual months replace estimates and inform following months", () => {
  const s = estimate(data([salary(2000000, 7, 42000), salary(1000000, 1, 1000)]))
  assert.equal(s.salary, 18000000)
  assert.equal(s.observed, 43000)
  assert.equal(s.months[6].projected, 0)
  assert.equal(s.months[7].projected, tax(2000000, TABLES[2025].utm[7]))
})

test("a raise is not retroactive and dates constrain projections", () => {
  const s = estimate(data([salary(1000000, 3), { ...salary(1500000, 7), kind: "rate", tax: null }],
    { periods: { 1: { start: 3, end: 9 } } }))
  assert.equal(s.salary, 8500000)
  assert.equal(s.months[0].base, 0)
})

test("included bonuses never repeat, separate bonuses taxed at marginal difference", () => {
  const s = estimate(data([{ ...salary(2800000, 2, 90000), included: 800000 },
    { ...salary(500000, 2), kind: "bonus", tax: null }]))
  assert.equal(s.salary, 25300000)
  assert.equal(s.bonus, 1300000)
  assert.equal(s.months[1].projected, tax(3300000, 67294) - tax(2800000, 67294))
  assert.equal(s.months[1].observed, 90000)
})

test("informed extra withholding replaces the hypothetical amount", () => {
  const s = estimate(data([salary(1200000), { ...salary(300000, 1, 9000), kind: "bonus" }], { project: false }))
  assert.equal(s.observed, 9000)
  assert.equal(s.projected, 0)
  assert.equal(s.salary, 1500000)
  assert.equal(s.adjusted, 1554000)
  assert.equal(s.balance, -9324)
})

test("simultaneous employers combine annually, withhold individually", () => {
  const s = estimate(data([salary(800000), salary(800000, 1, 0, 2)]))
  assert.equal(s.overlap, true)
  assert.equal(s.projected, 0)
  assert.ok(s.balance > 0)
})

test("interest exemption needs explicit confirmation and applies to the combined limit", () => {
  const boundary = 20 * 69542
  const rows = [salary(1500000), capital("interest", boundary)]
  assert.equal(estimate(data(rows)).exempt, 0)
  assert.equal(estimate(data(rows, { onlyInterest: true })).exempt, boundary)
  assert.equal(estimate(data([...rows, capital("interest", 1)], { onlyInterest: true })).capital, boundary + 1)
  assert.equal(estimate(data([...rows, capital("gain", 1)], { onlyInterest: true })).exempt, 0)
})

test("only taxable investments and their credits included", () => {
  const s = estimate(data([capital("dividend", 2000000, 20000), capital("gain", 15000000), capital("excluded", 7000000)]))
  assert.equal(s.capital, 17000000)
  assert.equal(s.credit, 20000)
  assert.equal(s.balance, 209368)
})

test("rejects duplicate slots, negatives, bad years, excessive included bonuses", () => {
  for (const rows of [[salary(5), salary(4)], [salary(-1)], [{ ...salary(5), included: 6 }], [salary(4, 13)]]) {
    assert.throws(() => estimate(data(rows)))
  }
  assert.throws(() => estimate(data([], { year: 2024 })))
})

test("parse payroll labels without taking net pay, dates of hire or pension basis", () => {
  const text = "Liquidación de sueldo · Agosto de 2026\nContrato 01/04/2023\nIMP. PREV./SALUD: $ 2.500.000   BASE TRIBUTABLE: $ 2.000.000\nImpuesto Único (4,0%)  $41.310\nBono $ 20.000"
  assert.deepEqual(readSlip(text), { year: 2026, month: 8, base: 2000000, tax: 41310, included: null, possibleBonus: true })
  assert.equal(readSlip("Bono tributable incluido: $500.000").included, 500000)
  assert.equal(readSlip("Imponible previsional 12345\nLíquido a recibir 45000").base, null)
  assert.equal(readSlip("Base tributable 1500\nBase tributable 1700").base, null)
  assert.equal(readSlip("Impuesto Único 4%").tax, null)
  assert.equal(readSlip("IUSC: $0").tax, 0)
  assert.equal(readSlip("Mes: 11/2025").month, 11)
  assert.equal(readSlip("Enero 2025\nFebrero 2025").month, null)
})

test("reconstructs columns split by the PDF generator", () => {
  const item = (x, y, str) => ({ str, transform: [1,0,0,1,x,y] })
  const text = lines([item(120, 90, "$1.234"), item(0, 110, "ABRIL 2025"), item(20, 91, "Base tributable")])
  assert.equal(readSlip(text).base, 1234)
})

test("never reads a taxable basis or an included bonus as the tax withheld", () => {
  for (const label of ["BASE IMPUESTO ÚNICO", "Base Imp. Único", "Renta afecta a impuesto único", "Base afecta al IUSC", "Base de cálculo impuesto único"]) {
    const basis = label + ": $1.500.000"
    assert.equal(readSlip(basis).tax, null, label)
    const slip = readSlip(basis + "\nImpto. Único: $22.260")
    assert.equal(slip.base, 1500000, label)
    assert.equal(slip.tax, 22260, label)
  }
  const bonus = readSlip("Bono imponible incluido en base tributable $300.000")
  assert.equal(bonus.included, 300000)
  assert.equal(bonus.base, null)
  assert.equal(readSlip("Total impuesto único $22.260").base, null)
  assert.equal(readSlip("Base para determinar el impuesto único: $1.500.000").tax, null)
})

test("accepts payroll variants and skips pension commissions when checking for bonuses", () => {
  const text = "Liquidación de remuneraciones\nMes: 2026-03\nImponible tributario (CLP): $1.500.000\n" +
    "Comisión AFP 1,44%\nImp. Único 2ª Cat. 4,00% $22.260"
  assert.deepEqual(readSlip(text), { year: 2026, month: 3, base: 1500000, tax: 22260, included: null, possibleBonus: false })
  assert.equal(readSlip(text + "\nComisión ventas 45.000").possibleBonus, true)
  assert.equal(readSlip("Impuesto 2da. Categoría (CLP): $0").tax, 0)
  assert.equal(readSlip("I.U.S.C.: $12.345,00").tax, 12345)
  assert.equal(readSlip("Impuesto único: 4,0%").tax, null)
  assert.equal(readSlip("Impuesto único: $2.000 $900").tax, null)
  assert.equal(readSlip("Base tributable: 10.000\nBase Imp. Único: $20.000").base, null)
  assert.equal(readSlip("Total imponible 1.500.000\nTotal haberes: 1.600.000\nSueldo líquido 1.000.000").base, null)
})

test("prefers the explicit pay period without taking dates of hire or payment", () => {
  const slip = readSlip("Período: marzo 2026\nFecha de contratación: 15 de abril de 2025\nPago: abril de 2026")
  assert.equal(slip.year, 2026)
  assert.equal(slip.month, 3)
  assert.equal(readSlip("Período: 01/03/2026 al 31/03/2026").month, 3)
  assert.equal(readSlip("Período: 01/03/2026 al 30/04/2026").month, null)
  assert.equal(readSlip("Mes: marzo Año: 2026").month, 3)
  assert.equal(readSlip("Fecha ingreso: 1 de marzo de 2025").month, null)
  assert.equal(readSlip("Mes: 03/2026\nMes: Abril 2026").month, null)
})
