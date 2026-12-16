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

  test "income in the 13.5 percent bracket" do
    assert_equal 3_003_077, TaxCalculator.new(50_000_000, 0).calculated_tax_clp
  end

  test "income in the 23 percent bracket" do
    assert_equal 6_803_625, TaxCalculator.new(70_000_000, 0).calculated_tax_clp
  end

  test "income in the 30.4 percent bracket" do
    assert_equal 12_505_829, TaxCalculator.new(90_000_000, 0).calculated_tax_clp
  end

  test "income in the 35 percent bracket" do
    assert_equal 50_539_367, TaxCalculator.new(200_000_000, 0).calculated_tax_clp
  end

  test "the tax does not jump when the income crosses a bracket limit" do
    limits = TaxCalculator::BRACKETS.map { |row| row[:up_to] }.first(7)
    limits.each do |limit|
      tax_at_limit = TaxCalculator.new(limit, 0).calculated_tax_clp
      tax_one_peso_above = TaxCalculator.new(limit + 1, 0).calculated_tax_clp
      assert_in_delta tax_at_limit, tax_one_peso_above, 1
    end
  end
end
