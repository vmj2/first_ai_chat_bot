class Chat < ApplicationRecord
  belongs_to :input
  has_many :messages, dependent: :destroy
  has_many :outputs, dependent: :destroy
end
