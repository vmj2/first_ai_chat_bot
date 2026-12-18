class ProjectionsController < ApplicationController
  before_action :no_store

  def create
    return head :unsupported_media_type unless request.media_type == "application/json"

    data = request.request_parameters["projection"]
    return head :unprocessable_entity unless PayrollProjection.valid?(data)

    chat = if params[:chat_id].present?
      current_user.chats.find(params[:chat_id])
    else
      return head :unprocessable_entity if data["rows"].empty?
      current_user.chats.build
    end

    chat.with_lock do
      draft = chat.report_draft
      version = draft.dig("projection", "version") || 0
      if data["version"] != version
        head :conflict
      else
        chat.update!(report_draft: draft.merge("projection" => data.merge("version" => version + 1)))
        render json: { url: saved_tax_chat_path(chat) }
      end
    end
  end
end
