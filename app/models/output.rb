class Output < ApplicationRecord
  belongs_to :input
  belongs_to :chat, optional: true
  validate :chat_matches_input

  private

  def chat_matches_input
    return if chat.nil? || chat.input == input

    errors.add(:chat, "debe corresponder a los mismos datos tributarios")
  end
end
