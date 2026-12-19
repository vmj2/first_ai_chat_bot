class TaxChatsController < ApplicationController
  MAX_HISTORY_TURNS = 10
  MAX_HISTORY_CHARACTERS = 12_000
  MAX_REPORT_AMOUNT_CLP = 2_000_000_000

  before_action :authenticate_user!
  before_action :no_store

  def show
    @chat = current_user.chats.find(params[:id]) if params[:id].present?
    @source_input = current_user.inputs.find(params[:source_id]) if !@chat && params[:source_id].present?
    prepare_view
    render "chats/show", formats: [:html]
  end

  def create
    @chat = params[:chat_id].present? ? current_user.chats.find(params[:chat_id]) : current_user.chats.build
    continuing = @chat.persisted?
    @message = params[:message].to_s.strip
    @source_input = current_user.inputs.find(params[:source_id]) if !continuing && params[:source_id].present?
    slip = read_slip if params[:slip].present?
    if @message.blank? && !slip
      return redirect_to(continuing ? saved_tax_chat_path(@chat) : tax_chat_path, status: :see_other)
    end

    interview = ChatInterview.new(@chat, @message, slip: slip, source: @source_input)
    # Do not keep a database lock while waiting for an external provider.
    suggestion = annual_suggestion unless interview.applicable?
    @chat.with_lock do
      if continuing && params.key?(:turn) && params[:turn].to_i != @chat.messages.maximum(:id).to_i
        raise StaleTurn
      end
      @chat.save! unless continuing
      if suggestion
        draft = @chat.report_draft
        reply = suggestion.fetch("reply")
        unless @chat.input_id || draft["interview"]
          amounts = report_draft_from(suggestion)
          @chat.update!(report_draft: draft.slice("projection").merge(amounts))
          if amounts.present? && !amounts["out_of_scope"] && draft.dig("projection", "rows").blank?
            reply = ChatInterview.new(@chat, "Total anual 2025").reply
          end
        end
      else
        interview = ChatInterview.new(@chat, @message, slip: slip, source: @source_input)
        reply = interview.reply
        @message = interview.message
      end
      @new_messages = [
        @chat.messages.create!(role: "user", content: @message),
        @chat.messages.create!(role: "assistant", content: reply)
      ]
      @chat.touch
    end

    if continuing && request.format.turbo_stream?
      prepare_view
      @message = nil
      render "chats/create"
    else
      redirect_to saved_tax_chat_path(@chat), status: :see_other
    end
  rescue StaleTurn
    redirect_to saved_tax_chat_path(@chat), status: :see_other, alert: "La conversación cambió. Revisa la última pregunta."
  rescue ProjectionReport::Invalid => error
    chat_error(error.message, :unprocessable_entity)
  rescue RubyLLM::Error, JSON::ParserError
    chat_error("El asistente no pudo responder. Intenta enviar tu mensaje de nuevo.", :service_unavailable)
  end

  def create_report
    @chat = current_user.chats.find(params[:id])

    saved = @chat.with_lock do
      if @chat.input_id.present?
        @report_input = current_user.inputs.find(@chat.input_id)
        true
      elsif @chat.report_draft["out_of_scope"] || @chat.report_draft["interview"]
        false
      else
        amounts = params.require(:input).permit(
          :annual_taxable_income_clp,
          :annual_tax_withheld_clp
        )
        @report_input = current_user.inputs.new(amounts)

        if GenerateTaxReport.call(@report_input)
          @chat.update!(input: @report_input, report_draft: @chat.report_draft.slice("projection"))
          true
        else
          false
        end
      end
    end

    if saved
      redirect_to saved_tax_chat_path(@chat), status: :see_other
    else
      prepare_view
      render "chats/show", formats: [:html], status: :unprocessable_entity
    end
  end

  private

  class StaleTurn < StandardError; end

  def read_slip
    data = JSON.parse(params[:slip].to_s)
    unless data.is_a?(Hash) && (data.keys - %w[year month tax base included possibleBonus]).empty? &&
        [true, false, nil].include?(data["possibleBonus"]) &&
        data.except("possibleBonus").values.all? { |v| v.nil? || PayrollProjection.integer?(v, 0..MAX_REPORT_AMOUNT_CLP) } &&
        (data["month"].nil? || data["month"].between?(1, 12))
      raise ProjectionReport::Invalid, "Revisa los datos de la liquidación."
    end
    data
  rescue JSON::ParserError
    raise ProjectionReport::Invalid, "Vuelve a adjuntar la liquidación."
  end

  def chat_error(text, status)
    @chat_error = text
    @chat.reload if @chat.persisted?
    @message = nil if params[:slip].present?
    prepare_view
    if @chat.persisted? && request.format.turbo_stream?
      render turbo_stream: turbo_stream.replace(helpers.dom_id(@chat, :composer), partial: "chats/composer"), status: status
    else
      render "chats/show", formats: [:html], status: status
    end
  end

  def annual_suggestion
    llm = RubyLLM.chat
    llm.with_instructions <<~PROMPT
      Eres el Asistente Fiscal IA para Chile. Responde en español y de forma breve. Escribe siempre «año tributario» sin abreviarlo.
      El reporte anual de sueldos del año tributario #{TaxCalculator::TAX_YEAR} usa los totales actualizados del año 2025 de todos los empleadores.
      Varios empleadores son válidos. Si solo recibes cifras por empleador, pide los totales consolidados. No copies una cifra parcial como total.
      Para liquidaciones, sugiere el clip del chat. Para iniciar el cálculo por pasos, sugiere escribir «Calcular». Puedes indicar «Agregar bono», «Cambio de sueldo», «Agregar inversión» o «Usar reporte #» con su número. Todo sucede en el chat. No pidas el texto del archivo.
      Distingue base tributable de sueldo bruto, imponible previsional y líquido. Un bono ya incluido no debe sumarse de nuevo. No garantices saldo cero, pago ni devolución. No inventes montos, no calcules el impuesto ni pidas RUT o datos personales.
      Para inversiones pide revisar el monto afecto a IGC certificado, no la venta bruta. No determines exenciones, créditos o regímenes sin respaldo.
      Este chat ya tiene un reporte anual: #{@chat.input_id.present? ? 'sí' : 'no'}. Si ya existe, indica que puede abrirlo con «Ver reporte de este chat».
      Marca caso_fuera_de_alcance como true solo para el reporte anual si hay ingresos aparte de sueldos, datos mensuales sin totales actualizados o un año tributario diferente. En ese caso no propongas montos en la tarjeta anual. Si corresponde, indica que escriba «Calcular» en el chat. Pregunta una cosa a la vez.
      En reply, responde normalmente. En renta_clp y retencion_clp, usa solo montos anuales en pesos chilenos proporcionados por el usuario en esta conversación para el año que calcula la app. No uses cifras de ejemplo ni sugeridas por el asistente. Respeta las correcciones del usuario. Si falta un monto o es ambiguo, devuelve null. Usa 0 solo si el usuario indicó expresamente cero.
      Si reconoces un monto, pide confirmar un dato por vez. No afirmes que ya se calculó.
    PROMPT
    recent_history.each do |message|
      llm.add_message(role: message.role.to_sym, content: message.content)
    end
    schema = {
      type: "object",
      properties: {
        reply: { type: "string" },
        renta_clp: { type: ["integer", "null"] },
        retencion_clp: { type: ["integer", "null"] },
        caso_fuera_de_alcance: { type: "boolean" }
      },
      required: %w[reply renta_clp retencion_clp caso_fuera_de_alcance],
      additionalProperties: false
    }
    response = llm.with_schema(schema).ask(@message)
    suggestion = response.parsed
    raise JSON::ParserError, "Invalid chat response" unless suggestion.is_a?(Hash) && suggestion["reply"].is_a?(String) && suggestion["reply"].present?

    suggestion
  end

  def report_draft_from(suggestion)
    return { "out_of_scope" => true } if suggestion["caso_fuera_de_alcance"]

    { "annual_taxable_income_clp" => suggestion["renta_clp"],
      "annual_tax_withheld_clp" => suggestion["retencion_clp"] }.select do |_key, amount|
      amount.is_a?(Integer) && amount.between?(0, MAX_REPORT_AMOUNT_CLP)
    end
  end

  def prepare_view
    @conversations = current_user.chats.order(updated_at: :desc, id: :desc).limit(5)
    @available_reports = current_user.inputs.order(created_at: :desc, id: :desc).select(:id, :tax_year, :created_at)
    @messages = @chat&.persisted? ? @chat.messages.order(:id) : []
  end

  def recent_history
    return [] unless @chat.persisted? && !@chat.input_id && @chat.report_draft["interview"].blank?
    return [] if @chat.messages.where(content: ["Adjunté una liquidación en PDF.", ChatInterview::CANCELED]).exists?

    remaining = MAX_HISTORY_CHARACTERS
    history = []
    @chat.messages.order(id: :desc).limit(MAX_HISTORY_TURNS * 2).each_slice(2) do |answer, question|
      break unless answer.role == "assistant" && question&.role == "user"

      remaining -= answer.content.to_s.length + question.content.to_s.length
      break if remaining.negative?

      history.unshift(question, answer)
    end
    history
  end
end
