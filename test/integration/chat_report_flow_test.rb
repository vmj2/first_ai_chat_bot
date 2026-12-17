require "test_helper"

class ChatReportFlowTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @user = User.create!(email: "chat-report@test.cl", password: "123456")
    sign_in @user
  end

  test "suggests editable amounts on the first message without creating a report" do
    assert_no_difference "Input.count" do
      post_chat({ "reply" => "Revisa los montos", "renta_clp" => 12_000_000, "retencion_clp" => 0 })
      assert_response :see_other
      follow_redirect!
    end

    assert_select ".chat-messages .chat-report #input_annual_taxable_income_clp[value='12000000']"
    assert_select ".chat-messages .chat-report #input_annual_tax_withheld_clp[value='0']"
    assert_select "form[data-turbo='false'] input[type='submit'][value='Confirmar y calcular']"
  end

  test "replaces the report card via Turbo while keeping an unknown amount blank" do
    chat = @user.chats.create!
    assert_no_difference "Input.count" do
      post_chat({ "reply" => "Falta la retención", "renta_clp" => 12_000_000, "retencion_clp" => nil }, chat: chat)
    end

    assert_response :success
    assert_includes response.body, 'action="replace" target="report_chat_' + chat.id.to_s + '"'
    get saved_tax_chat_path(chat)
    assert_select "#input_annual_taxable_income_clp[value='12000000']"
    assert_select "#input_annual_tax_withheld_clp" do |field|
      assert_nil field.first["value"]
    end
  end

  test "confirming uses edited values and the report link navigates outside the chat frame" do
    chat = @user.chats.create!(report_draft: { "annual_taxable_income_clp" => 11_000_000 })
    data = { input: { annual_taxable_income_clp: 12_000_000, annual_tax_withheld_clp: 20_000 } }

    assert_difference "Input.count", 1 do
      post tax_chat_report_path(chat), params: data
      assert_response :see_other
    end
    assert_equal 12_000_000, chat.reload.input.annual_taxable_income_clp
    assert_empty chat.report_draft
    assert_no_difference "Input.count" do
      post tax_chat_report_path(chat), params: data
    end

    get saved_tax_chat_path(chat)
    assert_select "a[data-turbo-frame='_top'][href='#{input_path(chat.input)}']", text: "Ver reporte de este chat"
    get input_path(chat.input)
    assert_response :success
  end

  test "an out-of-scope chat cannot create a report" do
    chat = @user.chats.create!(report_draft: { "out_of_scope" => true })
    assert_no_difference "Input.count" do
      post tax_chat_report_path(chat),
           params: { input: { annual_taxable_income_clp: 12_000_000, annual_tax_withheld_clp: 20_000 } }
    end
    assert_response :unprocessable_entity
    assert_select ".chat-report form", count: 0
  end

  private

  def post_chat(fields, chat: nil)
    response = Struct.new(:parsed).new({ "caso_fuera_de_alcance" => false }.merge(fields))
    fake = Object.new
    fake.define_singleton_method(:with_instructions) { |*| self }
    fake.define_singleton_method(:with_schema) { |*| self }
    fake.define_singleton_method(:add_message) { |**| self }
    fake.define_singleton_method(:ask) { |*| response }
    original = RubyLLM.method(:chat)
    RubyLLM.define_singleton_method(:chat) { |*| fake }
    post tax_chat_path,
         params: { message: "Ejemplo ficticio", chat_id: chat&.id },
         headers: chat ? { "Accept" => "text/vnd.turbo-stream.html" } : {}
  ensure
    RubyLLM.define_singleton_method(:chat, original) if original
  end
end
