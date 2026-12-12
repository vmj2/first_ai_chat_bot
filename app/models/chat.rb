class Chat < ApplicationRecord
  belongs_to :user
  belongs_to :input, optional: true
  has_many :messages, dependent: :destroy
  has_many :outputs, dependent: :nullify
end
