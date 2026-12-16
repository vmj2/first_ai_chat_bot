class TaxChatsController < ApplicationController
  MAX_HISTORY_TURNS = 10
  MAX_HISTORY_CHARACTERS = 12_000
  MAX_REPORT_AMOUNT_CLP = 2_000_000_000

  before_action :authenticate_user!
  before_action :no_store

  def show
    @chat = current_user.chats.find(params[:id]) if params[:id].present?
    prepare_view
    render "chats/show", formats: [:html]
  end

  def create
    @chat = if params[:chat_id].present?
      current_user.chats.find(params[:chat_id])
    else
      current_user.chats.build
    end
    @message = params[:message].to_s.strip

    if @message.blank?
      return redirect_to(@chat.persisted? ? saved_tax_chat_path(@chat) : tax_chat_path, status: :see_other)
    end

    continuing_chat = @chat.persisted?
    llm = RubyLLM.chat
    llm.with_instructions <<~PROMPT
      Eres el Asistente Fiscal IA para Chile. Responde en español y de forma breve.
      Este MVP cubre personas cuyo único ingreso es un sueldo de un solo empleador.
      Ayuda a distinguir renta imponible anual e impuesto retenido. No inventes montos, no calcules el impuesto y no pidas RUT ni documentos.
      Si faltan datos, haz una pregunta a la vez. No derives a Cálculo manual.
      Este chat ya tiene un reporte: #{@chat.input_id.present? ? 'sí' : 'no'}.
      Si ya tiene un reporte, indica que puede abrirlo con «Ver reporte de este chat».
      El año tributario que calcula la app es #{TaxCalculator::TAX_YEAR}. Marca caso_fuera_de_alcance como true si el usuario indica que tiene más de un empleador, otros ingresos o pide otro año tributario. En esos casos explica el límite, no sugieras montos ni invites a calcular.
      En reply, responde normalmente. En renta_clp y retencion_clp, usa solo montos anuales en pesos chilenos proporcionados por el usuario en esta conversación para el año que calcula la app. No uses cifras de ejemplo ni sugeridas por el asistente. Respeta las correcciones del usuario. Si falta un monto o es ambiguo, devuelve null. Usa 0 solo si el usuario indicó expresamente cero.
      Si no hay reporte y reconoces algún monto, indica que puede revisar o completar los datos en la tarjeta del chat. Confirma si el caso cumple el alcance; no afirmes que ya se calculó.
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

    reply = suggestion.fetch("reply")

    Chat.transaction do
      @chat.save!
      @chat.with_lock do
        @chat.update!(report_draft: report_draft_from(suggestion)) unless @chat.input_id.present?
      end
      @new_messages = [
        @chat.messages.create!(role: "user", content: @message),
        @chat.messages.create!(role: "assistant", content: reply)
      ]
      @chat.touch
    end

    if continuing_chat && request.format.turbo_stream?
      @conversations = current_user.chats.order(updated_at: :desc, id: :desc).limit(5)
      @message = nil
      render "chats/create"
    else
      redirect_to saved_tax_chat_path(@chat), status: :see_other
    end
  rescue RubyLLM::Error, JSON::ParserError
    @chat_error = "El asistente no pudo responder. Intenta enviar tu mensaje de nuevo."
    if @chat&.persisted? && request.format.turbo_stream?
      render turbo_stream: turbo_stream.replace(
        helpers.dom_id(@chat, :composer),
        partial: "chats/composer"
      ), status: :service_unavailable
    else
      prepare_view
      render "chats/show", formats: [:html], status: :service_unavailable
    end
  end

  def create_report
    @chat = current_user.chats.find(params[:id])

    saved = @chat.with_lock do
      if @chat.input_id.present?
        @report_input = current_user.inputs.find(@chat.input_id)
        true
      elsif @chat.report_draft["out_of_scope"]
        false
      else
        amounts = params.require(:input).permit(
          :annual_taxable_income_clp,
          :annual_tax_withheld_clp
        )
        @report_input = current_user.inputs.new(amounts)

        if GenerateTaxReport.call(@report_input)
          @chat.update!(input: @report_input, report_draft: {})
          true
        else
          false
        end
      end
    end

    if saved
      redirect_to input_path(@report_input), status: :see_other
    else
      prepare_view
      render "chats/show", formats: [:html], status: :unprocessable_entity
    end
  end

  private

  def report_draft_from(suggestion)
    return { "out_of_scope" => true } if suggestion["caso_fuera_de_alcance"]

    { "annual_taxable_income_clp" => suggestion["renta_clp"],
      "annual_tax_withheld_clp" => suggestion["retencion_clp"] }.select do |_key, amount|
      amount.is_a?(Integer) && amount.between?(0, MAX_REPORT_AMOUNT_CLP)
    end
  end

  def prepare_view
    @conversations = current_user.chats.order(updated_at: :desc, id: :desc).limit(5)
    @messages = @chat&.persisted? ? @chat.messages.order(:id) : []
  end

  def recent_history
    return [] unless @chat.persisted?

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
