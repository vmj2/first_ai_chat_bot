require "test_helper"

class InputsHelperTest < ActionView::TestCase
  def build(income, withheld)
    calculator = TaxCalculator.new(income, withheld)
    input = Input.new(annual_taxable_income_clp: income, annual_tax_withheld_clp: withheld)
    output = Output.new(calculated_tax_clp: calculator.calculated_tax_clp, withheld_tax_clp: withheld,
                        breakdown: { "factor" => calculator.bracket[:factor], "deduction" => calculator.bracket[:deduction] })
    [input, output]
  end

  test "clp formats pesos with dots" do
    assert_equal "$10.000.000", clp(10_000_000)
  end

  test "exempt bracket explains the limit" do
    assert_equal "Tu ingreso está en el tramo exento: hasta $11.265.804 al año no se paga impuesto.",
                 breakdown_sentence(*build(10_000_000, 20))
  end

  test "4 percent bracket shows the math" do
    assert_equal "Tu ingreso está en el tramo de 4%: $24.000.000 × 4% − $450.632 de rebaja = $509.368.",
                 breakdown_sentence(*build(24_000_000, 120_000))
  end

  test "decimal percentages use a comma" do
    assert_match "tramo de 13,5%", breakdown_sentence(*build(50_000_000, 0))
  end
end
