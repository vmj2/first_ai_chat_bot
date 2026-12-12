class TaxChatsController < ApplicationController
  MAX_HISTORY_TURNS = 10
  MAX_HISTORY_CHARACTERS = 12_000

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
      Si faltan datos, haz una pregunta a la vez. Para calcular, deriva al formulario Cálculo manual: Rails hace la matemática.
      Si hay otros ingresos o más de un empleador, indica que el caso está fuera del alcance actual.
    PROMPT
    recent_history.each do |message|
      llm.add_message(role: message.role.to_sym, content: message.content)
    end
    reply = llm.ask(@message).content

    Chat.transaction do
      @chat.save!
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
  rescue RubyLLM::Error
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

  private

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
