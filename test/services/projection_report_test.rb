require "test_helper"

class ProjectionReportTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(email: "projection-report@test.cl", password: "password")
    @march = pay("salary", 3, 1_500_000, 22_260)
    @august = pay("salary", 8, 2_300_000, 59_331, included: 500_000)
    @annual = { "income" => 12_000_000, "withheld" => 20_000 }
  end

  test "computes the two example payslips on the server and records the assumptions" do
    notes = ["Confirmaste que no hubo otras inversiones."]
    report = ProjectionReport.call(user: @user, data: scenario(@august, @march), confirmations: notes)
    output = report.reload.outputs.sole
    snapshot = output.inputs_snapshot
    totals = snapshot.fetch("totals")

    assert_equal 2027, report.tax_year
    assert_equal report.tax_year, output.tax_year
    assert_equal 20_468_300, report.annual_taxable_income_clp
    assert_equal 352_685, output.withheld_tax_clp
    assert_equal 346_975, output.calculated_tax_clp
    assert_equal(-5_710, output.balance_clp)
    assert_equal output.balance_clp, totals["balance"]
    assert_equal [20_000_000, 81_591, 263_461, 500_000], totals.values_at("salary", "observed", "projected", "bonus")
    assert_equal [2, 10, false], totals.values_at("receipts", "estimates", "overlap")
    assert_equal 12, totals["months"].length
    assert_equal 1_500_000, totals.dig("months", 0, "base")
    assert_equal 2_300_000, totals.dig("months", 7, "base")
    assert_equal 1_800_000, totals.dig("months", 8, "base")
    assert_equal 11_793_924, output.breakdown["exempt_limit_clp"]
    assert_equal notes.last, snapshot["assumptions"].last
    assumptions = snapshot["assumptions"].join(" ")
    %w[enero diciembre $1.500.000 $1.800.000 provisional bonos].each { |word| assert_includes assumptions, word }
  end

  test "a revision creates a new snapshot and leaves the original untouched" do
    data = scenario(@march)
    original = ProjectionReport.call(user: @user, data: data)
    original_snapshot = original.outputs.sole.inputs_snapshot.deep_dup
    data["rows"] << @august
    data["rows"] << pay("bonus", 11, 300_000, nil)
    revision = nil
    assert_difference ["Input.count", "Output.count"], 1 do
      revision = ProjectionReport.call(user: @user, data: data, source: original)
    end
    assert_equal original_snapshot, original.reload.outputs.sole.inputs_snapshot
    assert_equal 18_000_000, original_snapshot.dig("totals", "salary")
    current = revision.reload.outputs.sole.inputs_snapshot
    assert_equal original.id, current["source_id"]
    assert_equal 20_300_000, current.dig("totals", "salary")
    assert_equal 275_461, current.dig("totals", "projected")
    assert_equal 3, current.dig("scenario", "rows").size
    assert_equal 1, original_snapshot.dig("scenario", "rows").size
  end

  test "withholds separately for simultaneous employers and combines taxable investments" do
    data = scenario(@march, @august, pay("bonus", 11, 300_000, nil), pay("salary", 11, 300_000, 0, payer: 2),
      investment("interest", 300_000), investment("dividend", 500_000, 20_000),
      investment("gain", 400_000, 10_000), investment("excluded", 1_000_000))
    data["periods"]["2"] = { "start" => 11, "end" => 11 }
    data["onlyInterest"] = true
    totals = result(data)
    assert_equal [20_600_000, 1_200_000, 30_000, 0, 1_000_000], totals.values_at("salary", "capital", "credits", "exempt", "excluded")
    assert_equal 24_362, totals["balance"]
    assert totals["overlap"]
    assert_equal ["Noviembre"], totals["months"].select { |month| month["overlap"] }.pluck("name")
  end

  test "changes the regular salary prospectively and respects the employment period" do
    data = scenario(@march, pay("rate", 7, 1_800_000, nil))
    data["periods"]["1"] = { "start" => 3, "end" => 9 }
    assert_equal 11_400_000, result(data)["salary"]
    data["project"] = false
    assert_equal 3_300_000, result(data)["salary"]
  end

  test "applies the interest exemption only if confirmed and within the total threshold" do
    data = scenario(@march, investment("interest", 1_456_040))
    assert_equal 0, result(data)["exempt"]
    data["onlyInterest"] = true
    assert_equal 1_456_040, result(data)["exempt"]
    data["rows"] << investment("interest", 1)
    assert_equal 1_456_041, result(data)["capital"]
  end

  test "annual totals are already updated and permit additional separately withheld bonuses" do
    data = scenario.merge("year" => 2025, "annual" => @annual)
    totals = result(data)
    assert_equal [12_000_000, 20_000, 29_368], totals.values_at("adjusted", "credit", "annualTax")
    data["rows"] << pay("bonus", 1, 300_000, 12_000)
    data["rows"] << investment("interest", 300_000)
    data["onlyInterest"] = true
    totals = result(data)
    assert_equal [12_310_800, 32_432, 41_800, 300_000], totals.values_at("adjusted", "credit", "annualTax", "exempt")
  end

  test "matches the general scale for tax year 2026 across all brackets" do
    { 11_265_804 => 0, 12_000_000 => 29_368, 30_000_000 => 947_963, 50_000_000 => 3_003_077,
      60_000_000 => 4_503_625, 90_000_000 => 12_505_829, 150_000_000 => 33_039_367, 300_000_000 => 87_604_555
    }.each do |base, expected|
      assert_equal expected, result(scenario(investment("other", base)).merge("year" => 2025))["annualTax"]
    end
  end

  test "rejects ambiguous annual income, duplicate slots, extra fields and overflows before saving" do
    annual = scenario.merge("year" => 2025, "annual" => @annual)
    invalid = [
      scenario, scenario(@march, @march), scenario(@march).merge("balance" => 0),
      scenario(@march.merge("tax" => nil)), scenario(pay("salary", 1, 200_000_000, 0)),
      annual.merge("rows" => [@march]), annual.merge("rows" => [pay("bonus", 2, 123_000, nil)]),
      annual.merge("year" => 2026), annual.merge("annual" => @annual.merge("income" => -1)),
      annual.merge("annual" => nil), annual.merge("annual" => @annual.merge("name" => "invalid"))
    ]
    assert_no_difference ["Input.count", "Output.count"] do
      invalid.each { |data| assert_raises(ProjectionReport::Invalid) { result(data) } }
    end
  end

  test "rejects another user's source report" do
    original = ProjectionReport.call(user: @user, data: scenario(@march))
    other_user = User.create!(email: "other-projection-report@test.cl", password: "password")
    assert_no_difference ["Input.count", "Output.count"] do
      assert_raises(ProjectionReport::Invalid) do
        ProjectionReport.call(user: other_user, data: scenario(@march), source: original)
      end
    end
  end

  private

  def scenario(*rows)
    {
      "rows" => rows, "project" => true, "year" => 2026, "version" => 0, "onlyInterest" => false,
      "periods" => { "1" => { "start" => 1, "end" => 12 } }
    }
  end

  def pay(kind, month, base, tax, payer: 1, included: 0)
    { "kind" => kind, "payer" => payer, "month" => month, "base" => base, "included" => included, "tax" => tax }
  end

  def investment(kind, base, tax = 0)
    pay(kind, 0, base, tax, payer: 0)
  end

  def result(data)
    ProjectionReport.call(user: @user, data: data).outputs.sole.inputs_snapshot.fetch("totals")
  end
end
