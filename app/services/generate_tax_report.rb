class GenerateTaxReport
  def self.call(input)
    input.tax_year = TaxCalculator::TAX_YEAR

    Input.transaction do
      if input.save
        income = input.annual_taxable_income_clp
        withheld = input.annual_tax_withheld_clp
        calculator = TaxCalculator.new(income, withheld)

        input.outputs.create!(
          tax_year: input.tax_year,
          rules_version: TaxCalculator::RULES_VERSION,
          calculated_tax_clp: calculator.calculated_tax_clp,
          withheld_tax_clp: withheld,
          inputs_snapshot: {
            income: income, withheld: withheld,
            assumptions: [
              "Solo rentas de sueldos del año 2025, con la escala general del año tributario 2026.",
              "Se tomaron los totales anuales actualizados de todos los empleadores confirmados por el usuario.",
              "No se proyectaron meses ni se sumaron ingresos, rebajas o créditos adicionales."
            ]
          },
          breakdown: {
            exempt_limit_clp: TaxCalculator::BRACKETS.first.fetch(:up_to),
            factor: calculator.bracket[:factor],
            deduction: calculator.bracket[:deduction]
          }
        )

        true
      else
        false
      end
    end
  end
end
