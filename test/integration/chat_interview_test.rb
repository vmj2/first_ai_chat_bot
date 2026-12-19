require "test_helper"

class ChatInterviewTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @user = User.create!(email: "interview@test.cl", password: "password")
    sign_in @user
    @march = { year: 2026, month: 3, base: 1_500_000, tax: 22_260, included: 0, possibleBonus: false }
  end

  test "paperclip replaces the wizard in chat and the form lives in reports" do
    get tax_chat_path
    assert_select ".chat-clip i.fa-paperclip"
    assert_select "dialog", count: 0
    assert_select "form input[type=file]", count: 0
    get inputs_path
    assert_select "dialog input[type=file]"
    assert_select "dialog option", text: "2026 · Año tributario 2027"
  end

  test "one question per turn survives reload then saves a result without navigation" do
    assert_no_difference "Input.count" do
      attach(@march)
      assert_step "period"
      assert_includes @chat.messages.last.content, "enero a diciembre"
      get saved_tax_chat_path(@chat)
      assert_select ".chat-choices button", text: "Sí, todo el año"
      say "Sí", turbo: true
      assert_step "employers"
      say "No"
      assert_step "bonuses"
      say "no"
      assert_step "investments"
    end
    assert_difference "Input.count", 1 do
      say "No", turbo: true
      assert_includes response.body, "$18.000.000"
      assert_includes response.body, "Año tributario 2027"
      assert_no_match(/\bAT\s*2027/, response.body)
    end
    result = @chat.reload.input
    assert_equal 2027, result.tax_year
    assert_empty @chat.report_draft
    assert_equal 18_000_000, result.outputs.last.inputs_snapshot.dig("totals", "salary")
    get input_path(result)
    assert_response :success
    assert_select ".sheet-assumptions li", minimum: 4
    assert_select "[data-action='click->print#open']"
    assert_select ".sheet-brand"
  end

  test "legacy wording is expanded for display without rewriting snapshots or user messages" do
    input = @user.inputs.create!(tax_year: 2026, annual_taxable_income_clp: 12_000_000, annual_tax_withheld_clp: 0)
    output = input.outputs.create!(tax_year: 2026, rules_version: "SII AT2026", calculated_tax_clp: 29_368,
      withheld_tax_clp: 0, inputs_snapshot: { "assumptions" => ["Escala del AT 2026."] }, breakdown: {})
    @chat = @user.chats.create!(input: input)
    @chat.messages.create!(role: "user", content: "Mi AT 2026")
    saved = @chat.messages.create!(role: "assistant", content: "Reporte del AT 2026")
    get saved_tax_chat_path(@chat)
    assert_response :success
    assert_select ".message-user", text: /Mi AT 2026/
    assert_select ".message-assistant", text: /Reporte del año tributario 2026/
    assert_select ".chat-result li", text: "Escala del año tributario 2026."
    assert_select ".chat-source-list span", text: /Año tributario 2026/
    get input_path(input)
    assert_response :success
    assert_select ".sheet-method", text: /SII año tributario 2026/
    assert_select ".sheet-assumptions li", text: "Escala del año tributario 2026."
    assert_no_match(/\bAT\s*2026/, response.body)
    assert_equal "SII AT2026", output.reload.rules_version
    assert_equal ["Escala del AT 2026."], output.inputs_snapshot.fetch("assumptions")
    assert_equal "Reporte del AT 2026", saved.reload.content
  end

  test "explaining a term preserves the current question and does not create a report" do
    attach(@march.merge(tax: nil))
    assert_step "tax"
    draft = @chat.reload.report_draft.deep_dup

    assert_no_difference "Input.count" do
      say "¿Qué significa retención nominal?", turbo: true
    end
    assert_includes @chat.messages.last.content, "sin ajustarlo a pesos de diciembre"
    assert_includes @chat.messages.last.content, draft.dig("interview", "question")
    assert_equal draft, @chat.reload.report_draft
    say "22.260"
    assert_step "period"
  end

  test "a fresh chat answers a definition without starting a calculation" do
    assert_no_difference "Input.count" do
      say "¿Qué es la base tributable?"
    end
    assert_includes @chat.messages.last.content, "parte de tus ingresos"
    assert_empty @chat.reload.report_draft
  end

  test "missing amounts and partial year are confirmed before a calculation" do
    attach(@march.merge(tax: nil))
    assert_step "tax"
    say "Calcular"
    assert_step "tax"
    say "22.260"
    assert_step "period"
    say "No"
    say "marzo"
    say "junio"
    say "Calcular con lo ingresado"
    assert_equal 6_000_000, @chat.reload.input.outputs.last.inputs_snapshot.dig("totals", "salary")
  end

  test "the clip completes a manual salary at the month question and asks each assumption in chat" do
    assert_no_difference "Input.count" do
      say "Ingresar a mano"
      say "2026"
      assert_step "month"
      say "Adjunté una liquidación en PDF.", turbo: true, slip: @march
      assert_step "period"
      assert_includes response.body, "enero a diciembre"
      assert_includes response.body, "$1.500.000"
      assert_includes response.body, "$22.260"
      say "Sí"
      assert_step "employers"
      say "No"
      assert_step "bonuses"
      say "No"
      assert_step "investments"
    end
    assert_difference "Input.count", 1 do
      say "No", turbo: true
      assert_includes response.body, "$18.000.000"
    end
    assert_equal 1, @chat.reload.input.outputs.last.inputs_snapshot.dig("scenario", "rows").size
  end

  test "the PDF can supply the year and another reading can complete missing fields" do
    say "Ingresar a mano"
    attach(@march.merge(tax: nil))
    assert_step "tax"
    assert_includes @chat.messages.last.content, "$1.500.000"
    attach(@march.merge(year: nil, month: nil, base: nil, tax: 0))
    assert_step "period"
    assert_includes @chat.messages.last.content, "retención $0"
    say "Solo ese mes"
    say "Calcular"
    assert_equal 1_500_000, @chat.reload.input.outputs.last.inputs_snapshot.dig("totals", "salary")
  end

  test "when the month conflicts the chat keeps both options until an explicit answer" do
    say "Ingresar a mano"
    say "2026"
    say "abril"
    attach(@march)
    assert_step "slip_conflict"
    get saved_tax_chat_path(@chat)
    assert_select "button[data-reply]", text: "Sí, usar el PDF"
    say "No"
    assert_step "base"
    assert_equal 4, @chat.report_draft.dig("interview", "row", "month")
    attach(@march)
    say "Sí, usar el PDF"
    assert_step "period"
    assert_equal 3, @chat.report_draft.dig("interview", "row", "month")
  end

  test "more months and an included bonus never multiply the bonus" do
    attach(@march)
    say "Sí"
    attach(@march.merge(month: 8, base: 2_300_000, tax: 59_331, included: 500_000))
    assert_step "payer"
    say "Empleador 1"
    say "Sí"
    say "Calcular"
    totals = @chat.reload.input.outputs.last.inputs_snapshot.fetch("totals")
    assert_equal [20_000_000, 81_591, 263_461], totals.values_at("salary", "observed", "projected")
  end

  test "a qualified yes never causes a full year projection without clarification" do
    attach(@march)
    say "Sí, pero solo hasta mayo"
    assert_step "start"
    assert_includes @chat.messages.last.content, "mayo"
    say "marzo"
    say "Calcular"
    assert_equal 4_500_000, @chat.reload.input.outputs.last.inputs_snapshot.dig("totals", "salary")
  end

  test "a single named month limits the projection to the receipt" do
    attach(@march)
    say "No, solo marzo"
    say "Calcular"
    assert_equal 1_500_000, @chat.reload.input.outputs.last.inputs_snapshot.dig("totals", "salary")
  end

  test "a report reference cannot discard pending edits without confirmation" do
    attach(@march)
    say "Sí"
    say "Calcular"
    report = @chat.reload.input
    say "Agregar bono"
    assert_step "month"
    say "Usar reporte ##{report.id}"
    assert_step "month"
    say "Cancelar"
    assert_empty @chat.reload.report_draft
    assert_equal report.id, @chat.input_id
  end

  test "reference, add, preserve and delete exactly one version" do
    attach(@march)
    say "Sí, todo el año"
    say "Calcular"
    first = @chat.reload.input
    before = first.outputs.last.inputs_snapshot
    say "Usa el reporte ##{first.id} y agrega un bono de $300.000 en noviembre"
    assert_step "tax"
    say "Estimar retención"
    say "Sí"
    say "Calcular"
    second = @chat.reload.input
    assert_not_equal first.id, second.id
    saved = second.outputs.last.inputs_snapshot
    assert_equal first.id, saved["source_id"]
    assert_equal 18_300_000, saved.dig("totals", "salary")
    assert_equal before, first.reload.outputs.last.inputs_snapshot
    assert_not first.update(tax_year: 2028)
    assert_not first.outputs.last.update(inputs_snapshot: {})
    get inputs_path
    assert_select ".version-row", count: 2
    delete input_path(first)
    assert_redirected_to inputs_path
    assert_equal saved, second.reload.outputs.last.inputs_snapshot
    delete input_path(second)
    assert_nil @chat.reload.input_id
    assert_not Output.exists?(input_id: [first.id, second.id])
  end

  test "a stale tab cannot approve the next question" do
    attach(@march)
    turn = @chat.messages.last.id
    say "Sí"
    post tax_chat_path, params: { chat_id: @chat.id, turn: turn, message: "Sí" }
    assert_redirected_to saved_tax_chat_path(@chat)
    assert_step "employers"
  end

  test "editing a month cannot silently overwrite another payslip or retain the old month" do
    attach(@march)
    say "Sí"
    attach(@march.merge(month: 8, base: 1_800_000))
    say "Empleador 1"
    say "Sí"
    say "Calcular"
    first = @chat.reload.input
    say "Corregir datos"
    say "1"
    say "Mes"
    say "agosto"
    assert_step "month"
    say "abril"
    say "Sí, calcular"
    second = @chat.reload.input
    assert_not_equal first.id, second.id
    assert_equal [4, 8], second.outputs.last.inputs_snapshot.dig("scenario", "rows").pluck("month")
    assert_equal [3, 8], first.outputs.last.inputs_snapshot.dig("scenario", "rows").pluck("month")
  end

  test "manual salary, partial year, one-off bonus and interest exemption stay in chat" do
    say "Ingresar a mano"
    say "2026"
    say "marzo"
    say "1.700.000"
    say "30.260"
    assert_step "included"
    say "200000"
    say "de marzo a junio"
    say "Agregar inversión"
    say "Interés bancario"
    say "100.000"
    say "0"
    say "Sí"
    say "Haz el cálculo"
    assert_step "exemption"
    assert_difference "Input.count", 1 do
      say "Sí"
    end
    snap = @chat.reload.input.outputs.last.inputs_snapshot
    assert_equal 6_200_000, snap.dig("totals", "salary")
    assert_equal 100_000, snap.dig("totals", "exempt")
    assert snap["assumptions"].any? { |s| s.include?("marzo a junio") }
  end

  test "reusing an annual report with a bonus separates annual totals from nominal payments" do
    say "Total anual 2025"
    say "18.000.000"
    say "200.000"
    say "Sí, calcular"
    first = @chat.reload.input
    say "Usa el reporte ##{first.id} y suma un bono de $300.000 en noviembre"
    say "12000"
    say "Sí"
    say "Calcular"
    second = @chat.reload.input
    assert_not_equal first.id, second.id
    get input_path(second)
    assert_response :success
    assert_select "h2", text: "Bonos adicionales en pesos nominales"
    assert_select ".sheet-figures dd", text: "$12.000"
    assert_select ".sheet-figures dd", text: "$212.000", count: 0
  end

  test "a salary change and a second employer are assessed separately" do
    attach(@march)
    say "Sí"
    say "Cambio de sueldo"
    say "julio"
    say "1.800.000"
    say "Sí"
    say "Sí, otro empleador"
    attach(@march.merge(month: 11, base: 300_000, tax: 0))
    assert_step "period"
    say "Solo ese mes"
    say "Calcula con lo que tienes"
    totals = @chat.reload.input.outputs.last.inputs_snapshot.fetch("totals")
    assert_equal 20_100_000, totals["salary"]
    assert totals["overlap"]
  end

  test "the chat cannot reuse or delete someone else's report" do
    other = User.create!(email: "not-me@test.cl", password: "password")
    input = other.inputs.new(annual_taxable_income_clp: 10_000_000, annual_tax_withheld_clp: 0)
    GenerateTaxReport.call(input)
    get tax_chat_path
    assert_response :success
    get tax_chat_path(source_id: input.id)
    assert_response :not_found
    say "Usar reporte ##{input.id}"
    assert_includes @chat.messages.last.content, "no está disponible"
    delete input_path(input)
    assert_response :not_found
    assert Input.exists?(input.id)
  end

  test "malformed attachment cannot inject fields into the chat" do
    assert_no_difference "Chat.count" do
      post tax_chat_path, params: { slip: @march.merge(text: "raw").to_json }
      assert_response :unprocessable_entity
    end
  end

  test "advanced form saves the server calculation even when JS is not involved" do
    data = { year: 2026, project: true, onlyInterest: false, version: 0,
             periods: { "1" => { start: 1, end: 12 } },
             rows: [{ kind: "salary", payer: 1, month: 3, base: 1_500_000, tax: 22_260, included: 0 }] }
    post inputs_path, params: { projection: data }, as: :json
    assert_response :created
    assert_equal input_path(@user.inputs.last), response.parsed_body["url"]
    assert_equal 18_000_000, @user.inputs.last.outputs.last.inputs_snapshot.dig("totals", "salary")
  end

  private

  def say(message, turbo: false, slip: nil)
    post tax_chat_path, params: { message: message, chat_id: @chat&.id, slip: slip&.to_json },
      headers: turbo ? { "Accept" => "text/vnd.turbo-stream.html" } : {}
    assert_response(turbo ? :success : :see_other)
    @chat ||= @user.chats.last
  end

  def attach(data)
    say("Liquidación", slip: data)
  end

  def assert_step(step)
    assert_equal step, @chat.reload.report_draft.dig("interview", "step")
    assert_equal 1, @chat.messages.last.content.count("¿")
  end
end
