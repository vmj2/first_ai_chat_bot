class AddReportDraftToChats < ActiveRecord::Migration[8.1]
  def change
    add_column :chats, :report_draft, :jsonb, default: {}, null: false
  end
end
