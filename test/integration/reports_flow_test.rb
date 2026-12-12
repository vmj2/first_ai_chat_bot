require "test_helper"

class ReportsFlowTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @carla = User.create!(email: "carla@test.cl", password: "123456")
    @other = User.create!(email: "otro@test.cl", password: "123456")
  end

  test "signed out visitors see the landing page at root" do
    get root_path
    assert_response :success
    assert_select "nav", text: /Iniciar sesión/
  end

  test "signed in users land on the assistant and the navbar has no Inicio" do
    sign_in @carla
    get root_path
    assert_response :success
    assert_select "a.nav-link", text: "Inicio", count: 0
    assert_select "a.nav-link", text: "Reportes de impuesto"
  end

  test "reports are grouped by year and only show the user's own" do
    post_report(@carla, 24_000_000, 120_000)
    post_report(@other, 40_000_000, 2_000_000)

    sign_in @carla
    get inputs_path
    assert_response :success
    assert_select ".report-card", count: 1
    assert_select ".report-year-number", text: "2026"
    assert_select ".report-amount", text: "$389.368"
  end

  test "a user cannot open another user's report" do
    other_report = post_report(@other, 40_000_000, 2_000_000)

    sign_in @carla
    get input_path(other_report)
    assert_response :not_found
  end

  private

  def post_report(user, income, withheld)
    sign_in user
    post inputs_path, params: { input: { annual_taxable_income_clp: income, annual_tax_withheld_clp: withheld } }
    sign_out user
    user.inputs.last
  end
end
