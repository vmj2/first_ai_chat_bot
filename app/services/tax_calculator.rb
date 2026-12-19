class TaxCalculator
  TAX_YEAR = 2026
  RULES_VERSION = "SII · Año tributario #{TAX_YEAR}"

  BRACKETS = [
    { up_to: 11_265_804, factor: 0, deduction: 0 },
    { up_to: 25_035_120, factor: 0.04, deduction: 450_632.16 },
    { up_to: 41_725_200, factor: 0.08, deduction: 1_452_036.96 },
    { up_to: 58_415_280, factor: 0.135, deduction: 3_746_922.96 },
    { up_to: 75_105_360, factor: 0.23, deduction: 9_296_374.56 },
    { up_to: 100_140_480, factor: 0.304, deduction: 14_854_171.20 },
    { up_to: 258_696_240, factor: 0.35, deduction: 19_460_633.28 },
    { up_to: Float::INFINITY, factor: 0.40, deduction: 32_395_445.28 }
  ]

  def initialize(annual_taxable_income_clp, annual_tax_withheld_clp)
    @annual_taxable_income_clp = annual_taxable_income_clp
    @annual_tax_withheld_clp = annual_tax_withheld_clp
  end

  def bracket
    BRACKETS.find { |row| @annual_taxable_income_clp <= row[:up_to] }
  end

  def calculated_tax_clp
    (@annual_taxable_income_clp * bracket[:factor] - bracket[:deduction]).round
  end

  def balance_clp
    calculated_tax_clp - @annual_tax_withheld_clp
  end

  def result
    return "pay" if balance_clp.positive?
    return "refund" if balance_clp.negative?

    "none"
  end
end
