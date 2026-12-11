require "test_helper"

class TaxCalculatorTest < ActiveSupport::TestCase
  test "income inside the exempt bracket pays no tax" do
    assert_equal 0, TaxCalculator.new(10_000_000, 0).calculated_tax_clp
  end

  test "income exactly at the exempt limit pays no tax" do
    assert_equal 0, TaxCalculator.new(11_265_804, 0).calculated_tax_clp
  end

  test "income in the 4 percent bracket" do
    assert_equal 349_368, TaxCalculator.new(20_000_000, 0).calculated_tax_clp
  end

  test "income in the 8 percent bracket" do
    assert_equal 1_747_963, TaxCalculator.new(40_000_000, 0).calculated_tax_clp
  end

  test "income in the top bracket" do
    assert_equal 87_604_555, TaxCalculator.new(300_000_000, 0).calculated_tax_clp
  end

  test "withheld less than the tax means paying the difference" do
    calculator = TaxCalculator.new(40_000_000, 1_500_000)
    assert_equal 247_963, calculator.balance_clp
    assert_equal "pay", calculator.result
  end

  test "withheld more than the tax means a refund" do
    calculator = TaxCalculator.new(40_000_000, 2_000_000)
    assert_equal(-252_037, calculator.balance_clp)
    assert_equal "refund", calculator.result
  end

  test "withheld equal to the tax means no difference" do
    calculator = TaxCalculator.new(40_000_000, 1_747_963)
    assert_equal 0, calculator.balance_clp
    assert_equal "none", calculator.result
  end
end
