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

  test "two employers are added up and shown in the report" do
    job = { income: 20_000_000, withheld: 349_368 }
    sign_in @carla
    post inputs_path, params: { input: { employers: [job, job] } }
    follow_redirect!
    assert_response :success
    assert_select ".sheet-balance strong", text: "$1.049.227"
    assert_select ".detail-row", text: /Empleador 2/
  end

  test "an empty form comes back with the error" do
    sign_in @carla
    post inputs_path, params: { input: { employers: [{ income: "", withheld: "" }] } }
    assert_response :unprocessable_entity
    assert_select ".alert-danger", text: /al menos un empleador/
  end

  private

  def post_report(user, income, withheld)
    sign_in user
    post inputs_path, params: { input: { employers: [{ income: income, withheld: withheld }] } }
    sign_out user
    user.inputs.last
  end
end
