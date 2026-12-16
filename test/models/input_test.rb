require "test_helper"

class InputTest < ActiveSupport::TestCase
  def build_input(income, withheld)
    Input.new(user: User.new, annual_taxable_income_clp: income, annual_tax_withheld_clp: withheld)
  end

  test "a normal salary with its withheld tax is valid" do
    assert build_input(40_000_000, 1_500_000).valid?
  end

  test "withheld tax of exactly 40 percent of the income is valid" do
    assert build_input(10_000_000, 4_000_000).valid?
  end

  test "withheld tax above 40 percent of the income is rejected" do
    input = build_input(10_000_000, 4_000_001)
    assert_not input.valid?
    assert_includes input.errors[:annual_tax_withheld_clp].first, "40%"
  end

  test "swapped amounts are rejected" do
    assert_not build_input(1_500_000, 40_000_000).valid?
  end

  test "the message names the field in Spanish" do
    input = build_input(1_500_000, 40_000_000)
    input.valid?
    assert_equal "El impuesto retenido #{Input::WITHHELD_TOO_HIGH}", input.errors.full_messages.first
  end

  test "zero income only accepts zero withheld tax" do
    assert build_input(0, 0).valid?
    assert_not build_input(0, 1).valid?
  end

  test "a blank income only shows the number message" do
    input = build_input(nil, 1_500_000)
    assert_not input.valid?
    assert_empty input.errors[:annual_tax_withheld_clp]
  end
end
