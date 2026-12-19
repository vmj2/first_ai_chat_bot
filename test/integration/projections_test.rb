require "test_helper"

class ProjectionsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @user = User.create!(email: "projection@test.cl", password: "password")
    sign_in @user
    @data = {
      year: 2026, project: true, onlyInterest: false, version: 0,
      periods: { "1" => { start: 1, end: 12 } },
      rows: [{ kind: "salary", payer: 1, month: 3, base: 1_500_000, tax: 22_260, included: 0 }]
    }
  end

  test "a projection starts a private chat without creating an annual report or sending messages" do
    assert_difference "@user.chats.count", 1 do
      assert_no_difference ["Input.count", "Message.count"] do
        save_projection
      end
    end
    assert_response :success
    chat = @user.chats.last
    assert_equal saved_tax_chat_path(chat), response.parsed_body["url"]
    assert_equal 1, chat.report_draft.dig("projection", "version")
    get saved_tax_chat_path(chat)
    assert_response :success
    assert_select "[data-controller='projection']", count: 0
    assert_select ".chat-clip"
    assert_select ".chat-choices button", text: "Calcular"
    assert_select ".chat-report form", count: 0
  end

  test "preserves annual draft and rejects stale overwrites" do
    chat = @user.chats.create!(report_draft: { "annual_taxable_income_clp" => 12_000_000 })
    save_projection(chat.id)
    assert_response :success
    save_projection(chat.id)
    assert_response :conflict
    assert_equal 12_000_000, chat.reload.report_draft["annual_taxable_income_clp"]
    post tax_chat_report_path(chat), params: {
      input: { annual_taxable_income_clp: 12_000_000, annual_tax_withheld_clp: 0 }
    }
    assert_response :see_other
    assert_equal 1, chat.reload.report_draft.dig("projection", "version")
    @data.merge!(version: 1, rows: [], periods: {})
    save_projection(chat.id)
    assert_response :success
    assert_empty chat.reload.report_draft.dig("projection", "rows")
  end

  test "rejects another user's chat" do
    other = User.create!(email: "other-projection@test.cl", password: "password")
    chat = other.chats.create!
    save_projection(chat.id)
    assert_response :not_found
    assert_empty chat.reload.report_draft
  end

  test "rejects repeated months, malformed amounts, unrecognized fields and raw text" do
    assert_no_difference "Chat.count" do
      @data[:rows] << @data[:rows].first.dup
      save_projection
      assert_response :unprocessable_entity
      @data[:rows].pop
      @data[:rows].first[:base] = -1
      save_projection
      assert_response :unprocessable_entity
      @data[:rows].first.merge!(base: 1, raw_text: "dato privado")
      save_projection
      assert_response :unprocessable_entity
    end
  end

  private

  def save_projection(id = nil)
    post chat_projection_path, params: { chat_id: id, projection: @data }, as: :json
  end
end
