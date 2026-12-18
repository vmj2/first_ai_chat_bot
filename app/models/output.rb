class Output < ApplicationRecord
  belongs_to :input
  belongs_to :chat, optional: true
  validate :chat_matches_input
  before_update { throw :abort }

  def balance_clp
    calculated_tax_clp - withheld_tax_clp
  end

  private

  def chat_matches_input
    return if chat.nil? || chat.input == input

    errors.add(:chat, "debe corresponder a los mismos datos tributarios")
  end
end