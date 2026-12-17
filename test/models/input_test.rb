require "test_helper"

class InputTest < ActiveSupport::TestCase
  def build_input(income, withheld)
    Input.new(user: User.new, annual_taxable_income_clp: income, annual_tax_withheld_clp: withheld)
  end

  def build_with_employers(rows)
    Input.new(user: User.new, employers: rows)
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

  test "two employers are added up" do
    job = { income: "20000000", withheld: "349368" }
    input = build_with_employers([job, job])
    assert input.valid?
    assert_equal 2, input.employer_count
    assert_equal 40_000_000, input.annual_taxable_income_clp
    assert_equal 698_736, input.annual_tax_withheld_clp
  end

  test "blank employer rows are ignored" do
    input = build_with_employers([{ income: "20000000", withheld: "349368" }, { income: "", withheld: "" }])
    assert input.valid?
    assert_equal 1, input.employer_count
  end

  test "a report needs at least one employer" do
    input = build_with_employers([{ income: "", withheld: "" }])
    assert_not input.valid?
    assert_equal [Input::NO_EMPLOYERS], input.errors.full_messages
  end

  test "an employer with only one amount is rejected and named" do
    input = build_with_employers([{ income: "20000000", withheld: "349368" }, { income: "5000000", withheld: "" }])
    assert_not input.valid?
    assert_equal ["Empleador 2: #{Input::INCOMPLETE}"], input.errors.full_messages
  end

  test "swapped amounts in one employer are rejected and named" do
    input = build_with_employers([{ income: "349368", withheld: "20000000" }])
    assert_not input.valid?
    assert_equal ["Empleador 1: el impuesto retenido #{Input::WITHHELD_TOO_HIGH}"], input.errors.full_messages
  end

  test "more than four employers are rejected" do
    input = build_with_employers(Array.new(5) { { income: "1000000", withheld: "0" } })
    assert_not input.valid?
    assert_equal [Input::TOO_MANY_EMPLOYERS], input.errors.full_messages
  end
end
