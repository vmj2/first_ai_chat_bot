class TaxChatsController < ApplicationController
  before_action :authenticate_user!

  def show
    render "chats/show"
  end

  def create
    @message = params[:message].to_s.strip

    if @message.present?
      chat = RubyLLM.chat

      chat.with_instructions <<~PROMPT
        Eres el Asistente Fiscal IA para Chile. Responde en español y de forma breve.
        Este MVP cubre personas cuyo único ingreso es un sueldo de un solo empleador.
        Ayuda a distinguir renta imponible anual e impuesto retenido. No inventes montos, no calcules el impuesto y no pidas RUT ni documentos.
        Si faltan datos, haz una pregunta a la vez. Para calcular, deriva al formulario Cálculo manual: Rails hace la matemática.
        Si hay otros ingresos o más de un empleador, indica que el caso está fuera del alcance actual.
      PROMPT

      @reply = chat.ask(@message).content
    end

    render "chats/show"
  end
end
